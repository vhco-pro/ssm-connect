#!/usr/bin/env python3
# Copyright (c) 2026 VH & Co BV. Licensed under the Apache License 2.0. See LICENSE for details.
#
# Checks ci.yml's job graph, read as JSON on stdin (yq -o=json): the version job needs every check
# job, so a commit whose checks fail is never tagged, and every job that publishes needs the version
# job and runs only when it pushed a tag, so a run publishes only the tag it pushed itself. The
# publishing jobs are named below; every other job except version is a check job, so no other job may
# depend on version. The macos-package check job must run the full macOS package suite, an
# unfiltered `swift test --package-path SSMConnectKit`, on a macOS runner. Exits 1 naming each violation.
import json, re, sys

workflow = json.load(sys.stdin)
jobs = workflow["jobs"]
PUBLISHING = {"release", "macos", "macos-preview", "macos-latest", "windows", "winget", "linux"}
TAGGED = "needs.version.outputs.tagged == 'true'"
DEFAULT_BRANCH = "github.event.repository.default_branch"
SECRET_REFERENCE = re.compile(r"\bsecrets\b", re.I)


def needs(name):
    value = jobs[name].get("needs", [])
    return [value] if isinstance(value, str) else value
def depends_on_version(name, seen=()):
    return any(n == "version" or (n not in seen and depends_on_version(n, seen + (name,))) for n in needs(name))

errors = []
# Nothing before the tag may publish: the workflow grants only contents: read, and a check job
# never asks for more, an environment or a secret. What each test command does is left to review.
if workflow.get("permissions") != {"contents": "read"}:
    errors.append("the workflow's permissions are not exactly contents: read")
if "version" not in jobs:
    errors.append("no version job")
else:
    if "vhco-pro/version-workflow/" not in jobs["version"].get("uses", ""):
        errors.append("the version job does not call vhco-pro/version-workflow")
    # Any if on version (always(), !failure(), ...) could let it run after a check failed.
    if "if" in jobs["version"]:
        errors.append("the version job has an if")
    checks = [n for n in jobs if n != "version" and n not in PUBLISHING]
    for n in sorted(PUBLISHING - set(jobs)):
        errors.append(f"the publishing job {n} is missing")
    for n in checks:
        if depends_on_version(n):
            errors.append(f"{n} depends on version but is not a publishing job")
    for n in checks:
        if n not in needs("version"):
            errors.append(f"version does not need the check job {n}")
        permissions = jobs[n].get("permissions", {})
        if permissions == "write-all" or (isinstance(permissions, dict) and "write" in permissions.values()):
            errors.append(f"the check job {n} asks for a write permission")
        if "environment" in jobs[n]:
            errors.append(f"the check job {n} uses an environment")
        # A called workflow's environment and secrets are not visible from here.
        if "uses" in jobs[n]:
            errors.append(f"the check job {n} calls a reusable workflow")
        # A check that may fail without failing would let version tag a commit it did not pass.
        if str(jobs[n].get("continue-on-error", "false")).lower() != "false":
            errors.append(f"the check job {n} sets continue-on-error")
        for step in jobs[n].get("steps", []):
            if str(step.get("continue-on-error", "false")).lower() != "false":
                errors.append(f"a step of the check job {n} sets continue-on-error")
            # A run step that can be skipped lets the job pass without its check; only the
            # toolchain setup actions are conditional.
            if "run" in step and "if" in step:
                errors.append(f"a run step of the check job {n} has an if")
    for n in jobs:
        if n == "version" or n in checks:
            continue
        condition = " ".join(str(jobs[n].get("if", "")).split())
        if "version" not in needs(n):
            errors.append(f"{n} does not need version")
        # The tagged expression alone, or narrowed with &&; never widened with ||.
        if not (condition == TAGGED or condition.startswith(TAGGED + " && ")) or "||" in condition:
            errors.append(f"{n} does not run only on version's tagged output")
        if any(f in condition for f in ("always()", "failure()", "cancelled()")):
            errors.append(f"{n} can run when a job it needs did not succeed")
full_suite = re.compile(r"^\s*swift test --package-path SSMConnectKit\s*$", re.M)
macos = jobs.get("macos-package")
if macos is None:
    errors.append("no macos-package check job")
else:
    if not str(macos.get("runs-on", "")).startswith("macos-"):
        errors.append("macos-package does not run on a macOS runner")
    if not any(full_suite.search(str(step.get("run", ""))) for step in macos.get("steps", [])):
        errors.append("macos-package does not run the full suite (swift test --package-path SSMConnectKit, unfiltered)")
# Stable Apple signing uses the protected environment. The preview publishes its ZIP with the
# workflow token and has no access to a deployment environment or signing credentials.
signed = jobs.get("macos", {})
preview = jobs.get("macos-preview", {})
if signed.get("environment") != "release":
    errors.append("the signed macOS job does not use the release environment")
if " ".join(str(signed.get("if", "")).split()) != f"{TAGGED} && github.ref_name == {DEFAULT_BRANCH}":
    errors.append("the signed macOS job is not limited to tagged default-branch runs")
if " ".join(str(preview.get("if", "")).split()) != f"{TAGGED} && github.ref_name != {DEFAULT_BRANCH}":
    errors.append("the macOS preview job is not limited to tagged non-default-branch runs")
if "environment" in preview:
    errors.append("the macOS preview job uses an environment")

# Check ci.yml for secret references, including the workflow-level environment.
outside = {k: v for k, v in workflow.items() if k != "jobs"}
outside["jobs"] = {
    n: j for n, j in jobs.items() if n not in PUBLISHING or n == "macos-preview"
}
if SECRET_REFERENCE.search(json.dumps(outside)):
    errors.append("a secret is referenced outside the publishing jobs that may use secrets")
for e in errors:
    print(f"FAIL {e}")
sys.exit(1 if errors else 0)
