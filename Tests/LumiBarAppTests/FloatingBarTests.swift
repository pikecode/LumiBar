import XCTest
import LumiBarCore
@testable import LumiBar

final class FloatingBarTests: XCTestCase {
    func testPartitionSectionByDividerPositions() {
        // Expanded layout: [alwaysHidden < 400] [400..800 hidden] [>= 800 visible]
        XCTAssertEqual(
            MenuBarItemScanner.partitionSection(itemX: 250, hiddenDividerX: 800, alwaysHiddenDividerX: 400),
            .alwaysHidden
        )
        XCTAssertEqual(
            MenuBarItemScanner.partitionSection(itemX: 600, hiddenDividerX: 800, alwaysHiddenDividerX: 400),
            .hidden
        )
        XCTAssertEqual(
            MenuBarItemScanner.partitionSection(itemX: 950, hiddenDividerX: 800, alwaysHiddenDividerX: 400),
            .visible
        )

        // Collapsed layout using divider minX (alwaysHiddenDivider stays 22pt wide at -3856, hiddenDivider starts at -3756):
        XCTAssertEqual(
            MenuBarItemScanner.partitionSection(itemX: -3896, hiddenDividerX: -3756, alwaysHiddenDividerX: -3856),
            .alwaysHidden
        )
        XCTAssertEqual(
            MenuBarItemScanner.partitionSection(itemX: -3836, hiddenDividerX: -3756, alwaysHiddenDividerX: -3856),
            .hidden
        )
        XCTAssertEqual(
            MenuBarItemScanner.partitionSection(itemX: 1260, hiddenDividerX: -3756, alwaysHiddenDividerX: -3856),
            .visible
        )
    }

    func testFloatingBarLayoutClampsWithinVisibleFrame() {
        let screenFrame = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let visibleFrame = NSRect(x: 0, y: 0, width: 1512, height: 944) // 38pt notched menu bar
        let anchorOnRightEdge = NSRect(x: 1470, y: 944, width: 28, height: 38)

        let frame = FloatingBarLayout.computePanelFrame(
            itemCount: 6,
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            anchorRect: anchorOnRightEdge
        )

        XCTAssertGreaterThanOrEqual(frame.minX, visibleFrame.minX + 12)
        XCTAssertLessThanOrEqual(frame.maxX, visibleFrame.maxX - 12)
        XCTAssertEqual(frame.height, FloatingBarLayout.barHeight)
        XCTAssertLessThan(frame.maxY, visibleFrame.maxY)
    }

    func testFloatingBarLayoutHandlesSingleAndManyItems() {
        let screenFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleFrame = NSRect(x: 0, y: 0, width: 1440, height: 875)

        let single = FloatingBarLayout.computePanelFrame(
            itemCount: 1,
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            anchorRect: nil
        )
        XCTAssertGreaterThanOrEqual(single.width, FloatingBarLayout.minWidth)

        let many = FloatingBarLayout.computePanelFrame(
            itemCount: 60,
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            anchorRect: nil
        )
        XCTAssertLessThanOrEqual(many.width, visibleFrame.width - 24)
    }
}
