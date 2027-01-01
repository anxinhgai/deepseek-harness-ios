import Foundation
import UniformTypeIdentifiers

/// AppModel glue for local backup/restore (export/import one .zip file).
extension AppModel {
    /// Builds the backup zip into a temp file and returns its URL for export.
    func makeBackupFile() async throws -> URL {
        let data = try await BackupService.makeBackup(
            sessionStore: sessionStore,
            workspaceStore: workspaceStore,
            preferences: appPreferences,
            mcpConfigurationStore: mcpConfigurationStore
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("deepseek-harness-backup-\(Int(Date.now.timeIntervalSince1970)).zip")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Imports a backup zip: merges sessions, writes workspace files, applies
    /// preferences. Local sessions always win on ID conflict.
    func restoreBackup(from url: URL) async throws -> BackupService.RestoreResult {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        let result = try await BackupService.restore(
            from: data,
            sessionStore: sessionStore,
            workspaceStore: workspaceStore,
            settingsStore: settingsStore
        )
        appPreferences = (try? settingsStore.loadAppPreferences()) ?? appPreferences
        await refreshSessionSummaries()
        await refreshWorkspace()
        await refreshMCPSnapshots()
        return result
    }
}
