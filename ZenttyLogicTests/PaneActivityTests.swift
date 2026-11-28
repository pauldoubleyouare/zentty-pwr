import XCTest
@testable import Zentty

final class PaneActivityTests: XCTestCase {
    private let worklaneID = WorklaneID("worklane-activity")
    private let paneID = PaneID("pane-activity")
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func payload(
        state: PaneAgentState?,
        kind: AgentSignalKind = .lifecycle,
        activityText: String? = nil,
        activityRole: AgentActivityRole? = nil
    ) -> AgentStatusPayload {
        var payload = AgentStatusPayload(
            worklaneID: worklaneID, paneID: paneID, signalKind: kind, state: state,
            origin: .explicitHook, toolName: AgentTool.claudeCode.displayName, text: nil,
            sessionID: "root", artifactKind: nil, artifactLabel: nil, artifactURL: nil
        )
        payload.activityText = activityText
        payload.activityRole = activityRole
        return payload
    }

    // MARK: - Summary line

    func test_summary_line_takes_first_meaningful_line_without_markdown() {
        XCTAssertEqual(
            AgentActivityText.summaryLine("\n```swift\n## **Done**: sidebar   rows sorted\nmore"),
            "Done: sidebar rows sorted"
        )
        XCTAssertEqual(AgentActivityText.summaryLine("- `fix` the bug"), "fix the bug")
        XCTAssertNil(AgentActivityText.summaryLine("  \n\n "))
        XCTAssertNil(AgentActivityText.summaryLine(nil))
    }

    func test_summary_line_caps_length() throws {
        let line = try XCTUnwrap(AgentActivityText.summaryLine(String(repeating: "a", count: 500)))
        XCTAssertEqual(line.count, AgentActivityText.maximumLength)
        XCTAssertTrue(line.hasSuffix("…"))
    }

    // MARK: - Folding payloads

    func test_turn_text_replaces_activity_and_bumps_time() {
        let earlier = PaneActivity(text: "old", role: .agent, updatedAt: now.addingTimeInterval(-60))
        let next = PaneActivity.next(
            after: earlier,
            payload: payload(state: .running, activityText: "Fix the sidebar", activityRole: .user),
            previousState: .idle,
            now: now
        )
        XCTAssertEqual(next, PaneActivity(text: "Fix the sidebar", role: .user, updatedAt: now))
        XCTAssertEqual(next?.displayText, "You: Fix the sidebar")
    }

    func test_tracked_state_change_bumps_time_and_keeps_text() {
        let earlier = PaneActivity(text: "Shipped it", role: .agent, updatedAt: now.addingTimeInterval(-60))
        let next = PaneActivity.next(after: earlier, payload: payload(state: .needsInput), previousState: .running, now: now)
        XCTAssertEqual(next, PaneActivity(text: "Shipped it", role: .agent, updatedAt: now))
        XCTAssertEqual(next?.displayText, "Shipped it")
    }

    func test_untracked_or_unchanged_states_do_not_bump() {
        let earlier = PaneActivity(text: "x", role: .agent, updatedAt: now.addingTimeInterval(-60))
        // First state after launch (a restored session reattaching).
        XCTAssertEqual(PaneActivity.next(after: earlier, payload: payload(state: .idle), previousState: nil, now: now), earlier)
        XCTAssertEqual(PaneActivity.next(after: earlier, payload: payload(state: .running), previousState: .running, now: now), earlier)
        XCTAssertEqual(PaneActivity.next(after: earlier, payload: payload(state: .starting), previousState: .idle, now: now), earlier)
        XCTAssertEqual(
            PaneActivity.next(after: earlier, payload: payload(state: .running, kind: .shellState, activityText: "y"), previousState: .idle, now: now),
            earlier
        )
    }

    // MARK: - Transport

    func test_activity_survives_notification_round_trip_and_subagent_copy() throws {
        let value = payload(state: .idle, activityText: "Done", activityRole: .agent)
        let restored = try AgentStatusPayload(userInfo: XCTUnwrap(value.notificationUserInfo))
        XCTAssertEqual(restored, value)
        XCTAssertEqual(value.with(subagents: .empty).activityText, "Done")
        XCTAssertEqual(value.with(subagents: .empty).activityRole, .agent)
    }

    // MARK: - Claude hooks

    func test_claude_prompt_and_stop_carry_activity_lines() throws {
        let directory = try temporaryDirectory()
        let sessions = ClaudeHookSessionStore(stateURL: directory.appendingPathComponent("claude.json"))
        let subagents = AgentSubagentRegistryStore(stateURL: directory.appendingPathComponent("children.json"))
        let environment = ["ZENTTY_WORKLANE_ID": worklaneID.rawValue, "ZENTTY_PANE_ID": paneID.rawValue, "ZENTTY_CLAUDE_PID": "4321"]

        let prompt = try AgentEventBridge.claudeAdapter(
            data: Data(#"{"hook_event_name":"UserPromptSubmit","session_id":"root","prompt":"Sort panes by activity\nplease"}"#.utf8),
            environment: environment, sessionStore: sessions, subagentStore: subagents
        )
        XCTAssertEqual(prompt.first?.activityText, "Sort panes by activity")
        XCTAssertEqual(prompt.first?.activityRole, .user)

        let stop = try AgentEventBridge.claudeAdapter(
            data: Data(###"{"hook_event_name":"Stop","session_id":"root","last_assistant_message":"## Sorted\nDetails"}"###.utf8),
            environment: environment, sessionStore: sessions, subagentStore: subagents
        )
        XCTAssertEqual(stop.first?.activityText, "Sorted")
        XCTAssertEqual(stop.first?.activityRole, .agent)

        let toolUse = try AgentEventBridge.claudeAdapter(
            data: Data(#"{"hook_event_name":"PreToolUse","session_id":"root","tool_name":"Bash","tool_input":{"command":"ls"}}"#.utf8),
            environment: environment, sessionStore: sessions, subagentStore: subagents
        )
        XCTAssertTrue(toolUse.allSatisfy { $0.activityText == nil })
    }

    func test_subagent_stop_carries_no_activity() throws {
        let input = try AgentEventBridge.claudeParseInput(
            Data(#"{"hook_event_name":"Stop","session_id":"root","agent_id":"child","last_assistant_message":"child reply"}"#.utf8)
        )
        XCTAssertNil(AgentEventBridge.claudeActivity(for: input))
    }

    // MARK: - Store

    @MainActor
    func test_store_records_prompt_then_reply_on_the_pane() throws {
        let store = WorklaneStore()
        store.replaceWorklanes([WorklaneState(
            id: worklaneID, title: nil,
            paneStripState: PaneStripState(panes: [PaneState(id: paneID, title: "shell")], focusedPaneID: paneID)
        )])
        store.applyAgentStatusPayload(payload(state: .running, activityText: "Fix it", activityRole: .user))
        let afterPrompt = try XCTUnwrap(store.worklanes[0].auxiliaryStateByPaneID[paneID]?.activity)
        XCTAssertEqual(afterPrompt.displayText, "You: Fix it")

        store.applyAgentStatusPayload(payload(state: .idle, activityText: "Fixed.", activityRole: .agent))
        let afterReply = try XCTUnwrap(store.worklanes[0].auxiliaryStateByPaneID[paneID]?.activity)
        XCTAssertEqual(afterReply.displayText, "Fixed.")
        XCTAssertGreaterThanOrEqual(afterReply.updatedAt, afterPrompt.updatedAt)
    }

    // MARK: - Sidebar rows

    private func row(_ id: String, activityAt offset: TimeInterval?) -> WorklaneSidebarPaneRow {
        var row = WorklaneSidebarPaneRow(
            paneID: PaneID(id), primaryText: id, trailingText: nil, detailText: nil,
            statusText: nil, attentionState: nil, isFocused: false, isWorking: false
        )
        row.activityDate = offset.map { now.addingTimeInterval($0) }
        return row
    }

    func test_rows_sort_newest_activity_first_and_keep_strip_order_otherwise() {
        let rows = [
            row("a", activityAt: nil),
            row("b", activityAt: -300),
            row("c", activityAt: nil),
            row("d", activityAt: -10),
            row("e", activityAt: -300),
        ]
        XCTAssertEqual(
            WorklaneSidebarSummaryBuilder.sortedByLatestActivity(rows).map(\.paneID.rawValue),
            ["d", "b", "e", "a", "c"]
        )
    }

    func test_row_detail_shows_activity_instead_of_working_directory() {
        var presentation = PanePresentationState()
        presentation.cwd = "/Users/test/CodeProjects"
        var auxiliary = PaneAuxiliaryState()
        auxiliary.presentation = presentation
        let pane = PaneState(id: paneID, title: "claude", customTitle: "Black Friday Sweep")

        let withoutActivity = WorklaneSidebarSummaryBuilder.paneRow(
            for: WorklanePaneContext(pane: pane, auxiliaryState: auxiliary),
            isFocused: false
        )
        XCTAssertEqual(withoutActivity.primaryText, "Black Friday Sweep")
        XCTAssertNil(withoutActivity.detailText)
        XCTAssertNil(withoutActivity.activityDate)

        auxiliary.activity = PaneActivity(text: "Swept 42 listings", role: .agent, updatedAt: now)
        let withActivity = WorklaneSidebarSummaryBuilder.paneRow(
            for: WorklanePaneContext(pane: pane, auxiliaryState: auxiliary),
            isFocused: false
        )
        XCTAssertEqual(withActivity.detailText, "Swept 42 listings")
        XCTAssertEqual(withActivity.activityDate, now)
    }

    func test_hover_freeze_keeps_previous_row_order_and_appends_new_rows() {
        let summary = WorklaneSidebarSummary(
            worklaneID: worklaneID, badgeText: "1", primaryText: "lane",
            paneRows: [row("new", activityAt: 0), row("b", activityAt: -1), row("a", activityAt: -2)],
            isActive: false
        )
        let frozen = SidebarPaneRowOrder.applying([worklaneID: [PaneID("a"), PaneID("b")]], to: [summary])
        XCTAssertEqual(frozen.first?.paneRows.map { $0.paneID.rawValue }, ["a", "b", "new"])
        XCTAssertEqual(SidebarPaneRowOrder.applying(nil, to: [summary]), [summary])
    }

    // MARK: - Restore

    func test_recipe_round_trips_activity_and_old_recipes_decode_without_it() throws {
        var auxiliary = PaneAuxiliaryState()
        auxiliary.activity = PaneActivity(text: "Reply", role: .agent, updatedAt: now)
        let pane = PaneState(id: paneID, title: "shell")
        let worklane = WorklaneState(
            id: worklaneID, title: nil,
            paneStripState: PaneStripState(panes: [pane], focusedPaneID: paneID),
            auxiliaryStateByPaneID: [paneID: auxiliary]
        )
        let exported = WorkspaceRecipeExporter.makePane(pane, worklane: worklane)
        XCTAssertEqual(exported.activityText, "Reply")
        XCTAssertEqual(exported.activityRole, "agent")
        XCTAssertEqual(exported.activityAt, now.timeIntervalSince1970)

        let decoded = try JSONDecoder().decode(WorkspaceRecipe.Pane.self, from: JSONEncoder().encode(exported))
        XCTAssertEqual(decoded, exported)

        let legacy = try JSONDecoder().decode(
            WorkspaceRecipe.Pane.self,
            from: Data(#"{"id":"p","titleSeed":null,"workingDirectory":"/tmp"}"#.utf8)
        )
        XCTAssertNil(legacy.activityAt)
        XCTAssertNil(legacy.activityText)
    }
}
