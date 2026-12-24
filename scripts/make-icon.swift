// Renders the Shapeshift app icon: a white ghost on electric violet, its top-right corner peeling
// back like a sticker to reveal its new color underneath.
//
//   swift scripts/make-icon.swift <output-dir>
//
// Writes icon_1024.png plus an AppIcon.iconset with every size macOS needs (feed it to `iconutil`).
import AppKit
import SwiftUI

extension Color {
    init(_ hex: UInt32, _ a: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: a)
    }
}

// MARK: Geometry

/// Ghost with a round dome and three round feet.
struct GhostShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let rad = r.width / 2
        let foot = r.width / 6           // radius of each foot
        let base = r.maxY - foot
        p.move(to: CGPoint(x: r.minX, y: base))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + rad))
        p.addArc(center: CGPoint(x: r.midX, y: r.minY + rad), radius: rad,
                 startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: base))
        for i in 0..<3 { // right to left, each a half circle hanging down
            let cx = r.maxX - foot - CGFloat(i) * foot * 2
            p.addArc(center: CGPoint(x: cx, y: base), radius: foot,
                     startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        }
        p.closeSubpath()
        return p
    }
}

/// The fold line, as two points in unit coordinates of the ghost's frame.
let foldA = CGPoint(x: 0.46, y: 0.0)
let foldB = CGPoint(x: 1.0, y: 0.50)

func foldPoints(in r: CGRect) -> (CGPoint, CGPoint) {
    (CGPoint(x: r.minX + foldA.x * r.width, y: r.minY + foldA.y * r.height),
     CGPoint(x: r.minX + foldB.x * r.width, y: r.minY + foldB.y * r.height))
}

/// Half-plane beyond the fold line (the corner that peels).
func beyondFold(in r: CGRect) -> Path {
    let (a, b) = foldPoints(in: r)
    let len = hypot(b.x - a.x, b.y - a.y)
    let u = CGPoint(x: (b.x - a.x) / len, y: (b.y - a.y) / len)
    let n = CGPoint(x: u.y, y: -u.x) // points up-right, away from the body
    let big: CGFloat = 4000
    var p = Path()
    p.move(to: CGPoint(x: a.x - u.x * big, y: a.y - u.y * big))
    p.addLine(to: CGPoint(x: b.x + u.x * big, y: b.y + u.y * big))
    p.addLine(to: CGPoint(x: b.x + u.x * big + n.x * big, y: b.y + u.y * big + n.y * big))
    p.addLine(to: CGPoint(x: a.x - u.x * big + n.x * big, y: a.y - u.y * big + n.y * big))
    p.closeSubpath()
    return p
}

/// Mirror across the fold line.
func reflection(in r: CGRect) -> CGAffineTransform {
    let (a, b) = foldPoints(in: r)
    let angle = atan2(b.y - a.y, b.x - a.x)
    return CGAffineTransform(translationX: a.x, y: a.y)
        .rotated(by: angle)
        .scaledBy(x: 1, y: -1)
        .rotated(by: -angle)
        .translatedBy(x: -a.x, y: -a.y)
}

struct GhostBody: Shape {     // ghost minus the peeled corner
    func path(in r: CGRect) -> Path { GhostShape().path(in: r).subtracting(beyondFold(in: r)) }
}
struct Revealed: Shape {      // where the corner was: the new color shows through
    func path(in r: CGRect) -> Path { GhostShape().path(in: r).intersection(beyondFold(in: r)) }
}
struct Flap: Shape {          // the corner folded back over the body
    func path(in r: CGRect) -> Path { Revealed().path(in: r).applying(reflection(in: r)) }
}

// MARK: Icon

struct Icon: View {
    let w: CGFloat = 390, h: CGFloat = 450
    var body: some View {
        let squircle = RoundedRectangle(cornerRadius: 186, style: .continuous)
        ZStack {
            LinearGradient(colors: [Color(0x7C5CFF), Color(0x4B2BE8)], startPoint: .top, endPoint: .bottom)
            ZStack {
                // contact shadow of the whole glyph
                GhostShape().fill(Color(0x2A1690).opacity(0.45)).frame(width: w, height: h)
                    .blur(radius: 22).offset(y: 16)
                // the new self, revealed under the peel
                Revealed().fill(LinearGradient(colors: [Color(0xFFB03A), Color(0xFF4F7B)],
                                               startPoint: .topTrailing, endPoint: .bottomLeading))
                    .frame(width: w, height: h)
                // the ghost
                GhostBody().fill(LinearGradient(colors: [.white, Color(0xF0EEFB)], startPoint: .top, endPoint: .bottom))
                    .frame(width: w, height: h)
                // eyes: negative space
                HStack(spacing: 44) {
                    Capsule().fill(Color(0x4B2BE8)).frame(width: 40, height: 62)
                    Capsule().fill(Color(0x4B2BE8)).frame(width: 40, height: 62)
                }
                .offset(x: -14, y: -12)
                // shadow the flap casts on the body
                Flap().fill(Color(0x2A1690).opacity(0.35)).frame(width: w, height: h)
                    .blur(radius: 10).offset(x: -6, y: 10)
                    .mask(GhostBody().frame(width: w, height: h))
                // the flap: back of the sticker, lit from the fold
                Flap().fill(LinearGradient(colors: [Color(0xD9D4F2), Color(0xFFFFFF)],
                                           startPoint: .topTrailing, endPoint: .bottomLeading))
                    .frame(width: w, height: h)
            }
            .offset(y: 8)
            // glass rim and top sheen of the icon material
            squircle.strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0), .white.opacity(0.12)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 4)
            squircle.fill(LinearGradient(colors: [.white.opacity(0.08), .clear], startPoint: .top, endPoint: .center))
        }
        .frame(width: 824, height: 824)
        .clipShape(squircle)
        .shadow(color: .black.opacity(0.28), radius: 18, y: 12)
        .frame(width: 1024, height: 1024)
    }
}

// MARK: Output

@MainActor func render(size: Int) -> CGImage {
    let renderer = ImageRenderer(content: Icon())
    renderer.scale = CGFloat(size) / 1024
    return renderer.cgImage!
}

@MainActor func write(_ image: CGImage, to url: URL) {
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
}

MainActor.assumeIsolated {
    let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
    let iconset = out.appendingPathComponent("AppIcon.iconset")
    try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    write(render(size: 1024), to: out.appendingPathComponent("icon_1024.png"))
    for base in [16, 32, 128, 256, 512] {
        write(render(size: base), to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
        write(render(size: base * 2), to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
    }
    print("wrote \(out.path)")
}
