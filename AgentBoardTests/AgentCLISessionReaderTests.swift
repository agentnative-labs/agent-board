import Foundation
import Testing
@testable import AgentBoard

struct AgentCLISessionReaderTests {
    private let updated = "2026-03-04T05:06:07Z"

    @Test func mapsTheSummary() throws {
        let summary = try AgentCLISessionReader.read(try data([
            "version": 1,
            "title": "Fix the parser",
            "model": "provider/model-x",
            "agent": "architect",
            "updated": updated,
            "usage": ["prompt_tokens": 100, "completion_tokens": 20, "total_tokens": 120],
            "messages": [
                user("First"),
                assistant("Working"),
                user("Second"),
                assistant("Done"),
                assistant("  \n", calls: [call("write", #"{"path":"a.txt"}"#)]),
                ["role": "tool", "content": "wrote a.txt", "tool_call_id": "1"]
            ]
        ]))

        #expect(summary == SessionSummary(
            name: "Fix the parser",
            lastAssistantText: "Done",
            lastAssistantAt: nil,
            lastUserText: "Second",
            turnCount: 2,
            assistantMessageCount: 3,
            model: "provider/model-x",
            agentProfile: "architect",
            usage: SessionSummary.Usage(input: 100, output: 20, total: 120),
            lastActivity: ISO8601DateFormatter().date(from: updated)
        ))
    }

    @Test func emptyFieldsAndMissingUsageStayEmpty() throws {
        let summary = try AgentCLISessionReader.read(try data(["title": "", "model": "", "agent": "", "messages": []]))

        #expect(summary == SessionSummary())
    }

    // The date parser keeps milliseconds.
    @Test(arguments: [
        ("2026-03-04T05:06:07Z", 0),
        ("2026-03-04T05:06:07.123456789Z", 123),
        ("2026-03-04T08:06:07.1234+03:00", 123)
    ])
    func readsUpdatedWithAndWithoutFraction(_ value: String, milliseconds: Int) throws {
        let whole = try #require(ISO8601DateFormatter().date(from: updated))

        let activity = try #require(try AgentCLISessionReader.read(try data(["updated": value])).lastActivity)

        #expect(Int((activity.timeIntervalSince(whole) * 1000).rounded()) == milliseconds)
    }

    @Test func builtinAgentIsNotAProfile() throws {
        #expect(try AgentCLISessionReader.read(try data(["agent": "default"])).agentProfile == nil)
        #expect(try AgentCLISessionReader.read(try data(["agent": "reviewer"])).agentProfile == "reviewer")
    }

    @Test func nonObjectMessagesAreSkipped() throws {
        let file = try data(["messages": [user("Question"), NSNull(), "stray", assistant("Answer")]])

        let summary = try AgentCLISessionReader.read(file)

        #expect(summary.turnCount == 1)
        #expect(summary.lastAssistantText == "Answer")
        #expect(try AgentCLISessionReader.transcript(file).messages.map(\.text) == ["Question", "Answer"])
    }

    @Test func nonObjectToolCallsAreSkipped() throws {
        let calls: [Any] = [call("write", #"{"path":"a.swift"}"#), NSNull(), 7, call("edit", #"{"path":"b.swift"}"#)]

        let transcript = try AgentCLISessionReader.transcript(try data(["messages": [
            ["role": "assistant", "content": "", "tool_calls": calls]
        ]]))

        #expect(transcript.changedFiles == ["a.swift", "b.swift"])
    }

    @Test(arguments: ["\"2\"", "\"1\"", "1.5", "true", "null"])
    func nonIntegerVersionThrows(_ version: String) {
        let file = Data("{\"version\":\(version),\"messages\":[]}".utf8)
        let error = AgentCLISessionReaderError.unsupportedVersion(AgentCLISessionReader.nonIntegerVersion)

        #expect(throws: error) { try AgentCLISessionReader.read(file) }
        #expect(throws: error) { try AgentCLISessionReader.transcript(file) }
    }

    @Test func readsDoubleTokenCounts() throws {
        let file = Data(#"{"usage":{"prompt_tokens":100.0,"completion_tokens":2e1,"total_tokens":120.0}}"#.utf8)

        #expect(try AgentCLISessionReader.read(file).usage == SessionSummary.Usage(input: 100, output: 20, total: 120))
    }

    @Test func blankUserMessageCountsAsATurnOnly() throws {
        let file = try data(["messages": [user(" \n")]])

        #expect(try AgentCLISessionReader.read(file).turnCount == 1)
        #expect(try AgentCLISessionReader.transcript(file).messages.isEmpty)
    }

    @Test func replyWithTextAndToolCallIsKeptWithItsFile() throws {
        let transcript = try AgentCLISessionReader.transcript(try data(["messages": [
            assistant("Writing it", calls: [call("write", #"{"path":"a.swift"}"#)])
        ]]))

        #expect(transcript.messages == [SessionTranscript.Message(role: .assistant, text: "Writing it", timestamp: nil)])
        #expect(transcript.changedFiles == ["a.swift"])
    }

    @Test func readsMessageTimes() throws {
        let asked = "2026-03-04T05:00:00Z"
        let replied = "2026-03-04T05:01:00Z"
        let file = try data(["messages": [
            user("Question").merging(["time": asked]) { $1 },
            assistant("Answer").merging(["time": replied]) { $1 },
            assistant("", calls: [call("read", "{}")]).merging(["time": updated]) { $1 }
        ]])
        let formatter = ISO8601DateFormatter()

        #expect(try AgentCLISessionReader.read(file).lastAssistantAt == formatter.date(from: replied))
        #expect(try AgentCLISessionReader.transcript(file).messages.map(\.timestamp)
            == [formatter.date(from: asked), formatter.date(from: replied)])
    }

    @Test func untimedLastReplyHasNoReplyTime() throws {
        let file = try data(["messages": [
            assistant("Earlier").merging(["time": updated]) { $1 },
            assistant("Latest")
        ]])

        #expect(try AgentCLISessionReader.read(file).lastAssistantAt == nil)
        #expect(try AgentCLISessionReader.transcript(file).messages.last?.timestamp == nil)
    }

    @Test func unreadableMessageTimeKeepsTheMessage() throws {
        let file = try data(["messages": [
            user("Question").merging(["time": "yesterday"]) { $1 },
            assistant("Answer").merging(["time": 1_767_000_000]) { $1 }
        ]])

        #expect(try AgentCLISessionReader.read(file).lastAssistantAt == nil)
        #expect(try AgentCLISessionReader.transcript(file).messages == [
            SessionTranscript.Message(role: .user, text: "Question", timestamp: nil),
            SessionTranscript.Message(role: .assistant, text: "Answer", timestamp: nil)
        ])
    }

    // Raw JSON, so the number reaches the reader written as a double.
    @Test func integralDoubleVersionReadsAsAnInteger() throws {
        let supported = Data(#"{"version":1.0,"messages":[{"role":"user","content":"Hi"}]}"#.utf8)
        let newer = Data(#"{"version":2.0,"messages":[]}"#.utf8)

        #expect(try AgentCLISessionReader.read(supported).turnCount == 1)
        #expect(throws: AgentCLISessionReaderError.unsupportedVersion(2)) { try AgentCLISessionReader.read(newer) }
        #expect(throws: AgentCLISessionReaderError.unsupportedVersion(2)) { try AgentCLISessionReader.transcript(newer) }
    }

    @Test func newerVersionThrows() throws {
        let file = try data(["version": 2, "messages": []])

        #expect(throws: AgentCLISessionReaderError.unsupportedVersion(2)) { try AgentCLISessionReader.read(file) }
        #expect(throws: AgentCLISessionReaderError.unsupportedVersion(2)) { try AgentCLISessionReader.transcript(file) }
    }

    @Test func missingVersionReads() throws {
        #expect(try AgentCLISessionReader.read(try data(["messages": [user("Hi")]])).turnCount == 1)
    }

    @Test(arguments: ["{\"version\":1,", "[]", ""])
    func malformedDocumentThrows(_ text: String) {
        #expect(throws: (any Error).self) { try AgentCLISessionReader.read(Data(text.utf8)) }
        #expect(throws: (any Error).self) { try AgentCLISessionReader.transcript(Data(text.utf8)) }
    }

    @Test func transcriptKeepsTypedAndRepliedTextInOrder() throws {
        let transcript = try AgentCLISessionReader.transcript(try data(["messages": [
            user("Question"),
            assistant("", calls: [call("read", #"{"path":"read.txt"}"#)]),
            ["role": "tool", "content": "output", "tool_call_id": "1"],
            assistant("Answer"),
            user("Thanks")
        ]]))

        #expect(transcript.messages == [
            SessionTranscript.Message(role: .user, text: "Question", timestamp: nil),
            SessionTranscript.Message(role: .assistant, text: "Answer", timestamp: nil),
            SessionTranscript.Message(role: .user, text: "Thanks", timestamp: nil)
        ])
        #expect(transcript.changedFiles.isEmpty)
    }

    @Test func changedFilesAreDeduplicatedAndBadArgumentsIgnored() throws {
        let transcript = try AgentCLISessionReader.transcript(try data(["messages": [
            assistant("", calls: [
                call("edit", #"{"path":"b.swift"}"#),
                call("write", #"{"path":"a.swift"}"#),
                call("write", "{not json"),
                call("edit", #"{"file_path":"other.swift"}"#),
                call("bash", #"{"path":"shell.swift"}"#)
            ]),
            assistant("", calls: [
                call("edit", #"{"path":"b.swift"}"#),
                call("image", #"{"path":"c.png","reference":"ref.png"}"#)
            ])
        ]]))

        #expect(transcript.changedFiles == ["b.swift", "a.swift", "c.png"])
    }

    private func data(_ session: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: session)
    }

    private func user(_ content: String) -> [String: Any] {
        ["role": "user", "content": content]
    }

    private func assistant(_ content: String, calls: [[String: Any]] = []) -> [String: Any] {
        ["role": "assistant", "content": content, "tool_calls": calls]
    }

    private func call(_ name: String, _ arguments: String) -> [String: Any] {
        ["id": "1", "type": "function", "function": ["name": name, "arguments": arguments]]
    }
}
