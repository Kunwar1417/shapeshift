import AppKit
import SwiftUI

/// The peeling ghost from the app icon, as a single-color template image for the menu bar.
/// Geometry matches `scripts/make-icon.swift` (keep them in step if the icon changes).
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let r = CGRect(x: 2.75, y: 1.25, width: 12.5, height: 15)
            let ghost = ghostPath(in: r)
            let beyond = beyondFold(in: r)
            let body = ghost.subtracting(beyond)
            let flap = ghost.intersection(beyond).applying(reflection(in: r))

            ctx.addPath(body.cgPath)
            ctx.fillPath()
            // eyes and a hairline gap around the flap are cut out, so the template reads in one color
            ctx.setBlendMode(.clear)
            // same proportions as the app icon's eyes
            for x in [r.minX + r.width * 0.29, r.minX + r.width * 0.50] {
                ctx.addPath(Path(roundedRect: CGRect(x: x, y: r.minY + r.height * 0.42, width: 1.6, height: 2.5),
                                 cornerRadius: 0.8).cgPath)
            }
            ctx.fillPath()
            ctx.setLineWidth(1.0)
            ctx.addPath(flap.cgPath)
            ctx.strokePath()
            ctx.setBlendMode(.normal)
            ctx.addPath(flap.cgPath)
            ctx.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Shapeshift"
        return image
    }()

    static func ghostPath(in r: CGRect) -> Path {
        var p = Path()
        let rad = r.width / 2, foot = r.width / 6, base = r.maxY - foot
        p.move(to: CGPoint(x: r.minX, y: base))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + rad))
        p.addArc(center: CGPoint(x: r.midX, y: r.minY + rad), radius: rad,
                 startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: base))
        for i in 0..<3 {
            let cx = r.maxX - foot - CGFloat(i) * foot * 2
            p.addArc(center: CGPoint(x: cx, y: base), radius: foot, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        }
        p.closeSubpath()
        return p
    }

    private static func fold(in r: CGRect) -> (CGPoint, CGPoint) {
        (CGPoint(x: r.minX + 0.46 * r.width, y: r.minY), CGPoint(x: r.maxX, y: r.minY + 0.5 * r.height))
    }

    static func beyondFold(in r: CGRect) -> Path {
        let (a, b) = fold(in: r)
        let len = hypot(b.x - a.x, b.y - a.y)
        let u = CGPoint(x: (b.x - a.x) / len, y: (b.y - a.y) / len), n = CGPoint(x: u.y, y: -u.x), big: CGFloat = 100
        var p = Path()
        p.move(to: CGPoint(x: a.x - u.x * big, y: a.y - u.y * big))
        p.addLine(to: CGPoint(x: b.x + u.x * big, y: b.y + u.y * big))
        p.addLine(to: CGPoint(x: b.x + u.x * big + n.x * big, y: b.y + u.y * big + n.y * big))
        p.addLine(to: CGPoint(x: a.x - u.x * big + n.x * big, y: a.y - u.y * big + n.y * big))
        p.closeSubpath()
        return p
    }

    static func reflection(in r: CGRect) -> CGAffineTransform {
        let (a, b) = fold(in: r)
        let angle = atan2(b.y - a.y, b.x - a.x)
        return CGAffineTransform(translationX: a.x, y: a.y).rotated(by: angle).scaledBy(x: 1, y: -1)
            .rotated(by: -angle).translatedBy(x: -a.x, y: -a.y)
    }
}
