import XCTest
@testable import Zentty

@MainActor
final class WorklaneStoreReorderingTests: XCTestCase {
    func test_moveWorklane_byID_movesItemToFinalIndexAndPreservesActiveWorklane() {
        let store = makeStore(activeID: "B")
        var changes: [WorklaneChange] = []
        store.subscribe { changes.append($0) }

        let didMove = store.moveWorklane(id: WorklaneID("A"), toIndex: 2)

        XCTAssertTrue(didMove)
        XCTAssertEqual(store.worklanes.map(\.id), ids("B", "C", "A"))
        XCTAssertEqual(store.activeWorklaneID, WorklaneID("B"))
        XCTAssertEqual(changes, [.worklaneListChanged])
    }

    func test_moveWorklane_noOpsForSameOrderUnknownIDAndInvalidIndex() {
        let store = makeStore(activeID: "A")
        var changes: [WorklaneChange] = []
        store.subscribe { changes.append($0) }

        XCTAssertFalse(store.moveWorklane(id: WorklaneID("A"), toIndex: 0))
        XCTAssertFalse(store.moveWorklane(id: WorklaneID("missing"), toIndex: 1))
        XCTAssertFalse(store.moveWorklane(id: WorklaneID("A"), toIndex: -1))
        XCTAssertFalse(store.moveWorklane(id: WorklaneID("A"), toIndex: 3))

        XCTAssertEqual(store.worklanes.map(\.id), ids("A", "B", "C"))
        XCTAssertTrue(changes.isEmpty)
    }

    func test_reorderWorklanes_acceptsExactPermutationAndRejectsInvalidOrders() {
        let store = makeStore(activeID: "C")
        var changes: [WorklaneChange] = []
        store.subscribe { changes.append($0) }

        XCTAssertTrue(store.reorderWorklanes(to: ids("C", "A", "B")))
        XCTAssertEqual(store.worklanes.map(\.id), ids("C", "A", "B"))
        XCTAssertEqual(store.activeWorklaneID, WorklaneID("C"))

        XCTAssertFalse(store.reorderWorklanes(to: ids("C", "A")))
        XCTAssertFalse(store.reorderWorklanes(to: ids("C", "A", "A")))
        XCTAssertFalse(store.reorderWorklanes(to: ids("C", "A", "missing")))
        XCTAssertFalse(store.reorderWorklanes(to: ids("C", "A", "B")))

        XCTAssertEqual(store.worklanes.map(\.id), ids("C", "A", "B"))
        XCTAssertEqual(changes, [.worklaneListChanged])
    }

    private func makeStore(activeID: String) -> WorklaneStore {
        WorklaneStore(
            worklanes: [
                makeWorklane("A"),
                makeWorklane("B"),
                makeWorklane("C"),
            ],
            activeWorklaneID: WorklaneID(activeID)
        )
    }

    private func makeWorklane(_ id: String) -> WorklaneState {
        let paneID = PaneID("pane-\(id)")
        return WorklaneState(
            id: WorklaneID(id),
            title: id,
            paneStripState: PaneStripState(
                panes: [
                    PaneState(id: paneID, title: id),
                ],
                focusedPaneID: paneID
            )
        )
    }

    private func ids(_ values: String...) -> [WorklaneID] {
        values.map(WorklaneID.init)
    }
}

/// `[sidebar] sort_worklanes_by_activity` and Pin to Top: the store's own
/// worklane order is the sidebar's, so every "in sidebar order" path follows.
@MainActor
final class WorklaneStoreSidebarOrderTests: XCTestCase {
    /// In the past, so a live `Date()` activity always sorts newer.
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - Sort by activity

    func test_sort_orders_lanes_newest_activity_first() {
        let store = makeStore([lane("A", activityAt: 10), lane("B", activityAt: 30), lane("C", activityAt: 20)])

        XCTAssertTrue(store.reconcileWorklaneOrder())

        XCTAssertEqual(order(store), ["B", "C", "A"])
    }

    func test_lanes_without_activity_go_below_in_their_order_and_ties_keep_order() {
        let store = makeStore([
            lane("D"), lane("A"), lane("B", activityAt: 5), lane("C", activityAt: 5), lane("E", activityAt: 9),
        ])

        store.reconcileWorklaneOrder()

        XCTAssertEqual(order(store), ["E", "B", "C", "D", "A"])
        XCTAssertFalse(store.reconcileWorklaneOrder(), "Stable: a second pass changes nothing")
    }

    func test_lane_activity_is_its_newest_pane_including_floats() {
        let stripPane = PaneID("pane-strip")
        let floatPane = PaneID("pane-float")
        var stripActivity = PaneAuxiliaryState()
        stripActivity.activity = PaneActivity(updatedAt: base.addingTimeInterval(5))
        var floatActivity = PaneAuxiliaryState()
        floatActivity.activity = PaneActivity(updatedAt: base.addingTimeInterval(50))
        let worklane = WorklaneState(
            id: WorklaneID("F"),
            title: "F",
            paneStripState: PaneStripState(panes: [PaneState(id: stripPane, title: "strip")], focusedPaneID: stripPane),
            auxiliaryStateByPaneID: [stripPane: stripActivity, floatPane: floatActivity],
            floatingPanes: [
                FloatingPaneState(
                    pane: PaneState(id: floatPane, title: "float"),
                    mode: .floating,
                    floatFrame: NormalizedRect(
                        rect: CGRect(x: 0, y: 0, width: 100, height: 100),
                        in: CGRect(x: 0, y: 0, width: 1000, height: 800)
                    ),
                    stackOrder: 0,
                    origin: nil
                ),
            ]
        )

        XCTAssertEqual(worklane.latestActivityDate, base.addingTimeInterval(50))
        XCTAssertNil(lane("X").latestActivityDate)
    }

    func test_agent_reply_moves_its_lane_up_once_the_change_is_delivered() async {
        let store = makeStore([lane("A", activityAt: 10), lane("B", activityAt: 20), lane("C", activityAt: 5)])
        store.reconcileWorklaneOrder()
        XCTAssertEqual(order(store), ["B", "A", "C"])
        var changes: [WorklaneChange] = []
        store.subscribe { changes.append($0) }

        store.applyAgentStatusPayload(prompt(in: "C"))
        XCTAssertEqual(order(store), ["B", "A", "C"], "Not mid-change: the caller may still hold an index")

        await store.pendingWorklaneOrderReconcile?.value
        XCTAssertEqual(order(store), ["C", "B", "A"], "The user's prompt counts as activity")
        XCTAssertTrue(changes.contains(.worklaneListChanged))
    }

    func test_selecting_or_focusing_a_lane_does_not_reorder() async throws {
        let store = makeStore([lane("B", activityAt: 20), lane("A", activityAt: 10), lane("C")])

        store.selectWorklane(id: WorklaneID("C"))
        store.focusPane(id: PaneID("pane-C"))
        store.selectNextWorklane()
        await store.pendingWorklaneOrderReconcile?.value

        XCTAssertEqual(order(store), ["B", "A", "C"])
    }

    func test_setting_off_without_pins_keeps_order_and_queues_nothing() {
        let store = makeStore(
            [lane("A", activityAt: 1), lane("B", activityAt: 3), lane("C", activityAt: 2)],
            sortsByActivity: false
        )

        store.setColor(.blue, on: WorklaneID("A"))

        XCTAssertNil(store.pendingWorklaneOrderReconcile)
        XCTAssertFalse(store.reconcileWorklaneOrder())
        XCTAssertEqual(order(store), ["A", "B", "C"])
    }

    func test_setting_is_read_live() {
        var enabled = false
        let store = WorklaneStore(
            worklanes: [lane("A", activityAt: 1), lane("B", activityAt: 2)],
            sortWorklanesByActivityProvider: { enabled }
        )
        XCTAssertFalse(store.reconcileWorklaneOrder())

        enabled = true

        XCTAssertTrue(store.reconcileWorklaneOrder(), "Turned on in config.toml: the next reconcile sorts")
        XCTAssertEqual(order(store), ["B", "A"])
    }

    func test_config_defaults_off_and_round_trips() {
        XCTAssertFalse(AppConfig.default.sidebar.sortWorklanesByActivity)
        XCTAssertTrue(AppConfigTOML.encode(.default).contains("sort_worklanes_by_activity = false"))

        var config = AppConfig.default
        config.sidebar.sortWorklanesByActivity = true
        let encoded = AppConfigTOML.encode(config)

        XCTAssertTrue(encoded.contains("sort_worklanes_by_activity = true"))
        XCTAssertEqual(AppConfigTOML.decode(encoded)?.sidebar.sortWorklanesByActivity, true)
        XCTAssertNil(AppConfigTOML.decode("""
            [sidebar]
            sort_worklanes_by_activity = "yes"
            """))
    }

    // MARK: - Pin to top

    func test_pinned_lanes_sit_on_top_in_their_order_unaffected_by_activity() {
        let store = makeStore([
            lane("A", activityAt: 50), lane("P2", activityAt: 1, pinned: true),
            lane("B", activityAt: 40), lane("P1", pinned: true),
        ])

        store.reconcileWorklaneOrder()

        XCTAssertEqual(order(store), ["P2", "P1", "A", "B"])
    }

    func test_pins_float_to_top_with_the_sort_off() {
        let store = makeStore([lane("A"), lane("B"), lane("C")], sortsByActivity: false)

        XCTAssertTrue(store.setPinned(true, on: WorklaneID("C")))
        XCTAssertEqual(order(store), ["C", "A", "B"])

        store.togglePinned(on: WorklaneID("B"))
        XCTAssertEqual(order(store), ["C", "B", "A"], "A new pin joins the end of the pinned group")

        store.setPinned(false, on: WorklaneID("C"))
        XCTAssertEqual(order(store), ["B", "C", "A"], "Unpinned lands at the top of the rest")
        XCTAssertEqual(store.worklanes.map(\.isPinned), [true, false, false])
        XCTAssertFalse(store.setPinned(true, on: WorklaneID("B")), "Already pinned")
    }

    func test_pinning_the_top_lane_still_notifies_for_the_glyph() {
        let store = makeStore([lane("A"), lane("B")], sortsByActivity: false)
        var changes: [WorklaneChange] = []
        store.subscribe { changes.append($0) }

        store.setPinned(true, on: WorklaneID("A"))

        XCTAssertEqual(order(store), ["A", "B"])
        XCTAssertEqual(changes, [.worklaneListChanged])
    }

    // MARK: - Anti-jump hold

    func test_activity_reorder_waits_while_held_and_lands_on_release() {
        var held = true
        let store = makeStore([lane("A", activityAt: 10), lane("B", activityAt: 20)])
        store.worklaneOrderHoldProvider = { held }

        XCTAssertFalse(store.reconcileWorklaneOrder())
        XCTAssertEqual(order(store), ["A", "B"], "Pointer over the sidebar: nothing moves")

        held = false
        XCTAssertTrue(store.reconcileWorklaneOrder())
        XCTAssertEqual(order(store), ["B", "A"])
    }

    func test_explicit_pin_lands_under_the_hold_but_the_sort_still_waits() {
        var held = true
        let store = makeStore([lane("A", activityAt: 10), lane("B", activityAt: 20), lane("C", activityAt: 30)])
        store.worklaneOrderHoldProvider = { held }

        store.setPinned(true, on: WorklaneID("B"))
        XCTAssertEqual(order(store), ["B", "A", "C"])

        held = false
        store.reconcileWorklaneOrder()
        XCTAssertEqual(order(store), ["B", "C", "A"])
    }

    // MARK: - Navigation and drag follow the displayed order

    func test_next_and_previous_worklane_follow_the_displayed_order() {
        let store = makeStore(
            [lane("A", activityAt: 10), lane("B", activityAt: 30), lane("C", activityAt: 20)],
            active: "A"
        )
        store.reconcileWorklaneOrder()
        let sidebar = WorklaneSidebarSummaryBuilder.summaries(
            for: store.worklanes,
            activeWorklaneID: store.activeWorklaneID
        )
        XCTAssertEqual(sidebar.map(\.worklaneID.rawValue), ["B", "C", "A"])

        store.selectNextWorklane()
        XCTAssertEqual(store.activeWorklaneID, WorklaneID("B"), "Wraps from the bottom lane to the top")
        store.selectNextWorklane()
        XCTAssertEqual(store.activeWorklaneID, WorklaneID("C"))
        store.selectPreviousWorklane()
        XCTAssertEqual(store.activeWorklaneID, WorklaneID("B"))
    }

    func test_moves_stay_within_the_pinned_or_unpinned_group() {
        let store = makeStore(
            [lane("P1", pinned: true), lane("P2", pinned: true), lane("A"), lane("B")],
            sortsByActivity: false
        )

        XCTAssertTrue(store.moveWorklane(id: WorklaneID("P1"), toIndex: 3))
        XCTAssertEqual(order(store), ["P2", "P1", "A", "B"], "A pinned lane stops at the end of the pins")

        XCTAssertTrue(store.moveWorklane(id: WorklaneID("B"), toIndex: 0))
        XCTAssertEqual(order(store), ["P2", "P1", "B", "A"], "An unpinned lane stops below the pins")
        XCTAssertEqual(store.worklaneMoveRange(for: WorklaneID("P1")), 0...1)
        XCTAssertEqual(store.worklaneMoveRange(for: WorklaneID("A")), 2...3)
    }

    func test_with_the_sort_on_unpinned_lanes_keep_their_slot_and_pins_still_move() {
        let store = makeStore([
            lane("P1", pinned: true), lane("P2", pinned: true), lane("A", activityAt: 20), lane("B", activityAt: 10),
        ])

        XCTAssertEqual(store.worklaneMoveRange(for: WorklaneID("B")), 3...3)
        XCTAssertFalse(store.moveWorklane(id: WorklaneID("B"), toIndex: 2), "The sort owns an unpinned lane's slot")
        XCTAssertTrue(store.moveWorklane(id: WorklaneID("P2"), toIndex: 0))
        XCTAssertEqual(order(store), ["P2", "P1", "A", "B"])
    }

    // MARK: - Sidebar surface

    func test_lane_menu_offers_pin_to_top_or_unpin() throws {
        let controller = SidebarWorklaneRowMenuController()
        var toggled: [WorklaneID] = []
        controller.onTogglePinRequested = { toggled.append($0) }

        let unpinnedMenu = try XCTUnwrap(controller.makeMenu(
            worklaneID: WorklaneID("A"),
            summary: summary(pinned: false),
            moveAvailability: .none
        ))
        let pinItem = try XCTUnwrap(unpinnedMenu.items.first { $0.title == "Pin to Top" })
        _ = (pinItem.target as AnyObject?)?.perform(pinItem.action)
        XCTAssertEqual(toggled, [WorklaneID("A")])

        let pinnedMenu = try XCTUnwrap(controller.makeMenu(
            worklaneID: WorklaneID("A"),
            summary: summary(pinned: true),
            moveAvailability: .none
        ))
        XCTAssertNotNil(pinnedMenu.items.first { $0.title == "Unpin" })
        XCTAssertNil(pinnedMenu.items.first { $0.title == "Pin to Top" })
    }

    func test_pinned_untitled_lane_keeps_its_header_for_the_glyph() {
        let row = WorklaneSidebarPaneRow(
            paneID: PaneID("pane-A"), primaryText: "shell", trailingText: nil, detailText: nil,
            statusText: nil, attentionState: nil, isFocused: true, isWorking: false
        )
        let unpinned = WorklaneSidebarSummary(
            worklaneID: WorklaneID("A"), badgeText: "1", primaryText: "shell", paneRows: [row], isActive: true
        )
        let pinned = WorklaneSidebarSummary(
            worklaneID: WorklaneID("A"), badgeText: "1", primaryText: "shell", paneRows: [row], isActive: true,
            isPinned: true
        )

        XCTAssertFalse(SidebarWorklaneRowLayout.visibleTextRows(for: unpinned).contains(.topLabel))
        XCTAssertTrue(SidebarWorklaneRowLayout.visibleTextRows(for: pinned).contains(.topLabel))
    }

    // MARK: - Helpers

    private func makeStore(
        _ lanes: [WorklaneState],
        sortsByActivity: Bool = true,
        active: String? = nil
    ) -> WorklaneStore {
        WorklaneStore(
            worklanes: lanes,
            activeWorklaneID: active.map(WorklaneID.init),
            sortWorklanesByActivityProvider: { sortsByActivity }
        )
    }

    private func lane(_ id: String, activityAt offset: TimeInterval? = nil, pinned: Bool = false) -> WorklaneState {
        let paneID = PaneID("pane-\(id)")
        var auxiliary = PaneAuxiliaryState()
        if let offset {
            auxiliary.activity = PaneActivity(text: "reply", role: .agent, updatedAt: base.addingTimeInterval(offset))
        }
        var worklane = WorklaneState(
            id: WorklaneID(id),
            title: id,
            paneStripState: PaneStripState(panes: [PaneState(id: paneID, title: id)], focusedPaneID: paneID),
            auxiliaryStateByPaneID: [paneID: auxiliary]
        )
        worklane.isPinned = pinned
        return worklane
    }

    private func order(_ store: WorklaneStore) -> [String] {
        store.worklanes.map(\.id.rawValue)
    }

    private func summary(pinned: Bool) -> WorklaneSidebarSummary {
        WorklaneSidebarSummary(
            worklaneID: WorklaneID("A"), badgeText: "1", topLabel: "A", primaryText: "shell",
            isActive: false, isPinned: pinned
        )
    }

    private func prompt(in laneID: String) -> AgentStatusPayload {
        var payload = AgentStatusPayload(
            worklaneID: WorklaneID(laneID), paneID: PaneID("pane-\(laneID)"), signalKind: .lifecycle,
            state: .running, origin: .explicitHook, toolName: AgentTool.claudeCode.displayName, text: nil,
            sessionID: "root", artifactKind: nil, artifactLabel: nil, artifactURL: nil
        )
        payload.activityText = "Fix the sidebar"
        payload.activityRole = .user
        return payload
    }
}
