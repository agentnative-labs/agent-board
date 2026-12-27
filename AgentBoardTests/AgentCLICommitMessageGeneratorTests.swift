import Foundation
import Synchronization
import Testing
@testable import AgentBoard

struct AgentCLICommitMessageGeneratorTests {
    private static let binary = URL(fileURLWithPath: "/fake/agent-cli")
    private static let context = CommitPromptContext(diff: "the diff", branch: "main", recentSubjects: [])

    private final class Arguments: Sendable {
        private let recorded = Mutex<[String]>([])
        var value: [String] { recorded.withLock { $0 } }
        func record(_ arguments: [String]) { recorded.withLock { $0 = arguments } }
    }

    private static func ok(_ stdout: String) -> CommandResult {
        CommandResult(exitCode: 0, stdout: stdout, stderr: "", timedOut: false)
    }

    private func generator(
        result: CommandResult?,
        model: String? = nil,
        arguments: Arguments = Arguments()
    ) -> AgentCLICommitMessageGenerator {
        let binary = Self.binary
        return AgentCLICommitMessageGenerator(
            executable: { binary },
            model: { model },
            runner: StubCommandRunner(onArguments: { arguments.record($0) }) { result },
            environment: [:]
        )
    }

    private var expectedPrompt: String {
        CommitMessagePrompt.systemPrompt + "\n\n" + CommitMessagePrompt.prompt(for: Self.context)
    }

    @Test func runsBareWithTheComposedPromptAfterTheEndOfOptions() async throws {
        let arguments = Arguments()

        _ = try await generator(result: Self.ok("OK"), arguments: arguments).generate(Self.context)

        #expect(arguments.value == [
            AgentCLICommitMessageGenerator.runCommand,
            AgentCLICommitMessageGenerator.bareFlag,
            AgentCLICommitMessageGenerator.endOfOptions,
            expectedPrompt,
        ])
    }

    @Test func aModelIsPassedBeforeTheEndOfOptions() async throws {
        let arguments = Arguments()

        _ = try await generator(result: Self.ok("OK"), model: "provider/model", arguments: arguments).generate(Self.context)

        #expect(arguments.value == [
            AgentCLICommitMessageGenerator.runCommand,
            AgentCLICommitMessageGenerator.bareFlag,
            AgentCLICommitMessageGenerator.modelFlag,
            "provider/model",
            AgentCLICommitMessageGenerator.endOfOptions,
            expectedPrompt,
        ])
    }

    @Test func nilResultIsRuntimeUnavailable() async {
        let generator = generator(result: nil)

        await #expect(throws: CommitMessageGeneratorError.runtimeUnavailable(agent: .agentCLI, reason: Self.binary.path)) {
            try await generator.generate(Self.context)
        }
    }

    @Test func aMissingRuntimeIsRuntimeUnavailable() async {
        struct MissingBinary: Error, LocalizedError {
            var errorDescription: String? { "no agent-cli" }
        }
        let generator = AgentCLICommitMessageGenerator(
            executable: { throw MissingBinary() },
            runner: StubCommandRunner { Self.ok("OK") },
            environment: [:]
        )

        await #expect(throws: CommitMessageGeneratorError.runtimeUnavailable(agent: .agentCLI, reason: "no agent-cli")) {
            try await generator.generate(Self.context)
        }
    }

    @Test func nonZeroExitNeverReturnsPartialStdout() async {
        let generator = generator(result: CommandResult(exitCode: 1, stdout: "feat: half", stderr: "boom", timedOut: false))

        await #expect(throws: CommitMessageGeneratorError.failed("boom")) {
            try await generator.generate(Self.context)
        }
    }
}
