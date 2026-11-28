import XCTest
@testable import Zentty

final class SessionRestoreStoreTests: XCTestCase {
    private var directoryURL: URL!
    private var store: SessionRestoreStore!

    override func setUpWithError() throws {
        directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZenttyTests.SessionRestore.\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        store = SessionRestoreStore(
            snapshotURL: directoryURL.appendingPathComponent("restore-snapshot.json"),
            lifecycleURL: directoryURL.appendingPathComponent("restore-lifecycle.json")
        )
    }

    override func tearDownWithError() throws {
        if let directoryURL {
            try? FileManager.default.removeItem(at: directoryURL)
        }
        store = nil
        directoryURL = nil
    }

    func test_prepare_for_launch_returns_clean_restore_when_snapshot_exists_and_restore_is_enabled() throws {
        try store.saveSnapshot(
            SessionRestoreEnvelope(
                workspace: WorkspaceRecipe(
                    windows: [
                        WorkspaceRecipe.Window(
                            id: "window-main",
                            worklanes: [],
                            activeWorklaneID: nil
                        )
                    ]
                )
            )
        )
        try store.markLaunchStarted()
        try store.markCleanExit()

        let relaunchedStore = SessionRestoreStore(
            snapshotURL: directoryURL.appendingPathComponent("restore-snapshot.json"),
            lifecycleURL: directoryURL.appendingPathComponent("restore-lifecycle.json")
        )

        let decision = try relaunchedStore.prepareForLaunch(restorePreferenceEnabled: true)

        XCTAssertEqual(decision?.reason, .normalRestore)
        XCTAssertEqual(decision?.envelope.workspace.windows.map(\.id), ["window-main"])
    }

    func test_prepare_for_launch_returns_crash_recovery_even_when_restore_preference_is_disabled() throws {
        try store.saveSnapshot(
            SessionRestoreEnvelope(
                workspace: WorkspaceRecipe(
                    windows: [
                        WorkspaceRecipe.Window(
                            id: "window-main",
                            worklanes: [],
                            activeWorklaneID: nil
                        )
                    ]
                )
            )
        )
        try store.markLaunchStarted()

        let relaunchedStore = SessionRestoreStore(
            snapshotURL: directoryURL.appendingPathComponent("restore-snapshot.json"),
            lifecycleURL: directoryURL.appendingPathComponent("restore-lifecycle.json")
        )

        let decision = try relaunchedStore.prepareForLaunch(restorePreferenceEnabled: false)

        XCTAssertEqual(decision?.reason, .crashRecovery)
        XCTAssertEqual(decision?.envelope.workspace.windows.first?.id, "window-main")
    }

    func test_delete_snapshot_removes_snapshot_file() throws {
        try store.saveSnapshot(
            SessionRestoreEnvelope(
                workspace: WorkspaceRecipe(
                    windows: [
                        WorkspaceRecipe.Window(
                            id: "window-main",
                            worklanes: [],
                            activeWorklaneID: nil
                        )
                    ]
                )
            )
        )

        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: directoryURL.appendingPathComponent("restore-snapshot.json").path
            )
        )

        try store.deleteSnapshot()

        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: directoryURL.appendingPathComponent("restore-snapshot.json").path
            )
        )
    }

    func test_snapshot_persistence_drops_stale_async_generation_after_newer_sync_write() throws {
        let persistence = SessionRestoreSnapshotPersistence(store: store)
        let staleEnvelope = envelope(windowID: "window-stale")
        let currentEnvelope = envelope(windowID: "window-current")

        persistence.persistSynchronously(.saveSnapshot(currentEnvelope), generation: 2)
        persistence.persistAsync(.saveSnapshot(staleEnvelope), generation: 1)
        persistence.waitForPendingOperationsForTesting()

        let decision = try XCTUnwrap(store.prepareForLaunch(restorePreferenceEnabled: true))
        XCTAssertEqual(decision.envelope.workspace.windows.map(\.id), ["window-current"])
    }

    func test_snapshot_persistence_serializes_clean_exit_after_pending_live_write() throws {
        let persistence = SessionRestoreSnapshotPersistence(store: store)

        persistence.persistAsync(.saveSnapshot(envelope(windowID: "window-live")), generation: 1)
        persistence.persistSynchronously(.saveSnapshot(envelope(windowID: "window-clean-exit")), generation: 2)

        let decision = try XCTUnwrap(store.prepareForLaunch(restorePreferenceEnabled: true))
        XCTAssertEqual(decision.envelope.workspace.windows.map(\.id), ["window-clean-exit"])
    }

    func test_compact_snapshot_encoder_remains_compatible_with_pretty_printed_snapshots() throws {
        let prettyEncoder = JSONEncoder()
        prettyEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let snapshotURL = directoryURL.appendingPathComponent("restore-snapshot.json")
        let data = try prettyEncoder.encode(envelope(windowID: "window-pretty"))
        try data.write(to: snapshotURL)

        let decision = try XCTUnwrap(store.prepareForLaunch(restorePreferenceEnabled: true))

        XCTAssertEqual(decision.envelope.workspace.windows.map(\.id), ["window-pretty"])
    }

    func test_save_snapshot_round_trips_restore_drafts() throws {
        let envelope = SessionRestoreEnvelope(
            workspace: WorkspaceRecipe(
                windows: [
                    WorkspaceRecipe.Window(
                        id: "window-main",
                        worklanes: [],
                        activeWorklaneID: nil
                    )
                ]
            ),
            restoreDraftWindows: [
                SessionRestoreDraftWindow(
                    windowID: "window-main",
                    paneDrafts: [
                        PaneRestoreDraft(
                            paneID: "pane-agent",
                            kind: .agentResume,
                            toolName: "Codex",
                            sessionID: "session-codex",
                            workingDirectory: "/tmp/project",
                            trackedPID: 4242
                        )
                    ]
                )
            ]
        )

        try store.saveSnapshot(envelope)
        try store.markLaunchStarted()
        try store.markCleanExit()

        let relaunchedStore = SessionRestoreStore(
            snapshotURL: directoryURL.appendingPathComponent("restore-snapshot.json"),
            lifecycleURL: directoryURL.appendingPathComponent("restore-lifecycle.json")
        )
        let decision = try XCTUnwrap(
            relaunchedStore.prepareForLaunch(restorePreferenceEnabled: true)
        )

        XCTAssertEqual(decision.envelope.restoreDraftWindows, envelope.restoreDraftWindows)
    }

    func test_exporter_creates_cursor_restore_draft_for_live_session() throws {
        let paneID = PaneID("pane-cursor")
        let worklaneID = WorklaneID("worklane-main")
        let sessionID = "237d8c32-2a27-4850-8da8-3a110f13682c"
        let livePID: Int32 = 4242

        var worklane = WorklaneState(
            id: worklaneID,
            title: nil,
            paneStripState: PaneStripState(
                columns: [
                    PaneColumnState(
                        id: PaneColumnID("column-main"),
                        panes: [
                            PaneState(
                                id: paneID,
                                title: "Cursor",
                                sessionRequest: TerminalSessionRequest(workingDirectory: "/tmp/project")
                            ),
                        ],
                        width: 640,
                        focusedPaneID: paneID
                    ),
                ],
                focusedColumnID: PaneColumnID("column-main")
            )
        )
        worklane.auxiliaryStateByPaneID[paneID, default: PaneAuxiliaryState()].agentStatus = PaneAgentStatus(
            tool: .cursor,
            state: .running,
            text: nil,
            artifactLink: nil,
            updatedAt: Date(),
            source: .explicit,
            origin: .explicitHook,
            confidence: .explicit,
            trackedPID: livePID,
            hasObservedRunning: true,
            sessionID: sessionID
        )

        let windowDrafts = try XCTUnwrap(
            SessionRestoreDraftExporter.makeWindowDrafts(
                windowID: WindowID("window-main"),
                worklanes: [worklane],
                isProcessAlive: { $0 == livePID }
            )
        )

        XCTAssertEqual(
            windowDrafts.paneDrafts,
            [
                PaneRestoreDraft(
                    paneID: paneID.rawValue,
                    kind: .agentResume,
                    toolName: "Cursor",
                    sessionID: sessionID,
                    workingDirectory: "/tmp/project",
                    trackedPID: livePID
                ),
            ]
        )
    }

    private func envelope(windowID: String) -> SessionRestoreEnvelope {
        SessionRestoreEnvelope(
            workspace: WorkspaceRecipe(
                windows: [
                    WorkspaceRecipe.Window(
                        id: windowID,
                        worklanes: [],
                        activeWorklaneID: nil
                    ),
                ]
            )
        )
    }

    func test_clean_exit_save_preserves_existing_restore_drafts_for_matching_panes() throws {
        let workspace = WorkspaceRecipe(
            windows: [
                WorkspaceRecipe.Window(
                    id: "window-main",
                    worklanes: [
                        WorkspaceRecipe.Worklane(
                            id: "main",
                            title: nil,
                            nextPaneNumber: 2,
                            focusedColumnID: "column-main",
                            columns: [
                                WorkspaceRecipe.Column(
                                    id: "column-main",
                                    width: 640,
                                    focusedPaneID: "pane-agent",
                                    lastFocusedPaneID: "pane-agent",
                                    paneHeights: [480],
                                    panes: [
                                        WorkspaceRecipe.Pane(
                                            id: "pane-agent",
                                            titleSeed: "Codex",
                                            workingDirectory: "/tmp/project"
                                        )
                                    ]
                                )
                            ]
                        )
                    ],
                    activeWorklaneID: "main"
                )
            ]
        )
        let liveEnvelope = SessionRestoreEnvelope(
            reason: .liveSnapshot,
            workspace: workspace,
            restoreDraftWindows: [
                SessionRestoreDraftWindow(
                    windowID: "window-main",
                    paneDrafts: [
                        PaneRestoreDraft(
                            paneID: "pane-agent",
                            kind: .agentResume,
                            toolName: "Codex",
                            sessionID: "session-codex",
                            workingDirectory: "/tmp/project",
                            trackedPID: 4242
                        )
                    ]
                )
            ]
        )
        let cleanExitEnvelope = SessionRestoreEnvelope(
            reason: .cleanExit,
            workspace: workspace,
            restoreDraftWindows: []
        )

        try store.saveSnapshot(liveEnvelope)
        try store.saveSnapshot(cleanExitEnvelope)
        try store.markLaunchStarted()
        try store.markCleanExit()

        let relaunchedStore = SessionRestoreStore(
            snapshotURL: directoryURL.appendingPathComponent("restore-snapshot.json"),
            lifecycleURL: directoryURL.appendingPathComponent("restore-lifecycle.json")
        )
        let decision = try XCTUnwrap(
            relaunchedStore.prepareForLaunch(restorePreferenceEnabled: true)
        )

        XCTAssertEqual(decision.envelope.reason, .cleanExit)
        XCTAssertEqual(decision.envelope.restoreDraftWindows, liveEnvelope.restoreDraftWindows)
    }

    func test_draft_exporter_allows_agy_continue_restore_from_working_directory_without_session_id() throws {
        let paneID = PaneID("pane-agy")
        let pane = PaneState(
            id: paneID,
            title: "Antigravity",
            sessionRequest: TerminalSessionRequest(workingDirectory: "/tmp/project")
        )
        let status = PaneAgentStatus(
            tool: .agy,
            state: .running,
            text: nil,
            artifactLink: nil,
            updatedAt: Date(),
            trackedPID: 4242,
            workingDirectory: "/tmp/project",
            sessionID: nil
        )
        let worklane = WorklaneState(
            id: WorklaneID("worklane-main"),
            title: nil,
            paneStripState: PaneStripState(
                columns: [
                    PaneColumnState(
                        id: PaneColumnID("column-main"),
                        panes: [pane],
                        width: 800,
                        focusedPaneID: paneID
                    )
                ],
                focusedColumnID: PaneColumnID("column-main")
            ),
            auxiliaryStateByPaneID: [
                paneID: PaneAuxiliaryState(agentStatus: status)
            ]
        )

        let draftWindow = try XCTUnwrap(
            SessionRestoreDraftExporter.makeWindowDrafts(
                windowID: WindowID("window-main"),
                worklanes: [worklane],
                isProcessAlive: { $0 == 4242 }
            )
        )
        let draft = try XCTUnwrap(draftWindow.paneDrafts.first)

        XCTAssertEqual(draft.toolName, "Antigravity")
        XCTAssertEqual(draft.sessionID, "")
        XCTAssertEqual(draft.workingDirectory, "/tmp/project")
        XCTAssertEqual(AgentResumeCommandBuilder.command(for: draft), "agy --continue")
    }

    func test_clean_exit_save_replaces_undecodable_previous_snapshot() throws {
        try Data("{not json".utf8).write(to: store.snapshotURL)

        try store.saveSnapshot(
            SessionRestoreEnvelope(
                reason: .cleanExit,
                workspace: WorkspaceRecipe(
                    windows: [
                        WorkspaceRecipe.Window(id: "window-main", worklanes: [], activeWorklaneID: nil)
                    ]
                )
            )
        )

        let decision = try store.prepareForLaunch(restorePreferenceEnabled: true)
        XCTAssertEqual(decision?.envelope.reason, .cleanExit)
        XCTAssertEqual(decision?.envelope.workspace.windows.map(\.id), ["window-main"])
    }

    func test_prepare_for_launch_restores_snapshot_when_lifecycle_is_unreadable() throws {
        let snapshotURL = directoryURL.appendingPathComponent("restore-snapshot.json")
        let lifecycleURL = directoryURL.appendingPathComponent("restore-lifecycle.json")
        let store = SessionRestoreStore(snapshotURL: snapshotURL, lifecycleURL: lifecycleURL)
        try store.saveSnapshot(
            SessionRestoreEnvelope(
                reason: .cleanExit,
                workspace: WorkspaceRecipe(
                    windows: [
                        WorkspaceRecipe.Window(id: "window-main", worklanes: [], activeWorklaneID: nil)
                    ]
                )
            )
        )
        try Data("not valid json".utf8).write(to: lifecycleURL, options: .atomic)

        let decision = try store.prepareForLaunch(restorePreferenceEnabled: true)

        XCTAssertEqual(decision?.reason, .normalRestore)
        XCTAssertEqual(decision?.envelope.workspace.windows.map(\.id), ["window-main"])
    }

    func test_prepare_for_launch_throws_when_snapshot_is_corrupt() throws {
        let snapshotURL = directoryURL.appendingPathComponent("restore-snapshot.json")
        try Data("not valid json".utf8).write(to: snapshotURL, options: .atomic)

        let relaunchedStore = SessionRestoreStore(
            snapshotURL: snapshotURL,
            lifecycleURL: directoryURL.appendingPathComponent("restore-lifecycle.json")
        )

        XCTAssertThrowsError(
            try relaunchedStore.prepareForLaunch(restorePreferenceEnabled: true)
        ) { error in
            XCTAssertTrue(error is DecodingError)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: snapshotURL.path))
    }

    func test_meaningfulness_classifier_rejects_trivial_default_workspace() {
        let recipe = makeDefaultWorkspaceRecipe(title: nil, schemaVersion: nil)

        XCTAssertFalse(
            WorkspaceRecipeMeaningfulness.isMeaningful(
                recipe,
                defaultWorkingDirectory: "/Users/peter"
            )
        )
    }

    func test_meaningfulness_classifier_treats_custom_pane_title_as_meaningful() {
        var recipe = makeDefaultWorkspaceRecipe(
            title: nil,
            schemaVersion: WorkspaceRecipe.currentSchemaVersion
        )
        recipe.windows[0].worklanes[0].columns[0].panes[0].customTitle = "Nimbu API"

        XCTAssertTrue(
            WorkspaceRecipeMeaningfulness.isMeaningful(
                recipe,
                defaultWorkingDirectory: "/Users/peter"
            )
        )
    }

    func test_meaningfulness_classifier_treats_titles_schema_aware() {
        // Legacy recipes carry auto-generated "MAIN"/"WS N" junk — not meaningful.
        let legacyJunk = makeDefaultWorkspaceRecipe(title: "MAIN", schemaVersion: nil)
        XCTAssertFalse(
            WorkspaceRecipeMeaningfulness.isMeaningful(
                legacyJunk,
                defaultWorkingDirectory: "/Users/peter"
            )
        )

        // Versioned recipes store titles verbatim — any title means the user
        // named the lane, so the snapshot must be kept.
        let versionedExotic = makeDefaultWorkspaceRecipe(
            title: "MAIN",
            schemaVersion: WorkspaceRecipe.currentSchemaVersion
        )
        XCTAssertTrue(
            WorkspaceRecipeMeaningfulness.isMeaningful(
                versionedExotic,
                defaultWorkingDirectory: "/Users/peter"
            )
        )

        // An untitled versioned default workspace is still disposable.
        let versionedDefault = makeDefaultWorkspaceRecipe(
            title: nil,
            schemaVersion: WorkspaceRecipe.currentSchemaVersion
        )
        XCTAssertFalse(
            WorkspaceRecipeMeaningfulness.isMeaningful(
                versionedDefault,
                defaultWorkingDirectory: "/Users/peter"
            )
        )
    }

    private func makeDefaultWorkspaceRecipe(
        title: String?,
        schemaVersion: Int?
    ) -> WorkspaceRecipe {
        WorkspaceRecipe(
            schemaVersion: schemaVersion,
            windows: [
                WorkspaceRecipe.Window(
                    id: "window-main",
                    worklanes: [
                        WorkspaceRecipe.Worklane(
                            id: "main",
                            title: title,
                            nextPaneNumber: 2,
                            focusedColumnID: "column-main",
                            columns: [
                                WorkspaceRecipe.Column(
                                    id: "column-main",
                                    width: 640,
                                    focusedPaneID: "pane-main",
                                    lastFocusedPaneID: "pane-main",
                                    paneHeights: [480],
                                    panes: [
                                        WorkspaceRecipe.Pane(
                                            id: "pane-main",
                                            titleSeed: "shell",
                                            workingDirectory: "/Users/peter"
                                        )
                                    ]
                                )
                            ]
                        )
                    ],
                    activeWorklaneID: "main"
                )
            ]
        )
    }
}

/// Covers the backstop that rebuilds a Claude resume draft from the hook
/// session file when the snapshot itself has none — the idle-pane case, where
/// the agent has no live PID to snapshot.
final class ClaudeHookSessionResumeBackfillTests: XCTestCase {
    private var directoryURL: URL!
    private var transcriptDirectoryURL: URL!
    private var hookSessionsURL: URL!

    private let sessionID = "9f1c1e9c-2b3a-4f5d-8e77-1a2b3c4d5e6f"
    private let otherSessionID = "1b2c3d4e-5f60-4718-9a8b-0c1d2e3f4a5b"

    override func setUpWithError() throws {
        directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZenttyTests.HookBackfill.\(UUID().uuidString)", isDirectory: true)
        transcriptDirectoryURL = directoryURL.appendingPathComponent("transcripts", isDirectory: true)
        try FileManager.default.createDirectory(at: transcriptDirectoryURL, withIntermediateDirectories: true)
        hookSessionsURL = directoryURL.appendingPathComponent("claude-hook-sessions.json")
    }

    override func tearDownWithError() throws {
        if let directoryURL {
            try? FileManager.default.removeItem(at: directoryURL)
        }
        directoryURL = nil
        transcriptDirectoryURL = nil
        hookSessionsURL = nil
    }

    func test_idle_pane_without_live_draft_is_restored_from_the_hook_session_store() throws {
        let transcriptPath = try writeTranscript(sessionID: sessionID)
        try writeHookSessions([
            hookRecord(sessionID: sessionID, paneID: "pane-idle", transcriptPath: transcriptPath),
        ])

        let decision = try prepareForLaunch(with: envelope(paneIDs: ["pane-idle"]))

        let draft = try XCTUnwrap(decision.envelope.restoreDraftWindow(forWindowID: "window-main")?.draft(forPaneID: PaneID("pane-idle")))
        XCTAssertEqual(draft.toolName, "Claude Code")
        XCTAssertEqual(draft.sessionID, sessionID)
        XCTAssertEqual(draft.workingDirectory, "/tmp/project")
        XCTAssertEqual(draft.trackedPID, 0)
        XCTAssertEqual(AgentResumeCommandBuilder.command(for: draft), "claude --resume \(sessionID)")
    }

    func test_hook_session_with_missing_transcript_is_ignored() throws {
        let transcriptPath = transcriptDirectoryURL
            .appendingPathComponent("\(sessionID).jsonl")
            .path
        try writeHookSessions([
            hookRecord(sessionID: sessionID, paneID: "pane-idle", transcriptPath: transcriptPath),
        ])

        let decision = try prepareForLaunch(with: envelope(paneIDs: ["pane-idle"]))

        XCTAssertEqual(decision.envelope.restoreDraftWindows, [])
    }

    func test_hook_session_pointing_at_another_sessions_transcript_is_ignored() throws {
        let foreignTranscriptPath = try writeTranscript(sessionID: otherSessionID)
        try writeHookSessions([
            hookRecord(sessionID: sessionID, paneID: "pane-idle", transcriptPath: foreignTranscriptPath),
        ])

        let decision = try prepareForLaunch(with: envelope(paneIDs: ["pane-idle"]))

        XCTAssertEqual(decision.envelope.restoreDraftWindows, [])
    }

    func test_live_draft_wins_over_the_hook_session_store() throws {
        let transcriptPath = try writeTranscript(sessionID: sessionID)
        try writeHookSessions([
            hookRecord(sessionID: sessionID, paneID: "pane-idle", transcriptPath: transcriptPath),
        ])
        let liveDraft = PaneRestoreDraft(
            paneID: "pane-idle",
            kind: .agentResume,
            toolName: "Claude Code",
            sessionID: otherSessionID,
            workingDirectory: "/tmp/live",
            trackedPID: 4242
        )

        let decision = try prepareForLaunch(
            with: envelope(
                paneIDs: ["pane-idle"],
                restoreDraftWindows: [
                    SessionRestoreDraftWindow(windowID: "window-main", paneDrafts: [liveDraft]),
                ]
            )
        )

        XCTAssertEqual(
            decision.envelope.restoreDraftWindows,
            [SessionRestoreDraftWindow(windowID: "window-main", paneDrafts: [liveDraft])]
        )
    }

    func test_malformed_store_degrades_to_the_snapshots_own_drafts() throws {
        try Data("{ not json at all".utf8).write(to: hookSessionsURL, options: .atomic)
        let liveDraft = PaneRestoreDraft(
            paneID: "pane-live",
            kind: .agentResume,
            toolName: "Claude Code",
            sessionID: otherSessionID,
            workingDirectory: "/tmp/live",
            trackedPID: 4242
        )

        let decision = try prepareForLaunch(
            with: envelope(
                paneIDs: ["pane-live", "pane-idle"],
                restoreDraftWindows: [
                    SessionRestoreDraftWindow(windowID: "window-main", paneDrafts: [liveDraft]),
                ]
            )
        )

        XCTAssertEqual(
            decision.envelope.restoreDraftWindows,
            [SessionRestoreDraftWindow(windowID: "window-main", paneDrafts: [liveDraft])]
        )
    }

    func test_absent_store_degrades_to_the_snapshots_own_drafts() throws {
        let decision = try prepareForLaunch(with: envelope(paneIDs: ["pane-idle"]))

        XCTAssertEqual(decision.envelope.restoreDraftWindows, [])
    }

    func test_one_malformed_record_does_not_cost_the_other_panes_their_restore() throws {
        let transcriptPath = try writeTranscript(sessionID: sessionID)
        try writeRawHookSessions(
            """
            {
              "version": 1,
              "sessions": {
                "broken": [1, 2, 3],
                "missing-pane": {"sessionID": "\(otherSessionID)", "updatedAt": \(Date().timeIntervalSince1970)},
                "\(sessionID)": \(rawRecordJSON(sessionID: sessionID, paneID: "pane-idle", transcriptPath: transcriptPath))
              }
            }
            """
        )

        let decision = try prepareForLaunch(with: envelope(paneIDs: ["pane-idle"]))

        let draft = try XCTUnwrap(decision.envelope.restoreDraftWindow(forWindowID: "window-main")?.draft(forPaneID: PaneID("pane-idle")))
        XCTAssertEqual(draft.sessionID, sessionID)
    }

    func test_record_for_a_pane_that_is_no_longer_in_the_workspace_is_ignored() throws {
        let transcriptPath = try writeTranscript(sessionID: sessionID)
        try writeHookSessions([
            hookRecord(sessionID: sessionID, paneID: "pane-closed", transcriptPath: transcriptPath),
        ])

        let decision = try prepareForLaunch(with: envelope(paneIDs: ["pane-idle"]))

        XCTAssertEqual(decision.envelope.restoreDraftWindows, [])
    }

    func test_record_older_than_the_freshness_window_is_ignored() throws {
        let transcriptPath = try writeTranscript(sessionID: sessionID)
        let staleUpdatedAt = Date().timeIntervalSince1970
            - ClaudeHookSessionResumeBackfill.maximumRecordAge
            - 60
        try writeHookSessions([
            hookRecord(
                sessionID: sessionID,
                paneID: "pane-idle",
                transcriptPath: transcriptPath,
                updatedAt: staleUpdatedAt
            ),
        ])

        let decision = try prepareForLaunch(with: envelope(paneIDs: ["pane-idle"]))

        XCTAssertEqual(decision.envelope.restoreDraftWindows, [])
    }

    func test_only_the_newest_record_for_a_pane_is_considered() throws {
        let newestTranscriptPath = try writeTranscript(sessionID: sessionID)
        let olderTranscriptPath = try writeTranscript(sessionID: otherSessionID)
        let now = Date().timeIntervalSince1970
        try writeHookSessions([
            hookRecord(
                sessionID: otherSessionID,
                paneID: "pane-idle",
                transcriptPath: olderTranscriptPath,
                updatedAt: now - 3600
            ),
            hookRecord(
                sessionID: sessionID,
                paneID: "pane-idle",
                transcriptPath: newestTranscriptPath,
                updatedAt: now
            ),
        ])

        let decision = try prepareForLaunch(with: envelope(paneIDs: ["pane-idle"]))

        let paneDrafts = try XCTUnwrap(decision.envelope.restoreDraftWindow(forWindowID: "window-main")?.paneDrafts)
        XCTAssertEqual(paneDrafts.map(\.sessionID), [sessionID])
    }

    func test_newest_record_failing_validation_does_not_fall_through_to_an_older_one() throws {
        let olderTranscriptPath = try writeTranscript(sessionID: otherSessionID)
        let now = Date().timeIntervalSince1970
        try writeHookSessions([
            hookRecord(
                sessionID: otherSessionID,
                paneID: "pane-idle",
                transcriptPath: olderTranscriptPath,
                updatedAt: now - 3600
            ),
            hookRecord(
                sessionID: sessionID,
                paneID: "pane-idle",
                transcriptPath: transcriptDirectoryURL.appendingPathComponent("\(sessionID).jsonl").path,
                updatedAt: now
            ),
        ])

        let decision = try prepareForLaunch(with: envelope(paneIDs: ["pane-idle"]))

        XCTAssertEqual(decision.envelope.restoreDraftWindows, [])
    }

    func test_record_without_a_claude_session_id_is_ignored() throws {
        let transcriptPath = try writeTranscript(sessionID: "cs1")
        try writeHookSessions([
            hookRecord(sessionID: "cs1", paneID: "pane-idle", transcriptPath: transcriptPath),
        ])

        let decision = try prepareForLaunch(with: envelope(paneIDs: ["pane-idle"]))

        XCTAssertEqual(decision.envelope.restoreDraftWindows, [])
    }

    func test_backfill_also_runs_on_crash_recovery_with_restore_preference_disabled() throws {
        let transcriptPath = try writeTranscript(sessionID: sessionID)
        try writeHookSessions([
            hookRecord(sessionID: sessionID, paneID: "pane-idle", transcriptPath: transcriptPath),
        ])

        let store = makeStore()
        try store.saveSnapshot(envelope(paneIDs: ["pane-idle"]))
        try store.markLaunchStarted()

        let decision = try XCTUnwrap(
            makeStore().prepareForLaunch(restorePreferenceEnabled: false)
        )

        XCTAssertEqual(decision.reason, .crashRecovery)
        let draft = try XCTUnwrap(decision.envelope.restoreDraftWindow(forWindowID: "window-main")?.draft(forPaneID: PaneID("pane-idle")))
        XCTAssertEqual(draft.sessionID, sessionID)
    }

    // MARK: - Helpers

    private func makeStore() -> SessionRestoreStore {
        SessionRestoreStore(
            snapshotURL: directoryURL.appendingPathComponent("restore-snapshot.json"),
            lifecycleURL: directoryURL.appendingPathComponent("restore-lifecycle.json"),
            claudeHookSessionsURL: hookSessionsURL
        )
    }

    private func prepareForLaunch(
        with envelope: SessionRestoreEnvelope
    ) throws -> SessionRestoreStore.LaunchDecision {
        let store = makeStore()
        try store.saveSnapshot(envelope)
        try store.markLaunchStarted()
        try store.markCleanExit()

        return try XCTUnwrap(makeStore().prepareForLaunch(restorePreferenceEnabled: true))
    }

    private func envelope(
        paneIDs: [String],
        restoreDraftWindows: [SessionRestoreDraftWindow] = []
    ) -> SessionRestoreEnvelope {
        SessionRestoreEnvelope(
            workspace: WorkspaceRecipe(
                windows: [
                    WorkspaceRecipe.Window(
                        id: "window-main",
                        worklanes: [
                            WorkspaceRecipe.Worklane(
                                id: "main",
                                title: nil,
                                nextPaneNumber: paneIDs.count + 1,
                                focusedColumnID: "column-main",
                                columns: [
                                    WorkspaceRecipe.Column(
                                        id: "column-main",
                                        width: 640,
                                        focusedPaneID: paneIDs.first,
                                        lastFocusedPaneID: paneIDs.first,
                                        paneHeights: paneIDs.map { _ in 480 },
                                        panes: paneIDs.map { paneID in
                                            WorkspaceRecipe.Pane(
                                                id: paneID,
                                                titleSeed: "shell",
                                                workingDirectory: "/tmp/pane"
                                            )
                                        }
                                    ),
                                ]
                            ),
                        ],
                        activeWorklaneID: "main"
                    ),
                ]
            ),
            restoreDraftWindows: restoreDraftWindows
        )
    }

    private func writeTranscript(sessionID: String) throws -> String {
        let url = transcriptDirectoryURL.appendingPathComponent("\(sessionID).jsonl")
        try Data("{}\n".utf8).write(to: url, options: .atomic)
        return url.path
    }

    private func hookRecord(
        sessionID: String,
        paneID: String,
        transcriptPath: String,
        updatedAt: TimeInterval = Date().timeIntervalSince1970
    ) -> String {
        rawRecordJSON(
            sessionID: sessionID,
            paneID: paneID,
            transcriptPath: transcriptPath,
            updatedAt: updatedAt
        )
    }

    private func rawRecordJSON(
        sessionID: String,
        paneID: String,
        transcriptPath: String,
        updatedAt: TimeInterval = Date().timeIntervalSince1970
    ) -> String {
        """
        {
          "sessionID": "\(sessionID)",
          "worklaneIDRawValue": "main",
          "paneIDRawValue": "\(paneID)",
          "windowIDRawValue": "window-main",
          "cwd": "/tmp/project",
          "transcriptPath": "\(transcriptPath)",
          "updatedAt": \(updatedAt)
        }
        """
    }

    private func writeHookSessions(_ records: [String]) throws {
        let entries = records.enumerated()
            .map { index, record in "\"session-\(index)\": \(record)" }
            .joined(separator: ",\n")
        try writeRawHookSessions("{ \"version\": 1, \"sessions\": { \(entries) } }")
    }

    private func writeRawHookSessions(_ json: String) throws {
        try Data(json.utf8).write(to: hookSessionsURL, options: .atomic)
    }
}
