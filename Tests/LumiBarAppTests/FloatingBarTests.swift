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

    func testHoverTooltipOriginClampsWithinScreenVisibleFrame() {
        let visibleFrame = NSRect(x: 0, y: 0, width: 1512, height: 944)
        let leftClamped = FloatingBarLayout.clampedTooltipOriginX(
            anchorMidX: 20,
            tooltipWidth: 140,
            visibleFrame: visibleFrame
        )
        XCTAssertEqual(leftClamped, 8)

        let rightClamped = FloatingBarLayout.clampedTooltipOriginX(
            anchorMidX: 1500,
            tooltipWidth: 140,
            visibleFrame: visibleFrame
        )
        XCTAssertEqual(rightClamped, 1512 - 140 - 8)
    }

    func testMultiDisplayBelongsToScreenFiltering() {
        // Primary display [0, 1512] with a horizontally adjacent left monitor [-1920, 0] at the same Y=0.
        let primary = MenuBarItemScanner.ScreenScanBounds(
            minX: 0,
            maxX: 1512,
            topCGY: 0,
            menuBarHeight: 38,
            hasHorizontallyAdjacentScreen: true
        )

        // Expanded on primary (hiddenDividerX = 1100):
        // Item on primary is accepted
        XCTAssertTrue(MenuBarItemScanner.belongsToScreen(
            bounds: CGRect(x: 1200, y: 0, width: 28, height: 24),
            screen: primary,
            hiddenDividerX: 1100
        ))
        // Item on left adjacent monitor (-200) is rejected (no duplication or false hidden classification)
        XCTAssertFalse(MenuBarItemScanner.belongsToScreen(
            bounds: CGRect(x: -200, y: 0, width: 28, height: 24),
            screen: primary,
            hiddenDividerX: 1100
        ))

        // Collapsed on primary (hiddenDividerX = -8800):
        // Primary's collapsed items (left of -8800) are accepted
        XCTAssertTrue(MenuBarItemScanner.belongsToScreen(
            bounds: CGRect(x: -8920, y: 0, width: 28, height: 24),
            screen: primary,
            hiddenDividerX: -8800
        ))
        // Left adjacent monitor's visible item (-200) is still rejected
        XCTAssertFalse(MenuBarItemScanner.belongsToScreen(
            bounds: CGRect(x: -200, y: 0, width: 28, height: 24),
            screen: primary,
            hiddenDividerX: -8800
        ))

        // Secondary display stacked ABOVE primary (topCGY = -1080)
        let upperDisplay = MenuBarItemScanner.ScreenScanBounds(
            minX: 0,
            maxX: 1920,
            topCGY: -1080,
            menuBarHeight: 24,
            hasHorizontallyAdjacentScreen: false
        )
        XCTAssertTrue(MenuBarItemScanner.belongsToScreen(
            bounds: CGRect(x: 1600, y: -1080, width: 28, height: 24),
            screen: upperDisplay,
            hiddenDividerX: 1400
        ))
        XCTAssertFalse(MenuBarItemScanner.belongsToScreen(
            bounds: CGRect(x: 1600, y: 0, width: 28, height: 24),
            screen: upperDisplay,
            hiddenDividerX: 1400
        ))
    }

    func testReorderTargetXPlacesInsideAnchorNearEdge() {
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let anchor = CGRect(x: 1100, y: 0, width: 32, height: 24) // midX = 1116

        let beforeX = MenuBarLayoutMover.reorderTargetX(anchorBounds: anchor, placeBefore: true, screenFrame: screen)
        XCTAssertGreaterThan(beforeX, Double(anchor.minX))
        XCTAssertLessThan(beforeX, Double(anchor.midX))

        let afterX = MenuBarLayoutMover.reorderTargetX(anchorBounds: anchor, placeBefore: false, screenFrame: screen)
        XCTAssertGreaterThan(afterX, Double(anchor.midX))
        XCTAssertLessThan(afterX, Double(anchor.maxX))

        // Secondary display on the left with negative X coordinates
        let leftScreen = NSRect(x: -1920, y: 0, width: 1920, height: 1080)
        let leftAnchor = CGRect(x: -300, y: 0, width: 28, height: 24) // midX = -286
        let leftBeforeX = MenuBarLayoutMover.reorderTargetX(anchorBounds: leftAnchor, placeBefore: true, screenFrame: leftScreen)
        XCTAssertGreaterThan(leftBeforeX, Double(leftAnchor.minX))
        XCTAssertLessThan(leftBeforeX, Double(leftAnchor.midX))
    }

    func testVisibleSectionTargetLandsRightOfMainControlButton() {
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
        // Even if `hiddenDivider` is separated from `mainControl`, moving to `.visible` must land right of `mainControl`.
        let hiddenDivider = NSRect(x: 1120, y: 958, width: 22, height: 24)
        let mainControl = NSRect(x: 1190, y: 958, width: 28, height: 24)

        let visibleX = MenuBarLayoutMover.sectionTargetX(
            for: .visible,
            hiddenDividerFrame: hiddenDivider,
            alwaysHiddenDividerFrame: nil,
            mainControlFrame: mainControl,
            screenFrame: screen
        )
        XCTAssertGreaterThan(visibleX, Double(mainControl.maxX))

        let hiddenX = MenuBarLayoutMover.sectionTargetX(
            for: .hidden,
            hiddenDividerFrame: hiddenDivider,
            alwaysHiddenDividerFrame: nil,
            mainControlFrame: mainControl,
            screenFrame: screen
        )
        XCTAssertLessThan(hiddenX, Double(hiddenDivider.minX))
    }

    func testAlignedDividerPositionsPreventsAppsWedgedBetweenDividerAndMain() {
        // Reproduces real-world case: main=302, hidden=353 (WeChat wedged in 51pt gap)
        let fixedGap = MenuBarController.alignedDividerPositions(mainPos: 302, hiddenPos: 353)
        XCTAssertEqual(fixedGap?.hidden, 353)
        XCTAssertEqual(fixedGap?.main, 352)

        // Already adjacent (28pt apart): preserve both
        let adjacent = MenuBarController.alignedDividerPositions(mainPos: 300, hiddenPos: 328)
        XCTAssertEqual(adjacent?.main, 300)
        XCTAssertEqual(adjacent?.hidden, 328)

        // Divider drifted right of main: place divider immediately left of main
        let inverted = MenuBarController.alignedDividerPositions(mainPos: 300, hiddenPos: 280)
        XCTAssertEqual(inverted?.main, 300)
        XCTAssertEqual(inverted?.hidden, 301)
    }

    func testMacOS26CollapsedDividerLengthAndResolvedBoundary() {
        // Legacy macOS 15 preserves full 10_000px collapsed divider width
        XCTAssertEqual(
            MenuBarController.effectiveDividerLength(
                requested: BarLayoutEngine.collapsedDividerLength,
                screenWidth: 1710,
                osMajorVersion: 15
            ),
            CGFloat(BarLayoutEngine.collapsedDividerLength)
        )

        // macOS 26/27 caps collapsed divider to 45% of screen width so MenuBarAgent does not drop it
        XCTAssertEqual(
            MenuBarController.effectiveDividerLength(
                requested: BarLayoutEngine.collapsedDividerLength,
                screenWidth: 1710,
                osMajorVersion: 27
            ),
            769
        )
        // Expanded divider length is untouched on macOS 27
        XCTAssertEqual(
            MenuBarController.effectiveDividerLength(
                requested: BarLayoutEngine.expandedDividerLength,
                screenWidth: 1710,
                osMajorVersion: 27
            ),
            CGFloat(BarLayoutEngine.expandedDividerLength)
        )

        // Collapsed on macOS 27: window frame minX drops to 612 or 0, but logical boundary stays at mainControlMinX (1393)
        let boundary = MenuBarController.resolvedDividerX(
            windowFrame: NSRect(x: 612, y: 1074, width: 785, height: 38),
            isCollapsed: true,
            lastExpandedX: 1363,
            mainControlMinX: 1393,
            osMajorVersion: 27
        )
        XCTAssertEqual(boundary, 1393)

        // Collapsed on macOS 15: keeps legacy negative window frame minX
        let legacyBoundary = MenuBarController.resolvedDividerX(
            windowFrame: NSRect(x: -8600, y: 1074, width: 10000, height: 24),
            isCollapsed: true,
            lastExpandedX: 1363,
            mainControlMinX: 1393,
            osMajorVersion: 15
        )
        XCTAssertEqual(legacyBoundary, -8600)

        // macOS 27 MenuBarAgent items normalize display names, SF symbols, and system-locked state
        let battery = BarItemDescriptor(
            id: "mba-1",
            ownerName: "MenuBarAgent",
            bundleIdentifier: "com.apple.MenuBarAgent",
            title: "Battery",
            windowID: 0x8000_0001,
            frameX: 1435,
            frameY: 0,
            frameWidth: 26,
            frameHeight: 38,
            section: .visible,
            isSystemItem: true
        )
        XCTAssertEqual(battery.displayName(language: .zhHans), "电池")
        XCTAssertEqual(battery.systemSymbolName, "battery.100")
        XCTAssertFalse(battery.isSystemLocked)

        let clock = BarItemDescriptor(
            id: "mba-2",
            ownerName: "MenuBarAgent",
            bundleIdentifier: "com.apple.MenuBarAgent",
            title: "Clock",
            windowID: 0x8000_0002,
            frameX: 1557,
            frameY: 0,
            frameWidth: 133,
            frameHeight: 38,
            section: .visible,
            isSystemItem: true
        )
        XCTAssertEqual(clock.displayName(language: .zhHans), "时钟")
        XCTAssertEqual(clock.systemSymbolName, "clock.fill")
        XCTAssertTrue(clock.isSystemLocked)
    }

    func testDynamicIslandFloatingPillLayoutBelowMenuBar() {
        let screen = NSRect(x: 0, y: 0, width: 1710, height: 1112)
        let visible = NSRect(x: 0, y: 0, width: 1710, height: 1074)
        let anchor = NSRect(x: 1393, y: 1074, width: 34, height: 38)

        let geom = FloatingBarLayout.computeIslandFrame(
            itemCount: 5,
            screenFrame: screen,
            visibleFrame: visible,
            anchorRect: anchor
        )
        // Floats cleanly below the menu bar (never overlaps hardware notch)
        XCTAssertLessThan(geom.expanded.maxY, visible.maxY)
        XCTAssertEqual(geom.expanded.height, FloatingBarLayout.barHeight)
        XCTAssertEqual(geom.expanded.midX, geom.collapsed.midX, accuracy: 0.5)
        XCTAssertGreaterThan(geom.expanded.width, geom.collapsed.width)
        XCTAssertGreaterThan(geom.expanded.height, geom.collapsed.height)
    }

    func testDockBadgeAggregationForHiddenItems() {
        let wechatHidden = BarItemDescriptor(
            id: "wc-1",
            ownerName: "微信",
            bundleIdentifier: "com.tencent.xinWeChat",
            title: nil,
            windowID: 101,
            frameX: 1100,
            frameY: 0,
            frameWidth: 32,
            frameHeight: 24,
            section: .hidden
        )
        let slackVisible = BarItemDescriptor(
            id: "sl-1",
            ownerName: "Slack",
            bundleIdentifier: "com.tinyspeck.slackmacgap",
            title: nil,
            windowID: 102,
            frameX: 1450,
            frameY: 0,
            frameWidth: 32,
            frameHeight: 24,
            section: .visible
        )
        let feishuHidden = BarItemDescriptor(
            id: "fs-1",
            ownerName: "飞书",
            bundleIdentifier: "com.electron.lark",
            title: nil,
            windowID: 103,
            frameX: 1050,
            frameY: 0,
            frameWidth: 32,
            frameHeight: 24,
            section: .hidden
        )

        let summary = DockBadgeMonitor.aggregateBadges(
            hiddenItems: [wechatHidden, slackVisible, feishuHidden],
            dockBadgesByBundleID: [
                "com.tencent.xinWeChat": "3",
                "com.tinyspeck.slackmacgap": "9",
                "com.electron.lark": "2"
            ],
            dockBadgesByTitle: [:]
        )

        // Visible Slack badge is excluded; hidden WeChat (3) + Feishu (2) = 5
        XCTAssertEqual(summary.totalNumericCount, 5)
        XCTAssertEqual(summary.menuBarBadgeText, "5")
        XCTAssertEqual(summary.perItemID["wc-1"], "3")
        XCTAssertEqual(summary.perItemID["fs-1"], "2")
        XCTAssertNil(summary.perItemID["sl-1"])

        // Non-numeric badge produces dot indicator
        let dotSummary = DockBadgeMonitor.aggregateBadges(
            hiddenItems: [wechatHidden],
            dockBadgesByBundleID: ["com.tencent.xinWeChat": "•"],
            dockBadgesByTitle: [:]
        )
        XCTAssertTrue(dotSummary.hasAnyBadge)
        XCTAssertEqual(dotSummary.totalNumericCount, 0)
        XCTAssertEqual(dotSummary.menuBarBadgeText, "•")
    }

    func testCustomMenuBarTemplateIconGeneration() {
        let collapsed = MenuBarController.makeMenuBarIcon(isExpanded: false)
        let expanded = MenuBarController.makeMenuBarIcon(isExpanded: true)
        XCTAssertTrue(collapsed.isTemplate)
        XCTAssertTrue(expanded.isTemplate)
        XCTAssertEqual(collapsed.size, NSSize(width: 21, height: 16))
        XCTAssertEqual(expanded.size, NSSize(width: 21, height: 16))
    }
}
