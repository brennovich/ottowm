import CoreGraphics
import XCTest

final class WorkspaceTests: XCTestCase {
    private enum Step {
        case add(CGWindowID)
        case remove(CGWindowID)
        case recordFocus(CGWindowID)
    }

    private func makeWorkspace(_ steps: [Step]) -> Workspace {
        var workspace = Workspace()
        for step in steps {
            switch step {
            case let .add(windowId): workspace.add(windowId)
            case let .remove(windowId): workspace.remove(windowId)
            case let .recordFocus(windowId): workspace.recordFocus(on: windowId)
            }
        }
        return workspace
    }

    func testWindowIds() {
        let cases: [(name: String, steps: [Step], windowIds: [CGWindowID])] = [
            ("no windows", [], []),
            ("added windows keep their order", [.add(100), .add(200)], [100, 200]),
            ("a removed window is dropped", [.add(100), .add(200), .remove(100)], [200]),
            ("removing a window it does not hold changes nothing", [.add(100), .remove(200)], [100]),
        ]

        for testCase in cases {
            XCTAssertEqual(makeWorkspace(testCase.steps).windowIds, testCase.windowIds, testCase.name)
        }
    }

    func testKeepingDropsTheOtherWindowsFromTheListAndTheFocusHistory() {
        let workspace = makeWorkspace([.add(100), .add(200), .recordFocus(200), .recordFocus(100)])

        XCTAssertEqual(workspace.keeping([200]), makeWorkspace([.add(200), .recordFocus(200)]))
    }

    func testKeepingKeepsTheArrangement() {
        var workspace = makeWorkspace([.add(100), .add(200)])
        workspace.arranged = Tall(windowIds: [100, 200])

        XCTAssertEqual(workspace.keeping([200]).arranged as? Tall, Tall(windowIds: [100, 200]))
    }

    func testWorkspacesDifferByTheirArrangement() {
        let tall = Tall(windowIds: [100, 200])
        let cases: [(name: String, arranged: (any Arrangement)?, other: (any Arrangement)?, equal: Bool)] = [
            ("the same arrangement", tall, Tall(windowIds: [100, 200]), true),
            ("another arrangement", tall, Tall(windowIds: [200, 100]), false),
            ("another layout", tall, Ocd(around: 100, frames: [100: .zero, 200: .zero]), false),
            ("an arrangement against none", tall, nil, false),
            ("none against an arrangement", nil, tall, false),
        ]

        for (name, arranged, other, expected) in cases {
            var workspace = makeWorkspace([.add(100), .add(200)])
            var otherWorkspace = workspace
            workspace.arranged = arranged
            otherWorkspace.arranged = other

            XCTAssertEqual(workspace == otherWorkspace, expected, name)
        }
    }

    func testAWorkspaceSavedBeforeArrangementsDecodesWithNone() throws {
        let saved = Data(#"{"windowIds": [100], "focusHistory": []}"#.utf8)

        let workspace = try JSONDecoder().decode(Workspace.self, from: saved)

        XCTAssertEqual(workspace, makeWorkspace([.add(100)]))
    }

    func testAnArrangementIsSavedWithItsLayout() throws {
        var workspace = makeWorkspace([.add(100)])
        workspace.arranged = Ocd(around: 100, frames: [100: CGRect(x: 10, y: 20, width: 300, height: 200)])

        let decoded = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(workspace))

        XCTAssertEqual(decoded, workspace)
    }

    func testAnArrangementSavedBeforeLayoutsDecodesAsATall() throws {
        let saved = Data(#"""
        {"windowIds": [100, 200], "focusHistory": [], "arranged": {"windowIds": [100, 200], "ratio": 0.6, "stackShares": [1]}}
        """#.utf8)

        let workspace = try JSONDecoder().decode(Workspace.self, from: saved)

        XCTAssertEqual(workspace.arranged as? Tall, Tall(windowIds: [100, 200]))
    }

    func testAbsorbingAppendsTheOtherWindowsAndFocusHistoryAfterItsOwn() {
        var workspace = makeWorkspace([.add(100), .add(200), .recordFocus(200)])

        workspace.absorb(makeWorkspace([.add(300), .add(400), .recordFocus(400)]))

        XCTAssertEqual(workspace, makeWorkspace([.add(100), .add(200), .add(300), .add(400), .recordFocus(400), .recordFocus(200)]))
    }

    func testNextWindowToFocus() {
        let cases: [(name: String, steps: [Step], nextWindowToFocus: CGWindowID?)] = [
            ("no windows", [], nil),
            ("no focus history falls back to the first window", [.add(100), .add(200)], 100),
            ("the most recently focused window", [.add(100), .add(200), .recordFocus(100), .recordFocus(200)], 200),
            (
                "refocusing an older window moves it to the front",
                [.add(100), .add(200), .recordFocus(100), .recordFocus(200), .recordFocus(100)],
                100
            ),
            (
                "a removed window is dropped from the focus history",
                [.add(100), .add(200), .recordFocus(100), .recordFocus(200), .remove(200)],
                100
            ),
            (
                "a window added back does not regain its place in the focus history",
                [.add(100), .add(200), .recordFocus(100), .recordFocus(200), .remove(200), .add(200)],
                100
            ),
            ("focus on a window the workspace does not hold is ignored", [.add(100), .recordFocus(200)], 100),
        ]

        for testCase in cases {
            XCTAssertEqual(makeWorkspace(testCase.steps).nextWindowToFocus, testCase.nextWindowToFocus, testCase.name)
        }
    }
}
