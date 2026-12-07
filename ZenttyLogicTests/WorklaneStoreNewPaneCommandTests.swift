import XCTest
@testable import Zentty

/// `panes.new_pane_command`: panes the user opens in a worklane start the
/// configured command; panes opened over IPC/CLI and restored panes don't.
@MainActor
final class WorklaneStoreNewPaneCommandTests: XCTestCase {
    private let worklaneID = WorklaneID("main")
    private let sourcePaneID = PaneID("source")
    private let command = "claude --dangerously-skip-permissions"

    private static let userPaneCommands: [PaneCommand] = [
        .split,
        .splitHorizontally,
        .splitRightVisibly,
        .addPaneRightWithoutResizing,
        .splitAfterFocusedPane,
        .splitBeforeFocusedPane,
        .splitVertically,
        .splitVerticallyBefore,
    ]

    func test_every_user_split_and_add_pane_command_starts_the_new_pane_command() throws {
        for paneCommand in Self.userPaneCommands {
            let store = makeStore(newPaneCommand: command)

            store.send(paneCommand, source: .userCommand)

            let pane = try XCTUnwrap(newPane(in: store), "\(paneCommand)")
            XCTAssertEqual(pane.sessionRequest.command, command, "\(paneCommand)")
            XCTAssertNil(pane.sessionRequest.nativeCommand, "\(paneCommand)")
            XCTAssertFalse(pane.sessionRequest.replaysCommandOnRestore, "\(paneCommand)")
        }
    }

    func test_automation_split_commands_do_not_start_the_new_pane_command() throws {
        for paneCommand in Self.userPaneCommands {
            let store = makeStore(newPaneCommand: command)

            store.send(paneCommand)
            store.send(paneCommand, source: .automation)

            let panes = try XCTUnwrap(store.activeWorklane?.paneStripState.panes)
            XCTAssertEqual(panes.count, 3, "\(paneCommand)")
            XCTAssertTrue(panes.allSatisfy { $0.sessionRequest.command == nil }, "\(paneCommand)")
        }
    }

    func test_unset_or_blank_new_pane_command_leaves_user_panes_at_a_plain_shell() throws {
        for configured in [nil, "", "   "] as [String?] {
            let store = makeStore(newPaneCommand: configured)

            store.send(.addPaneRightWithoutResizing, source: .userCommand)

            let pane = try XCTUnwrap(newPane(in: store))
            XCTAssertNil(pane.sessionRequest.command, String(describing: configured))
        }
    }

    func test_new_pane_command_keeps_the_directory_and_inheritance_a_plain_add_pane_gets() throws {
        let plainStore = makeStore(newPaneCommand: nil)
        let commandStore = makeStore(newPaneCommand: command)

        plainStore.send(.addPaneRightWithoutResizing, source: .userCommand)
        commandStore.send(.addPaneRightWithoutResizing, source: .userCommand)

        let plain = try XCTUnwrap(newPane(in: plainStore)).sessionRequest
        let withCommand = try XCTUnwrap(newPane(in: commandStore)).sessionRequest
        XCTAssertEqual(withCommand.workingDirectory, plain.workingDirectory)
        XCTAssertEqual(withCommand.workingDirectory, "/tmp/project")
        XCTAssertEqual(withCommand.inheritFromPaneID, plain.inheritFromPaneID)
        XCTAssertEqual(withCommand.configInheritanceSourcePaneID, plain.configInheritanceSourcePaneID)
        XCTAssertEqual(withCommand.surfaceContext, plain.surfaceContext)
        XCTAssertNil(withCommand.prefillText)
    }

    func test_ipc_split_with_its_own_command_keeps_that_command() throws {
        let store = makeStore(newPaneCommand: command)

        let paneID = try XCTUnwrap(store.splitWithLayout(
            placement: .afterFocused,
            isHorizontal: true,
            layout: .none,
            availableWidth: 1200,
            leadingVisibleInset: 0,
            availableSize: CGSize(width: 1200, height: 800),
            minimumSizeByPaneID: [:],
            sessionRequest: TerminalSessionRequest(command: "npm run dev")
        ))

        let pane = try XCTUnwrap(store.activeWorklane?.paneStripState.panes.first { $0.id == paneID })
        XCTAssertEqual(pane.sessionRequest.command, "npm run dev")
    }

    func test_new_worklane_does_not_start_the_new_pane_command() throws {
        let store = makeStore(newPaneCommand: command)

        store.createWorklane()

        let pane = try XCTUnwrap(store.activeWorklane?.paneStripState.panes.first)
        XCTAssertNotEqual(store.activeWorklaneID, worklaneID)
        XCTAssertNil(pane.sessionRequest.command)
    }

    func test_reopening_a_closed_auto_started_pane_does_not_run_the_command_again() throws {
        let store = makeStore(newPaneCommand: command)
        store.send(.addPaneRightWithoutResizing, source: .userCommand)
        let paneID = try XCTUnwrap(newPane(in: store)).id

        _ = store.closePane(id: paneID)
        let restore = try XCTUnwrap(store.restoreClosedPane())

        let restored = try XCTUnwrap(
            store.activeWorklane?.paneStripState.panes.first { $0.id == restore.restoredPaneID }
        )
        XCTAssertNil(restored.sessionRequest.command)
        XCTAssertNil(restored.sessionRequest.prefillText)
    }

    func test_reopening_a_closed_auto_started_pane_resumes_its_claude_session() throws {
        let store = makeStore(newPaneCommand: command)
        store.send(.addPaneRightWithoutResizing, source: .userCommand)
        let paneID = try XCTUnwrap(newPane(in: store)).id
        let sessionID = "0c6a3a1e-9a1f-4d0e-8f43-2c1b7d5e9a10"
        let worklaneIndex = try XCTUnwrap(store.worklanes.firstIndex { $0.id == worklaneID })
        store.worklanes[worklaneIndex].auxiliaryStateByPaneID[paneID, default: PaneAuxiliaryState()].agentStatus =
            PaneAgentStatus(
                tool: .claudeCode,
                state: .running,
                text: nil,
                artifactLink: nil,
                updatedAt: Date(),
                workingDirectory: "/tmp/project",
                sessionID: sessionID
            )

        _ = store.closePane(id: paneID)
        let restore = try XCTUnwrap(store.restoreClosedPane())

        let restored = try XCTUnwrap(
            store.activeWorklane?.paneStripState.panes.first { $0.id == restore.restoredPaneID }
        )
        let prefill = try XCTUnwrap(restored.sessionRequest.prefillText)
        XCTAssertTrue(prefill.contains("claude --resume \(sessionID)"), prefill)
        XCTAssertNil(restored.sessionRequest.command)
    }

    // MARK: - Helpers

    private func newPane(in store: WorklaneStore) -> PaneState? {
        store.activeWorklane?.paneStripState.panes.first { $0.id != sourcePaneID }
    }

    private func makeStore(newPaneCommand: String?) -> WorklaneStore {
        WorklaneStore(
            worklanes: [
                WorklaneState(
                    id: worklaneID,
                    title: nil,
                    paneStripState: PaneStripState(
                        panes: [
                            PaneState(
                                id: sourcePaneID,
                                title: "shell",
                                sessionRequest: TerminalSessionRequest(workingDirectory: "/tmp/project"),
                                width: 420
                            ),
                        ],
                        focusedPaneID: sourcePaneID
                    )
                ),
            ],
            activeWorklaneID: worklaneID,
            newPaneCommandProvider: { newPaneCommand }
        )
    }
}
