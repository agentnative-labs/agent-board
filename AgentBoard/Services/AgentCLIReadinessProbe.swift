import Foundation
import Observation

/// Asks `agent-cli doctor --json` whether a new session could send a request. Informational only: it never blocks a launch.
@MainActor
@Observable
final class AgentCLIReadinessProbe {
    enum State: Equatable, Sendable {
        case unknown
        case ready(agent: String, modelRef: String)
        case notReady(reasons: [String])
        case unavailable
    }

    enum AgentGuardStatus: Equatable, Sendable {
        case ok
        case missing
        case problem
        case unknown
    }

    struct Report: Equatable, Sendable {
        var state: State
        var agentGuardStatus = AgentGuardStatus.unknown
    }

    nonisolated static let doctorArguments = ["doctor", "--json"]
    nonisolated static let timeout: Duration = .seconds(10)
    nonisolated static let genericReason = "agent-cli is not ready. Run agent-cli doctor in a terminal."
    /// `doctor --json` exits with 0 when ready and 1 when not; both print the report.
    private nonisolated static let reportExitCodes: Set<Int32> = [0, 1]
    private nonisolated static let modelRefSeparator: Character = "/"

    private(set) var report = Report(state: .unknown)
    /// Exposed so tests can await a refresh.
    private(set) var refreshTask: Task<Void, Never>?

    @ObservationIgnored private let runner: any CommandRunning
    @ObservationIgnored private let environment: [String: String]

    var state: State { report.state }
    var agentGuardStatus: AgentGuardStatus { report.agentGuardStatus }

    /// `environment` must be the one the pty gets, or the answer is about a different setup.
    init(runner: any CommandRunning = ProcessCommandRunner(), environment: [String: String] = LaunchEnvironment.shared.values) {
        self.runner = runner
        self.environment = environment
    }

    /// The latest call wins, so a changed binary or agent is never dropped while an older check runs.
    func refresh(executable: URL, agent: String?) {
        refreshTask?.cancel()
        let runner = runner
        let environment = environment
        let arguments = Self.doctorArguments + (agent.map { [AgentCLIAgent.agentFlagPrefix + $0] } ?? [])
        refreshTask = Task {
            // The detached work does not inherit cancellation, so the child process is killed explicitly.
            let cancellation = CommandCancellation()
            let result = await withTaskCancellationHandler {
                await Task.detached(priority: .utility) {
                    Self.probe(runner: runner, executable: executable, arguments: arguments, environment: environment, cancellation: cancellation)
                }.value
            } onCancel: {
                cancellation.cancel()
            }
            guard !Task.isCancelled else { return }
            report = result
        }
    }

    // Blocking: runs the CLI, so it must stay off the main actor.
    private nonisolated static func probe(
        runner: any CommandRunning,
        executable: URL,
        arguments: [String],
        environment: [String: String],
        cancellation: CommandCancellation
    ) -> Report {
        guard let result = runner.run(
            executable: executable,
            arguments: arguments,
            environment: environment,
            timeout: timeout,
            cancellation: cancellation
        ),
              !result.timedOut else { return Report(state: .unavailable) }
        return parse(result.stdout, exitCode: result.exitCode)
    }

    private struct Doctor: Decodable {
        struct Check: Decodable {
            let kind: String
            let status: String
            let item: String
            let detail: String
            let name: String?
        }

        let ready: Bool
        let agent: String
        let modelRef: String
        let checks: [Check]

        enum CodingKeys: String, CodingKey {
            case ready, agent, checks
            case modelRef = "model_ref"
        }
    }

    /// Row kinds and statuses of agent-cli's `docs/host.md`; unknown ones are ignored.
    private enum Kind {
        static let config = "config"
        static let provider = "provider"
        static let agentGuard = "agent_guard"
    }

    private enum Status {
        static let ok = "ok"
        static let missing = "missing"
        static let problem = "problem"
    }

    /// Visible for tests.
    nonisolated static func parse(_ output: String, exitCode: Int32) -> Report {
        guard reportExitCodes.contains(exitCode),
              let doctor = try? JSONDecoder().decode(Doctor.self, from: Data(output.utf8))
        else { return Report(state: .unavailable) }

        let guardStatus: AgentGuardStatus = switch doctor.checks.first(where: { $0.kind == Kind.agentGuard })?.status {
        case Status.ok: .ok
        case Status.missing: .missing
        case Status.problem: .problem
        default: .unknown
        }
        guard !doctor.ready else {
            return Report(state: .ready(agent: doctor.agent, modelRef: doctor.modelRef), agentGuardStatus: guardStatus)
        }
        // Only the evaluated model's provider decides; rows of other providers are not reasons.
        let provider = doctor.modelRef.split(separator: modelRefSeparator).first.map(String.init)
        let reasons = doctor.checks
            .filter { check in
                check.status != Status.ok
                    && (check.kind == Kind.config || check.kind == Kind.provider && check.name == provider)
            }
            .map { "\($0.item): \($0.detail)" }
        return Report(state: .notReady(reasons: reasons.isEmpty ? [genericReason] : reasons), agentGuardStatus: guardStatus)
    }
}
