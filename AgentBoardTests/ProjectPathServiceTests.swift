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
}
