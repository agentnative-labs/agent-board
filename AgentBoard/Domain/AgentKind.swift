import Foundation

/// The coding agent a task runs. Raw values are stored in SQLite and in export files; never rename one.
enum AgentKind: String, CaseIterable, Codable, Sendable {
    case pi
    case opencode
    case claudeCode = "claude-code"
    /// Any CLI described by the user's `custom-agent.json`; offered only while that file is valid.
    case custom

    static let `default` = AgentKind.pi

    /// Agents with an Enabled toggle in Settings; the custom agent is switched by its config file instead.
    static let toggleable = allCases.filter(\.hasSettingsToggle)

    /// Product name as shown in buttons and badges ("Stop Pi", "Pi exited").
    var title: String {
        switch self {
        case .pi: "Pi"
        case .opencode: "OpenCode"
        case .claudeCode: "Claude Code"
        case .custom: "Custom CLI"
        }
    }

    /// Badge label; separate from `title` so a long product name can shorten here.
    var shortTitle: String {
        switch self {
        case .pi: "Pi"
        case .opencode: "OpenCode"
        case .claudeCode: "Claude"
        case .custom: "Custom"
        }
    }

    var systemImage: String {
        switch self {
        case .pi: "circle.hexagongrid"
        case .opencode: "chevron.left.forwardslash.chevron.right"
        case .claudeCode: "asterisk"
        case .custom: "terminal"
        }
    }

    var hasSettingsToggle: Bool {
        switch self {
        case .pi, .opencode, .claudeCode: true
        case .custom: false
        }
    }

    /// False when no headless commit message generator exists for the agent.
    var generatesCommitMessages: Bool {
        switch self {
        case .pi, .opencode, .claudeCode: true
        case .custom: false
        }
    }
}
