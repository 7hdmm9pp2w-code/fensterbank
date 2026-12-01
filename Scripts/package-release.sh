#!/bin/bash
# Builds a universal Fensterbank.app and packs it for a GitHub release.
#
#   Scripts/package-release.sh
#
# Writes build/Package/Fensterbank-<version>.zip and its SHA-256 next to it.
# Public releases are signed ad hoc, so the signature names no person. Set
# FENSTERBANK_SIGNING_IDENTITY to sign with a certificate instead.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PACKAGE_DIR="${PROJECT_DIR}/build/Package"
VERSION="$(plutil -extract CFBundleShortVersionString raw "${PROJECT_DIR}/Configuration/Info.plist")"
ARCHIVE="${PACKAGE_DIR}/Fensterbank-${VERSION}.zip"

# The unpacked app stays in a temporary folder: a second Fensterbank.app lying in
# the project would register a second Finder extension with the same identifier.
BUILD_DIR="$(mktemp -d "${TMPDIR:-/private/tmp}/fensterbank-package.XXXXXX")"
trap 'rm -rf "${BUILD_DIR}"' EXIT

FENSTERBANK_UNIVERSAL=1 FENSTERBANK_SIGNING_IDENTITY="${FENSTERBANK_SIGNING_IDENTITY:--}" \
    "${SCRIPT_DIR}/build-app.sh" "${BUILD_DIR}"

APP="${BUILD_DIR}/Fensterbank.app"
for binary in "${APP}/Contents/MacOS/Fensterbank" \
    "${APP}/Contents/PlugIns/FensterbankFinderSync.appex/Contents/MacOS/FensterbankFinderSync"; do
    archs="$(lipo -archs "${binary}")"
    if [[ " ${archs} " != *" arm64 "* || " ${archs} " != *" x86_64 "* ]]; then
        echo "error: ${binary##*/} is not universal (${archs})" >&2
        exit 1
    fi
done

# A public release must not carry the builder's home folder, for example in a
# build path left behind in a binary.
if LC_ALL=C grep -r -a -F -l -- "${HOME}/" "${APP}" >&2; then
    echo "error: the files above contain the home folder path; nothing was packed" >&2
    exit 1
fi

mkdir -p "${PACKAGE_DIR}"
rm -f "${ARCHIVE}" "${ARCHIVE}.sha256"
# ditto keeps the bundle's signature and extended attributes intact.
ditto -c -k --sequesterRsrc --keepParent "${APP}" "${ARCHIVE}"
(cd "${PACKAGE_DIR}" && shasum -a 256 "$(basename "${ARCHIVE}")" > "$(basename "${ARCHIVE}").sha256")

echo "Packed ${ARCHIVE}"
cat "${ARCHIVE}.sha256"
