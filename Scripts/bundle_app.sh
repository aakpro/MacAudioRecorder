#!/usr/bin/env bash
# Builds build/InternalSoundRecorder.app: universal, signed (ad-hoc by default, or SIGNING_IDENTITY). Fails loudly instead of falling back.
set -euo pipefail
cd "$(dirname "$0")/.."
export TOOLCHAINS=default

SWIFT=(xcrun --toolchain XcodeDefault swift)
APP_NAME="InternalSoundRecorder"
BUNDLE_DIR="build/${APP_NAME}.app"
ARCHS=(--arch arm64 --arch x86_64)
LINK_FLAGS=(-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Resources/Info.plist)
LINK_FLAGS+=(-Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$(xcrun --sdk macosx --show-sdk-version)")

mkdir -p build
echo "==> Building ${APP_NAME} (arm64 + x86_64)..."
if ! "${SWIFT[@]}" build -c release "${ARCHS[@]}" "${LINK_FLAGS[@]}" > build/build.log 2>&1; then
    grep -E 'error:' build/build.log | sort -u | head -20 || true
    echo "==> Build failed. Full log: build/build.log" >&2
    exit 1
fi
BIN_DIR=$("${SWIFT[@]}" build -c release "${ARCHS[@]}" --show-bin-path)

rm -rf "${BUNDLE_DIR}"
mkdir -p "${BUNDLE_DIR}/Contents/MacOS" "${BUNDLE_DIR}/Contents/Resources"
cp "${BIN_DIR}/${APP_NAME}" "${BUNDLE_DIR}/Contents/MacOS/${APP_NAME}"
chmod +x "${BUNDLE_DIR}/Contents/MacOS/${APP_NAME}"
cp Resources/AppIcon.icns "${BUNDLE_DIR}/Contents/Resources/AppIcon.icns"
cp Resources/Info.plist "${BUNDLE_DIR}/Contents/Info.plist"
printf 'APPL????' > "${BUNDLE_DIR}/Contents/PkgInfo"

SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
codesign --force --deep --sign "${SIGNING_IDENTITY}" "${BUNDLE_DIR}" 2>> build/build.log
codesign --verify --deep --strict "${BUNDLE_DIR}"
echo "==> ${BUNDLE_DIR} ($(lipo -archs "${BUNDLE_DIR}/Contents/MacOS/${APP_NAME}"))"
