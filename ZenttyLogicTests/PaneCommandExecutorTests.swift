import XCTest
@testable import Zentty

@MainActor
final class PaneCommandExecutorTests: XCTestCase {
    private let worklaneID = WorklaneID("worklane-main")
    private let paneA = PaneID("pane-a")
    private let paneB = PaneID("pane-b")

    // MARK: - split / grid / resize

    func test_split_settles_canvas_and_creates_pane() {
        let store = makeStore()
        let canvas = StubCanvas()
        let executor = makeExecutor(store: store, canvas: canvas)

        let newPaneID = executor.splitWithLayout(
            placement: .afterFocused,
            isHorizontal: true,
            layout: .none
        )

        XCTAssertNotNil(newPaneID)
        XCTAssertEqual(canvas.settleCount, 1)
        XCTAssertEqual(store.activeWorklane?.paneStripState.panes.count, 2)
    }

    func test_launch_in_new_worklane_settles_canvas_and_selects_new_lane() throws {
        let store = makeStore()
        let canvas = StubCanvas()
        let executor = makeExecutor(store: store, canvas: canvas)

        let launched = executor.launchInNewWorklane(
            PaneLaunchRequest(workingDirectory: "/tmp/resume", command: "claude --resume abc")
        )

        XCTAssertEqual(canvas.settleCount, 1)
        XCTAssertEqual(store.worklanes.map(\.id), [worklaneID, launched.worklaneID])
        XCTAssertEqual(store.activeWorklaneID, launched.worklaneID)
        let pane = try XCTUnwrap(store.activeWorklane?.paneStripState.panes.first)
        XCTAssertEqual(pane.id, launched.paneID)
        XCTAssertEqual(pane.sessionRequest.command, "claude --resume abc")
        XCTAssertEqual(pane.sessionRequest.workingDirectory, "/tmp/resume")
    }

    func test_launch_in_split_right_settles_canvas_and_splits_after_focused_pane() throws {
        let store = makeStore(paneCount: 2)
        let canvas = StubCanvas()
        let executor = makeExecutor(store: store, canvas: canvas)

        let launched = try XCTUnwrap(executor.launchInSplitRight(
            PaneLaunchRequest(workingDirectory: "/tmp/resume", command: "codex resume abc")
        ))

        XCTAssertEqual(canvas.settleCount, 1)
        XCTAssertEqual(launched.worklaneID, worklaneID)
        let columns = try XCTUnwrap(store.activeWorklane?.paneStripState.columns)
        XCTAssertEqual(columns.map { $0.panes.map(\.id) }, [[paneA], [launched.paneID], [paneB]])
        let pane = try XCTUnwrap(store.activeWorklane?.paneStripState.panes.first { $0.id == launched.paneID })
        XCTAssertEqual(pane.sessionRequest.command, "codex resume abc")
    }

    func test_user_add_pane_right_starts_new_pane_command_but_ipc_does_not() throws {
        let store = makeStore(newPaneCommand: "claude --dangerously-skip-permissions")
        let executor = makeExecutor(store: store)

        executor.handlePaneCommand(.addPaneRightWithoutResizing, source: .userCommand)
        let userPaneID = try XCTUnwrap(store.activeWorklane?.paneStripState.focusedPaneID)
        executor.handlePaneCommand(.addPaneRightWithoutResizing, source: .automation)
        let ipcPaneID = try XCTUnwrap(store.activeWorklane?.paneStripState.focusedPaneID)
        executor.handlePaneCommand(.splitVertically)
        let defaultPaneID = try XCTUnwrap(store.activeWorklane?.paneStripState.focusedPaneID)

        let panes = try XCTUnwrap(store.activeWorklane?.paneStripState.panes)
        func command(_ id: PaneID) -> String? {
            panes.first { $0.id == id }?.sessionRequest.command
        }
        XCTAssertEqual(command(userPaneID), "claude --dangerously-skip-permissions")
        XCTAssertNil(command(ipcPaneID))
        XCTAssertNil(command(defaultPaneID))
    }

    func test_add_pane_to_background_worklane_starts_session_now_without_moving_focus() throws {
        let store = makeStore(paneCount: 2)
        let backgroundID = store.createWorklane()
        let backgroundPaneID = try XCTUnwrap(store.activeWorklane?.paneStripState.focusedPaneID)
        store.selectWorklane(id: worklaneID)
        let canvas = StubCanvas()
        let registry = PaneRuntimeRegistry(adapterFactory: { _ in MockTerminalAdapter() })
        let executor = makeExecutor(store: store, runtimeRegistry: registry, canvas: canvas)

        let paneID = try XCTUnwrap(executor.addPane(to: backgroundID, command: "claude", focus: false))

        XCTAssertEqual(canvas.settleCount, 1)
        XCTAssertEqual(store.activeWorklaneID, worklaneID)
        XCTAssertEqual(store.activeWorklane?.focusedPaneID, paneA)
        let background = try XCTUnwrap(store.worklanes.first { $0.id == backgroundID })
        XCTAssertEqual(background.focusedPaneID, backgroundPaneID)
        XCTAssertEqual(background.paneStripState.panes.map(\.id), [backgroundPaneID, paneID])
        let runtime = try XCTUnwrap(registry.runtime(for: paneID))
        XCTAssertTrue(runtime.hasAttemptedSessionStart)
        XCTAssertEqual(runtime.snapshot.metadata.title, "shell", "the mock adapter's session started")
    }

    func test_add_pane_to_unknown_worklane_returns_nil() {
        let store = makeStore()
        let executor = makeExecutor(store: store)

        XCTAssertNil(executor.addPane(to: WorklaneID("missing"), command: nil, focus: false))
        XCTAssertEqual(store.activeWorklane?.paneStripState.panes.count, 1)
    }

    func test_split_startup_command_reconstructs_quoted_tokens() throws {
        let command = try parseSplitStartupCommand(from: [
            "down", "--golden", "--command-json", #"["codex","--model","gpt 5","it's ok",""]"#,
        ])

        XCTAssertEqual(command, "codex --model 'gpt 5' 'it'\"'\"'s ok' ''")
    }

    func test_split_startup_command_without_tokens_is_nil() throws {
        XCTAssertNil(try parseSplitStartupCommand(from: ["right"]))
        XCTAssertNil(try parseSplitStartupCommand(from: ["right", "--command-json", "[]"]))
    }

    func test_split_startup_command_missing_value_throws() {
        XCTAssertThrowsError(try parseSplitStartupCommand(from: ["right", "--command-json"])) { error in
            guard case SplitIPCError.missingValue("--command-json") = error else {
                return XCTFail("expected missing --command-json value, got \(error)")
            }
        }
    }

    func test_split_startup_command_malformed_json_throws() {
        XCTAssertThrowsError(
            try parseSplitStartupCommand(from: ["right", "--command-json", "not-json"])
        ) { error in
            guard case SplitIPCError.invalidCommandJSON = error else {
                return XCTFail("expected invalidCommandJSON, got \(error)")
            }
        }
    }

    func test_split_startup_command_newline_tokens_throw() {
        XCTAssertThrowsError(try parseSplitStartupCommand(from: [
            "right", "--command-json", #"["echo","a\nb"]"#,
        ]))
    }

    func test_apply_grid_creates_grid_panes() throws {
        let store = makeStore()
        let canvas = StubCanvas()
        let executor = makeExecutor(store: store, canvas: canvas)

        _ = try executor.applyGrid(
            sourcePaneID: paneA,
            rows: 1,
            columns: 2,
            command: nil,
            includeSource: true,
            focus: .source
        )

        XCTAssertEqual(canvas.settleCount, 1)
        XCTAssertEqual(store.activeWorklane?.paneStripState.panes.count, 2)
    }

    func test_resize_right_settles_pane_strip_presentation() {
        let store = makeStore()
        let canvas = StubCanvas()
        let executor = makeExecutor(store: store, canvas: canvas)

        executor.handlePaneCommand(.resizeRight)

        XCTAssertEqual(canvas.settleCount, 1)
    }

    // MARK: - close-confirmation gating

    func test_close_focused_pane_without_confirmation_closes_directly() throws {
        let store = makeStore(paneCount: 2)
        let configStore = makeConfigStore()
        try configStore.update { $0.confirmations.confirmBeforeClosingPane = false }
        let spy = HooksSpy()
        let executor = makeExecutor(store: store, configStore: configStore, hooks: spy.makeHooks())

        executor.handlePaneCommand(.closeFocusedPane)

        XCTAssertNil(spy.presentedReason)
        XCTAssertEqual(store.activeWorklane?.paneStripState.panes.count, 1)
    }

    func test_close_focused_pane_with_confirmation_and_reason_presents_then_closes_on_confirm() throws {
        let store = makeStore(paneCount: 2, focusedHasHistory: true)
        let configStore = makeConfigStore()
        try configStore.update { $0.confirmations.confirmBeforeClosingPane = true }
        let spy = HooksSpy()
        let executor = makeExecutor(store: store, configStore: configStore, hooks: spy.makeHooks())

        executor.handlePaneCommand(.closeFocusedPane)

        // Gated: the confirmation is presented and the pane is NOT yet closed.
        guard case .sessionHistory = spy.presentedReason else {
            return XCTFail("expected sessionHistory reason, got \(String(describing: spy.presentedReason))")
        }
        XCTAssertEqual(store.activeWorklane?.paneStripState.panes.count, 2)

        // Confirming actually closes the pane.
        try XCTUnwrap(spy.capturedOnConfirm)()
        XCTAssertEqual(store.activeWorklane?.paneStripState.panes.count, 1)
    }

    func test_close_confirmation_closes_the_pane_it_was_raised_for_even_after_focus_moves() throws {
        let store = makeStore(paneCount: 2, focusedHasHistory: true)
        let configStore = makeConfigStore()
        try configStore.update { $0.confirmations.confirmBeforeClosingPane = true }
        let spy = HooksSpy()
        let executor = makeExecutor(store: store, configStore: configStore, hooks: spy.makeHooks())

        executor.handlePaneCommand(.closeFocusedPane)
        XCTAssertEqual(spy.presentedContext?.paneName, "server")

        // Focus wanders to the other pane while the sheet is still up.
        store.focusPane(id: paneB)
        XCTAssertEqual(store.activeWorklane?.paneStripState.focusedPaneID, paneB)

        try XCTUnwrap(spy.capturedOnConfirm)()

        let remainingPaneIDs = store.activeWorklane?.paneStripState.panes.map(\.id)
        XCTAssertEqual(remainingPaneIDs, [paneB], "The pane the prompt was raised for must close, not the newly focused one")
    }

    // MARK: - Helpers

    private func makeExecutor(
        store: WorklaneStore,
        configStore: AppConfigStore? = nil,
        runtimeRegistry: PaneRuntimeRegistry? = nil,
        canvas: StubCanvas = StubCanvas(),
        hooks: PaneCommandExecutor.UIHooks? = nil
    ) -> PaneCommandExecutor {
        PaneCommandExecutor(
            worklaneStore: store,
            configStore: configStore ?? makeConfigStore(),
            runtimeRegistry: runtimeRegistry ?? PaneRuntimeRegistry(adapterFactory: { _ in MockTerminalAdapter() }),
            canvas: canvas,
            hooks: hooks ?? HooksSpy().makeHooks()
        )
    }

    private func makeConfigStore() -> AppConfigStore {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneCommandExecutorTests-\(UUID().uuidString).toml")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return AppConfigStore(fileURL: url)
    }

    private func makeStore(
        paneCount: Int = 1,
        focusedHasHistory: Bool = false,
        newPaneCommand: String? = nil
    ) -> WorklaneStore {
        let store = WorklaneStore(newPaneCommandProvider: { newPaneCommand })
        var panes = [PaneState(id: paneA, title: "server")]
        if paneCount >= 2 {
            panes.append(PaneState(id: paneB, title: "frontend"))
        }
        var auxiliary: [PaneID: PaneAuxiliaryState] = [:]
        if focusedHasHistory {
            var aux = PaneAuxiliaryState()
            aux.hasCommandHistory = true
            auxiliary[paneA] = aux
        }
        store.replaceWorklanes([
            WorklaneState(
                id: worklaneID,
                title: nil,
                paneStripState: PaneStripState(panes: panes, focusedPaneID: paneA),
                auxiliaryStateByPaneID: auxiliary
            )
        ], activeWorklaneID: worklaneID)
        return store
    }
}

@MainActor
private final class StubCanvas: PaneCanvasGeometry {
    var boundsSize: CGSize = CGSize(width: 1200, height: 800)
    var leadingVisibleInset: CGFloat = 0
    private(set) var settleCount = 0

    func settlePaneStripPresentationNow() { settleCount += 1 }
    func centerFocusedInteriorPaneOnNextRender() {}
    func clearPendingPaneStripTargetOffsetOverride() {}
    func shiftPaneStripTargetOffsetOnNextRender(by: CGFloat) {}
}

@MainActor
private final class HooksSpy {
    var presentedContext: PaneCloseConfirmationContext?
    var presentedReason: WorklaneStore.PaneCloseReason? { presentedContext?.reason }
    var capturedOnConfirm: (() -> Void)?
    var toastMessages: [String] = []
    var windowCloseCount = 0

    func makeHooks() -> PaneCommandExecutor.UIHooks {
        PaneCommandExecutor.UIHooks(
            presentClosePaneConfirmation: { [self] context, onConfirm in
                presentedContext = context
                capturedOnConfirm = onConfirm
            },
            showToast: { [self] message in toastMessages.append(message) },
            requestWindowClose: { [self] in windowCloseCount += 1 }
        )
    }
}
