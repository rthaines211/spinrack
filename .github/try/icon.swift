import AppKit
let app = CommandLine.arguments[1], out = CommandLine.arguments[2]
let icon = NSWorkspace.shared.icon(forFile: app)
for s in [16, 32, 128, 512] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    icon.draw(in: NSRect(x: 0, y: 0, width: s, height: s))
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon-\(s).png"))
}
