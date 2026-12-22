import Foundation

/// The catalog's backup copies from the command line (issue #395): the one
/// place a copy is restored.
enum BackupCommands {
    static let list = CommandSpec(
        id: "backup.list",
        summary: """
            Lists the backup copies of the library's catalog, newest first, and the catalogs that restores replaced. \
            Each has its name, date, size in bytes, kind (weekly, before-update or replaced), schema (current, older, \
            newer or unreadable) and whether backup restore can use a copy of that schema (damage is found only then). \
            Reads only, also while the app is open.
            """,
        access: .read,
        parameters: [LibraryCommands.libraryRoot],
        run: { invocation in
            let backups = CatalogBackups(try existingLibrary(invocation))
            return [
                "folder": .string(backups.folder.path),
                "backups": .array(try backups.all().map(describe)),
            ]
        })

    static let restore = CommandSpec(
        id: "backup.restore",
        summary: """
            Puts a backup copy, or a replaced catalog, in the place of the library's catalog, which is kept in the \
            backup folder. Edits, imports and albums made since the copy are gone from the library. Quit the app first.
            """,
        access: .write,
        needsCatalog: false,
        parameters: [
            CommandParameter("name", .string, "The copy's name, from backup list.", required: true, positional: true),
            LibraryCommands.libraryRoot,
        ],
        run: runRestore)

    /// The library's folder; its catalog may be damaged or missing.
    private static func existingLibrary(_ invocation: CommandInvocation) throws(CommandError) -> LibraryLocations {
        let locations = try invocation.environment.libraryLocations(invocation.arguments)
        guard FileManager.default.fileExists(atPath: locations.catalogDirectory.path) else {
            throw CommandError(.libraryNotFound, "No library at \(locations.catalogDirectory.deletingLastPathComponent().path)")
        }
        return locations
    }

    private static func describe(_ backup: CatalogBackup) -> JSONValue {
        let schema: String
        switch Swift.Result(catching: { try CatalogRestore.migrations(of: backup) }) {
        case .success(let migrations):
            schema = !migrations.unknown.isEmpty ? "newer" : migrations.missing.isEmpty ? "current" : "older"
        case .failure:
            schema = "unreadable"
        }
        return [
            "name": .string(backup.name),
            "date": .string(ISO8601DateFormatter().string(from: backup.date)),
            "size": JSONValue(backup.size),
            "kind": .string(backup.kind.rawValue),
            "schema": .string(schema),
            "usable": .bool(schema == "current" || schema == "older"),
        ]
    }

    private static func runRestore(_ invocation: CommandInvocation) async throws -> JSONValue {
        let backups = CatalogBackups(try existingLibrary(invocation))
        let name = invocation.arguments.string("name") ?? ""
        let result: CatalogRestore.Result
        do {
            result = try CatalogRestore.restore(name, in: backups)
        } catch {
            throw commandError(error, name: name)
        }
        var message = "The library now holds the copy \(name)."
        if let replaced = result.replaced { message += " The catalog it replaced is kept at \(replaced.path)." }
        if !result.missingMigrations.isEmpty {
            message += " The copy is from an older version of the app. A newer version updates it when it opens it; "
                + "to go on with the older version, open it with that one."
        }
        return [
            "restored": .string(name),
            "date": .string(ISO8601DateFormatter().string(from: result.restored.date)),
            "schema": .string(result.missingMigrations.isEmpty ? "current" : "older"),
            "replaced": JSONValue(result.replaced?.path),
            "message": .string(message),
        ]
    }

    private static func commandError(_ failure: CatalogRestore.Failure, name: String) -> CommandError {
        switch failure {
        case .notFound(let folder):
            CommandError(.backupNotFound, "There is no copy named \(name) in \(folder.path). Nothing was changed. See backup list.")
        case .damaged:
            CommandError(.damagedBackup, """
                The copy \(name) is damaged and can't be restored. Nothing was changed. Choose another from backup list.
                """)
        case .newer(let unknown):
            CommandError(.incompatibleBackup, """
                The copy \(name) was made by a newer version of the app (migrations \(unknown.joined(separator: ", ")) \
                are unknown to this one). Nothing was changed. Restore it with the matching photocli.
                """)
        case .inUse:
            CommandError(.libraryLocked, """
                Another command is reading the library. Nothing was changed. Wait for it to finish, then restore the copy again.
                """)
        case .failed(let reason):
            CommandError(.writeFailed, """
                The copy \(name) could not be restored (\(reason.text)). The library is as it was.
                """)
        }
    }
}
