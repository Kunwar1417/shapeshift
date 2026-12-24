import Foundation

/// Pure math for the radial wheel: which slice is under a point.
/// Angles are measured clockwise from 12 o'clock, in radians, 0 ..< 2π.
/// Points are offsets from the wheel center with y pointing *down* (SwiftUI / screen-flipped).
public struct WheelGeometry: Sendable, Equatable {
    /// Center disc; releasing here cancels.
    public var hubRadius: Double = 58
    /// Outer edge of the inner (format) ring.
    public var innerRadius: Double = 150
    /// Outer edge of the outer (preset) ring.
    public var outerRadius: Double = 222
    /// Beyond this distance nothing is selected.
    public var dismissRadius: Double = 296
    /// Arc width of one preset segment.
    public var presetArc: Double = 34 * .pi / 180
    /// Extra angle on each side of a preset fan that still counts as inside it.
    public var fanTolerance: Double = 10 * .pi / 180

    public init() {}

    public enum Hit: Equatable, Sendable {
        case center
        case inner(Int)
        case outer(Int, Int) // (format index, preset index)
        case outside

        public var formatIndex: Int? {
            switch self {
            case .inner(let i), .outer(let i, _): i
            default: nil
            }
        }
    }

    // MARK: Angles

    public static func angle(dx: Double, dy: Double) -> Double {
        var a = atan2(dx, -dy)
        if a < 0 { a += 2 * .pi }
        return a
    }

    /// Signed shortest difference a − b, in (−π, π].
    public static func difference(_ a: Double, _ b: Double) -> Double {
        var d = (a - b).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi }
        if d <= -.pi { d += 2 * .pi }
        return d
    }

    public func sliceWidth(count: Int) -> Double { 2 * .pi / Double(max(count, 1)) }

    /// Center angle of format slice `index`. Slice 0 sits at 12 o'clock.
    public func sliceCenter(_ index: Int, count: Int) -> Double { Double(index) * sliceWidth(count: count) }

    public func sliceAngles(_ index: Int, count: Int) -> (start: Double, end: Double) {
        let c = sliceCenter(index, count: count), w = sliceWidth(count: count)
        return (c - w / 2, c + w / 2)
    }

    public func sliceIndex(at angle: Double, count: Int) -> Int {
        let w = sliceWidth(count: count)
        let shifted = (angle + w / 2).truncatingRemainder(dividingBy: 2 * .pi)
        return min(Int(shifted / w), count - 1)
    }

    /// Angles of preset `index` in the fan that opens outward from format slice `format`.
    public func presetAngles(_ index: Int, presetCount: Int, format: Int, formatCount: Int) -> (start: Double, end: Double) {
        let total = presetArc * Double(presetCount)
        let start = sliceCenter(format, count: formatCount) - total / 2 + presetArc * Double(index)
        return (start, start + presetArc)
    }

    /// Which preset of `format`'s fan lies at `angle`, if the angle is within the fan (plus tolerance).
    func presetIndex(at angle: Double, presetCount: Int, format: Int, formatCount: Int) -> Int? {
        guard presetCount > 1 else { return nil }
        let total = presetArc * Double(presetCount)
        let offset = Self.difference(angle, sliceCenter(format, count: formatCount))
        guard abs(offset) <= total / 2 + fanTolerance else { return nil }
        let raw = Int(((offset + total / 2) / presetArc).rounded(.down))
        return min(max(raw, 0), presetCount - 1)
    }

    // MARK: Hit testing

    /// - Parameters:
    ///   - presetCounts: number of presets for each format slice (1 means no outer ring).
    ///   - active: the format whose outer ring is currently open. Its fan "sticks" so you can
    ///     sweep across all its presets even where they overlap neighbouring slices.
    public func hit(dx: Double, dy: Double, presetCounts: [Int], active: Int?) -> Hit {
        let count = presetCounts.count
        guard count > 0 else { return .outside }
        let r = (dx * dx + dy * dy).squareRoot()
        if r < hubRadius { return .center }
        if r > dismissRadius { return .outside }

        let angle = Self.angle(dx: dx, dy: dy)
        let slice = sliceIndex(at: angle, count: count)
        if r <= innerRadius { return .inner(slice) }

        if let active, active < count,
           let preset = presetIndex(at: angle, presetCount: presetCounts[active], format: active, formatCount: count) {
            return .outer(active, preset)
        }
        if let preset = presetIndex(at: angle, presetCount: presetCounts[slice], format: slice, formatCount: count) {
            return .outer(slice, preset)
        }
        return .inner(slice)
    }
}
