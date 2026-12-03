import Foundation

/// The glyph in a pane row's leading column: what the pane's agent is doing,
/// reduced to the four states worth a glance.
enum SidebarPaneStatusMark: Equatable {
    /// Running: a blue ring. Starting is not working: a resumed session
    /// stays "starting" at its prompt until the next turn.
    case working
    /// Waiting on input, an approval or another interaction: a red dot.
    case needsYou
    /// Finished a turn Paul hasn't looked at (ready, check back) or stopped
    /// early: a green dot.
    case responded
    /// Nothing pending: a hollow grey ring.
    case idle

    init(paneRow: WorklaneSidebarPaneRow) {
        if paneRow.interactionKind != nil || paneRow.attentionState == .needsInput {
            self = .needsYou
            return
        }
        switch paneRow.attentionState {
        case .ready, .checkBack, .unresolvedStop:
            self = .responded
        case .running:
            self = .working
        case .needsInput:
            self = .needsYou
        case nil:
            self = paneRow.isWorking ? .working : .idle
        }
    }

    /// Spoken on the row so VoiceOver names the state the glyph shows.
    var accessibilityName: String {
        switch self {
        case .working: "Working"
        case .needsYou: "Needs you"
        case .responded: "Responded"
        case .idle: "Idle"
        }
    }

    /// The trailing time turns red only when the pane is waiting on Paul.
    var emphasizesTime: Bool {
        self == .needsYou
    }

    /// An unread reply: the title goes bold and takes the mark's green, and
    /// so does the time, until Paul opens the pane. Reads like an inbox.
    var isUnread: Bool {
        self == .responded
    }
}

extension SidebarWorklaneRowLayout {
    /// Status labels that say nothing beyond the leading mark. A status row
    /// carrying only one of these is dropped; anything else keeps it: task
    /// progress, a subagent badge, an agent's own status text, a program's
    /// state, "Stopped early", "Requires approval", "Needs sign-in".
    static let statusTextsRedundantWithMark: Set<String> = [
        PaneAgentState.starting.defaultStatusText,
        PaneAgentState.running.defaultStatusText,
        PaneAgentState.idle.defaultStatusText,
        PaneAgentState.needsInput.defaultStatusText,
        PaneInteractionKind.genericInput.defaultLabel,
        PaneInteractionKind.question.defaultLabel,
        PaneInteractionKind.decision.defaultLabel,
        WorklaneSidebarSummaryBuilder.agentReadyStatusText,
        PaneCheckBackReminder.statusText,
    ]

    /// The status text a pane row still shows beside its mark, or nil when
    /// the mark already says it all.
    static func paneStatusTextBesideMark(_ paneRow: WorklaneSidebarPaneRow) -> String? {
        let displayText = SidebarStatusResolver.resolveDisplayStatusText(
            statusText: paneRow.statusText,
            attentionState: paneRow.attentionState,
            interactionKind: paneRow.interactionKind,
            interactionLabel: paneRow.interactionLabel
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        let hasDetailWidgets = paneRow.taskProgress != nil || paneRow.subagents?.isEmpty == false
        guard displayText.isEmpty == false,
              hasDetailWidgets || statusTextsRedundantWithMark.contains(displayText) == false
        else {
            return nil
        }
        return displayText
    }

    /// A pane row keeps its status line for text the mark can't carry, or
    /// for the task-progress ring and subagent badge that live on it.
    static func paneStatusIsRedundantWithMark(_ paneRow: WorklaneSidebarPaneRow) -> Bool {
        paneRow.taskProgress == nil
            && paneRow.subagents?.isEmpty ?? true
            && paneStatusTextBesideMark(paneRow) == nil
    }
}

/// "now", "4m", "3h", "2d": the time since a pane's latest activity, in the
/// fewest characters that still read at a glance.
enum SidebarRelativeTimeFormatter {
    private static let secondsPerMinute: TimeInterval = 60
    private static let secondsPerHour: TimeInterval = 60 * 60
    private static let secondsPerDay: TimeInterval = 24 * 60 * 60

    /// A date in the future (clock skew, a restored snapshot) reads as "now".
    static func string(since date: Date, now: Date) -> String {
        let elapsed = now.timeIntervalSince(date)
        if elapsed < secondsPerMinute {
            return "now"
        }
        if elapsed < secondsPerHour {
            return "\(Int(elapsed / secondsPerMinute))m"
        }
        if elapsed < secondsPerDay {
            return "\(Int(elapsed / secondsPerHour))h"
        }
        return "\(Int(elapsed / secondsPerDay))d"
    }

    /// The same span in words, for VoiceOver ("4 minutes ago").
    static func accessibilityString(since date: Date, now: Date) -> String {
        let elapsed = now.timeIntervalSince(date)
        if elapsed < secondsPerMinute {
            return "just now"
        }
        let (count, unit): (Int, String)
        if elapsed < secondsPerHour {
            (count, unit) = (Int(elapsed / secondsPerMinute), "minute")
        } else if elapsed < secondsPerDay {
            (count, unit) = (Int(elapsed / secondsPerHour), "hour")
        } else {
            (count, unit) = (Int(elapsed / secondsPerDay), "day")
        }
        return "\(count) \(unit)\(count == 1 ? "" : "s") ago"
    }
}

/// One shared clock for every pane row's relative time. A tick rewrites the
/// time labels and nothing else; it runs only while the sidebar is in a
/// window.
@MainActor
final class SidebarRelativeTimeTicker {
    /// Minute-granular labels never lag by more than half a minute.
    static let interval: TimeInterval = 30
    static let tolerance: TimeInterval = 10

    private var timer: Timer?
    private let onTick: @MainActor (Date) -> Void

    init(onTick: @escaping @MainActor (Date) -> Void) {
        self.onTick = onTick
    }

    var isRunning: Bool { timer != nil }

    /// Starting ticks once immediately: labels may have aged while stopped.
    func setRunning(_ running: Bool) {
        guard running != isRunning else { return }
        guard running else {
            timer?.invalidate()
            timer = nil
            return
        }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        timer.tolerance = Self.tolerance
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    func tick(now: Date = Date()) {
        onTick(now)
    }
}
