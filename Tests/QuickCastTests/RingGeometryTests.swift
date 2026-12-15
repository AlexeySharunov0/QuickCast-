import XCTest
import CoreGraphics
@testable import QuickCastCore

final class RingGeometryTests: XCTestCase {
    func testAngleDegrees() {
        let center = CGPoint(x: 0, y: 0)
        XCTAssertEqual(RingGeometry.angleDegrees(fromCenter: center, to: CGPoint(x: 0, y: 10)), 0, accuracy: 0.001)
        XCTAssertEqual(RingGeometry.angleDegrees(fromCenter: center, to: CGPoint(x: 10, y: 0)), 90, accuracy: 0.001)
        XCTAssertEqual(RingGeometry.angleDegrees(fromCenter: center, to: CGPoint(x: 0, y: -10)), 180, accuracy: 0.001)
        XCTAssertEqual(RingGeometry.angleDegrees(fromCenter: center, to: CGPoint(x: -10, y: 0)), 270, accuracy: 0.001)
    }

    func testSegmentAnglesCountAndCoverage() {
        let angles = RingGeometry.segmentAngles(count: 4, gapDegrees: 0)
        XCTAssertEqual(angles.count, 4)
        XCTAssertEqual(angles[0].start, -45, accuracy: 0.001)
        XCTAssertEqual(angles[0].end, 45, accuracy: 0.001)
        XCTAssertEqual(angles[3].end, 315, accuracy: 0.001)
    }

    func testMidAngle() {
        let angles = RingGeometry.segmentAngles(count: 4, gapDegrees: 0)
        XCTAssertEqual(RingGeometry.midAngle(angles[0]), 0, accuracy: 0.001)
    }

    func testIndexHitTesting() {
        let center = CGPoint(x: 100, y: 100)
        let angles = RingGeometry.segmentAngles(count: 4, gapDegrees: 0)

        // Directly above the center at radius 150 → angle 0 → segment 0.
        let top = CGPoint(x: 100, y: 250)
        XCTAssertEqual(RingGeometry.index(of: top, center: center, innerRadius: 90, outerRadius: 200, angles: angles), 0)

        // Inside the inner radius → no segment.
        let inner = CGPoint(x: 100, y: 130)
        XCTAssertNil(RingGeometry.index(of: inner, center: center, innerRadius: 90, outerRadius: 200, angles: angles))

        // Outside the outer radius → no segment.
        let outer = CGPoint(x: 100, y: 320)
        XCTAssertNil(RingGeometry.index(of: outer, center: center, innerRadius: 90, outerRadius: 200, angles: angles))
    }

    func testEmptyAnglesReturnNil() {
        let center = CGPoint(x: 0, y: 0)
        XCTAssertNil(RingGeometry.index(of: CGPoint(x: 100, y: 0), center: center, innerRadius: 0, outerRadius: 200, angles: []))
    }
}
