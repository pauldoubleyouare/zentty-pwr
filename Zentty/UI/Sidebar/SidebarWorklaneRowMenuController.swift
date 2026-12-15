import AppKit

@MainActor
final class SidebarWorklaneRowMenuController: NSObject {
    var onCloseWorklaneRequested: (() -> Void)?
    var onRenameWorklaneRequested: (() -> Void)?
    var onWorklaneColorChanged: ((WorklaneID, WorklaneColor?) -> Void)?
    var onWorklaneMoveRequested: ((WorklaneID, SidebarWorklaneMoveDirection) -> Void)?
    var onBookmarkAction: ((WorklaneID, SidebarBookmarkRowAction) -> Void)?
    var onAgentHistoryRequested: ((WorklaneID) -> Void)?
    var onToggleCollapsedRequested: ((WorklaneID) -> Void)?
    var onTogglePinRequested: ((WorklaneID) -> Void)?
    var bookmarkNameLookup: ((UUID) -> String?)?

    private var currentWorklaneID: WorklaneID?
    private(set) var activeContextPicker: WorklaneColorMenuItemView?

    func makeMenu(
        worklaneID: WorklaneID?,
        summary: WorklaneSidebarSummary?,
        moveAvailability: SidebarWorklaneMoveAvailability
    ) -> NSMenu? {
        guard let worklaneID else {
            currentWorklaneID = nil
            activeContextPicker = nil
            return nil
        }
        currentWorklaneID = worklaneID
        activeContextPicker = nil

        let originID = summary?.bookmarkOriginID
        let result = SidebarWorklaneContextMenu.makeMenu(
            context: SidebarWorklaneContextMenuContext(
                origin: .worklane,
                moveAvailability: moveAvailability,
                worklaneColor: summary?.color,
                bookmarkOriginID: originID,
                bookmarkName: originID.flatMap { bookmarkNameLookup?($0) },
                isOnlyWorklane: false,
                isWorklanePinned: onTogglePinRequested == nil ? nil : (summary?.isPinned ?? false)
            ),
            actions: SidebarWorklaneContextMenuActions(
                target: self,
                runRestoredCommandAction: nil,
                renameWorklaneAction: #selector(handleRenameWorklane),
                closeWorklaneAction: #selector(handleCloseWorklane),
                closePaneAction: nil,
                moveUpAction: #selector(handleMoveWorklaneUp),
                moveDownAction: #selector(handleMoveWorklaneDown),
                splitHorizontalAction: nil,
                splitVerticalAction: nil,
                forceSplitRightAction: nil,
                forceAddPaneRightAction: nil,
                movePaneToNewWindowAction: nil,
                bookmarkAction: #selector(handleBookmarkMenuItem(_:)),
                colorChanged: { [weak self] picked in
                    guard let self, let worklaneID = self.currentWorklaneID else { return }
                    self.onWorklaneColorChanged?(worklaneID, picked)
                },
                agentHistoryAction: onAgentHistoryRequested == nil
                    ? nil
                    : #selector(handleAgentHistory),
                togglePinAction: #selector(handleTogglePin)
            )
        )
        activeContextPicker = result.activePicker
        insertCollapseItem(into: result.menu, summary: summary)
        return result.menu
    }

    /// "Collapse Worklane" / "Expand Worklane" leads the worklane menu. Added
    /// here rather than in the shared builder so pane-row menus stay as is.
    private func insertCollapseItem(into menu: NSMenu, summary: WorklaneSidebarSummary?) {
        guard onToggleCollapsedRequested != nil,
              let summary,
              summary.displayPaneRows.isEmpty == false else {
            return
        }
        let isCollapsed = summary.showsCollapsedCard
        let item = SidebarContextMenu.item(
            title: isCollapsed ? "Expand Worklane" : "Collapse Worklane",
            action: #selector(handleToggleCollapsed),
            target: self,
            symbolName: isCollapsed ? "chevron.down" : "chevron.right"
        )
        menu.insertItem(item, at: 0)
        menu.insertItem(.separator(), at: 1)
    }

    @objc
    private func handleToggleCollapsed() {
        guard let worklaneID = currentWorklaneID else { return }
        onToggleCollapsedRequested?(worklaneID)
    }

    @objc
    private func handleTogglePin() {
        guard let worklaneID = currentWorklaneID else { return }
        onTogglePinRequested?(worklaneID)
    }

    @objc
    private func handleCloseWorklane() {
        onCloseWorklaneRequested?()
    }

    @objc
    private func handleRenameWorklane() {
        onRenameWorklaneRequested?()
    }

    @objc
    private func handleBookmarkMenuItem(_ sender: NSMenuItem) {
        guard let worklaneID = currentWorklaneID,
              let box = sender.representedObject as? SidebarBookmarkRowActionBox else {
            return
        }
        onBookmarkAction?(worklaneID, box.action)
    }

    @objc
    private func handleAgentHistory() {
        guard let worklaneID = currentWorklaneID else { return }
        onAgentHistoryRequested?(worklaneID)
    }

    @objc
    private func handleMoveWorklaneUp() {
        guard let worklaneID = currentWorklaneID else { return }
        onWorklaneMoveRequested?(worklaneID, .up)
    }

    @objc
    private func handleMoveWorklaneDown() {
        guard let worklaneID = currentWorklaneID else { return }
        onWorklaneMoveRequested?(worklaneID, .down)
    }
}
