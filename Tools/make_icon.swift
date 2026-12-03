// Generates the SysAU app icon (Resources/AppIcon.icns) with Core Graphics.
// Run: swift Tools/make_icon.swift   (from the project root)
// Design: dark studio panel, chrome volume knob with the green value arc and blue level arc of the main window.
import AppKit

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let u = s / 1024

    // macOS icon grid: 824 pt body inside 1024 with a soft shadow
    let body = CGRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
    let radius = 185 * u
    let path = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * u), blur: 28 * u, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    ctx.addPath(path); ctx.setFillColor(NSColor(red: 0.16, green: 0.18, blue: 0.22, alpha: 1).cgColor); ctx.fillPath()
    ctx.restoreGState()

    // panel gradient
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    let cs = CGColorSpaceCreateDeviceRGB()
    let g = CGGradient(colorsSpace: cs, colors: [
        NSColor(red: 0.20, green: 0.22, blue: 0.27, alpha: 1).cgColor,
        NSColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
    // top highlight edge
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.10).cgColor)
    ctx.setLineWidth(6 * u); ctx.addPath(path); ctx.strokePath()
    ctx.restoreGState()

    let c = CGPoint(x: 512 * u, y: 500 * u)
    let start = CGFloat.pi * 1.25, sweep = CGFloat.pi * 1.5   // 225° → -45° (clockwise), like the app's knob

    func arc(_ r: CGFloat, _ frac: CGFloat, _ color: NSColor, _ w: CGFloat, glow: Bool) {
        ctx.saveGState()
        if glow { ctx.setShadow(offset: .zero, blur: 26 * u, color: color.withAlphaComponent(0.9).cgColor) }
        ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(w); ctx.setLineCap(.round)
        ctx.addArc(center: c, radius: r, startAngle: start, endAngle: start - sweep * frac, clockwise: true)
        ctx.strokePath()
        ctx.restoreGState()
    }
    // track, value (green) and live level (blue)
    arc(318 * u, 1, NSColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 1), 34 * u, glow: false)
    arc(318 * u, 0.62, NSColor(red: 0.14, green: 0.76, blue: 0.35, alpha: 1), 30 * u, glow: true)
    arc(262 * u, 0.78, NSColor(red: 0.29, green: 0.68, blue: 1.0, alpha: 1), 22 * u, glow: true)

    // chrome ring
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14 * u), blur: 30 * u, color: NSColor.black.withAlphaComponent(0.7).cgColor)
    let ring = CGRect(x: c.x - 205 * u, y: c.y - 205 * u, width: 410 * u, height: 410 * u)
    ctx.addEllipse(in: ring); ctx.setFillColor(NSColor.gray.cgColor); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addEllipse(in: ring); ctx.clip()
    let chrome = CGGradient(colorsSpace: cs, colors: [
        NSColor(white: 0.97, alpha: 1).cgColor, NSColor(white: 0.55, alpha: 1).cgColor,
        NSColor(white: 0.90, alpha: 1).cgColor, NSColor(white: 0.45, alpha: 1).cgColor] as CFArray,
        locations: [0, 0.35, 0.65, 1])!
    ctx.drawLinearGradient(chrome, start: CGPoint(x: ring.minX, y: ring.maxY), end: CGPoint(x: ring.maxX, y: ring.minY), options: [])
    ctx.restoreGState()

    // black cap
    let cap = ring.insetBy(dx: 38 * u, dy: 38 * u)
    ctx.saveGState()
    ctx.addEllipse(in: cap); ctx.clip()
    let capG = CGGradient(colorsSpace: cs, colors: [
        NSColor(white: 0.20, alpha: 1).cgColor, NSColor(white: 0.04, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(capG, startCenter: CGPoint(x: c.x - 40 * u, y: c.y + 60 * u), startRadius: 0,
                           endCenter: c, endRadius: cap.width / 2, options: [])
    ctx.restoreGState()

    // pointer (at the green value position)
    let a = start - sweep * 0.62
    let p1 = CGPoint(x: c.x + cos(a) * 70 * u, y: c.y + sin(a) * 70 * u)
    let p2 = CGPoint(x: c.x + cos(a) * 140 * u, y: c.y + sin(a) * 140 * u)
    ctx.setStrokeColor(NSColor(white: 0.92, alpha: 1).cgColor); ctx.setLineWidth(18 * u); ctx.setLineCap(.round)
    ctx.move(to: p1); ctx.addLine(to: p2); ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let set = URL(fileURLWithPath: "build/AppIcon.iconset")
try? fm.removeItem(at: set)
try! fm.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! render(1024).write(to: URL(fileURLWithPath: "build/AppIcon-1024.png"))
print("iconset ready: build/AppIcon.iconset")
