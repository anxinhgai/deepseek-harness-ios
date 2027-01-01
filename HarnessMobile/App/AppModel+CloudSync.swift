import Foundation

/// AppModel glue for the opt-in iCloud sync surface in Settings. Sign-in is
/// the device's Apple ID (CloudKit account status); no third-party OAuth SDK is
/// linked, per the project dependency audit.
extension AppModel {
    var syncAccountStatusText: String {
        syncAccountStatus?.description ?? "Chưa kiểm tra"
    }

    var isSyncEnabled: Bool {
        appPreferences.syncEnabled
    }

    /// Refresh the Apple ID (iCloud) account status used by the sync toggle.
    func refreshSyncAccountStatus() async {
        syncAccountStatus = await CloudSessionSync.shared.accountStatus()
    }

    func setSyncEnabled(_ enabled: Bool) async {
        var preferences = appPreferences
        preferences.syncEnabled = enabled
        appPreferences = preferences
        try? settingsStore.saveAppPreferences(preferences)
        if enabled {
            await syncNow()
        }
    }

    /// One sync round: push local sessions, then pull remote ones newer than the
    /// local revision. Import is additive: a remote session that does not exist
    /// locally is created as an archived shell so the user can open it; existing
    /// local sessions are never overwritten by a stale remote copy.
    func syncNow() async {
        guard appPreferences.syncEnabled else { return }
        let sync = CloudSessionSync.shared
        await refreshSyncAccountStatus()
        guard syncAccountStatus?.signedIn == true else {
            syncStatusMessage = CloudSessionSync.SyncError.notSignedIn.localizedDescription
            return
        }
        do {
            let localSessions = try await sessionStore.listSessions()
            var revisions: [String: Int] = [:]
            for summary in localSessions {
                revisions[summary.id.uuidString.lowercased()] = summary.revision
                let payload = try await makeSyncPayload(for: summary)
                try await sync.push(payload)
            }
            let remote = try await sync.pull(since: revisions)
            for payload in remote where revisions[payload.sessionID] == nil {
                try? await importRemoteSession(payload)
            }
            syncStatusMessage = "Đã đồng bộ \(localSessions.count) phiên cục bộ, nhận thêm \(remote.count) phiên từ iCloud."
            await refreshSessionSummaries()
        } catch {
            syncStatusMessage = error.localizedDescription
        }
    }

    private func makeSyncPayload(for summary: ConversationSessionSummary) async throws -> CloudSessionSync.SessionPayload {
        let messages = try await sessionStore.session(id: summary.id).messages
        let capped = Array(messages.prefix(400))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let messagesJSON = String(data: try encoder.encode(capped), encoding: .utf8) ?? "[]"
        return CloudSessionSync.SessionPayload(
            sessionID: summary.id.uuidString.lowercased(),
            title: summary.title,
            revision: summary.revision,
            archived: summary.isArchived,
            updatedAt: summary.updatedAt,
            messagesJSON: messagesJSON
        )
    }

    private func importRemoteSession(_ payload: CloudSessionSync.SessionPayload) async throws {
        guard let sessionID = UUID(uuidString: payload.sessionID) else { return }
        let existing = try await sessionStore.listSessions()
        if existing.contains(where: { $0.id == sessionID }) { return }
        _ = try await sessionStore.createSession(
            id: sessionID,
            title: payload.title.isEmpty ? "Phiên từ iCloud" : payload.title
        )
    }
}
