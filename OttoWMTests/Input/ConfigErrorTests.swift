import XCTest

final class ConfigErrorTests: XCTestCase {
    func testAWordOutsideItsSetIsReportedWithTheWordsItCanBe() {
        let cases: [(reason: ConfigError.Reason, description: String)] = [
            (.invalidDirection("up"), "direction must be one of north, east, south, west, got up"),
            (.invalidResize("up"), "resize must be one of wider, narrower, taller, shorter, got up"),
            (.invalidLayout("up"), "layout must be one of tall, ocd, got up"),
            (.invalidPagerStyle("up"), "pager-style must be one of system, classic, got up"),
        ]

        for testCase in cases {
            XCTAssertEqual(testCase.reason.description, testCase.description)
        }
    }
}
