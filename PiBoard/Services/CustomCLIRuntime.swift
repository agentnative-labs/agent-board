import Foundation
import Observation

/// Ready when `custom-agent.json` names an executable file. The tool reports no version, so a fixed label stands in.
@MainActor
@Observable
final class CustomCLIRuntime: AgentRuntime {
    nonisolated static let unversioned = "unversioned"

    let package = AgentPackage.custom
    let config: CustomAgentConfig?
    private(set) var status: AgentRuntimeStatus = .unknown
    private(set) var activeVersion: String?
    private(set) var executable: URL?
    @ObservationIgnored var versionsInUse: @MainActor () -> Set<String> = { [] }
    @ObservationIgnored private let homeDirectory: URL
    @ObservationIgnored private let isExecutable: (URL) -> Bool

    init(
        config: CustomAgentConfig?,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        isExecutable: @escaping (URL) -> Bool = { FileManager.default.isExecutableFile(atPath: $0.path) }
    ) {
        self.config = config
        self.homeDirectory = homeDirectory
        self.isExecutable = isExecutable
    }

    func activeEntry() throws -> (version: String, entry: URL) {
        guard case .ready(let version) = status, let executable else {
            throw PiRuntimeManagerError.noActiveVersion
        }
        return (version, executable)
    }

    // A single stat, cheap enough for the main actor.
    func refresh() {
        let found = config.map { $0.executableURL(home: homeDirectory) }.flatMap { isExecutable($0) ? $0 : nil }
        executable = found
        activeVersion = found.map { _ in Self.unversioned }
        status = found.map { _ in .ready(version: Self.unversioned) } ?? .missing
    }
}
