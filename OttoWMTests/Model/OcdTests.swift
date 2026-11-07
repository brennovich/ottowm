import CoreGraphics
import XCTest

final class OcdTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1792, height: 1120)

    private func tidied(
        _ frames: [CGWindowID: CGRect],
        minimums: [CGWindowID: CGSize] = [:],
        fixedSizes: [CGWindowID: CGSize] = [:],
        within bounds: CGRect? = nil,
        floor: CGFloat = 20
    ) -> [CGWindowID: CGRect]? {
        let bounds = bounds ?? screen
        let ocd = Ocd(around: 1, frames: frames).fitted(to: minimums, fixedSizes: fixedSizes, within: bounds, gap: 20, floor: floor)
        return ocd.map { Dictionary(uniqueKeysWithValues: zip($0.windowIds, $0.slots(within: bounds, gap: 20))) }
    }

    func testANewWindowBreaksAnOcd() {
        XCTAssertTrue(Ocd.coversEveryWindow)
    }

    func testTheWindowsKeepTheirPlacesInABlockCenteredOnTheScreenWithTheirEdgesLinedUp() {
        let ghostty = CGRect(x: 193, y: 47, width: 952, height: 860)
        let reminders = CGRect(x: 990, y: 119, width: 350, height: 571)

        let cases: [(name: String, black: CGRect, slots: [CGWindowID: CGRect])] = [
            ("one window beside two stacked", CGRect(x: 896, y: 498, width: 350, height: 350), [
                1: CGRect(x: 235, y: 89.5, width: 952, height: 941),
                2: CGRect(x: 1207, y: 89.5, width: 350, height: 571),
                3: CGRect(x: 1207, y: 680.5, width: 350, height: 350),
            ]),
            ("a cut by the overlap relative to the shorter side", CGRect(x: 846, y: 498, width: 400, height: 350), [
                1: CGRect(x: 210, y: 89.5, width: 952, height: 941),
                2: CGRect(x: 1182, y: 89.5, width: 400, height: 571),
                3: CGRect(x: 1182, y: 680.5, width: 400, height: 350),
            ]),
        ]

        for (name, black, expected) in cases {
            XCTAssertEqual(tidied([1: ghostty, 2: reminders, 3: black]), expected, name)
        }
    }

    func testThePartsOfAShorterSideShareTheExtraLengthByTheirSizes() {
        let frames: [CGWindowID: CGRect] = [
            1: CGRect(x: 0, y: 0, width: 200, height: 540),
            2: CGRect(x: 220, y: 0, width: 200, height: 100),
            3: CGRect(x: 220, y: 120, width: 200, height: 300),
        ]

        XCTAssertEqual(tidied(frames, within: CGRect(x: 0, y: 0, width: 1000, height: 1000)), [
            1: CGRect(x: 290, y: 230, width: 200, height: 540),
            2: CGRect(x: 510, y: 230, width: 200, height: 130),
            3: CGRect(x: 510, y: 380, width: 200, height: 390),
        ])
    }

    func testWindowsOverlappingAsMuchEitherWayGoSideBySideOnAWideScreenAndStackedOnATallOne() {
        let frames: [CGWindowID: CGRect] = [
            1: CGRect(x: 0, y: 0, width: 100, height: 100),
            2: CGRect(x: 10, y: 10, width: 100, height: 100),
        ]

        let cases: [(name: String, bounds: CGRect, slots: [CGWindowID: CGRect])] = [
            ("wide", CGRect(x: 0, y: 0, width: 1000, height: 500), [
                1: CGRect(x: 390, y: 200, width: 100, height: 100),
                2: CGRect(x: 510, y: 200, width: 100, height: 100),
            ]),
            ("tall", CGRect(x: 0, y: 0, width: 500, height: 1000), [
                1: CGRect(x: 200, y: 390, width: 100, height: 100),
                2: CGRect(x: 200, y: 510, width: 100, height: 100),
            ]),
        ]

        for (name, bounds, expected) in cases {
            XCTAssertEqual(tidied(frames, within: bounds), expected, name)
        }
    }

    func testABlockLargerThanTheScreenShrinksByTheSizesDownToTheMinimums() {
        let frames: [CGWindowID: CGRect] = [
            1: CGRect(x: 0, y: 0, width: 300, height: 200),
            2: CGRect(x: 310, y: 0, width: 300, height: 200),
        ]
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)

        let cases: [(name: String, minimums: [CGWindowID: CGSize], slots: [CGWindowID: CGRect]?)] = [
            ("by the sizes", [:], [
                1: CGRect(x: 0, y: 50, width: 190, height: 200),
                2: CGRect(x: 210, y: 50, width: 190, height: 200),
            ]),
            ("a window held at its minimum", [1: CGSize(width: 250, height: 0)], [
                1: CGRect(x: 0, y: 50, width: 250, height: 200),
                2: CGRect(x: 270, y: 50, width: 130, height: 200),
            ]),
            ("minimums over the screen", [1: CGSize(width: 250, height: 0), 2: CGSize(width: 131, height: 0)], nil),
        ]

        for (name, minimums, expected) in cases {
            XCTAssertEqual(tidied(frames, minimums: minimums, within: bounds), expected, name)
        }
    }

    func testWindowsInARowShrinkAlike() {
        let frames: [CGWindowID: CGRect] = [
            1: CGRect(x: 0, y: 0, width: 300, height: 200),
            2: CGRect(x: 310, y: 0, width: 300, height: 200),
            3: CGRect(x: 620, y: 0, width: 300, height: 200),
        ]

        XCTAssertEqual(tidied(frames, within: CGRect(x: 0, y: 0, width: 400, height: 300)), [
            1: CGRect(x: 0, y: 50, width: 120, height: 200),
            2: CGRect(x: 140, y: 50, width: 120, height: 200),
            3: CGRect(x: 280, y: 50, width: 120, height: 200),
        ])
    }

    func testAWindowSmallerThanTheFloorGrowsToIt() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)

        XCTAssertEqual(
            tidied([1: CGRect(x: 0, y: 0, width: 10, height: 10)], within: bounds, floor: 20),
            [1: CGRect(x: 40, y: 40, width: 20, height: 20)]
        )
    }

    func testAFixedSizeWindowKeepsItsSizeAtTheTopLeftOfItsCell() {
        let frames: [CGWindowID: CGRect] = [
            1: CGRect(x: 0, y: 0, width: 100, height: 100),
            2: CGRect(x: 120, y: 0, width: 300, height: 300),
        ]

        let slots = tidied(frames, fixedSizes: [1: CGSize(width: 100, height: 100)], within: CGRect(x: 0, y: 0, width: 400, height: 300))

        XCTAssertEqual(slots, [
            1: CGRect(x: 0, y: 0, width: 100, height: 100),
            2: CGRect(x: 120, y: 0, width: 280, height: 300),
        ])
    }
}
