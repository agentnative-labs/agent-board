/// A project can sit under a parent folder's project; deleting the parent takes its children along.
enum Migration009_ProjectParent {
    static let migration = Migration(
        version: 9,
        sql: """
        ALTER TABLE projects ADD COLUMN parent_id TEXT REFERENCES projects(id) ON DELETE CASCADE;
        """
    )
}
