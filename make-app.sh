#!/bin/zsh
# 将 SnowTale.app 编译打包为通用二进制（macOS 13.0+，Apple Silicon + Intel）到 ~/Applications（或 $1 指定的目录）。
# 双击 SnowTale.app 就开始下雪；菜单栏 ❄︎ 图标可打开控制面板。
set -euo pipefail

DEST="${1:-$HOME/Applications}"
mkdir -p "$DEST"
DEST="$(cd "$DEST" && pwd -P)"
APP="$DEST/SnowTale.app"
cd "$(dirname "$0")"

BUILD_DIR="$(mktemp -d "$DEST/.snowtale-build.XXXXXXXX")"
trap 'rm -rf -- "$BUILD_DIR"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
STAGED_APP="$BUILD_DIR/SnowTale.app"
mkdir -p "$STAGED_APP/Contents/MacOS" "$STAGED_APP/Contents/Resources/Music"
cp -R Resources/. "$STAGED_APP/Contents/Resources/"

for arch in arm64 x86_64; do
    /usr/bin/xcrun swiftc -O -target "$arch-apple-macos13.0" -Xlinker -dead_strip Sources/*.swift -o "$BUILD_DIR/$arch"
done
EXECUTABLE="$STAGED_APP/Contents/MacOS/WinterIsComing"
/usr/bin/xcrun lipo -create -output "$EXECUTABLE" "$BUILD_DIR/arm64" "$BUILD_DIR/x86_64"
/usr/bin/xcrun strip -x "$EXECUTABLE"

if [ -d "assets/music" ]; then
    cp assets/music/*.mp3 "$STAGED_APP/Contents/Resources/Music/"
fi
if [ -f "assets/AppIcon.icns" ]; then
    cp "assets/AppIcon.icns" "$STAGED_APP/Contents/Resources/AppIcon.icns"
fi
if [ -f "assets/screensaver_bg.jpg" ]; then
    cp "assets/screensaver_bg.jpg" "$STAGED_APP/Contents/Resources/screensaver_bg.jpg"
fi

cat > "$STAGED_APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key>
	<string>SnowTale</string>
	<key>CFBundleDisplayName</key>
	<string>SnowTale</string>
	<key>CFBundleExecutable</key>
	<string>WinterIsComing</string>
	<key>CFBundleIdentifier</key>
	<string>com.snowtale.desktop</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleShortVersionString</key>
	<string>1.6.0</string>
	<key>CFBundleVersion</key>
	<string>1.6.0</string>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>LSMinimumSystemVersion</key>
	<string>13.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSHighResolutionCapable</key>
	<true/>
</dict>
</plist>
PLIST

if [[ -n "${SNOWTALE_SIGN_IDENTITY:-}" ]]; then
    /usr/bin/codesign --force --options runtime --timestamp --sign "$SNOWTALE_SIGN_IDENTITY" "$STAGED_APP"
else
    /usr/bin/codesign --force --timestamp=none --sign - "$STAGED_APP"
fi
/usr/bin/codesign --verify --deep --strict "$STAGED_APP"

if [[ -L "$APP" || ( -e "$APP" && ! -d "$APP" ) ]]; then
    echo "The app output path is already occupied: $APP" >&2
    exit 1
fi
if [[ -d "$APP" ]]; then
    # 原子交换两个应用目录，使现有应用在完整构建并验签后才被替换。
    /usr/bin/xcrun swift - "$STAGED_APP" "$APP" <<'SWIFT'
import Darwin

let arguments = CommandLine.arguments
if renamex_np(arguments[1], arguments[2], UInt32(RENAME_SWAP)) != 0 {
    perror("Could not replace the existing SnowTale.app")
    exit(1)
}
SWIFT
else
    mv "$STAGED_APP" "$DEST/"
fi

echo "Built universal app for macOS 13.0+ (Apple Silicon and Intel): $APP"
