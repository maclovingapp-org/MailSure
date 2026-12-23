import AppKit
import CoreGraphics

let rgb = CGColorSpace(name: CGColorSpace.displayP3)!
func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: rgb, components: [CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255, CGFloat(hex & 255) / 255, a])!
}
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func polyline(_ p: [CGPoint]) -> CGPath { let m = CGMutablePath(); m.addLines(between: p); return m }

let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tileRect, cornerWidth: 186, cornerHeight: 186, transform: nil)

func tile(_ ctx: CGContext, _ bottom: UInt32, _ top: UInt32) {
    ctx.saveGState(); ctx.addPath(tilePath); ctx.clip()
    let g = CGGradient(colorsSpace: rgb, colors: [color(bottom), color(top)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: pt(512, 100), end: pt(512, 924), options: [])
    ctx.restoreGState()
}
func tileEdge(_ ctx: CGContext) {
    ctx.saveGState(); ctx.addPath(tilePath); ctx.setLineWidth(6); ctx.replacePathWithStrokedPath(); ctx.clip()
    let g = CGGradient(colorsSpace: rgb, colors: [color(0xFFFFFF, 0), color(0xFFFFFF, 0.45)] as CFArray, locations: [0.55, 1])!
    ctx.drawLinearGradient(g, start: pt(512, 100), end: pt(512, 924), options: [])
    ctx.restoreGState()
}

/// A frosted glass shape: soft shadow, a nearly flat body, and a bright rim where light hits the top.
func glass(_ ctx: CGContext, _ body: CGPath, _ tint: UInt32, _ alpha: (CGFloat, CGFloat) = (0.84, 0.98), shadow: Bool = true) {
    let box = body.boundingBoxOfPath
    if shadow {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: color(0x00102E, 0.35))
        ctx.addPath(body); ctx.setFillColor(color(tint, alpha.0)); ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.saveGState(); ctx.addPath(body); ctx.clip()
    ctx.clear(box.insetBy(dx: -2, dy: -2))
    let g = CGGradient(colorsSpace: rgb, colors: [color(tint, alpha.0), color(tint, alpha.1)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: pt(box.midX, box.minY), end: pt(box.midX, box.maxY), options: [])
    ctx.addPath(body); ctx.setLineWidth(12); ctx.replacePathWithStrokedPath(); ctx.clip()
    let rim = CGGradient(colorsSpace: rgb, colors: [color(0xFFFFFF, 0.0), color(0xFFFFFF, 0.9)] as CFArray, locations: [0.3, 1])!
    ctx.drawLinearGradient(rim, start: pt(box.midX, box.minY), end: pt(box.midX, box.maxY), options: [])
    ctx.restoreGState()
}
func stroke(_ p: CGPath, _ w: CGFloat, cap: CGLineCap = .round) -> CGPath {
    p.copy(strokingWithWidth: w, lineCap: cap, lineJoin: .round, miterLimit: 10)
}
func check(_ a: CGPoint, _ v: CGPoint, _ b: CGPoint) -> CGPath { polyline([a, v, b]) }
func layer(_ ctx: CGContext, _ body: () -> Void) {
    ctx.beginTransparencyLayer(auxiliaryInfo: nil); body(); ctx.endTransparencyLayer()
}
func cut(_ ctx: CGContext, _ p: CGPath) {
    ctx.saveGState(); ctx.setBlendMode(.clear); ctx.addPath(p); ctx.fillPath(); ctx.restoreGState()
}

let white: UInt32 = 0xFFFFFF, green: UInt32 = 0x2ED47F

/// MailSure icon: an @ in frosted glass with a green check badge, on a near-flat violet tile.
/// Small sizes get heavier strokes and a bigger badge so the mark stays clear at 16 and 32 px.
func drawIcon(_ ctx: CGContext, boost b: CGFloat) {
    tile(ctx, 0x5135E8, 0x6A50F5)
    let at = CGMutablePath()
    at.addArc(center: pt(492, 512), radius: 92, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
    let tail = CGMutablePath()
    tail.move(to: pt(584, 610)); tail.addLine(to: pt(584, 470))
    tail.addCurve(to: pt(720, 392), control1: pt(584, 380), control2: pt(670, 305))
    tail.addArc(center: pt(512, 512), radius: 240, startAngle: -.pi / 6, endAngle: 250 * .pi / 180, clockwise: false)
    glass(ctx, stroke(at, 52 * b), white)
    glass(ctx, stroke(tail, 52 * b), white)
    let r = 100 * (b > 1 ? 1.15 : 1), c = pt(740, 320)
    glass(ctx, CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil), green, (0.92, 1))
    let k = r / 100
    glass(ctx, stroke(polyline([pt(c.x - 48 * k, c.y + 2 * k), pt(c.x - 12 * k, c.y - 34 * k), pt(c.x + 52 * k, c.y + 40 * k)]), 30 * b), white, (1, 1), shadow: false)
    tileEdge(ctx)
}

let out = CommandLine.arguments[1]
for size in [16, 32, 64, 128, 256, 512, 1024] {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    drawIcon(ctx, boost: size <= 16 ? 1.5 : size <= 32 ? 1.3 : size <= 64 ? 1.1 : 1)
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: "\(out)/icon-\(size).png"))
}
