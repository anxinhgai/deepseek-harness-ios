import SwiftUI

struct WorkStateView: View {
    @EnvironmentObject private var model: AppModel
    @State private var goalEditor: GoalEditorRequest?
    @State private var isClearGoalConfirmationPresented = false

    var body: some View {
        List {
            if let errorMessage = model.errorMessage {
                WorkStateErrorSection(message: errorMessage)
            }

            if model.hasResumableRun {
                ResumeRunSection()
            }

            if model.isRunning {
                CurrentRunSection(
                    step: model.currentStep,
                    activeToolStatus: model.activeToolStatus
                )
            }

            if let goal = model.workState.goal {
                Section {
                    WorkStateGoalRow(
                        goal: goal,
                        onEdit: {
                            goalEditor = GoalEditorRequest(
                                mode: .edit,
                                initialTitle: goal.title
                            )
                        },
                        onCreateReplacement: {
                            goalEditor = GoalEditorRequest(mode: .create)
                        },
                        onTransition: { status in
                            Task {
                                await model.applyGoalAction(.transition(to: status))
                            }
                        },
                        onClear: {
                            isClearGoalConfirmationPresented = true
                        }
                    )
                } header: { Label("Mục tiêu", systemImage: "scope") }
            } else {
                Section {
                    Button {
                        goalEditor = GoalEditorRequest(mode: .create)
                    } label: {
                        Label("Tạo mục tiêu phiên", systemImage: "scope")
                    }
                } header: { Label("Mục tiêu", systemImage: "scope") }
            }

            if !model.workState.plan.isEmpty {
                Section {
                    ForEach(model.workState.plan) { step in
                        WorkStateItemRow(title: step.title, status: step.status)
                    }
                } header: { Label("Kế hoạch", systemImage: "list.bullet.clipboard") }
            }

            if !model.workState.todos.isEmpty {
                Section {
                    ForEach(model.workState.todos) { item in
                        WorkStateItemRow(title: item.title, status: item.status)
                    }
                } header: { Label("Việc cần làm", systemImage: "checklist") }
            }

            if model.omittedContextMessages > 0 {
                Section {
                    Label {
                        Text(
                            "Đã lược \(model.omittedContextMessages) tin nhắn cũ hơn trước khi gửi mô hình, và giữ tóm tắt trạng thái tác vụ cục bộ."
                        )
                    } icon: {
                        Image(systemName: "internaldrive")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                } header: { Label("Quản trị ngữ cảnh", systemImage: "internaldrive") }
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Trạng thái tác vụ")
        .sheet(item: $goalEditor) { request in
            GoalEditorSheet(request: request)
        }
        .confirmationDialog(
            "Xóa mục tiêu hiện tại?",
            isPresented: $isClearGoalConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Xóa mục tiêu", role: .destructive) {
                Task {
                    await model.applyGoalAction(.clear)
                }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Mục tiêu sẽ bị gỡ khỏi phiên hiện tại, lịch sử trò chuyện, kế hoạch và việc cần làm không bị xóa.")
        }
    }

}

private struct WorkStateGoalRow: View {
    let goal: ConversationGoal
    let onEdit: () -> Void
    let onCreateReplacement: () -> Void
    let onTransition: (ConversationItemStatus) -> Void
    let onClear: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            HarnessIconTile(systemImage: goal.status.systemImage, tint: goal.status.tint)

            VStack(alignment: .leading, spacing: 3) {
                Text(goal.title)
                    .fixedSize(horizontal: false, vertical: true)
                HarnessStatusPill(
                    title: goal.status.title,
                    systemImage: goal.status.systemImage,
                    tint: goal.status.tint
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Menu {
                Button(action: onEdit) {
                    Label("Sửa mục tiêu", systemImage: "pencil")
                }

                ForEach(goal.status.allowedGoalTransitions, id: \.rawValue) { status in
                    Button {
                        onTransition(status)
                    } label: {
                        Label(status.actionTitle, systemImage: status.systemImage)
                    }
                }

                if goal.status == .completed {
                    Button(action: onCreateReplacement) {
                        Label("Tạo mục tiêu mới", systemImage: "plus")
                    }
                }

                Divider()

                Button(role: .destructive, action: onClear) {
                    Label("Xóa mục tiêu", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Thao tác mục tiêu")
            .accessibilityIdentifier("work-state-goal-menu")
        }
        .accessibilityElement(children: .contain)
    }
}

private struct GoalEditorRequest: Identifiable {
    enum Mode {
        case create
        case edit
    }

    let id = UUID()
    let mode: Mode
    let initialTitle: String

    init(mode: Mode, initialTitle: String = "") {
        self.mode = mode
        self.initialTitle = initialTitle
    }
}

@MainActor
private struct GoalEditorSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var isSaving = false

    let request: GoalEditorRequest

    init(request: GoalEditorRequest) {
        self.request = request
        _title = State(initialValue: request.initialTitle)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Kết quả mong muốn hoàn thành", text: $title, axis: .vertical)
                        .lineLimit(2...5)
                        .accessibilityIdentifier("goal-editor-field")
                } header: {
                    Label("Mục tiêu", systemImage: "scope")
                }
            }
            .navigationTitle(request.mode == .create ? "Tạo mục tiêu" : "Sửa mục tiêu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        save()
                    }
                    .disabled(
                        isSaving
                            || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .presentationDetents([.medium])
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        let action: ConversationGoalAction = switch request.mode {
        case .create:
            .create(title: title)
        case .edit:
            .edit(title: title)
        }
        Task { @MainActor in
            if await model.applyGoalAction(action) {
                dismiss()
            } else {
                isSaving = false
            }
        }
    }
}

private struct ResumeRunSection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Section {
            Button {
                model.errorMessage = nil
                model.resumePendingRun()
            } label: {
                Label("Tiếp tục từ điểm kiểm tra trên máy", systemImage: "arrow.clockwise.circle.fill")
                    .font(.headline)
            }
            .disabled(model.isRunning)
        } header: {
            Text("Tác vụ khôi phục được")
        } footer: {
            Text("Tiếp tục vòng chưa hoàn thành cuối cùng của phiên hiện tại. Khôi phục và vòng Agent đều thực thi trên điện thoại, không khởi động tác vụ máy chủ.")
        }
    }
}

private struct CurrentRunSection: View {
    let step: Int
    let activeToolStatus: String?

    var body: some View {
        Section {
            HStack(spacing: 12) {
                ProgressView()
                VStack(alignment: .leading, spacing: 3) {
                    Text("Bước Agent")
                    Text("Bước \(step)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                HarnessStatusPill(title: "Đang chạy", systemImage: "bolt.fill", tint: .green)
            }

            if let activeToolStatus {
                Label(activeToolStatus, systemImage: "wrench.and.screwdriver")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: { Label("Lần chạy hiện tại", systemImage: "arrow.trianglehead.2.clockwise.rotate.90") }
    }
}

private struct WorkStateItemRow: View {
    let title: String
    let status: ConversationItemStatus

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            HarnessIconTile(systemImage: status.systemImage, tint: status.tint, size: 28)

            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)

            HarnessStatusPill(
                title: status.title,
                systemImage: status.systemImage,
                tint: status.tint
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(status.title)
    }
}

private struct WorkStateErrorSection: View {
    @EnvironmentObject private var model: AppModel

    let message: String

    var body: some View {
        Section {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)

            Button("Đóng") {
                model.errorMessage = nil
            }
        } header: {
            Label("Thực thi thất bại", systemImage: "exclamationmark.triangle")
        }
    }
}

extension ConversationItemStatus {
    var title: String {
        switch self {
        case .pending:
            "Chờ xử lý"
        case .active:
            "Đang tiến hành"
        case .paused:
            "Đã tạm dừng"
        case .completed:
            "Đã xong"
        case .blocked:
            "Bị tắc"
        }
    }

    var actionTitle: String {
        switch self {
        case .pending:
            "Đánh dấu chờ xử lý"
        case .active:
            "Bắt đầu hoặc khôi phục"
        case .paused:
            "Tạm dừng mục tiêu"
        case .completed:
            "Đánh dấu đã hoàn thành"
        case .blocked:
            "Đánh dấu bị tắc"
        }
    }

    var systemImage: String {
        switch self {
        case .pending:
            "circle"
        case .active:
            "play.circle.fill"
        case .paused:
            "pause.circle.fill"
        case .completed:
            "checkmark.circle.fill"
        case .blocked:
            "exclamationmark.octagon.fill"
        }
    }

    var tint: Color {
        switch self {
        case .pending:
            .secondary
        case .active:
            .blue
        case .paused:
            .orange
        case .completed:
            .green
        case .blocked:
            .red
        }
    }
}
