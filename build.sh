#!/usr/bin/env bash
# Builds "build/Browser Picker.app".
#   ./build.sh           build only
#   ./build.sh install   build, copy to ~/Applications, register URL handler + Services, launch
# Environment:
#   UNIVERSAL=1      arm64 + x86_64 binary (needs a working Xcode, as on CI)
#   VERSION=1.2.0    sets CFBundleShortVersionString
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Browser Picker"
EXEC="BrowserPicker"
APP="build/${APP_NAME}.app"

# Fall back to the Command Line Tools when the selected Xcode cannot run.
if ! xcrun --find swiftc >/dev/null 2>&1; then
  export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi

BUILD_ARGS=(-c release)
if [[ "${UNIVERSAL:-}" == "1" ]]; then
  BUILD_ARGS+=(--arch arm64 --arch x86_64)
fi

swift build "${BUILD_ARGS[@]}" --product "$EXEC"
BIN="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)/$EXEC"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$EXEC"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
if [[ -n "${VERSION:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
  DEST="$HOME/Applications/${APP_NAME}.app"
  mkdir -p "$HOME/Applications"
  pkill -x "$EXEC" 2>/dev/null || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
  /System/Library/CoreServices/pbs -update
  open "$DEST"
  echo "Installed $DEST"
  echo "Next: menu bar globe icon → Set as Default Browser"
fi
