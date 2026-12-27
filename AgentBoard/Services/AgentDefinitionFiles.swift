import Foundation

/// Reads the agent names a tool finds as files: `~/<relative path>/*.md` and `<cwd>/<relative path>/*.md`.
/// Some agents (built-ins, plugins) are not files, so a name missing here is a warning, never a refusal.
struct AgentDefinitionFiles: Sendable {
    enum Naming: Sendable {
        /// Claude Code: a file without a `name` field defines no agent.
        case frontmatter
        /// agent-cli: the file name without extension stands in for a missing or empty `name`.
        case frontmatterOrFileName
    }

    static let claudeCode = AgentDefinitionFiles(agentsRelativePath: ".claude/agents", naming: .frontmatter, builtinNames: [])
    static let agentCLI = AgentDefinitionFiles(
        agentsRelativePath: ".agents/agents",
        naming: .frontmatterOrFileName,
        builtinNames: [AgentCLIAgent.builtinAgentName]
    )

    /// Nil for a kind that cannot start as a named agent.
    static func forKind(_ kind: AgentKind) -> AgentDefinitionFiles? {
        switch kind {
        case .claudeCode: claudeCode
        case .agentCLI: agentCLI
        case .pi, .opencode, .custom: nil
        }
    }

    private static let definitionExtension = "md"
    private static let frontmatterDelimiter = "---"
    private static let nameKey = "name:"
    private static let commentMarker = "#"
    /// YAML starts a comment at a `#` preceded by any whitespace.
    private static var inlineComment: Regex<Substring> { /\s#/ }
    private static let quoteCharacters = CharacterSet(charactersIn: "\"'")

    private let agentsRelativePath: String
    private let naming: Naming
    private let builtinNames: Set<String>

    func directories(cwd: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        [home, cwd].map { $0.appendingPathComponent(agentsRelativePath, isDirectory: true) }
    }

    /// Blocking file reads; call off the main actor.
    func names(in directories: [URL]) -> Set<String> {
        let fileManager = FileManager.default
        var names = builtinNames
        for directory in directories {
            guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { continue }
            for file in files where file.pathExtension == Self.definitionExtension {
                guard let text = try? String(contentsOf: file, encoding: .utf8), let name = name(of: file, definition: text) else { continue }
                names.insert(name)
            }
        }
        return names
    }

    func name(of file: URL, definition text: String) -> String? {
        switch naming {
        case .frontmatter:
            Self.frontmatterName(in: text)
        case .frontmatterOrFileName:
            // A line-based read of the top-level `name` key, not a YAML parser; enough for a warning.
            Self.frontmatterName(in: text, topLevelWithComments: true) ?? file.deletingPathExtension().lastPathComponent
        }
    }

    /// The `name` field of the leading YAML frontmatter, or nil when there is none.
    static func frontmatterName(in text: String, topLevelWithComments: Bool = false) -> String? {
        // `.newlines` also splits "\r\n", which Swift treats as one Character.
        var lines = text.components(separatedBy: .newlines).makeIterator()
        guard lines.next()?.trimmingCharacters(in: .whitespaces) == frontmatterDelimiter else { return nil }
        while let line = lines.next() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == frontmatterDelimiter { return nil }
            // An indented key belongs to another mapping.
            if topLevelWithComments, line.first?.isWhitespace == true { continue }
            guard trimmed.hasPrefix(nameKey) else { continue }
            var field = trimmed.dropFirst(nameKey.count).trimmingCharacters(in: .whitespaces)
            if topLevelWithComments { field = withoutComment(field) }
            let value = field.trimmingCharacters(in: quoteCharacters)
            return value.isEmpty ? nil : value
        }
        return nil
    }

    private static func withoutComment(_ field: String) -> String {
        if field.hasPrefix(commentMarker) { return "" }
        // A quoted value ends at its closing quote, so a `#` before that is part of the name.
        if let quote = field.first, quote.unicodeScalars.allSatisfy(quoteCharacters.contains),
           let end = field.dropFirst().firstIndex(of: quote) {
            return String(field[...end])
        }
        guard let comment = field.firstMatch(of: inlineComment) else { return field }
        return String(field[..<comment.range.lowerBound]).trimmingCharacters(in: .whitespaces)
    }
}
