import Foundation

/// Local backup/restore of chats + workspace. No account, no network, no
/// third-party SDK: the backup is a single `.zip` (stored entries) the user
/// saves wherever they want (Files, iCloud Drive, Mac, AirDrop…).
///
/// Layout inside the zip:
///   manifest.json          — format version, createdAt, counts
///   sessions.json          — full SessionStoreState (all conversations)
///   preferences.json       — AppPreferences (no secrets; API keys stay in Keychain)
///   mcp-servers.json       — MCP server config WITHOUT tokens (tokenReference only)
///   workspace/<path>       — workspace files (bounded total size)
enum BackupService {
    static let formatVersion = 1
    /// Total cap for workspace files inside a backup.
    static let maximumWorkspaceBytes = 64 * 1024 * 1024
    /// Per-file cap.
    static let maximumFileBytes = 16 * 1024 * 1024

    struct Manifest: Codable, Sendable {
        let format: String
        let version: Int
        let createdAt: Date
        let sessionCount: Int
        let workspaceFileCount: Int
        let workspaceBytes: Int
    }

    enum BackupError: LocalizedError, Sendable {
        case workspaceTooLarge(Int)
        case empty
        case invalidBackup(String)

        var errorDescription: String? {
            switch self {
            case let .workspaceTooLarge(limit):
                return "Workspace vượt quá giới hạn sao lưu (\(limit / 1024 / 1024) MB)."
            case .empty: return "Không có dữ liệu để sao lưu."
            case let .invalidBackup(reason): return "Bản sao lưu không hợp lệ: \(reason)"
            }
        }
    }

    // MARK: - Export

    static func makeBackup(
        sessionStore: SessionStore,
        workspaceStore: WorkspaceStore,
        preferences: AppPreferences,
        mcpConfigurationStore: MCPConfigurationStore?
    ) async throws -> Data {
        let state = try await sessionStore.loadState()
        let sessionsJSON = String(data: try JSONEncoder().encode(state.sessions), encoding: .utf8) ?? "[]"

        let preferencesJSON = String(data: try JSONEncoder().encode(preferences), encoding: .utf8) ?? "{}"

        var mcpJSON = "[]"
        if let store = mcpConfigurationStore {
            let servers = (try? await store.load()) ?? []
            // Tokens are NEVER exported: only the tokenReference name is kept,
            // and the actual secret stays in this device's Keychain.
            mcpJSON = String(data: try JSONEncoder().encode(servers), encoding: .utf8) ?? "[]"
        }

        let workspaceRoot = try await workspaceStore.rootURL()
        var workspaceEntries: [ZipArchive.Entry] = []
        var totalBytes = 0
        let fileManager = FileManager.default
        if let enumerator = fileManager.enumerator(
            at: workspaceRoot,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) {
            for url in (enumerator.allObjects as? [URL] ?? []) {
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if values?.isDirectory == true { continue }
                let size = values?.fileSize ?? 0
                guard size <= maximumFileBytes else { continue }
                guard totalBytes + size <= maximumWorkspaceBytes else {
                    throw BackupError.workspaceTooLarge(maximumWorkspaceBytes)
                }
                let relative = url.path.replacingOccurrences(of: workspaceRoot.path + "/", with: "")
                guard !relative.isEmpty, !relative.hasPrefix(".git/") else { continue }
                let data = try Data(contentsOf: url, options: [.mappedIfSafe])
                workspaceEntries.append(ZipArchive.Entry(path: "workspace/\(relative)", data: data))
                totalBytes += size
            }
        }

        guard !state.sessions.isEmpty || !workspaceEntries.isEmpty else {
            throw BackupError.empty
        }

        let manifest = Manifest(
            format: "deepseek-harness-backup",
            version: formatVersion,
            createdAt: Date.now,
            sessionCount: state.sessions.count,
            workspaceFileCount: workspaceEntries.count,
            workspaceBytes: totalBytes
        )
        var entries: [ZipArchive.Entry] = [
            ZipArchive.Entry(path: "manifest.json", data: try JSONEncoder().encode(manifest)),
            ZipArchive.Entry(path: "sessions.json", data: Data(sessionsJSON.utf8)),
            ZipArchive.Entry(path: "preferences.json", data: Data(preferencesJSON.utf8)),
            ZipArchive.Entry(path: "mcp-servers.json", data: Data(mcpJSON.utf8))
        ]
        entries.append(contentsOf: workspaceEntries)
        return try ZipArchive.makeArchive(entries: entries)
    }

    // MARK: - Import

    struct RestoreResult: Sendable, Equatable {
        let sessionsAdded: Int
        let workspaceFilesWritten: Int
        let preferencesApplied: Bool
    }

    @MainActor
    static func restore(
        from data: Data,
        sessionStore: SessionStore,
        workspaceStore: WorkspaceStore,
        settingsStore: SettingsStore
    ) async throws -> RestoreResult {
        let entries = try ZipArchive.parse(data)
        guard let manifestEntry = entries.first(where: { $0.path == "manifest.json" }),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: manifestEntry.data),
              manifest.format == "deepseek-harness-backup"
        else {
            throw BackupError.invalidBackup("thiếu hoặc sai manifest.json")
        }

        var sessionsAdded = 0
        if let sessionsEntry = entries.first(where: { $0.path == "sessions.json" }),
           let sessions = try? JSONDecoder().decode([ConversationSession].self, from: sessionsEntry.data) {
            sessionsAdded = try await sessionStore.importSessions(sessions)
        }

        let workspaceRoot = try await workspaceStore.rootURL()
        var written = 0
        for entry in entries where entry.path.hasPrefix("workspace/") {
            let relative = String(entry.path.dropFirst("workspace/".count))
            // Path traversal guard: only plain relative paths inside the workspace.
            guard !relative.isEmpty,
                  !relative.hasPrefix("/"),
                  !relative.contains("..") else { continue }
            let destination = workspaceRoot.appendingPathComponent(relative, isDirectory: false)
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try entry.data.write(to: destination, options: .atomic)
            written += 1
        }

        var preferencesApplied = false
        if let prefEntry = entries.first(where: { $0.path == "preferences.json" }),
           let preferences = try? JSONDecoder().decode(AppPreferences.self, from: prefEntry.data),
           let validated = try? preferences.validated() {
            try settingsStore.saveAppPreferences(validated)
            preferencesApplied = true
        }

        return RestoreResult(
            sessionsAdded: sessionsAdded,
            workspaceFilesWritten: written,
            preferencesApplied: preferencesApplied
        )
    }
}

private extension Encodable {
    func toJSONString() throws -> String {
        String(data: try JSONEncoder().encode(self), encoding: .utf8) ?? "{}"
    }
}
