import Foundation
import Testing
@testable import AgentBoard

struct ProjectTreeTests {
    private let root = URL(fileURLWithPath: "/work/root")

    private func makeProject(_ path: String, parentID: UUID? = nil) -> Project {
        Project(
            id: UUID(),
            name: path,
            path: URL(fileURLWithPath: path),
            defaultAgent: .default,
            parentID: parentID,
            createdAt: .now,
            updatedAt: .now
        )
    }

    private func folder(_ name: String) -> URL {
        URL(fileURLWithPath: root.path + "/" + name)
    }

    @Test func displayOrderPutsChildrenAfterTheirParentInArrayOrder() {
        let parent = makeProject("/work/root")
        let early = makeProject("/work/root/early", parentID: parent.id)
        let late = makeProject("/work/root/late", parentID: parent.id)
        let other = makeProject("/work/other")

        let order = ProjectTree.displayOrder([early, other, parent, late])

        #expect(order.map(\.id) == [other.id, parent.id, early.id, late.id])
    }

    @Test func aProjectWithAMissingParentIsTopLevel() {
        let orphan = makeProject("/work/orphan", parentID: UUID())
        let other = makeProject("/work/other")

        #expect(ProjectTree.displayOrder([orphan, other]).map(\.id) == [orphan.id, other.id])
        #expect(ProjectTree.parents(in: [orphan, other]).isEmpty)
    }

    @Test func childrenKeepArrayOrder() {
        let parent = makeProject("/work/root")
        let first = makeProject("/work/root/z", parentID: parent.id)
        let second = makeProject("/work/root/a", parentID: parent.id)

        #expect(ProjectTree.children(of: parent.id, in: [first, parent, second]).map(\.id) == [first.id, second.id])
    }

    @Test func adoptionPlanSortsEverySubfolderIntoItsCase() {
        let parent = makeProject(root.path)
        let adopted = makeProject(folder("adopted").path, parentID: parent.id)
        let topLevel = makeProject(folder("top").path)
        let withChildren = makeProject(folder("group").path)
        let grandchild = makeProject(folder("group/inner").path, parentID: withChildren.id)
        let otherParent = makeProject("/work/other")
        let foreignChild = makeProject(folder("foreign").path, parentID: otherParent.id)

        let plan = ProjectTree.adoptionPlan(
            parentID: parent.id,
            parentPath: root,
            subfolders: [folder("adopted"), folder("foreign"), folder("fresh"), folder("group"), folder("top")],
            projects: [parent, adopted, topLevel, withChildren, grandchild, otherParent, foreignChild]
        )

        #expect(plan.new.map(\.path) == [folder("fresh").path])
        #expect(plan.moving == [topLevel.id])
        #expect(plan.skipped.map(\.path) == [folder("foreign").path, folder("group").path])
    }

    @Test func adoptionPlanWorksBeforeTheParentExists() {
        let topLevel = makeProject(folder("top").path)
        let withChildren = makeProject(folder("group").path)
        let inner = makeProject(folder("group/inner").path, parentID: withChildren.id)

        let plan = ProjectTree.adoptionPlan(
            parentID: nil,
            parentPath: root,
            subfolders: [folder("fresh"), folder("group"), folder("top")],
            projects: [topLevel, withChildren, inner]
        )

        #expect(plan.new.map(\.path) == [folder("fresh").path])
        #expect(plan.moving == [topLevel.id])
        #expect(plan.skipped.map(\.path) == [folder("group").path])
    }

    @Test func adoptionPlanNeverTouchesTheParentItself() {
        let parent = makeProject(root.path)

        let plan = ProjectTree.adoptionPlan(parentID: parent.id, parentPath: root, subfolders: [root], projects: [parent])

        #expect(plan == ProjectTree.AdoptionPlan())
    }
}
