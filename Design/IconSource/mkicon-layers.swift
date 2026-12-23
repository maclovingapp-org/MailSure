import AppKit
import CoreGraphics

// Renders the layers of App/Resources/AppIcon.icon (Icon Composer format). The system adds the Liquid Glass,
// the shape and the shadow, so each layer is a flat white or green shape on a transparent 1024 canvas.
// Design coordinates come from the 824 pt tile of the original drawing (mkicon.swift) and are scaled to fill
// the whole canvas, which is what Icon Composer expects.
//   swift mkicon-layers.swift <AppIcon.icon/Assets>
let out = CommandLine.arguments[1]
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
let k: CGFloat = 1024 / 824
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 100) * k, y: (y - 100) * k) }

func layer(_ name: String, _ fill: NSColor, _ path: CGPath) {
    let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.addPath(path); ctx.setFillColor(fill.cgColor); ctx.fillPath()
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
}
func stroked(_ p: CGPath, _ w: CGFloat) -> CGPath { p.copy(strokingWithWidth: w * k, lineCap: .round, lineJoin: .round, miterLimit: 10) }

// The @: inner ring plus the stem that sweeps into the outer arc.
let ring = CGMutablePath()
ring.addArc(center: pt(492, 512), radius: 92 * k, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
let tail = CGMutablePath()
tail.move(to: pt(584, 610)); tail.addLine(to: pt(584, 470))
tail.addCurve(to: pt(720, 392), control1: pt(584, 380), control2: pt(670, 305))
tail.addArc(center: pt(512, 512), radius: 240 * k, startAngle: -.pi / 6, endAngle: 250 * .pi / 180, clockwise: false)
let at = CGMutablePath(); at.addPath(stroked(ring, 56)); at.addPath(stroked(tail, 56))
layer("at", .white, at)

// The badge and its check.
let c = pt(740, 320), r: CGFloat = 108 * k
layer("badge", NSColor(srgbRed: 0.18, green: 0.83, blue: 0.50, alpha: 1),
      CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil))
let tick = CGMutablePath()
tick.move(to: CGPoint(x: c.x - 52 * k, y: c.y + 2 * k)); tick.addLine(to: CGPoint(x: c.x - 13 * k, y: c.y - 37 * k))
tick.addLine(to: CGPoint(x: c.x + 56 * k, y: c.y + 43 * k))
layer("check", .white, stroked(tick, 32))
