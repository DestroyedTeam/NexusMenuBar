#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

APP_NAME="Nexus Menu Bar"
BUNDLE_NAME="${APP_NAME}.app"
EXECUTABLE_NAME="NexusMenuBar"
MCP_EXECUTABLE_NAME="nexus-menubar-mcp"
BUNDLE_ID="dev.nexus.menubar"
SHORT_VERSION="${NEXUS_VERSION:-0.0.0.1}"
BUILD_VERSION="${NEXUS_BUILD:-1}"
INSTALL_TO_APPLICATIONS=1

for arg in "$@"; do
    case "${arg}" in
        --no-install)
            INSTALL_TO_APPLICATIONS=0
            ;;
        --version=*)
            SHORT_VERSION="${arg#--version=}"
            ;;
        --build=*)
            BUILD_VERSION="${arg#--build=}"
            ;;
    esac
done

ICNS_PATH="${REPO_ROOT}/assets/NexusMenuBar.icns"
DIST_DIR="${REPO_ROOT}/dist"
DIST_APP="${DIST_DIR}/${BUNDLE_NAME}"
INSTALL_DIR="/Applications"
INSTALL_APP="${INSTALL_DIR}/${BUNDLE_NAME}"
LOCAL_BIN_DIR="${HOME}/.local/bin"

echo "==> [1/6] Generating app icon (if missing)..."
if [[ ! -s "${ICNS_PATH}" ]]; then
    python3 "${SCRIPT_DIR}/generate-icon.py"
fi

echo "==> [2/6] Building ${EXECUTABLE_NAME} and ${MCP_EXECUTABLE_NAME} (release, arm64)..."
cd "${REPO_ROOT}"
swift build -c release --arch arm64 --product "${EXECUTABLE_NAME}"
swift build -c release --arch arm64 --product "${MCP_EXECUTABLE_NAME}"
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"
BUILT_BINARY="${BIN_DIR}/${EXECUTABLE_NAME}"
BUILT_MCP_BINARY="${BIN_DIR}/${MCP_EXECUTABLE_NAME}"

if [[ ! -x "${BUILT_BINARY}" ]]; then
    echo "Error: Built executable not found at ${BUILT_BINARY}" >&2
    exit 1
fi
if [[ ! -x "${BUILT_MCP_BINARY}" ]]; then
    echo "Error: Built MCP executable not found at ${BUILT_MCP_BINARY}" >&2
    exit 1
fi

echo "==> [3/6] Assembling ${DIST_APP}..."
rm -rf "${DIST_APP}"
mkdir -p "${DIST_APP}/Contents/MacOS" "${DIST_APP}/Contents/Resources/bin"

cp -p "${BUILT_BINARY}" "${DIST_APP}/Contents/MacOS/${EXECUTABLE_NAME}"
chmod +x "${DIST_APP}/Contents/MacOS/${EXECUTABLE_NAME}"

cp -p "${BUILT_MCP_BINARY}" "${DIST_APP}/Contents/Resources/bin/${MCP_EXECUTABLE_NAME}"
chmod +x "${DIST_APP}/Contents/Resources/bin/${MCP_EXECUTABLE_NAME}"

cp -p "${ICNS_PATH}" "${DIST_APP}/Contents/Resources/NexusMenuBar.icns"

cat > "${DIST_APP}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${EXECUTABLE_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>NexusMenuBar</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${SHORT_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_VERSION}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSAccessibilityUsageDescription</key>
    <string>Nexus Menu Bar uses Accessibility to inspect live macOS menu bar items and activate hidden menu bar icons when you click them.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Nexus Menu Bar uses Apple Events only when you explicitly request quitting a conflicting menu bar manager or revealing your layout file in Finder.</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "==> [4/6] Code signing MCP helper and app bundle (without --options runtime so MenuBarClientCore loads cleanly)..."
SIGNING_IDENTITY="-"
IDENTITIES_OUTPUT="$(security find-identity -v -p codesigning 2>/dev/null || true)"
if echo "${IDENTITIES_OUTPUT}" | grep -q '"Nexus Local Development"'; then
    SIGNING_IDENTITY="Nexus Local Development"
elif echo "${IDENTITIES_OUTPUT}" | grep -q '"RWI Local Development"'; then
    SIGNING_IDENTITY="RWI Local Development"
fi

echo "    Using signing identity: ${SIGNING_IDENTITY}"
# Sign embedded MCP binary FIRST, then sign the outer .app bundle.
# Intentionally omit --options runtime so dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore")
# does not fail under Hardened Runtime library validation.
codesign --force --sign "${SIGNING_IDENTITY}" "${DIST_APP}/Contents/Resources/bin/${MCP_EXECUTABLE_NAME}"
codesign --force --deep --sign "${SIGNING_IDENTITY}" "${DIST_APP}"
codesign --verify --deep --strict "${DIST_APP}"

if [[ "${INSTALL_TO_APPLICATIONS}" -eq 0 ]]; then
    echo "==> Done! Assembled and signed bundle (--no-install): ${DIST_APP}"
    exit 0
fi

echo "==> [5/6] Atomically installing to ${INSTALL_APP}..."
STAGING_APP="${INSTALL_DIR}/.${BUNDLE_NAME}.staging.$$"
BACKUP_APP="${INSTALL_DIR}/.${BUNDLE_NAME}.backup.$$"
MCP_LINK_TMP=""

cleanup_staging() {
    rm -rf "${STAGING_APP}" 2>/dev/null || true
    if [[ -n "${MCP_LINK_TMP}" ]]; then
        rm -f "${MCP_LINK_TMP}" 2>/dev/null || true
    fi
}
trap cleanup_staging EXIT

ditto "${DIST_APP}" "${STAGING_APP}"
codesign --verify --deep --strict "${STAGING_APP}"

if [[ -e "${INSTALL_APP}" ]]; then
    mv "${INSTALL_APP}" "${BACKUP_APP}"
    if mv "${STAGING_APP}" "${INSTALL_APP}"; then
        rm -rf "${BACKUP_APP}"
    else
        echo "Error: Swap failed, restoring previous installation..." >&2
        mv "${BACKUP_APP}" "${INSTALL_APP}" || true
        exit 1
    fi
else
    mv "${STAGING_APP}" "${INSTALL_APP}"
fi

codesign --verify --deep --strict "${INSTALL_APP}"

echo "==> [6/6] Atomically symlinking ${MCP_EXECUTABLE_NAME} into ${LOCAL_BIN_DIR}..."
mkdir -p "${LOCAL_BIN_DIR}"
MCP_TARGET="${INSTALL_APP}/Contents/Resources/bin/${MCP_EXECUTABLE_NAME}"
MCP_LINK="${LOCAL_BIN_DIR}/${MCP_EXECUTABLE_NAME}"
MCP_LINK_TMP="${LOCAL_BIN_DIR}/.${MCP_EXECUTABLE_NAME}.link.$$"
ln -s "${MCP_TARGET}" "${MCP_LINK_TMP}"
mv -f "${MCP_LINK_TMP}" "${MCP_LINK}"
MCP_LINK_TMP=""

echo "==> Done! Installed and verified: ${INSTALL_APP}"
echo "    MCP server symlink: ${MCP_LINK} -> ${MCP_TARGET}"
