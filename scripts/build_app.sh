#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> Building MacPower (Release, arm64)..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/MacPower"
APP_DIR="$ROOT_DIR/dist/MacPower.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/MacPower"
chmod +x "$MACOS_DIR/MacPower"

cat > "$CONTENTS_DIR/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>MacPower</string>
    <key>CFBundleExecutable</key>
    <string>MacPower</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.macpower.widget</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>MacPower</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# Generate crisp vector AppIcon.icns via Swift + AppKit
ICONSET_DIR="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" << 'SWIFT_ICON'
import AppKit

let outDir = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, name) in sizes {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let s = CGFloat(px)
    let inset = s * 0.08
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let path = NSBezierPath(roundedRect: rect, xRadius: s * 0.22, yRadius: s * 0.22)

    let bgGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.06, green: 0.11, blue: 0.20, alpha: 1.0),
        NSColor(calibratedRed: 0.03, green: 0.05, blue: 0.10, alpha: 1.0)
    ])!
    bgGrad.draw(in: path, angle: -60)

    NSColor(calibratedRed: 0.20, green: 0.80, blue: 0.95, alpha: 0.35).setStroke()
    path.lineWidth = max(1.0, s * 0.02)
    path.stroke()

    // Lightning bolt glyph
    let bolt = NSBezierPath()
    bolt.move(to: NSPoint(x: s * 0.56, y: s * 0.80))
    bolt.line(to: NSPoint(x: s * 0.31, y: s * 0.48))
    bolt.line(to: NSPoint(x: s * 0.49, y: s * 0.48))
    bolt.line(to: NSPoint(x: s * 0.43, y: s * 0.20))
    bolt.line(to: NSPoint(x: s * 0.69, y: s * 0.53))
    bolt.line(to: NSPoint(x: s * 0.51, y: s * 0.53))
    bolt.close()

    let boltGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.25, green: 0.95, blue: 0.85, alpha: 1.0),
        NSColor(calibratedRed: 0.10, green: 0.65, blue: 1.00, alpha: 1.0)
    ])!
    boltGrad.draw(in: bolt, angle: -90)

    NSGraphicsContext.restoreGraphicsState()

    if let png = rep.representation(using: .png, properties: [:]) {
        try! png.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    }
}
SWIFT_ICON

iconutil -c icns "$ICONSET_DIR" -o "$RES_DIR/AppIcon.icns"

codesign --force --deep --sign - "$APP_DIR"
echo "==> Packaged $APP_DIR"

DMG_PATH="$ROOT_DIR/dist/MacPower.dmg"
DMG_STAGE="$(mktemp -d)/MacPowerStage"
mkdir -p "$DMG_STAGE"
cp -R "$APP_DIR" "$DMG_STAGE/MacPower.app"
ln -s /Applications "$DMG_STAGE/Applications"
rm -f "$DMG_PATH"
hdiutil create -volname "MacPower" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
echo "==> Packaged $DMG_PATH"

