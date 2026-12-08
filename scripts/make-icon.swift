// Draws NextUp's app icon into an .iconset folder: two stacked cards with a play mark on a
// night-blue tile. Shapes and colors match Shared/Brand.swift.
// Usage: swift scripts/make-icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func rgb(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
let night = rgb(0x12111F), dusk = rgb(0x2A2150), violet = rgb(0x8B6CFF), mint = rgb(0x3DDCB4)

// Glyph in a unit square, y pointing down (same numbers as Shared/Brand.swift).
let backCard = CGRect(x: 0.34, y: 0.08, width: 0.56, height: 0.70)
let frontCard = CGRect(x: 0.10, y: 0.22, width: 0.56, height: 0.70)
let cornerRadius: CGFloat = 0.10
let play = [CGPoint(x: 0.31, y: 0.44), CGPoint(x: 0.31, y: 0.70), CGPoint(x: 0.52, y: 0.57)]

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let s = CGFloat(px)

    // Tile
    let inset = s * 0.1
    let tile = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
    NSGradient(starting: dusk, ending: night)!.draw(in: tilePath, angle: -90)

    // Glyph area, flipped so the y-down numbers work.
    let g = tile.width * 0.64
    let origin = CGPoint(x: tile.midX - g / 2, y: tile.midY - g / 2)
    let cg = ctx.cgContext
    cg.saveGState()
    cg.translateBy(x: origin.x, y: origin.y + g)
    cg.scaleBy(x: 1, y: -1)
    func rect(_ r: CGRect) -> NSRect { NSRect(x: r.minX * g, y: r.minY * g, width: r.width * g, height: r.height * g) }
    let radius = cornerRadius * g

    violet.withAlphaComponent(0.55).setFill()
    NSBezierPath(roundedRect: rect(backCard), xRadius: radius, yRadius: radius).fill()

    let front = NSBezierPath(roundedRect: rect(frontCard), xRadius: radius, yRadius: radius)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: s * 0.012), blur: s * 0.04, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    violet.setFill()
    front.fill()
    cg.restoreGState()
    // Violet at the top-left to mint at the bottom-right (in the flipped space, angle -45 runs down-right... so use 45).
    NSGradient(starting: violet, ending: mint)!.draw(in: front, angle: 45)

    let tri = NSBezierPath()
    tri.move(to: NSPoint(x: play[0].x * g, y: play[0].y * g))
    for p in play.dropFirst() { tri.line(to: NSPoint(x: p.x * g, y: p.y * g)) }
    tri.close()
    NSColor.white.setFill()
    tri.fill()
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
