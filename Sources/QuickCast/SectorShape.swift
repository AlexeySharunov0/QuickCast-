import SwiftUI

/// A single radial-menu wedge. Angles use QuickCast's convention (degrees clockwise from
/// 12 o'clock) and are converted to SwiftUI angles internally.
struct SectorShape: Shape {
    let startDegrees: Double
    let endDegrees: Double
    let innerRadius: CGFloat
    let outerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let start = Angle(degrees: startDegrees - 90)
        let end = Angle(degrees: endDegrees - 90)

        var path = Path()
        path.addArc(center: center, radius: outerRadius, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: center, radius: innerRadius, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}
