import AppKit

/// Drags a pane row within the sidebar: reorder inside its worklane, or move it
/// into another worklane.
///
/// Mirrors `SidebarDragCoordinator` (which drags whole worklane rows): one
/// nested event-tracking loop per drag, indicators updated on every move, one
/// store mutation on release. The dragged row is dimmed in place rather than
/// detached and floated — a pane row lives inside its worklane row's stack, and
/// lifting it out would reflow the row it is being dragged over.
@MainActor
final class SidebarPaneRowDragCoordinator {
    private static let autoScrollFrameInterval: CGFloat = 60

    private weak var sidebarView: SidebarView?
    private let hapticFeedbackPerformer: any DragReorderHapticFeedbackPerforming

    init(
        sidebarView: SidebarView,
        hapticFeedbackPerformer: any DragReorderHapticFeedbackPerforming = DragReorderHapticFeedbackPerformer()
    ) {
        self.sidebarView = sidebarView
        self.hapticFeedbackPerformer = hapticFeedbackPerformer
    }

    /// Returns false when the drag cannot start, in which case the press is
    /// treated as a click.
    func beginDrag(
        paneRow: SidebarPaneRowButton,
        sourceWorklaneID: WorklaneID,
        event: NSEvent
    ) -> Bool {
        guard let sidebarView,
              let window = sidebarView.window,
              sidebarView.canDragPaneRows
        else {
            return false
        }

        let paneID = paneRow.paneID
        let sourcePaneIndex = sidebarView.paneRowIndex(of: paneID, in: sourceWorklaneID)
        var latestTarget = SidebarPaneDropTarget.none
        var lastFeedbackTarget = SidebarPaneDropTarget.none

        paneRow.setRowDragActive(true)
        NSCursor.closedHand.push()
        defer {
            NSCursor.pop()
            paneRow.setRowDragActive(false)
            sidebarView.hideInsertionLine()
            sidebarView.setHighlightedDropTargetWorklane(nil)
        }

        updateDrag(
            windowLocation: event.locationInWindow,
            sourceWorklaneID: sourceWorklaneID,
            sourcePaneIndex: sourcePaneIndex,
            latestTarget: &latestTarget,
            lastFeedbackTarget: &lastFeedbackTarget
        )

        while let nextEvent = window.nextEvent(
            matching: [.leftMouseDragged, .leftMouseUp],
            until: .distantFuture,
            inMode: .eventTracking,
            dequeue: true
        ) {
            switch nextEvent.type {
            case .leftMouseDragged:
                updateDrag(
                    windowLocation: nextEvent.locationInWindow,
                    sourceWorklaneID: sourceWorklaneID,
                    sourcePaneIndex: sourcePaneIndex,
                    latestTarget: &latestTarget,
                    lastFeedbackTarget: &lastFeedbackTarget
                )
            case .leftMouseUp:
                commit(target: latestTarget, paneID: paneID)
                return true
            default:
                continue
            }
        }

        return true
    }

    private func commit(target: SidebarPaneDropTarget, paneID: PaneID) {
        guard let sidebarView,
              let outcome = SidebarPaneRowDragModel.outcome(for: target, paneID: paneID)
        else {
            return
        }

        sidebarView.commitPaneRowDrop(outcome)
    }

    private func updateDrag(
        windowLocation: NSPoint,
        sourceWorklaneID: WorklaneID,
        sourcePaneIndex: Int?,
        latestTarget: inout SidebarPaneDropTarget,
        lastFeedbackTarget: inout SidebarPaneDropTarget
    ) {
        guard let sidebarView else {
            return
        }

        let cursor = sidebarView.reorderPoint(fromWindowLocation: windowLocation)
        let paneBoundaries = sidebarView.paneInsertionBoundariesForReordering()
        let target = SidebarPaneRowDragModel.target(
            cursor: cursor,
            worklaneFrames: sidebarView.worklaneRowFramesForReordering(),
            paneBoundaries: paneBoundaries
        )
        let isNoOp = SidebarPaneRowDragModel.isNoOpDrop(
            target: target,
            sourceWorklaneID: sourceWorklaneID,
            sourcePaneIndex: sourcePaneIndex
        )

        latestTarget = isNoOp ? .none : target
        applyDropFeedback(target: latestTarget, sourceWorklaneID: sourceWorklaneID, paneBoundaries: paneBoundaries)

        if latestTarget != lastFeedbackTarget {
            lastFeedbackTarget = latestTarget
            if latestTarget != .none {
                hapticFeedbackPerformer.performReorderAlignmentFeedback()
            }
        }

        let visibleRect = sidebarView.visibleListRectForReordering()
        let velocity = SidebarWorklaneReorderModel.autoScrollVelocity(
            cursorY: cursor.y,
            visibleMinY: visibleRect.minY,
            visibleMaxY: visibleRect.maxY
        )
        if velocity != 0 {
            sidebarView.adjustScrollOffset(by: velocity / Self.autoScrollFrameInterval)
        }
    }

    /// The insertion line answers "where will it land", the row highlight
    /// answers "which worklane will own it". Within one worklane the highlight
    /// would only restate the row the cursor is already inside, so it is drawn
    /// for cross-worklane targets only.
    private func applyDropFeedback(
        target: SidebarPaneDropTarget,
        sourceWorklaneID: WorklaneID,
        paneBoundaries: [(WorklaneID, [PaneInsertionBoundary])]
    ) {
        guard let sidebarView else {
            return
        }

        if let lineTarget = SidebarPaneDropHitTesting.insertionLineTarget(
            for: target,
            paneBoundaries: paneBoundaries
        ) {
            sidebarView.showInsertionLine(lineTarget)
        } else {
            sidebarView.hideInsertionLine()
        }

        switch target {
        case .existingWorklane(let worklaneID), .existingWorklaneAtPaneIndex(let worklaneID, _):
            sidebarView.setHighlightedDropTargetWorklane(
                worklaneID == sourceWorklaneID ? nil : worklaneID
            )
        case .newWorklane, .none:
            sidebarView.setHighlightedDropTargetWorklane(nil)
        }
    }
}
