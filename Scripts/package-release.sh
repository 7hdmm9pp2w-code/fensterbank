#!/bin/bash
# Builds a universal Fensterbank.app and packs it for a GitHub release.
#
#   Scripts/package-release.sh
#
# Writes build/Package/Fensterbank-<version>.zip and its SHA-256 next to it.
# Signing follows Scripts/build-app.sh (FENSTERBANK_SIGNING_IDENTITY).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PACKAGE_DIR="${PROJECT_DIR}/build/Package"
VERSION="$(plutil -extract CFBundleShortVersionString raw "${PROJECT_DIR}/Configuration/Info.plist")"
ARCHIVE="${PACKAGE_DIR}/Fensterbank-${VERSION}.zip"

FENSTERBANK_UNIVERSAL=1 "${SCRIPT_DIR}/build-app.sh" "${PACKAGE_DIR}"

APP="${PACKAGE_DIR}/Fensterbank.app"
for binary in "${APP}/Contents/MacOS/Fensterbank" \
    "${APP}/Contents/PlugIns/FensterbankFinderSync.appex/Contents/MacOS/FensterbankFinderSync"; do
    lipo -verify_arch arm64 x86_64 "${binary}"
done

rm -f "${ARCHIVE}" "${ARCHIVE}.sha256"
# ditto keeps the bundle's signature and extended attributes intact.
ditto -c -k --sequesterRsrc --keepParent "${APP}" "${ARCHIVE}"
(cd "${PACKAGE_DIR}" && shasum -a 256 "$(basename "${ARCHIVE}")" > "$(basename "${ARCHIVE}").sha256")

echo "Packed ${ARCHIVE}"
cat "${ARCHIVE}.sha256"
