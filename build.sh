#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="GODA Calendar"
BUNDLE_ID="com.goda.calendar"
VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-100}"
GITHUB_REPO="${GITHUB_REPO:-phannhatgoda/GODA-Calendar}"

BUILD_DIR="$ROOT_DIR/build"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

UNIVERSAL=false
MAKE_DIST=false
INSTALL_APP=false

for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=true ;;
    --dist) MAKE_DIST=true ;;
    --install) INSTALL_APP=true ;;
  esac
done

echo "==> Cleaning build directory..."
rm -rf "$BUILD_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

FRAMEWORKS=(
  -framework AppKit
  -framework SwiftUI
  -framework EventKit
  -framework Combine
  -framework ServiceManagement
)

if [[ "$UNIVERSAL" == true ]]; then
  echo "==> Compiling Universal binary (arm64 + x86_64)..."
  swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 "${FRAMEWORKS[@]}" \
    -o "$BUILD_DIR/exec-arm64" "$ROOT_DIR"/Sources/*.swift
  swiftc -swift-version 5 -O -target x86_64-apple-macosx14.0 "${FRAMEWORKS[@]}" \
    -o "$BUILD_DIR/exec-x86_64" "$ROOT_DIR"/Sources/*.swift
  lipo -create "$BUILD_DIR/exec-arm64" "$BUILD_DIR/exec-x86_64" -output "$MACOS_DIR/$APP_NAME"
  rm -f "$BUILD_DIR/exec-arm64" "$BUILD_DIR/exec-x86_64"
else
  echo "==> Compiling arm64 binary..."
  swiftc -swift-version 5 -O -target arm64-apple-macosx14.0 "${FRAMEWORKS[@]}" \
    -o "$MACOS_DIR/$APP_NAME" "$ROOT_DIR"/Sources/*.swift
fi

echo "==> Generating GODA Calendar app icon..."
ICON_SCRIPT="$BUILD_DIR/make_icon.swift"
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

cat > "$ICON_SCRIPT" << 'EOF'
import AppKit

let outputDir = CommandLine.arguments[1]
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
    (1024, "icon_512x512@2x.png"),
]

func color(_ hex: UInt32, alpha: CGFloat = 1.0) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
        green: CGFloat((hex >> 8) & 0xFF) / 255.0,
        blue: CGFloat(hex & 0xFF) / 255.0,
        alpha: alpha
    )
}

func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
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
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        fatalError("No CGContext")
    }

    // Apple-style rounded squircle background matching GODA.KiT palette
    let pad = s * 0.08
    let rect = NSRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let radius = rect.width * 0.23
    let squircle = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    ctx.saveGState()
    squircle.addClip()

    let gradient = NSGradient(colors: [
        color(0x102042), // Deep Navy
        color(0x152A51), // GODA Navy
        color(0x1C3D73), // GODA Cobalt
        color(0x2A92C2), // GODA Ocean Blue
    ])!
    gradient.draw(in: rect, angle: 42)

    // Subtle glass gloss curve (same family aesthetic as GODA.KiT)
    let glossPath = NSBezierPath()
    glossPath.move(to: NSPoint(x: rect.minX - s * 0.05, y: rect.maxY))
    glossPath.line(to: NSPoint(x: rect.maxX + s * 0.05, y: rect.maxY))
    glossPath.line(to: NSPoint(x: rect.maxX + s * 0.05, y: rect.minY + rect.height * 0.56))
    glossPath.curve(
        to: NSPoint(x: rect.minX - s * 0.05, y: rect.minY + rect.height * 0.62),
        controlPoint1: NSPoint(x: rect.midX + s * 0.10, y: rect.minY + rect.height * 0.44),
        controlPoint2: NSPoint(x: rect.midX - s * 0.16, y: rect.minY + rect.height * 0.50)
    )
    glossPath.close()
    color(0xFFFFFF, alpha: 0.09).setFill()
    glossPath.fill()

    // Inner subtle border glow
    ctx.restoreGState()
    color(0x7CCBFF, alpha: 0.26).setStroke()
    squircle.lineWidth = max(1, s * 0.008)
    squircle.stroke()

    // Signature GODA orbit ring
    let center = NSPoint(x: s * 0.5, y: s * 0.5)
    let orbitRadius = s * 0.315
    let ringWidth = max(2, s * 0.028)

    // Dim full track
    let track = NSBezierPath()
    track.appendArc(withCenter: center, radius: orbitRadius, startAngle: 0, endAngle: 360)
    color(0xFFFFFF, alpha: 0.18).setStroke()
    track.lineWidth = ringWidth
    track.stroke()

    // Bright GODA Mint arc (#3BF0CD)
    let mintArc = NSBezierPath()
    mintArc.appendArc(withCenter: center, radius: orbitRadius, startAngle: 28, endAngle: 268)
    color(0x3BF0CD).setStroke()
    mintArc.lineWidth = ringWidth
    mintArc.lineCapStyle = .round
    mintArc.stroke()

    // Orbiting GODA Mint satellite dot (bottom right like GODA.KiT)
    let dotAngle: CGFloat = -36.0 * .pi / 180.0
    let dotCenter = NSPoint(
        x: center.x + cos(dotAngle) * orbitRadius,
        y: center.y + sin(dotAngle) * orbitRadius
    )
    let dotR = s * 0.056
    let dotRect = NSRect(x: dotCenter.x - dotR, y: dotCenter.y - dotR, width: dotR * 2, height: dotR * 2)
    color(0x3BF0CD).setFill()
    NSBezierPath(ovalIn: dotRect).fill()

    // Central minimal calendar glyph
    let cardW = s * 0.36
    let cardH = s * 0.35
    let cardRect = NSRect(x: center.x - cardW / 2, y: center.y - cardH / 2 - s * 0.015, width: cardW, height: cardH)
    let cardRadius = s * 0.058
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: cardRadius, yRadius: cardRadius)

    ctx.saveGState()
    cardPath.addClip()
    color(0xFFFFFF, alpha: 0.96).setFill()
    cardRect.fill()

    // Top bar inside calendar card in GODA Cobalt
    let headerH = cardH * 0.28
    let headerRect = NSRect(x: cardRect.minX, y: cardRect.maxY - headerH, width: cardW, height: headerH)
    color(0x1C3D73).setFill()
    headerRect.fill()

    // Mint lunar accent dot on header bar
    let miniMoonR = s * 0.022
    let miniMoon = NSRect(x: headerRect.maxX - s * 0.068, y: headerRect.midY - miniMoonR, width: miniMoonR * 2, height: miniMoonR * 2)
    color(0x3BF0CD).setFill()
    NSBezierPath(ovalIn: miniMoon).fill()
    ctx.restoreGState()

    // Two calendar binding pins
    let pinW = s * 0.032
    let pinH = s * 0.070
    let pinY = cardRect.maxY - pinH * 0.50
    for px in [cardRect.minX + cardW * 0.27 - pinW / 2, cardRect.maxX - cardW * 0.27 - pinW / 2] {
        let pinRect = NSRect(x: px, y: pinY, width: pinW, height: pinH)
        let pinPath = NSBezierPath(roundedRect: pinRect, xRadius: pinW / 2, yRadius: pinW / 2)
        color(0x3BF0CD).setFill()
        pinPath.fill()
    }

    // Crisp day number "27" inside calendar card
    let numAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: s * 0.165, weight: .bold),
        .foregroundColor: color(0x152A51),
    ]
    let numText = "27" as NSString
    let numSize = numText.size(withAttributes: numAttrs)
    numText.draw(
        at: NSPoint(
            x: cardRect.midX - numSize.width / 2,
            y: cardRect.minY + (cardH - headerH - numSize.height) / 2 + s * 0.008
        ),
        withAttributes: numAttrs
    )

    // Subtle mint underline bar (lunar indicator)
    let barW = cardW * 0.34
    let barH = max(1, s * 0.016)
    let barRect = NSRect(x: cardRect.midX - barW / 2, y: cardRect.minY + s * 0.028, width: barW, height: barH)
    color(0x0F9F8A).setFill()
    NSBezierPath(roundedRect: barRect, xRadius: barH / 2, yRadius: barH / 2).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (size, name) in sizes {
    let data = renderIcon(size: size)
    let url = URL(fileURLWithPath: outputDir).appendingPathComponent(name)
    try data.write(to: url)
}
EOF

swift "$ICON_SCRIPT" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR" "$ICON_SCRIPT"

echo "==> Writing Info.plist..."
cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>vi</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>GODAGitHubRepo</key>
    <string>$GITHUB_REPO</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>GODA Calendar cần quyền truy cập Lịch để đồng bộ sự kiện từ Google Calendar, iCloud, Outlook và hiển thị lên desktop.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>GODA Calendar cần quyền truy cập Lịch để đồng bộ sự kiện từ Google Calendar, iCloud, Outlook và hiển thị lên desktop.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Cho phép mở ứng dụng Lịch macOS đúng ngày bạn chọn trên GODA Calendar.</string>
</dict>
</plist>
EOF

echo "==> Building GODA Calendar Screen Saver (.saver)..."
SAVER_NAME="GODA Calendar"
SAVER_ID="com.goda.calendar.screensaver"
SAVER_BUNDLE="$RESOURCES_DIR/$SAVER_NAME.saver"
SAVER_MACOS="$SAVER_BUNDLE/Contents/MacOS"
mkdir -p "$SAVER_MACOS"

SAVER_FRAMEWORKS=(
  -framework AppKit
  -framework ScreenSaver
  -framework Foundation
)

if [[ "$UNIVERSAL" == true ]]; then
  swiftc -swift-version 5 -O -emit-library -Xlinker -bundle -target arm64-apple-macosx14.0 "${SAVER_FRAMEWORKS[@]}" \
    -o "$BUILD_DIR/saver-arm64" "$ROOT_DIR/ScreenSaver/GODACalendarScreenSaver.swift" "$ROOT_DIR/Sources/LunarCalendar.swift"
  swiftc -swift-version 5 -O -emit-library -Xlinker -bundle -target x86_64-apple-macosx14.0 "${SAVER_FRAMEWORKS[@]}" \
    -o "$BUILD_DIR/saver-x86_64" "$ROOT_DIR/ScreenSaver/GODACalendarScreenSaver.swift" "$ROOT_DIR/Sources/LunarCalendar.swift"
  lipo -create "$BUILD_DIR/saver-arm64" "$BUILD_DIR/saver-x86_64" -output "$SAVER_MACOS/$SAVER_NAME"
  rm -f "$BUILD_DIR/saver-arm64" "$BUILD_DIR/saver-x86_64"
else
  swiftc -swift-version 5 -O -emit-library -Xlinker -bundle -target arm64-apple-macosx14.0 "${SAVER_FRAMEWORKS[@]}" \
    -o "$SAVER_MACOS/$SAVER_NAME" "$ROOT_DIR/ScreenSaver/GODACalendarScreenSaver.swift" "$ROOT_DIR/Sources/LunarCalendar.swift"
fi

cat > "$SAVER_BUNDLE/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>vi</string>
    <key>CFBundleExecutable</key>
    <string>$SAVER_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$SAVER_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$SAVER_NAME</string>
    <key>CFBundlePackageType</key>
    <string>BNDL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>NSPrincipalClass</key>
    <string>GODACalendarScreenSaverView</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
</dict>
</plist>
EOF

echo "==> Signing app bundle (ad-hoc)..."
codesign --force --sign - "$SAVER_BUNDLE"
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

if [[ "$MAKE_DIST" == true ]]; then
  echo "==> Packaging distributable ZIP & DMG..."
  mkdir -p "$DIST_DIR"
  ZIP_PATH="$DIST_DIR/GODA-Calendar-$VERSION.zip"
  DMG_PATH="$DIST_DIR/GODA-Calendar-$VERSION.dmg"
  DMG_STAGE="$BUILD_DIR/dmg-stage"
  rm -f "$ZIP_PATH" "$DMG_PATH"
  rm -rf "$DMG_STAGE"

  # Auto-update zip asset (exact format expected by UpdateManager)
  ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

  # User-friendly drag-and-drop DMG installer
  mkdir -p "$DMG_STAGE"
  cp -R "$APP_BUNDLE" "$DMG_STAGE/"
  ln -s /Applications "$DMG_STAGE/Applications"
  hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
  rm -rf "$DMG_STAGE"

  # Stable filename symlink/copy for direct download links
  cp -f "$ZIP_PATH" "$DIST_DIR/GODA-Calendar.zip"
  cp -f "$DMG_PATH" "$DIST_DIR/GODA-Calendar.dmg"

  echo "==> Created:"
  echo "    - $ZIP_PATH"
  echo "    - $DMG_PATH"
fi

if [[ "$INSTALL_APP" == true ]]; then
  echo "==> Installing to /Applications/$APP_NAME.app..."
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP_BUNDLE" "/Applications/$APP_NAME.app"
  xattr -dr com.apple.quarantine "/Applications/$APP_NAME.app" 2>/dev/null || true
fi

echo "==> Build succeeded: $APP_BUNDLE"
