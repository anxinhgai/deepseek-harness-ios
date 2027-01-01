import Foundation
import XCTest
#if canImport(HarnessMobile)
@testable import HarnessMobile
#else
@testable import HarnessMobileCore
#endif


private func isDenied(_ verdict: ISHSystemGuard.Verdict) -> Bool {
    if case .denied = verdict { return true }
    return false
}

private func isAllowed(_ verdict: ISHSystemGuard.Verdict) -> Bool {
    if case .allowed = verdict { return true }
    return false
}

final class EventKitWriteToolsTests: XCTestCase {
    func testISHSystemGuardDeniesForkBomb() {
        let verdict = ISHSystemGuard.evaluate(":(){ :|:& };:")
        XCTAssertEqual(verdict, .denied)
    }

    func testISHSystemGuardDeniesRawDeviceWrite() {
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("dd if=/dev/zero of=/dev/sda")))
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("cat /dev/urandom > /dev/kmem")))
    }

    func testISHSystemGuardDeniesShutdownAndMkfs() {
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("shutdown -h now")))
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("reboot")))
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("mkfs.ext4 /dev/sda1")))
    }

    func testISHSystemGuardDeniesKillInit() {
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("kill -9 1")))
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("killall init")))
    }

    func testISHSystemGuardDeniesSystemRootDeletion() {
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("rm -rf /")))
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("rm -rf /etc /usr /bin")))
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("chmod -R 777 /usr")))
    }

    func testISHSystemGuardDeniesProtectedPackageRemoval() {
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("apk del alpine-base")))
        XCTAssertTrue(isDenied(ISHSystemGuard.evaluate("apk del busybox")))
    }

    func testISHSystemGuardAllowsWorkspaceWork() {
        XCTAssertTrue(isAllowed(ISHSystemGuard.evaluate("ls -la /workspace")))
        XCTAssertTrue(isAllowed(ISHSystemGuard.evaluate("mkdir -p /workspace/demo && echo ok > /workspace/demo/a.txt")))
        XCTAssertTrue(isAllowed(ISHSystemGuard.evaluate("rm -rf /workspace/old-project")))
        XCTAssertTrue(isAllowed(ISHSystemGuard.evaluate("cd /tmp && curl example.com")))
    }

    func testMCPHTTPConfigurationRequiresHTTPSURL() throws {
        let http = MCPStdioServerConfiguration(
            serverName: "remote",
            command: "",
            transport: .http,
            url: "https://mcp.example.com/sse"
        )
        let config = MCPClientConfiguration(server: http, httpToken: nil)
        XCTAssertNoThrow(try config.validate())

        let bad = MCPStdioServerConfiguration(
            serverName: "remote",
            command: "",
            transport: .http,
            url: "http://insecure.example.com"
        )
        XCTAssertThrowsError(try MCPClientConfiguration(server: bad, httpToken: nil).validate())
    }

    func testMCPStdioConfigurationRoundTripsWithTransportFields() throws {
        let original = MCPStdioServerConfiguration(
            serverName: "remote",
            command: "",
            args: [],
            env: [:],
            cwd: nil,
            transport: .http,
            url: "https://mcp.example.com/mcp",
            tokenReference: CredentialReference(rawValue: "mcp.remote.token")
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MCPStdioServerConfiguration.self, from: data)
        XCTAssertEqual(decoded, original)
        // Token value must never be part of the encoded configuration.
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Bearer"))
    }

    func testUtilityToolNamesAreStable() {
        for name in ["text_stats", "hash_text", "base64_codec", "url_codec", "json_tool", "diff_text", "random_secret", "uuid_generate", "device_storage", "clipboard_history"] {
            XCTAssertTrue(UtilityToolKit.approvedNames.contains(name), name)
        }
    }

    func testQRAndEventKitToolNamesAreStable() {
        for name in QRCodeToolKit.approvedNames { XCTAssertFalse(name.isEmpty) }
        for name in EventKitWriteToolKit.approvedNames { XCTAssertFalse(name.isEmpty) }
        XCTAssertTrue(EventKitWriteToolKit.approvedNames.contains("calendar_create_event"))
        XCTAssertTrue(EventKitWriteToolKit.approvedNames.contains("reminder_create"))
    }
}
