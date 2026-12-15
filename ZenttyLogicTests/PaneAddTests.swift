import XCTest
@testable import Zentty

/// `zentty pane add`: the IPC contract and where the store puts the pane.
@MainActor
final class PaneAddTests: XCTestCase {
    private let activeWorklaneID = WorklaneID("active")
    private let jobsWorklaneID = WorklaneID("jobs")
    private let activeLeft = PaneID("active-left")
    private let activeRight = PaneID("active-right")
    private let jobsFirst = PaneID("jobs-first")
    private let jobsSecond = PaneID("jobs-second")
    private let jobsThird = PaneID("jobs-third")

    // MARK: - IPC contract

    func test_options_round_trip_through_ipc_arguments() throws {
        let options = PaneAddIPCOptions(
            command: ["claude", "--dangerously-skip-permissions", "fix it's bug"],
            focus: true,
            json: true
        )

        let arguments = try options.arguments()

        XCTAssertEqual(Array(arguments.prefix(2)), ["--focus", "--json"])
        XCTAssertEqual(arguments[2], "--command-json")
        XCTAssertEqual(try PaneAddIPCOptions.parse(arguments: arguments), options)
    }

    func test_options_without_flags_or_command_send_no_arguments() throws {
        XCTAssertEqual(try PaneAddIPCOptions().arguments(), [])
        XCTAssertEqual(try PaneAddIPCOptions.parse(arguments: []), PaneAddIPCOptions())
    }

    func test_options_reject_unknown_arguments_and_bad_command_json() {
        XCTAssertThrowsError(try PaneAddIPCOptions.parse(arguments: ["--new-only"])) { error in
            XCTAssertEqual(error as? PaneControlIPCError, .unexpectedArgument("--new-only"))
        }
        XCTAssertThrowsError(try PaneAddIPCOptions.parse(arguments: ["--command-json"])) { error in
            XCTAssertEqual(error as? PaneControlIPCError, .missingValue("--command-json"))
        }
        XCTAssertThrowsError(try PaneAddIPCOptions.parse(arguments: ["--command-json", "claude"])) { error in
            XCTAssertEqual(error as? PaneControlIPCError, .invalidValue("--command-json", "claude"))
        }
    }

    func test_command_tokens_become_the_shell_command_split_would_type() throws {
        let options = try PaneAddIPCOptions.parse(arguments: try PaneAddIPCOptions(
            command: ["claude", "--dangerously-skip-permissions", "fix it's bug"]
        ).arguments())

        XCTAssertEqual(
            try GridLaunchCommandBuilder.command(from: options.command),
            "claude --dangerously-skip-permissions 'fix it'\"'\"'s bug'"
        )
    }

    func test_result_prints_pane_id_or_json() throws {
        let result = PaneAddResult(paneID: "pn_new", worklaneID: "wl_jobs")

        XCTAssertEqual(try result.output(json: false), "pn_new\n")
        XCTAssertEqual(try result.output(json: true), #"{"paneID":"pn_new","worklaneID":"wl_jobs"}"# + "\n")
    }

    func test_subcommand_is_routed_without_focusing_and_fails_loudly() throws {
        let subcommand = try XCTUnwrap(PaneIPCSubcommand(rawValue: PaneControlIPC.addSubcommand))

        XCTAssertEqual(subcommand, .paneAdd)
        XCTAssertFalse(subcommand.focusesTarget)
        XCTAssertTrue(subcommand.requiresResolvedTarget)
    }

    // MARK: - Store

    func test_adding_to_background_worklane_keeps_selection_and_every_focus() throws {
        let store = makeStore()

        let paneID = try XCTUnwrap(store.addPane(
            toWorklane: jobsWorklaneID,
            command: "claude --dangerously-skip-permissions",
            focus: false
        ))

        XCTAssertEqual(store.activeWorklaneID, activeWorklaneID)
        XCTAssertEqual(worklane(activeWorklaneID, in: store).focusedPaneID, activeLeft)
        XCTAssertEqual(worklane(activeWorklaneID, in: store).paneStripState.panes.map(\.id), [activeLeft, activeRight])
        let jobs = worklane(jobsWorklaneID, in: store)
        XCTAssertEqual(jobs.focusedPaneID, jobsSecond)
        XCTAssertEqual(jobs.paneStripState.focusedPaneID, jobsSecond)
        XCTAssertEqual(
            jobs.paneStripState.columns.map { $0.panes.map(\.id) },
            [[jobsFirst], [jobsSecond], [paneID], [jobsThird]],
            "⌘D's spot: a new column right after the worklane's focused column"
        )
        let pane = try XCTUnwrap(jobs.pane(id: paneID))
        XCTAssertEqual(pane.sessionRequest.command, "claude --dangerously-skip-permissions")
        XCTAssertFalse(pane.sessionRequest.replaysCommandOnRestore)
        XCTAssertEqual(pane.sessionRequest.workingDirectory, "/tmp/jobs")
    }

    func test_adding_to_background_worklane_matches_add_pane_right_in_that_worklane() throws {
        let viaAdd = makeStore()
        let viaShortcut = makeStore()

        let addedID = try XCTUnwrap(viaAdd.addPane(toWorklane: jobsWorklaneID, command: nil, focus: false))
        viaShortcut.selectWorklane(id: jobsWorklaneID)
        viaShortcut.send(.addPaneRightWithoutResizing)

        let added = worklane(jobsWorklaneID, in: viaAdd)
        let shortcut = worklane(jobsWorklaneID, in: viaShortcut)
        let shortcutID = try XCTUnwrap(shortcut.paneStripState.focusedPaneID)
        XCTAssertEqual(
            added.paneStripState.columns.map { $0.panes.map { $0.id == addedID ? "new" : $0.id.rawValue } },
            shortcut.paneStripState.columns.map { $0.panes.map { $0.id == shortcutID ? "new" : $0.id.rawValue } }
        )
        XCTAssertEqual(
            added.paneStripState.columns.map(\.width),
            shortcut.paneStripState.columns.map(\.width)
        )
        let addedRequest = try XCTUnwrap(added.pane(id: addedID)).sessionRequest
        let shortcutRequest = try XCTUnwrap(shortcut.pane(id: shortcutID)).sessionRequest
        XCTAssertEqual(addedRequest.workingDirectory, shortcutRequest.workingDirectory)
        XCTAssertEqual(addedRequest.inheritFromPaneID, shortcutRequest.inheritFromPaneID)
        XCTAssertNil(addedRequest.command)
    }

    func test_adding_to_active_worklane_keeps_focus_on_the_users_pane() throws {
        let store = makeStore()

        let paneID = try XCTUnwrap(store.addPane(toWorklane: activeWorklaneID, command: "npm test", focus: false))

        XCTAssertEqual(store.activeWorklaneID, activeWorklaneID)
        let active = worklane(activeWorklaneID, in: store)
        XCTAssertEqual(active.focusedPaneID, activeLeft)
        XCTAssertEqual(active.paneStripState.columns.map { $0.panes.map(\.id) }, [[activeLeft], [paneID], [activeRight]])
    }

    func test_focus_selects_the_worklane_and_focuses_the_new_pane() throws {
        let store = makeStore()

        let paneID = try XCTUnwrap(store.addPane(toWorklane: jobsWorklaneID, command: nil, focus: true))

        XCTAssertEqual(store.activeWorklaneID, jobsWorklaneID)
        XCTAssertEqual(worklane(jobsWorklaneID, in: store).focusedPaneID, paneID)
        XCTAssertEqual(worklane(activeWorklaneID, in: store).focusedPaneID, activeLeft)
    }

    func test_adding_keeps_a_focused_float_focused() throws {
        let store = makeStore()
        let floatID = PaneID("jobs-float")
        let jobsIndex = try XCTUnwrap(store.worklanes.firstIndex { $0.id == jobsWorklaneID })
        store.worklanes[jobsIndex].floatingPanes = [
            FloatingPaneState(
                pane: PaneState(id: floatID, title: "float"),
                mode: .floating,
                floatFrame: NormalizedRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5),
                stackOrder: 0,
                origin: nil
            ),
        ]
        store.worklanes[jobsIndex].focusedFloatID = floatID

        _ = try XCTUnwrap(store.addPane(toWorklane: jobsWorklaneID, command: nil, focus: false))

        let jobs = worklane(jobsWorklaneID, in: store)
        XCTAssertEqual(jobs.focusedFloatID, floatID)
        XCTAssertEqual(jobs.paneStripState.focusedPaneID, jobsSecond)
    }

    func test_unknown_worklane_adds_nothing() {
        let store = makeStore()
        let before = store.worklanes

        XCTAssertNil(store.addPane(toWorklane: WorklaneID("missing"), command: "claude", focus: true))
        XCTAssertEqual(store.worklanes, before)
        XCTAssertEqual(store.activeWorklaneID, activeWorklaneID)
    }

    // MARK: - Helpers

    private func worklane(_ id: WorklaneID, in store: WorklaneStore) -> WorklaneState {
        store.worklanes.first { $0.id == id }!
    }

    private func makeStore() -> WorklaneStore {
        WorklaneStore(
            worklanes: [
                WorklaneState(
                    id: activeWorklaneID,
                    title: nil,
                    paneStripState: PaneStripState(
                        panes: [
                            pane(activeLeft, directory: "/tmp/active"),
                            pane(activeRight, directory: "/tmp/active"),
                        ],
                        focusedPaneID: activeLeft
                    )
                ),
                WorklaneState(
                    id: jobsWorklaneID,
                    title: "HOUSE JOBS",
                    paneStripState: PaneStripState(
                        panes: [
                            pane(jobsFirst, directory: "/tmp/jobs-first"),
                            pane(jobsSecond, directory: "/tmp/jobs"),
                            pane(jobsThird, directory: "/tmp/jobs-third"),
                        ],
                        focusedPaneID: jobsSecond
                    )
                ),
            ],
            activeWorklaneID: activeWorklaneID,
            // A configured command never reaches panes opened over IPC.
            newPaneCommandProvider: { "should-not-run" }
        )
    }

    private func pane(_ id: PaneID, directory: String) -> PaneState {
        PaneState(id: id, title: "shell", sessionRequest: TerminalSessionRequest(workingDirectory: directory), width: 420)
    }
}
