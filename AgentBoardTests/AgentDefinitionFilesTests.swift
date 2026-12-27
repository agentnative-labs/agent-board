import Foundation
import Testing
@testable import AgentBoard

struct AgentDefinitionFilesTests {
    private let file = URL(fileURLWithPath: "/nonexistent-root/helper.md")

    @Test func nameComesFromTheFrontmatter() {
        let text = "---\ndescription: Talks to the user.\nname: architect\nmodel: opus\n---\n\nname: not this one\n"
        #expect(AgentDefinitionFiles.frontmatterName(in: text) == "architect")
    }

    @Test func quotesAndCarriageReturnsAreStripped() {
        #expect(AgentDefinitionFiles.frontmatterName(in: "---\r\nname: \"reviewer\"\r\n---\r\n") == "reviewer")
    }

    @Test func noFrontmatterOrNoNameGivesNil() {
        #expect(AgentDefinitionFiles.frontmatterName(in: "name: architect\n") == nil)
        #expect(AgentDefinitionFiles.frontmatterName(in: "---\ndescription: x\n---\nname: architect\n") == nil)
        #expect(AgentDefinitionFiles.frontmatterName(in: "---\nname:\n---\n") == nil)
    }

    @Test func namesMergeHomeAndProjectAndSkipOtherFiles() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let directories = try makeDirectories(.claudeCode, in: root)
        try write("---\nname: architect\n---\n", to: directories[0], "a.md")
        try write("---\nname: ignored\n---\n", to: directories[0], "notes.txt")
        try write("---\nname: local-helper\n---\n", to: directories[1], "helper.md")
        try write("No frontmatter.\n", to: directories[1], "unnamed.md")

        #expect(AgentDefinitionFiles.claudeCode.names(in: directories) == ["architect", "local-helper"])
    }

    @Test func missingDirectoriesGiveNoNames() {
        let missing = URL(fileURLWithPath: "/nonexistent-root/\(UUID().uuidString)")
        let definitions = AgentDefinitionFiles.claudeCode
        #expect(definitions.names(in: definitions.directories(cwd: missing, home: missing)).isEmpty)
    }

    @Test(arguments: [
        ("---\nname: reviewer\n---\n", "reviewer"),
        ("---\nname: reviewer   # optional; defaults to the file name\n---\n", "reviewer"),
        ("---\nname: \"reviewer\" # quoted\n---\n", "reviewer"),
        ("---\nname:\n---\n", "helper"),
        ("---\nname: # unset\n---\n", "helper"),
        ("---\ndescription: x\n---\nname: reviewer\n", "helper"),
        ("Prompt only.\n", "helper"),
        ("---\nname: \"team #1\"\n---\n", "team #1"),
        ("---\nname: 'team #1' # quoted\n---\n", "team #1"),
        ("---\nname: architect\t# note\n---\n", "architect"),
        ("---\nname: architect # note\n---\n", "architect"),
        ("---\nmetadata:\n  name: nested\nname: reviewer\n---\n", "reviewer"),
        ("---\nmetadata:\n  name: nested\n---\n", "helper")
    ])
    func agentCLINameFallsBackToTheFileName(_ text: String, name: String) {
        #expect(AgentDefinitionFiles.agentCLI.name(of: file, definition: text) == name)
    }

    @Test func agentCLIReadsUserAndProjectAgentsAndKnowsTheBuiltin() throws {
        let root = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let definitions = AgentDefinitionFiles.agentCLI
        let directories = try makeDirectories(definitions, in: root)
        #expect(directories.map(\.path) == ["home", "project"].map { root.appendingPathComponent("\($0)/.agents/agents").path })
        try write("---\nname: architect\n---\n", to: directories[0], "a.md")
        try write("Prompt only.\n", to: directories[1], "local-helper.md")
        try write("Not an agent.\n", to: directories[1], "notes.txt")

        #expect(definitions.names(in: directories) == ["architect", "local-helper", AgentCLIAgent.builtinAgentName])
    }

    @Test func agentCLIBuiltinIsFoundWithoutAnyDirectory() {
        let missing = URL(fileURLWithPath: "/nonexistent-root/\(UUID().uuidString)")
        let definitions = AgentDefinitionFiles.agentCLI
        #expect(definitions.names(in: definitions.directories(cwd: missing, home: missing)) == [AgentCLIAgent.builtinAgentName])
    }

    private func makeRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    private func makeDirectories(_ definitions: AgentDefinitionFiles, in root: URL) throws -> [URL] {
        let directories = definitions.directories(
            cwd: root.appendingPathComponent("project", isDirectory: true),
            home: root.appendingPathComponent("home", isDirectory: true)
        )
        for directory in directories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directories
    }

    private func write(_ text: String, to directory: URL, _ name: String) throws {
        try text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
}
