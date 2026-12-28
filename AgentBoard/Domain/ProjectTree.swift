import Foundation

/// The one-level nesting of projects, derived from the flat array and each project's `parentID`.
enum ProjectTree {
    struct AdoptionPlan: Equatable, Sendable {
        var new: [URL] = []
        var moving: [UUID] = []
        var skipped: [URL] = []
    }

    /// Child to parent; a child whose parent is missing is left out, so it counts as top-level.
    static func parents(in projects: [Project]) -> [UUID: UUID] {
        let ids = Set(projects.map(\.id))
        return projects.reduce(into: [:]) { parents, project in
            guard let parentID = project.parentID, ids.contains(parentID) else { return }
            parents[project.id] = parentID
        }
    }

    /// Top-level projects in array order, each followed by its children in array order.
    static func displayOrder(_ projects: [Project]) -> [Project] {
        let parents = parents(in: projects)
        let childrenByParent = Dictionary(grouping: projects.filter { parents[$0.id] != nil }, by: { parents[$0.id] })
        return projects
            .filter { parents[$0.id] == nil }
            .flatMap { [$0] + (childrenByParent[$0.id] ?? []) }
    }

    static func children(of parentID: UUID, in projects: [Project]) -> [Project] {
        projects.filter { $0.parentID == parentID }
    }

    /// What adding `subfolders` under a parent would do. All URLs must be canonical because paths are
    /// compared as strings. `parentID` is nil while the parent has not been added yet.
    static func adoptionPlan(parentID: UUID?, parentPath: URL, subfolders: [URL], projects: [Project]) -> AdoptionPlan {
        let parents = parents(in: projects)
        let idsWithChildren = Set(parents.values)
        let projectsByPath = Dictionary(grouping: projects, by: \.path.path)

        var plan = AdoptionPlan()
        for folder in subfolders where folder.path != parentPath.path {
            guard let matches = projectsByPath[folder.path] else {
                plan.new.append(folder)
                continue
            }
            // Paths are not unique, so several projects can share this folder.
            let movable = matches.filter {
                parents[$0.id] == nil && !idsWithChildren.contains($0.id) && $0.id != parentID
            }
            let isAlreadyAdopted = parentID != nil && matches.contains { parents[$0.id] == parentID }
            if !movable.isEmpty {
                plan.moving += movable.map(\.id)
            } else if !isAlreadyAdopted {
                plan.skipped.append(folder)
            }
        }
        return plan
    }
}
