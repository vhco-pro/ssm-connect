#!/usr/bin/env bash
# Copyright (c) 2026 VH & Co BV. Licensed under the Apache License 2.0. See LICENSE for details.
set -euo pipefail

setup() {
  for var in P12_BASE64 P12_PASSWORD NOTARY_P8_BASE64 NOTARY_KEY_ID NOTARY_ISSUER_ID APPLE_TEAM_ID; do
    if [ -z "${!var:-}" ]; then
      echo "::error::Missing required signing/notarization input: ${var}"
      exit 1
    fi
  done

  KEYCHAIN_PATH="${RUNNER_TEMP}/ssm-connect-signing.keychain-db"
  P12_PATH="${RUNNER_TEMP}/developer-id.p12"
  NOTARY_KEY_PATH="${RUNNER_TEMP}/AuthKey.p8"
  KEYCHAIN_PASS=$(openssl rand -base64 32 | tr -d '\n')

  # Save original user keychain search list for unconditional cleanup
  security list-keychains -d user | sed 's/^[[:space:]]*"\(.*\)"$/\1/' > "${RUNNER_TEMP}/orig-keychains.txt"

  # Decode certificate and notarization key with owner-only permissions
  umask 077
  printf '%s' "${P12_BASE64}" | base64 --decode > "${P12_PATH}"
  printf '%s' "${NOTARY_P8_BASE64}" | base64 --decode > "${NOTARY_KEY_PATH}"

  security create-keychain -p "${KEYCHAIN_PASS}" "${KEYCHAIN_PATH}"
  security set-keychain-settings -lut 21600 "${KEYCHAIN_PATH}"
  security unlock-keychain -p "${KEYCHAIN_PASS}" "${KEYCHAIN_PATH}"
  security import "${P12_PATH}" -k "${KEYCHAIN_PATH}" -P "${P12_PASSWORD}" -f pkcs12 -T /usr/bin/codesign -T /usr/bin/security
  security set-key-partition-list -S apple-tool:,apple: -s -k "${KEYCHAIN_PASS}" "${KEYCHAIN_PATH}"

  # Add temporary keychain to user search list
  ORIG_KEYCHAINS=()
  while IFS= read -r kc; do
    [ -n "${kc}" ] && ORIG_KEYCHAINS+=("${kc}")
  done < "${RUNNER_TEMP}/orig-keychains.txt"
  security list-keychains -d user -s "${KEYCHAIN_PATH}" "${ORIG_KEYCHAINS[@]}"

  # Delete decoded .p12 now that it is imported into the temporary keychain
  rm -f "${P12_PATH}"

  # Resolve the exact Developer ID Application identity for the expected Team ID
  SIGN_IDENTITY=$(security find-identity -v -p codesigning "${KEYCHAIN_PATH}" \
    | grep "Developer ID Application:.*(${APPLE_TEAM_ID})" \
    | head -n 1 \
    | sed -E 's/.*"([^"]+)".*/\1/' || true)

  if [ -z "${SIGN_IDENTITY}" ]; then
    echo "::error::No Developer ID Application signing identity found for Team ID ${APPLE_TEAM_ID}"
    security find-identity -v -p codesigning "${KEYCHAIN_PATH}" || true
    exit 1
  fi

  echo "Resolved signing identity: ${SIGN_IDENTITY}"
  echo "identity=${SIGN_IDENTITY}" >> "${GITHUB_OUTPUT}"
  echo "notary_key_path=${NOTARY_KEY_PATH}" >> "${GITHUB_OUTPUT}"
}

cleanup() {
  if [ -f "${RUNNER_TEMP}/orig-keychains.txt" ]; then
    ORIG_KEYCHAINS=()
    while IFS= read -r kc; do
      [ -n "${kc}" ] && ORIG_KEYCHAINS+=("${kc}")
    done < "${RUNNER_TEMP}/orig-keychains.txt"
    if [ "${#ORIG_KEYCHAINS[@]}" -gt 0 ]; then
      security list-keychains -d user -s "${ORIG_KEYCHAINS[@]}" || true
    fi
  fi
  security delete-keychain "${RUNNER_TEMP}/ssm-connect-signing.keychain-db" 2>/dev/null || true
  rm -f "${RUNNER_TEMP}/developer-id.p12" "${RUNNER_TEMP}/AuthKey.p8" "${RUNNER_TEMP}/orig-keychains.txt"
}

case "${1:-}" in
  setup) setup ;;
  cleanup) cleanup ;;
  *) echo "Usage: $0 setup|cleanup" >&2; exit 2 ;;
esac
