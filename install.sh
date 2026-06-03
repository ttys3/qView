#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$SCRIPT_DIR/build"
APP_NAME="qView.app"
INSTALL_DIR="/Applications"

# Parse args
CLEAN=false
for arg in "$@"; do
    case $arg in
        --clean) CLEAN=true ;;
        *) echo "Unknown argument: $arg"; exit 1 ;;
    esac
done

# Require qmake so we link against a known Qt and can read its deployment target
if ! command -v qmake &>/dev/null; then
    echo "Error: qmake not found in PATH. Install Qt first (e.g. brew install qt)." >&2
    exit 1
fi

# macOS SDK
SDK_PATH=$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)

# MACOSX_DEPLOYMENT_TARGET from Qt mkspecs
QT_MKSPECS_DIR="$(qmake -query QT_HOST_DATA)/mkspecs"
DEPLOY_TARGET=$(grep -h 'QMAKE_MACOSX_DEPLOYMENT_TARGET' \
    "$QT_MKSPECS_DIR/qconfig.pri" \
    "$QT_MKSPECS_DIR/common/macx.conf" 2>/dev/null \
    | head -1 | sed 's/.*= *//')
if [[ -n "$DEPLOY_TARGET" ]]; then
    export MACOSX_DEPLOYMENT_TARGET="$DEPLOY_TARGET"
    echo "MACOSX_DEPLOYMENT_TARGET=$MACOSX_DEPLOYMENT_TARGET"
fi

if $CLEAN && [[ -d "$BUILD_DIR" ]]; then
    echo "Cleaning build directory..."
    rm -rf "$BUILD_DIR"
fi

echo "Configuring..."
cmake -B "$BUILD_DIR" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_SYSROOT="$SDK_PATH" \
    "$SCRIPT_DIR"

echo "Building..."
cmake --build "$BUILD_DIR" --config Release --parallel

APP_SRC="$BUILD_DIR/$APP_NAME"
if [[ ! -d "$APP_SRC" ]]; then
    echo "Build failed: $APP_SRC not found" >&2
    exit 1
fi

# Kill running instance before replacing
if pgrep -x "qView" &>/dev/null; then
    echo "Stopping running qView..."
    pkill -x "qView" || true
    sleep 0.5
fi

echo "Installing $APP_NAME to $INSTALL_DIR ..."
if [[ -e "$INSTALL_DIR/$APP_NAME" ]]; then
    # macOS App Management (TCC) blocks removing an existing app bundle in
    # /Applications unless the calling process has the "App Management"
    # permission. sudo does NOT bypass this. Detect and guide instead of
    # dumping "Operation not permitted" noise.
    if ! rm -rf "$INSTALL_DIR/$APP_NAME" 2>/dev/null; then
        echo "Error: cannot replace existing $INSTALL_DIR/$APP_NAME (blocked by macOS App Management)." >&2
        echo "  Do one of the following, then re-run this script:" >&2
        echo "    1. Drag $INSTALL_DIR/$APP_NAME to the Trash in Finder, or" >&2
        echo "    2. System Settings > Privacy & Security > App Management -> enable your terminal." >&2
        echo "  The freshly built app is ready at:" >&2
        echo "    $APP_SRC" >&2
        exit 1
    fi
fi
# NOTE: this app links against homebrew Qt (/opt/homebrew). It runs as long as
# that Qt is installed; it is intentionally NOT self-contained. Run macdeployqt
# manually if you ever need to hand it to a machine without Qt.
ditto "$APP_SRC" "$INSTALL_DIR/$APP_NAME"

INSTALLED_VERSION=$(defaults read "$INSTALL_DIR/$APP_NAME/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || echo "unknown")
echo "Done. Installed version: $INSTALLED_VERSION"
