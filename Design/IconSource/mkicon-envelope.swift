import AppKit
import SwiftUI

func c(_ h: UInt32, _ a: Double = 1) -> Color { Color(.sRGB, red: Double(h>>16&255)/255, green: Double(h>>8&255)/255, blue: Double(h&255)/255, opacity: a) }
func v(_ a: Color, _ b: Color) -> LinearGradient { LinearGradient(colors: [a,b], startPoint: .top, endPoint: .bottom) }
let S: CGFloat = 824
func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

/// The upper edge of the opening: rises from both corners into a soft bump.
func flapEdge(_ q: inout Path) {
    q.addCurve(to: p(412,140), control1: p(250,300), control2: p(285,140))
    q.addCurve(to: p(824,318), control1: p(539,140), control2: p(574,300))
}
/// The front pocket's edge, right corner to left corner, with a rounded tip.
func pocketEdge(_ q: inout Path) {
    q.addLine(to: p(505,592))
    q.addCurve(to: p(319,592), control1: p(450,642), control2: p(374,642))
    q.addLine(to: p(0,318))
}
struct Opening: Shape { func path(in r: CGRect) -> Path { var q = Path(); q.move(to: p(0,318)); flapEdge(&q); pocketEdge(&q); q.closeSubpath(); return q } }
struct Pocket: Shape { func path(in r: CGRect) -> Path { var q = Path(); q.move(to: p(824,318)); pocketEdge(&q); q.addLine(to: p(0,824)); q.addLine(to: p(824,824)); q.closeSubpath(); return q } }
struct PocketLine: Shape { func path(in r: CGRect) -> Path { var q = Path(); q.move(to: p(824,318)); pocketEdge(&q); return q } }
struct FlapLine: Shape { func path(in r: CGRect) -> Path { var q = Path(); q.move(to: p(0,318)); flapEdge(&q); return q } }
struct Seams: Shape { func path(in r: CGRect) -> Path { var q = Path(); q.move(to: p(70,754)); q.addLine(to: p(300,556)); q.move(to: p(754,754)); q.addLine(to: p(524,556)); return q } }
struct Tick: Shape { func path(in r: CGRect) -> Path { var q = Path(); q.move(to: p(r.width*0.0,r.height*0.54)); q.addLine(to: p(r.width*0.36,r.height*0.94)); q.addLine(to: p(r.width,r.height*0.06)); return q } }

struct Skin { var body: (Color, Color); var pocket: (Color, Color); var edge: Color; var shade: Color; var lining: (Color, Color); var seam: Color }
let white = Skin(body: (c(0xFFFFFF), c(0xF1EFF4)), pocket: (c(0xFBFAFC), c(0xE9E6EE)), edge: .white, shade: c(0x2B1B6B), lining: (c(0x7B5CFA), c(0x4A2BD0)), seam: c(0xC9C4D4))
let purple = Skin(body: (c(0x7A5CFB), c(0x6444EE)), pocket: (c(0x6F50F6), c(0x5233DC)), edge: c(0xA893FF), shade: c(0x160660), lining: (c(0x3C1FB4), c(0x2A128C)), seam: c(0x8F78FF))

struct Badge: View { var d: CGFloat; var rim: Color = .white
    var body: some View { ZStack {
        Circle().fill(rim)
        Circle().fill(v(c(0x3BDC86), c(0x1DB765))).padding(d*0.075)
        Tick().stroke(.white, style: StrokeStyle(lineWidth: d*0.105, lineCap: .round, lineJoin: .round)).frame(width: d*0.40, height: d*0.31)
    }.frame(width: d, height: d).compositingGroup().shadow(color: c(0x1B0F52, 0.32), radius: 16, y: 10) } }

/// A scalloped wax seal.
struct Scallop: Shape { func path(in r: CGRect) -> Path { var q = Path(); let R = r.width/2
    for i in 0...360 { let t = Double(i) * .pi/180; let k = R*(0.95+0.05*cos(t*12)); let pt = p(R+k*cos(t), R+k*sin(t)); i == 0 ? q.move(to: pt) : q.addLine(to: pt) }
    q.closeSubpath(); return q } }
struct Seal: View { var d: CGFloat
    var body: some View { ZStack {
        Scallop().fill(v(c(0x3ADB85), c(0x18A95B)))
        Circle().fill(c(0x27C571)).overlay(Circle().stroke(c(0x128A49, 0.55), lineWidth: 5)).padding(d*0.13)
        Tick().stroke(.white, style: StrokeStyle(lineWidth: d*0.10, lineCap: .round, lineJoin: .round)).frame(width: d*0.40, height: d*0.31)
    }.frame(width: d, height: d).compositingGroup().shadow(color: c(0x1B0F52, 0.34), radius: 14, y: 9) } }

struct At: View { var size: CGFloat; var color: Color
    var body: some View { Text("@").font(.system(size: size, weight: .medium)).foregroundStyle(color) } }

enum Kind: CaseIterable { case badge, seal, letter, violet }
struct Icon: View { let k: Kind
    var s: Skin { k == .violet ? purple : white }
    var body: some View {
        ZStack {
            Rectangle().fill(v(s.body.0, s.body.1))
            // opening
            ZStack {
                Opening().fill(v(s.lining.0, s.lining.1))
                FlapLine().stroke(s.shade.opacity(0.55), lineWidth: 46).blur(radius: 24)
                // letters
                Group {
                    RoundedRectangle(cornerRadius: 22).fill(c(0xCFC4FF)).frame(width: 590, height: 600).rotationEffect(.degrees(-4)).position(x: 402, y: 622)
                    RoundedRectangle(cornerRadius: 22).fill(v(.white, c(0xF3F1FA))).frame(width: 560, height: 640).rotationEffect(.degrees(2.5)).position(x: 416, y: 640)
                        .shadow(color: c(0x2A128C, 0.35), radius: 12, y: -2)
                }
                content
                PocketLine().stroke(c(0x2B1B6B, 0.30), lineWidth: 26).blur(radius: 15)
            }.clipShape(Opening())
            FlapLine().stroke(s.edge, lineWidth: 9).shadow(color: s.shade.opacity(0.30), radius: 5, y: 4).clipShape(Rectangle())
            // pocket
            Pocket().fill(v(s.pocket.0, s.pocket.1))
            Seams().stroke(s.seam, style: StrokeStyle(lineWidth: 6, lineCap: .round, dash: [20, 17]))
            PocketLine().stroke(s.edge, style: StrokeStyle(lineWidth: 9, lineJoin: .round))
            front
        }
        .frame(width: S, height: S)
        .clipShape(RoundedRectangle(cornerRadius: 186, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 186, style: .continuous).strokeBorder(v(.white.opacity(k == .violet ? 0.45 : 1), s.shade.opacity(0.16)), lineWidth: 5))
        .overlay { if k == .badge || k == .violet { Badge(d: 280).position(x: 654, y: 654) } }
        .shadow(color: .black.opacity(0.28), radius: 18, y: 12)
        .frame(width: 1024, height: 1024)
    }
    @ViewBuilder var content: some View {
        switch k {
        case .badge, .violet: At(size: 270, color: c(0x5A3AEC)).position(x: 412, y: 440)
        case .seal: At(size: 225, color: c(0x5A3AEC)).position(x: 412, y: 412)
        case .letter: Tick().stroke(v(c(0x34D67F), c(0x1AB562)), style: StrokeStyle(lineWidth: 58, lineCap: .round, lineJoin: .round)).frame(width: 218, height: 166).position(x: 412, y: 454)
        }
    }
    @ViewBuilder var front: some View {
        switch k {
        case .seal: Seal(d: 232).position(x: 412, y: 650)
        case .letter: At(size: 150, color: c(0x5A3AEC)).position(x: 412, y: 716)
        default: EmptyView()
        }
    }
}
struct Sheet: View { var body: some View {
    Grid(horizontalSpacing: 30, verticalSpacing: 30) {
        ForEach([0,2], id: \.self) { r in GridRow { ForEach([r,r+1], id: \.self) { i in cell(i) } } }
    }.padding(40).background(c(0xE4E4E8)) }
    func cell(_ i: Int) -> some View { VStack(spacing: 14) {
        ico(i, 460)
        HStack(spacing: 26) { Text("\(i+1)").font(.system(size: 40, weight: .semibold)).foregroundStyle(c(0x35383C)); ico(i,128); ico(i,64); ico(i,32); HStack(spacing: 14) { ico(i,96); ico(i,48) }.padding(12).background(c(0x1B1B1F), in: RoundedRectangle(cornerRadius: 20)) }
    }.padding(20) }
    func ico(_ i: Int, _ d: CGFloat) -> some View { Image(nsImage: imgs[i]).resizable().interpolation(.high).frame(width: d, height: d) } }

nonisolated(unsafe) var imgs: [NSImage] = []
@MainActor func save<V: View>(_ view: V, _ name: String) -> NSImage { let r = ImageRenderer(content: view); let g = r.cgImage!
    let rep = NSBitmapImageRep(cgImage: g); try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name)); return NSImage(cgImage: g, size: .zero) }
MainActor.assumeIsolated { for (i,k) in Kind.allCases.enumerated() { imgs.append(save(Icon(k: k), "concept-\(i+1).png")) }; _ = save(Sheet(), "concepts.png") }
