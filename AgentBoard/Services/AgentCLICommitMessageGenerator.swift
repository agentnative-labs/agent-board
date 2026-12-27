import Foundation

/// Runs `agent-cli run --bare`: one model call with no tools and no session, so it can only describe the diff.
struct AgentCLICommitMessageGenerator: CommitMessageGenerating {
    static let timeout: Duration = .seconds(90)
    static let runCommand = "run"
    static let bareFlag = "--bare"
    static let modelFlag = "--model"
    static let endOfOptions = "--"
    private static let promptSeparator = "\n\n"

    /// Resolved per call so a binary found after startup and a model change in Settings apply without a restart.
    let executable: @MainActor @Sendable () throws -> URL
    let model: @MainActor @Sendable () -> String?
    let runner: any CommandRunning
    let environment: [String: String]

    init(
        executable: @escaping @MainActor @Sendable () throws -> URL,
        model: @escaping @MainActor @Sendable () -> String? = { nil },
        runner: any CommandRunning = ProcessCommandRunner(),
        environment: [String: String] = LaunchEnvironment.shared.values
    ) {
        self.executable = executable
        self.model = model
        self.runner = runner
        self.environment = environment
    }

    func generate(_ context: CommitPromptContext) async throws -> String {
        let binary: URL
        let model: String?
        do {
            binary = try await executable()
            model = await self.model()
        } catch {
            throw CommitMessageGeneratorError.runtimeUnavailable(agent: .agentCLI, reason: error.localizedDescription)
        }
        // There is no system prompt flag, so the instructions lead the prompt.
        let prompt = CommitMessagePrompt.systemPrompt + Self.promptSeparator + CommitMessagePrompt.prompt(for: context)
        let arguments = [Self.runCommand, Self.bareFlag]
            + (model.map { [Self.modelFlag, $0] } ?? [])
            // After `--` a prompt starting with `-` is never read as a flag.
            + [Self.endOfOptions, prompt]
        return try await HeadlessCommitMessageRun.execute(
            agent: .agentCLI,
            executable: binary,
            arguments: arguments,
            runner: runner,
            environment: environment,
            timeout: Self.timeout
        )
    }
}
