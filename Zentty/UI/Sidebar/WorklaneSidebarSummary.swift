import AppKit

enum WorklaneSidebarDetailEmphasis: Equatable {
    case primary
    case secondary
}

struct WorklaneSidebarDetailLine: Equatable {
    let text: String
    let emphasis: WorklaneSidebarDetailEmphasis
}

struct WorklaneSidebarServerPort: Equatable {
    let serverID: String
    let port: Int
}

/// How a floated pane is shown, for the small glyph on its sidebar row
/// (`rectangle.on.rectangle` family, UX spec §13).
enum WorklaneSidebarFloatMode: Equatable {
    case floating
    case pip
    case minimized

    init(_ mode: FloatingPaneMode) {
        switch mode {
        case .floating: self = .floating
        case .pip: self = .pip
        case .minimized: self = .minimized
        }
    }

    var symbolName: String {
        switch self {
        case .floating: "rectangle.on.rectangle"
        case .pip: "pip"
        case .minimized: "dock.rectangle"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .floating: "Floating pane"
        case .pip: "Picture in picture"
        case .minimized: "Minimized pane"
        }
    }
}

struct WorklaneSidebarPaneRow: Equatable {
    /// Set for a floated pane; nil for a tile.
    var floatMode: WorklaneSidebarFloatMode?
    /// An overlay (temporary) float: it never keeps its worklane alive, so
    /// the pane next to it still counts as the worklane's last pane.
    var isTemporaryFloat = false
    let paneID: PaneID
    let primaryText: String
    let usesCustomTitle: Bool
    let animatesLocalCodexSpinner: Bool
    let trailingText: String?
    let detailText: String?
    let statusText: String?
    let statusSymbolName: String?
    let attentionState: WorklaneAttentionState?
    let interactionKind: PaneInteractionKind?
    let interactionLabel: String?
    let interactionSymbolName: String?
    var isFocused: Bool
    let isWorking: Bool
    let taskProgress: PaneAgentTaskProgress?
    let subagents: PaneAgentSubagentSummary?
    let serverPorts: [WorklaneSidebarServerPort]
    let isRemotePane: Bool
    let remotePaneLabel: String?
    /// When the pane last had agent activity; orders the worklane's rows.
    var activityDate: Date?
    /// `detailText` is the user's own prompt, led by `PaneActivity.userPrefix`.
    var detailIsUserPrompt = false
    /// The agent is starting up; `attentionState` stays nil until it runs.
    var isStarting = false

    init(
        paneID: PaneID,
        primaryText: String,
        usesCustomTitle: Bool = false,
        animatesLocalCodexSpinner: Bool = false,
        trailingText: String?,
        detailText: String?,
        statusText: String?,
        statusSymbolName: String? = nil,
        attentionState: WorklaneAttentionState?,
        interactionKind: PaneInteractionKind? = nil,
        interactionLabel: String? = nil,
        interactionSymbolName: String? = nil,
        isFocused: Bool,
        isWorking: Bool,
        taskProgress: PaneAgentTaskProgress? = nil,
        subagents: PaneAgentSubagentSummary? = nil,
        serverPorts: [WorklaneSidebarServerPort] = [],
        isRemotePane: Bool = false,
        remotePaneLabel: String? = nil
    ) {
        self.paneID = paneID
        self.primaryText = primaryText
        self.usesCustomTitle = usesCustomTitle
        self.animatesLocalCodexSpinner = animatesLocalCodexSpinner
        self.trailingText = trailingText
        self.detailText = detailText
        self.statusText = statusText
        self.statusSymbolName = statusSymbolName
        self.attentionState = attentionState
        self.interactionKind = interactionKind
        self.interactionLabel = interactionLabel
        self.interactionSymbolName = interactionSymbolName
        self.isFocused = isFocused
        self.isWorking = isWorking
        self.taskProgress = taskProgress
        self.subagents = subagents
        self.serverPorts = serverPorts
        self.isRemotePane = isRemotePane
        self.remotePaneLabel = remotePaneLabel
    }
}

struct WorklaneSidebarSummary: Equatable {
    /// The pane rows the card lists: tiles, then floats (each a normal row).
    var displayPaneRows: [WorklaneSidebarPaneRow] { paneRows }
    let worklaneID: WorklaneID
    let badgeText: String
    let topLabel: String?
    let primaryText: String
    let primaryAnimatesLocalCodexSpinner: Bool
    let contextPrefixText: String?
    let focusedPaneLineIndex: Int
    let statusText: String?
    let statusSymbolName: String?
    let detailLines: [WorklaneSidebarDetailLine]
    var paneRows: [WorklaneSidebarPaneRow]
    let overflowText: String?
    let attentionState: WorklaneAttentionState?
    let interactionKind: PaneInteractionKind?
    let interactionLabel: String?
    let interactionSymbolName: String?
    let taskProgress: PaneAgentTaskProgress?
    let isWorking: Bool
    let isActive: Bool
    let color: WorklaneColor?
    let bookmarkOriginID: UUID?
    /// Mirrors `WorklaneState.isSidebarCollapsed`; part of the summary so the
    /// sidebar's summary diff re-renders the card when it flips.
    let isSidebarCollapsed: Bool

    var title: String { topLabel ?? "" }
    var contextText: String {
        if let paneRow = paneRows.first(where: \.isFocused) ?? paneRows.first {
            return [paneRow.trailingText, paneRow.detailText]
                .compactMap(WorklaneContextFormatter.trimmed)
                .joined(separator: " · ")
        }

        return detailLines.first?.text ?? ""
    }
    var showsGeneratedTitle: Bool { topLabel != nil }

    init(
        worklaneID: WorklaneID,
        badgeText: String,
        topLabel: String? = nil,
        primaryText: String,
        primaryAnimatesLocalCodexSpinner: Bool = false,
        contextPrefixText: String? = nil,
        focusedPaneLineIndex: Int = 0,
        statusText: String? = nil,
        statusSymbolName: String? = nil,
        detailLines: [WorklaneSidebarDetailLine] = [],
        paneRows: [WorklaneSidebarPaneRow] = [],
        overflowText: String? = nil,
        attentionState: WorklaneAttentionState? = nil,
        interactionKind: PaneInteractionKind? = nil,
        interactionLabel: String? = nil,
        interactionSymbolName: String? = nil,
        taskProgress: PaneAgentTaskProgress? = nil,
        isWorking: Bool = false,
        isActive: Bool,
        color: WorklaneColor? = nil,
        bookmarkOriginID: UUID? = nil,
        isSidebarCollapsed: Bool = false
    ) {
        self.worklaneID = worklaneID
        self.badgeText = badgeText
        self.topLabel = topLabel
        self.primaryText = primaryText
        self.primaryAnimatesLocalCodexSpinner = primaryAnimatesLocalCodexSpinner
        self.contextPrefixText = contextPrefixText
        self.focusedPaneLineIndex = focusedPaneLineIndex
        self.statusText = statusText
        self.statusSymbolName = statusSymbolName
        self.detailLines = detailLines
        self.paneRows = paneRows
        self.overflowText = overflowText
        self.attentionState = attentionState
        self.interactionKind = interactionKind
        self.interactionLabel = interactionLabel
        self.interactionSymbolName = interactionSymbolName
        self.taskProgress = taskProgress
        self.isWorking = isWorking
        self.isActive = isActive
        self.color = color
        self.bookmarkOriginID = bookmarkOriginID
        self.isSidebarCollapsed = isSidebarCollapsed
    }
}

// MARK: - Collapsed card

extension WorklaneSidebarSummary {
    /// Attention states that mean "go look at this pane": waiting on input
    /// or approval, stopped early, or an agent reply not yet seen (ready /
    /// check back). Same set the attention notifications fire for. The
    /// focused pane's ready state is already cleared upstream, so a reply
    /// Paul is looking at never counts.
    private static let needsYouAttentionStates: Set<WorklaneAttentionState> = [
        .needsInput, .unresolvedStop, .ready, .checkBack,
    ]

    static func paneNeedsYou(_ row: WorklaneSidebarPaneRow) -> Bool {
        if row.interactionKind != nil {
            return true
        }
        guard let attentionState = row.attentionState else {
            return false
        }
        return needsYouAttentionStates.contains(attentionState)
    }

    /// True when the card renders as header + one summary line. A worklane
    /// with no pane rows keeps its normal layout.
    var showsCollapsedCard: Bool {
        isSidebarCollapsed && !displayPaneRows.isEmpty
    }

    var needsYouPaneCount: Int {
        displayPaneRows.filter(Self.paneNeedsYou).count
    }

    /// Working panes that don't also need Paul, so no pane counts twice.
    var workingPaneCount: Int {
        displayPaneRows.filter { $0.isWorking && !Self.paneNeedsYou($0) }.count
    }

    /// Red header pill count: only on a collapsed card, only when nonzero.
    var collapsedAttentionBadgeCount: Int? {
        guard showsCollapsedCard else { return nil }
        let count = needsYouPaneCount
        return count > 0 ? count : nil
    }

    /// The header title on a collapsed card. Untitled worklanes fall back to
    /// their primary text so the card never collapses to an empty header.
    var collapsedHeaderText: String {
        WorklaneContextFormatter.trimmed(topLabel) ?? primaryText
    }

    /// "4 panes · 1 working · 2 need you". Zero parts are omitted; the pane
    /// count always shows.
    var collapsedSummaryText: String {
        let paneCount = displayPaneRows.count
        var parts = ["\(paneCount) \(paneCount == 1 ? "pane" : "panes")"]
        let working = workingPaneCount
        if working > 0 {
            parts.append("\(working) working")
        }
        let needsYou = needsYouPaneCount
        if needsYou > 0 {
            parts.append("\(needsYou) \(needsYou == 1 ? "needs" : "need") you")
        }
        return parts.joined(separator: " · ")
    }
}
