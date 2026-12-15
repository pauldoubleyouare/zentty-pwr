import Foundation
import os

private let worklaneReorderLogger = Logger(subsystem: "be.zenjoy.zentty", category: "WorklaneReorder")

extension WorklaneState {
    /// The newest activity among the worklane's panes, strip and floats: the
    /// signal its pane rows sort by (a prompt, a reply, an agent state
    /// change). Focusing or clicking a pane never sets it.
    var latestActivityDate: Date? {
        allPanes
            .compactMap { auxiliaryStateByPaneID[$0.id]?.activity?.updatedAt }
            .max()
    }
}

extension WorklaneStore {
    @discardableResult
    func moveWorklane(id: WorklaneID, toIndex: Int) -> Bool {
        guard let fromIndex = worklanes.firstIndex(where: { $0.id == id }) else {
            worklaneReorderLogger.warning("Ignoring worklane move for unknown id \(id.rawValue, privacy: .public)")
            return false
        }

        guard toIndex >= 0, toIndex < worklanes.count else {
            worklaneReorderLogger.warning(
                "Ignoring worklane move for id \(id.rawValue, privacy: .public) to invalid index \(toIndex, privacy: .public)"
            )
            return false
        }

        // Pinned lanes move among pinned lanes, the rest below them; with the
        // activity sort on, an unpinned lane's slot is the sort's.
        let range = Self.worklaneMoveRange(
            isPinned: worklanes.map(\.isPinned),
            index: fromIndex,
            sortsByActivity: sortWorklanesByActivityProvider()
        )
        let targetIndex = min(max(toIndex, range.lowerBound), range.upperBound)
        guard fromIndex != targetIndex else {
            return false
        }

        let moved = worklanes.remove(at: fromIndex)
        worklanes.insert(moved, at: targetIndex)
        notify(.worklaneListChanged)
        return true
    }

    @discardableResult
    func reorderWorklanes(to newOrder: [WorklaneID]) -> Bool {
        let currentOrder = worklanes.map(\.id)
        guard newOrder != currentOrder else {
            return false
        }

        guard newOrder.count == currentOrder.count,
              Set(newOrder) == Set(currentOrder),
              Set(newOrder).count == newOrder.count else {
            worklaneReorderLogger.warning("Ignoring invalid worklane reorder permutation")
            return false
        }

        let worklanesByID = Dictionary(uniqueKeysWithValues: worklanes.map { ($0.id, $0) })
        worklanes = newOrder.compactMap { worklanesByID[$0] }
        notify(.worklaneListChanged)
        return true
    }

    // MARK: - Pin to top and sort by activity

    @discardableResult
    func setPinned(_ pinned: Bool, on id: WorklaneID) -> Bool {
        guard let index = worklanes.firstIndex(where: { $0.id == id }),
              worklanes[index].isPinned != pinned else {
            return false
        }
        worklanes[index].isPinned = pinned
        // An explicit pin lands now, even under the pointer. Reconcile
        // notifies when it moves the lane; otherwise notify here for the glyph.
        if !reconcileWorklaneOrder() {
            notify(.worklaneListChanged)
        }
        return true
    }

    @discardableResult
    func togglePinned(on id: WorklaneID) -> Bool {
        guard let worklane = worklanes.first(where: { $0.id == id }) else { return false }
        return setPinned(!worklane.isPinned, on: id)
    }

    /// The slots `id` may move to: a pinned lane within the pinned group, an
    /// unpinned one below it, and with the activity sort on, an unpinned lane
    /// only its own slot (the sort owns it).
    func worklaneMoveRange(for id: WorklaneID) -> ClosedRange<Int>? {
        guard let index = worklanes.firstIndex(where: { $0.id == id }) else { return nil }
        return Self.worklaneMoveRange(
            isPinned: worklanes.map(\.isPinned),
            index: index,
            sortsByActivity: sortWorklanesByActivityProvider()
        )
    }

    static func worklaneMoveRange(isPinned: [Bool], index: Int, sortsByActivity: Bool) -> ClosedRange<Int> {
        guard isPinned.indices.contains(index) else { return index...index }
        let pinnedCount = isPinned.filter { $0 }.count
        if isPinned[index] {
            return 0...max(pinnedCount - 1, 0)
        }
        if sortsByActivity {
            return index...index
        }
        return min(pinnedCount, isPinned.count - 1)...(isPinned.count - 1)
    }

    /// Sidebar order: pinned lanes first, in their current relative order,
    /// then the rest. With `sortsByActivity` the rest go newest activity
    /// first (`latestActivityDate`); lanes without activity follow in their
    /// current order, and ties keep their current order.
    static func sidebarOrder(of worklanes: [WorklaneState], sortsByActivity: Bool) -> [WorklaneID] {
        let pinned = worklanes.filter(\.isPinned).map(\.id)
        let unpinned = worklanes.filter { !$0.isPinned }
        guard sortsByActivity else {
            return pinned + unpinned.map(\.id)
        }
        struct Entry {
            let offset: Int
            let id: WorklaneID
            let date: Date
        }
        let entries: [Entry] = unpinned.enumerated().map { offset, worklane in
            Entry(offset: offset, id: worklane.id, date: worklane.latestActivityDate ?? .distantPast)
        }
        let sorted = entries.sorted { lhs, rhs in
            if lhs.date != rhs.date {
                return lhs.date > rhs.date
            }
            return lhs.offset < rhs.offset
        }
        return pinned + sorted.map(\.id)
    }

    static func mayChangeWorklaneOrder(_ change: WorklaneChange) -> Bool {
        switch change {
        case .auxiliaryStateUpdated, .paneStructure, .floats, .worklaneListChanged:
            true
        default:
            false
        }
    }

    /// Puts `worklanes` in sidebar order, so the sidebar, ⌘1–9, next and
    /// previous worklane, the palette and the CLI all read one order. While
    /// the order is held (`worklaneOrderHoldProvider`) only pins apply; the
    /// activity sort waits for the release, which calls this again.
    @discardableResult
    func reconcileWorklaneOrder() -> Bool {
        let isHeld = worklaneOrderHoldProvider?() ?? false
        let order = Self.sidebarOrder(
            of: worklanes,
            sortsByActivity: sortWorklanesByActivityProvider() && !isHeld
        )
        guard order != worklanes.map(\.id) else {
            return false
        }
        let worklanesByID = Dictionary(uniqueKeysWithValues: worklanes.map { ($0.id, $0) })
        worklanes = order.compactMap { worklanesByID[$0] }
        notify(.worklaneListChanged)
        return true
    }

    /// Queues one reorder for after the change being delivered. Nothing to do
    /// while the sort is off and nothing is pinned.
    func scheduleWorklaneOrderReconcile() {
        guard pendingWorklaneOrderReconcile == nil,
              sortWorklanesByActivityProvider() || worklanes.contains(where: \.isPinned) else {
            return
        }
        pendingWorklaneOrderReconcile = Task { @MainActor [weak self] in
            guard let self else { return }
            self.pendingWorklaneOrderReconcile = nil
            self.reconcileWorklaneOrder()
        }
    }
}
