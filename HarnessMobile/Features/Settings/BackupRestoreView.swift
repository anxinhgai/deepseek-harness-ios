import SwiftUI
import UniformTypeIdentifiers

/// Sao lưu & khôi phục dữ liệu CỤC BỘ — không cần tài khoản Google hay
/// dịch vụ nào: xuất toàn bộ đoạn chat + workspace + cài đặt ra một file
/// .zip duy nhất (lưu vào Files / iCloud Drive / Mac / AirDrop), nhập lại
/// khi đổi máy hoặc cài lại app. API key KHÔNG nằm trong bản sao lưu (vẫn ở
/// Keychain của máy cũ — nhập lại key khi khôi phục trên máy mới).
struct BackupRestoreView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isExporterPresented = false
    @State private var isImporterPresented = false
    @State private var exportURL: URL?
    @State private var statusMessage: String?
    @State private var isWorking = false

    var body: some View {
        Form {
            Section {
                Button {
                    Task {
                        isWorking = true
                        statusMessage = nil
                        defer { isWorking = false }
                        do {
                            exportURL = try await model.makeBackupFile()
                            isExporterPresented = true
                        } catch {
                            statusMessage = error.localizedDescription
                        }
                    }
                } label: {
                    if isWorking {
                        ProgressView()
                    } else {
                        Label("Xuất bản sao lưu (.zip)", systemImage: "square.and.arrow.up")
                    }
                }
                .disabled(isWorking)
                .accessibilityIdentifier("export-backup-button")

                Button {
                    isImporterPresented = true
                } label: {
                    Label("Nhập bản sao lưu (.zip)", systemImage: "square.and.arrow.down")
                }
                .accessibilityIdentifier("import-backup-button")

                if let statusMessage {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label("Sao lưu tay", systemImage: "externaldrive.badge.timemachine")
            } footer: {
                Text("Bản sao lưu chứa: toàn bộ các phiên chat, toàn bộ tệp trong không gian làm việc (tối đa 64 MB), cài đặt chung và cấu hình máy chủ MCP (không có token). API key không bao giờ được xuất — vẫn nằm trong Keychain của máy này. Nhập lại trên máy mới: chọn file .zip, các phiên trùng ID sẽ giữ bản trên máy hiện tại.")
            }

            Section {
                NavigationLink {
                    CloudSyncSettingsView()
                } label: {
                    SettingsLinkLabel(title: "Đồng bộ iCloud (Apple ID)", systemImage: "icloud.and.arrow.up", tint: .blue)
                }
                .accessibilityIdentifier("backup-open-icloud-sync")
            } header: {
                Label("Tùy chọn khác", systemImage: "icloud")
            } footer: {
                Text("Nếu muốn tự động đồng bộ các phiên chat giữa các máy của chính bạn thì bật Đồng bộ iCloud bằng Apple ID của thiết bị — không cần tài khoản Google. Bản sao lưu .zip ở trên dùng để chuyển sang máy khác hoặc lưu trữ dài hạn.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Sao lưu & Khôi phục")
        .fileExporter(
            isPresented: $isExporterPresented,
            document: exportURL.map { TemporaryFileDocument(url: $0) },
            contentType: .zip,
            defaultFilename: "deepseek-harness-backup-\(Int(Date.now.timeIntervalSince1970))"
        ) { result in
            exportURL = nil
            if case let .failure(error) = result {
                statusMessage = error.localizedDescription
            } else {
                statusMessage = "Đã xuất bản sao lưu. Hãy lưu file .zip vào nơi an toàn (Files, iCloud Drive, máy tính…)."
            }
        }
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: [.zip],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case let .success(urls):
                guard let url = urls.first else { return }
                let didStart = url.startAccessingSecurityScopedResource()
                Task {
                    isWorking = true
                    defer {
                        isWorking = false
                        if didStart { url.stopAccessingSecurityScopedResource() }
                    }
                    do {
                        let result = try await model.restoreBackup(from: url)
                        statusMessage = "Đã khôi phục: thêm \(result.sessionsAdded) phiên chat, ghi \(result.workspaceFilesWritten) tệp workspace\(result.preferencesApplied ? ", đã áp dụng cài đặt" : "")."
                    } catch {
                        statusMessage = error.localizedDescription
                    }
                }
            case let .failure(error):
                statusMessage = error.localizedDescription
            }
        }
    }
}

/// Wraps a temp file URL for UIDocumentPicker export.
private struct TemporaryFileDocument: FileDocument {
    let url: URL

    static var readableContentTypes: [UTType] { [.zip] }

    init(url: URL) {
        self.url = url
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("import-\(UUID().uuidString).zip")
        try data.write(to: temp)
        url = temp
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: url, options: .immediate)
    }
}
