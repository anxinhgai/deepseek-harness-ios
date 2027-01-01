import Foundation

/// App-wide (not per-session) preferences persisted in UserDefaults through
/// `SettingsStore`. Per-session overrides still live in `AgentConfiguration`.
struct AppPreferences: Codable, Sendable, Equatable {
    /// Global custom system prompt used when the active session does not set
    /// its own `customSystemPrompt`.
    var globalSystemPrompt: String?
    /// Global default response speed. Per-chat override wins when present.
    var responseSpeed: ResponseSpeedMode = .standard
    /// Opt-in iCloud (Apple ID) sync of local sessions. Off by default.
    var syncEnabled: Bool = false
    /// "Tiết kiệm token": giảm ngân sách kết quả công cụ (8 KiB → 4 KiB),
    /// cửa sổ hiển thị 80 → 40 tin nhắn và ngưỡng nén ngữ cảnh 80% → 60%.
    /// Không đụng vào nội dung thật của tin nhắn người dùng hay của AI.
    var tokenSaverMode: Bool = false
    /// Mạng của Linux iSH (guest internet). Tắt mặc định để giảm overhead;
    /// bật lại khi cần tải gói trong iSH.
    var ishNetworkEnabled: Bool = true

    static let `default` = AppPreferences()

    func validated() throws -> AppPreferences {
        var copy = self
        if let prompt = copy.globalSystemPrompt {
            let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.utf8.count <= 64 * 1_024 else {
                throw AppPreferencesError.systemPromptTooLarge(64 * 1_024)
            }
            copy.globalSystemPrompt = trimmed.isEmpty ? nil : trimmed
        }
        return copy
    }
}

enum AppPreferencesError: LocalizedError, Sendable {
    case systemPromptTooLarge(Int)

    var errorDescription: String? {
        switch self {
        case let .systemPromptTooLarge(limit):
            return "System prompt toàn cục vượt quá \(limit) byte."
        }
    }
}
