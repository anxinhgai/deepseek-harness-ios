import Foundation
import XCTest
#if canImport(HarnessMobile)
@testable import HarnessMobile
#else
@testable import HarnessMobileCore
#endif

final class CloudSessionSyncTests: XCTestCase {
    func testSessionPayloadRoundTripsThroughCoding() throws {
        let payload = CloudSessionSync.SessionPayload(
            sessionID: "abc123",
            title: "Phiên thử nghiệm",
            revision: 7,
            archived: false,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            messagesJSON: "[{\"role\":\"user\"}]"
        )
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(CloudSessionSync.SessionPayload.self, from: data)
        XCTAssertEqual(decoded, payload)
    }

    func testSyncErrorDescriptionsAreVietnamese() {
        XCTAssertTrue(CloudSessionSync.SyncError.notSignedIn.localizedDescription.contains("iCloud"))
        XCTAssertTrue(CloudSessionSync.SyncError.payloadTooLarge(512 * 1024).localizedDescription.contains("512"))
    }

    func testAccountStatusDescription() {
        XCTAssertFalse(CloudSessionSync.AccountStatus(signedIn: false, description: "Chưa có Apple ID trên thiết bị").description.isEmpty)
        XCTAssertTrue(CloudSessionSync.AccountStatus(signedIn: true, description: "Đã đăng nhập Apple ID (iCloud)").signedIn)
    }

    func testAppPreferencesValidationRejectsOversizeGlobalPrompt() {
        var preferences = AppPreferences.default
        preferences.globalSystemPrompt = String(repeating: "x", count: 65 * 1024)
        XCTAssertThrowsError(try preferences.validated())
    }

    func testAppPreferencesRoundTrip() throws {
        var preferences = AppPreferences.default
        preferences.globalSystemPrompt = "Trả lời ngắn gọn bằng tiếng Việt."
        preferences.responseSpeed = .double
        preferences.syncEnabled = true
        let data = try JSONEncoder().encode(preferences)
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: data)
        XCTAssertEqual(decoded.globalSystemPrompt, "Trả lời ngắn gọn bằng tiếng Việt.")
        XCTAssertEqual(decoded.responseSpeed, .double)
        XCTAssertTrue(decoded.syncEnabled)
    }

    func testResponseSpeedModeParallelCap() {
        XCTAssertEqual(ResponseSpeedMode.standard.parallelToolCap, 2)
        XCTAssertEqual(ResponseSpeedMode.double.parallelToolCap, 4)
    }
}

extension CloudSessionSyncTests {
    func testZipArchiveRoundTrip() throws {
        let entries = [
            ZipArchive.Entry(path: "manifest.json", data: Data("{\"a\":1}".utf8)),
            ZipArchive.Entry(path: "workspace/hello.txt", data: Data("Xin chào tiếng Việt 🐳".utf8)),
            ZipArchive.Entry(path: "workspace/dir/binary.bin", data: Data([0, 1, 2, 255, 254, 0]))
        ]
        let zip = try ZipArchive.makeArchive(entries: entries)
        let parsed = try ZipArchive.parse(zip)
        XCTAssertEqual(parsed.count, 3)
        XCTAssertEqual(parsed[0].path, "manifest.json")
        XCTAssertEqual(String(decoding: parsed[1].data, as: UTF8.self), "Xin chào tiếng Việt 🐳")
        XCTAssertEqual(parsed[2].data, Data([0, 1, 2, 255, 254, 0]))
        XCTAssertEqual(try ZipArchive.entry("workspace/hello.txt", in: zip).data, entries[1].data)
        XCTAssertThrowsError(try ZipArchive.entry("missing.txt", in: zip))
    }

    func testZipCRC32KnownVector() {
        // CRC32 of "123456789" is 0xCBF43926.
        XCTAssertEqual(ZipArchive.crc32(Data("123456789".utf8)), 0xCBF43926)
    }
}
