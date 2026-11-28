import Foundation

extension WorklaneStore {
    @discardableResult
    func setSidebarCollapsed(_ collapsed: Bool, on id: WorklaneID) -> Bool {
        guard let index = worklanes.firstIndex(where: { $0.id == id }) else { return false }
        guard worklanes[index].isSidebarCollapsed != collapsed else { return false }
        worklanes[index].isSidebarCollapsed = collapsed
        notify(.worklaneListChanged)
        return true
    }

    @discardableResult
    func toggleSidebarCollapsed(on id: WorklaneID) -> Bool {
        guard let worklane = worklanes.first(where: { $0.id == id }) else { return false }
        return setSidebarCollapsed(!worklane.isSidebarCollapsed, on: id)
    }

    /// Collapses or expands every worklane with a single notification.
    @discardableResult
    func setAllSidebarCollapsed(_ collapsed: Bool) -> Bool {
        var changed = false
        for index in worklanes.indices where worklanes[index].isSidebarCollapsed != collapsed {
            worklanes[index].isSidebarCollapsed = collapsed
            changed = true
        }
        if changed {
            notify(.worklaneListChanged)
        }
        return changed
    }
}
