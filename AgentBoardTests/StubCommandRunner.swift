import Foundation
import Synchronization
@testable import AgentBoard

final class StubCommandRunner: CommandRunning, Sendable {
    private let handler: @Sendable () -> CommandResult?
    private let calls = Mutex(0)
    private let onEnvironment: @Sendable ([String: String]) -> Void
    private let onArguments: @Sendable ([String]) -> Void

    init(
        onEnvironment: @escaping @Sendable ([String: String]) -> Void = { _ in },
        onArguments: @escaping @Sendable ([String]) -> Void = { _ in },
        handler: @escaping @Sendable () -> CommandResult?
    ) {
        self.handler = handler
        self.onEnvironment = onEnvironment
        self.onArguments = onArguments
    }

    var callCount: Int { calls.withLock { $0 } }

    func run(
        executable: URL,
        arguments: [String],
        environment: [String: String],
        timeout: Duration?,
        cancellation: CommandCancellation?
    ) -> CommandResult? {
        calls.withLock { $0 += 1 }
        onEnvironment(environment)
        onArguments(arguments)
        return handler()
    }
}
