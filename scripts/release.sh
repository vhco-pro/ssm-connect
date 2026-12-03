#!/usr/bin/env zsh
# release.sh — build, sign, optionally notarize/staple, and package SSMConnect.app for release.
#
# Usage:
#   ./scripts/release.sh
#     Local ad-hoc Release build -> dist/SSMConnect-<version>.zip + .sha256
#
#   SSM_CONNECT_REQUIRE_SIGNED=1 \
#   SSM_CONNECT_SIGN_IDENTITY="Developer ID Application: VH & Co (65UAFJ389P)" \
#   APPLE_TEAM_ID="65UAFJ389P" \
#   SSM_CONNECT_NOTARIZE=1 \
#   APPLE_NOTARY_KEY_PATH="/path/to/AuthKey.p8" \
#   APPLE_NOTARY_KEY_ID="..." \
#   APPLE_NOTARY_ISSUER_ID="..." \
#   ./scripts/release.sh
#     Developer ID signed, Hardened Runtime, notarized, stapled, and round-trip verified release.

set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

PROJECT="SSMConnect.xcodeproj"
SCHEME="SSMConnect"
DERIVED=".build/DerivedData"
APP_NAME="SSMConnect.app"
RELEASE_APP="$DERIVED/Build/Products/Release/$APP_NAME"
DIST="dist"
EXPECTED_BUNDLE_ID="pro.vhco.ssm-connect"

REQUIRE_SIGNED="${SSM_CONNECT_REQUIRE_SIGNED:-0}"
SIGN_IDENTITY="${SSM_CONNECT_SIGN_IDENTITY:-}"
TEAM_ID="${APPLE_TEAM_ID:-}"
NOTARIZE="${SSM_CONNECT_NOTARIZE:-0}"

if [[ "$REQUIRE_SIGNED" == "1" ]]; then
  if [[ -z "$SIGN_IDENTITY" || "$SIGN_IDENTITY" == "-" ]]; then
    echo "ERROR: SSM_CONNECT_REQUIRE_SIGNED=1 requires a non-ad-hoc SSM_CONNECT_SIGN_IDENTITY." >&2
    exit 1
  fi
  if [[ -z "$TEAM_ID" ]]; then
    echo "ERROR: SSM_CONNECT_REQUIRE_SIGNED=1 requires APPLE_TEAM_ID." >&2
    exit 1
  fi
fi

if [[ "$NOTARIZE" == "1" ]]; then
  if [[ -z "$SIGN_IDENTITY" || "$SIGN_IDENTITY" == "-" || -z "$TEAM_ID" ]]; then
    echo "ERROR: SSM_CONNECT_NOTARIZE=1 requires Developer ID signing (SSM_CONNECT_SIGN_IDENTITY and APPLE_TEAM_ID)." >&2
    exit 1
  fi
  if [[ -z "${APPLE_NOTARY_KEY_PATH:-}" || ! -f "${APPLE_NOTARY_KEY_PATH}" || -z "${APPLE_NOTARY_KEY_ID:-}" || -z "${APPLE_NOTARY_ISSUER_ID:-}" ]]; then
    echo "ERROR: SSM_CONNECT_NOTARIZE=1 requires APPLE_NOTARY_KEY_PATH, APPLE_NOTARY_KEY_ID, and APPLE_NOTARY_ISSUER_ID." >&2
    exit 1
  fi
fi

VERSION=$(plutil -extract CFBundleShortVersionString raw -o - SSMConnect/Info.plist)
ZIP="$DIST/SSMConnect-${VERSION}.zip"

echo "==> Generating Xcode project"
xcodegen generate

XCODEBUILD_SIGN_ARGS=()
if [[ -n "$SIGN_IDENTITY" && "$SIGN_IDENTITY" != "-" ]]; then
  echo "==> Clean Release build (Developer ID signing: Team ${TEAM_ID})"
  XCODEBUILD_SIGN_ARGS=(
    "CODE_SIGN_IDENTITY=${SIGN_IDENTITY}"
    "DEVELOPMENT_TEAM=${TEAM_ID}"
    "CODE_SIGN_STYLE=Manual"
    "CODE_SIGNING_REQUIRED=YES"
    "CODE_SIGNING_ALLOWED=YES"
    "ENABLE_HARDENED_RUNTIME=YES"
    "CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO"
    "OTHER_CODE_SIGN_FLAGS=--timestamp"
  )
else
  echo "==> Clean Release build (ad-hoc local signing)"
  XCODEBUILD_SIGN_ARGS=(
    "CODE_SIGN_IDENTITY=-"
    "CODE_SIGNING_REQUIRED=NO"
    "CODE_SIGNING_ALLOWED=YES"
  )
fi

xcodebuild build \
  -project "$PROJECT" -scheme "$SCHEME" \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$DERIVED" \
  -clonedSourcePackagesDirPath SSMConnectKit/.build \
  -skipPackagePluginValidation \
  -skipPackageUpdates \
  -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile \
  "${XCODEBUILD_SIGN_ARGS[@]}" \
  -quiet

echo "==> Verifying embedded helpers and code signatures"
for helper in session-manager-plugin ssm-connect-proxy; do
  HELPER_PATH="$RELEASE_APP/Contents/Helpers/$helper"
  if [[ ! -x "$HELPER_PATH" ]]; then
    echo "ERROR: Required embedded helper missing or not executable: $helper" >&2
    exit 1
  fi
  lipo -info "$HELPER_PATH" | grep -q "arm64" || {
    echo "ERROR: Helper $helper is missing arm64 architecture" >&2
    exit 1
  }
done

codesign --verify --deep --strict --verbose=2 "$RELEASE_APP"

verify_signed_binary() {
  local target="$1"
  local expected_id="${2:-}"
  local info
  info=$(codesign -dvv "$target" 2>&1)

  echo "$info" | grep -q "TeamIdentifier=${TEAM_ID}" || {
    echo "ERROR: $target missing expected TeamIdentifier=${TEAM_ID}" >&2
    echo "$info" >&2
    exit 1
  }
  echo "$info" | grep -qE "flags=.*\(runtime\)" || {
    echo "ERROR: $target missing Hardened Runtime flag" >&2
    echo "$info" >&2
    exit 1
  }
  echo "$info" | grep -q "Timestamp=" || {
    echo "ERROR: $target missing secure Timestamp" >&2
    echo "$info" >&2
    exit 1
  }
  if [[ -n "$expected_id" ]]; then
    echo "$info" | grep -q "Identifier=${expected_id}" || {
      echo "ERROR: $target missing expected Identifier=${expected_id}" >&2
      echo "$info" >&2
      exit 1
    }
  fi
}

if [[ -n "$SIGN_IDENTITY" && "$SIGN_IDENTITY" != "-" ]]; then
  echo "==> Verifying Developer ID metadata, Hardened Runtime, and secure timestamps"
  verify_signed_binary "$RELEASE_APP/Contents/Helpers/session-manager-plugin"
  verify_signed_binary "$RELEASE_APP/Contents/Helpers/ssm-connect-proxy"
  verify_signed_binary "$RELEASE_APP" "$EXPECTED_BUNDLE_ID"
  if codesign -d --entitlements :- "$RELEASE_APP" 2>/dev/null | grep -q "com.apple.security.get-task-allow"; then
    echo "ERROR: $RELEASE_APP unexpectedly contains com.apple.security.get-task-allow" >&2
    exit 1
  fi
fi

mkdir -p "$DIST"
rm -f "$ZIP" "$ZIP.sha256"

if [[ "$NOTARIZE" == "1" ]]; then
  SUBMISSION_ZIP="$DIST/SSMConnect-${VERSION}-notary-submission.zip"
  rm -f "$SUBMISSION_ZIP"
  trap 'rm -f "$SUBMISSION_ZIP"' EXIT

  echo "==> Packaging temporary submission zip for Apple notarization"
  ditto -c -k --sequesterRsrc --keepParent "$RELEASE_APP" "$SUBMISSION_ZIP"

  echo "==> Submitting to Apple notarytool (waiting for Accepted status)"
  NOTARY_JSON=$(xcrun notarytool submit "$SUBMISSION_ZIP" \
    --key "$APPLE_NOTARY_KEY_PATH" \
    --key-id "$APPLE_NOTARY_KEY_ID" \
    --issuer "$APPLE_NOTARY_ISSUER_ID" \
    --wait \
    --output-format json)

  SUBMISSION_ID=$(printf '%s' "$NOTARY_JSON" | plutil -extract id raw -o - - 2>/dev/null || true)
  NOTARY_STATUS=$(printf '%s' "$NOTARY_JSON" | plutil -extract status raw -o - - 2>/dev/null || true)
  echo "    submission id: ${SUBMISSION_ID:-unknown}"
  echo "    status:        ${NOTARY_STATUS:-unknown}"

  if [[ "$NOTARY_STATUS" != "Accepted" ]]; then
    echo "ERROR: Apple notarization did not return Accepted (got: ${NOTARY_STATUS:-unknown})." >&2
    if [[ -n "$SUBMISSION_ID" ]]; then
      echo "==> Fetching notarytool log for ${SUBMISSION_ID}" >&2
      xcrun notarytool log "$SUBMISSION_ID" \
        --key "$APPLE_NOTARY_KEY_PATH" \
        --key-id "$APPLE_NOTARY_KEY_ID" \
        --issuer "$APPLE_NOTARY_ISSUER_ID" >&2 || true
    fi
    exit 1
  fi

  rm -f "$SUBMISSION_ZIP"

  echo "==> Stapling notarization ticket to $RELEASE_APP"
  xcrun stapler staple "$RELEASE_APP"
  xcrun stapler validate "$RELEASE_APP"

  echo "==> Running Gatekeeper assessment"
  spctl -a -t exec -vv "$RELEASE_APP"
fi

echo "==> Packaging final $ZIP (post-stapling ditto preserves bundle + signature + ticket)"
ditto -c -k --sequesterRsrc --keepParent "$RELEASE_APP" "$ZIP"

if [[ "$NOTARIZE" == "1" ]]; then
  echo "==> Round-trip verifying final distribution zip"
  VERIFY_DIR=$(mktemp -d)
  trap 'rm -rf "$VERIFY_DIR"' EXIT
  ditto -x -k "$ZIP" "$VERIFY_DIR"
  UNPACKED_APP="$VERIFY_DIR/$APP_NAME"
  codesign --verify --deep --strict --verbose=2 "$UNPACKED_APP"
  xcrun stapler validate "$UNPACKED_APP"
  spctl -a -t exec -vv "$UNPACKED_APP"
  rm -rf "$VERIFY_DIR"
  trap - EXIT
fi

SHA=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)
echo "$SHA  $(basename "$ZIP")" > "$ZIP.sha256"

echo ""
echo "==> Done."
echo "    version: $VERSION"
echo "    zip:     $ZIP"
echo "    sha256:  $SHA"
