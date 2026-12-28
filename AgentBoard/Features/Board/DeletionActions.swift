import Foundation
import Observation

/// Builds the plan behind a delete confirmation and carries it out.
///
/// The order matters: an agent has to be stopped before its worktree can be removed, and the
/// database rows go last so a failure part way through still leaves the task visible rather than
/// stranding the resources it owns.
@MainActor
@Observable
final class DeletionActions {
    private static let fileSessionKinds: Set<AgentKind> = [.pi]
    static let projectChangedMessage = "The project changed while it was being deleted. Try again."

    // Exposed so tests can await completion.
    private(set) var actionTask: Task<Void, Never>?

    private let board: BoardModel
    private let processes: AgentProcessManager
    private let worktrees: WorktreeServicing
    private let attention: TaskAttention
    private let shells: ShellSessions
    private let summaries: SessionSummaryStore
    private let agents: AgentRegistry

    init(
        board: BoardModel,
        processes: AgentProcessManager,
        worktrees: WorktreeServicing,
        attention: TaskAttention,
        shells: ShellSessions,
        summaries: SessionSummaryStore,
        agents: AgentRegistry
    ) {
        self.board = board
        self.processes = processes
        self.worktrees = worktrees
        self.attention = attention
        self.shells = shells
        self.summaries = summaries
        self.agents = agents
    }

    /// Starts the delete from the confirmation button; `actionTask` lets tests await it.
    func delete(_ plan: DeletionPlan) {
        actionTask = Task { await self.perform(plan) }
    }

    func plan(forProject project: Project) -> DeletionPlan {
        let children = ProjectTree.children(of: project.id, in: board.projects)
        let tree = Dictionary(uniqueKeysWithValues: ([project] + children).map { ($0.id, $0) })
        // Each task is paired with its own project: a subproject has its own folder and repository.
        let owned = board.tasks.compactMap { task in tree[task.projectId].map { (task: task, project: $0) } }
        return DeletionPlan(
            subject: .project(id: project.id, name: project.name),
            taskIDs: owned.map(\.task.id),
            runningTaskIDs: owned.lazy.filter { self.processes.runtimeState(for: $0.task.id).isActive }.map(\.task.id),
            worktrees: owned.compactMap { worktree(for: $0.task, project: $0.project) },
            sessions: owned.flatMap { sessions(for: $0.task, project: $0.project) },
            subprojectCount: children.count,
            projectIDs: board.projectTreeIDs(project.id)
        )
    }

    func plan(forDoneTasksIn project: Project) -> DeletionPlan {
        let tasks = board.tasks(for: project.id, status: .done)
        return DeletionPlan(
            subject: .doneTasks(projectID: project.id, projectName: project.name),
            taskIDs: tasks.map(\.id),
            runningTaskIDs: tasks.lazy.filter { self.processes.runtimeState(for: $0.id).isActive }.map(\.id),
            worktrees: tasks.compactMap { worktree(for: $0, project: project) },
            sessions: tasks.flatMap { sessions(for: $0, project: project) }
        )
    }

    func plan(forTask task: BoardTask) -> DeletionPlan {
        let project = board.projects.first { $0.id == task.projectId }
        return DeletionPlan(
            subject: .task(id: task.id, title: task.title),
            taskIDs: [task.id],
            runningTaskIDs: processes.runtimeState(for: task.id).isActive ? [task.id] : [],
            worktrees: project.flatMap { worktree(for: task, project: $0) }.map { [$0] } ?? [],
            sessions: project.map { sessions(for: task, project: $0) } ?? []
        )
    }

    private func sessions(for task: BoardTask, project: Project) -> [PlannedSessionRemoval] {
        let cwd = task.runContext == .worktree ? (task.worktreePath ?? project.path) : project.path
        let pairs: [(AgentKind?, String?)] = [(task.agent, task.sessionID), (task.previousAgent, task.previousSessionID)]
        return pairs.compactMap { kind, sessionID in
            guard let kind, let sessionID else { return nil }
            return agents.adapter(for: kind).plannedSessionRemoval(id: sessionID, cwd: cwd).map {
                PlannedSessionRemoval(taskID: task.id, sessionID: sessionID, cwd: cwd, kind: kind, description: $0)
            }
        }
    }

    /// Only a worktree still on disk is worth removing; a task pointing at a folder that is gone
    /// just needs its registration pruned, which `perform` does for the repository anyway.
    private func worktree(for task: BoardTask, project: Project) -> PlannedWorktreeRemoval? {
        guard task.runContext == .worktree,
              let path = task.worktreePath,
              let branch = task.worktreeBranch,
              ProjectPathService.exists(path)
        else { return nil }
        return PlannedWorktreeRemoval(
            taskID: task.id,
            info: WorktreeInfo(path: path, branch: branch),
            repository: project.path
        )
    }

    func perform(_ plan: DeletionPlan) async {
        // The FK cascade would delete rows this build cannot show or clean up.
        if case .project(let id, _) = plan.subject {
            let hiddenCount = board.projectTreeIDs(id).reduce(0) { $0 + board.hiddenTaskCount(projectID: $1) }
            if hiddenCount > 0 {
                board.lastError = BoardModel.projectHasHiddenTasksMessage(count: hiddenCount)
                return
            }
        }

        if plan.hasRunningAgents {
            await processes.stopAndForget(taskIDs: plan.taskIDs)
        } else {
            for taskID in plan.taskIDs {
                processes.forget(taskID: taskID)
            }
        }

        // Forced: the confirmation already said uncommitted changes would be lost, and stopping
        // at the first dirty worktree would leave the delete half done.
        var failures: [String] = []
        for removal in plan.worktrees {
            do {
                try await worktrees.remove(removal.info, force: true)
            } catch {
                failures.append(ProjectPathService.abbreviated(removal.info.path))
            }
        }
        for repository in Set(plan.worktrees.map(\.repository)) {
            try? await worktrees.prune(repository: repository)
        }

        var sessionFailures: [String] = []
        var failedKinds: Set<AgentKind> = []
        for removal in plan.sessions {
            do {
                try await agents.adapter(for: removal.kind).deleteSession(id: removal.sessionID, cwd: removal.cwd)
            } catch {
                sessionFailures.append(removal.description)
                failedKinds.insert(removal.kind)
            }
        }

        for taskID in plan.taskIDs {
            attention.clear(taskID: taskID)
            summaries.forget(taskID: taskID)
        }

        switch plan.subject {
        case .project(let id, _):
            // A subproject added during the awaits was neither confirmed nor cleaned up.
            guard Set(board.projectTreeIDs(id)).isSubset(of: plan.projectIDs) else {
                board.lastError = Self.projectChangedMessage
                return
            }
            for projectID in plan.projectIDs {
                shells.close(projectID: projectID)
            }
            board.deleteProject(id: id)
        case .task(let id, _):
            board.deleteTask(id)
        case .doneTasks:
            for taskID in plan.taskIDs {
                board.deleteTask(taskID)
            }
        }

        var messages: [String] = []
        if !failures.isEmpty {
            messages.append("Deleted, but these worktree folders could not be removed: \(failures.joined(separator: ", "))")
        }
        if !sessionFailures.isEmpty {
            // Only Pi sessions are "files"; any other or mixed kind gets the neutral phrase.
            let noun: String
            if let kind = failedKinds.first, failedKinds.count == 1, Self.fileSessionKinds.contains(kind) {
                noun = AgentStrings.sessionFilesPlural(kind)
            } else {
                noun = AgentStrings.sessionRemovalsNeutral
            }
            messages.append("Deleted, but these \(noun) could not be removed: \(sessionFailures.joined(separator: ", "))")
        }
        if !messages.isEmpty {
            board.lastError = messages.joined(separator: "\n")
        }
    }
}
