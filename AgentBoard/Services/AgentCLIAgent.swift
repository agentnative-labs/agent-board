import Foundation

/// agent-cli: user-installed native binary, one JSON file per session under its XDG state directory.
struct AgentCLIAgent: AgentAdapter {
    static let sessionIDFlag = "--session-id"
    static let resumeFlag = "--resume"
    static let endOfOptions = "--"
    /// One element with its value, so a name starting with `-` is not read as another flag.
    static let agentFlagPrefix = "--agent="
    /// Must match `DefaultName` in agent-cli's internal/agent/definition.go.
    static let builtinAgentName = "default"
    static let stateHomeKey = "XDG_STATE_HOME"
    private static let defaultStateRelativePath = ".local/state"
    private static let sessionsRelativePath = "agent-cli/sessions"
    private static let sessionFileExtension = "json"
    private static let absolutePathPrefix = "/"

    let kind = AgentKind.agentCLI
    let activitySource = AgentActivitySource.ptyProgress
    private let sessionsDirectory: URL
    /// Read at launch so a binary found after startup applies to the next session.
    private let runtime: @MainActor @Sendable () throws -> (version: String, entry: URL)

    init(
        sessionsDirectory: URL,
        runtime: @escaping @MainActor @Sendable () throws -> (version: String, entry: URL)
    ) {
        self.sessionsDirectory = sessionsDirectory
        self.runtime = runtime
    }

    /// Mirrors agent-cli, which ignores a relative `XDG_STATE_HOME`; `environment` must be the one its process gets.
    static func defaultSessionsDirectory(
        environment: [String: String],
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        let stateHome = environment[stateHomeKey]
            .flatMap { $0.hasPrefix(absolutePathPrefix) ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? home.appendingPathComponent(defaultStateRelativePath, isDirectory: true)
        return stateHome.appendingPathComponent(sessionsRelativePath, isDirectory: true)
    }

    func makeSessionID() -> String {
        UUID().uuidString.lowercased()
    }

    func prepareSession(id: String, title: String, cwd: URL) async throws {}

    @MainActor
    func launchCommand(mode: AgentLaunchMode, cwd: URL) throws -> (command: AgentLaunchCommand, runtimeVersion: String) {
        try validate(mode.sessionID)
        let arguments = switch mode {
        case .newSession(let sessionID, _, let initialPrompt, let agentProfile):
            // The prompt stays last, after `--`, so a leading `-` is not read as an option.
            [Self.sessionIDFlag, sessionID]
                + (agentProfile.map { [Self.agentFlagPrefix + $0] } ?? [])
                + (initialPrompt.map { [Self.endOfOptions, $0] } ?? [])
        // agent-cli stores the agent in the session file and resumes with it.
        case .resume(let sessionID, _):
            [Self.resumeFlag, sessionID]
        }
        let active: (version: String, entry: URL)
        do {
            active = try runtime()
        } catch PiRuntimeManagerError.noActiveVersion {
            throw AgentAdapterError.runtimeNotReady
        }
        return (AgentLaunchCommand(executable: active.entry, arguments: arguments, currentDirectory: cwd), active.version)
    }

    /// Advisory: a missing sessions directory means "unknown" and agent-cli decides.
    func sessionExists(id: String, cwd: URL) async -> Bool? {
        let sessionsDirectory = sessionsDirectory
        return await Task.detached(priority: .utility) {
            guard ProjectPathService.exists(sessionsDirectory) else { return nil }
            return existingSessionFile(id: id) != nil
        }.value
    }

    func plannedSessionRemoval(id: String, cwd: URL) -> String? {
        existingSessionFile(id: id).map(ProjectPathService.abbreviated)
    }

    func deleteSession(id: String, cwd: URL) async throws {
        guard let file = existingSessionFile(id: id) else { return }
        try FileManager.default.removeItem(at: file)
    }

    func readSessionSummary(id: String, cwd: URL) async -> SessionSummary? {
        await readSessionFile(id: id) { try AgentCLISessionReader.read(file: $0) }
    }

    func readSessionTranscript(id: String, cwd: URL) async -> SessionTranscript? {
        await readSessionFile(id: id) { try AgentCLISessionReader.transcript(file: $0) }
    }

    private func readSessionFile<Content: Sendable>(
        id: String,
        read: @escaping @Sendable (URL) throws -> Content
    ) async -> Content? {
        await Task.detached(priority: .utility) {
            guard let file = existingSessionFile(id: id) else { return nil }
            do {
                return try read(file)
            } catch AgentCLISessionReaderError.unsupportedVersion(let version) {
                Diagnostics.runtime.error("Unsupported agent-cli session version \(version, privacy: .public) for \(id, privacy: .public)")
                return nil
            } catch {
                return nil
            }
        }.value
    }

    private func existingSessionFile(id: String) -> URL? {
        guard UUID(uuidString: id) != nil else { return nil }
        // agent-cli stores ids lower-cased.
        let file = sessionsDirectory
            .appendingPathComponent(id.lowercased())
            .appendingPathExtension(Self.sessionFileExtension)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    private func validate(_ id: String) throws {
        guard UUID(uuidString: id) != nil else {
            throw AgentAdapterError.invalidSessionID(id)
        }
    }
}
