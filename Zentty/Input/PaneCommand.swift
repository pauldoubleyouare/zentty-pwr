import CoreGraphics

enum PaneHorizontalArrangement: Int, CaseIterable, Equatable, Sendable {
    case fullWidth = 1
    case halfWidth = 2
    case thirds = 3
    case quarters = 4

    var visibleColumnCount: Int { rawValue }
}

enum PaneVerticalArrangement: Int, CaseIterable, Equatable, Sendable {
    case fullHeight = 1
    case twoPerColumn = 2
    case threePerColumn = 3
    case fourPerColumn = 4

    var panesPerColumn: Int { rawValue }
}

enum GoldenRatioPreset: Equatable, Sendable {
    case focusWide
    case focusNarrow
    case focusTall
    case focusShort
}

enum SplitLayoutAction: Equatable, Sendable {
    case none
    case equal
    case golden
    case ratio(CGFloat)
}

enum PaneCommand: Equatable, Sendable {
    case duplicateFocusedPane
    case forkAgentConversation
    case split
    case splitHorizontally
    case splitRightVisibly
    case addPaneRightWithoutResizing
    case splitVertically
    case splitVerticallyBefore
    case splitAfterFocusedPane
    case splitBeforeFocusedPane
    case closeFocusedPane
    case restoreClosedPane
    case focusPreviousPaneBySidebarOrder
    case focusNextPaneBySidebarOrder
    case focusLeft
    case focusRight
    case focusUp
    case focusDown
    case focusFirst
    case focusLast
    case focusFirstColumn
    case focusLastColumn
    case resizeLeft
    case resizeRight
    case resizeUp
    case resizeDown
    case arrangeHorizontally(PaneHorizontalArrangement)
    case arrangeVertically(PaneVerticalArrangement)
    case arrangeGoldenRatio(GoldenRatioPreset)
    case resetLayout
    case moveLeft
    case moveRight
    case moveUp
    case moveDown
}

/// Who sent a `PaneCommand`. A pane the user opens with a split or add-pane
/// command starts `panes.new_pane_command`; one a script or the CLI opens
/// over IPC does not.
enum PaneCommandSource: Equatable, Sendable {
    /// Keyboard shortcut, menu, command palette, sidebar or pane context menu.
    case userCommand
    /// IPC and CLI (`zentty split`), and anything else not typed by the user.
    case automation
}
