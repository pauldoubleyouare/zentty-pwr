import Foundation

/// The pane's latest conversational activity: what the sidebar shows under
/// the pane title and what orders a worklane's pane rows (newest first).
struct PaneActivity: Equatable, Sendable {
    var text: String?
    var role: AgentActivityRole?
    var updatedAt: Date

    init(text: String? = nil, role: AgentActivityRole? = nil, updatedAt: Date) {
        self.text = text
        self.role = role
        self.updatedAt = updatedAt
    }

    /// Leads the user's own prompt in the sidebar line.
    static let userPrefix = "You: "

    /// The sidebar line: the user's prompt reads "You: …", a reply reads as is.
    var displayText: String? {
        guard let text = AgentActivityText.summaryLine(text) else { return nil }
        return role == .user ? Self.userPrefix + text : text
    }

    /// Folds one lifecycle payload into the pane's activity.
    ///
    /// A payload carrying a turn line (prompt or reply) replaces the text and
    /// bumps the time. Without one, a state change the pane was already
    /// tracking (into running, needs-input or idle) bumps only the time, so
    /// agents without turn text still sort. A first state seen after launch
    /// (no previous state) never bumps: restored sessions reattaching must
    /// not reshuffle the sidebar.
    static func next(
        after current: PaneActivity?,
        payload: AgentStatusPayload,
        previousState: PaneAgentState?,
        now: Date
    ) -> PaneActivity? {
        guard payload.signalKind == .lifecycle else { return current }
        if let text = AgentActivityText.summaryLine(payload.activityText) {
            return PaneActivity(text: text, role: payload.activityRole ?? .agent, updatedAt: now)
        }
        guard let state = payload.state, let previousState, state != previousState else {
            return current
        }
        switch state {
        case .running, .needsInput, .idle:
            var bumped = current ?? PaneActivity(updatedAt: now)
            bumped.updatedAt = now
            return bumped
        case .starting, .unresolvedStop:
            return current
        }
    }
}
