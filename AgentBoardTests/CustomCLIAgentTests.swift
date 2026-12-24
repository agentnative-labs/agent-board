import Foundation
import Testing
@testable import AgentBoard

@MainActor
struct CustomCLIAgentTests {
    private let cwd = URL(fileURLWithPath: "/nonexistent-root/custom-project")
    private let home = URL(fileURLWithPath: "/nonexistent-home")
    private let entry = URL(fileURLWithPath: "/nonexistent-home/.local/bin/agent-cli")
    private let sessionID = "0b0c7f0e-1c2d-4e5f-8a9b-0c1d2e3f4a5b"

    private func makeConfig(sessionFile: String? = nil, activity: CustomAgentConfig.Activity = .ptyProgress) -> CustomAgentConfig {
        CustomAgentConfig(
            executable: "~/.local/bin/agent-cli",
            newSessionArguments: ["--session-id", "{sessionID}"],
            promptArguments: ["--", "{prompt}"],
            resumeArguments: ["--resume={sessionID}"],
            sessionFile: sessionFile,
            activity: activity
        )
    }

    private func makeAgent(config: CustomAgentConfig?, home: URL? = nil) -> CustomCLIAgent {
        let entry = entry
        return CustomCLIAgent(config: config, homeDirectory: home ?? self.home, runtime: { (CustomCLIRuntime.unversioned, entry) })
    }

    @Test func newSessionAppendsPromptArgumentsOnlyWithAPrompt() throws {
        let agent = makeAgent(config: makeConfig())
        let prompted = try agent.launchCommand(mode: .newSession(sessionID: sessionID, name: "Task", initialPrompt: "Fix it"), cwd: cwd)
        let bare = try agent.launchCommand(mode: .newSession(sessionID: sessionID, name: nil, initialPrompt: nil), cwd: cwd)

        #expect(prompted.command == AgentLaunchCommand(
            executable: entry,
            arguments: ["--session-id", sessionID, "--", "Fix it"],
            currentDirectory: cwd
        ))
        #expect(prompted.runtimeVersion == CustomCLIRuntime.unversioned)
        #expect(bare.command.arguments == ["--session-id", sessionID])
    }

    @Test func resumeRendersPlaceholderInsideAnArgument() throws {
        let command = try makeAgent(config: makeConfig()).launchCommand(mode: .resume(sessionID: sessionID), cwd: cwd).command
        #expect(command.arguments == ["--resume=\(sessionID)"])
    }

    @Test func promptIsNotRescannedForPlaceholders() throws {
        let command = try makeAgent(config: makeConfig())
            .launchCommand(mode: .newSession(sessionID: sessionID, name: nil, initialPrompt: "use {sessionID} and {x"), cwd: cwd).command
        #expect(command.arguments.last == "use {sessionID} and {x")
    }

    @Test func unknownPlaceholdersStayAsWritten() {
        #expect(CustomAgentConfig.render("a{unknown}b{", values: [:]) == "a{unknown}b{")
    }

    @Test func missingConfigIsNotReady() {
        #expect(throws: AgentAdapterError.runtimeNotReady) {
            try makeAgent(config: nil).launchCommand(mode: .resume(sessionID: sessionID), cwd: cwd)
        }
        #expect(makeAgent(config: nil).activitySource == .unavailable)
    }

    @Test func rejectsNonUUIDSessionIDs() {
        #expect(throws: AgentAdapterError.invalidSessionID("../x")) {
            try makeAgent(config: makeConfig()).launchCommand(mode: .resume(sessionID: "../x"), cwd: cwd)
        }
    }

    @Test func activityFollowsConfig() {
        #expect(makeAgent(config: makeConfig(activity: .ptyProgress)).activitySource == .ptyProgress)
        #expect(makeAgent(config: makeConfig(activity: .none)).activitySource == .unavailable)
    }

    @Test func decodesTheDocumentedFile() throws {
        let json = """
        {"executable": "~/.local/bin/agent-cli", "newSessionArguments": ["--session-id", "{sessionID}"],
         "promptArguments": ["--", "{prompt}"], "resumeArguments": ["--resume", "{sessionID}"],
         "sessionFile": "~/.local/state/agent-cli/sessions/{sessionID}.json", "activity": "ptyProgress"}
        """
        let config = try CustomAgentConfig.decode(Data(json.utf8))
        #expect(config.sessionFileURL(sessionID: sessionID, home: home)?.path
            == "/nonexistent-home/.local/state/agent-cli/sessions/\(sessionID).json")
        #expect(config.executableURL(home: home) == entry)
    }

    @Test func sessionFileExistsAndIsDeleted() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sessions = root.appendingPathComponent("sessions", isDirectory: true)
        let agent = makeAgent(config: makeConfig(sessionFile: "~/sessions/{sessionID}.json"), home: root)

        #expect(await agent.sessionExists(id: sessionID, cwd: cwd) == nil)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        #expect(await agent.sessionExists(id: sessionID, cwd: cwd) == false)
        #expect(agent.plannedSessionRemoval(id: sessionID, cwd: cwd) == nil)

        let file = sessions.appendingPathComponent("\(sessionID).json")
        try Data("{}".utf8).write(to: file)
        #expect(await agent.sessionExists(id: sessionID, cwd: cwd) == true)
        #expect(agent.plannedSessionRemoval(id: sessionID, cwd: cwd) != nil)

        try await agent.deleteSession(id: sessionID, cwd: cwd)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func withoutASessionFileTemplateExistenceIsUnknown() async {
        #expect(await makeAgent(config: makeConfig()).sessionExists(id: sessionID, cwd: cwd) == nil)
    }

    @Test func runtimeIsReadyOnlyWithAnExecutable() throws {
        let missing = CustomCLIRuntime(config: nil, homeDirectory: home, isExecutable: { _ in true })
        missing.refresh()
        #expect(missing.status == .missing)

        let absent = CustomCLIRuntime(config: makeConfig(), homeDirectory: home, isExecutable: { _ in false })
        absent.refresh()
        #expect(absent.status == .missing)

        let ready = CustomCLIRuntime(config: makeConfig(), homeDirectory: home, isExecutable: { $0 == entry })
        ready.refresh()
        #expect(ready.status == .ready(version: CustomCLIRuntime.unversioned))
        #expect(try ready.activeEntry().entry == entry)
    }
}
