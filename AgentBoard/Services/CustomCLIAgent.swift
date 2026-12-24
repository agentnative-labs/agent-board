import Foundation

/// A user-described CLI (`custom-agent.json`). Registered even without a config so tasks that already
/// use it report "not installed" instead of crashing the registry lookup.
struct CustomCLIAgent: AgentAdapter {
    let kind = AgentKind.custom
    let activitySource: AgentActivitySource
    private let config: CustomAgentConfig?
    private let homeDirectory: URL
    /// Read at launch so an executable that appears after startup applies to the next session.
    private let runtime: @MainActor @Sendable () throws -> (version: String, entry: URL)

    init(
        config: CustomAgentConfig?,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        runtime: @escaping @MainActor @Sendable () throws -> (version: String, entry: URL)
    ) {
        self.config = config
        self.homeDirectory = homeDirectory
        self.runtime = runtime
        activitySource = switch config?.activity {
        case .ptyProgress: .ptyProgress
        case .some(.none), nil: .unavailable
        }
    }

    func makeSessionID() -> String {
        UUID().uuidString.lowercased()
    }

    func prepareSession(id: String, title: String, cwd: URL) async throws {}

    @MainActor
    func launchCommand(mode: AgentLaunchMode, cwd: URL) throws -> (command: AgentLaunchCommand, runtimeVersion: String) {
        guard let config else { throw AgentAdapterError.runtimeNotReady }
        try validate(mode.sessionID)
        let arguments = switch mode {
        case .newSession(let sessionID, _, let initialPrompt, _):
            config.newSessionArguments(sessionID: sessionID, prompt: initialPrompt)
        case .resume(let sessionID, _):
            config.resumeArguments(sessionID: sessionID)
        }
        let active: (version: String, entry: URL)
        do {
            active = try runtime()
        } catch PiRuntimeManagerError.noActiveVersion {
            throw AgentAdapterError.runtimeNotReady
        }
        return (AgentLaunchCommand(executable: active.entry, arguments: arguments, currentDirectory: cwd), active.version)
    }

    /// Unknown without a session file template, or while its folder does not exist yet.
    func sessionExists(id: String, cwd: URL) async -> Bool? {
        guard let file = config?.sessionFileURL(sessionID: id, home: homeDirectory) else { return nil }
        return await Task.detached(priority: .utility) {
            guard ProjectPathService.exists(file.deletingLastPathComponent()) else { return nil }
            return FileManager.default.fileExists(atPath: file.path)
        }.value
    }

    func plannedSessionRemoval(id: String, cwd: URL) -> String? {
        existingSessionFile(id: id).map(ProjectPathService.abbreviated)
    }

    func deleteSession(id: String, cwd: URL) async throws {
        guard let file = existingSessionFile(id: id) else { return }
        try FileManager.default.removeItem(at: file)
    }

    func readSessionSummary(id: String, cwd: URL) async -> SessionSummary? { nil }

    func readSessionTranscript(id: String, cwd: URL) async -> SessionTranscript? { nil }

    private func existingSessionFile(id: String) -> URL? {
        guard UUID(uuidString: id) != nil,
              let file = config?.sessionFileURL(sessionID: id, home: homeDirectory),
              FileManager.default.fileExists(atPath: file.path) else { return nil }
        return file
    }

    private func validate(_ id: String) throws {
        guard UUID(uuidString: id) != nil else {
            throw AgentAdapterError.invalidSessionID(id)
        }
    }
}
