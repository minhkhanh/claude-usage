// Renders the app icon (nested progress rings) into App/Assets.xcassets/AppIcon.appiconset.
// Usage: swift scripts/make_icon.swift
import AppKit

let out = URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset")

func render(px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px) / 1024
    ctx.scaleBy(x: s, y: s)

    // macOS icon grid: 824×824 body centered on a 1024 canvas, ~185 corner radius.
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24,
                  color: NSColor.black.withAlphaComponent(0.30).cgColor)
    NSColor.black.setFill(); shape.fill()
    ctx.restoreGState()

    ctx.saveGState()
    shape.addClip()
    NSGradient(colors: [NSColor(red: 0.16, green: 0.17, blue: 0.21, alpha: 1),
                        NSColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1)])!
        .draw(in: body, angle: -90)
    // subtle top sheen
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.08), NSColor.white.withAlphaComponent(0)])!
        .draw(in: NSRect(x: 100, y: 512, width: 824, height: 412), angle: -90)
    ctx.restoreGState()

    let c = NSPoint(x: 512, y: 512)
    func ring(radius: CGFloat, width: CGFloat, percent: CGFloat, from: NSColor, to: NSColor) {
        let track = NSBezierPath()
        track.appendArc(withCenter: c, radius: radius, startAngle: 0, endAngle: 360)
        track.lineWidth = width
        NSColor.white.withAlphaComponent(0.10).setStroke()
        track.stroke()

        let arc = NSBezierPath()
        arc.appendArc(withCenter: c, radius: radius, startAngle: 90,
                      endAngle: 90 - 360 * percent, clockwise: true)
        arc.lineWidth = width
        arc.lineCapStyle = .round
        // gradient along the stroke: clip to the stroked path, fill with an angled gradient
        ctx.saveGState()
        ctx.addPath(arc.cgPath)
        ctx.setLineWidth(width); ctx.setLineCap(.round)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        NSGradient(colors: [from, to])!.draw(in: NSRect(x: 100, y: 100, width: 824, height: 824), angle: -45)
        ctx.restoreGState()
    }
    // outer = 5h session, inner = weekly
    ring(radius: 268, width: 84, percent: 0.72,
         from: NSColor(red: 1.00, green: 0.62, blue: 0.36, alpha: 1),
         to:   NSColor(red: 0.93, green: 0.38, blue: 0.30, alpha: 1))
    ring(radius: 158, width: 84, percent: 0.45,
         from: NSColor(red: 0.98, green: 0.92, blue: 0.80, alpha: 1),
         to:   NSColor(red: 0.86, green: 0.78, blue: 0.66, alpha: 1))

    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
        try! render(px: pt * scale).write(to: out.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(pt)x\(pt)", "scale": "\(scale)x", "filename": name])
    }
}
let json: [String: Any] = ["images": images, "info": ["version": 1, "author": "xcode"]]
try! JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
    .write(to: out.appendingPathComponent("Contents.json"))
print("wrote \(images.count) icons")
