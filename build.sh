#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="SmoothDisplay"
BUILD_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

if [[ -z "${DEVELOPER_DIR:-}" && -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

echo "==> Building $APP_NAME (release)..."
cd "$PROJECT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: Binary not found at $BIN_PATH"
    exit 1
fi

echo "==> Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$PROJECT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

# Generate a clean native macOS AppIcon.icns using Swift CoreGraphics + iconutil
ICONSET_DIR="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" << 'SWIFT_EOF'
import AppKit
import CoreGraphics

let iconsetPath = CommandLine.arguments[1]
let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in sizes {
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
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px)

    // Rounded squircle background with deep blue-indigo gradient
    let inset = s * 0.08
    let bgRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = s * 0.22
    let bgPath = CGPath(roundedRect: bgRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(bgPath)
    ctx.clip()

    let colors = [
        NSColor(calibratedRed: 0.13, green: 0.45, blue: 0.98, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.34, green: 0.22, blue: 0.88, alpha: 1.0).cgColor
    ] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])

    // Monitor bezel
    ctx.resetClip()
    let monW = s * 0.60
    let monH = s * 0.40
    let monX = (s - monW) / 2
    let monY = s * 0.36
    let monRect = CGRect(x: monX, y: monY, width: monW, height: monH)
    let monPath = CGPath(roundedRect: monRect, cornerWidth: s * 0.045, cornerHeight: s * 0.045, transform: nil)
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.95).cgColor)
    ctx.addPath(monPath)
    ctx.fillPath()

    // Inner dark screen with HiDPI slider bars
    let pad = s * 0.032
    let scrRect = monRect.insetBy(dx: pad, dy: pad)
    let scrPath = CGPath(roundedRect: scrRect, cornerWidth: s * 0.022, cornerHeight: s * 0.022, transform: nil)
    ctx.setFillColor(NSColor(calibratedRed: 0.11, green: 0.16, blue: 0.30, alpha: 1.0).cgColor)
    ctx.addPath(scrPath)
    ctx.fillPath()

    // Glowing resolution slider inside screen
    let trackY = scrRect.midY
    let trackRect = CGRect(x: scrRect.minX + scrRect.width * 0.14, y: trackY - s * 0.018, width: scrRect.width * 0.72, height: s * 0.036)
    ctx.setFillColor(NSColor(calibratedRed: 0.30, green: 0.85, blue: 0.98, alpha: 0.95).cgColor)
    ctx.addPath(CGPath(roundedRect: trackRect, cornerWidth: s * 0.018, cornerHeight: s * 0.018, transform: nil))
    ctx.fillPath()

    // Slider knob
    let knobR = s * 0.052
    let knobCenter = CGPoint(x: trackRect.minX + trackRect.width * 0.66, y: trackY)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillEllipse(in: CGRect(x: knobCenter.x - knobR, y: knobCenter.y - knobR, width: knobR * 2, height: knobR * 2))

    // Stand neck & base
    let neckW = s * 0.11
    let neckH = s * 0.10
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.9).cgColor)
    ctx.fill(CGRect(x: (s - neckW) / 2, y: monY - neckH + s * 0.01, width: neckW, height: neckH))

    let baseW = s * 0.30
    let baseH = s * 0.042
    let baseRect = CGRect(x: (s - baseW) / 2, y: monY - neckH - baseH * 0.4, width: baseW, height: baseH)
    ctx.addPath(CGPath(roundedRect: baseRect, cornerWidth: baseH / 2, cornerHeight: baseH / 2, transform: nil))
    ctx.fillPath()

    NSGraphicsContext.restoreGraphicsState()

    let outURL = URL(fileURLWithPath: iconsetPath).appendingPathComponent(filename)
    try rep.representation(using: .png, properties: [:])!.write(to: outURL)
}
SWIFT_EOF

iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET_DIR")"

INSTALL_PATH="/Applications/$APP_NAME.app"
bash "$PROJECT_DIR/sign-mac-app.sh" "$APP_BUNDLE" "$INSTALL_PATH"

if [[ "${1:-}" == "--install" ]]; then
    stage="$(mktemp -d "/Applications/.SmoothDisplay.XXXXXXXX")"
    cleanup() {
        local result=$?
        if [[ "$result" != 0 && -d "$stage/Previous.app" ]]; then
            if [[ -e "$INSTALL_PATH" ]]; then
                mv "$INSTALL_PATH" "$stage/Failed.app" || return
            fi
            mv "$stage/Previous.app" "$INSTALL_PATH" || return
        fi
        rm -rf "$stage"
    }
    trap cleanup EXIT
    ditto "$APP_BUNDLE" "$stage/SmoothDisplay.app"
    codesign --verify --deep --strict "$stage/SmoothDisplay.app"
    pkill -x SmoothDisplay 2>/dev/null || true
    sleep 0.3
    if [[ -d "$INSTALL_PATH" ]]; then mv "$INSTALL_PATH" "$stage/Previous.app"; fi
    mv "$stage/SmoothDisplay.app" "$INSTALL_PATH"
    codesign --verify --deep --strict "$INSTALL_PATH"
    open -g "$INSTALL_PATH"
fi

echo "==> Done! App bundle created at:"
echo "    $APP_BUNDLE"
