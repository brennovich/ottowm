import XCTest

final class PagerTabViewTests: XCTestCase {
    private let bounds = CGRect(origin: .zero, size: TabShape.size)
    private let view = PagerTabView(number: .stub())

    func testRetractSqueezesTheShapeAgainstTheRightEdgeAndMovesTheBadgeOut() {
        view.retract()

        XCTAssertEqual(view.shapeLayer.frame, CGRect(x: bounds.maxX - 20, y: 0, width: 20, height: bounds.height))
        XCTAssertGreaterThanOrEqual(view.badgeLayer.frame.minX, bounds.maxX)
        XCTAssertTrue(view.isRetracted)
    }

    func testRestoreReturnsTheShapeAndTheBadgeToTheirFullFrames() {
        view.retract()

        view.restore()

        XCTAssertEqual(view.shapeLayer.frame, bounds)
        XCTAssertEqual(view.badgeLayer.frame, PagerTabView.badge)
        XCTAssertFalse(view.isRetracted)
    }

    func testOnlyAnOptionClickOnTheTabIsReported() throws {
        let cases: [(name: String, flags: NSEvent.ModifierFlags, reported: Int)] = [
            ("option click", .option, 1),
            ("plain click", [], 0),
            ("shift click", .shift, 0),
        ]

        for testCase in cases {
            var clicks = 0
            let view = PagerTabView(number: .stub())
            view.optionClicked = { clicks += 1 }
            let window = NSWindow.offscreen(hosting: view)

            view.mouseDown(with: try mouseEvent(.leftMouseDown, flags: testCase.flags, in: window))

            XCTAssertEqual(clicks, testCase.reported, testCase.name)
        }
    }

    func testAHoverStartsOverTheRetractedWidthAndEndsWhenThePointerLeavesTheTab() throws {
        let window = NSWindow.offscreen(hosting: view)
        var reported: [Bool] = []
        view.hoverChanged = { reported.append($0) }

        view.mouseMoved(with: try mouseEvent(.mouseMoved, at: CGPoint(x: 33, y: 20), in: window))
        XCTAssertEqual(reported, [])

        view.mouseEntered(with: try mouseEvent(.mouseMoved, at: CGPoint(x: 35, y: 20), in: window))
        XCTAssertEqual(reported, [true])

        view.mouseExited(with: try mouseEvent(.mouseMoved, at: CGPoint(x: -1, y: 20), in: window))
        XCTAssertEqual(reported, [true, false])

        view.mouseMoved(with: try mouseEvent(.mouseMoved, at: CGPoint(x: 35, y: 20), in: window))
        XCTAssertEqual(reported, [true, false, true])
    }

    func testThePointerIsTrackedWhileOttoWMIsInactive() {
        XCTAssertTrue(view.trackingAreas.contains {
            $0.options.isSuperset(of: [.mouseEnteredAndExited, .mouseMoved, .activeAlways])
        })
    }

    func testPressingShrinksTheTabTowardTheScreenCorner() throws {
        let window = NSWindow.offscreen(hosting: view)

        view.mouseDown(with: try mouseEvent(.leftMouseDown, in: window))

        let pressed = view.bodyLayer.frame
        XCTAssertLessThan(pressed.width, bounds.width)
        XCTAssertLessThan(pressed.height, bounds.height)
        XCTAssertEqual(pressed.maxX, bounds.maxX, accuracy: 0.001)
        XCTAssertEqual(pressed.maxY, bounds.maxY, accuracy: 0.001)
    }

    func testReleasingReturnsTheTabToItsFullFrame() throws {
        let window = NSWindow.offscreen(hosting: view)
        view.mouseDown(with: try mouseEvent(.leftMouseDown, in: window))

        view.mouseUp(with: try mouseEvent(.leftMouseUp, in: window))

        XCTAssertEqual(view.bodyLayer.frame, bounds)
    }

    func testTheTabTakesTheFirstClickWhileItsPanelIsNotKey() {
        XCTAssertTrue(view.acceptsFirstMouse(for: nil))
    }

    func testTheTabAcceptsClicksOnItsPanel() {
        XCTAssertTrue(view.acceptsClicks)
    }

    func testTheNumberRollsOnlyWhileTheTabIsRevealed() {
        let cases: [(name: String, prepare: (PagerTabView) -> Void, rolling: [[String]])] = [
            ("revealed", { $0.reveal() }, [[RollingNumber.animationKey], [RollingNumber.animationKey]]),
            ("never revealed", { _ in }, []),
            ("concealed after a reveal", { $0.reveal(); $0.conceal {} }, []),
        ]

        for testCase in cases {
            let number = RollingNumber.stub()
            let view = PagerTabView(number: number)
            withExtendedLifetime(NSWindow.offscreen(hosting: view)) {
                testCase.prepare(view)

                view.show(workspace: 2)
            }

            XCTAssertEqual(number.rolling, testCase.rolling, testCase.name)
            XCTAssertEqual(number.shownValue, "2", testCase.name)
        }
    }

    func testTheBadgeIsBlackWithAWhiteNumberOnlyInTheLightAppearance() {
        let cases: [(appearance: NSAppearance.Name, badge: NSColor, digits: NSColor)] = [
            (.darkAqua, .white, .black),
            (.aqua, .black, .white),
        ]

        for testCase in cases {
            let number = RollingNumber.stub()
            let view = PagerTabView(number: number)

            view.appearance = NSAppearance(named: testCase.appearance)

            XCTAssertEqual(view.badgeLayer.backgroundColor, testCase.badge.cgColor, testCase.appearance.rawValue)
            XCTAssertEqual(number.colors, [testCase.digits.cgColor, testCase.digits.cgColor], testCase.appearance.rawValue)
        }
    }

    func testTheClassicStyleIsABlackTabWithAWhiteBadgeInEitherAppearance() {
        let number = RollingNumber.stub()
        let view = PagerTabView(number: number)
        view.appearance = NSAppearance(named: .aqua)

        view.style = .classic

        XCTAssertEqual(view.shapeLayer.fillColor, NSColor.black.cgColor)
        XCTAssertEqual(view.materialLayer?.isHidden, true)
        XCTAssertEqual(view.badgeLayer.backgroundColor, NSColor.white.cgColor)
        XCTAssertEqual(number.colors, [NSColor.black.cgColor, NSColor.black.cgColor])
    }

    func testSwitchingBackToTheSystemStyleShowsTheMaterialAgain() {
        view.style = .classic

        view.style = .system

        XCTAssertNil(view.shapeLayer.fillColor)
        XCTAssertEqual(view.materialLayer?.isHidden, false)
    }

    func testTheMaterialIsCutToTheTabAndMovesWithTheShapeOnceInAWindow() {
        let window = NSWindow.offscreen(hosting: view)

        window.displayIfNeeded()

        withExtendedLifetime(window) {
            XCTAssertTrue(view.materialLayer?.superlayer === view.shapeLayer)
            XCTAssertEqual((view.materialLayer?.mask as? CAShapeLayer)?.path, TabShape.path(in: bounds))
        }
    }

    func testClicksOnTheMaterialReachTheTab() {
        withExtendedLifetime(NSWindow.offscreen(hosting: view)) {
            XCTAssertTrue(view.hitTest(CGPoint(x: 40, y: 20)) === view)
        }
    }

    private func mouseEvent(
        _ type: NSEvent.EventType,
        flags: NSEvent.ModifierFlags = [],
        at location: CGPoint = CGPoint(x: 40, y: 20),
        in window: NSWindow
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type,
            location: location,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
    }
}
