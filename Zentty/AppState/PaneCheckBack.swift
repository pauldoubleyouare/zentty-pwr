import Foundation

/// A manual "Check back" mark on an idle agent pane (Mark as Unread).
///
/// The mark is consumed by a later visit, never by the visit that created it:
/// marking the focused pane only clears after focus has left it and returned.
struct PaneCheckBackReminder: Equatable, Sendable {
    static let statusText = "Check back"
    static let statusSymbolName = "checkmark.circle.fill"

    var hasLeftPane: Bool
    /// Seeded by session restore for a pane that quit with an unread reply.
    /// It outlives the resumed agent's relaunch (no agent yet, starting,
    /// idle at its prompt) and is spent only by a visit or a new turn.
    var isRestored = false

    /// The mark session restore puts on a pane that quit unread. Not yet a
    /// visit: the store arms it on every pane but the one on screen.
    static let restoredUnread = PaneCheckBackReminder(hasLeftPane: false, isRestored: true)
}

/// What the Mark as Unread command does for a pane right now.
enum PaneUnreadToggle: Equatable, Sendable {
    /// Idle agent pane without a visible ready/check-back status.
    case markUnread
    /// Pane showing "Agent ready" or "Check back".
    case markRead

    var title: String {
        switch self {
        case .markUnread:
            "Mark as Unread"
        case .markRead:
            "Mark as Read"
        }
    }

    var symbolName: String {
        switch self {
        case .markUnread:
            "envelope.badge"
        case .markRead:
            "envelope.open"
        }
    }

    static func resolve(for presentation: PanePresentationState) -> PaneUnreadToggle? {
        if presentation.isReady || presentation.isCheckBack {
            return .markRead
        }
        guard presentation.recognizedTool != nil, presentation.runtimePhase == .idle else {
            return nil
        }
        return .markUnread
    }
}

extension PanePresentationState {
    /// The green "responded" mark the sidebar draws: a reply not yet seen
    /// (ready, check back) or an early stop, with nothing waiting on Paul.
    /// Session restore persists exactly this.
    var hasUnreadReply: Bool {
        guard interactionKind == nil else {
            return false
        }
        switch WorklaneAttentionSummaryBuilder.attentionState(for: self) {
        case .ready, .checkBack, .unresolvedStop:
            return true
        case .running, .needsInput, nil:
            return false
        }
    }
}
