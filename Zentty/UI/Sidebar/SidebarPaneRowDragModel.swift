import CoreGraphics

/// Hit testing and outcome mapping for dragging a pane *row inside the sidebar*.
///
/// `SidebarPaneDropHitTesting` covers the other direction — a pane dragged off
/// the canvas onto the sidebar — and owns the new-worklane gap zones. A row drag
/// deliberately has none: the gap bands steal 6pt from each row edge, which is
/// exactly the space a reorder needs, and a drag that wanders outside every row
/// should be inert rather than silently create a worklane.
///
/// The sidebar list document is flipped, so nothing here assumes which end of a
/// frame is the top. It asks only which worklane row contains the cursor and
/// which of that row's pane boundaries is nearest.
enum SidebarPaneRowDragModel {

    /// Resolves the cursor to a drop target. Coordinates and frames must share
    /// one space (the sidebar's list document view).
    static func target(
        cursor: CGPoint,
        worklaneFrames: [(WorklaneID, CGRect)],
        paneBoundaries: [(WorklaneID, [PaneInsertionBoundary])]
    ) -> SidebarPaneDropTarget {
        guard let (worklaneID, rowFrame) = worklaneFrames.first(where: { $0.1.contains(cursor) }) else {
            return .none
        }

        guard let boundaries = paneBoundaries.first(where: { $0.0 == worklaneID })?.1,
              boundaries.isEmpty == false
        else {
            // A worklane row with no pane rows of its own: the whole row is one
            // target and the pane appends.
            return .existingWorklane(worklaneID)
        }

        var nearestIndex = 0
        var nearestDistance = CGFloat.infinity
        for (index, boundary) in boundaries.enumerated()
        where rowFrame.minY <= boundary.y && boundary.y <= rowFrame.maxY {
            let distance = abs(cursor.y - boundary.y)
            if distance < nearestDistance {
                nearestDistance = distance
                nearestIndex = index
            }
        }

        guard nearestDistance.isFinite else {
            return .existingWorklane(worklaneID)
        }
        return .existingWorklaneAtPaneIndex(worklaneID, paneIndex: nearestIndex)
    }

    /// The store mutation a release at `target` should perform, or nil when the
    /// release should do nothing. Both cases map onto `crossWorklane`, which the
    /// store already routes to a within-worklane reorder when the target
    /// worklane is the pane's own.
    static func outcome(for target: SidebarPaneDropTarget, paneID: PaneID) -> PaneDragOutcome? {
        switch target {
        case .existingWorklaneAtPaneIndex(let worklaneID, let paneIndex):
            return .crossWorklane(
                paneID: paneID,
                worklaneID: worklaneID,
                paneIndex: paneIndex,
                isDuplicate: false
            )
        case .existingWorklane(let worklaneID):
            return .crossWorklane(
                paneID: paneID,
                worklaneID: worklaneID,
                paneIndex: nil,
                isDuplicate: false
            )
        case .newWorklane, .none:
            return nil
        }
    }

    /// True when releasing at `target` would leave the pane exactly where it is.
    ///
    /// The store already ignores these drops; this exists so the drag does not
    /// buzz or draw an insertion line for a move that will not happen.
    /// `sourcePaneIndex` is the pane's flat index within its own worklane, so
    /// both the boundary above it and the one below it are its own slot.
    static func isNoOpDrop(
        target: SidebarPaneDropTarget,
        sourceWorklaneID: WorklaneID,
        sourcePaneIndex: Int?
    ) -> Bool {
        switch target {
        case .existingWorklaneAtPaneIndex(let worklaneID, let paneIndex):
            guard worklaneID == sourceWorklaneID, let sourcePaneIndex else { return false }
            return paneIndex == sourcePaneIndex || paneIndex == sourcePaneIndex + 1
        case .existingWorklane(let worklaneID):
            return worklaneID == sourceWorklaneID
        case .newWorklane, .none:
            return true
        }
    }
}
