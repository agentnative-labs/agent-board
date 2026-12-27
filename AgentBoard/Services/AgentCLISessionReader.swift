import Foundation

enum AgentCLISessionReaderError: Error, Equatable {
    case unsupportedVersion(Int)
    case notASessionDocument
}

/// Reads agent-cli's session JSON into a `SessionSummary` or `SessionTranscript`. Read-only: the file belongs to agent-cli.
enum AgentCLISessionReader {
    /// Must match `FormatVersion` in agent-cli's internal/session/session.go.
    static let supportedVersion = 1
    /// Reported for a `version` that is not an integer, which has no number to report.
    static let nonIntegerVersion = -1

    private enum Key {
        static let version = "version"
        static let agent = "agent"
        static let model = "model"
        static let title = "title"
        static let updated = "updated"
        static let usage = "usage"
        static let promptTokens = "prompt_tokens"
        static let completionTokens = "completion_tokens"
        static let totalTokens = "total_tokens"
        static let messages = "messages"
        static let role = "role"
        static let content = "content"
        static let toolCalls = "tool_calls"
        static let function = "function"
        static let name = "name"
        static let arguments = "arguments"
        static let path = "path"
        static let time = "time"
    }

    // agent-cli never saves the user messages its loop adds, so every saved user message is the user's.
    private enum MessageRole {
        static let user = "user"
        static let assistant = "assistant"
    }

    private enum FileTool {
        static let write = "write"
        static let edit = "edit"
        static let image = "image"
    }

    /// The argument that holds the target path, per file-writing tool.
    private static let pathKeyByTool: [String: String] = [
        FileTool.write: Key.path,
        FileTool.edit: Key.path,
        FileTool.image: Key.path
    ]

    // Go drops the fraction when it is zero.
    private static let plainTimestampOptions: ISO8601DateFormatter.Options = [.withInternetDateTime]

    static func read(file: URL) throws -> SessionSummary {
        try read(try Data(contentsOf: file))
    }

    static func read(_ data: Data) throws -> SessionSummary {
        let session = try document(data)
        var summary = SessionSummary()
        summary.name = nonEmpty(session[Key.title])
        summary.model = nonEmpty(session[Key.model])
        // The built-in agent is stored too, but it is not a profile worth showing.
        summary.agentProfile = nonEmpty(session[Key.agent]).flatMap { $0 == AgentCLIAgent.builtinAgentName ? nil : $0 }
        summary.lastActivity = date(in: session, Key.updated)
        // The last request's figures, which is all agent-cli stores.
        if let usage = session[Key.usage] as? [String: Any] {
            summary.usage.input = int(usage[Key.promptTokens])
            summary.usage.output = int(usage[Key.completionTokens])
            summary.usage.total = int(usage[Key.totalTokens])
        }
        var lastReply: [String: Any] = [:]
        for message in messages(of: session) {
            let text = message[Key.content] as? String
            switch message[Key.role] as? String {
            case MessageRole.user:
                summary.turnCount += 1
                summary.lastUserText = text
            case MessageRole.assistant:
                summary.assistantMessageCount += 1
                if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    summary.lastAssistantText = text
                    lastReply = message
                }
            default:
                break
            }
        }
        summary.lastAssistantAt = date(in: lastReply, Key.time)
        return summary
    }

    static func transcript(file: URL) throws -> SessionTranscript {
        try transcript(try Data(contentsOf: file))
    }

    static func transcript(_ data: Data) throws -> SessionTranscript {
        var transcript = SessionTranscript()
        for message in messages(of: try document(data)) {
            let text = message[Key.content] as? String ?? ""
            switch message[Key.role] as? String {
            case MessageRole.user:
                transcript.append(.user, text: text, timestamp: date(in: message, Key.time))
            case MessageRole.assistant:
                transcript.append(.assistant, text: text, timestamp: date(in: message, Key.time))
                noteChangedFiles(of: message, to: &transcript)
            default:
                break
            }
        }
        return transcript
    }

    private static func document(_ data: Data) throws -> [String: Any] {
        guard let session = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AgentCLISessionReaderError.notASessionDocument
        }
        let version = session[Key.version].map(integerVersion) ?? supportedVersion
        guard version != nonIntegerVersion, version <= supportedVersion else {
            throw AgentCLISessionReaderError.unsupportedVersion(version)
        }
        return session
    }

    private static func integerVersion(_ value: Any) -> Int {
        // JSON booleans bridge to Int as well.
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else {
            return nonIntegerVersion
        }
        return number as? Int ?? nonIntegerVersion
    }

    private static func messages(of session: [String: Any]) -> [[String: Any]] {
        objects(session[Key.messages])
    }

    // Element by element, so one null or stray value does not discard the whole array.
    private static func objects(_ value: Any?) -> [[String: Any]] {
        (value as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
    }

    private static func noteChangedFiles(of message: [String: Any], to transcript: inout SessionTranscript) {
        for call in objects(message[Key.toolCalls]) {
            guard let function = call[Key.function] as? [String: Any],
                  let name = function[Key.name] as? String,
                  let pathKey = pathKeyByTool[name],
                  let arguments = function[Key.arguments] as? String,
                  let decoded = (try? JSONSerialization.jsonObject(with: Data(arguments.utf8))) as? [String: Any],
                  let path = decoded[pathKey] as? String
            else { continue }
            transcript.noteChangedFile(path)
        }
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        (value as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func int(_ value: Any?) -> Int {
        (value as? NSNumber)?.intValue ?? 0
    }

    private static func date(in object: [String: Any], _ key: String) -> Date? {
        (object[key] as? String).flatMap(date(from:))
    }

    private static func date(from string: String) -> Date? {
        if let date = ISO8601Format.date(from: string) {
            return date
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = plainTimestampOptions
        return formatter.date(from: string)
    }
}
