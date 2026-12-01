#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
LOCAL_BUILD=false
if [[ "${1:-}" == "--local" ]]; then
    LOCAL_BUILD=true
    shift
fi
if [[ $# -gt 1 || "${1:-}" == -* ]]; then
    echo "Usage: bash make-dmg.sh [--local] [output directory]" >&2
    exit 2
fi

if "$LOCAL_BUILD"; then
    unset SNOWTALE_SIGN_IDENTITY
    DMG_NAME="SnowTale-local.dmg"
else
    : "${SNOWTALE_SIGN_IDENTITY:?Set SNOWTALE_SIGN_IDENTITY to a Developer ID Application identity}"
    : "${SNOWTALE_NOTARY_PROFILE:?Set SNOWTALE_NOTARY_PROFILE to the notarization keychain profile}"
    DMG_NAME="SnowTale.dmg"
fi

OUTPUT_DIR="${1:-$PROJECT_DIR}"
mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd -P)"
DMG_FINAL="$OUTPUT_DIR/$DMG_NAME"
if [[ -L "$DMG_FINAL" || ( -e "$DMG_FINAL" && ! -f "$DMG_FINAL" ) ]]; then
    echo "The DMG output path is already occupied: $DMG_FINAL" >&2
    exit 1
fi

WORK_DIR="$(mktemp -d "$OUTPUT_DIR/.snowtale-dmg.XXXXXXXX")"
MOUNT_DIR="$WORK_DIR/mount"
STAGING="$WORK_DIR/staging"
STAGED_DMG="$WORK_DIR/$DMG_NAME"
RW_DMG="$WORK_DIR/read-write.dmg"
BG_PNG="$STAGING/.background/bg.png"
DEVELOPER_ID_REQUIREMENT='=anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'

cleanup() {
    local result=$?
    if [[ -d "$MOUNT_DIR" && "$(/usr/bin/stat -f '%d' "$MOUNT_DIR")" != "$(/usr/bin/stat -f '%d' "$WORK_DIR")" ]]; then
        if ! /usr/bin/hdiutil detach "$MOUNT_DIR" >/dev/null; then
            echo "Could not detach the build image. Its temporary directory was preserved: $WORK_DIR" >&2
            exit 1
        fi
    fi
    rm -rf -- "$WORK_DIR"
    exit "$result"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

/bin/zsh "$PROJECT_DIR/make-app.sh" "$STAGING"
if ! "$LOCAL_BUILD"; then
    /usr/bin/codesign --verify --deep --strict -R "$DEVELOPER_ID_REQUIREMENT" "$STAGING/SnowTale.app"
fi
mkdir -p "$STAGING/.background" "$MOUNT_DIR"

# 1. 使用 Swift + CoreGraphics 绘制精致高分 DMG 安装引导背景图 (720x460 @2x)
{
cat "$PROJECT_DIR/Sources/Localization.swift"
cat <<'SWIFT'
import Cocoa

let outPath = CommandLine.arguments[1]
let resources = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let language = ProcessInfo.processInfo.environment["SNOWTALE_LANGUAGE"] ?? "en"
let localization = LocalizationCatalog(resources: resources, preferences: [language])
let localBuild = CommandLine.arguments[3] == "true"
let W: CGFloat = 720
let H: CGFloat = 460
let scale: CGFloat = 2

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])!
}

let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: Int(W * scale), height: Int(H * scale),
                          bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("CGContext failed")
}
ctx.scaleBy(x: scale, y: scale)

// 深蓝极光夜空渐变背景
if let grad = CGGradient(colorsSpace: cs,
                         colors: [rgba(0.06, 0.10, 0.22), rgba(0.10, 0.17, 0.34), rgba(0.07, 0.11, 0.23)] as CFArray,
                         locations: [0.0, 0.5, 1.0]) {
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: H), end: CGPoint(x: W, y: 0), options: [])
}

// 柔和极光与暖金氛围光晕
func glow(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ col: CGColor) {
    if let g = CGGradient(colorsSpace: cs, colors: [col, rgba(0, 0, 0, 0)] as CFArray, locations: [0, 1]) {
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
                               endCenter: CGPoint(x: cx, y: cy), endRadius: r, options: [])
    }
}
glow(185, 250, 220, rgba(0.24, 0.72, 0.96, 0.22))
glow(535, 250, 220, rgba(0.98, 0.76, 0.34, 0.18))

// 散落雪点装饰
var s: UInt64 = 12252026
func rnd(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
    s = s &* 6364136223846793005 &+ 1442695040888963407
    return lo + (hi - lo) * (CGFloat((s >> 33) & 0x7fffffff) / CGFloat(0x7fffffff))
}
for _ in 0..<60 {
    let r = rnd(0.8, 2.4)
    ctx.setFillColor(rgba(1, 1, 1, rnd(0.18, 0.65)))
    ctx.fillEllipse(in: CGRect(x: rnd(10, W - 10), y: rnd(10, H - 10), width: r * 2, height: r * 2))
}

// 两个虚线圆角投放区提示框（对应 Finder 中 185,240 与 535,240 图标位置）
ctx.saveGState()
ctx.setStrokeColor(rgba(1, 1, 1, 0.22))
ctx.setLineWidth(1.5)
ctx.setLineDash(phase: 0, lengths: [6, 5])
for cx in [CGFloat(185), CGFloat(535)] {
    let box = CGRect(x: cx - 76, y: 158, width: 152, height: 152)
    ctx.addPath(CGPath(roundedRect: box, cornerWidth: 22, cornerHeight: 22, transform: nil))
    ctx.strokePath()
}
ctx.restoreGState()

// 中央暖金渐变指示箭头（从左向右）
ctx.saveGState()
ctx.setStrokeColor(rgba(0.98, 0.84, 0.42, 0.95))
ctx.setLineWidth(4.5)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
let ay: CGFloat = 236
ctx.move(to: CGPoint(x: 292, y: ay))
ctx.addLine(to: CGPoint(x: 422, y: ay))
ctx.move(to: CGPoint(x: 404, y: ay + 15))
ctx.addLine(to: CGPoint(x: 424, y: ay))
ctx.addLine(to: CGPoint(x: 404, y: ay - 15))
ctx.strokePath()
ctx.restoreGState()

// 下方居中的安装安全提示
ctx.saveGState()
let cardRect = CGRect(x: 56, y: 74, width: W - 112, height: 64)
let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 14, cornerHeight: 14, transform: nil)
ctx.addPath(cardPath)
ctx.setFillColor(rgba(0.04, 0.08, 0.18, 0.62))
ctx.fillPath()
ctx.addPath(cardPath)
ctx.setStrokeColor(rgba(0.98, 0.80, 0.38, 0.36))
ctx.setLineWidth(1.2)
ctx.strokePath()
ctx.restoreGState()

// 用 NSGraphicsContext 绘制高清中文/英文安装提示文案
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
NSGraphicsContext.saveGraphicsState()
let nsg = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = nsg
if let baseImg = ctx.makeImage() {
    nsg.cgContext.draw(baseImg, in: CGRect(x: 0, y: 0, width: W, height: H))
}

func drawText(_ str: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
    let para = NSMutableParagraphStyle(); para.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color,
        .paragraphStyle: para,
    ]
    NSAttributedString(string: str, attributes: attrs).draw(in: CGRect(x: 40, y: y, width: W - 80, height: size + 14))
}

drawText(localization.text("dmg.title"), y: 382, size: 22, weight: .bold, color: .white)
drawText(localization.text("dmg.install"), y: 348, size: 13.5, weight: .medium,
         color: NSColor(calibratedRed: 0.98, green: 0.88, blue: 0.56, alpha: 0.96))
drawText(localization.text("dmg.blocked"), y: 112, size: 12, weight: .semibold,
         color: NSColor(calibratedRed: 0.98, green: 0.86, blue: 0.50, alpha: 0.98))
drawText(localization.text("dmg.official"), y: 88, size: 11.5, weight: .regular,
         color: NSColor(calibratedWhite: 1, alpha: 0.88))
if localBuild {
    drawText(localization.text("dmg.local"), y: 38, size: 11.5, weight: .regular,
             color: NSColor(calibratedWhite: 1, alpha: 0.56))
}
NSGraphicsContext.restoreGraphicsState()

try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
SWIFT
} | /usr/bin/xcrun swift - "$BG_PNG" "$PROJECT_DIR/Resources" "$LOCAL_BUILD"

ln -s /Applications "$STAGING/Applications"

# 2. 仅挂载本次生成的可读写镜像，并按实际挂载路径设置 Finder 布局。
/usr/bin/hdiutil create -srcfolder "$STAGING" -volname SnowTale -fs HFS+ -fsargs "-c c=64,a=16,e=16" -format UDRW -size 180m "$RW_DMG" >/dev/null
/usr/bin/hdiutil attach -readwrite -noautoopen -mountpoint "$MOUNT_DIR" "$RW_DMG" >/dev/null

/usr/bin/osascript - "$MOUNT_DIR" <<'OSA'
on run argv
    set volumeRoot to (POSIX file (item 1 of argv)) as alias
    set volumePath to POSIX path of volumeRoot
    set backgroundFile to (POSIX file (volumePath & ".background/bg.png")) as alias
    tell application "Finder"
        open volumeRoot
        set layoutWindow to Finder window id (get id of front Finder window)
        if (POSIX path of ((target of layoutWindow) as alias)) is not volumePath then error "Finder could not locate the build image"
        set current view of layoutWindow to icon view
        set toolbar visible of layoutWindow to false
        set statusbar visible of layoutWindow to false
        set pathbar visible of layoutWindow to false
        set the bounds of layoutWindow to {320, 180, 1040, 640}
        set viewOptions to the icon view options of layoutWindow
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 104
        set text size of viewOptions to 13
        set background picture of viewOptions to backgroundFile
        set position of item "SnowTale.app" of layoutWindow to {185, 224}
        set position of item "Applications" of layoutWindow to {535, 224}
        update volumeRoot without registering applications
        delay 1.2
        close layoutWindow
    end tell
end run
OSA

sync
test -f "$MOUNT_DIR/.DS_Store"
/usr/bin/codesign --verify --deep --strict "$MOUNT_DIR/SnowTale.app"
/usr/bin/hdiutil detach "$MOUNT_DIR" >/dev/null

# 3. 完成所有验证后，将磁盘镜像移到最终输出位置。
/usr/bin/hdiutil convert "$RW_DMG" -format UDZO -o "$STAGED_DMG" >/dev/null
/usr/bin/hdiutil verify "$STAGED_DMG" >/dev/null
if ! "$LOCAL_BUILD"; then
    /usr/bin/codesign --timestamp --sign "$SNOWTALE_SIGN_IDENTITY" "$STAGED_DMG"
    /usr/bin/codesign --verify --strict -R "$DEVELOPER_ID_REQUIREMENT" "$STAGED_DMG"
    NOTARY_RESULT="$WORK_DIR/notary.plist"
    if ! /usr/bin/xcrun notarytool submit "$STAGED_DMG" --keychain-profile "$SNOWTALE_NOTARY_PROFILE" \
        --wait --output-format plist > "$NOTARY_RESULT" ||
        [[ "$(/usr/bin/plutil -extract status raw -o - "$NOTARY_RESULT")" != "Accepted" ]]; then
        /bin/cat "$NOTARY_RESULT" >&2
        echo "Apple notarization was unsuccessful. The release DMG was not written." >&2
        exit 1
    fi
    /usr/bin/xcrun stapler staple "$STAGED_DMG"
    /usr/bin/xcrun stapler validate "$STAGED_DMG"
    /usr/sbin/spctl --assess --type open --context context:primary-signature "$STAGED_DMG"
fi
mv -f "$STAGED_DMG" "$OUTPUT_DIR/"

echo "Built Mac disk image: $DMG_FINAL ($(du -h "$DMG_FINAL" | awk '{print $1}'))"
