import AppKit
import XCTest
@testable import Zentty

/// A collapsed worklane card: header + one summary line, a red "needs you"
/// pill and a green "unread" pill only while collapsed, and a shorter row.
@MainActor
final class WorklaneSidebarCollapsedCardTests: AppKitTestCase {
    // MARK: - Summary line

    func test_summary_line_counts_panes_working_and_needs_you() {
        let summary = makeSummary(collapsed: true, paneRows: [
            paneRow("a", attentionState: .running, isWorking: true),
            paneRow("b", attentionState: .needsInput),
            paneRow("c", attentionState: nil),
            paneRow("d", attentionState: nil),
        ])

        XCTAssertEqual(summary.collapsedSummaryText, "1 working · 1 needs you")
    }

    func test_summary_line_counts_needs_you_and_unread_separately() {
        let summary = makeSummary(collapsed: true, paneRows: [
            paneRow("a", attentionState: .running, isWorking: true),
            paneRow("b", attentionState: .needsInput),
            paneRow("c", attentionState: .ready),
            paneRow("d", attentionState: .checkBack),
        ])

        XCTAssertEqual(summary.collapsedSummaryText, "1 working · 1 needs you · 2 unread")
    }

    func test_summary_line_omits_zero_parts_and_uses_singular() {
        let single = makeSummary(collapsed: true, paneRows: [paneRow("a", attentionState: nil)])
        XCTAssertEqual(single.collapsedSummaryText, "1 pane")

        let twoNeedYou = makeSummary(collapsed: true, paneRows: [
            paneRow("a", attentionState: .needsInput),
            paneRow("b", attentionState: nil, interactionKind: .approval),
            paneRow("c", attentionState: .running, isWorking: true),
            paneRow("d", attentionState: .running, isWorking: true),
        ])
        XCTAssertEqual(twoNeedYou.collapsedSummaryText, "2 working · 2 need you")

        let oneUnread = makeSummary(collapsed: true, paneRows: [
            paneRow("a", attentionState: .unresolvedStop),
            paneRow("b", attentionState: nil),
        ])
        XCTAssertEqual(oneUnread.collapsedSummaryText, "1 unread")
    }

    func test_working_pane_that_needs_input_counts_once_as_needs_you() {
        let summary = makeSummary(collapsed: true, paneRows: [
            paneRow("a", attentionState: .needsInput, interactionKind: .approval, isWorking: true),
            paneRow("b", attentionState: nil),
        ])

        XCTAssertEqual(summary.collapsedSummaryText, "1 needs you")
    }

    func test_working_pane_with_unread_reply_counts_once_as_unread() {
        let summary = makeSummary(collapsed: true, paneRows: [
            paneRow("a", attentionState: .ready, isWorking: true),
            paneRow("b", attentionState: nil),
        ])

        XCTAssertEqual(summary.collapsedSummaryText, "1 unread")
    }

    func test_pane_buckets_match_the_expanded_row_status_mark() {
        let states: [WorklaneAttentionState?] = [nil, .running, .needsInput, .unresolvedStop, .ready, .checkBack]
        for state in states {
            for interactionKind in [nil, PaneInteractionKind.approval] {
                let row = paneRow("x", attentionState: state, interactionKind: interactionKind)
                let mark = SidebarPaneStatusMark(paneRow: row)
                XCTAssertEqual(WorklaneSidebarSummary.paneNeedsYou(row), mark == .needsYou, "\(String(describing: state))")
                XCTAssertEqual(WorklaneSidebarSummary.paneHasUnreadReply(row), mark == .responded, "\(String(describing: state))")
            }
        }
    }

    // MARK: - Needs-you and unread badges

    func test_red_badge_counts_needs_you_and_green_badge_counts_unread_only_when_collapsed() {
        let rows = [
            paneRow("input", attentionState: .needsInput),
            paneRow("approval", attentionState: nil, interactionKind: .approval),
            paneRow("check-back", attentionState: .checkBack),
            paneRow("ready", attentionState: .ready),
            paneRow("stopped", attentionState: .unresolvedStop),
            paneRow("idle", attentionState: nil),
            paneRow("running", attentionState: .running, isWorking: true),
        ]

        let collapsed = makeSummary(collapsed: true, paneRows: rows)
        XCTAssertEqual(collapsed.collapsedAttentionBadgeCount, 2)
        XCTAssertEqual(collapsed.collapsedUnreadBadgeCount, 3)
        let expanded = makeSummary(collapsed: false, paneRows: rows)
        XCTAssertNil(expanded.collapsedAttentionBadgeCount)
        XCTAssertNil(expanded.collapsedUnreadBadgeCount)
    }

    func test_badges_hidden_when_collapsed_lane_has_nothing_waiting() {
        let summary = makeSummary(collapsed: true, paneRows: [
            paneRow("idle", attentionState: nil),
            paneRow("running", attentionState: .running, isWorking: true),
        ])

        XCTAssertNil(summary.collapsedAttentionBadgeCount)
        XCTAssertNil(summary.collapsedUnreadBadgeCount)
    }

    func test_only_unread_replies_show_green_badge_without_red() {
        let summary = makeSummary(collapsed: true, paneRows: [
            paneRow("ready", attentionState: .ready),
            paneRow("idle", attentionState: nil),
        ])

        XCTAssertNil(summary.collapsedAttentionBadgeCount)
        XCTAssertEqual(summary.collapsedUnreadBadgeCount, 1)
    }

    func test_store_derived_check_back_and_needs_input_panes_count_toward_their_badges() throws {
        let store = WorklaneStore(readyStatusDebounceInterval: 0)
        let agentPaneID = try XCTUnwrap(store.activeWorklane?.paneStripState.focusedPaneID)
        store.send(.splitHorizontally)
        let inputPaneID = try XCTUnwrap(store.activeWorklane?.paneStripState.focusedPaneID)
        store.send(.splitHorizontally)
        let idlePaneID = try XCTUnwrap(store.activeWorklane?.paneStripState.focusedPaneID)

        applyAgentState(.running, in: store, paneID: agentPaneID)
        applyAgentState(.idle, in: store, paneID: agentPaneID)
        store.focusPane(id: agentPaneID)
        store.focusPane(id: idlePaneID)
        XCTAssertTrue(store.toggleUnread(paneID: agentPaneID), "Marks the agent pane Check back")
        applyAgentState(.needsInput, in: store, paneID: inputPaneID)
        store.setSidebarCollapsed(true, on: store.activeWorklaneID)

        let worklane = try XCTUnwrap(store.activeWorklane)
        let summary = WorklaneSidebarSummaryBuilder.summary(for: worklane, isActive: true)

        XCTAssertEqual(summary.paneRows.count, 3)
        XCTAssertEqual(summary.collapsedAttentionBadgeCount, 1)
        XCTAssertEqual(summary.collapsedUnreadBadgeCount, 1)
        XCTAssertTrue(summary.collapsedSummaryText.hasSuffix("1 needs you · 1 unread"))
        XCTAssertFalse(summary.collapsedSummaryText.contains("panes"), "The header shows the pane count")
    }

    // MARK: - Layout

    func test_collapsed_layout_shows_header_and_summary_line_and_is_shorter() {
        let rows = [
            paneRow("a", attentionState: .running, isWorking: true),
            paneRow("b", attentionState: nil),
            paneRow("c", attentionState: nil),
        ]
        let expanded = SidebarWorklaneRowLayout(summary: makeSummary(collapsed: false, paneRows: rows))
        let collapsed = SidebarWorklaneRowLayout(summary: makeSummary(collapsed: true, paneRows: rows))

        XCTAssertEqual(collapsed.visibleTextRows, [.topLabel, .collapsedSummary])
        XCTAssertEqual(collapsed.mode, .expanded)
        XCTAssertLessThan(collapsed.rowHeight, expanded.rowHeight)
    }

    func test_collapse_flag_without_pane_rows_keeps_normal_layout() {
        let plain = SidebarWorklaneRowLayout(summary: makeSummary(collapsed: false, paneRows: []))
        let flagged = SidebarWorklaneRowLayout(summary: makeSummary(collapsed: true, paneRows: []))

        XCTAssertFalse(makeSummary(collapsed: true, paneRows: []).showsCollapsedCard)
        XCTAssertEqual(flagged.visibleTextRows, plain.visibleTextRows)
        XCTAssertEqual(flagged.rowHeight, plain.rowHeight, accuracy: 0.001)
    }

    // MARK: - Row button

    func test_row_shows_pills_and_right_chevron_only_when_collapsed() {
        let row = makeRow()
        let theme = ZenttyTheme.fallback(for: nil)
        let rows = [
            paneRow("input", attentionState: .needsInput),
            paneRow("check-back", attentionState: .checkBack),
            paneRow("ready", attentionState: .ready),
            paneRow("idle", attentionState: nil),
        ]
        let control = row.debugAccessForTesting.collapseControl
        let badge = row.debugAccessForTesting.attentionBadge
        let unreadBadge = row.debugAccessForTesting.unreadBadge

        row.configure(with: makeSummary(collapsed: false, paneRows: rows), theme: theme, animated: false)
        XCTAssertFalse(control.isHidden)
        XCTAssertTrue(badge.isHidden, "An expanded card shows no pill")
        XCTAssertTrue(unreadBadge.isHidden, "An expanded card shows no pill")
        XCTAssertEqual(control.chevronSymbolForTesting, "chevron.down")
        XCTAssertTrue(visiblePaneButtons(in: row).count == 4)

        row.configure(with: makeSummary(collapsed: true, paneRows: rows), theme: theme, animated: false)
        XCTAssertFalse(badge.isHidden)
        XCTAssertEqual(badge.textForTesting, "1")
        XCTAssertEqual(badge.accessibilityLabel(), "1 pane needs you")
        XCTAssertFalse(unreadBadge.isHidden)
        XCTAssertEqual(unreadBadge.textForTesting, "2")
        XCTAssertEqual(unreadBadge.accessibilityLabel(), "2 unread replies")
        XCTAssertEqual(unreadBadge.toolTip, "2 unread replies")
        XCTAssertEqual(control.chevronSymbolForTesting, "chevron.right")
        XCTAssertEqual(
            row.debugAccessForTesting.collapsedSummaryLabel.stringValue,
            "1 needs you · 2 unread"
        )
        XCTAssertTrue(visiblePaneButtons(in: row).isEmpty, "A collapsed card renders no pane rows")

        row.configure(with: makeSummary(collapsed: false, paneRows: rows), theme: theme, animated: false)
        XCTAssertTrue(badge.isHidden)
        XCTAssertTrue(unreadBadge.isHidden)
        XCTAssertEqual(control.chevronSymbolForTesting, "chevron.down")
        XCTAssertEqual(visiblePaneButtons(in: row).count, 4)
    }

    func test_unread_pill_sits_after_red_pill_and_hides_alone_when_zero() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        let row = makeRow()
        container.addSubview(row)
        let theme = ZenttyTheme.fallback(for: nil)
        let badge = row.debugAccessForTesting.attentionBadge
        let unreadBadge = row.debugAccessForTesting.unreadBadge

        row.configure(
            with: makeSummary(collapsed: true, paneRows: [
                paneRow("input", attentionState: .needsInput),
                paneRow("ready", attentionState: .ready),
            ]),
            theme: theme,
            animated: false
        )
        container.layoutSubtreeIfNeeded()
        XCTAssertFalse(badge.isHidden)
        XCTAssertFalse(unreadBadge.isHidden)
        XCTAssertGreaterThan(unreadBadge.frame.minX, badge.frame.maxX)
        XCTAssertEqual(unreadBadge.accessibilityLabel(), "1 unread reply")

        row.configure(
            with: makeSummary(collapsed: true, paneRows: [
                paneRow("input", attentionState: .needsInput),
                paneRow("idle", attentionState: nil),
            ]),
            theme: theme,
            animated: false
        )
        XCTAssertFalse(badge.isHidden)
        XCTAssertTrue(unreadBadge.isHidden)

        row.configure(
            with: makeSummary(collapsed: true, paneRows: [
                paneRow("ready", attentionState: .ready),
                paneRow("idle", attentionState: nil),
            ]),
            theme: theme,
            animated: false
        )
        XCTAssertTrue(badge.isHidden)
        XCTAssertFalse(unreadBadge.isHidden)
    }

    func test_unread_pill_uses_the_dot_green_with_readable_count() throws {
        let row = makeRow()
        let rows = [
            paneRow("ready", attentionState: .ready),
            paneRow("idle", attentionState: nil),
        ]
        for dark in [true, false] {
            let theme = SidebarRestyleVisualReviewTests.theme(dark: dark)
            row.configure(with: makeSummary(collapsed: true, paneRows: rows), theme: theme, animated: false)
            let unreadBadge = row.debugAccessForTesting.unreadBadge
            let palette = SidebarWorklaneRowStyleResolver.paneCardPalette(
                worklaneColor: nil,
                isActive: true,
                isHovered: false,
                isPaneRowHovered: false,
                theme: theme
            )
            let fill = unreadBadge.fillColor
            let expected = palette.respondedMark.srgbClamped
            XCTAssertEqual(fill.redComponent, expected.redComponent, accuracy: 0.002, "dark: \(dark)")
            XCTAssertEqual(fill.greenComponent, expected.greenComponent, accuracy: 0.002, "dark: \(dark)")
            XCTAssertEqual(fill.blueComponent, expected.blueComponent, accuracy: 0.002, "dark: \(dark)")
            let textColor = try XCTUnwrap(unreadBadge.textColorForTesting)
            XCTAssertGreaterThanOrEqual(textColor.contrastRatio(against: fill), 4.5, "dark: \(dark)")
        }
    }

    func test_badge_count_text_is_white_on_red_and_dark_on_bright_green() {
        XCTAssertEqual(
            SidebarWorklaneAttentionBadge.countTextColor(on: SidebarWorklaneAttentionBadge.needsYouFillColor),
            SidebarWorklaneAttentionBadge.lightTextColor
        )
        XCTAssertEqual(
            SidebarWorklaneAttentionBadge.countTextColor(on: SidebarPaneStatusMarkView.Palette.responded),
            SidebarWorklaneAttentionBadge.darkTextColor
        )
        let redBadge = SidebarWorklaneAttentionBadge(kind: .needsYou)
        XCTAssertEqual(redBadge.textColorForTesting, SidebarWorklaneAttentionBadge.lightTextColor)
    }

    func test_header_shows_uppercase_title_and_pane_count() {
        let row = makeRow()
        let rows = [
            paneRow("a", attentionState: nil),
            paneRow("b", attentionState: .running),
        ]
        row.configure(
            with: makeSummary(collapsed: false, paneRows: rows),
            theme: ZenttyTheme.fallback(for: nil),
            animated: false
        )

        XCTAssertEqual(row.debugAccessForTesting.topLabel.stringValue, "DOCS")
        XCTAssertEqual(row.debugAccessForTesting.paneCountLabel.stringValue, "2")
        XCTAssertFalse(row.debugAccessForTesting.paneCountLabel.isHidden)
    }

    func test_badge_owns_its_clicks_and_requests_toggle_without_selecting_worklane() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        let row = makeRow()
        container.addSubview(row)
        let selection = SelectionRecorder()
        row.target = selection
        row.action = #selector(SelectionRecorder.select(_:))
        var toggled: [WorklaneID] = []
        row.onToggleCollapsedRequested = { toggled.append($0) }

        row.configure(
            with: makeSummary(collapsed: true, paneRows: [
                paneRow("a", attentionState: .needsInput),
                paneRow("b", attentionState: nil),
            ]),
            theme: ZenttyTheme.fallback(for: nil),
            animated: false
        )
        container.layoutSubtreeIfNeeded()

        let badge = row.debugAccessForTesting.attentionBadge
        XCTAssertFalse(badge.isHidden)
        XCTAssertGreaterThan(badge.frame.width, 0)
        let center = NSPoint(x: badge.bounds.midX, y: badge.bounds.midY)
        XCTAssertTrue(row.hitTest(container.convert(center, from: badge)) === badge)

        badge.performClick(nil)

        XCTAssertEqual(toggled, [WorklaneID("worklane-main")])
        XCTAssertEqual(selection.count, 0)
    }

    func test_chevron_owns_its_clicks_and_requests_toggle_without_selecting_worklane() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        let row = makeRow()
        container.addSubview(row)
        let selection = SelectionRecorder()
        row.target = selection
        row.action = #selector(SelectionRecorder.select(_:))
        var toggled: [WorklaneID] = []
        row.onToggleCollapsedRequested = { toggled.append($0) }

        row.configure(
            with: makeSummary(collapsed: false, paneRows: [
                paneRow("a", attentionState: nil),
                paneRow("b", attentionState: nil),
            ]),
            theme: ZenttyTheme.fallback(for: nil),
            animated: false
        )
        container.layoutSubtreeIfNeeded()

        let control = row.debugAccessForTesting.collapseControl
        XCTAssertGreaterThan(control.frame.width, 0)
        let center = NSPoint(x: control.bounds.midX, y: control.bounds.midY)
        XCTAssertTrue(row.hitTest(container.convert(center, from: control)) === control)

        control.performClick(nil)

        XCTAssertEqual(toggled, [WorklaneID("worklane-main")])
        XCTAssertEqual(selection.count, 0)
    }

    // MARK: - Helpers

    private final class SelectionRecorder: NSObject {
        var count = 0
        @objc func select(_ sender: Any?) { count += 1 }
    }

    private func visiblePaneButtons(in row: SidebarWorklaneRowButton) -> [SidebarPaneRowButton] {
        row.debugAccessForTesting.paneRowButtons.filter { $0.isDescendant(of: row) && !$0.isHiddenOrHasHiddenAncestor }
    }

    private func makeRow(width: CGFloat = 280, height: CGFloat = 120) -> SidebarWorklaneRowButton {
        let row = SidebarWorklaneRowButton(
            worklaneID: WorklaneID("worklane-main"),
            reducedMotionProvider: { true }
        )
        row.frame = NSRect(x: 0, y: 0, width: width, height: height)
        row.widthAnchor.constraint(equalToConstant: width).isActive = true
        return row
    }

    private func paneRow(
        _ id: String,
        attentionState: WorklaneAttentionState?,
        interactionKind: PaneInteractionKind? = nil,
        isWorking: Bool = false
    ) -> WorklaneSidebarPaneRow {
        WorklaneSidebarPaneRow(
            paneID: PaneID("pane-\(id)"),
            primaryText: id,
            trailingText: nil,
            detailText: "…/zentty",
            statusText: nil,
            attentionState: attentionState,
            interactionKind: interactionKind,
            isFocused: false,
            isWorking: isWorking
        )
    }

    private func makeSummary(collapsed: Bool, paneRows: [WorklaneSidebarPaneRow]) -> WorklaneSidebarSummary {
        WorklaneSidebarSummary(
            worklaneID: WorklaneID("worklane-main"),
            badgeText: "1",
            topLabel: "Docs",
            primaryText: "shell",
            paneRows: paneRows,
            isActive: true,
            isSidebarCollapsed: collapsed
        )
    }

    private func applyAgentState(_ state: PaneAgentState, in store: WorklaneStore, paneID: PaneID) {
        store.applyAgentStatusPayload(
            AgentStatusPayload(
                worklaneID: store.activeWorklaneID,
                paneID: paneID,
                state: state,
                origin: state == .running ? .explicitHook : .explicitAPI,
                toolName: "Codex",
                text: nil,
                sessionID: "session-\(paneID.rawValue)",
                artifactKind: nil,
                artifactLabel: nil,
                artifactURL: nil
            )
        )
    }
}
