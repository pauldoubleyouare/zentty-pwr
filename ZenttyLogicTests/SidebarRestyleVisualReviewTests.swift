import AppKit
import XCTest
@testable import Zentty

/// Renders a stack of worklane cards shaped like the approved sidebar mockup:
/// two expanded lanes (one active, with a focused pane), several collapsed
/// lanes with red "needs you" and green "unread" badges (alone and side by
/// side), and every status mark. Always renders, so
/// the offscreen path is exercised; writes the PNG only when
/// `ZENTTY_VISUAL_REVIEW=1` reaches the test runner
/// (`TEST_RUNNER_ZENTTY_VISUAL_REVIEW=1` on xcodebuild).
@MainActor
final class SidebarRestyleVisualReviewTests: AppKitTestCase {
    private enum Canvas {
        static let width: CGFloat = 300
        static let horizontalInset: CGFloat = ShellMetrics.sidebarContentInset
        static let laneSpacing: CGFloat = 6
        static let verticalPadding: CGFloat = 10
        static let outputPathKey = "ZENTTY_VISUAL_REVIEW_PATH"
        static let defaultOutputPath = "/tmp/zentty-sidebar-restyle-render.png"
    }

    private struct Pane {
        let title: String
        let status: Status
        var activity: String = ""
        var isUserPrompt = false
        let minutesAgo: Double
        var isFocused = false
    }

    private enum Status {
        case working, needs, reply, idle
    }

    private struct Lane {
        let title: String
        let color: WorklaneColor
        let isCollapsed: Bool
        var isActive = false
        let panes: [Pane]
    }

    /// Dark (the mockup's #0A0A0C) and light, side by side.
    func test_render_sidebar_restyle_review_png() throws {
        let now = Date()
        let columns = [
            try renderColumn(theme: Self.theme(dark: true), now: now),
            try renderColumn(theme: Self.theme(dark: false), now: now),
        ]
        let height = columns.map(\.frame.height).max() ?? 0
        let canvas = FlippedView(frame: NSRect(
            x: 0, y: 0,
            width: Canvas.width * CGFloat(columns.count),
            height: height
        ))
        for (index, column) in columns.enumerated() {
            column.frame.origin = NSPoint(x: Canvas.width * CGFloat(index), y: 0)
            canvas.addSubview(column)
        }
        canvas.layoutSubtreeIfNeeded()

        let rep = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        XCTAssertFalse(png.isEmpty)

        let environment = ProcessInfo.processInfo.environment
        guard environment["ZENTTY_VISUAL_REVIEW"] == "1" else { return }
        let path = environment[Canvas.outputPathKey] ?? Canvas.defaultOutputPath
        try png.write(to: URL(fileURLWithPath: path))
    }

    static func theme(dark: Bool) -> ZenttyTheme {
        ZenttyTheme(
            resolvedTheme: GhosttyResolvedTheme(
                background: NSColor(hexString: dark ? "#0A0A0C" : "#FBFBFD")!,
                foreground: NSColor(hexString: dark ? "#F2F2F5" : "#1A1C1F")!,
                cursorColor: NSColor(hexString: dark ? "#71B7FF" : "#3366CC")!,
                selectionBackground: nil,
                selectionForeground: nil,
                palette: [:],
                backgroundOpacity: 1,
                backgroundBlurRadius: 0
            ),
            reduceTransparency: false,
            sidebarSelectionEmphasis: .subtle
        )
    }

    private func renderColumn(theme: ZenttyTheme, now: Date) throws -> NSView {
        let lanes = Self.lanes
        let rowWidth = Canvas.width - Canvas.horizontalInset * 2

        let rows = lanes.enumerated().map { index, lane -> SidebarWorklaneRowButton in
            let row = SidebarWorklaneRowButton(
                worklaneID: WorklaneID("lane-\(index)"),
                reducedMotionProvider: { true }
            )
            row.frame = NSRect(x: 0, y: 0, width: rowWidth, height: 100)
            row.widthAnchor.constraint(equalToConstant: rowWidth).isActive = true
            row.configure(
                with: summary(for: lane, index: index, now: now),
                theme: theme,
                animated: false
            )
            row.layoutSubtreeIfNeeded()
            return row
        }

        let heights = rows.map { $0.intrinsicContentSize.height }
        let totalHeight = heights.reduce(0, +)
            + CGFloat(max(0, rows.count - 1)) * Canvas.laneSpacing
            + Canvas.verticalPadding * 2
        let container = FlippedView(frame: NSRect(x: 0, y: 0, width: Canvas.width, height: totalHeight))
        container.appearance = NSAppearance(named: theme.sidebarGlassAppearance.nsAppearanceName)
        container.wantsLayer = true
        container.layer?.backgroundColor = theme.sidebarBackground
            .composited(over: theme.windowBackground)
            .withAlphaComponent(1).cgColor

        var y = Canvas.verticalPadding
        for (row, height) in zip(rows, heights) {
            row.frame = NSRect(x: Canvas.horizontalInset, y: y, width: rowWidth, height: height)
            container.addSubview(row)
            y += height + Canvas.laneSpacing
        }
        container.layoutSubtreeIfNeeded()
        rows.forEach { $0.layoutSubtreeIfNeeded() }
        return container
    }

    // MARK: - Sample data

    private static let lanes: [Lane] = [
        Lane(title: "Hillandale Sale", color: .cyan, isCollapsed: false, panes: [
            Pane(title: "92120 Real Estate Market", status: .reply,
                 activity: "Comps for the last 90 days are summarized", minutesAgo: 18),
            Pane(title: "Tile Roof Solar Panel Mounting", status: .idle,
                 activity: "ask the installer about flashing on tile", isUserPrompt: true, minutesAgo: 180),
        ]),
        Lane(title: "8cg Jobs", color: .yellow, isCollapsed: true, panes: [
            Pane(title: "Solar", status: .working, activity: "Comparing the two inverter quotes", minutesAgo: 1),
            Pane(title: "Electrical", status: .needs,
                 activity: "Book the panel inspection: Tuesday or Thursday?", minutesAgo: 9),
            Pane(title: "Floors + Tile Care", status: .reply, activity: "Sealer schedule set", minutesAgo: 120),
            Pane(title: "BBQ Cleaning", status: .idle, minutesAgo: 2 * 1440),
        ]),
        Lane(title: "8cg House", color: .emerald, isCollapsed: false, isActive: true, panes: [
            Pane(title: "Zenti Pane Color Options", status: .working,
                 activity: "Merging collapse, activity rows and 24 colors", minutesAgo: 0, isFocused: true),
            Pane(title: "Amazon Returns and Items", status: .needs,
                 activity: "Drop off at the UPS store or schedule a pickup?", minutesAgo: 1),
            Pane(title: "Kitchen", status: .working, activity: "price out the faucet swap",
                 isUserPrompt: true, minutesAgo: 6),
            Pane(title: "Black Friday Sweep", status: .reply,
                 activity: "Three saved items dropped below your target", minutesAgo: 12),
            Pane(title: "WiFi + Network", status: .idle,
                 activity: "Roaming settings applied on every access point", minutesAgo: 300),
            Pane(title: "Electronics", status: .idle, minutesAgo: 2 * 1440),
        ]),
        Lane(title: "8cg Projects", color: .blue, isCollapsed: true, panes: [
            Pane(title: "Shed Rails + Shelves", status: .working, minutesAgo: 4),
            Pane(title: "Paint", status: .idle, minutesAgo: 360),
            Pane(title: "Tools", status: .idle, minutesAgo: 1440),
        ]),
        Lane(title: "8cg Land", color: .green, isCollapsed: true, panes: [
            Pane(title: "Soil, Compost, and Mulch", status: .needs, minutesAgo: 7),
            Pane(title: "Garden + Plants", status: .working, minutesAgo: 11),
            Pane(title: "Irrigation + Hose", status: .needs, minutesAgo: 22),
            Pane(title: "Pool + Pond", status: .idle, minutesAgo: 2 * 1440),
        ]),
        Lane(title: "8cg Garage", color: .scarlet, isCollapsed: true, panes: [
            Pane(title: "Garage Floor Coating", status: .needs, minutesAgo: 60),
            Pane(title: "Garage Workshop", status: .idle, minutesAgo: 2 * 1440),
        ]),
        Lane(title: "Cooking", color: .orange, isCollapsed: true, panes: [
            Pane(title: "Bakery Recipes", status: .reply, minutesAgo: 30),
            Pane(title: "Veggie Recipes", status: .idle, minutesAgo: 3 * 1440),
        ]),
        Lane(title: "General Work", color: .violet, isCollapsed: true, panes: [
            Pane(title: "Computer Stuff", status: .working, minutesAgo: 5),
            Pane(title: "iOS Setup", status: .idle, minutesAgo: 1440),
        ]),
    ]

    private func summary(for lane: Lane, index: Int, now: Date) -> WorklaneSidebarSummary {
        let paneRows = lane.panes.enumerated().map { paneIndex, pane -> WorklaneSidebarPaneRow in
            let attentionState: WorklaneAttentionState?
            switch pane.status {
            case .working: attentionState = .running
            case .needs: attentionState = .needsInput
            case .reply: attentionState = .ready
            case .idle: attentionState = nil
            }
            let activity = pane.activity.isEmpty
                ? nil
                : (pane.isUserPrompt ? PaneActivity.userPrefix + pane.activity : pane.activity)
            var row = WorklaneSidebarPaneRow(
                paneID: PaneID("lane-\(index)-pane-\(paneIndex)"),
                primaryText: pane.title,
                trailingText: nil,
                detailText: activity,
                statusText: nil,
                attentionState: attentionState,
                isFocused: pane.isFocused,
                isWorking: pane.status == .working
            )
            row.activityDate = now.addingTimeInterval(-pane.minutesAgo * 60)
            row.detailIsUserPrompt = pane.isUserPrompt
            return row
        }
        return WorklaneSidebarSummary(
            worklaneID: WorklaneID("lane-\(index)"),
            badgeText: "\(index + 1)",
            topLabel: lane.title,
            primaryText: lane.title,
            paneRows: paneRows,
            isActive: lane.isActive,
            color: lane.color,
            isSidebarCollapsed: lane.isCollapsed
        )
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
