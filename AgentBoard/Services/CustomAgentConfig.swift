import Foundation

/// The user's own CLI agent, read from `custom-agent.json` in AgentBoard's Application Support folder.
/// Arguments are templates; `{sessionID}` and `{prompt}` are replaced in a single pass, so a
/// prompt that contains a placeholder is passed through unchanged.
struct CustomAgentConfig: Codable, Equatable, Sendable {
    static let fileName = "custom-agent.json"
    static let sessionIDPlaceholder = "sessionID"
    static let promptPlaceholder = "prompt"
    private static let placeholderOpen: Character = "{"
    private static let placeholderClose: Character = "}"
    private static let homePrefix = "~/"

    /// Where the custom agent reports Working and Idle.
    enum Activity: String, Codable, Sendable {
        /// OSC 9;4 progress sequences on the terminal, like Pi.
        case ptyProgress
        case none
    }

    /// Absolute or `~/` path.
    let executable: String
    let newSessionArguments: [String]
    /// Appended to `newSessionArguments` only when the task has a prompt.
    let promptArguments: [String]
    let resumeArguments: [String]
    /// Absolute or `~/` path template of the session file; nil when AgentBoard cannot check or delete sessions.
    let sessionFile: String?
    let activity: Activity

    func newSessionArguments(sessionID: String, prompt: String?) -> [String] {
        let values = [Self.sessionIDPlaceholder: sessionID, Self.promptPlaceholder: prompt ?? ""]
        let prompted = prompt.map { _ in promptArguments } ?? []
        return (newSessionArguments + prompted).map { Self.render($0, values: values) }
    }

    func resumeArguments(sessionID: String) -> [String] {
        resumeArguments.map { Self.render($0, values: [Self.sessionIDPlaceholder: sessionID]) }
    }

    func sessionFileURL(sessionID: String, home: URL) -> URL? {
        sessionFile.map { Self.expand(Self.render($0, values: [Self.sessionIDPlaceholder: sessionID]), home: home) }
    }

    func executableURL(home: URL) -> URL {
        Self.expand(executable, home: home)
    }

    /// Unknown placeholders stay as written, so a literal brace in an argument survives.
    static func render(_ template: String, values: [String: String]) -> String {
        var result = ""
        var rest = template[...]
        while let open = rest.firstIndex(of: placeholderOpen),
              let close = rest[open...].firstIndex(of: placeholderClose) {
            result += rest[..<open]
            let key = String(rest[rest.index(after: open)..<close])
            result += values[key] ?? String(rest[open...close])
            rest = rest[rest.index(after: close)...]
        }
        return result + rest
    }

    static func decode(_ data: Data) throws -> CustomAgentConfig {
        try JSONDecoder().decode(CustomAgentConfig.self, from: data)
    }

    /// Nil when the file is absent; a file that does not decode is logged and also gives nil.
    static func load(from directory: URL) -> CustomAgentConfig? {
        let file = directory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: file) else { return nil }
        do {
            return try decode(data)
        } catch {
            Diagnostics.runtime.error("Ignoring \(fileName, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func expand(_ path: String, home: URL) -> URL {
        guard path.hasPrefix(homePrefix) else { return URL(fileURLWithPath: path) }
        return home.appendingPathComponent(String(path.dropFirst(homePrefix.count)))
    }
}
