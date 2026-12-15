import Foundation
import CoreGraphics

/// Pure geometry for the radial menu.
///
/// Convention: angles are expressed in degrees, measured **clockwise from 12 o'clock**
/// (the top of the screen), matching the AppKit global screen coordinate space where
/// `+y` points up. A point directly above the center has angle 0°, directly to the
/// right 90°, below 180° and left 270°.
public enum RingGeometry {
    /// Angle (degrees, 0–360) of `point` relative to `center`, clockwise from the top.
    public static func angleDegrees(fromCenter center: CGPoint, to point: CGPoint) -> Double {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let degrees = atan2(dx, dy) * 180 / .pi
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Splits a full (or partial) circle into `count` equal segments with a gap between
    /// neighbours. `startDegrees` is the angle of the **center** of the first segment
    /// (0 = 12 o'clock), so the first item sits at the top. Returns
    /// `(startDegrees, endDegrees)` pairs in clockwise order.
    public static func segmentAngles(
        count: Int,
        startDegrees: Double = 0,
        spanDegrees: Double = 360,
        gapDegrees: Double = 3
    ) -> [(start: Double, end: Double)] {
        guard count > 0 else { return [] }
        let step = spanDegrees / Double(count)
        return (0..<count).map { index in
            let center = startDegrees + step * Double(index)
            let start = center - step / 2 + gapDegrees / 2
            let end = center + step / 2 - gapDegrees / 2
            return (start, end)
        }
    }

    /// Mid-angle of a segment, useful for placing icons and labels.
    public static func midAngle(_ segment: (start: Double, end: Double)) -> Double {
        (segment.start + segment.end) / 2
    }

    /// Returns the index of the segment containing `point`, or `nil` when the point lies
    /// inside the inner radius, outside the outer radius, or in a gap.
    public static func index(
        of point: CGPoint,
        center: CGPoint,
        innerRadius: CGFloat,
        outerRadius: CGFloat,
        angles: [(start: Double, end: Double)]
    ) -> Int? {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let distance = hypot(dx, dy)
        guard distance >= innerRadius, distance <= outerRadius else { return nil }
        let degrees = angleDegrees(fromCenter: center, to: point)
        for (index, segment) in angles.enumerated() {
            if angleInRange(degrees, segment.start, segment.end) {
                return index
            }
        }
        return nil
    }

    static func angleInRange(_ degrees: Double, _ start: Double, _ end: Double) -> Bool {
        let relative = normalized(degrees - start)
        let length = normalized(end - start)
        return relative <= length
    }

    static func normalized(_ value: Double) -> Double {
        let rem = value.truncatingRemainder(dividingBy: 360)
        return rem >= 0 ? rem : rem + 360
    }
}
