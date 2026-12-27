import SwiftUI

/// "Start with agent <name>" for a new session of a tool that has named agents, with a warning when no agent file has that name.
/// Shared by the preparation and migration sheets; `isFound` is exposed so a fixed-height sheet can make room.
struct AgentProfileToggle: View {
    let kind: AgentKind
    let agentName: String
    let projectPath: URL
    @Binding var isOn: Bool
    @Binding var isFound: Bool?
    var isDisabled = false

    static func showsWarning(isOn: Bool, isFound: Bool?) -> Bool {
        isOn && isFound == false
    }

    private var warning: String? {
        switch kind {
        case .claudeCode:
            "No \(agentName) in ~/.claude/agents or this project's .claude/agents. Claude Code exits at once if it does not know the agent."
        case .agentCLI:
            "No \(agentName) in ~/.agents/agents or this project's .agents/agents. agent-cli exits at once if it does not know the agent."
        case .pi, .opencode, .custom:
            nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle("Start with agent \(agentName)", isOn: $isOn)
                .toggleStyle(.checkbox)
                .disabled(isDisabled)
                .accessibilityIdentifier(AccessibilityID.agentProfileToggle)
            if Self.showsWarning(isOn: isOn, isFound: isFound), let warning {
                Text(warning)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: CheckKey(kind: kind, agentName: agentName, projectPath: projectPath)) {
            await check()
        }
    }

    private struct CheckKey: Equatable {
        let kind: AgentKind
        let agentName: String
        let projectPath: URL
    }

    // A worktree checks out the same agent files, so the project root stands for both run contexts.
    private func check() async {
        isFound = nil
        guard let definitions = AgentDefinitionFiles.forKind(kind) else { return }
        let directories = definitions.directories(cwd: projectPath)
        let names = await Task.detached(priority: .utility) { definitions.names(in: directories) }.value
        guard !Task.isCancelled else { return }
        isFound = names.contains(agentName)
    }
}
