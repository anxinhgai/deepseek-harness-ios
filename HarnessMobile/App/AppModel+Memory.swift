import Foundation

@MainActor
extension AppModel {
    func refreshMemory() async {
        let sessionID = activeSessionID
        do {
            let records = try await memoryStore.list()
            let isEnabled: Bool
            if let sessionID {
                isEnabled = try await memoryStore.isEnabled(for: sessionID)
            } else {
                isEnabled = true
            }
            memoryRecords = records
            guard activeSessionID == sessionID else { return }
            isMemoryEnabledForActiveSession = isEnabled
        } catch {
            presentError(error)
        }
    }

    func setMemoryEnabledForActiveSession(_ isEnabled: Bool) async {
        guard let sessionID = activeSessionID else {
            presentError(MemoryManagementError.noActiveSession)
            return
        }
        do {
            try await memoryStore.setEnabled(isEnabled, for: sessionID)
            guard activeSessionID == sessionID else { return }
            isMemoryEnabledForActiveSession = isEnabled
        } catch {
            presentError(error)
        }
    }

    func deleteMemory(id: UUID) async {
        do {
            try await memoryStore.delete(id: id)
            memoryRecords.removeAll { $0.id == id }
        } catch {
            presentError(error)
        }
    }

    func memoryExportData() async throws -> Data {
        try await memoryStore.exportData()
    }

    // MARK: - Bộ não tự học hồ sơ người dùng

    /// Học từ chính lời người dùng vừa nhắn: trích các điều họ khẳng định
    /// (tên, nghề, nơi ở, sở thích, mục tiêu...) rồi lưu dài hạn trên máy.
    /// Thất bại khi học không bao giờ làm gián đoạn việc gửi tin.
    func learnUserProfileFacts(from text: String) async {
        let facts = UserProfileFactExtractor.facts(from: text)
        guard !facts.isEmpty else { return }
        var changed = false
        for fact in facts {
            let saved = try? await memoryStore.upsertUserFact(
                keyPrefix: fact.key,
                content: fact.content
            )
            if saved == true { changed = true }
        }
        if changed { await refreshMemory() }
    }

    /// Người dùng tự dạy một điều để nhớ (ô nhập ở màn hình Bộ nhớ).
    func addUserMemoryFact(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            _ = try await memoryStore.upsertUserFact(keyPrefix: "", content: trimmed)
            await refreshMemory()
        } catch {
            presentError(error)
        }
    }

    /// Quên mọi điều đã học (giữ nguyên các ghi chú do model tự lưu tường minh).
    func forgetAllLearnedFacts() async {
        do {
            _ = try await memoryStore.deleteUserManagedFacts()
            await refreshMemory()
        } catch {
            presentError(error)
        }
    }
}

enum MemoryManagementError: LocalizedError, Sendable, Equatable {
    case noActiveSession

    var errorDescription: String? {
        switch self {
        case .noActiveSession:
            "No active conversation is available for this memory setting."
        }
    }
}
