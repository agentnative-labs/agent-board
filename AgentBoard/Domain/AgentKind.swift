import Foundation

/// The coding agent a task runs. Raw values are stored in SQLite and in export files; never rename one.
enum AgentKind: String, CaseIterable, Codable, Sendable {
    case pi
    case opencode
    case claudeCode = "claude-code"
    case agentCLI = "agent-cli"
    /// Any CLI described by the user's `custom-agent.json`; offered only while that file is valid.
    case custom

    static let `default` = AgentKind.pi

    /// Agents with an Enabled toggle in Settings; the custom agent is switched by its config file instead.
    static let toggleable = allCases.filter(\.hasSettingsToggle)

    /// Agents that are on until the user changes the toggles; agent-cli is opt-in.
    static let enabledByDefault = toggleable.filter { $0 != .agentCLI }

    /// Product name as shown in buttons and badges ("Stop Pi", "Pi exited").
    var title: String {
        switch self {
        case .pi: "Pi"
        case .opencode: "OpenCode"
        case .claudeCode: "Claude Code"
        case .agentCLI: "agent-cli"
        case .custom: "Custom CLI"
        }
    }

    /// Badge label; separate from `title` so a long product name can shorten here.
    var shortTitle: String {
        switch self {
        case .pi: "Pi"
        case .opencode: "OpenCode"
        case .claudeCode: "Claude"
        case .agentCLI: "agent-cli"
        case .custom: "Custom"
        }
    }

    var systemImage: String {
        switch self {
        case .pi: "circle.hexagongrid"
        case .opencode: "chevron.left.forwardslash.chevron.right"
        case .claudeCode: "asterisk"
        case .agentCLI: "chevron.right.2"
        case .custom: "terminal"
        }
    }

    var hasSettingsToggle: Bool {
        switch self {
        case .pi, .opencode, .claudeCode, .agentCLI: true
        case .custom: false
        }
    }

    /// Whether pickers still list the agent, greyed out, while its toggle is off; the custom agent follows its config file instead.
    var staysListedWhileDisabled: Bool {
        switch self {
        case .pi, .opencode, .claudeCode: true
        case .agentCLI, .custom: false
        }
    }

    /// False when no headless commit message generator exists for the agent.
    var generatesCommitMessages: Bool {
        switch self {
        case .pi, .opencode, .claudeCode, .agentCLI: true
        case .custom: false
        }
    }
}
