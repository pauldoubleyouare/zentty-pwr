import AppKit
import XCTest
@testable import Zentty

final class SidebarPaneRowDragModelTests: XCTestCase {

    // MARK: - Hit Testing

    func test_target_picks_the_nearest_pane_boundary_inside_the_hovered_row() {
        let frames = worklaneFrames()
        let boundaries = paneBoundaries()

        XCTAssertEqual(
            SidebarPaneRowDragModel.target(
                cursor: CGPoint(x: 100, y: 12),
                worklaneFrames: frames,
                paneBoundaries: boundaries
            ),
            .existingWorklaneAtPaneIndex(WorklaneID("general"), paneIndex: 0)
        )
        XCTAssertEqual(
            SidebarPaneRowDragModel.target(
                cursor: CGPoint(x: 100, y: 44),
                worklaneFrames: frames,
                paneBoundaries: boundaries
            ),
            .existingWorklaneAtPaneIndex(WorklaneID("general"), paneIndex: 1)
        )
        XCTAssertEqual(
            SidebarPaneRowDragModel.target(
                cursor: CGPoint(x: 100, y: 78),
                worklaneFrames: frames,
                paneBoundaries: boundaries
            ),
            .existingWorklaneAtPaneIndex(WorklaneID("general"), paneIndex: 2)
        )
    }

    func test_target_reads_only_the_hovered_worklane_boundaries() {
        let target = SidebarPaneRowDragModel.target(
            cursor: CGPoint(x: 100, y: 130),
            worklaneFrames: worklaneFrames(),
            paneBoundaries: paneBoundaries()
        )

        XCTAssertEqual(target, .existingWorklaneAtPaneIndex(WorklaneID("health"), paneIndex: 0))
    }

    func test_target_is_none_between_rows_so_a_row_drag_never_creates_a_worklane() {
        // The gap between the two rows, and the empty space below the last row:
        // both are new-worklane zones for a canvas drag, neither is for a row drag.
        for cursorY in [CGFloat(102), CGFloat(400)] {
            XCTAssertEqual(
                SidebarPaneRowDragModel.target(
                    cursor: CGPoint(x: 100, y: cursorY),
                    worklaneFrames: worklaneFrames(),
                    paneBoundaries: paneBoundaries()
                ),
                SidebarPaneDropTarget.none,
                "cursorY \(cursorY) should resolve to no target"
            )
        }
    }

    func test_target_falls_back_to_the_whole_row_when_the_worklane_has_no_pane_rows() {
        let target = SidebarPaneRowDragModel.target(
            cursor: CGPoint(x: 100, y: 50),
            worklaneFrames: worklaneFrames(),
            paneBoundaries: []
        )

        XCTAssertEqual(target, .existingWorklane(WorklaneID("general")))
    }

    func test_target_ignores_boundaries_that_fall_outside_the_hovered_row() {
        // Stale boundaries from a previous layout must not drag the cursor into
        // a slot the row no longer has.
        let target = SidebarPaneRowDragModel.target(
            cursor: CGPoint(x: 100, y: 50),
            worklaneFrames: worklaneFrames(),
            paneBoundaries: [(WorklaneID("general"), [PaneInsertionBoundary(y: 900)])]
        )

        XCTAssertEqual(target, .existingWorklane(WorklaneID("general")))
    }

    // MARK: - Outcome Mapping

    func test_outcome_maps_a_boundary_target_to_the_shared_cross_worklane_move() {
        XCTAssertEqual(
            SidebarPaneRowDragModel.outcome(
                for: .existingWorklaneAtPaneIndex(WorklaneID("health"), paneIndex: 2),
                paneID: PaneID("pane-a")
            ),
            .crossWorklane(
                paneID: PaneID("pane-a"),
                worklaneID: WorklaneID("health"),
                paneIndex: 2,
                isDuplicate: false
            )
        )
    }

    func test_outcome_appends_when_the_target_is_a_whole_row() {
        XCTAssertEqual(
            SidebarPaneRowDragModel.outcome(
                for: .existingWorklane(WorklaneID("health")),
                paneID: PaneID("pane-a")
            ),
            .crossWorklane(
                paneID: PaneID("pane-a"),
                worklaneID: WorklaneID("health"),
                paneIndex: nil,
                isDuplicate: false
            )
        )
    }

    func test_outcome_is_nil_for_targets_a_row_drag_does_not_serve() {
        XCTAssertNil(
            SidebarPaneRowDragModel.outcome(for: .none, paneID: PaneID("pane-a"))
        )
        XCTAssertNil(
            SidebarPaneRowDragModel.outcome(
                for: .newWorklane(insertionIndex: 1),
                paneID: PaneID("pane-a")
            )
        )
    }

    // MARK: - No-Op Detection

    func test_isNoOpDrop_treats_both_boundaries_of_the_dragged_pane_as_its_own_slot() {
        for paneIndex in [1, 2] {
            XCTAssertTrue(
                SidebarPaneRowDragModel.isNoOpDrop(
                    target: .existingWorklaneAtPaneIndex(WorklaneID("general"), paneIndex: paneIndex),
                    sourceWorklaneID: WorklaneID("general"),
                    sourcePaneIndex: 1
                ),
                "boundary \(paneIndex) is the pane's own slot"
            )
        }

        XCTAssertFalse(
            SidebarPaneRowDragModel.isNoOpDrop(
                target: .existingWorklaneAtPaneIndex(WorklaneID("general"), paneIndex: 0),
                sourceWorklaneID: WorklaneID("general"),
                sourcePaneIndex: 1
            )
        )
    }

    func test_isNoOpDrop_is_false_for_every_slot_in_another_worklane() {
        for paneIndex in [0, 1, 2] {
            XCTAssertFalse(
                SidebarPaneRowDragModel.isNoOpDrop(
                    target: .existingWorklaneAtPaneIndex(WorklaneID("health"), paneIndex: paneIndex),
                    sourceWorklaneID: WorklaneID("general"),
                    sourcePaneIndex: 1
                )
            )
        }
    }

    func test_isNoOpDrop_treats_the_pane_s_own_row_header_as_a_no_op() {
        XCTAssertTrue(
            SidebarPaneRowDragModel.isNoOpDrop(
                target: .existingWorklane(WorklaneID("general")),
                sourceWorklaneID: WorklaneID("general"),
                sourcePaneIndex: 1
            )
        )
        XCTAssertFalse(
            SidebarPaneRowDragModel.isNoOpDrop(
                target: .existingWorklane(WorklaneID("health")),
                sourceWorklaneID: WorklaneID("general"),
                sourcePaneIndex: 1
            )
        )
    }

    // MARK: - Fixtures

    /// Two rows in the sidebar's flipped document space: "general" spans
    /// y 0...96 with three pane boundaries, "health" spans y 108...170.
    private func worklaneFrames() -> [(WorklaneID, CGRect)] {
        [
            (WorklaneID("general"), CGRect(x: 0, y: 0, width: 260, height: 96)),
            (WorklaneID("health"), CGRect(x: 0, y: 108, width: 260, height: 62)),
        ]
    }

    private func paneBoundaries() -> [(WorklaneID, [PaneInsertionBoundary])] {
        [
            (
                WorklaneID("general"),
                [
                    PaneInsertionBoundary(y: 20),
                    PaneInsertionBoundary(y: 52),
                    PaneInsertionBoundary(y: 84),
                ]
            ),
            (
                WorklaneID("health"),
                [
                    PaneInsertionBoundary(y: 120),
                    PaneInsertionBoundary(y: 160),
                ]
            ),
        ]
    }
}

@MainActor
final class SidebarPaneRowDragViewTests: AppKitTestCase {

    func test_pane_rows_start_a_pane_drag_and_worklane_rows_keep_their_own() throws {
        let sidebar = makeRenderedSidebar()

        let worklaneRow = try XCTUnwrap(
            sidebar.debugSnapshotForTesting.worklaneButtons.first as? SidebarWorklaneRowButton
        )
        let paneRow = try XCTUnwrap(worklaneRow.debugAccessForTesting.paneRowButtons.first)

        XCTAssertNotNil(paneRow.onPaneDragRequested)
        XCTAssertNotNil(worklaneRow.onWorklaneDragRequested)
    }

    func test_pane_row_index_follows_the_flat_pane_order() {
        let sidebar = makeRenderedSidebar()

        XCTAssertEqual(sidebar.paneRowIndex(of: PaneID("general-1"), in: WorklaneID("general")), 0)
        XCTAssertEqual(sidebar.paneRowIndex(of: PaneID("general-2"), in: WorklaneID("general")), 1)
        XCTAssertEqual(sidebar.paneRowIndex(of: PaneID("health-1"), in: WorklaneID("health")), 0)
        XCTAssertNil(sidebar.paneRowIndex(of: PaneID("health-1"), in: WorklaneID("general")))
    }

    func test_a_lone_pane_cannot_be_dragged() {
        let sidebar = makeRenderedSidebar(worklanes: [
            makeWorklane(id: "general", paneIDs: ["general-1"])
        ])

        XCTAssertFalse(sidebar.canDragPaneRows)
    }

    func test_two_panes_can_be_dragged() {
        XCTAssertTrue(makeRenderedSidebar().canDragPaneRows)
    }

    /// The sidebar list document is flipped while the canvas is not, so this
    /// pins the model against real rendered geometry rather than fixtures.
    func test_hit_testing_resolves_rendered_boundaries_to_their_own_pane_slots() throws {
        let sidebar = makeRenderedSidebar()
        let frames = sidebar.worklaneRowFramesForReordering()
        let boundaries = sidebar.paneInsertionBoundariesForReordering()

        let generalBoundaries = try XCTUnwrap(
            boundaries.first(where: { $0.0 == WorklaneID("general") })?.1
        )
        XCTAssertEqual(generalBoundaries.count, 3, "two pane rows produce three boundaries")

        for (index, boundary) in generalBoundaries.enumerated() {
            let rowFrame = try XCTUnwrap(frames.first(where: { $0.0 == WorklaneID("general") })?.1)
            XCTAssertEqual(
                SidebarPaneRowDragModel.target(
                    cursor: CGPoint(x: rowFrame.midX, y: boundary.y),
                    worklaneFrames: frames,
                    paneBoundaries: boundaries
                ),
                .existingWorklaneAtPaneIndex(WorklaneID("general"), paneIndex: index)
            )
        }
    }

    func test_committing_a_drop_forwards_the_outcome_to_the_host() {
        let sidebar = makeRenderedSidebar()
        var received: [PaneDragOutcome] = []
        sidebar.onPaneDragOutcome = { received.append($0) }

        let outcome = PaneDragOutcome.crossWorklane(
            paneID: PaneID("general-1"),
            worklaneID: WorklaneID("health"),
            paneIndex: 1,
            isDuplicate: false
        )
        sidebar.commitPaneRowDrop(outcome)

        XCTAssertEqual(received, [outcome])
    }

    // MARK: - Fixtures

    private func makeRenderedSidebar(worklanes: [WorklaneState]? = nil) -> SidebarView {
        let worklanes = worklanes ?? [
            makeWorklane(id: "general", paneIDs: ["general-1", "general-2"]),
            makeWorklane(id: "health", paneIDs: ["health-1", "health-2"]),
        ]
        let sidebar = SidebarView(frame: NSRect(x: 0, y: 0, width: 280, height: 600))
        sidebar.render(
            summaries: WorklaneSidebarSummaryBuilder.summaries(
                for: worklanes,
                activeWorklaneID: worklanes[0].id
            ),
            theme: ZenttyTheme.fallback(for: nil)
        )
        sidebar.layoutSubtreeIfNeeded()
        return sidebar
    }

    private func makeWorklane(id: String, paneIDs: [String]) -> WorklaneState {
        let panes = paneIDs.map { PaneState(id: PaneID($0), title: $0) }
        return WorklaneState(
            id: WorklaneID(id),
            title: id.uppercased(),
            paneStripState: PaneStripState(panes: panes, focusedPaneID: panes.first?.id)
        )
    }
}
