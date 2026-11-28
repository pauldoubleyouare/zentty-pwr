import XCTest
@testable import Zentty

@MainActor
final class WorklaneStoreSidebarCollapseTests: XCTestCase {
    private let laneA = WorklaneID("wl_a")
    private let laneB = WorklaneID("wl_b")

    func test_toggle_flips_targeted_lane_only_and_emits_list_change() {
        let store = makeStore()
        let received = record(store)

        XCTAssertTrue(store.toggleSidebarCollapsed(on: laneA))

        XCTAssertTrue(collapsed(store, laneA))
        XCTAssertFalse(collapsed(store, laneB))
        XCTAssertEqual(received.listChangeCount, 1)

        XCTAssertTrue(store.toggleSidebarCollapsed(on: laneA))
        XCTAssertFalse(collapsed(store, laneA))
        XCTAssertEqual(received.listChangeCount, 2)
    }

    func test_set_to_current_value_is_a_no_op_without_notification() {
        let store = makeStore()
        let received = record(store)

        XCTAssertFalse(store.setSidebarCollapsed(false, on: laneA))
        XCTAssertEqual(received.listChangeCount, 0)
    }

    func test_unknown_worklane_is_a_no_op() {
        let store = makeStore()
        let received = record(store)

        XCTAssertFalse(store.toggleSidebarCollapsed(on: WorklaneID("wl_missing")))
        XCTAssertEqual(received.listChangeCount, 0)
    }

    func test_set_all_collapses_every_lane_with_one_notification() {
        let store = makeStore()
        store.setSidebarCollapsed(true, on: laneB)
        let received = record(store)

        XCTAssertTrue(store.setAllSidebarCollapsed(true))
        XCTAssertTrue(collapsed(store, laneA))
        XCTAssertTrue(collapsed(store, laneB))
        XCTAssertEqual(received.listChangeCount, 1)

        XCTAssertFalse(store.setAllSidebarCollapsed(true), "Already collapsed: nothing to do")
        XCTAssertEqual(received.listChangeCount, 1)

        XCTAssertTrue(store.setAllSidebarCollapsed(false))
        XCTAssertFalse(collapsed(store, laneA))
        XCTAssertFalse(collapsed(store, laneB))
        XCTAssertEqual(received.listChangeCount, 2)
    }

    func test_collapsed_flag_reaches_the_sidebar_summary() throws {
        let store = makeStore()
        store.setSidebarCollapsed(true, on: laneA)
        let worklane = try XCTUnwrap(store.worklanes.first { $0.id == laneA })

        let summary = WorklaneSidebarSummaryBuilder.summary(for: worklane, isActive: true)

        XCTAssertTrue(summary.isSidebarCollapsed)
    }

    // MARK: - Helpers

    private final class Recorder {
        var changes: [WorklaneChange] = []
        var listChangeCount: Int {
            changes.filter {
                if case .worklaneListChanged = $0 { return true }
                return false
            }.count
        }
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

    private func makeStore() -> WorklaneStore {
        let store = WorklaneStore()
        let paneA = PaneID("pn_a")
        let paneB = PaneID("pn_b")
        store.replaceWorklanes([
            WorklaneState(
                id: laneA,
                title: nil,
                paneStripState: PaneStripState(
                    panes: [PaneState(id: paneA, title: "shell")],
                    focusedPaneID: paneA
                )
            ),
            WorklaneState(
                id: laneB,
                title: "other",
                paneStripState: PaneStripState(
                    panes: [PaneState(id: paneB, title: "shell")],
                    focusedPaneID: paneB
                )
            ),
        ])
        return store
    }
}
