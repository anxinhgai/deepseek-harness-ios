import CloudKit
import Foundation

/// Opt-in iCloud (Apple ID) sync for local sessions using the private CloudKit
/// database. This is the account sign-in path for the app: instead of a third
/// party OAuth SDK (which the project's dependency audit forbids), sign-in
/// uses the Apple ID already signed into the device, and sync rides CloudKit's
/// own encrypted private database — no custom server, no credentials in code.
/// Everything stays off unless the user enables "Đồng bộ" in Settings.
actor CloudSessionSync {
    static let shared = CloudSessionSync()

    private let containerIdentifier = "iCloud.com.llf.harnessmobile"
    private var cachedContainer: CKContainer?
    private let zoneID: CKRecordZone.ID
    private let recordType = "HarnessSession"
    private let maximumPayloadBytes = 512 * 1_024

    enum SyncError: LocalizedError, Sendable {
        case notSignedIn
        case quotaExceeded
        case networkUnavailable
        case payloadTooLarge(Int)
        case unknown(String)

        var errorDescription: String? {
            switch self {
            case .notSignedIn:
                return "Chưa đăng nhập Apple ID (iCloud) trên thiết bị này. Vào Cài đặt hệ thống → tên của bạn → iCloud để đăng nhập."
            case .quotaExceeded:
                return "iCloud của bạn đã hết quota dung lượng; giải phóng dung lượng rồi thử lại."
            case .networkUnavailable:
                return "Không có mạng hoặc iCloud chưa sẵn sàng. Thử lại sau."
            case let .payloadTooLarge(limit):
                return "Dữ liệu phiên vượt quá giới hạn đồng bộ (\(limit) byte). Phiên quá lớn sẽ không được tải lên."
            case let .unknown(message):
                return message
            }
        }
    }

    struct AccountStatus: Sendable, Equatable {
        let signedIn: Bool
        let description: String
    }

    struct SessionPayload: Codable, Sendable, Equatable {
        let sessionID: String
        let title: String
        let revision: Int
        let archived: Bool
        let updatedAt: Date
        let messagesJSON: String
    }

    init() {
        self.zoneID = CKRecordZone.ID(zoneName: "HarnessMobile", ownerName: CKCurrentUserDefaultName)
    }

    /// Dựng CKContainer rất dễ chết cứng: thiếu entitlement
    /// com.apple.developer.icloud-container-identifiers (vd bản ký lại làm
    /// mất entitlements) thì init ném NSInvalidArgumentException dạng
    /// Objective-C — Swift không bắt được, app văng ngay khi chạm Đồng bộ.
    /// Chỉ dựng container sau khi các probe nil-trả (không ném) xác nhận
    /// iCloud khả dụng; ngược lại các hàm bên dưới báo trạng thái
    /// "chưa đăng nhập / thiếu quyền" thay vì crash.
    private var container: CKContainer? {
        if let cachedContainer { return cachedContainer }
        guard FileManager.default.ubiquityIdentityToken != nil,
              FileManager.default.containerURL(forUbiquityContainerIdentifier: containerIdentifier) != nil else {
            return nil
        }
        let created = CKContainer(identifier: containerIdentifier)
        cachedContainer = created
        return created
    }

    private var unavailableStatus: AccountStatus {
        AccountStatus(
            signedIn: false,
            description: "Chưa đăng nhập iCloud, hoặc bản cài thiếu quyền iCloud (entitlements). Đăng nhập Apple ID ở Cài đặt iOS \u2192 tên của bạn \u2192 iCloud; nếu vẫn báo lỗi này, hãy cài lại bản build đã nhúng entitlements."
        )
    }

    func accountStatus() async -> AccountStatus {
        guard let container else { return unavailableStatus }
        do {
            let status = try await container.accountStatus()
            switch status {
            case .available:
                return AccountStatus(signedIn: true, description: "Đã đăng nhập Apple ID (iCloud)")
            case .noAccount:
                return AccountStatus(signedIn: false, description: "Chưa có Apple ID trên thiết bị")
            case .restricted:
                return AccountStatus(signedIn: false, description: "Apple ID bị hạn chế trên thiết bị này")
            case .couldNotDetermine:
                return AccountStatus(signedIn: false, description: "Không xác định được trạng thái Apple ID")
            @unknown default:
                return AccountStatus(signedIn: false, description: "Trạng thái Apple ID không rõ")
            }
        } catch {
            return AccountStatus(signedIn: false, description: "Không kiểm tra được iCloud: \(error.localizedDescription)")
        }
    }

    private var database: CKDatabase? {
        container?.privateCloudDatabase
    }

    private func ensureZone() async throws {
        guard let database else { throw SyncError.unknown(unavailableStatus.description) }
        do {
            _ = try await database.save(CKRecordZone(zoneID: zoneID))
        } catch {
            let nsError = error as NSError
            if nsError.domain == CKErrorDomain, nsError.code == CKError.zoneNotFound.rawValue {
                throw SyncError.unknown("Vùng dữ liệu chưa tồn tại")
            }
            // "already exists" style errors are fine.
            if nsError.domain == CKErrorDomain && (nsError.code == 47 || nsError.code == CKError.serverRecordChanged.rawValue) {
                return
            }
            throw mapError(nsError)
        }
    }

    /// Push one session payload. Payloads above the cap are refused so a huge
    /// chat cannot blow the CloudKit record limit.
    func push(_ payload: SessionPayload) async throws {
        guard await accountStatus().signedIn else { throw SyncError.notSignedIn }
        let data = try JSONEncoder().encode(payload)
        guard data.count <= maximumPayloadBytes else {
            throw SyncError.payloadTooLarge(maximumPayloadBytes)
        }
        try await ensureZone()
        let recordID = CKRecord.ID(recordName: payload.sessionID, zoneID: zoneID)
        let record = CKRecord(recordType: recordType, recordID: recordID)
        record["title"] = payload.title
        record["revision"] = payload.revision
        record["archived"] = payload.archived ? 1 : 0
        record["updatedAt"] = payload.updatedAt
        record["payload"] = data.base64EncodedString()
        guard let database else { throw SyncError.unknown(unavailableStatus.description) }
        try await database.save(record)
    }

    /// Pull all session payloads newer than the given revision map.
    func pull(since revisions: [String: Int]) async throws -> [SessionPayload] {
        guard await accountStatus().signedIn else { throw SyncError.notSignedIn }
        try await ensureZone()
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
        query.sortDescriptors = [NSSortDescriptor(key: "updatedAt", ascending: false)]
        var results: [SessionPayload] = []
        let operation = CKQueryOperation(query: query)
        operation.zoneID = zoneID
        operation.resultsLimit = 200
        var records: [CKRecord] = []
        operation.recordMatchedBlock = { _, recordResult in
            if case let .success(record) = recordResult {
                records.append(record)
            }
        }
        guard let database else { throw SyncError.unknown(unavailableStatus.description) }
        try await withCheckedThrowingContinuation { continuation in
            operation.queryResultBlock = { result in
                switch result {
                case .success:
                    continuation.resume(returning: ())
                case let .failure(error):
                    continuation.resume(throwing: error)
                }
            }
            database.add(operation)
        }
        for record in records {
            guard let encoded = record["payload"] as? String,
                  let data = Data(base64Encoded: encoded),
                  let payload = try? JSONDecoder().decode(SessionPayload.self, from: data) else {
                continue
            }
            if let known = revisions[payload.sessionID], known >= payload.revision {
                continue
            }
            results.append(payload)
        }
        return results
    }

    private func mapError(_ error: NSError) -> SyncError {
        guard error.domain == CKErrorDomain else {
            return .unknown(error.localizedDescription)
        }
        switch CKError.Code(rawValue: error.code) {
        case .networkUnavailable, .networkFailure:
            return .networkUnavailable
        case .quotaExceeded:
            return .quotaExceeded
        case .notAuthenticated:
            return .notSignedIn
        default:
            return .unknown(error.localizedDescription)
        }
    }
}
