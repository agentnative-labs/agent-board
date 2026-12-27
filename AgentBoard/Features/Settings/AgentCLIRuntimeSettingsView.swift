import SwiftUI

struct AgentCLIRuntimeSettingsView: View {
    private static let reasonLimit = 3

    @Environment(AppEnvironment.self) private var environment

    private var runtime: UserInstalledRuntime { environment.agentCLIRuntime }
    private var readiness: AgentCLIReadinessProbe { environment.agentCLIReadiness }

    var body: some View {
        @Bindable var preferences = environment.preferences
        Form {
            Section(AgentKind.agentCLI.title) {
                AgentEnabledToggle(kind: .agentCLI)
                AgentExecutablePathField(kind: .agentCLI, runtime: runtime, autoDetectHint: "Homebrew, ~/.local/bin or shell PATH")
                LabeledContent("Status") {
                    RuntimeStatusBadge(status: runtime.status)
                }
                LabeledContent("Version") {
                    Text(runtime.activeVersion ?? "None")
                        .foregroundStyle(.secondary)
                }
                setupRow
                agentGuardRow
                LabeledContent("Executable") {
                    Text(runtime.executable.map(ProjectPathService.abbreviated) ?? "Not found")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Button("Refresh") {
                    runtime.refresh()
                    Task {
                        // The refresh runs detached; the readiness probe needs its result.
                        await runtime.refreshTask?.value
                        refreshReadiness()
                    }
                }
                .disabled(runtime.isRefreshing)
                .accessibilityIdentifier(AccessibilityID.agentCLIRefresh)
                Text("AgentBoard uses the path set above, otherwise the copy it finds in Homebrew, ~/.local/bin or on your shell PATH.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Sessions") {
                TextField("Default Agent", text: $preferences.agentCLIDefaultAgent, prompt: Text("agent name, e.g. architect"))
                    .accessibilityIdentifier(AccessibilityID.agentCLIDefaultAgentField)
                    .onSubmit(refreshReadiness)
                Text("New sessions start with agent-cli --agent <name>; the preparation sheet can turn it off per task. Agents are defined in ~/.agents/agents or the project's .agents/agents. Leave empty to use agent-cli's own default.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Commit Messages") {
                TextField("Model", text: $preferences.agentCLICommitMessageModel, prompt: Text("alias or provider/model-id"))
                    .accessibilityIdentifier(AccessibilityID.agentCLICommitMessageModelField)
                Text("Used when agent-cli is the commit message agent (General). Leave empty to use agent-cli's default_model.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task(id: runtime.executable) {
            refreshReadiness()
        }
    }

    @ViewBuilder
    private var setupRow: some View {
        if runtime.executable != nil {
            switch readiness.state {
            case .ready(_, let modelRef):
                LabeledContent("Setup") {
                    VStack(alignment: .trailing) {
                        Text("Ready")
                        Text(modelRef)
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }
            case .notReady(let reasons):
                LabeledContent("Setup") {
                    VStack(alignment: .trailing) {
                        Text("Not ready")
                            .foregroundStyle(.secondary)
                        ForEach(Array(reasons.prefix(Self.reasonLimit).enumerated()), id: \.offset) { _, reason in
                            Text(reason)
                                .lineLimit(1)
                                .help(reason)
                        }
                        if reasons.count > Self.reasonLimit {
                            Text("and \(reasons.count - Self.reasonLimit) more")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            case .unknown, .unavailable:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var agentGuardRow: some View {
        if runtime.executable != nil {
            switch readiness.agentGuardStatus {
            case .missing:
                agentGuardWarning("Missing")
            case .problem:
                agentGuardWarning("Problem")
            case .ok, .unknown:
                EmptyView()
            }
        }
    }

    private func agentGuardWarning(_ status: String) -> some View {
        LabeledContent("agent-guard") {
            VStack(alignment: .trailing) {
                Text(status)
                    .foregroundStyle(.secondary)
                Text("Sessions start without it, but every bash call is refused.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func refreshReadiness() {
        guard let executable = runtime.executable else { return }
        readiness.refresh(executable: executable, agent: environment.preferences.launchAgentProfile(for: .agentCLI))
    }
}
