import Darwin
import Foundation
import OSLog

private let sessionRestoreLogger = Logger(subsystem: "be.zenjoy.zentty", category: "SessionRestore")

final class SessionRestoreStore {
    struct LaunchDecision: Equatable, Sendable {
        enum Reason: String, Codable, Equatable, Sendable {
            case normalRestore
            case crashRecovery
        }

        var reason: Reason
        var envelope: SessionRestoreEnvelope
    }

    private struct LifecycleState: Codable, Equatable, Sendable {
        var cleanExit: Bool
        var updatedAt: Date
    }

    let snapshotURL: URL
    let lifecycleURL: URL
    /// The Claude Code hook session file consulted for panes the snapshot
    /// could not describe. `nil` disables the backfill.
    let claudeHookSessionsURL: URL?
    private let fileManager: FileManager

    init(
        snapshotURL: URL,
        lifecycleURL: URL,
        claudeHookSessionsURL: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.snapshotURL = snapshotURL
        self.lifecycleURL = lifecycleURL
        self.claudeHookSessionsURL = claudeHookSessionsURL
        self.fileManager = fileManager
    }

    convenience init(configDirectoryURL: URL) {
        self.init(
            snapshotURL: configDirectoryURL.appendingPathComponent("restore-snapshot.json"),
            lifecycleURL: configDirectoryURL.appendingPathComponent("restore-lifecycle.json"),
            claudeHookSessionsURL: ClaudeHookSessionStore().stateURL
        )
    }

    func prepareForLaunch(restorePreferenceEnabled: Bool) throws -> LaunchDecision? {
        guard let envelope = try loadSnapshot() else {
            return nil
        }

        let previousLifecycle = try loadLifecycleState()
        if previousLifecycle?.cleanExit == false {
            return LaunchDecision(reason: .crashRecovery, envelope: backfilled(envelope))
        }

        guard restorePreferenceEnabled else {
            return nil
        }

        return LaunchDecision(reason: .normalRestore, envelope: backfilled(envelope))
    }

    private func backfilled(_ envelope: SessionRestoreEnvelope) -> SessionRestoreEnvelope {
        ClaudeHookSessionResumeBackfill.backfilled(
            envelope,
            hookSessionsURL: claudeHookSessionsURL,
            fileManager: fileManager
        )
    }

    func markLaunchStarted() throws {
        try persist(
            LifecycleState(cleanExit: false, updatedAt: Date()),
            to: lifecycleURL
        )
    }

    func markCleanExit() throws {
        try persist(
            LifecycleState(cleanExit: true, updatedAt: Date()),
            to: lifecycleURL
        )
    }

    func saveSnapshot(_ envelope: SessionRestoreEnvelope) throws {
        let envelopeToPersist: SessionRestoreEnvelope
        if envelope.reason == .cleanExit {
            envelopeToPersist = envelope.mergingMissingRestoreDrafts(from: try loadSnapshot())
        } else {
            envelopeToPersist = envelope
        }

        try persist(envelopeToPersist, to: snapshotURL)
    }

    func consumeSnapshot() throws {
        try deleteSnapshot()
    }

    func deleteSnapshot() throws {
        guard fileManager.fileExists(atPath: snapshotURL.path) else {
            return
        }

        try fileManager.removeItem(at: snapshotURL)
    }

    private func loadSnapshot() throws -> SessionRestoreEnvelope? {
        try load(SessionRestoreEnvelope.self, from: snapshotURL)
    }

    private func loadLifecycleState() throws -> LifecycleState? {
        try load(LifecycleState.self, from: lifecycleURL)
    }

    private func load<T: Decodable>(
        _ type: T.Type,
        from url: URL
    ) throws -> T? {
        guard fileManager.fileExists(atPath: url.path) else {
            return nil
        }

        let data = try Data(contentsOf: url)
        return try Self.makeDecoder().decode(type, from: data)
    }

    private func persist<T: Encodable>(
        _ value: T,
        to url: URL
    ) throws {
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try Self.makeEncoder().encode(value)
        try data.write(to: url, options: .atomic)
    }

    private static func makeEncoder() -> JSONEncoder {
        JSONEncoder()
    }

    private static func makeDecoder() -> JSONDecoder {
        JSONDecoder()
    }
}

enum SessionRestorePersistenceRequest: Sendable {
    case none
    case saveSnapshot(SessionRestoreEnvelope)
    case deleteSnapshot
}

final class SessionRestoreSnapshotPersistence: @unchecked Sendable {
    private let store: SessionRestoreStore
    private let queue = DispatchQueue(label: "be.zenjoy.zentty.session-restore-persistence")
    private var latestAcceptedGeneration: UInt64 = 0

    init(store: SessionRestoreStore) {
        self.store = store
    }

    func persistAsync(_ request: SessionRestorePersistenceRequest, generation: UInt64) {
        queue.async {
            self.persistIfCurrent(request, generation: generation)
        }
    }

    func persistSynchronously(_ request: SessionRestorePersistenceRequest, generation: UInt64) {
        queue.sync {
            guard generation >= self.latestAcceptedGeneration else {
                return
            }
            self.latestAcceptedGeneration = generation
            self.persist(request)
        }
    }

    func waitForPendingOperationsForTesting() {
        queue.sync {}
    }

    private func persistIfCurrent(_ request: SessionRestorePersistenceRequest, generation: UInt64) {
        guard generation >= latestAcceptedGeneration else {
            return
        }

        latestAcceptedGeneration = generation
        persist(request)
    }

    private func persist(_ request: SessionRestorePersistenceRequest) {
        do {
            switch request {
            case .none:
                break
            case .saveSnapshot(let envelope):
                try store.saveSnapshot(envelope)
            case .deleteSnapshot:
                try store.deleteSnapshot()
            }
        } catch {
            sessionRestoreLogger.error("Failed to persist restore snapshot: \(error.localizedDescription, privacy: .public)")
        }
    }
}

struct SessionRestoreEnvelope: Codable, Equatable, Sendable {
    enum SaveReason: String, Codable, Equatable, Sendable {
        case liveSnapshot
        case cleanExit
    }

    var schemaVersion: Int
    var savedAt: Date
    var reason: SaveReason
    var workspace: WorkspaceRecipe
    var restoreDraftWindows: [SessionRestoreDraftWindow]

    init(
        schemaVersion: Int = 1,
        savedAt: Date = Date(),
        reason: SaveReason = .liveSnapshot,
        workspace: WorkspaceRecipe,
        restoreDraftWindows: [SessionRestoreDraftWindow] = []
    ) {
        self.schemaVersion = schemaVersion
        self.savedAt = savedAt
        self.reason = reason
        self.workspace = workspace
        self.restoreDraftWindows = restoreDraftWindows
    }

    func restoreDraftWindow(forWindowID windowID: String) -> SessionRestoreDraftWindow? {
        restoreDraftWindows.first { $0.windowID == windowID }
    }

    func mergingMissingRestoreDrafts(from previous: SessionRestoreEnvelope?) -> SessionRestoreEnvelope {
        guard let previous else {
            return self
        }

        let validPaneIDsByWindowID = workspace.paneIDsByWindowID()
        guard !validPaneIDsByWindowID.isEmpty else {
            return self
        }

        var mergedRestoreDraftWindows = restoreDraftWindows
        var existingPaneIDsByWindowID: [String: Set<String>] = Dictionary(
            uniqueKeysWithValues: mergedRestoreDraftWindows.map { window in
                (window.windowID, Set(window.paneDrafts.map(\.paneID)))
            }
        )

        for previousWindow in previous.restoreDraftWindows {
            guard let validPaneIDs = validPaneIDsByWindowID[previousWindow.windowID] else {
                continue
            }

            let missingPaneDrafts = previousWindow.paneDrafts.filter { draft in
                validPaneIDs.contains(draft.paneID)
                    && !(existingPaneIDsByWindowID[previousWindow.windowID]?.contains(draft.paneID) ?? false)
            }
            guard !missingPaneDrafts.isEmpty else {
                continue
            }

            if let windowIndex = mergedRestoreDraftWindows.firstIndex(where: { $0.windowID == previousWindow.windowID }) {
                mergedRestoreDraftWindows[windowIndex].paneDrafts.append(contentsOf: missingPaneDrafts)
            } else {
                mergedRestoreDraftWindows.append(
                    SessionRestoreDraftWindow(
                        windowID: previousWindow.windowID,
                        paneDrafts: missingPaneDrafts
                    )
                )
            }

            existingPaneIDsByWindowID[previousWindow.windowID, default: []].formUnion(
                missingPaneDrafts.map(\.paneID)
            )
        }

        var merged = self
        merged.restoreDraftWindows = mergedRestoreDraftWindows
        return merged
    }
}

private extension WorkspaceRecipe {
    func paneIDsByWindowID() -> [String: Set<String>] {
        Dictionary(
            uniqueKeysWithValues: windows.map { window in
                let paneIDs = Set(
                    window.worklanes.flatMap { worklane in
                        worklane.columns.flatMap { column in
                            column.panes.map(\.id)
                        }
                    }
                )
                return (window.id, paneIDs)
            }
        )
    }
}

struct SessionRestoreDraftWindow: Codable, Equatable, Sendable {
    var windowID: String
    var paneDrafts: [PaneRestoreDraft]

    func draft(forPaneID paneID: PaneID) -> PaneRestoreDraft? {
        paneDrafts.first { $0.paneID == paneID.rawValue }
    }
}

struct PaneRestoreDraft: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Equatable, Sendable {
        case agentResume
    }

    var paneID: String
    var kind: Kind
    var toolName: String
    var sessionID: String
    var workingDirectory: String?
    var trackedPID: Int32
    var agentLaunchSnapshot: AgentLaunchSnapshot? = nil
}

enum SessionRestoreDraftExporter {
    typealias LiveAgentPIDResolver = (_ tool: AgentTool, _ paneRootPID: Int32?) -> Int32?

    static func makeWindowDrafts(
        windowID: WindowID,
        worklanes: [WorklaneState],
        isProcessAlive: (Int32) -> Bool = defaultIsProcessAlive,
        resolveLiveAgentPID: LiveAgentPIDResolver = defaultResolveLiveAgentPID
    ) -> SessionRestoreDraftWindow? {
        let paneDrafts = worklanes.flatMap { worklane in
            worklane.paneStripState.panes.compactMap { pane in
                makePaneDraft(
                    paneID: pane.id,
                    pane: pane,
                    worklane: worklane,
                    isProcessAlive: isProcessAlive,
                    resolveLiveAgentPID: resolveLiveAgentPID
                )
            }
        }

        guard !paneDrafts.isEmpty else {
            return nil
        }

        return SessionRestoreDraftWindow(
            windowID: windowID.rawValue,
            paneDrafts: paneDrafts
        )
    }

    private static func makePaneDraft(
        paneID: PaneID,
        pane: PaneState,
        worklane: WorklaneState,
        isProcessAlive: (Int32) -> Bool,
        resolveLiveAgentPID: LiveAgentPIDResolver
    ) -> PaneRestoreDraft? {
        guard let auxiliary = worklane.auxiliaryStateByPaneID[paneID] else {
            return nil
        }
        guard auxiliary.shellContext?.scope != .remote else {
            return nil
        }
        if let liveDraft = makeLivePaneDraft(
            paneID: paneID,
            pane: pane,
            auxiliary: auxiliary,
            isProcessAlive: isProcessAlive,
            resolveLiveAgentPID: resolveLiveAgentPID
        ) {
            return liveDraft
        }

        guard var restoredDraft = auxiliary.raw.restoredAgentRestoreDraft,
              restoredDraft.paneID == paneID.rawValue,
              AgentResumeCommandBuilder.command(for: restoredDraft) != nil else {
            return nil
        }

        restoredDraft.workingDirectory = workingDirectory(
            agentStatus: auxiliary.agentStatus,
            auxiliary: auxiliary,
            pane: pane,
            restoredDraft: restoredDraft
        )
        return restoredDraft
    }

    static func makeLivePaneDraft(
        paneID: PaneID,
        pane: PaneState,
        auxiliary: PaneAuxiliaryState,
        isProcessAlive: (Int32) -> Bool,
        resolveLiveAgentPID: LiveAgentPIDResolver = defaultResolveLiveAgentPID
    ) -> PaneRestoreDraft? {
        let resolvedWorkingDirectory = workingDirectory(
            agentStatus: auxiliary.agentStatus,
            auxiliary: auxiliary,
            pane: pane,
            restoredDraft: nil
        )

        if let agentStatus = auxiliary.agentStatus,
           let trackedPID = agentStatus.trackedPID,
           isProcessAlive(trackedPID) {
            return makeRestorableDraft(
                paneID: paneID.rawValue,
                tool: agentStatus.tool,
                sessionID: agentStatus.sessionID,
                workingDirectory: resolvedWorkingDirectory,
                trackedPID: trackedPID,
                agentLaunchSnapshot: agentStatus.agentLaunchSnapshot
            )
        }

        if let agentStatus = auxiliary.agentStatus,
           let trackedPID = recoveredTrackedPID(
               for: agentStatus.tool,
               paneRootPID: auxiliary.raw.paneRootPID,
               isProcessAlive: isProcessAlive,
               resolveLiveAgentPID: resolveLiveAgentPID
           ) {
            return makeRestorableDraft(
                paneID: paneID.rawValue,
                tool: agentStatus.tool,
                sessionID: agentStatus.sessionID,
                workingDirectory: resolvedWorkingDirectory,
                trackedPID: trackedPID,
                agentLaunchSnapshot: agentStatus.agentLaunchSnapshot
            )
        }

        guard let hiddenSession = restorableHiddenSession(
            in: auxiliary.agentReducerState,
            workingDirectory: resolvedWorkingDirectory,
            paneRootPID: auxiliary.raw.paneRootPID,
            isProcessAlive: isProcessAlive,
            resolveLiveAgentPID: resolveLiveAgentPID
        ) else {
            return nil
        }

        return makeRestorableDraft(
            paneID: paneID.rawValue,
            tool: hiddenSession.session.tool,
            sessionID: hiddenSession.session.sessionID,
            workingDirectory: resolvedWorkingDirectory,
            trackedPID: hiddenSession.trackedPID,
            agentLaunchSnapshot: hiddenSession.session.agentLaunchSnapshot
        )
    }

    private static func restorableHiddenSession(
        in reducerState: PaneAgentReducerState,
        workingDirectory: String?,
        paneRootPID: Int32?,
        isProcessAlive: (Int32) -> Bool,
        resolveLiveAgentPID: LiveAgentPIDResolver
    ) -> (session: PaneAgentSessionState, trackedPID: Int32)? {
        reducerState.sessionsByID.values
            .compactMap { session -> (session: PaneAgentSessionState, trackedPID: Int32)? in
                let trackedPID: Int32?
                if let sessionPID = session.trackedPID, isProcessAlive(sessionPID) {
                    trackedPID = sessionPID
                } else {
                    trackedPID = recoveredTrackedPID(
                        for: session.tool,
                        paneRootPID: paneRootPID,
                        isProcessAlive: isProcessAlive,
                        resolveLiveAgentPID: resolveLiveAgentPID
                    )
                }
                guard let trackedPID else {
                    return nil
                }

                switch session.state {
                case .starting, .running, .needsInput, .idle:
                    guard makeRestorableDraft(
                        paneID: "",
                        tool: session.tool,
                        sessionID: session.sessionID,
                        workingDirectory: workingDirectory,
                        trackedPID: trackedPID
                    ) != nil else {
                        return nil
                    }
                    return (session, trackedPID)
                case .unresolvedStop:
                    return nil
                }
            }
            .sorted { lhs, rhs in
                let lhsRank = restoreRank(for: lhs.session)
                let rhsRank = restoreRank(for: rhs.session)
                if lhsRank != rhsRank {
                    return lhsRank < rhsRank
                }
                return lhs.session.updatedAt > rhs.session.updatedAt
            }
            .first
    }

    private static func recoveredTrackedPID(
        for tool: AgentTool,
        paneRootPID: Int32?,
        isProcessAlive: (Int32) -> Bool,
        resolveLiveAgentPID: LiveAgentPIDResolver
    ) -> Int32? {
        guard tool == .hermes,
              let recoveredPID = resolveLiveAgentPID(tool, paneRootPID),
              isProcessAlive(recoveredPID) else {
            return nil
        }
        return recoveredPID
    }

    private enum RestoreIdentityRequirement {
        case sessionID
        case workingDirectory
        case unsupported
    }

    private static func makeRestorableDraft(
        paneID: String,
        tool: AgentTool,
        sessionID rawSessionID: String?,
        workingDirectory rawWorkingDirectory: String?,
        trackedPID: Int32,
        agentLaunchSnapshot: AgentLaunchSnapshot? = nil
    ) -> PaneRestoreDraft? {
        let workingDirectory = trimmed(rawWorkingDirectory)
        let sessionID: String

        switch restoreIdentityRequirement(for: tool) {
        case .sessionID:
            guard let requiredSessionID = trimmed(rawSessionID) else {
                return nil
            }
            sessionID = requiredSessionID
        case .workingDirectory:
            guard workingDirectory != nil else {
                return nil
            }
            sessionID = normalizedOptionalSessionID(rawSessionID, for: tool)
        case .unsupported:
            return nil
        }

        let draft = PaneRestoreDraft(
            paneID: paneID,
            kind: .agentResume,
            toolName: tool.displayName,
            sessionID: sessionID,
            workingDirectory: workingDirectory,
            trackedPID: trackedPID,
            agentLaunchSnapshot: agentLaunchSnapshot
        )

        guard AgentResumeCommandBuilder.command(for: draft) != nil else {
            return nil
        }

        return draft
    }

    private static func restoreIdentityRequirement(for tool: AgentTool) -> RestoreIdentityRequirement {
        switch tool {
        case .amp, .claudeCode, .codex, .copilot, .cursor, .droid, .kimi, .openCode, .hermes, .vibe, .devin:
            return .sessionID
        case .gemini, .pi, .omp, .grok, .agy, .smallHarness:
            return .workingDirectory
        case .custom(let name):
            guard let resume = AgentManifestRegistry.provider()
                .manifest(displayName: name)?.resume
            else {
                return .unsupported
            }
            if resume.command.contains("{sessionId}") {
                return .sessionID
            }
            if resume.command.contains("{workingDirectory}") {
                return .workingDirectory
            }
            return .unsupported
        case .zentty:
            return .unsupported
        }
    }

    private static func normalizedOptionalSessionID(_ rawSessionID: String?, for tool: AgentTool) -> String {
        guard let sessionID = trimmed(rawSessionID) else {
            return ""
        }

        let fallbackSessionID = "pane-\(tool.displayName.lowercased())"
        return sessionID == fallbackSessionID ? "" : sessionID
    }

    private static func restoreRank(for session: PaneAgentSessionState) -> Int {
        switch session.state {
        case .needsInput:
            return 0
        case .running:
            return 1
        case .starting:
            return 2
        case .idle:
            return 3
        case .unresolvedStop:
            return 4
        }
    }

    private static func workingDirectory(
        agentStatus: PaneAgentStatus?,
        auxiliary: PaneAuxiliaryState,
        pane: PaneState,
        restoredDraft: PaneRestoreDraft?
    ) -> String? {
        trimmed(agentStatus?.workingDirectory)
            ?? trimmed(auxiliary.presentation.cwd)
            ?? trimmed(pane.sessionRequest.workingDirectory)
            ?? trimmed(restoredDraft?.workingDirectory)
    }

    private static func trimmed(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }

        return value
    }

    private static func defaultIsProcessAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else {
            return false
        }

        if kill(pid, 0) == 0 {
            return true
        }

        return errno == EPERM
    }

    private static func defaultResolveLiveAgentPID(tool: AgentTool, paneRootPID: Int32?) -> Int32? {
        guard tool == .hermes,
              let paneRootPID,
              paneRootPID > 0 else {
            return nil
        }

        return HermesProcessResolver.liveHermesDescendantPID(rootPID: paneRootPID)
    }
}

private enum HermesProcessResolver {
    static func liveHermesDescendantPID(rootPID: Int32) -> Int32? {
        DarwinProcessProbe().treePIDs(rootPID: rootPID)
            .filter { $0 != rootPID }
            .first { pid in
                guard let executablePath = executablePath(pid: pid) else {
                    return false
                }
                return isHermesExecutablePath(executablePath)
            }
    }

    private static func executablePath(pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let result = buffer.withUnsafeMutableBufferPointer { pointer in
            proc_pidpath(pid, pointer.baseAddress, UInt32(pointer.count))
        }
        guard result > 0 else {
            return nil
        }
        return String(cString: buffer)
    }

    private static func isHermesExecutablePath(_ path: String) -> Bool {
        let normalizedPath = path.lowercased()
        return normalizedPath.contains("/.hermes/hermes-agent/")
            || normalizedPath.hasSuffix("/bin/hermes")
            || normalizedPath.hasSuffix("/hermes")
    }
}

enum AgentResumeCommandBuilder {
    static func command(for draft: PaneRestoreDraft) -> String? {
        guard draft.kind == .agentResume else {
            return nil
        }

        switch AgentTool.resolve(named: draft.toolName) {
        case .amp:
            guard let sessionID = validatedAmpThreadID(from: draft.sessionID) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            guard let resumeArguments = AmpResumeArgumentSanitizer.sanitizedAmpResumeArguments(
                from: draft.agentLaunchSnapshot?.arguments ?? []
            ) else {
                return nil
            }
            let commandArguments = ["amp", "threads", "continue"] + resumeArguments + [sessionID]
            return commandArguments.map(shellQuotedArgument(_:)).joined(separator: " ")
        case .claudeCode:
            guard let sessionID = validatedClaudeSessionID(from: draft.sessionID) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            return "claude --resume \(sessionID)"
        case .codex:
            guard let sessionID = validatedCodexSessionID(from: draft.sessionID) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            return "codex resume \(sessionID)"
        case .openCode:
            guard let sessionID = validatedOpenCodeSessionID(from: draft.sessionID) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            return "opencode --session \(sessionID)"
        case .copilot:
            guard let sessionID = validatedCopilotSessionID(from: draft.sessionID) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            return "copilot --resume=\(sessionID)"
        case .cursor:
            guard let sessionID = validatedCursorSessionID(from: draft.sessionID) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            return "cursor-agent --resume=\(sessionID)"
        case .gemini:
            guard hasWorkingDirectory(draft) else {
                logRejectedWorkingDirectory(for: draft)
                return nil
            }
            return "gemini --resume"
        case .kimi:
            guard let invocation = kimiResumeInvocation(from: draft.sessionID) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            switch invocation {
            case .legacy(let sessionID):
                return "kimi -r \(sessionID)"
            case .modern(let sessionID):
                return "kimi -S \(sessionID)"
            }
        case .droid:
            guard let sessionID = validatedDroidSessionID(from: draft.sessionID) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            return "droid exec -s \(sessionID)"
        case .pi:
            // Pi resumes per-project via `-c` (continue last session). Since pi stores
            // sessions under ~/.pi/agent/sessions/<project>/, we don't need to pass a
            // specific session ID — pi looks up the latest one for this cwd.
            guard hasWorkingDirectory(draft) else {
                logRejectedWorkingDirectory(for: draft)
                return nil
            }
            return "pi -c"
        case .omp:
            guard hasWorkingDirectory(draft) else {
                logRejectedWorkingDirectory(for: draft)
                return nil
            }
            return "omp -c"
        case .smallHarness:
            guard hasWorkingDirectory(draft) else {
                logRejectedWorkingDirectory(for: draft)
                return nil
            }
            return "small-harness --continue"
        case .grok:
            if let sessionID = validatedGrokSessionID(from: draft.sessionID) {
                return "grok --resume \(sessionID)"
            }
            // Fall back to directory-based resume (Grok can resume the last session
            // for the current working directory).
            guard hasWorkingDirectory(draft) else {
                logRejectedWorkingDirectory(for: draft)
                return nil
            }
            return "grok --resume"
        case .agy:
            // A placeholder id means we never received a real
            // `conversation_id` from the agy hook stream; fall back to
            // `--continue` so the user resumes their most recent session
            // rather than seeing `agy --conversation <fake-uuid>` fail.
            if draft.sessionID.isEmpty || draft.sessionID.hasPrefix("zentty-placeholder-") {
                return "agy --continue"
            }
            if let sessionID = validatedAgySessionID(from: draft.sessionID) {
                return "agy --conversation \(sessionID)"
            }
            return nil
        case .hermes:
            guard let sessionID = validatedHermesSessionID(from: draft.sessionID) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            guard let resumeArguments = sanitizedHermesResumeArguments(
                from: draft.agentLaunchSnapshot?.arguments ?? []
            ) else {
                return nil
            }
            let commandArguments = ["hermes"] + resumeArguments + ["--resume", sessionID]
            let command = commandArguments.map(shellQuotedArgument(_:)).joined(separator: " ")
            if let hermesHome = draft.agentLaunchSnapshot?.environment?["HERMES_HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !hermesHome.isEmpty {
                return "env HERMES_HOME=\(shellQuotedArgument(hermesHome)) \(command)"
            }
            return command
        case .vibe:
            guard let sessionID = validatedVibeSessionID(from: draft.sessionID) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            return "vibe --resume \(sessionID)"
        case .devin:
            // Devin sessions are human-readable slugs (`thorn-angora`),
            // resumable via `devin --resume <slug>`. Without one we can still
            // continue the most recent session via `--continue`.
            if draft.sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard hasWorkingDirectory(draft) else {
                    logRejectedWorkingDirectory(for: draft)
                    return nil
                }
                return "devin --continue"
            }
            guard let sessionID = validatedDevinSessionID(from: draft.sessionID) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            return "devin --resume \(sessionID)"
        case .custom(let name):
            guard let resume = AgentManifestRegistry.provider()
                .manifest(displayName: name)?.resume
            else {
                return nil
            }
            return manifestResumeCommand(resume: resume, draft: draft)
        default:
            return nil
        }
    }

    /// Build a resume command from a manifest's `resume.command` template.
    /// `{sessionId}` requires a session id matching `sessionIdPattern` (when
    /// present); `{workingDirectory}` requires the draft's working directory.
    private static func manifestResumeCommand(
        resume: AgentManifest.Resume,
        draft: PaneRestoreDraft
    ) -> String? {
        var command = resume.command
        if command.contains("{sessionId}") {
            guard let sessionID = validatedManifestSessionID(
                draft.sessionID,
                pattern: resume.sessionIdPattern
            ) else {
                logRejectedSessionID(for: draft)
                return nil
            }
            // shellQuotedArgument leaves pattern-validated ids (e.g. ses_abc)
            // untouched but still protects against a manifest whose
            // sessionIdPattern admits shell-unsafe characters.
            command = command.replacingOccurrences(
                of: "{sessionId}",
                with: shellQuotedArgument(sessionID)
            )
        }
        if command.contains("{workingDirectory}") {
            guard let workingDirectory = draft.workingDirectory?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !workingDirectory.isEmpty
            else {
                logRejectedWorkingDirectory(for: draft)
                return nil
            }
            command = command.replacingOccurrences(
                of: "{workingDirectory}",
                with: shellQuotedArgument(workingDirectory)
            )
        }
        return command
    }

    private static func validatedManifestSessionID(
        _ sessionID: String,
        pattern: String?
    ) -> String? {
        let trimmed = sessionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        guard let pattern else {
            return trimmed
        }
        guard let regex = try? NSRegularExpression(pattern: "^(?:\(pattern))$"),
              regex.firstMatch(
                  in: trimmed,
                  range: NSRange(trimmed.startIndex..., in: trimmed)
              ) != nil
        else {
            return nil
        }
        return trimmed
    }

    private static func validatedClaudeSessionID(from sessionID: String) -> String? {
        guard let uuid = UUID(uuidString: sessionID) else {
            return nil
        }
        return uuid.uuidString.lowercased()
    }

    private static func validatedCodexSessionID(from sessionID: String) -> String? {
        if let uuid = UUID(uuidString: sessionID) {
            return uuid.uuidString.lowercased()
        }

        let pattern = "^[A-Za-z0-9][A-Za-z0-9_-]*$"
        guard sessionID.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }

        return sessionID
    }

    private static func validatedOpenCodeSessionID(from sessionID: String) -> String? {
        let pattern = #"^ses_[A-Za-z0-9]+$"#
        guard sessionID.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }

        return sessionID
    }

    private static func validatedCopilotSessionID(from sessionID: String) -> String? {
        guard let uuid = UUID(uuidString: sessionID) else {
            return nil
        }
        return uuid.uuidString.lowercased()
    }

    private static func validatedCursorSessionID(from sessionID: String) -> String? {
        guard let uuid = UUID(uuidString: sessionID) else {
            return nil
        }
        return uuid.uuidString.lowercased()
    }

    private static func validatedGrokSessionID(from sessionID: String) -> String? {
        // Grok Build sessions are typically UUIDs. We also accept reasonable
        // alphanumeric session identifiers (Grok may use short IDs in some modes).
        if let uuid = UUID(uuidString: sessionID) {
            return uuid.uuidString.lowercased()
        }

        let pattern = "^[A-Za-z0-9][A-Za-z0-9_-]{3,}$"
        guard sessionID.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }
        return sessionID
    }

    private static func validatedVibeSessionID(from sessionID: String) -> String? {
        // Mistral Vibe session IDs are opaque; accept UUIDs and reasonable
        // alphanumeric identifiers, rejecting anything shell-unsafe so the id
        // can be interpolated into `vibe --resume <id>` directly.
        if let uuid = UUID(uuidString: sessionID) {
            return uuid.uuidString.lowercased()
        }

        let pattern = "^[A-Za-z0-9][A-Za-z0-9_-]{3,}$"
        guard sessionID.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }
        return sessionID
    }

    private static func validatedDevinSessionID(from sessionID: String) -> String? {
        // Devin session IDs are human-readable word slugs (`thorn-angora`);
        // accept letters, digits and dashes only so the slug is safe to
        // interpolate into `devin --resume <slug>` unquoted.
        let pattern = "^[a-z0-9][a-z0-9-]*$"
        guard sessionID.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }
        return sessionID
    }

    private enum KimiResumeInvocation {
        case legacy(sessionID: String)
        case modern(sessionID: String)
    }

    /// Legacy Kimi uses bare UUIDs; modern kimi-code uses `session_<uuid>`.
    private static func kimiResumeInvocation(from sessionID: String) -> KimiResumeInvocation? {
        let trimmedSessionID = sessionID.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedSessionID.hasPrefix("session_") {
            let uuidPart = String(trimmedSessionID.dropFirst("session_".count))
            guard UUID(uuidString: uuidPart) != nil else {
                return nil
            }
            return .modern(sessionID: "session_" + uuidPart.lowercased())
        }

        guard let uuid = UUID(uuidString: trimmedSessionID) else {
            return nil
        }
        return .legacy(sessionID: uuid.uuidString.lowercased())
    }

    private static func validatedDroidSessionID(from sessionID: String) -> String? {
        // Droid session IDs are opaque strings; validate only that they are
        // non-empty and contain no shell metacharacters or whitespace so the
        // restore command remains a single safe argument.
        let pattern = "^[A-Za-z0-9_.:-]+$"
        guard sessionID.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }
        return sessionID
    }

    private static func validatedAmpThreadID(from sessionID: String) -> String? {
        let pattern = #"^T-[A-Za-z0-9_-]+$"#
        guard sessionID.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }
        return sessionID
    }

    private static func validatedAgySessionID(from sessionID: String) -> String? {
        // Antigravity session IDs are typical alphanumeric identifiers.
        // The `zentty-placeholder-` prefix is what the launch bootstrap
        // injects before the first real `conversation_id` arrives; it
        // must never reach `agy --conversation`.
        if sessionID.hasPrefix("zentty-placeholder-") {
            return nil
        }
        let pattern = "^[A-Za-z0-9_-]+$"
        guard sessionID.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }
        return sessionID
    }

    private static func validatedHermesSessionID(from sessionID: String) -> String? {
        guard !sessionID.hasPrefix("zentty-hermes-placeholder-") else {
            return nil
        }
        let pattern = "^[A-Za-z0-9_.:-]+$"
        guard sessionID.range(of: pattern, options: .regularExpression) != nil else {
            return nil
        }
        return sessionID
    }

    private static func sanitizedHermesResumeArguments(from arguments: [String]) -> [String]? {
        let oneShotFlags: Set<String> = ["--oneshot", "-z", "--query", "-q", "--quiet", "-Q"]
        for argument in arguments {
            let option = argument.hasPrefix("--")
                ? (argument.split(separator: "=", maxSplits: 1).first.map(String.init) ?? argument)
                : argument
            if oneShotFlags.contains(option) {
                return nil
            }
        }

        var result: [String] = []
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            if index == 0, argument == "chat" {
                index += 1
                continue
            }
            if argument == "--resume" || argument == "-r" {
                index += 2
                continue
            }
            if argument.hasPrefix("--resume=") {
                index += 1
                continue
            }
            result.append(argument)
            index += 1
        }
        return result
    }

    private static func shellQuotedArgument(_ argument: String) -> String {
        if argument.range(of: #"^[A-Za-z0-9_./:=+-]+$"#, options: .regularExpression) != nil {
            return argument
        }
        return "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func hasWorkingDirectory(_ draft: PaneRestoreDraft) -> Bool {
        guard let workingDirectory = draft.workingDirectory?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }

        return !workingDirectory.isEmpty
    }

    private static func logRejectedSessionID(for draft: PaneRestoreDraft) {
        let preview = String(draft.sessionID.prefix(32))
        sessionRestoreLogger.error(
            "Skipping restore draft for tool \(draft.toolName, privacy: .public) because the session identifier was invalid: \(preview, privacy: .public)"
        )
    }

    private static func logRejectedWorkingDirectory(for draft: PaneRestoreDraft) {
        sessionRestoreLogger.error(
            "Skipping restore draft for tool \(draft.toolName, privacy: .public) because the working directory was unavailable"
        )
    }
}

/// Rebuilds `agentResume` drafts for panes the live snapshot could not
/// describe, using the session file the Claude Code hook bridge writes.
///
/// `SessionRestoreDraftExporter` can only emit a draft for a pane whose agent
/// status still holds a live PID, and `PaneAgentReducerState.sweep` drops that
/// PID once a turn ends. A `claude` sitting idle at its prompt — the resting
/// state of most panes — therefore snapshots as a bare shell and loses its
/// conversation on relaunch. The hook file still names the pane, the session
/// and the transcript, so it is the backstop.
///
/// The file is written by an out-of-process hook, so every value here is
/// untrusted: a record only becomes a draft when it names the pane being
/// restored, its session id is a real Claude session id, its transcript is
/// still on disk under that same id, and it was touched while the last run of
/// the app was alive. Anything else is skipped, and an unreadable file leaves
/// the envelope exactly as it was.
enum ClaudeHookSessionResumeBackfill {
    /// How far before the snapshot a hook record may have been last touched
    /// and still count as the pane's current conversation.
    ///
    /// Records outlive their conversation whenever the app dies before Claude
    /// Code's `SessionEnd` hook fires, so the file accumulates months of
    /// orphans. Two weeks covers "the app crashed while this pane sat idle"
    /// without letting a summer-old thread reappear in a pane the user has
    /// been using as a plain shell since.
    static let maximumRecordAge: TimeInterval = 14 * 24 * 60 * 60

    /// A pane that already carries a live or sticky draft keeps it: this only
    /// fills gaps.
    static func backfilled(
        _ envelope: SessionRestoreEnvelope,
        hookSessionsURL: URL?,
        fileManager: FileManager = .default
    ) -> SessionRestoreEnvelope {
        guard let hookSessionsURL else {
            return envelope
        }

        let panesNeedingDrafts = panesNeedingDrafts(in: envelope)
        guard !panesNeedingDrafts.isEmpty else {
            return envelope
        }

        let recordsByPaneID = newestRecordsByPaneID(
            at: hookSessionsURL,
            fileManager: fileManager
        )
        guard !recordsByPaneID.isEmpty else {
            return envelope
        }

        var draftsByWindowID: [String: [PaneRestoreDraft]] = [:]
        for pane in panesNeedingDrafts {
            guard let record = recordsByPaneID[pane.paneID],
                  let draft = makeDraft(
                      from: record,
                      pane: pane,
                      snapshotSavedAt: envelope.savedAt,
                      fileManager: fileManager
                  )
            else {
                continue
            }
            draftsByWindowID[pane.windowID, default: []].append(draft)
        }

        guard !draftsByWindowID.isEmpty else {
            return envelope
        }

        var backfilled = envelope
        for (windowID, drafts) in draftsByWindowID {
            if let index = backfilled.restoreDraftWindows.firstIndex(where: { $0.windowID == windowID }) {
                backfilled.restoreDraftWindows[index].paneDrafts.append(contentsOf: drafts)
            } else {
                backfilled.restoreDraftWindows.append(
                    SessionRestoreDraftWindow(windowID: windowID, paneDrafts: drafts)
                )
            }
        }

        let rebuiltDraftCount = draftsByWindowID.values.reduce(0) { $0 + $1.count }
        sessionRestoreLogger.info(
            "Rebuilt \(rebuiltDraftCount, privacy: .public) Claude resume draft(s) from the hook session store"
        )
        return backfilled
    }

    private struct DraftlessPane {
        var paneID: String
        var windowID: String
        var workingDirectory: String?
    }

    private static func panesNeedingDrafts(in envelope: SessionRestoreEnvelope) -> [DraftlessPane] {
        let draftedPaneIDs = Set(
            envelope.restoreDraftWindows.flatMap { window in
                window.paneDrafts.map(\.paneID)
            }
        )

        return envelope.workspace.windows.flatMap { window in
            window.worklanes.flatMap { worklane in
                worklane.columns.flatMap { column in
                    column.panes.compactMap { pane -> DraftlessPane? in
                        guard !draftedPaneIDs.contains(pane.id) else {
                            return nil
                        }
                        return DraftlessPane(
                            paneID: pane.id,
                            windowID: window.id,
                            workingDirectory: pane.workingDirectory
                        )
                    }
                }
            }
        }
    }

    private static func makeDraft(
        from record: HookSessionRecord,
        pane: DraftlessPane,
        snapshotSavedAt: Date,
        fileManager: FileManager
    ) -> PaneRestoreDraft? {
        guard snapshotSavedAt.timeIntervalSince1970 - record.updatedAt <= maximumRecordAge else {
            return nil
        }
        guard hasLiveTranscript(record, fileManager: fileManager) else {
            return nil
        }

        let draft = PaneRestoreDraft(
            paneID: pane.paneID,
            kind: .agentResume,
            toolName: AgentTool.claudeCode.displayName,
            sessionID: record.sessionID,
            workingDirectory: record.cwd ?? pane.workingDirectory,
            // No process to point at: the agent this record describes died
            // with the last run of the app. `ClosedPaneRestoreHelpers` uses
            // the same sentinel, and nothing reads the field back.
            trackedPID: 0
        )
        guard AgentResumeCommandBuilder.command(for: draft) != nil else {
            return nil
        }
        return draft
    }

    /// The transcript proves the conversation still exists. Requiring the file
    /// to be named for the record's own session id is what ties the two
    /// together: a record pointing at some other session's transcript would
    /// otherwise pass a bare existence check while its own thread is gone.
    private static func hasLiveTranscript(
        _ record: HookSessionRecord,
        fileManager: FileManager
    ) -> Bool {
        guard let transcriptPath = record.transcriptPath else {
            return false
        }

        let expandedPath = NSString(string: transcriptPath).expandingTildeInPath
        let transcriptURL = URL(fileURLWithPath: expandedPath)
        guard transcriptURL.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(record.sessionID) == .orderedSame else {
            return false
        }

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: expandedPath, isDirectory: &isDirectory) else {
            return false
        }
        return !isDirectory.boolValue
    }

    // MARK: - Reading the hook file

    private struct HookSessionRecord {
        var sessionID: String
        var paneID: String
        var cwd: String?
        var transcriptPath: String?
        var updatedAt: TimeInterval
    }

    /// Parses with `JSONSerialization` rather than `Codable` so one malformed
    /// record costs only that record. `ClaudeHookSessionStore`'s own loader is
    /// deliberately not reused: it rewrites the file under a lock and would
    /// truncate a store it failed to decode.
    ///
    /// One record per pane, the most recently touched. A pane accumulates a
    /// record per `claude` invocation over its lifetime, and only the newest
    /// is the conversation the user left running; if that one fails the
    /// transcript or age check the pane gets no draft rather than an older
    /// thread it had already moved on from.
    private static func newestRecordsByPaneID(
        at url: URL,
        fileManager: FileManager
    ) -> [String: HookSessionRecord] {
        guard fileManager.fileExists(atPath: url.path) else {
            return [:]
        }
        guard let data = try? Data(contentsOf: url) else {
            sessionRestoreLogger.warning("Claude hook session store could not be read; skipping resume backfill")
            return [:]
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sessions = root["sessions"] as? [String: Any]
        else {
            sessionRestoreLogger.warning("Claude hook session store is not in the expected shape; skipping resume backfill")
            return [:]
        }

        var newestByPaneID: [String: HookSessionRecord] = [:]
        for value in sessions.values {
            guard let record = makeRecord(from: value) else {
                continue
            }
            if let existing = newestByPaneID[record.paneID], existing.updatedAt >= record.updatedAt {
                continue
            }
            newestByPaneID[record.paneID] = record
        }
        return newestByPaneID
    }

    private static func makeRecord(from value: Any) -> HookSessionRecord? {
        guard let fields = value as? [String: Any],
              let sessionID = trimmed(fields["sessionID"]),
              let paneID = trimmed(fields["paneIDRawValue"]),
              let updatedAt = fields["updatedAt"] as? TimeInterval
        else {
            return nil
        }

        return HookSessionRecord(
            sessionID: sessionID,
            paneID: paneID,
            cwd: trimmed(fields["cwd"]),
            transcriptPath: trimmed(fields["transcriptPath"]),
            updatedAt: updatedAt
        )
    }

    private static func trimmed(_ value: Any?) -> String? {
        guard let value = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty
        else {
            return nil
        }
        return value
    }
}
