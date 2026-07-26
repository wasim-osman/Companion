import AppKit

// Renders Companion's app icon: a white serif "C" on a purple rounded square,
// at every size macOS needs, into ./AppIcon.iconset (then `iconutil` → .icns).

func render(_ size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let gctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = gctx
    let cg = gctx.cgContext

    // Rounded-square background with a small margin.
    let inset = s * 0.06
    let rect = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = rect.width * 0.225
    cg.saveGState()
    cg.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    cg.clip()
    let colors = [NSColor(srgbRed: 0.72, green: 0.54, blue: 0.87, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.47, green: 0.35, blue: 0.62, alpha: 1).cgColor] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])
    cg.restoreGState()

    // White serif "C", optically centered.
    let fontSize = s * 0.62
    let font = NSFont(name: "Georgia-Bold", size: fontSize)
        ?? NSFont(name: "TimesNewRomanPS-BoldMT", size: fontSize)
        ?? NSFont.systemFont(ofSize: fontSize, weight: .bold)
    let str = NSAttributedString(string: "C", attributes: [.font: font, .foregroundColor: NSColor.white])
    let ts = str.size()
    str.draw(at: CGPoint(x: (s - ts.width) / 2, y: (s - ts.height) / 2 + s * 0.01))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let names: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
]

let dir = "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for (size, name) in names {
    try! render(size).write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
}
print("wrote \(names.count) icon files to \(dir)")
