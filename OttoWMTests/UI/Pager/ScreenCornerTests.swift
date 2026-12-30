import XCTest

final class ScreenCornerTests: XCTestCase {
    func testTheRadiusIsTheAppKitOverrideOrElseTheWindowCornersOfTheMacOSVersion() {
        let cases: [(override: CGFloat?, majorVersion: Int, radius: CGFloat)] = [
            (nil, 15, 9),
            (nil, 26, 16),
            (10, 26, 10),
        ]

        for testCase in cases {
            let version = OperatingSystemVersion(majorVersion: testCase.majorVersion, minorVersion: 0, patchVersion: 0)
            XCTAssertEqual(
                ScreenCorner.radius(override: testCase.override, on: version),
                testCase.radius,
                "override \(String(describing: testCase.override)) on macOS \(testCase.majorVersion)"
            )
        }
    }

    func testADisplayWhosePanelRoundsTheTopCornersNeedsOnlyTheBottomMasks() {
        XCTAssertEqual(ScreenCorner.masked(topCornersAreRounded: false), ScreenCorner.allCases)
        XCTAssertEqual(ScreenCorner.masked(topCornersAreRounded: true), [.bottomLeft, .bottomRight])
    }

    func testEachCornerSitsInItsCornerOfTheScreen() {
        let screenFrame = CGRect(x: 1792, y: -200, width: 2560, height: 1440)

        let frames = ScreenCorner.allCases.map { $0.frame(in: screenFrame, radius: 16) }

        XCTAssertEqual(frames, [
            CGRect(x: 1792, y: 1224, width: 16, height: 16),
            CGRect(x: 4336, y: 1224, width: 16, height: 16),
            CGRect(x: 1792, y: -200, width: 16, height: 16),
            CGRect(x: 4336, y: -200, width: 16, height: 16),
        ])
    }

    func testTheMaskFillsOnlyTheScreenCornerOfItsSquare() {
        let points = [CGPoint(x: 1, y: 1), CGPoint(x: 15, y: 1), CGPoint(x: 1, y: 15), CGPoint(x: 15, y: 15)]
        let cases: [(corner: ScreenCorner, filled: CGPoint)] = [
            (.topLeft, CGPoint(x: 1, y: 1)),
            (.topRight, CGPoint(x: 15, y: 1)),
            (.bottomLeft, CGPoint(x: 1, y: 15)),
            (.bottomRight, CGPoint(x: 15, y: 15)),
        ]

        for testCase in cases {
            let mask = testCase.corner.mask(radius: 16)

            XCTAssertEqual(points.filter { mask.contains($0) }, [testCase.filled], "\(testCase.corner)")
        }
    }

    func testTheMaskHidesPastItsScreenCorner() {
        let cases: [(corner: ScreenCorner, offset: CGSize)] = [
            (.topLeft, CGSize(width: -16, height: -16)),
            (.topRight, CGSize(width: 16, height: -16)),
            (.bottomLeft, CGSize(width: -16, height: 16)),
            (.bottomRight, CGSize(width: 16, height: 16)),
        ]

        for testCase in cases {
            XCTAssertEqual(testCase.corner.hiddenOffset(radius: 16), testCase.offset, "\(testCase.corner)")
        }
    }
}
