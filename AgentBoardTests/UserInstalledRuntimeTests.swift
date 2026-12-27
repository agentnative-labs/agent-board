import Testing
@testable import AgentBoard
import Foundation

@MainActor
struct UserInstalledRuntimeTests {
    private let versionOutput = "opencode v2.2.0\n"

    @Test func refreshReportsReadyWithTheVersion() async throws {
        let directory = try makeDirectory(withExecutable: true)
        let runtime = makeRuntime(directory: directory, runner: StubCommandRunner { CommandResult(exitCode: 0, stdout: versionOutput, stderr: "", timedOut: false) })

        runtime.refresh()
        await runtime.refreshTask?.value

        #expect(runtime.status == .ready(version: "2.2.0"))
        #expect(runtime.activeVersion == "2.2.0")
        #expect(runtime.executable == directory.appendingPathComponent("opencode"))
        #expect(!runtime.isRefreshing)
    }

    @Test func refreshReportsMissingWithoutAnExecutable() async throws {
        let directory = try makeDirectory(withExecutable: false)
        let runner = StubCommandRunner { Issue.record("nothing should run without an executable"); return nil }
        let runtime = makeRuntime(directory: directory, runner: runner)

        runtime.refresh()
        await runtime.refreshTask?.value

        #expect(runtime.status == .missing)
        #expect(runtime.activeVersion == nil)
        #expect(runtime.executable == nil)
        #expect(runner.callCount == 0)
    }

    @Test func refreshReportsMissingWhenVersionFails() async throws {
        let directory = try makeDirectory(withExecutable: true)
        let runtime = makeRuntime(directory: directory, runner: StubCommandRunner { CommandResult(exitCode: 1, stdout: "", stderr: "boom", timedOut: false) })

        runtime.refresh()
        await runtime.refreshTask?.value

        #expect(runtime.status == .missing)
        #expect(runtime.activeVersion == nil)
        #expect(runtime.executable == nil)
    }

    @Test func activeEntryThrowsUntilReady() async throws {
        let directory = try makeDirectory(withExecutable: true)
        let runtime = makeRuntime(directory: directory, runner: StubCommandRunner { CommandResult(exitCode: 0, stdout: versionOutput, stderr: "", timedOut: false) })

        #expect(throws: PiRuntimeManagerError.noActiveVersion) { try runtime.activeEntry() }

        runtime.refresh()
        await runtime.refreshTask?.value

        let active = try runtime.activeEntry()
        #expect(active.version == "2.2.0")
        #expect(active.entry == directory.appendingPathComponent("opencode"))
    }

    @Test func secondRefreshWhileRunningIsIgnored() async throws {
        let directory = try makeDirectory(withExecutable: true)
        let gate = DispatchSemaphore(value: 0)
        let runner = StubCommandRunner {
            gate.wait()
            return CommandResult(exitCode: 0, stdout: "2.2.0", stderr: "", timedOut: false)
        }
        let runtime = makeRuntime(directory: directory, runner: runner)

        runtime.refresh()
        #expect(runtime.isRefreshing)
        runtime.refresh()
        gate.signal()
        await runtime.refreshTask?.value

        #expect(runner.callCount == 1)
        #expect(runtime.status == .ready(version: "2.2.0"))
    }

    @Test func customPathWinsOverPath() async throws {
        let pathDirectory = try makeDirectory(withExecutable: true)
        let customDirectory = try makeDirectory(withExecutable: true)
        let custom = customDirectory.appendingPathComponent("opencode")
        let runtime = makeRuntime(directory: pathDirectory, runner: StubCommandRunner { CommandResult(exitCode: 0, stdout: versionOutput, stderr: "", timedOut: false) })
        runtime.customExecutablePath = { custom.path }

        runtime.refresh()
        await runtime.refreshTask?.value

        #expect(runtime.executable == custom)
        #expect(runtime.status == .ready(version: "2.2.0"))
    }

    @Test func nonExecutableCustomPathIsMissingDespiteWorkingPath() async throws {
        let pathDirectory = try makeDirectory(withExecutable: true)
        let customDirectory = try makeDirectory(withExecutable: false)
        let runner = StubCommandRunner { Issue.record("nothing should run for a bad custom path"); return nil }
        let runtime = makeRuntime(directory: pathDirectory, runner: runner)
        runtime.customExecutablePath = { customDirectory.appendingPathComponent("opencode").path }

        runtime.refresh()
        await runtime.refreshTask?.value

        #expect(runtime.status == .missing)
        #expect(runtime.executable == nil)
        #expect(runner.callCount == 0)
    }

    @Test func tildeCustomPathResolvesAgainstHome() async throws {
        let home = try makeDirectory(withExecutable: true)
        let runtime = UserInstalledRuntime(
            package: .opencode,
            runner: StubCommandRunner { CommandResult(exitCode: 0, stdout: versionOutput, stderr: "", timedOut: false) },
            environment: [:],
            homeDirectory: home
        )
        runtime.customExecutablePath = { "~/opencode" }

        runtime.refresh()
        await runtime.refreshTask?.value

        #expect(runtime.executable == home.appendingPathComponent("opencode"))
    }

    @Test(arguments: [false, true], [nil, ""] as [String?])
    func versionEnvironmentUsesOnlyClaudeDefaults(_ claude: Bool, telemetryOverride: String?) async throws {
        let directory = try makeDirectory(withExecutable: true)
        let telemetryKey = "DISABLE_TELEMETRY"
        let claudeDefault = claude ? "1" : nil
        var base = ["PATH": directory.path]
        base[telemetryKey] = telemetryOverride
        let runner = StubCommandRunner(onEnvironment: { environment in
            #expect(environment[telemetryKey] == (telemetryOverride ?? claudeDefault))
            #expect(environment["DISABLE_ERROR_REPORTING"] == claudeDefault)
            #expect(environment["PI_TELEMETRY"] == nil)
        }) { CommandResult(exitCode: 0, stdout: "2.2.0", stderr: "", timedOut: false) }
        let runtime = UserInstalledRuntime(package: claude ? .claudeCode : .opencode, runner: runner, environment: base, homeDirectory: directory)
        runtime.customExecutablePath = { directory.appendingPathComponent("opencode").path }
        runtime.refresh()
        await runtime.refreshTask?.value
        #expect(runner.callCount == 1)
    }

    @Test(arguments: [
        (AgentPackage.opencode, ["--version"]),
        (AgentPackage.claudeCode, ["--version"]),
        (AgentPackage.agentCLI, ["version"]),
    ])
    func versionArgumentsComeFromThePackage(_ package: AgentPackage, expected: [String]) async throws {
        let runner = StubCommandRunner(onArguments: { #expect($0 == expected) }) {
            CommandResult(exitCode: 0, stdout: "0.1.2\n", stderr: "", timedOut: false)
        }
        let runtime = try await refreshedRuntime(package: package, runner: runner)

        #expect(runner.callCount == 1)
        #expect(runtime.status == .ready(version: "0.1.2"))
    }

    @Test(arguments: [
        (AgentPackage.opencode, AgentRuntimeStatus.missing),
        (AgentPackage.claudeCode, AgentRuntimeStatus.missing),
        (AgentPackage.agentCLI, AgentRuntimeStatus.ready(version: "dev")),
    ])
    func anUnnumberedVersionCountsOnlyForAgentCLI(_ package: AgentPackage, expected: AgentRuntimeStatus) async throws {
        let runner = StubCommandRunner { CommandResult(exitCode: 0, stdout: "\n  dev \nmore\n", stderr: "", timedOut: false) }

        #expect(try await refreshedRuntime(package: package, runner: runner).status == expected)
    }

    @Test(arguments: [
        CommandResult(exitCode: 1, stdout: "dev\n", stderr: "", timedOut: false),
        CommandResult(exitCode: 0, stdout: " \n", stderr: "", timedOut: false),
    ])
    func agentCLIWithoutAUsableVersionIsMissing(_ result: CommandResult) async throws {
        #expect(try await refreshedRuntime(package: .agentCLI, runner: StubCommandRunner { result }).status == .missing)
    }

    @Test func withoutKnownPathsNeverFindsARealInstall() async throws {
        let package = AgentPackage.agentCLI.withoutKnownPaths()
        guard case .userInstalled(let executableName, _) = AgentPackage.agentCLI.installation else {
            Issue.record("agent-cli is user-installed")
            return
        }
        #expect(package.installation == .userInstalled(executableName: executableName, knownPaths: []))

        let home = try makeDirectory(withExecutable: false)
        let runner = StubCommandRunner { Issue.record("nothing should run without an executable"); return nil }
        let runtime = UserInstalledRuntime(
            package: package,
            runner: runner,
            environment: ["PATH": ""],
            homeDirectory: home
        )

        runtime.refresh()
        await runtime.refreshTask?.value

        #expect(runtime.status == .missing)
    }

    private func refreshedRuntime(package: AgentPackage, runner: StubCommandRunner) async throws -> UserInstalledRuntime {
        let directory = try makeDirectory(withExecutable: true)
        let runtime = UserInstalledRuntime(package: package, runner: runner, environment: [:], homeDirectory: directory)
        runtime.customExecutablePath = { directory.appendingPathComponent("opencode").path }
        runtime.refresh()
        await runtime.refreshTask?.value
        return runtime
    }

    private func makeRuntime(directory: URL, runner: StubCommandRunner) -> UserInstalledRuntime {
        UserInstalledRuntime(package: .opencode, runner: runner, environment: ["PATH": directory.path], homeDirectory: directory)
    }

    private func makeDirectory(withExecutable: Bool) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("agentboard-opencode-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if withExecutable {
            let file = directory.appendingPathComponent("opencode")
            try Data().write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        return directory
    }
}
