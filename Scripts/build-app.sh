#!/bin/bash
# Builds Fensterbank.app with its Finder extension.
#
#   Scripts/build-app.sh [output-dir]
#
# FENSTERBANK_SIGNING_IDENTITY  codesign identity (default: the first one installed;
#                               "-" signs ad hoc, as public releases do)
# FENSTERBANK_UNIVERSAL=1       build for Apple silicon and Intel

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUTPUT_DIR="${1:-${PROJECT_DIR}/build/Release}"
UNIVERSAL="${FENSTERBANK_UNIVERSAL:-0}"

PRODUCT="Fensterbank"
APP_NAME="${PRODUCT}.app"
BUNDLE_ID="io.github.7hdmm9pp2w-code.fensterbank"
EXTENSION="FensterbankFinderSync"
MINIMUM_MACOS="14.0"

SIGNING_IDENTITY="${FENSTERBANK_SIGNING_IDENTITY:-${ASWAS_SIGNING_IDENTITY:-}}"
if [[ -z "${SIGNING_IDENTITY}" ]]; then
    # A certificate keeps macOS privacy grants (Finder Automation, Accessibility)
    # across rebuilds. An ad-hoc signature changes with every build, so macOS asks
    # again each time. Fall back to it only when no certificate is installed.
    SIGNING_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
        | awk '/^ *[0-9]+\) [0-9A-F]{40} /{print $2; exit}')"
    SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
fi

FINAL_APP="${OUTPUT_DIR}/${APP_NAME}"
mkdir -p "${OUTPUT_DIR}"
# Stage outside file-provider-backed project folders. Some providers may
# re-attach Finder metadata immediately after `xattr -cr`, which codesign
# correctly rejects as resource-fork detritus.
STAGING_ROOT="${TMPDIR:-/private/tmp}"
STAGING_DIR="$(mktemp -d "${STAGING_ROOT%/}/fensterbank-stage.XXXXXX")"
trap 'rm -rf "${STAGING_DIR}"' EXIT
STAGED_APP="${STAGING_DIR}/${APP_NAME}"
STAGED_EXTENSION="${STAGED_APP}/Contents/PlugIns/${EXTENSION}.appex"

if [[ "${UNIVERSAL}" == "1" ]]; then
    ARCHS=(arm64 x86_64)
    SWIFT_ARCH_FLAGS=(--arch arm64 --arch x86_64)
else
    ARCHS=("$(uname -m)")
    SWIFT_ARCH_FLAGS=()
fi

# --- The app -------------------------------------------------------------------
swift build --package-path "${PROJECT_DIR}" -c release --product "${PRODUCT}" ${SWIFT_ARCH_FLAGS[@]+"${SWIFT_ARCH_FLAGS[@]}"}
BIN_PATH="$(swift build --package-path "${PROJECT_DIR}" -c release ${SWIFT_ARCH_FLAGS[@]+"${SWIFT_ARCH_FLAGS[@]}"} --show-bin-path)"

mkdir -p "${STAGED_APP}/Contents/MacOS" "${STAGED_APP}/Contents/Resources/Scripts"
cp "${BIN_PATH}/${PRODUCT}" "${STAGED_APP}/Contents/MacOS/${PRODUCT}"
# Debug symbol entries name every object file by its absolute build path, which
# includes the builder's home folder. They are not needed to run the app.
strip -S "${STAGED_APP}/Contents/MacOS/${PRODUCT}"
cp "${PROJECT_DIR}/Configuration/Info.plist" "${STAGED_APP}/Contents/Info.plist"
printf 'APPL????' > "${STAGED_APP}/Contents/PkgInfo"
cp "${PROJECT_DIR}/Sources/AswasCore/Resources/Scripts/"*.applescript \
    "${STAGED_APP}/Contents/Resources/Scripts/"
for localization in en zh-Hans de; do
    cp -R "${PROJECT_DIR}/Sources/AswasCore/Resources/${localization}.lproj" \
        "${STAGED_APP}/Contents/Resources/"
done
# The MIT licence of aswas and Fensterbank travels with every copy.
cp "${PROJECT_DIR}/LICENSE" "${STAGED_APP}/Contents/Resources/LICENSE.txt"
xcrun actool "${PROJECT_DIR}/Assets/AppIcon/AppIcon.xcassets" \
    --compile "${STAGED_APP}/Contents/Resources" \
    --platform macosx \
    --minimum-deployment-target "${MINIMUM_MACOS}" \
    --app-icon AppIcon \
    --output-partial-info-plist "${STAGING_DIR}/asset-info.plist" > /dev/null

# --- The Finder extension ------------------------------------------------------
# SwiftPM cannot build an .appex, so swiftc compiles it with the extension entry
# point. It shares the command and list types with the app.
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
EXTENSION_SOURCES=("${PROJECT_DIR}/FinderSync/"*.swift "${PROJECT_DIR}/Sources/FensterbankShared/"*.swift)
EXTENSION_SLICES=()
for arch in "${ARCHS[@]}"; do
    slice="${STAGING_DIR}/${EXTENSION}-${arch}"
    xcrun swiftc \
        -O -whole-module-optimization -parse-as-library -swift-version 6 \
        -module-name "${EXTENSION}" \
        -target "${arch}-apple-macos${MINIMUM_MACOS}" \
        -sdk "${SDK_PATH}" \
        -application-extension \
        -framework AppKit -framework FinderSync \
        -Xlinker -e -Xlinker _NSExtensionMain \
        -o "${slice}" \
        "${EXTENSION_SOURCES[@]}"
    EXTENSION_SLICES+=("${slice}")
done
mkdir -p "${STAGED_EXTENSION}/Contents/MacOS" "${STAGED_EXTENSION}/Contents/Resources"
lipo -create "${EXTENSION_SLICES[@]}" -output "${STAGED_EXTENSION}/Contents/MacOS/${EXTENSION}"
cp "${PROJECT_DIR}/FinderSync/Info.plist" "${STAGED_EXTENSION}/Contents/Info.plist"
for key in CFBundleShortVersionString CFBundleVersion; do
    plutil -replace "${key}" -string \
        "$(plutil -extract "${key}" raw "${STAGED_APP}/Contents/Info.plist")" \
        "${STAGED_EXTENSION}/Contents/Info.plist"
done
printf 'XPC!????' > "${STAGED_EXTENSION}/Contents/PkgInfo"
for localization in en de; do
    cp -R "${PROJECT_DIR}/FinderSync/${localization}.lproj" "${STAGED_EXTENSION}/Contents/Resources/"
done

dot_clean -m "${STAGED_APP}"
xattr -cr "${STAGED_APP}"

# --- Signing: the extension first, then the app around it ----------------------
# No --deep: it would sign the extension again with the app's entitlements.
codesign --force --options runtime --timestamp=none \
    --entitlements "${PROJECT_DIR}/FinderSync/FinderSync.entitlements" \
    --sign "${SIGNING_IDENTITY}" "${STAGED_EXTENSION}"
codesign --force --options runtime --timestamp=none \
    --entitlements "${PROJECT_DIR}/Configuration/Fensterbank.entitlements" \
    --sign "${SIGNING_IDENTITY}" "${STAGED_APP}"

# Replace the previous build in place. A second copy elsewhere would register a
# second Finder extension with the same identifier.
if [[ -d "${FINAL_APP}" ]]; then
    rm -rf "${FINAL_APP}"
fi
mv "${STAGED_APP}" "${FINAL_APP}"
xattr -cr "${FINAL_APP}"

codesign --verify --deep --strict --verbose=2 "${FINAL_APP}"
plutil -lint "${FINAL_APP}/Contents/Info.plist" "${FINAL_APP}/Contents/PlugIns/${EXTENSION}.appex/Contents/Info.plist"

echo "Built ${FINAL_APP}"
echo "Signed with: ${SIGNING_IDENTITY/#-/ad hoc}"
