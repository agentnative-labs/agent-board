import SwiftUI

struct AgentCLIRuntimeSettingsView: View {
    @Environment(AppEnvironment.self) private var environment

    private var runtime: UserInstalledRuntime { environment.agentCLIRuntime }

    var body: some View {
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
                LabeledContent("Executable") {
                    Text(runtime.executable.map(ProjectPathService.abbreviated) ?? "Not found")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Button("Refresh") {
                    runtime.refresh()
                }
                .disabled(runtime.isRefreshing)
                .accessibilityIdentifier(AccessibilityID.agentCLIRefresh)
                Text("AgentBoard uses the path set above, otherwise the copy it finds in Homebrew, ~/.local/bin or on your shell PATH.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
