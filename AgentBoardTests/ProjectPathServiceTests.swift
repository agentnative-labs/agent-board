import Foundation
import Testing
@testable import AgentBoard

struct ProjectPathServiceTests {
    @Test func canonicalizeResolvesSymlinkedTmp() {
        let direct = ProjectPathService.canonicalize(URL(fileURLWithPath: "/tmp"))
        let viaPrivate = ProjectPathService.canonicalize(URL(fileURLWithPath: "/private/tmp"))

        #expect(direct == viaPrivate)
    }

    @Test func canonicalizeRemovesTrailingSlash() {
        let withSlash = ProjectPathService.canonicalize(URL(fileURLWithPath: "/tmp/"))

        #expect(withSlash.path == "/tmp")
    }

    @Test func abbreviatedReplacesHomeWithTilde() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let projectURL = home.appendingPathComponent("Developer/AgentBoard")

        #expect(ProjectPathService.abbreviated(projectURL) == "~/Developer/AgentBoard")
    }

    @Test func abbreviatedLeavesOtherPathsUnchanged() {
        let outsideHome = URL(fileURLWithPath: "/private/tmp/AgentBoard")

        #expect(ProjectPathService.abbreviated(outsideHome) == "/private/tmp/AgentBoard")
    }

    @Test func existsIsFalseForRegularFile() throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try "test".write(to: fileURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        #expect(ProjectPathService.exists(fileURL) == false)
    }

    private func makeTempDirectory(subfolders: [String] = []) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in subfolders {
            try FileManager.default.createDirectory(at: directory.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        return directory
    }

    @Test func subfoldersListsOnlyPlainFoldersSortedByName() throws {
        let directory = try makeTempDirectory(subfolders: ["beta", "Alpha", "item10", "item2", ".hidden", "Tool.app", "beta/nested"])
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data().write(to: directory.appendingPathComponent("file"))
        try FileManager.default.createSymbolicLink(
            at: directory.appendingPathComponent("link"),
            withDestinationURL: directory.appendingPathComponent("beta")
        )

        let subfolders = try ProjectPathService.subfolders(of: directory)

        #expect(subfolders.map(\.lastPathComponent) == ["Alpha", "beta", "item2", "item10"])
        #expect(subfolders.map(\.path) == subfolders.map { ProjectPathService.canonicalize($0).path })
    }

    @Test func subfoldersThrowsForAMissingFolderButNotForAnEmptyOne() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        #expect(try ProjectPathService.subfolders(of: directory).isEmpty)
        #expect(throws: (any Error).self) {
            try ProjectPathService.subfolders(of: directory.appendingPathComponent("missing"))
        }
    }

    @Test func isGitRepositoryAcceptsAGitFolderOrFile() throws {
        let directory = try makeTempDirectory(subfolders: ["clone/.git", "worktree", "plain"])
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data().write(to: directory.appendingPathComponent("worktree/.git"))

        #expect(ProjectPathService.isGitRepository(directory.appendingPathComponent("clone")))
        #expect(ProjectPathService.isGitRepository(directory.appendingPathComponent("worktree")))
        #expect(ProjectPathService.isGitRepository(directory.appendingPathComponent("plain")) == false)
    }

    @Test func rebaseKeepsTheRelativePathAndIgnoresOutsiders() {
        let old = URL(fileURLWithPath: "/work/old")
        let new = URL(fileURLWithPath: "/work/new")

        #expect(ProjectPathService.rebase(URL(fileURLWithPath: "/work/old/a/b"), from: old, to: new)?.path == "/work/new/a/b")
        #expect(ProjectPathService.rebase(URL(fileURLWithPath: "/work/older/a"), from: old, to: new) == nil)
        #expect(ProjectPathService.rebase(old, from: old, to: new) == nil)
    }
}
