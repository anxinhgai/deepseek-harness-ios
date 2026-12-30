import AppIntents
import Foundation
import Combine

@MainActor
final class AppIntentInboxNotifier: ObservableObject {
    static let shared = AppIntentInboxNotifier()

    /// This is a wake-up signal only. Intent payloads are durably stored by
    /// `AppIntentInboxStore`, so concurrent invocations cannot overwrite one
    /// another while the app is suspended or not yet running.
    @Published private(set) var revision = 0

    private init() {}

    func signalWorkAvailable() {
        revision &+= 1
    }
}

private enum HarnessAppIntentInbox {
    static let store = AppIntentInboxStore()

    static func enqueue(_ request: AppIntentInboxRequest) async throws {
        _ = try await store.enqueue(request)
        await MainActor.run {
            AppIntentInboxNotifier.shared.signalWorkAvailable()
        }
    }
}

struct ComposeHarnessTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Bắt đầu tác vụ trong Harness"
    static let description = IntentDescription(
        "Mở Harness, và đặt tác vụ vào ô nhập. Yêu cầu mô hình chỉ bắt đầu sau khi bạn xác nhận gửi."
    )
    static let openAppWhenRun = true

    @Parameter(
        title: "Tác vụ",
        description: "Nội dung tác vụ giao cho Harness"
    )
    var task: String?

    func perform() async throws -> some IntentResult {
        let request = try AppIntentInboxRequest(
            action: .sendPrompt,
            prompt: task
        )
        try await HarnessAppIntentInbox.enqueue(request)
        return .result()
    }
}

struct ListHarnessSessionsIntent: AppIntent {
    static let title: LocalizedStringResource = "Liệt kê phiên Harness"
    static let description = IntentDescription("Liệt kê tiêu đề, ID và thời gian cập nhật của phiên Harness trên máy.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let sessions = try await SessionStore().listSessions(includeArchived: false)
            .sorted { $0.updatedAt > $1.updatedAt }
        guard !sessions.isEmpty else {
            return .result(value: "Không có phiên khả dụng.")
        }
        let formatter = ISO8601DateFormatter()
        let output = sessions.map { session in
            "\(session.title) | \(session.id.uuidString) | \(formatter.string(from: session.updatedAt))"
        }.joined(separator: "\n")
        return .result(value: output)
    }
}

struct GetHarnessSessionStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Lấy trạng thái phiên Harness"
    static let description = IntentDescription("Đọc trạng thái lưu bền và hình chiếu chạy hiện tại của một phiên Harness trên máy.")
    static let openAppWhenRun = false

    @Parameter(title: "ID phiên")
    var sessionID: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let id = try Self.parseSessionID(sessionID)
        let session = try await SessionStore().session(id: id)
        let isRunning = try await HarnessAppIntentInbox.store.isSessionRunning(id)
        let state = isRunning ? "Đang chạy" : "Trống"
        return .result(
            value: "\(session.title) | \(id.uuidString) | \(state) | Tin nhắn \(session.summary.messageCount) | \(ISO8601DateFormatter().string(from: session.updatedAt))"
        )
    }

    fileprivate static func parseSessionID(_ value: String) throws -> UUID {
        guard let id = UUID(uuidString: value.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw AppIntentInboxError.invalidRequest
        }
        return id
    }
}

struct OpenHarnessSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Mở phiên Harness"
    static let description = IntentDescription("Mở phiên trên máy chỉ định trong Harness.")
    static let openAppWhenRun = true

    @Parameter(title: "ID phiên")
    var sessionID: String

    func perform() async throws -> some IntentResult {
        let id = try GetHarnessSessionStatusIntent.parseSessionID(sessionID)
        let session = try await SessionStore().session(id: id)
        guard !session.isArchived else { throw SessionStoreError.sessionArchived(id) }
        try await HarnessAppIntentInbox.enqueue(
            AppIntentInboxRequest(action: .openSession, sessionID: id)
        )
        return .result()
    }
}

struct RetryHarnessSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Thử lại phiên Harness"
    static let description = IntentDescription("Chạy lại từ tin nhắn người dùng cuối cùng của phiên trên máy chỉ định.")
    static let openAppWhenRun = true

    @Parameter(title: "ID phiên")
    var sessionID: String

    func perform() async throws -> some IntentResult {
        let id = try GetHarnessSessionStatusIntent.parseSessionID(sessionID)
        let session = try await SessionStore().session(id: id)
        guard !session.isArchived else { throw SessionStoreError.sessionArchived(id) }
        try await HarnessAppIntentInbox.enqueue(
            AppIntentInboxRequest(action: .retryLatestUserMessage, sessionID: id)
        )
        return .result()
    }
}

struct SendHarnessPromptIntent: AppIntent {
    static let title: LocalizedStringResource = "Gửi tác vụ Harness"
    static let description = IntentDescription("Tạo tác vụ trong Harness và thực thi theo quyền và chính sách phê duyệt sẵn có.")
    static let openAppWhenRun = true

    @Parameter(title: "Tác vụ")
    var prompt: String

    @Parameter(title: "ID phiên", default: nil)
    var sessionID: String?

    func perform() async throws -> some IntentResult {
        let resolvedSessionID = try sessionID.map(GetHarnessSessionStatusIntent.parseSessionID)
        if let resolvedSessionID {
            let session = try await SessionStore().session(id: resolvedSessionID)
            guard !session.isArchived else { throw SessionStoreError.sessionArchived(resolvedSessionID) }
        }
        try await HarnessAppIntentInbox.enqueue(
            AppIntentInboxRequest(
                action: .sendPrompt,
                sessionID: resolvedSessionID,
                prompt: prompt
            )
        )
        return .result()
    }
}

struct HarnessAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ComposeHarnessTaskIntent(),
            phrases: [
                "Bắt đầu tác vụ bằng \(.applicationName)",
                "Viết tác vụ trong \(.applicationName)"
            ],
            shortTitle: "Bắt đầu tác vụ Harness",
            systemImageName: "bolt.horizontal.circle"
        )
        AppShortcut(
            intent: SendHarnessPromptIntent(),
            phrases: [
                "Gửi tác vụ bằng \(.applicationName)",
                "Thực thi tác vụ trong \(.applicationName)"
            ],
            shortTitle: "Gửi tác vụ Harness",
            systemImageName: "paperplane"
        )
        AppShortcut(
            intent: ListHarnessSessionsIntent(),
            phrases: ["Liệt kê phiên \(.applicationName)"],
            shortTitle: "Liệt kê phiên Harness",
            systemImageName: "list.bullet"
        )
        AppShortcut(
            intent: GetHarnessSessionStatusIntent(),
            phrases: ["Lấy trạng thái phiên \(.applicationName)"],
            shortTitle: "Trạng thái phiên",
            systemImageName: "info.circle"
        )
        AppShortcut(
            intent: OpenHarnessSessionIntent(),
            phrases: ["Mở phiên \(.applicationName)"],
            shortTitle: "Mở phiên Harness",
            systemImageName: "arrow.up.right.square"
        )
        AppShortcut(
            intent: RetryHarnessSessionIntent(),
            phrases: ["Thử lại phiên \(.applicationName)"],
            shortTitle: "Thử lại phiên Harness",
            systemImageName: "arrow.clockwise"
        )
    }
}
