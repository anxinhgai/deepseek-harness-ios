import SwiftUI

/// Tab "Xây dựng": bảng điều khiển gọn, đẹp để build tweak bằng Theos
/// ngay trên iPhone (chạy trong Linux iSH nhúng). Không có mục trả phí.
struct BuildView: View {
    @EnvironmentObject private var model: AppModel

    @State private var projects: [String] = []
    @State private var selectedProject = ""
    @State private var newProjectName = ""
    @State private var newPackageID = "com.example.tweak"
    @State private var isWorking = false
    @State private var log = ""

    var body: some View {
        Form {
            Section {
                if projects.isEmpty {
                    Text("Chưa có dự án Theos trong workspace. Bấm “Tạo dự án mới” hoặc chạy AI với công cụ theos_scaffold.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Dự án", selection: $selectedProject) {
                        ForEach(projects, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
                Button {
                    Task { await run { try await model.buildInstallTheos() } }
                } label: {
                    Label("Cài Theos vào iSH", systemImage: "arrow.down.circle")
                }
                .disabled(isWorking)
            } header: {
                Label("Dự án", systemImage: "folder")
            } footer: {
                Text("Lần đầu cần bật “Mạng Linux” trong Cài đặt để iSH tải gói và clone Theos.")
            }

            Section {
                TextField("Tên dự án (vd: MyTweak)", text: $newProjectName)
                    .autocorrectionDisabled()
                TextField("Package ID (vd: com.example.mytweak)", text: $newPackageID)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button {
                    Task {
                        await run {
                            try await model.buildScaffold(name: newProjectName, packageID: newPackageID)
                        }
                    }
                } label: {
                    Label("Tạo dự án mới", systemImage: "doc.badge.plus")
                }
                .disabled(newProjectName.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
            } header: {
                Label("Khung dự án", systemImage: "doc.badge.plus")
            }

            Section {
                Button {
                    Task { await run { try await model.buildMake(project: selectedProject) } }
                } label: {
                    Label("Build (make package)", systemImage: "hammer")
                }
                .disabled(selectedProject.isEmpty || isWorking)

                HStack {
                    Button {
                        Task { await run { try await model.buildPackage(project: selectedProject, artifact: "deb") } }
                    } label: {
                        Label(".deb", systemImage: "shippingbox")
                    }
                    .disabled(selectedProject.isEmpty || isWorking)
                    Button {
                        Task { await run { try await model.buildPackage(project: selectedProject, artifact: "ipa") } }
                    } label: {
                        Label(".ipa", systemImage: "appclip")
                    }
                    .disabled(selectedProject.isEmpty || isWorking)
                    Button {
                        Task { await run { try await model.buildPackage(project: selectedProject, artifact: "dylib") } }
                    } label: {
                        Label(".dylib", systemImage: "cpu")
                    }
                    .disabled(selectedProject.isEmpty || isWorking)
                }
            } header: {
                Label("Build & đóng gói", systemImage: "hammer")
            } footer: {
                Text("Artifact sinh ra nằm trong thư mục dự án của workspace — mở tab Tệp để xem và chia sẻ (AirDrop/Files).")
            }

            Section {
                if log.isEmpty {
                    Text(isWorking ? "Đang chạy…" : "Nhật ký sẽ hiện ở đây.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        Text(log)
                            .font(.caption.monospaced())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 260)
                }
            } header: {
                HStack {
                    Label("Nhật ký", systemImage: "doc.text")
                    Spacer()
                    if isWorking { ProgressView() }
                    Button("Xóa") { log = "" }
                        .font(.caption)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Xây dựng")
        .task {
            await refreshProjects()
        }
    }

    private func refreshProjects() async {
        projects = await model.buildListProjects()
        if selectedProject.isEmpty {
            selectedProject = projects.first ?? ""
        }
    }

    private func run(_ action: () async throws -> String) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let output = try await action()
            log = (log + "\n\n$ ❯\n" + output).trimmingCharacters(in: .whitespacesAndNewlines)
            await refreshProjects()
        } catch {
            log = (log + "\n\n❌ " + error.localizedDescription).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
