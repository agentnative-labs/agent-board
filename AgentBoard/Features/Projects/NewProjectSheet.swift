import AppKit
import SwiftUI

private let sheetWidth: CGFloat = 440
private let sheetHeight: CGFloat = 320
private let addSubfoldersTitle = "Add subfolders as projects"
private let noSubfoldersToAddCaption = "No new folders to add under this project."

private func subfolderCaption(_ plan: ProjectTree.AdoptionPlan) -> String {
    var sentences: [String] = []
    if !plan.new.isEmpty {
        sentences.append(plan.new.count == 1 ? "1 folder becomes a project under this one." : "\(plan.new.count) folders become projects under this one.")
    }
    if !plan.moving.isEmpty {
        sentences.append(plan.moving.count == 1 ? "1 existing project moves under it." : "\(plan.moving.count) existing projects move under it.")
    }
    if !plan.skipped.isEmpty {
        sentences.append(plan.skipped.count == 1 ? "1 folder is skipped because it is already nested or has subprojects of its own." : "\(plan.skipped.count) folders are skipped because they are already nested or have subprojects of their own.")
    }
    return sentences.isEmpty ? noSubfoldersToAddCaption : sentences.joined(separator: " ")
}

struct NewProjectSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let initialFolder: URL?
    @State private var name = ""
    @State private var path: URL?
    // Nil until the user picks one, so the preference is read when the sheet shows rather than at init.
    @State private var chosenAgent: AgentKind?
    // Nil while the chosen folder has no subfolders.
    @State private var subfolderPlan: ProjectTree.AdoptionPlan?
    @State private var addsSubfolders = false

    init(initialFolder: URL? = nil) {
        self.initialFolder = initialFolder
    }

    private var defaultAgent: Binding<AgentKind> {
        Binding(
            get: { chosenAgent ?? environment.preferences.defaultAgent },
            set: { chosenAgent = $0 }
        )
    }

    private var isNameBlank: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Project")
                .font(.headline)

            InsetTextField(placeholder: "Name", text: $name)

            HStack {
                Text(path?.path ?? "No folder chosen")
                    .font(.callout)
                    .foregroundStyle(path == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Choose...") {
                    chooseFolder()
                }
            }

            defaultAgentPicker

            if let subfolderPlan {
                subfolderOption(subfolderPlan)
            }

            Spacer()

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .accessibilityIdentifier(AccessibilityID.sheetCancel)
                Button("Add") {
                    guard let path else { return }
                    let projectID = environment.board.addProject(name: name, path: path, defaultAgent: defaultAgent.wrappedValue)
                    if let projectID, subfolderPlan != nil, addsSubfolders {
                        environment.board.addSubfolderProjects(to: projectID)
                    }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isNameBlank || path == nil)
            }
        }
        .padding(20)
        .frame(width: sheetWidth, height: sheetHeight)
        .onAppear {
            guard let initialFolder, path == nil else { return }
            selectFolder(initialFolder)
            name = initialFolder.lastPathComponent
        }
    }

    private func subfolderOption(_ plan: ProjectTree.AdoptionPlan) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(addSubfoldersTitle, isOn: $addsSubfolders)
                .accessibilityIdentifier(AccessibilityID.newProjectSubfoldersToggle)
            Text(subfolderCaption(plan))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func selectFolder(_ url: URL) {
        path = url
        let folder = ProjectPathService.canonicalize(url)
        let subfolders = (try? ProjectPathService.subfolders(of: folder)) ?? []
        subfolderPlan = subfolders.isEmpty
            ? nil
            : ProjectTree.adoptionPlan(parentID: nil, parentPath: folder, subfolders: subfolders, projects: environment.board.projects)
        // A plain folder of repositories is most likely a workspace; a repository's folders are its source tree.
        addsSubfolders = !ProjectPathService.isGitRepository(folder) && subfolders.contains(where: ProjectPathService.isGitRepository)
    }

    private var defaultAgentPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            AgentKindPicker(title: "Default agent", selection: defaultAgent, enabled: environment.preferences.agentChoices, listed: environment.preferences.listedAgents)
                .accessibilityIdentifier(AccessibilityID.projectDefaultAgentPicker)
            Text("New tasks start with this agent. Each task can still pick its own.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        selectFolder(url)
        if name.isEmpty {
            name = url.lastPathComponent
        }
    }
}
