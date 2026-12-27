import Foundation
import Synchronization
import Testing
@testable import AgentBoard

@MainActor
struct AgentCLIReadinessProbeTests {
    private let executable = URL(fileURLWithPath: "/fake/agent-cli")

    private final class Recorder: Sendable {
        private let recorded = Mutex<(arguments: [String], environment: [String: String])>(([], [:]))
        var arguments: [String] { recorded.withLock { $0.arguments } }
        var environment: [String: String] { recorded.withLock { $0.environment } }
        func record(arguments: [String]) { recorded.withLock { $0.arguments = arguments } }
        func record(environment: [String: String]) { recorded.withLock { $0.environment = environment } }
    }

    private func row(_ kind: String, _ status: String, name: String? = nil, item: String = "item", detail: String = "detail") -> [String: Any] {
        var row: [String: Any] = ["kind": kind, "status": status, "item": item, "detail": detail]
        row["name"] = name
        return row
    }

    private func report(ready: Bool, checks: [[String: Any]] = [], modelRef: String = "acme/model") throws -> String {
        let object: [String: Any] = ["ready": ready, "agent": "reviewer", "model_ref": modelRef, "checks": checks]
        return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    @Test func ready() throws {
        let parsed = AgentCLIReadinessProbe.parse(try report(ready: true), exitCode: 0)

        #expect(parsed.state == .ready(agent: "reviewer", modelRef: "acme/model"))
        #expect(parsed.agentGuardStatus == .unknown)
    }

    @Test func notReadyListsTheEvaluatedProviderAndConfigRows() throws {
        let output = try report(ready: false, checks: [
            row("config", "problem", item: "config", detail: "broken"),
            row("provider", "missing", name: "acme", item: "provider acme", detail: "ACME_KEY is not set"),
            row("provider", "ok", name: "acme", item: "provider acme", detail: "header set"),
            row("provider", "missing", name: "other", item: "provider other"),
            row("ctags", "missing"),
        ])

        let parsed = AgentCLIReadinessProbe.parse(output, exitCode: 1)

        #expect(parsed.state == .notReady(reasons: ["config: broken", "provider acme: ACME_KEY is not set"]))
    }

    @Test func notReadyWithoutADecidingRowPointsToDoctor() throws {
        let output = try report(ready: false, checks: [row("provider", "missing", name: "other")], modelRef: "")

        let parsed = AgentCLIReadinessProbe.parse(output, exitCode: 1)

        #expect(parsed.state == .notReady(reasons: [AgentCLIReadinessProbe.genericReason]))
    }

    @Test(arguments: [(Int32(2), ""), (0, ""), (1, "not json"), (0, "[]"), (0, #"{"ready": true}"#)])
    func unusableOutputIsUnavailable(exitCode: Int32, output: String) {
        #expect(AgentCLIReadinessProbe.parse(output, exitCode: exitCode).state == .unavailable)
    }

    @Test func aValidReportWithAnotherExitCodeIsUnavailable() throws {
        #expect(AgentCLIReadinessProbe.parse(try report(ready: true), exitCode: 2).state == .unavailable)
    }

    @Test func unknownKindsAndExtraFieldsAreIgnored() {
        let output = """
        {"ready": true, "agent": "a", "model_ref": "p/m", "later": 1,
         "checks": [{"kind": "novel", "status": "odd", "item": "i", "detail": "d", "extra": true}]}
        """

        #expect(AgentCLIReadinessProbe.parse(output, exitCode: 0).state == .ready(agent: "a", modelRef: "p/m"))
    }

    @Test(arguments: [
        ("ok", AgentCLIReadinessProbe.AgentGuardStatus.ok),
        ("missing", .missing),
        ("problem", .problem),
    ])
    func agentGuardRow(status: String, expected: AgentCLIReadinessProbe.AgentGuardStatus) throws {
        let output = try report(ready: true, checks: [row("agent_guard", status)])

        #expect(AgentCLIReadinessProbe.parse(output, exitCode: 0).agentGuardStatus == expected)
    }

    @Test(arguments: [(String?.none, [String]()), ("reviewer", ["--agent=reviewer"])])
    func refreshRunsDoctorInTheInjectedEnvironment(agent: String?, extra: [String]) async throws {
        let recorder = Recorder()
        let output = try report(ready: true)
        let runner = StubCommandRunner(
            onEnvironment: { recorder.record(environment: $0) },
            onArguments: { recorder.record(arguments: $0) }
        ) { CommandResult(exitCode: 0, stdout: output, stderr: "", timedOut: false) }
        let probe = AgentCLIReadinessProbe(runner: runner, environment: ["HOME": "/fake/home"])

        probe.refresh(executable: executable, agent: agent)
        await probe.refreshTask?.value

        #expect(recorder.arguments == AgentCLIReadinessProbe.doctorArguments + extra)
        #expect(recorder.environment == ["HOME": "/fake/home"])
        #expect(probe.state == .ready(agent: "reviewer", modelRef: "acme/model"))
    }

    @Test func aNewerRefreshReplacesARunningOne() async throws {
        let stale = try report(ready: false)
        let fresh = try report(ready: true)
        let calls = Mutex(0)
        let release = DispatchSemaphore(value: 0)
        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let runner = StubCommandRunner {
            let isFirst = calls.withLock { count in
                count += 1
                return count == 1
            }
            guard isFirst else { return CommandResult(exitCode: 0, stdout: fresh, stderr: "", timedOut: false) }
            startedContinuation.yield()
            release.wait()
            return CommandResult(exitCode: 1, stdout: stale, stderr: "", timedOut: false)
        }
        let probe = AgentCLIReadinessProbe(runner: runner, environment: [:])

        probe.refresh(executable: executable, agent: nil)
        let first = probe.refreshTask
        var iterator = started.makeAsyncIterator()
        await iterator.next()
        probe.refresh(executable: executable, agent: nil)
        await probe.refreshTask?.value
        release.signal()
        await first?.value

        #expect(probe.state == .ready(agent: "reviewer", modelRef: "acme/model"))
    }

    @Test func refreshIsUnavailableWhenTheCheckTimesOut() async throws {
        let output = try report(ready: true)
        let runner = StubCommandRunner { CommandResult(exitCode: 0, stdout: output, stderr: "", timedOut: true) }
        let probe = AgentCLIReadinessProbe(runner: runner, environment: [:])

        probe.refresh(executable: executable, agent: nil)
        await probe.refreshTask?.value

        #expect(probe.state == .unavailable)
    }

    @Test func refreshIsUnavailableWhenTheRunnerCannotLaunch() async {
        let probe = AgentCLIReadinessProbe(runner: StubCommandRunner { nil }, environment: [:])

        probe.refresh(executable: executable, agent: nil)
        await probe.refreshTask?.value

        #expect(probe.state == .unavailable)
    }
}
