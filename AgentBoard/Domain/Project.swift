import Foundation

struct Project: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var path: URL
    var defaultAgent: AgentKind
    var trustsPiResources = false
    // One level only: a project with a parent never has children.
    var parentID: UUID? = nil
    var createdAt: Date
    var updatedAt: Date
}
