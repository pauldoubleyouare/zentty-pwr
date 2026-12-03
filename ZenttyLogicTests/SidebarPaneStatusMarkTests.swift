import AppKit
import XCTest
@testable import Zentty

/// The pane row's leading status mark, the status text it makes redundant,
/// and the trailing relative time.
@MainActor
final class SidebarPaneStatusMarkTests: AppKitTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    // MARK: - Relative time

    func test_relative_time_reads_now_under_a_minute() {
        XCTAssertEqual(SidebarRelativeTimeFormatter.string(since: now, now: now), "now")
        XCTAssertEqual(SidebarRelativeTimeFormatter.string(since: now.addingTimeInterval(-59), now: now), "now")
    }

    func test_relative_time_steps_through_minutes_hours_and_days() {
        let cases: [(TimeInterval, String)] = [
            (60, "1m"),
            (4 * 60 + 59, "4m"),
            (59 * 60 + 59, "59m"),
            (60 * 60, "1h"),
            (3 * 60 * 60 + 1, "3h"),
            (23 * 60 * 60 + 3599, "23h"),
            (24 * 60 * 60, "1d"),
            (2 * 24 * 60 * 60 + 5, "2d"),
            (400 * 24 * 60 * 60, "400d"),
        ]
        for (elapsed, expected) in cases {
            XCTAssertEqual(
                SidebarRelativeTimeFormatter.string(since: now.addingTimeInterval(-elapsed), now: now),
                expected,
                "\(elapsed)s ago"
            )
        }
    }

    func test_relative_time_in_the_future_reads_now() {
        XCTAssertEqual(SidebarRelativeTimeFormatter.string(since: now.addingTimeInterval(3600), now: now), "now")
    }

    func test_relative_time_spoken_form_names_the_unit_and_plural() {
        let spoken = { (elapsed: TimeInterval) in
            SidebarRelativeTimeFormatter.accessibilityString(since: self.now.addingTimeInterval(-elapsed), now: self.now)
        }
        XCTAssertEqual(spoken(10), "just now")
        XCTAssertEqual(spoken(60), "1 minute ago")
        XCTAssertEqual(spoken(4 * 60), "4 minutes ago")
        XCTAssertEqual(spoken(3600), "1 hour ago")
        XCTAssertEqual(spoken(3 * 3600), "3 hours ago")
        XCTAssertEqual(spoken(86400), "1 day ago")
        XCTAssertEqual(spoken(2 * 86400), "2 days ago")
    }

    // MARK: - Status mark

    func test_mark_maps_every_attention_state() {
        XCTAssertEqual(mark(attentionState: .running), .working)
        XCTAssertEqual(mark(attentionState: .needsInput), .needsYou)
        XCTAssertEqual(mark(attentionState: .ready), .responded)
        XCTAssertEqual(mark(attentionState: .checkBack), .responded)
        XCTAssertEqual(mark(attentionState: .unresolvedStop), .responded)
        XCTAssertEqual(mark(attentionState: nil), .idle)
    }

    func test_mark_without_attention_follows_working() {
        XCTAssertEqual(mark(attentionState: nil, isWorking: true), .working)
    }

    /// A resumed Claude session reports "starting" until its first prompt,
    /// which can be days: it sits at the prompt, so it reads as idle.
    func test_starting_without_work_reads_as_idle() {
        var starting = paneRow(attentionState: nil)
        starting.isStarting = true
        XCTAssertEqual(SidebarPaneStatusMark(paneRow: starting), .idle)
    }

    func test_any_pending_interaction_needs_you_whatever_the_attention_state() {
        XCTAssertEqual(mark(attentionState: .running, interactionKind: .approval), .needsYou)
        XCTAssertEqual(mark(attentionState: nil, interactionKind: .question), .needsYou)
    }

    func test_only_needs_you_emphasizes_the_time() {
        XCTAssertTrue(SidebarPaneStatusMark.needsYou.emphasizesTime)
        XCTAssertFalse(SidebarPaneStatusMark.working.emphasizesTime)
        XCTAssertFalse(SidebarPaneStatusMark.responded.emphasizesTime)
        XCTAssertFalse(SidebarPaneStatusMark.idle.emphasizesTime)
    }

    func test_only_responded_reads_as_unread() {
        XCTAssertTrue(SidebarPaneStatusMark.responded.isUnread)
        XCTAssertFalse(SidebarPaneStatusMark.working.isUnread)
        XCTAssertFalse(SidebarPaneStatusMark.needsYou.isUnread)
        XCTAssertFalse(SidebarPaneStatusMark.idle.isUnread)
    }

    func test_unread_title_is_bold_and_read_title_is_not() {
        let row = SidebarPanePrimaryRowView()
        row.applyTitleWeight(isUnread: true)
        XCTAssertTrue(row.titleFontForTesting.fontDescriptor.symbolicTraits.contains(.bold))
        row.applyTitleWeight(isUnread: false)
        XCTAssertFalse(row.titleFontForTesting.fontDescriptor.symbolicTraits.contains(.bold))
    }

    func test_mark_names_its_state_for_voiceover() {
        XCTAssertEqual(SidebarPaneStatusMark.working.accessibilityName, "Working")
        XCTAssertEqual(SidebarPaneStatusMark.needsYou.accessibilityName, "Needs you")
        XCTAssertEqual(SidebarPaneStatusMark.responded.accessibilityName, "Responded")
        XCTAssertEqual(SidebarPaneStatusMark.idle.accessibilityName, "Idle")
    }

    // MARK: - Status text beside the mark

    func test_generic_status_text_is_dropped_because_the_mark_says_it() {
        let generic: [(String?, WorklaneAttentionState?)] = [
            ("Running", .running),
            ("Idle", nil),
            ("Starting", nil),
            ("Needs input", .needsInput),
            ("Agent ready", .ready),
            ("Check back", .checkBack),
        ]
        for (text, state) in generic {
            let row = paneRow(attentionState: state, statusText: text)
            XCTAssertNil(SidebarWorklaneRowLayout.paneStatusTextBesideMark(row), text ?? "nil")
            XCTAssertTrue(SidebarWorklaneRowLayout.paneStatusIsRedundantWithMark(row), text ?? "nil")
        }
    }

    func test_specific_status_text_stays_beside_the_mark() {
        let kept = [
            paneRow(attentionState: .needsInput, statusText: nil, interactionKind: .approval),
            paneRow(attentionState: .needsInput, statusText: nil, interactionKind: .auth),
            paneRow(attentionState: .unresolvedStop, statusText: "Stopped early"),
            paneRow(attentionState: .running, statusText: "Waiting for subagents"),
        ]
        for row in kept {
            XCTAssertNotNil(SidebarWorklaneRowLayout.paneStatusTextBesideMark(row))
            XCTAssertFalse(SidebarWorklaneRowLayout.paneStatusIsRedundantWithMark(row))
        }
    }

    func test_task_progress_keeps_the_status_line_even_with_generic_text() {
        let row = paneRow(
            attentionState: .running,
            statusText: "Running",
            taskProgress: PaneAgentTaskProgress(doneCount: 1, totalCount: 3)
        )
        XCTAssertFalse(SidebarWorklaneRowLayout.paneStatusIsRedundantWithMark(row))
    }

    // MARK: - Pane row button

    func test_pane_button_shows_time_only_with_an_activity_date() {
        let button = SidebarPaneRowButton()
        button.configureActivityTime(nil, now: now)
        XCTAssertNil(button.timeTextForTesting)

        button.configureActivityTime(now.addingTimeInterval(-4 * 60), now: now)
        XCTAssertEqual(button.timeTextForTesting, "4m")

        button.refreshRelativeTime(now: now.addingTimeInterval(3 * 3600))
        XCTAssertEqual(button.timeTextForTesting, "3h")
    }

    func test_pane_button_speaks_title_status_and_time() {
        let button = SidebarPaneRowButton()
        button.configureActivityTime(now.addingTimeInterval(-120), now: now)
        button.setAccessibilityLabel("Fix the parser, Needs you")
        button.refreshRelativeTime(now: now)

        XCTAssertEqual(button.accessibilityLabel(), "Fix the parser, Needs you, 2 minutes ago")
    }

    func test_working_ring_rotates_only_without_reduce_motion() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 40, height: 40),
            styleMask: [.borderless],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        addTeardownBlock { window.close() }
        let view = SidebarPaneStatusMarkView()
        window.contentView?.addSubview(view)

        view.configure(mark: .working, respondedColor: .white, idleColor: .gray, reducedMotion: false)
        XCTAssertTrue(view.isRotatingForTesting)

        view.configure(mark: .working, respondedColor: .white, idleColor: .gray, reducedMotion: true)
        XCTAssertFalse(view.isRotatingForTesting)

        view.configure(mark: .needsYou, respondedColor: .white, idleColor: .gray, reducedMotion: false)
        XCTAssertFalse(view.isRotatingForTesting)
    }

    func test_row_configures_each_pane_mark_and_red_time_for_needs_you() throws {
        let row = SidebarWorklaneRowButton(worklaneID: WorklaneID("w"), reducedMotionProvider: { true })
        row.frame = NSRect(x: 0, y: 0, width: 280, height: 200)
        var waiting = paneRow(id: "waiting", attentionState: .needsInput)
        waiting.activityDate = Date().addingTimeInterval(-60)
        var running = paneRow(id: "running", attentionState: .running)
        running.activityDate = Date().addingTimeInterval(-120)
        row.configure(
            with: WorklaneSidebarSummary(
                worklaneID: WorklaneID("w"),
                badgeText: "1",
                topLabel: "Zentty",
                primaryText: "shell",
                paneRows: [waiting, running],
                isActive: false,
                color: .teal
            ),
            theme: SidebarRestyleVisualReviewTests.theme(dark: true),
            animated: false
        )

        let buttons = row.debugAccessForTesting.paneRowButtons
        let byMark = Dictionary(uniqueKeysWithValues: buttons.prefix(2).map { ($0.statusMarkForTesting, $0) })
        let needsYou = try XCTUnwrap(byMark[.needsYou])
        let working = try XCTUnwrap(byMark[.working])
        XCTAssertNotNil(needsYou.timeTextForTesting)
        let needsYouTime = try XCTUnwrap(needsYou.timeColorForTesting).srgbClamped
        let workingTime = try XCTUnwrap(working.timeColorForTesting).srgbClamped
        XCTAssertGreaterThan(needsYouTime.redComponent - needsYouTime.blueComponent, 0.3)
        XCTAssertLessThan(abs(workingTime.redComponent - workingTime.blueComponent), 0.1)
        XCTAssertTrue(row.debugSnapshotForTesting.paneStatusTexts.isEmpty, "Generic status text is dropped")
        XCTAssertFalse(row.debugSnapshotForTesting.shimmerIsAnimating)
    }

    func test_user_prompt_prefix_is_colored_apart_from_the_activity() throws {
        let row = SidebarWorklaneRowButton(worklaneID: WorklaneID("w"), reducedMotionProvider: { true })
        row.frame = NSRect(x: 0, y: 0, width: 280, height: 120)
        var prompt = paneRow(id: "prompt", attentionState: nil, detailText: "You: ship it")
        prompt.detailIsUserPrompt = true
        row.configure(
            with: WorklaneSidebarSummary(
                worklaneID: WorklaneID("w"),
                badgeText: "1",
                topLabel: "Zentty",
                primaryText: "shell",
                paneRows: [prompt],
                isActive: false
            ),
            theme: SidebarRestyleVisualReviewTests.theme(dark: true),
            animated: false
        )

        let label = try XCTUnwrap(row.debugAccessForTesting.paneDetailLabels.first)
        let attributed = label.attributedStringValue
        XCTAssertEqual(attributed.string, "You: ship it")
        let prefixColor = try XCTUnwrap(attributed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
        let bodyColor = try XCTUnwrap(attributed.attribute(.foregroundColor, at: 6, effectiveRange: nil) as? NSColor)
        XCTAssertGreaterThan(prefixColor.srgbDistance(to: bodyColor), 0.02)
        XCTAssertEqual(label.lineBreakMode, .byTruncatingTail)
    }

    // MARK: - Helpers

    private func mark(
        attentionState: WorklaneAttentionState?,
        interactionKind: PaneInteractionKind? = nil,
        isWorking: Bool = false
    ) -> SidebarPaneStatusMark {
        SidebarPaneStatusMark(
            paneRow: paneRow(attentionState: attentionState, interactionKind: interactionKind, isWorking: isWorking)
        )
    }

    private func paneRow(
        id: String = "pane",
        attentionState: WorklaneAttentionState?,
        statusText: String? = nil,
        interactionKind: PaneInteractionKind? = nil,
        isWorking: Bool = false,
        detailText: String? = "Reading Package.swift",
        taskProgress: PaneAgentTaskProgress? = nil
    ) -> WorklaneSidebarPaneRow {
        WorklaneSidebarPaneRow(
            paneID: PaneID(id),
            primaryText: id,
            trailingText: nil,
            detailText: detailText,
            statusText: statusText,
            attentionState: attentionState,
            interactionKind: interactionKind,
            isFocused: false,
            isWorking: isWorking,
            taskProgress: taskProgress
        )
    }
}
