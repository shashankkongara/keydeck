import AppKit
let out = CommandLine.arguments[1]
for (n, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let s = CGFloat(px), box = NSRect(x: s*0.1, y: s*0.1, width: s*0.8, height: s*0.8)
    func c(_ h: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(h>>16&255)/255, green: CGFloat(h>>8&255)/255, blue: CGFloat(h&255)/255, alpha: 1) }
    NSGradient(starting: c(0xA98BFF), ending: c(0x3E2596))!.draw(in: NSBezierPath(roundedRect: box, xRadius: s*0.18, yRadius: s*0.18), angle: -60)
    let cfg = NSImage.SymbolConfiguration(pointSize: s*0.4, weight: .semibold).applying(.init(paletteColors: [.white]))
    let img = NSImage(systemSymbolName: "key.fill", accessibilityDescription: nil)!.withSymbolConfiguration(cfg)!
    let k = min(s*0.46/img.size.width, s*0.46/img.size.height), w = img.size.width*k, h = img.size.height*k
    img.draw(in: NSRect(x: (s-w)/2, y: (s-h)/2, width: w, height: h))
    NSGraphicsContext.restoreGraphicsState()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(n).png"))
}
