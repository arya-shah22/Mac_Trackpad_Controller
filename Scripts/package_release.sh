#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
BUILD_ROOT="/tmp/TrackControlReleaseBuild"
STAGING_DIR="${BUILD_ROOT}/dmg_staging"
VERSION="1.0.0"
APP_NAME="TrackControl.app"
DMG_NAME="TrackControl-${VERSION}-arm64.dmg"

echo "==> Cleaning previous build & dist directories..."
rm -rf "${DIST_DIR}" "${BUILD_ROOT}"
mkdir -p "${DIST_DIR}" "${STAGING_DIR}" "${BUILD_ROOT}/home/Library/Logs" "${BUILD_ROOT}/modcache"

SWIFT_PLUGIN_FLAGS='$(inherited) -Xfrontend -plugin-path -Xfrontend $(TOOLCHAIN_DIR)/usr/lib/swift/host/plugins -Xfrontend -plugin-path -Xfrontend $(PLATFORM_DIR)/Developer/usr/lib/swift/host/plugins -Xfrontend -in-process-plugin-server-path -Xfrontend $(TOOLCHAIN_DIR)/usr/lib/swift/host/libSwiftInProcPluginServer.dylib'

echo "==> Building Release ARM64 ${APP_NAME}..."
HOME="${BUILD_ROOT}/home" TMPDIR="/tmp" xcodebuild build \
  -project "${ROOT_DIR}/TrackControl.xcodeproj" \
  -scheme TrackControl \
  -configuration Release \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath "${BUILD_ROOT}/derived" \
  CLANG_MODULE_CACHE_PATH="${BUILD_ROOT}/modcache" \
  OTHER_SWIFT_FLAGS="${SWIFT_PLUGIN_FLAGS}"

BUILT_APP="${BUILD_ROOT}/derived/Build/Products/Release/${APP_NAME}"
if [[ ! -d "${BUILT_APP}" ]]; then
  echo "ERROR: Expected built app at ${BUILT_APP}" >&2
  exit 1
fi

cp -R "${BUILT_APP}" "${DIST_DIR}/${APP_NAME}"

# Optional Developer ID signing when credentials are supplied externally
if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
  echo "==> Signing with Developer ID Application (Hardened Runtime)..."
  codesign --force --deep --options runtime --timestamp \
    --entitlements "${ROOT_DIR}/TrackControl/Resources/TrackControl.entitlements" \
    --sign "${DEVELOPER_ID_APPLICATION}" \
    "${DIST_DIR}/${APP_NAME}"
else
  echo "==> No DEVELOPER_ID_APPLICATION provided; keeping locally testable ad-hoc build."
  codesign --verify --verbose=2 "${DIST_DIR}/${APP_NAME}" || true
fi

echo "==> Verifying ARM64 binary & metadata..."
file "${DIST_DIR}/${APP_NAME}/Contents/MacOS/TrackControl"
lipo -archs "${DIST_DIR}/${APP_NAME}/Contents/MacOS/TrackControl"
/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${DIST_DIR}/${APP_NAME}/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "${DIST_DIR}/${APP_NAME}/Contents/Info.plist"

echo "==> Creating ${DMG_NAME}..."
cp -R "${DIST_DIR}/${APP_NAME}" "${STAGING_DIR}/${APP_NAME}"
ln -s /Applications "${STAGING_DIR}/Applications"
RAW_DMG="${BUILD_ROOT}/raw.dmg"
hdiutil makehybrid -hfs -hfs-volume-name "TrackControl ${VERSION}" -o "${RAW_DMG}" "${STAGING_DIR}"
hdiutil convert "${RAW_DMG}" -format UDZO -o "${DIST_DIR}/${DMG_NAME}"
hdiutil verify "${DIST_DIR}/${DMG_NAME}"

echo "==> Release artifacts created:"
ls -lh "${DIST_DIR}"
