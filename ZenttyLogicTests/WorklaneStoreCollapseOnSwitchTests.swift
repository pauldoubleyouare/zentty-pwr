import XCTest
@testable import Zentty

/// `[sidebar] collapse_inactive_worklanes`: switching worklanes collapses the
/// one you leave and expands the one you enter, and a click on a collapsed
/// card lands on the pane that needs you.
@MainActor
final class WorklaneStoreCollapseOnSwitchTests: XCTestCase {
    private let laneA = WorklaneID("wl_a")
    private let laneB = WorklaneID("wl_b")
    private let laneC = WorklaneID("wl_c")

    // MARK: - Leaving collapses, entering expands

    func test_switching_collapses_the_lane_you_leave_and_expands_the_one_you_enter() {
        let store = makeStore(enabled: true)
        store.setSidebarCollapsed(true, on: laneB)
        let received = record(store)

        store.selectWorklane(id: laneB)

        XCTAssertTrue(collapsed(store, laneA), "The lane you leave collapses")
        XCTAssertFalse(collapsed(store, laneB), "The lane you enter expands")
        XCTAssertEqual(
            received.changes.filter { $0 != .historyChanged },
            [.activeWorklaneChanged],
            "The switch's own notification redraws; no extra one"
        )
    }

    func test_flag_off_leaves_collapse_state_alone() {
        let store = makeStore(enabled: false)
        store.setSidebarCollapsed(true, on: laneB)

        store.selectWorklane(id: laneB)

        XCTAssertFalse(collapsed(store, laneA))
        XCTAssertTrue(collapsed(store, laneB))
    }

    func test_flag_is_read_on_every_switch() {
        var enabled = false
        let store = makeStore(enabledProvider: { enabled })

        store.selectWorklane(id: laneB)
        XCTAssertFalse(collapsed(store, laneA), "Off: nothing moves")

        enabled = true
        store.selectWorklane(id: laneC)
        XCTAssertTrue(collapsed(store, laneB), "Turned on in config.toml: the next switch applies it")
    }

    func test_reselecting_the_active_lane_changes_nothing() {
        let store = makeStore(enabled: true)
        store.setSidebarCollapsed(true, on: laneA)

        store.selectWorklane(id: laneA)

        XCTAssertTrue(collapsed(store, laneA), "No switch, so a collapse made by hand holds")
    }

    func test_every_switch_path_applies_it() {
        let store = makeStore(enabled: true)

        store.selectWorklaneAndFocusPane(worklaneID: laneB, paneID: PaneID("pn_b"))
        XCTAssertTrue(collapsed(store, laneA), "Sidebar pane click, notification, peek")
        XCTAssertFalse(collapsed(store, laneB))

        store.selectNextWorklane()
        XCTAssertEqual(store.activeWorklaneID, laneC)
        XCTAssertTrue(collapsed(store, laneB), "Next / previous worklane")
        XCTAssertFalse(collapsed(store, laneC))

        let created = store.createWorklane()
        XCTAssertTrue(collapsed(store, laneC), "Leaving for a new worklane")
        XCTAssertFalse(collapsed(store, created))

        store.closeActiveWorklane()
        XCTAssertEqual(store.activeWorklaneID, laneC)
        XCTAssertFalse(collapsed(store, laneC), "Closing a worklane expands the one you land in")
    }

    // MARK: - Manual control

    func test_a_lane_expanded_by_hand_stays_open_until_you_visit_and_leave_it() {
        let store = makeStore(enabled: true)
        store.setAllSidebarCollapsed(true)
        store.setSidebarCollapsed(false, on: laneC)

        store.selectWorklane(id: laneB)
        XCTAssertFalse(collapsed(store, laneC), "Other lanes keep their state")

        store.selectWorklane(id: laneC)
        store.selectWorklane(id: laneA)
        XCTAssertTrue(collapsed(store, laneC), "Leaving it collapses it")
    }

    func test_collapsing_the_active_lane_by_hand_holds_until_the_next_switch() {
        let store = makeStore(enabled: true)

        XCTAssertTrue(store.toggleSidebarCollapsed(on: laneA))
        XCTAssertTrue(collapsed(store, laneA))

        store.selectWorklane(id: laneB)
        store.selectWorklane(id: laneA)
        XCTAssertFalse(collapsed(store, laneA), "Entering it again expands it")
    }

    func test_collapse_and_expand_all_still_work() {
        let store = makeStore(enabled: true)

        XCTAssertTrue(store.setAllSidebarCollapsed(true))
        XCTAssertTrue([laneA, laneB, laneC].allSatisfy { collapsed(store, $0) })

        XCTAssertTrue(store.setAllSidebarCollapsed(false))
        XCTAssertTrue([laneA, laneB, laneC].allSatisfy { !collapsed(store, $0) })
    }

    // MARK: - Where a collapsed card click lands

    func test_landing_prefers_needs_you_over_unread_newest_first() {
        let now = Date()
        let summary = makeSummary(collapsed: true, paneRows: [
            paneRow("unread-new", attentionState: .ready, activity: now),
            paneRow("input-old", attentionState: .needsInput, activity: now.addingTimeInterval(-60)),
            paneRow("approval-new", attentionState: nil, interactionKind: .approval, activity: now.addingTimeInterval(-10)),
            paneRow("idle", attentionState: nil, activity: now.addingTimeInterval(10)),
        ])

        XCTAssertEqual(summary.collapsedCardLandingPaneID, PaneID("pane-approval-new"))
    }

    func test_landing_falls_back_to_the_newest_unread_reply() {
        let now = Date()
        let summary = makeSummary(collapsed: true, paneRows: [
            paneRow("running", attentionState: .running, isWorking: true, activity: now),
            paneRow("check-back", attentionState: .checkBack, activity: now.addingTimeInterval(-30)),
            paneRow("stopped", attentionState: .unresolvedStop, activity: now.addingTimeInterval(-5)),
        ])

        XCTAssertEqual(summary.collapsedCardLandingPaneID, PaneID("pane-stopped"))
    }

    func test_landing_ignores_row_order_and_keeps_row_order_on_ties() {
        let now = Date()
        let frozen = makeSummary(collapsed: true, paneRows: [
            paneRow("older", attentionState: .needsInput, activity: now.addingTimeInterval(-30)),
            paneRow("newer", attentionState: .needsInput, activity: now),
        ])
        XCTAssertEqual(frozen.collapsedCardLandingPaneID, PaneID("pane-newer"), "A frozen row order doesn't change the pick")

        let tied = makeSummary(collapsed: true, paneRows: [
            paneRow("first", attentionState: .ready),
            paneRow("second", attentionState: .ready),
        ])
        XCTAssertEqual(tied.collapsedCardLandingPaneID, PaneID("pane-first"))
    }

    func test_no_landing_pane_when_expanded_or_nothing_waits() {
        let waiting = [paneRow("input", attentionState: .needsInput), paneRow("idle", attentionState: nil)]
        XCTAssertNil(makeSummary(collapsed: false, paneRows: waiting).collapsedCardLandingPaneID, "Expanded: click the row itself")

        let quiet = makeSummary(collapsed: true, paneRows: [
            paneRow("idle", attentionState: nil),
            paneRow("running", attentionState: .running, isWorking: true),
        ])
        XCTAssertNil(quiet.collapsedCardLandingPaneID, "Nothing waits: the lane's last-focused pane")
    }

    func test_store_lane_lands_on_needs_you_over_an_unread_reply() throws {
        let lane = try makeAgentLane(withNeedsInput: true)
        let store = lane.store
        let inputPaneID = try XCTUnwrap(lane.inputPaneID)

        let otherLane = store.createWorklane()
        XCTAssertTrue(collapsed(store, lane.id), "Leaving the agent lane collapses it")
        XCTAssertEqual(try landingPane(in: store, lane.id), inputPaneID, "Needs you comes first")

        store.selectWorklaneAndFocusPane(worklaneID: lane.id, paneID: inputPaneID)
        XCTAssertEqual(store.activeWorklane?.focusedPaneID, inputPaneID)
        XCTAssertFalse(collapsed(store, lane.id))
        XCTAssertTrue(collapsed(store, otherLane))
    }

    func test_store_lane_lands_on_the_unread_reply_when_nothing_needs_you() throws {
        let lane = try makeAgentLane(withNeedsInput: false)
        let store = lane.store

        store.createWorklane()

        XCTAssertNotEqual(store.worklanes.first { $0.id == lane.id }?.focusedPaneID, lane.agentPaneID)
        XCTAssertEqual(try landingPane(in: store, lane.id), lane.agentPaneID)
    }

    // MARK: - Click on a collapsed card (any flag)

    func test_card_click_expands_and_lands_on_the_pane_that_needs_you_with_the_flag_off() throws {
        let lane = try makeAgentLane(withNeedsInput: true, accordion: false)
        lane.store.setSidebarCollapsed(true, on: lane.id)
        let landing = try landingPane(in: lane.store, lane.id)
        XCTAssertEqual(landing, lane.inputPaneID)

        lane.store.openCollapsedWorklane(id: lane.id, landingPaneID: landing)

        XCTAssertFalse(collapsed(lane.store, lane.id), "Expands explicitly, accordion or not")
        XCTAssertEqual(lane.store.worklanes.first { $0.id == lane.id }?.focusedPaneID, lane.inputPaneID)
    }

    func test_card_click_with_nothing_waiting_opens_the_last_focused_pane() {
        let store = makeStore(enabled: false)
        store.setSidebarCollapsed(true, on: laneB)
        let received = record(store)

        store.openCollapsedWorklane(id: laneB, landingPaneID: nil)

        XCTAssertEqual(store.activeWorklaneID, laneB)
        XCTAssertFalse(collapsed(store, laneB))
        XCTAssertFalse(collapsed(store, laneA), "Flag off: the lane you leave keeps its state")
        XCTAssertEqual(store.activeWorklane?.focusedPaneID, PaneID("pn_b"))
        XCTAssertTrue(received.changes.contains(.worklaneListChanged), "The expand redraws the card")
    }

    func test_card_click_with_the_flag_on_still_collapses_the_lane_you_leave() {
        let store = makeStore(enabled: true)
        store.setSidebarCollapsed(true, on: laneC)

        store.openCollapsedWorklane(id: laneC, landingPaneID: nil)

        XCTAssertEqual(store.activeWorklaneID, laneC)
        XCTAssertFalse(collapsed(store, laneC))
        XCTAssertTrue(collapsed(store, laneA))
    }

    // MARK: - Config

    func test_config_defaults_off_and_round_trips() {
        XCTAssertFalse(AppConfig.default.sidebar.collapseInactiveWorklanes)
        XCTAssertTrue(AppConfigTOML.encode(.default).contains("collapse_inactive_worklanes = false"))

        var config = AppConfig.default
        config.sidebar.collapseInactiveWorklanes = true
        let encoded = AppConfigTOML.encode(config)

        XCTAssertTrue(encoded.contains("[sidebar]\nshow_overlays = true\nshow_server_ports = false\ncollapse_inactive_worklanes = true"))
        XCTAssertEqual(AppConfigTOML.decode(encoded)?.sidebar.collapseInactiveWorklanes, true)
    }

    func test_config_decodes_the_key_and_rejects_non_bool() {
        let decoded = AppConfigTOML.decode("""
            [sidebar]
            collapse_inactive_worklanes = true
            """)
        XCTAssertEqual(decoded?.sidebar.collapseInactiveWorklanes, true)
        XCTAssertNil(AppConfigTOML.decode("""
            [sidebar]
            collapse_inactive_worklanes = "yes"
            """))
    }

    // MARK: - Helpers

    private final class Recorder {
        var changes: [WorklaneChange] = []
    }

    private func record(_ store: WorklaneStore) -> Recorder {
        let recorder = Recorder()
        let subscription = store.subscribe { recorder.changes.append($0) }
        addTeardownBlock { store.unsubscribe(subscription) }
        return recorder
    }

    private func collapsed(_ store: WorklaneStore, _ id: WorklaneID) -> Bool {
        store.worklanes.first { $0.id == id }?.isSidebarCollapsed ?? false
    }

    private func landingPane(in store: WorklaneStore, _ id: WorklaneID) throws -> PaneID? {
        let worklane = try XCTUnwrap(store.worklanes.first { $0.id == id })
        return WorklaneSidebarSummaryBuilder
            .summary(for: worklane, isActive: id == store.activeWorklaneID)
            .collapsedCardLandingPaneID
    }

    /// The active lane of a fresh store (accordion on by default) with three panes: an
    /// agent marked Check back, optionally an agent asking for input, and the
    /// focused shell.
    private func makeAgentLane(
        withNeedsInput: Bool,
        accordion: Bool = true
    ) throws -> (store: WorklaneStore, id: WorklaneID, agentPaneID: PaneID, inputPaneID: PaneID?) {
        let store = WorklaneStore(readyStatusDebounceInterval: 0, collapseInactiveWorklanesProvider: { accordion })
        let laneID = store.activeWorklaneID
        let agentPaneID = try XCTUnwrap(store.activeWorklane?.paneStripState.focusedPaneID)
        var inputPaneID: PaneID?
        if withNeedsInput {
            store.send(.splitHorizontally)
            inputPaneID = try XCTUnwrap(store.activeWorklane?.paneStripState.focusedPaneID)
        }
        store.send(.splitHorizontally)
        let shellPaneID = try XCTUnwrap(store.activeWorklane?.paneStripState.focusedPaneID)

        applyAgentState(.running, in: store, worklaneID: laneID, paneID: agentPaneID)
        applyAgentState(.idle, in: store, worklaneID: laneID, paneID: agentPaneID)
        store.focusPane(id: agentPaneID)
        store.focusPane(id: shellPaneID)
        XCTAssertTrue(store.toggleUnread(paneID: agentPaneID), "Marks the agent pane Check back")
        if let inputPaneID {
            applyAgentState(.needsInput, in: store, worklaneID: laneID, paneID: inputPaneID)
        }
        return (store, laneID, agentPaneID, inputPaneID)
    }

    private func makeStore(enabled: Bool) -> WorklaneStore {
        makeStore(enabledProvider: { enabled })
    }

    /// Three single-pane lanes, `wl_a` active and every lane expanded.
    private func makeStore(enabledProvider: @escaping @MainActor () -> Bool) -> WorklaneStore {
        let store = WorklaneStore(collapseInactiveWorklanesProvider: enabledProvider)
        store.replaceWorklanes(
            [laneA, laneB, laneC].map { id in
                let paneID = PaneID("pn_" + id.rawValue.dropFirst(3))
                return WorklaneState(
                    id: id,
                    title: id.rawValue,
                    paneStripState: PaneStripState(
                        panes: [PaneState(id: paneID, title: "shell")],
                        focusedPaneID: paneID
                    )
                )
            },
            activeWorklaneID: laneA
        )
        store.setAllSidebarCollapsed(false)
        return store
    }

    private func paneRow(
        _ id: String,
        attentionState: WorklaneAttentionState?,
        interactionKind: PaneInteractionKind? = nil,
        isWorking: Bool = false,
        activity: Date? = nil
    ) -> WorklaneSidebarPaneRow {
        var row = WorklaneSidebarPaneRow(
            paneID: PaneID("pane-\(id)"),
            primaryText: id,
            trailingText: nil,
            detailText: nil,
            statusText: nil,
            attentionState: attentionState,
            interactionKind: interactionKind,
            isFocused: false,
            isWorking: isWorking
        )
        row.activityDate = activity
        return row
    }

    private func makeSummary(collapsed: Bool, paneRows: [WorklaneSidebarPaneRow]) -> WorklaneSidebarSummary {
        WorklaneSidebarSummary(
            worklaneID: WorklaneID("worklane-main"),
            badgeText: "1",
            topLabel: "Jobs",
            primaryText: "shell",
            paneRows: paneRows,
            isActive: false,
            isSidebarCollapsed: collapsed
        )
    }

    private func applyAgentState(
        _ state: PaneAgentState,
        in store: WorklaneStore,
        worklaneID: WorklaneID,
        paneID: PaneID
    ) {
        store.applyAgentStatusPayload(
            AgentStatusPayload(
                worklaneID: worklaneID,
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
