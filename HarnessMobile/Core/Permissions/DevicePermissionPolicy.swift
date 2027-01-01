import Foundation

/// User-controlled policy: which device permissions the AI is allowed to
/// request/activate on its own when a tool needs them (the iOS system prompt
/// still appears; this only removes the hard failure). Configured per
/// capability in Settings → Quyền điện thoại → "AI tự xin quyền này".
enum DevicePermissionPolicy {
    static let storageKey = "app.permissions.aiAutoGrant.v1"

    /// True when the user allowed the AI to auto-request this capability.
    static func aiMayAutoRequest(_ capability: DevicePermissionCapability) -> Bool {
        let stored = (UserDefaults.standard.dictionary(forKey: storageKey) as? [String: Bool]) ?? [:]
        return stored[capability.rawValue] == true
    }

    static func setAIAutoRequest(_ capability: DevicePermissionCapability, _ enabled: Bool) {
        var stored = (UserDefaults.standard.dictionary(forKey: storageKey) as? [String: Bool]) ?? [:]
        stored[capability.rawValue] = enabled
        UserDefaults.standard.set(stored, forKey: storageKey)
    }

    static func allAIAutoGrant() -> [String: Bool] {
        (UserDefaults.standard.dictionary(forKey: storageKey) as? [String: Bool]) ?? [:]
    }
}
