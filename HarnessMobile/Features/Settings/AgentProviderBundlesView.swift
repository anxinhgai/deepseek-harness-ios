import SwiftUI

struct AgentProviderBundlesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                ForEach(model.providerBundles) { bundle in
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: binding(for: bundle)) {
                            Label {
                                Text(bundle.displayName)
                            } icon: {
                                HarnessIconTile(
                                    systemImage: bundle.id == .codex ? "terminal" : "text.bubble",
                                    tint: bundle.enabled ? .accentColor : .secondary,
                                    size: 28
                                )
                            }
                        }
                        installStatus(for: bundle)
                        installActions(for: bundle)
                        Text("Nguồn cố định: \(bundle.installPayload.packageName)@\(bundle.installPayload.version)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                DisclosureGroup("Cài đặt & Bảo mật") {
                    Text("URL, SHA-256, danh tính gói npm, tên CLI và lệnh đều đến từ manifest tích hợp không sửa được. Tải xuống sẽ kiểm tra rồi thay thế nguyên tử; thất bại hoặc hủy sẽ giữ phiên bản cũ. Trình cài đặt không đọc API Key của dịch vụ mô hình.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Bundle Agent tích hợp")
            } footer: {
                Text("Cài đặt hoàn tất trong iSH trên điện thoại, kiểm tra tải xuống rồi thay thế nguyên tử.")
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Điều phối Agent")
        .alert("Thiết lập Bundle thất bại", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .task {
            await model.refreshProviderBundleInstallStatuses()
        }
    }

    @ViewBuilder
    private func installStatus(for bundle: AgentProviderBundle) -> some View {
        let status = model.providerBundleInstallStatus(bundle.id)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if status.phase.isActive {
                ProgressView()
                    .controlSize(.small)
            } else {
                HarnessIconTile(
                    systemImage: status.phase == .installed ? "checkmark.seal.fill" : "shippingbox",
                    tint: status.phase == .installed ? .green : .secondary,
                    size: 28
                )
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(status.message)
                    .font(.caption)
                if let version = status.installedVersion {
                    Text("Phiên bản đã kiểm chứng \(version)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func installActions(for bundle: AgentProviderBundle) -> some View {
        let status = model.providerBundleInstallStatus(bundle.id)
        HStack(spacing: 12) {
            if status.phase.isActive {
                Button("Hủy") {
                    model.cancelProviderBundleInstall(bundle.id)
                }
                .buttonStyle(.bordered)
            } else {
                Button(status.phase == .installed ? "Cài lại" : "Cài vào điện thoại") {
                    model.startProviderBundleInstall(
                        bundle.id,
                        reinstall: status.phase == .installed
                    )
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func binding(for bundle: AgentProviderBundle) -> Binding<Bool> {
        Binding(
            get: { model.providerBundle(bundle.id)?.enabled == true },
            set: { enabled in
                do {
                    try model.setProviderBundleEnabled(bundle.id, enabled: enabled)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        )
    }
}
