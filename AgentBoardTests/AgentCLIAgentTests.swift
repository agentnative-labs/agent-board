import Foundation
import Testing
@testable import AgentBoard

@MainActor
struct AgentCLIAgentTests {
    private let cwd = URL(fileURLWithPath: "/nonexistent-root/agent-cli-project")
    private let home = URL(fileURLWithPath: "/nonexistent-home")
    private let entry = URL(fileURLWithPath: "/tmp/agent-cli-runtime/agent-cli")
    private let version = "0.1.2"
    private let sessionID = "0b0c7f0e-1c2d-4e5f-8a9b-0c1d2e3f4a5b"
    private let invalidID = "../x"

    @Test func newSessionPassesOnlyTheID() throws {
        let launch = try makeAgent().launchCommand(
            mode: .newSession(sessionID: sessionID, name: "Task", initialPrompt: nil),
            cwd: cwd
        )

        #expect(launch.command == AgentLaunchCommand(
            executable: entry,
            arguments: [AgentCLIAgent.sessionIDFlag, sessionID],
            currentDirectory: cwd
        ))
        #expect(launch.runtimeVersion == version)
    }

    @Test(arguments: ["Fix it", "-fix it", "--resume"])
    func promptIsLastAfterEndOfOptions(_ prompt: String) throws {
        let command = try makeAgent().launchCommand(
            mode: .newSession(sessionID: sessionID, name: "Task", initialPrompt: prompt),
            cwd: cwd
        ).command

        #expect(command.arguments == [AgentCLIAgent.sessionIDFlag, sessionID, AgentCLIAgent.endOfOptions, prompt])
    }

    @Test func agentProfileIsOneElementAfterTheID() throws {
        let command = try makeAgent().launchCommand(
            mode: .newSession(sessionID: sessionID, name: "Task", initialPrompt: nil, agentProfile: "architect"),
            cwd: cwd
        ).command

        #expect(command.arguments == [AgentCLIAgent.sessionIDFlag, sessionID, AgentCLIAgent.agentFlagPrefix + "architect"])
        #expect(command.environment.isEmpty)
    }

    @Test func agentProfileComesBeforeThePrompt() throws {
        let command = try makeAgent().launchCommand(
            mode: .newSession(sessionID: sessionID, name: "Task", initialPrompt: "Fix it", agentProfile: "architect"),
            cwd: cwd
        ).command

        #expect(command.arguments == [
            AgentCLIAgent.sessionIDFlag, sessionID, AgentCLIAgent.agentFlagPrefix + "architect", AgentCLIAgent.endOfOptions, "Fix it"
        ])
    }

    @Test func resumePassesOnlyTheID() throws {
        let command = try makeAgent().launchCommand(mode: .resume(sessionID: sessionID, agentProfile: "architect"), cwd: cwd).command

        #expect(command.arguments == [AgentCLIAgent.resumeFlag, sessionID])
    }

    @Test func invalidIDThrows() {
        let agent = makeAgent()
        #expect(throws: AgentAdapterError.invalidSessionID(invalidID)) {
            try agent.launchCommand(mode: .resume(sessionID: invalidID), cwd: cwd)
        }
        #expect(throws: AgentAdapterError.invalidSessionID(invalidID)) {
            try agent.launchCommand(mode: .newSession(sessionID: invalidID, name: nil, initialPrompt: nil), cwd: cwd)
        }
    }

    @Test func missingRuntimeIsNotReady() {
        let runtime = FakeAgentRuntime(status: .missing)
        let agent = AgentCLIAgent(sessionsDirectory: home, runtime: { try runtime.activeEntry() })

        #expect(throws: AgentAdapterError.runtimeNotReady) {
            try agent.launchCommand(mode: .resume(sessionID: sessionID), cwd: cwd)
        }
    }

    @Test func sessionIDsAreLowercasedUUIDs() {
        let id = makeAgent().makeSessionID()

        #expect(UUID(uuidString: id) != nil)
        #expect(id == id.lowercased())
    }

    @Test func activityComesFromTerminalProgress() {
        #expect(makeAgent().activitySource == .ptyProgress)
        #expect(!makeAgent().supportsConversation)
    }

    @Test func sessionExistsIsUnknownThenFalseThenTrue() async throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let agent = makeAgent(sessions: root)
        #expect(await agent.sessionExists(id: sessionID, cwd: cwd) == nil)

        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        #expect(await agent.sessionExists(id: sessionID, cwd: cwd) == false)

        try writeFile("\(sessionID).json", in: root)
        #expect(await agent.sessionExists(id: sessionID, cwd: cwd) == true)
    }

    @Test func plannedRemovalNamesTheFileOnlyWhenItExists() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let agent = makeAgent(sessions: root)
        #expect(agent.plannedSessionRemoval(id: sessionID, cwd: cwd) == nil)

        let file = try writeFile("\(sessionID).json", in: root)

        #expect(agent.plannedSessionRemoval(id: sessionID, cwd: cwd) == ProjectPathService.abbreviated(file))
        #expect(agent.plannedSessionRemoval(id: invalidID, cwd: cwd) == nil)
    }

    @Test func deleteRemovesOnlyTheSessionFile() async throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let agent = makeAgent(sessions: root)
        let file = try writeFile("\(sessionID).json", in: root)
        let other = try writeFile("\(UUID().uuidString.lowercased()).json", in: root)
        let sibling = try writeFile("\(sessionID).txt", in: root)

        try await agent.deleteSession(id: sessionID, cwd: cwd)

        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(FileManager.default.fileExists(atPath: other.path))
        #expect(FileManager.default.fileExists(atPath: sibling.path))
    }

    @Test func deleteIgnoresANonUUIDID() async throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let agent = makeAgent(sessions: root)
        let file = try writeFile("notes.json", in: root)

        try await agent.deleteSession(id: "notes", cwd: cwd)

        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func readsSummaryAndTranscriptOfAnExistingFile() async throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let agent = makeAgent(sessions: root)
        try writeFile("\(sessionID).json", in: root, contents: #"{"version":1,"messages":[{"role":"user","content":"Hi"}]}"#)

        #expect(await agent.readSessionSummary(id: sessionID, cwd: cwd)?.lastUserText == "Hi")
        #expect(await agent.readSessionTranscript(id: sessionID, cwd: cwd)?.messages.map(\.text) == ["Hi"])
    }

    @Test func missingFileAndNonUUIDIDReadNothing() async throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let agent = makeAgent(sessions: root)
        try writeFile("notes.json", in: root)

        for id in [sessionID, "notes"] {
            #expect(await agent.readSessionSummary(id: id, cwd: cwd) == nil)
            #expect(await agent.readSessionTranscript(id: id, cwd: cwd) == nil)
        }
    }

    @Test func unsupportedVersionReadsNothing() async throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let agent = makeAgent(sessions: root)
        try writeFile("\(sessionID).json", in: root, contents: #"{"version":2,"messages":[]}"#)

        #expect(await agent.readSessionSummary(id: sessionID, cwd: cwd) == nil)
        #expect(await agent.readSessionTranscript(id: sessionID, cwd: cwd) == nil)
    }

    @Test func defaultSessionsDirectoryFollowsAnAbsoluteStateHome() {
        let fallback = "/nonexistent-home/.local/state/agent-cli/sessions"
        func path(_ environment: [String: String]) -> String {
            AgentCLIAgent.defaultSessionsDirectory(environment: environment, home: home).path
        }

        #expect(path([:]) == fallback)
        #expect(path([AgentCLIAgent.stateHomeKey: "/state"]) == "/state/agent-cli/sessions")
        #expect(path([AgentCLIAgent.stateHomeKey: ""]) == fallback)
        #expect(path([AgentCLIAgent.stateHomeKey: "relative/state"]) == fallback)
    }

    private func makeAgent(sessions: URL? = nil) -> AgentCLIAgent {
        let (version, entry) = (version, entry)
        return AgentCLIAgent(sessionsDirectory: sessions ?? home, runtime: { (version, entry) })
    }

    private func makeRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("agentboard-agent-cli-\(UUID().uuidString)", isDirectory: true)
    }

    @discardableResult
    private func writeFile(_ name: String, in directory: URL, contents: String = "{}") throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(name)
        try Data(contents.utf8).write(to: file)
        return file
    }
}
