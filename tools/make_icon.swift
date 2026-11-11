// swift tools/make_icon.swift <outDir> — 1024px app icons (default, dark, tinted) from the SF Symbol "camera.macro".
import AppKit

let out = CommandLine.arguments[1]
func render(_ name: String, top: NSColor, bottom: NSColor, tint: NSColor) {
    let s: CGFloat = 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGradient(starting: top, ending: bottom)!.draw(in: NSRect(x: 0, y: 0, width: s, height: s), angle: -90)
    let cfg = NSImage.SymbolConfiguration(pointSize: 600, weight: .regular).applying(.init(paletteColors: [tint]))
    let sym = NSImage(systemSymbolName: "camera.macro", accessibilityDescription: nil)!.withSymbolConfiguration(cfg)!
    let w = sym.size.width, h = sym.size.height, k = min(620 / w, 620 / h)
    sym.draw(in: NSRect(x: (s - w * k) / 2, y: (s - h * k) / 2, width: w * k, height: h * k))
    NSGraphicsContext.restoreGraphicsState()
    // drop alpha: icons must be opaque
    let flat = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    flat.draw(rep.cgImage!, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    let png = NSBitmapImageRep(cgImage: flat.makeImage()!).representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: out).appendingPathComponent(name))
}
let green = NSColor(red: 48/255, green: 209/255, blue: 88/255, alpha: 1)
render("icon.png", top: NSColor(white: 0.14, alpha: 1), bottom: .black, tint: green)
render("icon-dark.png", top: NSColor(white: 0.05, alpha: 1), bottom: .black, tint: green)
render("icon-tinted.png", top: .black, bottom: .black, tint: NSColor(white: 0.92, alpha: 1))
