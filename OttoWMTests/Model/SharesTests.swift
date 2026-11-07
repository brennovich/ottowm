import CoreGraphics
import XCTest

final class SharesTests: XCTestCase {
    func testSplitGivesEachLengthItsWeightAndHoldsALengthBelowItsFloorAtTheFloor() {
        let cases: [(name: String, weights: [CGFloat], floors: [CGFloat], lengths: [CGFloat]?)] = [
            ("by the weights", [1, 3], [0, 0], [75, 225]),
            ("a floor that pushes another below its own", [1, 1, 1], [150, 90, 0], [150, 90, 60]),
            ("floors over the length", [1, 1], [200, 101], nil),
        ]

        for (name, weights, floors, expected) in cases {
            XCTAssertEqual(Shares(weights: weights).split(300, floors: floors), expected, name)
        }
    }
}
