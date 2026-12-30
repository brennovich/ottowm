import CoreGraphics
import XCTest

final class EngineDisplayChangeTests: EngineTestCase {
    func testADisplayChangeParksTheParkedWindowsAgainInOneBatch() {
        engine.start(windows: [])
        create(StubWindow(id: 100))
        moveFocusedWindow(create(StubWindow(id: 200)), to: 2)
        moveFocusedWindow(create(StubWindow(id: 300)), to: 2)
        desktop.clearCalls()
        desktop.display = .smallerStandard

        desktop.report(.displayChange(DisplayChange(from: .standard, to: .smallerStandard)))

        XCTAssertEqual(desktop.reframeBatches, [[200, 300]])
    }

    func testAScreenParametersChangeThatKeepsTheDisplayReparksTheParkedWindows() {
        engine.start(windows: [])
        create(StubWindow(id: 100))
        let parked = create(StubWindow(id: 200))
        moveFocusedWindow(parked, to: 2)

        desktop.report(.screenParametersChange)

        XCTAssertEqual(desktop.reparkedWindowIds, [[200]])
    }
}
