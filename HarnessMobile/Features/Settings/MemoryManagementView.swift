import SwiftUI
import UniformTypeIdentifiers

struct MemoryManagementView: View {
    @EnvironmentObject private var model: AppModel
    @State private var recordPendingDeletion: MemoryRecord?
    @State private var isPreparingExport = false
    @State private var isFileExporterPresented = false
    @State private var exportDocument: ConversationExportFileDocument?
    @State private var manualFactText = ""
    @State private var isConfirmingForgetAll = false

    var body: some View {
        List {
            brainSection

            sessionSection

            Section {
                if model.memoryRecords.isEmpty {
                    Label("Không có bộ nhớ đã lưu", systemImage: "brain")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.memoryRecords) { record in
                        MemoryRecordRow(record: record) {
                            recordPendingDeletion = record
                        }
                    }
                }
                DisclosureGroup("Phạm vi lưu trữ & gửi") {
                    Text("Bộ nhớ chỉ lưu trên máy này. AI ghi nhớ khi bạn nhờ tường minh qua memory_write; ứng dụng cũng tự học các điều bạn khẳng định rõ ràng trong chat (tên, nghề, nơi ở, sở thích, mục tiêu, cách trả lời mong muốn) thành hồ sơ người dùng. Bạn xoá từng mục hoặc quên tất cả bất cứ lúc nào. Nội dung được nhắc lại có thể được gửi tới nhà cung cấp mô hình bạn cấu hình.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, HarnessTheme.Spacing.xSmall)
                }
            } header: {
                Label("Bộ nhớ đã lưu", systemImage: "brain.head.profile")
            }

            Section {
                Button {
                    prepareExport()
                } label: {
                    Label(isPreparingExport ? "Đang chuẩn bị xuất" : "Xuất JSON", systemImage: "square.and.arrow.up")
                }
                .disabled(isPreparingExport)
                .accessibilityIdentifier("memory-export-json")
            } header: {
                Label("Xuất", systemImage: "square.and.arrow.up")
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Bộ nhớ")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.activeSessionID) {
            await model.refreshMemory()
        }
        .refreshable {
            await model.refreshMemory()
        }
        .confirmationDialog(
            "Xóa bộ nhớ này?",
            isPresented: Binding(
                get: { recordPendingDeletion != nil },
                set: { if !$0 { recordPendingDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: recordPendingDeletion
        ) { record in
            Button("Xóa", role: .destructive) {
                Task { await model.deleteMemory(id: record.id) }
            }
            Button("Hủy", role: .cancel) {}
        } message: { record in
            Text("Thao tác này sẽ xóa vĩnh viễn bộ nhớ \(scopeLabel(for: record)) này, không thể hoàn tác.")
        }
        .confirmationDialog(
            "Quên mọi điều đã học?",
            isPresented: $isConfirmingForgetAll,
            titleVisibility: .visible
        ) {
            Button("Quên tất cả điều đã học", role: .destructive) {
                Task { await model.forgetAllLearnedFacts() }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Mọi hồ sơ tự học và điều bạn dạy sẽ bị xoá khỏi bộ nhớ trên máy này. Các ghi chú AI tự lưu tường minh vẫn giữ nguyên.")
        }
        .fileExporter(
            isPresented: $isFileExporterPresented,
            document: exportDocument,
            contentType: .json,
            defaultFilename: "Harness-Memory"
        ) { result in
            exportDocument = nil
            if case let .failure(error) = result {
                model.presentError(error)
            }
        }
    }

    private var brainSection: some View {
        Section {
            Text("Bộ não tự học từ những gì bạn khẳng định trong chat (tên, nghề nghiệp, nơi ở, tuổi, sở thích, mục tiêu, điều dặn, cách trả lời mong muốn...). Hồ sơ chỉ lưu trên máy này, được nhắc lại cho AI ở các phiên sau, và bạn xoá được từng mục hoặc quên tất cả bất cứ lúc nào.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Dạy AI nhớ thêm điều gì đó...", text: $manualFactText)
                    .textFieldStyle(.roundedBorder)
                Button("Lưu") {
                    saveManualFact()
                }
                .disabled(manualFactText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("memory-add-fact")
            }
            Button(role: .destructive) {
                isConfirmingForgetAll = true
            } label: {
                Label("Quên mọi điều đã học", systemImage: "trash")
            }
            .accessibilityIdentifier("memory-forget-all")
        } header: {
            Label("Bộ não của bạn", systemImage: "brain.head.profile")
        }
    }

    private func saveManualFact() {
        let trimmed = manualFactText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manualFactText = ""
        Task { await model.addUserMemoryFact(trimmed) }
    }

    private func prepareExport() {
        guard !isPreparingExport else { return }
        isPreparingExport = true
        Task { @MainActor in
            defer { isPreparingExport = false }
            do {
                exportDocument = ConversationExportFileDocument(data: try await model.memoryExportData())
                isFileExporterPresented = true
            } catch {
                model.presentError(error)
            }
        }
    }

    private var sessionSection: some View {
        Section {
            Toggle("Cho phép dùng bộ nhớ đã lưu", isOn: memoryEnabledBinding)
                .disabled(!hasActiveSession)
                .accessibilityHint("Sau khi tắt, phiên này sẽ không tiêm hay đọc bộ nhớ đã lưu.")
            DisclosureGroup("Thuyết minh bộ nhớ phiên") {
                Text(sessionExplanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, HarnessTheme.Spacing.xSmall)
            }
        } header: {
            Label("Phiên hiện tại", systemImage: "bubble.left.and.bubble.right")
        }
    }

    private var hasActiveSession: Bool {
        model.activeSessionID != nil
    }

    private var sessionExplanation: String {
        hasActiveSession
            ? "Sau khi tắt, phiên này sẽ không tiêm hay đọc bộ nhớ đã lưu. Bật lại sẽ không xóa bản ghi nào."
            : "Hiện không có phiên khả dụng nên không đổi được công tắc này."
    }

    private var memoryEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.isMemoryEnabledForActiveSession },
            set: { isEnabled in
                Task { await model.setMemoryEnabledForActiveSession(isEnabled) }
            }
        )
    }

    private func scopeLabel(for record: MemoryRecord) -> String {
        switch record.scope {
        case .global:
            "Toàn cục"
        case .session:
            "Phạm vi phiên"
        }
    }
}

private struct MemoryRecordRow: View {
    let record: MemoryRecord
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: HarnessTheme.Spacing.medium) {
            HarnessIconTile(
                systemImage: record.scope == .global ? "globe" : "bubble.left.and.bubble.right",
                tint: record.scope == .global ? .accentColor : .secondary
            )

            VStack(alignment: .leading, spacing: HarnessTheme.Spacing.small) {
                Text(record.content)
                    .lineLimit(4)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: HarnessTheme.Spacing.small) {
                        metadataPill
                        metadataText
                    }

                    VStack(alignment: .leading, spacing: HarnessTheme.Spacing.xSmall) {
                        metadataPill
                        metadataText
                    }
                }
            }

            Spacer(minLength: HarnessTheme.Spacing.small)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Xóa bộ nhớ")
            .accessibilityHint("Xóa bộ nhớ đã lưu này.")
        }
        .padding(.vertical, HarnessTheme.Spacing.xSmall)
        .accessibilityElement(children: .contain)
    }

    private var scopeLabel: String {
        switch record.scope {
        case .global:
            "Toàn cục"
        case .session:
            "Phạm vi phiên"
        }
    }

    private var metadataPill: some View {
        HarnessStatusPill(
            title: scopeLabel,
            systemImage: record.scope == .global ? "globe" : "bubble.left",
            tint: record.scope == .global ? .accentColor : .secondary
        )
    }

    private var metadataText: some View {
        Text("\(record.provenance == .explicitModelWrite ? "Mô hình lưu tường minh" : "Người dùng quản lý") · \(record.createdAt, format: .dateTime.year().month().day().hour().minute())")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
