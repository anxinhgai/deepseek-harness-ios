import CryptoKit
import Foundation

/// Per-chat quick controls: thinking on/off + effort level, response speed
/// (x2), and the session's own workspace folder. All persist through the
/// existing session control state (`controlState.modelConfiguration`) or
/// `SettingsStore` for app-wide preferences.
extension AppModel {
    /// Effective response speed: the session override wins; otherwise the
    /// global preference from Settings applies.
    var effectiveResponseSpeed: ResponseSpeedMode {
        controlState.modelConfiguration?.responseSpeed ?? appPreferences.responseSpeed
    }

    /// Effective reasoning mode for the active session (for the in-chat UI).
    var effectiveReasoningMode: ReasoningMode {
        effectiveConfiguration.reasoningMode
    }

    /// Change the reasoning/thinking mode of the active session without
    /// opening the model picker. Applies from the next model request.
    func setSessionReasoningMode(_ mode: ReasoningMode) async throws {
        guard !isRunning else {
            throw AppCommandError.invalidState("Phiên đang chạy; đổi mức suy nghĩ khi phiên kết thúc.")
        }
        var draft = effectiveConfiguration
        draft.reasoningMode = mode
        draft.effort = mode == .providerDefault ? nil : mode
        try await setSessionModelConfiguration(draft)
    }

    /// Toggle the x2 response speed for the active session.
    func setSessionResponseSpeed(_ speed: ResponseSpeedMode) async throws {
        guard !isRunning else {
            throw AppCommandError.invalidState("Phiên đang chạy; đổi tốc độ khi phiên kết thúc.")
        }
        var draft = effectiveConfiguration
        draft.responseSpeed = speed
        try await setSessionModelConfiguration(draft)
    }

    /// Cửa sổ hiển thị tin nhắn trong chat (giảm khi bật tiết kiệm token).
    var effectiveRenderedMessageLimit: Int {
        appPreferences.tokenSaverMode ? 40 : 80
    }

    /// Ngân sách kết quả công cụ khi nén ngữ cảnh (byte).
    var effectiveToolResultBudgetBytes: Int {
        appPreferences.tokenSaverMode ? 4 * 1_024 : ToolResultPruner.defaultMaxBytes
    }

    /// Ngưỡng nén ngữ cảnh theo tỉ lệ cửa sổ mô hình.
    var effectiveCompactionThresholdRatio: Double {
        appPreferences.tokenSaverMode ? 0.6 : 0.8
    }

    /// Models available for the active provider profile (for the effort sheet).
    var availableModels: [ProviderModel] {
        if let profile = activeProviderProfile, !profile.models.isEmpty {
            return profile.models
        }
        let descriptor = ModelProviderCatalog.descriptor(for: effectiveConfiguration.providerID)
        return descriptor.builtInModels
    }

    /// Workspace folder dedicated to the active chat session. Mirrors
    /// WorkspaceStore.sessionWorkspacePath (pure digest of the session id)
    /// so callers in synchronous UI contexts can use it directly.
    func activeSessionWorkspacePath() -> String {
        guard let activeSessionID else { return "Sessions/" }
        let digest = SHA256.hash(data: Data(activeSessionID.uuidString.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
            .prefix(24)
        return "Sessions/session-" + digest
    }

    // MARK: - App-wide preferences

    func updateGlobalSystemPrompt(_ prompt: String) throws {
        var preferences = appPreferences
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        preferences.globalSystemPrompt = trimmed.isEmpty ? nil : trimmed
        appPreferences = try preferences.validated()
        try settingsStore.saveAppPreferences(appPreferences)
    }

    func updateGlobalResponseSpeed(_ speed: ResponseSpeedMode) throws {
        var preferences = appPreferences
        preferences.responseSpeed = speed
        appPreferences = try preferences.validated()
        try settingsStore.saveAppPreferences(appPreferences)
    }

    // MARK: - Remote server connection test

    /// "Test kết nối" for one configured server: resolves the bearer token
    /// from Keychain (if any), probes the server, and returns a human-readable
    /// result for the Settings alert.
    func testMCPServer(_ configured: MCPConfiguredServer) async -> String {
        let server = configured.server
        var token: String?
        if let reference = server.tokenReference, let url = server.url {
            let origin = (URL(string: url)?.host).map { "https://\($0)" } ?? url
            token = try? await credentialStore.readAPIKey(for: reference, expectedOrigin: origin)
        }
        let configuration = MCPClientConfiguration(server: server, httpToken: token)
        do {
            let result = try await mcpRegistry.probe(configuration)
            var text = "Kết nối thành công: \(result.toolCount) công cụ từ \(result.serverInfo)."
            if !result.stderrTail.isEmpty {
                text += "\nstderr: \(String(result.stderrTail.prefix(300)))"
            }
            return text
        } catch {
            return "Thất bại: \(error.localizedDescription)"
        }
    }

    /// Store (or clear) the bearer token for a remote server in Keychain. The
    /// token never lands in the JSON configuration file or in any prompt/log.
    func saveMCPServerToken(
        _ token: String,
        forServerName serverName: String,
        url: String
    ) async throws {
        let reference = CredentialReference(rawValue: "mcp.\(serverName).token")
        let origin = (URL(string: url)?.host).map { "https://\($0)" } ?? url
        let normalized = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.isEmpty {
            try await credentialStore.deleteAPIKey(for: reference)
        } else {
            try await credentialStore.saveAPIKey(normalized, for: reference, origin: origin)
        }
    }

    func mcpServerTokenConfigured(_ configured: MCPConfiguredServer) async -> Bool {
        guard let reference = configured.server.tokenReference else { return false }
        let url = configured.server.url ?? ""
        let origin = (URL(string: url)?.host).map { "https://\($0)" } ?? url
        return (try? await credentialStore.readAPIKey(for: reference, expectedOrigin: origin)) != nil
    }
}

