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

    /// A click on a collapsed sidebar card: the card expands and the worklane
    /// opens on `landingPaneID` (the pane behind the card's red or green
    /// count), else on its last-focused pane. Expands explicitly, so it works
    /// with `collapse_inactive_worklanes` off.
    func openCollapsedWorklane(id: WorklaneID, landingPaneID: PaneID?) {
        guard worklanes.contains(where: { $0.id == id }) else { return }
        batchUpdate {
            setSidebarCollapsed(false, on: id)
            if let landingPaneID {
                selectWorklaneAndFocusPane(worklaneID: id, paneID: landingPaneID)
            } else {
                selectWorklane(id: id)
            }
        }
    }

    /// `sidebar.collapse_inactive_worklanes`: the worklane you leave collapses
    /// and the one you enter expands. Other worklanes keep whatever state they
    /// have, so a lane expanded by hand stays open until you visit and leave
    /// it. Called from `activeWorklaneID`'s observer and doesn't notify: the
    /// switch's own notification redraws the sidebar.
    func collapseSidebarOnWorklaneSwitch(from previousID: WorklaneID, to nextID: WorklaneID) {
        guard collapseInactiveWorklanesProvider() else { return }
        if let index = worklanes.firstIndex(where: { $0.id == previousID }) {
            worklanes[index].isSidebarCollapsed = true
        }
        if let index = worklanes.firstIndex(where: { $0.id == nextID }) {
            worklanes[index].isSidebarCollapsed = false
        }
    }
}
