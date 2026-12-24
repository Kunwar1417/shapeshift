import ShapeshiftCore
import SwiftUI

/// An annular sector with continuous rounded corners and parallel-edged gaps between neighbours.
/// Angles are clockwise from 12 o'clock, matching `WheelGeometry`.
struct RingSegment: Shape {
    var start: Double
    var end: Double
    var innerRadius: Double
    var outerRadius: Double
    /// Gap between neighbouring segments, in points (constant width, not constant angle).
    var gap: Double = 6
    var cornerRadius: Double = 14

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>> {
        get { AnimatablePair(AnimatablePair(start, end), AnimatablePair(innerRadius, outerRadius)) }
        set {
            start = newValue.first.first; end = newValue.first.second
            innerRadius = newValue.second.first; outerRadius = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        func point(_ r: Double, _ a: Double) -> CGPoint { CGPoint(x: c.x + r * sin(a), y: c.y - r * cos(a)) }

        let ro = outerRadius, ri = max(innerRadius, 1)
        let o0 = start + gap / 2 / ro, o1 = end - gap / 2 / ro
        let i0 = start + gap / 2 / ri, i1 = end - gap / 2 / ri
        guard o1 > o0, i1 > i0 else { return Path() }

        let radius = max(0, min(cornerRadius, (ro - ri) / 2 - 0.5, (i1 - i0) * ri / 2 - 0.5))

        // Polygon: outer arc forward, inner arc backward. Only the four corners get rounded; arc points
        // near a corner are skipped so the tangent arc has room.
        var vertices: [CGPoint] = []
        var corners = Set<Int>()
        func arc(_ r: Double, from a0: Double, to a1: Double) {
            let steps = max(2, Int(abs(a1 - a0) / 0.025))
            let skip = 1.6 * radius / r
            for k in 1..<steps {
                let a = a0 + (a1 - a0) * Double(k) / Double(steps)
                if abs(a - a0) > skip, abs(a1 - a) > skip { vertices.append(point(r, a)) }
            }
        }
        corners.insert(vertices.count); vertices.append(point(ro, o0))
        arc(ro, from: o0, to: o1)
        corners.insert(vertices.count); vertices.append(point(ro, o1))
        corners.insert(vertices.count); vertices.append(point(ri, i1))
        arc(ri, from: i1, to: i0)
        corners.insert(vertices.count); vertices.append(point(ri, i0))

        var path = Path()
        let last = vertices[vertices.count - 1], first = vertices[0]
        path.move(to: CGPoint(x: (last.x + first.x) / 2, y: (last.y + first.y) / 2))
        for (i, v) in vertices.enumerated() {
            let next = vertices[(i + 1) % vertices.count]
            if corners.contains(i), radius > 0 {
                path.addArc(tangent1End: v, tangent2End: next, radius: radius)
            } else {
                path.addLine(to: v)
            }
        }
        path.closeSubpath()
        return path
    }
}

extension TargetFormat {
    /// Restrained accent, used as a glass tint.
    var accent: Color {
        switch self {
        case .png: Color(red: 0.19, green: 0.74, blue: 0.78)     // teal
        case .jpeg: Color(red: 1.00, green: 0.58, blue: 0.20)    // orange
        case .heic: Color(red: 0.38, green: 0.40, blue: 0.95)    // indigo
        case .avif: Color(red: 0.69, green: 0.40, blue: 0.95)    // purple
        case .tiff: Color(red: 0.24, green: 0.80, blue: 0.62)    // mint
        case .gif: Color(red: 1.00, green: 0.36, blue: 0.62)     // pink
        case .bmp: Color(red: 0.56, green: 0.58, blue: 0.64)     // graphite
        case .pdf, .combinedPDF, .compressedPDF: Color(red: 1.00, green: 0.27, blue: 0.27) // red
        case .docx, .rtf, .odt: Color(red: 0.20, green: 0.48, blue: 1.00) // blue
        case .html: Color(red: 0.95, green: 0.45, blue: 0.25)
        case .txt: Color(red: 0.55, green: 0.60, blue: 0.70)
        }
    }
}
