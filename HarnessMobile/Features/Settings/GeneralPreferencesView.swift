import SwiftUI

/// "Cài đặt chung": system prompt toàn cục cho moi phiên + toc do phan hoi
/// mac dinh cua ung dung. Ca hai duoc luu trong SettingsStore (khong chua key).
struct GeneralPreferencesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var systemPromptDraft: String = ""
    @State private var statusMessage: String?
    @State private var isSaving = false

    var body: some View {
        Form {
            Section {
                TextEditor(text: $systemPromptDraft)
                    .frame(minHeight: 140)
                    .font(.body)
                    .accessibilityLabel("System prompt toàn cục")
                Button {
                    save()
                } label: {
                    if isSaving {
                        ProgressView()
                    } else {
                        Label("Lưu system prompt", systemImage: "tray.and.arrow.down")
                    }
                }
                .disabled(isSaving)
                .accessibilityIdentifier("save-global-system-prompt")
                if let statusMessage {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label("System prompt toàn cục", systemImage: "text.alignleft")
            } footer: {
                Text("Áp dụng cho mọi phiên mới khi phiên đó không tự đặt system prompt riêng. Không bao giờ gửi kèm API key; chỉ thị cho mô hình cách trả lời (ngôn ngữ, phong cách, gioi han).")
            }

            Section {
                Picker("Tốc độ phản hồi mặc định", selection: Binding(
                    get: { model.appPreferences.responseSpeed },
                    set: { speed in
                        do {
                            try model.updateGlobalResponseSpeed(speed)
                            statusMessage = "Đã lưu tốc độ mặc định: \(speed.title)."
                        } catch {
                            statusMessage = error.localizedDescription
                        }
                    }
                )) {
                    ForEach(ResponseSpeedMode.allCases) { speed in
                        Text(speed.title).tag(speed)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("global-response-speed-picker")
                Text("Nhanh x2 chạy song song tối đa 4 công cụ an toàn cùng lúc (mặc định 2). Có thể đổi riêng cho từng phiên bằng nút não trong khung nhập chat hoặc lệnh /speed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Label("Tốc độ phản hồi", systemImage: "hare")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Cài đặt chung")
        .onAppear {
            systemPromptDraft = model.appPreferences.globalSystemPrompt ?? ""
        }
    }

    private func save() {
        isSaving = true
        statusMessage = nil
        defer { isSaving = false }
        do {
            try model.updateGlobalSystemPrompt(systemPromptDraft)
            statusMessage = systemPromptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Đã gỡ system prompt toàn cục."
                : "Đã lưu \(systemPromptDraft.utf8.count) byte system prompt toàn cục."
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

/// "Đồng bộ iCloud": bật/tắt đồng bộ phiên chat lên iCloud bằng Apple ID
/// của thiết bị (CloudKit private database). Không dùng dịch vụ bên thứ ba;
/// không đồng bộ API key hay tệp nhạy cảm.
struct CloudSyncSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isWorking = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { model.isSyncEnabled },
                    set: { enabled in
                        Task {
                            isWorking = true
                            defer { isWorking = false }
                            await model.setSyncEnabled(enabled)
                        }
                    }
                )) {
                    Label("Đồng bộ qua iCloud", systemImage: "icloud")
                }
                .disabled(isWorking)
                .accessibilityIdentifier("sync-toggle")

                LabeledContent("Tài khoản", value: model.syncAccountStatusText)
                if model.syncAccountStatus?.signedIn == false {
                    Text("Đăng nhập iCloud trong Cài đặt → tên của bạn ở đầu trang để bật đồng bộ. Ứng dụng dùng đúng Apple ID của thiết bị, không cần tài khoản Google hay dịch vụ bên thứ ba.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label("Đồng bộ phiên chat", systemImage: "icloud.and.arrow.up")
            } footer: {
                Text("Chỉ đồng bộ tiêu đề, mốc thời gian và nội dung tin nhắn của phiên (tối đa 512 KiB/phiên, 400 tin nhắn gần nhất). API key luôn ở lại Keychain trên máy này và không bao giờ được đồng bộ.")
            }

            Section {
                Button {
                    Task {
                        isWorking = true
                        defer { isWorking = false }
                        await model.syncNow()
                    }
                } label: {
                    if isWorking {
                        ProgressView()
                    } else {
                        Label("Đồng bộ ngay", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(isWorking || !model.isSyncEnabled)
                .accessibilityIdentifier("sync-now-button")
                if let message = model.syncStatusMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label("Thao tác", systemImage: "bolt")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Đồng bộ iCloud")
        .task {
            await model.refreshSyncAccountStatus()
        }
    }
}
