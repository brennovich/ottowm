import XCTest

final class PagerTests: XCTestCase {
    private let over = CGRect(x: 1700, y: 1000, width: 800, height: 600)
    private let away = CGRect(x: 0, y: 0, width: 800, height: 600)

    private let desktop = StubDesktop()
    private var tabOnScreen = true
    private var requestedChecks = 0
    private var views: [SlidingView] = []

    private lazy var pager = Pager(
        workspaces: Workspaces(tabGroups: TabGroups(tabCount: { _ in 1 }, frame: { _ in nil })),
        desktop: desktop,
        isOnScreen: { _ in self.tabOnScreen },
        hasRoundedTopCorners: { $0 == Display.external.id },
        panel: { level, view in
            self.views.append(view)
            return StubPanel(level: level, content: view)
        }
    )

    private var tab: PagerTabView? { views.first as? PagerTabView }
    private var cornerMasksRevealed: [Bool] { views.suffix(4).map(\.isRevealed) }

    override func setUp() {
        super.setUp()
        pager.requestCheck = { self.requestedChecks += 1 }
    }

    func testTheStyleIsTheTabStyle() {
        pager.style = .classic

        XCTAssertEqual((views.first as? PagerTabView)?.style, .classic)
    }

    func testDismissingAPagerThatIsNotShownIsDoneAtOnce() {
        var done = false

        pager.dismiss { done = true }

        XCTAssertTrue(done)
    }

    func testAWindowOverTheTabRetractsItAndMovingAwayRestoresIt() {
        pager.isEnabled = true

        pager.check(against: [1: over])
        XCTAssertTrue(pager.isRetracted)
        XCTAssertTrue(pager.isCueRetracted)

        pager.check(against: [1: away])
        XCTAssertFalse(pager.isRetracted)
        XCTAssertFalse(pager.isCueRetracted)
    }

    func testHoveringTheRetractedTabRestoresItUntilThePointerLeaves() {
        pager.isEnabled = true
        pager.check(against: [1: over])

        tab?.hoverChanged?(true)
        XCTAssertFalse(pager.isRetracted)
        XCTAssertFalse(pager.isCueRetracted)

        tab?.hoverChanged?(false)
        XCTAssertTrue(pager.isRetracted)
        XCTAssertTrue(pager.isCueRetracted)
    }

    func testACheckWhileTheTabIsHoveredLeavesItRestored() {
        pager.isEnabled = true
        tab?.hoverChanged?(true)

        pager.check(against: [1: over])

        XCTAssertFalse(pager.isRetracted)
    }

    func testAHoverIsForgottenWhereThePanelCanLeaveThePointerWithoutAnExit() {
        let cases: [(name: String, leave: () -> Void)] = [
            ("pager turned off and on", { self.pager.isEnabled = false; self.pager.isEnabled = true }),
            ("native Space change", { self.desktop.report(.nativeSpaceChange) }),
            ("display change", { self.desktop.report(.displayChange(DisplayChange(from: .standard, to: .standard))) }),
        ]
        pager.isEnabled = true

        for testCase in cases {
            tab?.hoverChanged?(true)

            testCase.leave()
            pager.check(against: [1: over])

            XCTAssertTrue(pager.isRetracted, testCase.name)
        }
    }

    func testTheCueShowsWhileSecureInputIsSet() {
        pager.isEnabled = true

        pager.secureInputChanged(true)
        XCTAssertTrue(pager.isCueShown)

        pager.secureInputChanged(false)
        XCTAssertFalse(pager.isCueShown)
    }

    func testTheCueShowsOnlyOnceThePagerIsShown() {
        pager.secureInputChanged(true)
        XCTAssertFalse(pager.isCueShown)

        pager.isEnabled = true

        XCTAssertTrue(pager.isCueShown)
    }

    func testTurningThePagerOffTakesTheCueWithIt() {
        pager.isEnabled = true
        pager.secureInputChanged(true)
        let done = expectation(description: "the pager has slid out")

        pager.dismiss { done.fulfill() }

        XCTAssertFalse(pager.isCueShown)
        wait(for: [done], timeout: 1)
    }

    func testWhileTheTabIsNotOnScreenTheCheckLeavesItAsItIs() {
        tabOnScreen = false
        pager.isEnabled = true

        pager.check(against: [1: over])

        XCTAssertFalse(pager.isRetracted)
    }

    func testADisplayChangeChecksAgainstTheNewDisplay() {
        desktop.report(.displayChange(DisplayChange(from: .standard, to: .external)))
        XCTAssertEqual(requestedChecks, 1)

        pager.isEnabled = true
        pager.check(against: [1: CGRect(x: 2000, y: 1000, width: 800, height: 600)])
        XCTAssertTrue(pager.isRetracted)
    }

    func testOnlyTheBottomMasksShowOnADisplayWhosePanelRoundsTheTopCorners() {
        desktop.report(.displayChange(DisplayChange(from: .standard, to: .external)))

        pager.isEnabled = true

        XCTAssertEqual(cornerMasksRevealed, [false, false, true, true])
    }

    func testTheMasksFollowTheDisplayChange() {
        pager.isEnabled = true
        XCTAssertEqual(cornerMasksRevealed, [true, true, true, true])

        desktop.report(.displayChange(DisplayChange(from: .standard, to: .external)))
        XCTAssertEqual(cornerMasksRevealed, [false, false, true, true])

        desktop.report(.displayChange(DisplayChange(from: .external, to: .standard)))
        XCTAssertEqual(cornerMasksRevealed, [true, true, true, true])
    }

    func testANativeSpaceChangeChecksAgain() {
        desktop.report(.nativeSpaceChange)

        XCTAssertEqual(requestedChecks, 1)
    }
}
