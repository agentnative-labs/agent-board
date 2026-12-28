import Foundation

/// Single source of truth for canonicalizing and presenting project folder paths.
enum ProjectPathService {
    private static let gitEntryName = ".git"

    static func canonicalize(_ url: URL) -> URL {
        // `resolvingSymlinksInPath()` sometimes appends a trailing slash for already-canonical
        // paths; rebuilding the URL from the resolved path string keeps results comparable.
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        return URL(fileURLWithPath: resolved.path)
    }

    static func exists(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let found = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return found && isDirectory.boolValue
    }

    /// Direct child folders that can be projects, sorted by name. Throws when the folder cannot be
    /// read, so an unreadable folder is not mistaken for an empty one.
    static func subfolders(of url: URL) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
        return try FileManager.default
            .contentsOfDirectory(at: canonicalize(url), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            .filter { entry in
                // An entry that vanished since the listing is left out instead of failing the scan.
                guard let values = try? entry.resourceValues(forKeys: keys) else { return false }
                return values.isDirectory == true && values.isSymbolicLink != true && values.isPackage != true
            }
            .map(canonicalize)
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// `.git` is a folder in a normal clone and a file in a worktree or submodule.
    static func isGitRepository(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.appendingPathComponent(gitEntryName).path)
    }

    /// The same relative location under `newBase`; nil when `url` is not inside `oldBase`.
    static func rebase(_ url: URL, from oldBase: URL, to newBase: URL) -> URL? {
        let components = url.pathComponents
        let baseComponents = oldBase.pathComponents
        guard components.count > baseComponents.count, components.starts(with: baseComponents) else { return nil }
        let rebased = components.dropFirst(baseComponents.count).reduce(newBase) { $0.appendingPathComponent($1) }
        return URL(fileURLWithPath: rebased.path)
    }

    static func abbreviated(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = url.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
