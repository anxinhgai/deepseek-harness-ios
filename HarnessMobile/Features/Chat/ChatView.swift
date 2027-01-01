import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ChatView: View {
    @EnvironmentObject private var model: AppModel

    @State private var conversationMode = ConversationMode.chat
    @StateObject private var trajectoryState = TrajectoryViewState()
    @State private var draft = ""
    @State private var isQuickControlsPresented = false
    @State private var isModelEffortSheetPresented = false
    @State private var isSessionsSheetPresented = false
    @State private var isCameraPresented = false
    @State private var isFileImporterPresented = false
    @State private var triggerSuggestions: InputTriggerSuggestionSnapshot?
    @State private var editingQueuedInput: QueuedAgentInput?
    @State private var queuedEditText = ""
    @State private var editingUserMessage: AgentMessage?
    @State private var userMessageEditText = ""
    @State private var isSettingsPresented = false
    @State private var isJobsPresented = false
    @State private var isSessionOptionsPresented = false
    @State private var isSessionWorkspacePresented = false
    @State private var shareItem: ShareItem?
    @State private var isSchedulePanelPresented = false
    @State private var isExportFormatPresented = false
    @State private var pendingSheetAfterDismissal: DeferredChatSheet?

    private enum DeferredChatSheet {
        case settings
        case jobs
        case schedule
        case export
        case sessionModelPicker
        case agentPresetPicker
    }
    @State private var isFileExporterPresented = false
    @State private var exportDocument: ConversationExportFileDocument?
    @State private var exportContentType = UTType.json
    @State private var exportFilename = "Harness-Conversation"
    @FocusState private var isInputFocused: Bool

    private var breadcrumbInset: some View {
        Group {
            if model.visibleSessionPath.count > 1 {
                SessionBreadcrumbBar(
                    path: model.visibleSessionPath,
                    onOpen: { node in
                        Task { await model.openVisibleSessionPathNode(node) }
                    }
                )
            }
        }
    }

    private var composerModelChipTitle: String {
        let effort: String = model.effectiveReasoningMode == .off
            ? "Tắt"
            : model.effectiveReasoningMode.title
        let speed = model.effectiveResponseSpeed == .double ? " · x2" : ""
        return "\(model.effectiveConfiguration.model) · \(effort)\(speed)"
    }

    private var toolbarSessionSubtitle: String {
        "\(model.effectiveConfiguration.model) \u{00B7} \(model.interactionMode.title)"
    }

    private var sessionModelPickerButton: some View {
        Button {
            model.isSessionModelPickerRequested = true
        } label: {
            VStack(spacing: 1) {
                Text(activeSessionTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Circle()
                        .fill(model.isRunning ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 5, height: 5)
                    Text(toolbarSessionSubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: 220)
        }
        .buttonStyle(.plain)
        .disabled(model.isRunning)
        .accessibilityLabel("Chọn mô hình, hiện tại \(model.effectiveConfiguration.model)")
    }

    private func stagePickedPhotos(_ datas: [Data]) async {
        for data in datas {
            // Chuan hoa ve JPEG de tuong thich anh HEIC/chup man hinh khi dinh kem.
            let stagedData: Data
            if let image = UIImage(data: data),
               let jpegData = image.jpegData(compressionQuality: 0.85) {
                stagedData = jpegData
            } else {
                stagedData = data
            }
            await model.stageImage(stagedData)
        }
    }

    private func openWorkspaceFile(_ file: WorkspaceStore.FileEntry) {
        Task {
            do {
                let data = try await model.workspaceFileData(path: file.path)
                let filename = (file.path as NSString).lastPathComponent
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("harness-\(UUID().uuidString.lowercased())-\(filename)")
                try data.write(to: tempURL, options: [.atomic])
                shareItem = ShareItem(url: tempURL)
            } catch {
                model.presentError(error)
            }
        }
    }

    private var scaffold: some View {
        VStack(spacing: 0) {
            switch conversationMode {
            case .chat:
                chatSurface
            case .trajectory:
                TrajectoryView(
                    navigationTitle: activeSessionTitle,
                    state: trajectoryState
                )
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top, spacing: 0) {
            breadcrumbInset
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    isSessionsSheetPresented = true
                } label: {
                    Image(systemName: "list.bullet")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Danh sách phiên chat")
                .accessibilityIdentifier("chat-sessions-list-button")
            }

            ToolbarItem(placement: .principal) {
                sessionModelPickerButton
            }

            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 2) {
                    sessionWorkspaceButton
                    sessionOptionsButton
                }
            }

        }
    }

    var body: some View {
        scaffold
        .sheet(isPresented: $isSessionOptionsPresented, onDismiss: presentPendingDeferredSheet) {
            NavigationStack {
                sessionOptionsPanel
                    // The session controls are deliberately entered through the
                    // compact top-right ellipsis. Repeating a four-character
                    // title in the sheet made it look like an in-content button
                    // on compact iPhone navigation bars.
                    .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .task {
            consumePendingDraft()
            await model.refreshVisibleJobs()
        }
        .onChange(of: model.pendingDraft) { _ in
            consumePendingDraft()
        }
        .onChange(of: model.activeSessionID) { _ in
            consumePendingDraft()
            Task { await model.refreshVisibleJobs() }
            Task { await model.refreshSessionWorkspace() }
        }
        .sheet(isPresented: $isFileImporterPresented) {
            HarnessDocumentPicker(
                allowedContentTypes: [.data],
                allowsMultipleSelection: true
            ) { urls in
                isFileImporterPresented = false
                guard !urls.isEmpty else { return }
                Task {
                    for url in urls {
                        await model.stageFileAttachment(from: url)
                    }
                }
            } onCancel: {
                isFileImporterPresented = false
            }
        }
        .task(id: draft) {
            let requestedDraft = draft
            let snapshot = await model.inputTriggerSuggestions(
                for: requestedDraft,
                draftRevision: 0
            )
            guard !Task.isCancelled, requestedDraft == draft else { return }
            triggerSuggestions = snapshot
        }
        .sheet(isPresented: $isCameraPresented) {
            CameraPicker { data in
                isCameraPresented = false
                guard let data else { return }
                Task {
                    await model.stageImage(data)
                }
            }
            .ignoresSafeArea()
            .interactiveDismissDisabled(true)
        }
        .sheet(isPresented: $isSessionWorkspacePresented) {
            NavigationStack {
                SessionWorkspaceView()
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $shareItem) { item in
            ActivityShareSheet(url: item.url)
        }
        .sheet(isPresented: $isSettingsPresented) {
            NavigationStack {
                SettingsView()
            }
        }
        .popover(isPresented: $isQuickControlsPresented) {
            ChatQuickControls()
                .environmentObject(model)
        }
        .sheet(isPresented: $isModelEffortSheetPresented) {
            NavigationStack {
                ModelEffortSheet()
                    .environmentObject(model)
            }
        }
        .sheet(isPresented: $isSessionsSheetPresented, onDismiss: presentPendingDeferredSheet) {
            NavigationStack {
                SessionsView(
                    onConversationOpened: { isSessionsSheetPresented = false },
                    onOpenSettings: {
                        pendingSheetAfterDismissal = .settings
                        isSessionsSheetPresented = false
                    },
                    onOpenTools: { isSessionsSheetPresented = false }
                )
            }
        }
        .sheet(isPresented: $isJobsPresented) {
            JobsPanelView()
        }
        .sheet(isPresented: $isSchedulePanelPresented) {
            HarnessSchedulePanel(
                store: model.scheduleStore,
                sessionID: model.activeSessionID?.uuidString ?? ""
            ) {
                isSchedulePanelPresented = false
            }
        }
        .sheet(isPresented: agentPresetPickerPresented) {
            AgentPresetPickerView()
        }
        .sheet(isPresented: modelPickerPresented) {
            SessionModelPickerView()
        }
        .sheet(item: pendingUserQuestion) { pending in
            UserQuestionSheet(pending: pending)
        }
        .sheet(item: commandOutput) { output in
            DirectCommandOutputView(output: output)
        }
        .sheet(item: pendingCommandInteraction) { pending in
            SlashCommandInteractionSheet(pending: pending) { response in
                model.resolveSlashCommandInteraction(response)
            }
        }
        .sheet(item: $editingQueuedInput) { input in
            EditQueuedInputView(
                text: $queuedEditText,
                disposition: input.disposition,
                onSave: {
                    model.updateQueuedInput(id: input.id, text: queuedEditText)
                    editingQueuedInput = nil
                }
            )
        }
        .sheet(item: $editingUserMessage) { message in
            EditUserMessageView(
                text: $userMessageEditText,
                onRerun: {
                    model.editAndRerunUserMessage(
                        id: message.id,
                        text: userMessageEditText
                    )
                    editingUserMessage = nil
                }
            )
        }
        .confirmationDialog(
            "Xuất hội thoại (đã lược bỏ dữ liệu nhạy cảm)",
            isPresented: $isExportFormatPresented,
            titleVisibility: .visible
        ) {
            Button("JSON") { prepareExport(.json) }
            Button("Markdown") { prepareExport(.markdown) }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Khi xuất sẽ loại bỏ tham số thô của công cụ và che các API token thường gặp; tệp chỉ được tạo tại vị trí bạn chọn.")
        }
        .fileExporter(
            isPresented: $isFileExporterPresented,
            document: exportDocument,
            contentType: exportContentType,
            defaultFilename: exportFilename
        ) { result in
            exportDocument = nil
            if case let .failure(error) = result {
                model.presentError(error)
            }
        }
        .confirmationDialog(
            "Cho phép công cụ trên máy này?",
            isPresented: approvalPresented,
            titleVisibility: .visible
        ) {
            Button("Từ chối", role: .cancel) {
                model.resolveApproval(.deny)
            }
            if model.pendingApproval != nil {
                Button("Chỉ cho phép lần này") {
                    model.resolveApproval(.allowOnce)
                }
                Button("Luôn cho phép phạm vi này") {
                    model.resolveApproval(.trustScope)
                }
                if model.pendingApproval?.risk != .destructive {
                    Button("Luôn cho phép công cụ trên máy") {
                        model.resolveApproval(.trustDevice)
                    }
                }
            }
        } message: {
            if let approval = model.pendingApproval {
                Text(
                    "\(approval.summary)\n\nPhạm vi hiện tại: \(approval.scope.chatResourceSummary)\n\nCông cụ chỉ thực thi trên máy này; kết quả dạng văn bản sẽ được gửi tới \(approval.modelHost) để tiếp tục suy luận.\(approval.risk == .destructive ? "Thao tác nguy hiểm chỉ có thể luôn cho phép đúng phạm vi chính xác này, không thể dùng quyền mở toàn máy." : "Có thể luôn cho phép phạm vi này hoặc các công cụ thông thường trên máy.") Quyền Harness dài hạn có thể thu hồi trong Cài đặt, và không bỏ qua các quyền hệ thống iOS như Ảnh, Danh bạ, Vị trí."
                )
            }
        }
    }

    /// Mở sheet đích SAU khi sheet hiện tại (danh sách phiên / tùy chọn
    /// phiên) đóng hẳn. Đặt cả đóng lẫn mở trong cùng một lần bấm khiến
    /// SwiftUI nuốt lần mở thứ hai — người dùng bấm Cài đặt xong bị đưa về
    /// màn chat chứ không vào được Cài đặt.
    private func presentPendingDeferredSheet() {
        guard let pending = pendingSheetAfterDismissal else { return }
        pendingSheetAfterDismissal = nil
        switch pending {
        case .settings:
            isSettingsPresented = true
        case .jobs:
            isJobsPresented = true
        case .schedule:
            isSchedulePanelPresented = true
        case .export:
            isExportFormatPresented = true
        case .sessionModelPicker:
            model.isSessionModelPickerRequested = true
        case .agentPresetPicker:
            model.isSessionAgentPresetPickerRequested = true
        }
    }

    @ViewBuilder
    private var sessionOptionsPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    conversationMode = .chat
                    isSessionOptionsPresented = false
                } label: {
                    optionLabel("Hội thoại", systemImage: "bubble.left.and.bubble.right", selected: conversationMode == .chat)
                }
                .accessibilityIdentifier("Hội thoại")

                Button {
                    conversationMode = .trajectory
                    isSessionOptionsPresented = false
                } label: {
                    optionLabel("Quỹ đạo", systemImage: "point.3.connected.trianglepath.dotted", selected: conversationMode == .trajectory)
                }
                .accessibilityIdentifier("Quỹ đạo")

                Divider()

                Button {
                    pendingSheetAfterDismissal = .agentPresetPicker
                    isSessionOptionsPresented = false
                } label: {
                    Label(
                        "Preset Agent: \(model.activeAgentPreset?.displayName ?? model.controlState.agentPresetID)",
                        systemImage: "switch.2"
                    )
                }
                .disabled(model.isRunning)

                Divider()

                Picker("Chế độ chạy", selection: modeBinding) {
                    ForEach(ConversationInteractionMode.allCases) { mode in
                        Label(mode.title, systemImage: mode == .agent ? "sparkles" : "list.bullet.clipboard")
                            .tag(mode)
                    }
                }
                .disabled(model.isRunning)

                Picker("Quyền công cụ", selection: permissionModeBinding) {
                    ForEach(ToolPermissionMode.allCases) { permission in
                        Label(permission.title, systemImage: permission.systemImage)
                            .tag(permission)
                    }
                }
                .disabled(model.isRunning)

                Divider()

                Button {
                    pendingSheetAfterDismissal = .sessionModelPicker
                    isSessionOptionsPresented = false
                } label: {
                    Label("Đổi mô hình", systemImage: "cpu")
                }
                .disabled(model.isRunning)

                Button {
                    pendingSheetAfterDismissal = .settings
                    isSessionOptionsPresented = false
                } label: {
                    Label("Cài đặt", systemImage: "gearshape")
                }

                Button {
                    pendingSheetAfterDismissal = .jobs
                    isSessionOptionsPresented = false
                } label: {
                    Label("Tác vụ nền", systemImage: "list.bullet.rectangle")
                }

                Button {
                    pendingSheetAfterDismissal = .schedule
                    isSessionOptionsPresented = false
                } label: {
                    Label("Nhắc hẹn giờ", systemImage: "clock.badge.checkmark")
                }
                .accessibilityIdentifier("Nhắc hẹn giờ")

                Button {
                    pendingSheetAfterDismissal = .export
                    isSessionOptionsPresented = false
                } label: {
                    Label("Xuất hội thoại", systemImage: "square.and.arrow.up")
                }
                .disabled(model.messages.isEmpty)
            }
            .padding(16)
            .frame(minWidth: 260, alignment: .leading)
        }
    }

    private var sessionWorkspaceButton: some View {
        Button {
            isSessionWorkspacePresented = true
        } label: {
            Image(systemName: "folder")
                .imageScale(.large)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Workspace của phiên")
        .accessibilityIdentifier("chat-session-workspace-button")
    }

    private var sessionOptionsButton: some View {
        Button {
            isSessionOptionsPresented = true
        } label: {
            Image(systemName: "ellipsis.circle")
                .imageScale(.large)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Tùy chọn phiên")
        .accessibilityHint("Mở tùy chọn hội thoại, quỹ đạo, mô hình và quyền công cụ")
        .accessibilityIdentifier("Tùy chọn phiên")
    }

    private func optionLabel(_ title: String, systemImage: String, selected: Bool) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer(minLength: 16)
            if selected {
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
    }

    private var chatSurface: some View {
        ConversationScroller(
            model: model,
            onStartInput: { isInputFocused = true },
            onEditUserMessage: beginEditingUserMessage,
            onOpenWorkspaceFile: { file in openWorkspaceFile(file) }
        )
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                ConversationWorkStateDock()

                ChatInputBar(
                    draft: $draft,
                    isRunning: model.isRunning,
                    isSubmitting: model.isSubmitting,
                    submissionStatus: model.submissionStatus,
                    stagedImages: model.stagedImagePreviews,
                    stagedFiles: model.stagedFilePreviews,
                    isInputFocused: $isInputFocused,
                    onDismissKeyboard: { isInputFocused = false },
                    onShowQuickControls: { isQuickControlsPresented = true },
                    modelChipTitle: composerModelChipTitle,
                    onOpenModelEffort: { isModelEffortSheetPresented = true },
                    onRemoveStagedImage: model.removeStagedImage,
                    onRemoveStagedFile: model.removeStagedFile,
                    queuedInputs: model.queuedInputs,
                    triggerGroups: triggerSuggestions?.groups ?? [],
                    onCamera: {
                        isCameraPresented = true
                    },
                    onPickFile: {
                        isFileImporterPresented = true
                    },
                    onPickPhotos: { datas in
                        Task { await stagePickedPhotos(datas) }
                    },
                    onStartInput: { isInputFocused = true },
                    onShowCommands: showCommands,
                    onSelectSuggestion: selectSuggestion,
                    onSend: send,
                    onCancel: model.cancelRun,
                    onEditQueuedInput: beginEditingQueuedInput,
                    onRemoveQueuedInput: model.removeQueuedInput,
                    onSteerQueuedInput: model.steerQueuedInput,
                    onSteerAll: model.steerAllQueuedInputs
                )
                .focused($isInputFocused)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let errorMessage = model.errorMessage {
                ChatErrorBanner(message: errorMessage) {
                    model.errorMessage = nil
                }
            }
        }
    }

    private var approvalPresented: Binding<Bool> {
        Binding(
            get: { model.pendingApproval != nil },
            set: { presented in
                if !presented, model.pendingApproval != nil {
                    model.resolveApproval(approved: false)
                }
            }
        )
    }

    private var modeBinding: Binding<ConversationInteractionMode> {
        Binding(
            get: { model.interactionMode },
            set: { model.setInteractionMode($0) }
        )
    }

    private var permissionModeBinding: Binding<ToolPermissionMode> {
        Binding(
            get: { model.permissionMode },
            set: { model.setPermissionMode($0) }
        )
    }

    private var modelPickerPresented: Binding<Bool> {
        Binding(
            get: { model.isSessionModelPickerRequested },
            set: { model.isSessionModelPickerRequested = $0 }
        )
    }

    private var agentPresetPickerPresented: Binding<Bool> {
        Binding(
            get: { model.isSessionAgentPresetPickerRequested },
            set: { model.isSessionAgentPresetPickerRequested = $0 }
        )
    }

    private var commandOutput: Binding<DirectCommandOutput?> {
        Binding(
            get: { model.directCommandOutput },
            set: { model.directCommandOutput = $0 }
        )
    }

    private var pendingCommandInteraction: Binding<PendingSlashCommandInteraction?> {
        Binding(
            get: { model.pendingSlashCommandInteraction },
            set: { value in
                if value == nil, model.pendingSlashCommandInteraction != nil {
                    model.resolveSlashCommandInteraction(.cancelled)
                }
            }
        )
    }

    private var pendingUserQuestion: Binding<ContinuationUserQuestionProvider.Pending?> {
        Binding(
            get: { model.pendingUserQuestion },
            set: { value in
                if value == nil, model.pendingUserQuestion != nil {
                    model.cancelPendingUserQuestion()
                }
            }
        )
    }

    private func send(disposition: QueuedInputDisposition) {
        let text = draft
        guard !model.isSubmitting,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task { @MainActor in
            let accepted = await model.submit(text, disposition: disposition)
            guard accepted, draft == text else { return }
            draft = ""
        }
    }

    private func beginEditingUserMessage(_ message: AgentMessage) {
        guard !model.isRunning, !model.isSubmitting else { return }
        userMessageEditText = message.content
        editingUserMessage = message
    }

    private func showCommands() {
        if draft.isEmpty {
            draft = "/"
        } else if draft.last?.isWhitespace == true {
            draft.append("/")
        } else {
            draft.append(" /")
        }
        isInputFocused = true
    }

    private func selectSuggestion(_ suggestion: InputTriggerSuggestion) {
        guard let snapshot = triggerSuggestions,
              snapshot.draft == draft,
              let updated = InputTriggerDetector.replacing(
                  draft,
                  span: snapshot.hit.span,
                  with: suggestion.replacementText,
                  currentRevision: snapshot.hit.span.draftRevision
              ) else { return }
        draft = updated
        triggerSuggestions = nil

        if snapshot.hit.position == .leading,
           case let .command(command) = suggestion.kind {
            switch command.name {
            case "model":
                draft = ""
                model.isSessionModelPickerRequested = true
            case "agent":
                draft = ""
                model.isSessionAgentPresetPickerRequested = true
            default:
                break
            }
        }
        isInputFocused = true
    }

    private func beginEditingQueuedInput(_ input: QueuedAgentInput) {
        queuedEditText = input.text
        editingQueuedInput = input
    }

    private var activeSessionTitle: String {
        model.sessions.first(where: { $0.id == model.activeSessionID })?.title ?? "Harness"
    }

    private func prepareExport(_ format: ConversationExportFormat) {
        guard let sessionID = model.activeSessionID else {
            model.errorMessage = "Hiện không có phiên nào để xuất."
            return
        }
        do {
            let configuration = model.effectiveConfiguration
            let data = try ConversationExportBuilder.makeData(
                input: ConversationExportInput(
                    sessionID: sessionID,
                    title: activeSessionTitle,
                    providerID: configuration.providerID.rawValue,
                    model: configuration.model,
                    messages: model.messages
                ),
                format: format
            )
            exportDocument = ConversationExportFileDocument(data: data)
            exportContentType = format == .json
                ? .json
                : ConversationExportFileDocument.markdownContentType
            exportFilename = sanitizedExportFilename(
                "\(activeSessionTitle)-\(sessionID.uuidString.prefix(8))"
            )
            isFileExporterPresented = true
        } catch {
            model.presentError(error)
        }
    }

    private func sanitizedExportFilename(_ value: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = value.components(separatedBy: forbidden).joined(separator: "-")
        return String(cleaned.prefix(120))
    }

    private func consumePendingDraft() {
        guard let pendingDraft = model.pendingDraft else { return }
        draft = pendingDraft
        model.pendingDraft = nil
        isInputFocused = true
    }
}

private struct ChatErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: HarnessTheme.Spacing.medium) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: HarnessTheme.Spacing.xSmall) {
                Text("Tác vụ chưa hoàn thành")
                    .font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Đóng thông báo lỗi")
        }
        .padding(.leading, HarnessTheme.Spacing.large)
        .padding(.trailing, HarnessTheme.Spacing.small)
        .padding(.vertical, HarnessTheme.Spacing.small)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) {
            Divider()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-error-banner")
    }
}

private struct SessionBreadcrumbBar: View {
    let path: [HarnessSessionPathNode]
    let onOpen: (HarnessSessionPathNode) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(Array(path.enumerated()), id: \.element.id) { index, node in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }

                    Button {
                        onOpen(node)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: index == 0 ? "house" : statusIcon(node.status))
                            Text(node.label)
                                .lineLimit(1)
                        }
                        .font(.caption.weight(node.isCurrent ? .semibold : .regular))
                        .foregroundStyle(node.isCurrent ? Color.primary : Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            node.isCurrent ? Color.secondary.opacity(0.12) : Color.clear,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(node.isCurrent)
                    .accessibilityLabel(
                        node.isCurrent
                            ? "Agent con hiện tại, \(node.label), độ sâu địa chỉ \(node.depth)"
                            : "Quay lại \(node.label), độ sâu địa chỉ \(node.depth)"
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("session-breadcrumb")
    }

    private func statusIcon(_ status: HarnessJobStatus?) -> String {
        switch status {
        case .running: "bolt.horizontal.circle.fill"
        case .stopping: "hourglass.circle"
        case .completed: "checkmark.circle.fill"
        case .killed: "stop.circle"
        case .failed: "exclamationmark.triangle.fill"
        case nil: "circle"
        }
    }
}

private extension ToolApprovalScope {
    var chatResourceSummary: String {
        resources.map { resource in
            switch resource {
            case "tool":
                "Toàn bộ công cụ \(toolName)"
            case "workspace:root":
                "Không gian làm việc của App"
            case "ish-sandbox:/workspace":
                "Sandbox iSH /workspace"
            default:
                resource.replacingOccurrences(of: "workspace:file:", with: "Tệp trong không gian làm việc:")
            }
        }
        .joined(separator: "，")
    }
}

private enum ConversationMode: String, CaseIterable, Identifiable {
    case chat
    case trajectory

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chat: "Chat"
        case .trajectory: "Trajectory"
        }
    }
}

private struct ConversationViewportHeightPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct ConversationBottomPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = .greatestFiniteMagnitude

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct ConversationScroller: View {
    let model: AppModel
    let onStartInput: () -> Void
    let onEditUserMessage: (AgentMessage) -> Void
    let onOpenWorkspaceFile: (WorkspaceStore.FileEntry) -> Void

    @State private var renderedMessageLimit = 80 // được cập nhật theo model.effectiveRenderedMessageLimit
    @State private var renderedMessages: [AgentMessage] = []
    @State private var hiddenMessageCount = 0
    @State private var availableMessageCount = 0
    @State private var followsConversationTail = true
    @State private var automaticScrollTask: Task<Void, Never>?
    @State private var scrollViewportHeight: CGFloat = 0

    private let bottomID = "conversation-bottom"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                ConversationTimeline(
                    hasResumableRun: model.hasResumableRun,
                    isRunning: model.isRunning,
                    omittedContextMessages: model.omittedContextMessages,
                    messages: renderedMessages,
                    hiddenMessageCount: hiddenMessageCount,
                    contextInjections: model.activeContextInjections,
                    activeRunID: model.activeRunID,
                    streamingReasoning: model.streamingReasoning,
                    streamingText: model.streamingText,
                    activeToolStatus: model.activeToolStatus,
                    activeToolEvents: model.activeToolEvents,
                    runStartedAt: model.runStartedAt,
                    pendingQuestionCount: model.pendingUserQuestion?.request.questions.count ?? 0,
                    pendingQuestionTitle: model.pendingUserQuestion?.request.questions.first?.question,
                    metrics: model.trajectoryMetrics,
                    bottomID: bottomID,
                    onResume: model.resumePendingRun,
                    onLoadEarlierMessages: loadEarlierMessages,
                    onStartInput: onStartInput,
                    onRetryUserMessage: model.retryFromUserMessage,
                    onEditUserMessage: onEditUserMessage,
                    onToggleFeedback: model.toggleMessageFeedback,
                    onUpdateFeedbackNote: model.updateMessageFeedbackNote,
                    workspaceFiles: model.workspaceFiles,
                    onOpenWorkspaceFile: onOpenWorkspaceFile
                )
                .padding(.horizontal)
                .padding(.top, 12)
            }
            .coordinateSpace(name: "conversation-scroll")
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: ConversationViewportHeightPreferenceKey.self,
                        value: proxy.size.height
                    )
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { _ in
                        followsConversationTail = false
                        automaticScrollTask?.cancel()
                        automaticScrollTask = nil
                    }
            )
            .onPreferenceChange(ConversationViewportHeightPreferenceKey.self) {
                scrollViewportHeight = $0
            }
            .onPreferenceChange(ConversationBottomPreferenceKey.self) { bottom in
                guard !followsConversationTail,
                      scrollViewportHeight > 0,
                      bottom <= scrollViewportHeight + 72 else {
                    return
                }
                followsConversationTail = true
            }
            .task(id: model.activeSessionID) {
                renderedMessageLimit = model.effectiveRenderedMessageLimit
                followsConversationTail = true
                refreshRenderedMessages()
                scheduleAutomaticScroll(proxy)
            }
            .onChange(of: model.messagesRevision) { _ in
                refreshRenderedMessages()
                scheduleAutomaticScroll(proxy)
            }
            .onChange(of: model.streamingPresentationRevision) { _ in
                scheduleAutomaticScroll(proxy)
            }
            .onDisappear {
                automaticScrollTask?.cancel()
                automaticScrollTask = nil
            }
        }
    }

    private func loadEarlierMessages() {
        renderedMessageLimit = min(availableMessageCount, renderedMessageLimit + 80)
        refreshRenderedMessages()
    }

    private func refreshRenderedMessages() {
        let window = ConversationMessageWindow.project(
            model.messages,
            limit: renderedMessageLimit
        )
        renderedMessages = window.messages
        hiddenMessageCount = window.hiddenCount
        availableMessageCount = window.totalCount
    }

    /// Keep at most one pending scroll. Continuous model deltas then produce a
    /// bounded 8 Hz scroll cadence instead of cancelling and reallocating a task
    /// for every presentation update.
    private func scheduleAutomaticScroll(_ proxy: ScrollViewProxy) {
        guard followsConversationTail, automaticScrollTask == nil else { return }
        automaticScrollTask = Task { @MainActor in
            defer { automaticScrollTask = nil }
            do {
                try await Task.sleep(for: .milliseconds(125))
            } catch {
                return
            }
            guard !Task.isCancelled, followsConversationTail else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                proxy.scrollTo(bottomID, anchor: .bottom)
            }
        }
    }
}

private struct ConversationTimeline: View {
    let hasResumableRun: Bool
    let isRunning: Bool
    let omittedContextMessages: Int
    let messages: [AgentMessage]
    let hiddenMessageCount: Int
    let contextInjections: [AgentContextInjection]
    let activeRunID: UUID?
    let streamingReasoning: String
    let streamingText: String
    let activeToolStatus: String?
    let activeToolEvents: [AgentToolEvent]
    let runStartedAt: Date?
    let pendingQuestionCount: Int
    let pendingQuestionTitle: String?
    let metrics: SessionTrajectoryMetrics?
    let bottomID: String
    let onResume: () -> Void
    let onLoadEarlierMessages: () -> Void
    let onStartInput: () -> Void
    let onRetryUserMessage: (UUID) -> Void
    let onEditUserMessage: (AgentMessage) -> Void
    let onToggleFeedback: (UUID, MessageFeedbackRating) -> Void
    let onUpdateFeedbackNote: (UUID, String) -> Void
    let workspaceFiles: [WorkspaceStore.FileEntry]
    let onOpenWorkspaceFile: (WorkspaceStore.FileEntry) -> Void

    var body: some View {
        LazyVStack(spacing: 14) {
            if hiddenMessageCount > 0 {
                Button(action: onLoadEarlierMessages) {
                    Label(
                        "Hiển thị \(min(hiddenMessageCount, 80)) tin nhắn cũ hơn",
                        systemImage: "clock.arrow.circlepath"
                    )
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("load-earlier-messages")
                .accessibilityValue("Còn \(hiddenMessageCount) tin nhắn cũ hơn")
            }

            if hasResumableRun, !isRunning {
                Button(action: onResume) {
                    Label("Tiếp tục tác vụ chưa hoàn thành lần trước", systemImage: "arrow.clockwise.circle")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("resume-agent-run")
            }

            if omittedContextMessages > 0 {
                Label(
                    "Đã nén ngữ cảnh cũ hơn trên máy này (bỏ \(omittedContextMessages) mục)",
                    systemImage: "archivebox"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if messages.isEmpty, streamingText.isEmpty, !isRunning {
                Button(action: onStartInput) {
                    VStack(spacing: 16) {
                        // Logo ngoi sao lon o giua man hinh chao (kieu Claude).
                        AsteriskLogo(color: Color.accentColor, size: 48)
                            .accessibilityHidden(true)
                        Text("Vào việc thôi,")
                            .font(Font(UIFont.systemFont(ofSize: 26, weight: .semibold)))
                            .foregroundStyle(.primary)
                        Text("Bạn cần giúp gì hôm nay?")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 120)
            }

            ForEach(messages) { message in
                VStack(alignment: .leading, spacing: 14) {
                    MessageBubble(
                        message: message,
                        canRerunUserMessage: !isRunning,
                        retryUserMessageID: messageActionTargets[message.id],
                        onRetryUserMessage: onRetryUserMessage,
                        onEditUserMessage: onEditUserMessage,
                        onToggleFeedback: onToggleFeedback,
                        onUpdateFeedbackNote: onUpdateFeedbackNote,
                        workspaceFiles: workspaceFiles,
                        onOpenWorkspaceFile: onOpenWorkspaceFile
                    )
                    .equatable()

                    if message.id == latestUserMessageID, !contextInjections.isEmpty {
                        ContextInjectionList(injections: contextInjections)
                    }
                }
                .id(ConversationPresentationItem.message(message).id)
            }

            if !streamingReasoning.isEmpty || !streamingText.isEmpty {
                StreamingMessageBubble(
                    runID: activeRunID?.uuidString ?? "session-stream",
                    reasoning: streamingReasoning,
                    text: streamingText
                )
                .id(
                    ConversationPresentationItemID.streaming(
                        runID: activeRunID?.uuidString ?? "session-stream",
                        kind: "assistant"
                    )
                )
            }

            if !activeToolEvents.isEmpty {
                ToolEventTreeView(events: activeToolEvents, isLive: isRunning)
            } else if let activeToolStatus {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text(activeToolStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.vertical, 4)
            }

            if pendingQuestionCount > 0 {
                PendingQuestionStatus(
                    count: pendingQuestionCount,
                    title: pendingQuestionTitle
                )
            }

            if isRunning {
                HarnessRunStatus(startedAt: runStartedAt)
            }

            if let metrics, metrics.steps > 0 || metrics.calls > 0 || metrics.outputTokens > 0 {
                ConversationMetricsStrip(metrics: metrics)
            }

            Color.clear
                .frame(height: 1)
                .id(bottomID)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: ConversationBottomPreferenceKey.self,
                            value: proxy.frame(in: .named("conversation-scroll")).minY
                        )
                    }
                }
        }
    }

    private var latestUserMessageID: UUID? {
        messages.last(where: { $0.role == .user })?.id
    }

    private var messageActionTargets: [UUID: UUID] {
        ConversationMessageActionTargets.resolve(messages).retryUserMessageIDByMessageID
    }

}

private struct ContextInjectionList: View {
    let injections: [AgentContextInjection]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(injections) { injection in
                ContextInjectionRow(injection: injection)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Đã tiêm vào ngữ cảnh")
    }
}

private struct ContextInjectionRow: View {
    let injection: AgentContextInjection

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 7) {
                    HarnessIconTile(
                        systemImage: injection.form == "catalog" ? "books.vertical" : "arrow.turn.down.right",
                        tint: .secondary,
                        size: 24
                    )
                    Text(injection.sourceLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let formLabel {
                        Text(formLabel)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ngữ cảnh \(injection.sourceLabel)")
            .accessibilityHint(isExpanded ? "Thu gọn nội dung đã tiêm" : "Mở rộng nội dung đã tiêm")

            if isExpanded {
                ScrollView {
                    Text(injection.content)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 260)
                .padding(.leading, 23)
            }
        }
    }

    private var formLabel: String? {
        switch injection.form {
        case "catalog": "catalog"
        case "instructions": "instructions"
        case "opaque": nil
        case let value?: value
        case nil: nil
        }
    }
}

private struct PendingQuestionStatus: View {
    let count: Int
    let title: String?

    var body: some View {
        HStack(spacing: 9) {
            HarnessIconTile(systemImage: "questionmark.bubble.fill", tint: .orange, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text("Đang chờ bạn trả lời")
                    .font(.caption.weight(.semibold))
                if let title, !title.isEmpty {
                    Text(title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text("\(count) câu hỏi")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Đang chờ bạn trả lời, tổng cộng \(count) câu hỏi")
    }
}

private struct HarnessRunStatus: View {
    let startedAt: Date?

    @State private var mountedAt = Date.now

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = max(0, context.date.timeIntervalSince(startedAt ?? mountedAt))
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Đang xử lý chuyên sâu…")
                    .font(.caption.weight(.medium))
                if elapsed >= 15 {
                    Text(Self.duration(elapsed))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Đang xử lý chuyên sâu, đã chạy \(Self.duration(elapsed))")
        }
    }

    private static func duration(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded(.down)))
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        let remainder = seconds % 60
        if minutes < 60 { return "\(minutes)m \(remainder)s" }
        return "\(minutes / 60)h \(minutes % 60)m"
    }
}

private struct ConversationMetricsStrip: View {
    let metrics: SessionTrajectoryMetrics

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 14) {
                metric("Turns", String(metrics.turns))
                metric("Steps", String(metrics.steps))
                metric("Calls", String(metrics.calls))
                metric("LLM", duration(metrics.modelDurationMilliseconds))
                metric("Tools", duration(metrics.toolDurationMilliseconds))
                metric("TTFT", metrics.averageTTFTMilliseconds.map(duration) ?? "-")
                metric("Tok/s", tokensPerSecond)
                metric("Cache", CacheHitRateFormat.percent(metrics.cacheHitRate))
                metric("Input", count(metrics.uncachedInputTokens + metrics.cacheReadTokens))
                metric("Output", count(metrics.outputTokens))
            }
            .padding(.horizontal, 10)
        }
        .scrollIndicators(.hidden)
        .frame(height: 38)
        .background(HarnessTheme.surface)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Thống kê lần chạy hội thoại")
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.primary)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }

    private var tokensPerSecond: String {
        guard metrics.decodeDurationMilliseconds > 0 else { return "-" }
        let rate = Double(metrics.decodeTokens) / (metrics.decodeDurationMilliseconds / 1_000)
        return String(format: "%.1f", rate)
    }

    private func duration(_ milliseconds: Double) -> String {
        if milliseconds < 1_000 { return "\(Int(milliseconds.rounded()))ms" }
        return String(format: "%.1fs", milliseconds / 1_000)
    }

    private func count(_ value: Int) -> String {
        if value >= 1_000_000 { return String(format: "%.1fM", Double(value) / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fK", Double(value) / 1_000) }
        return String(value)
    }
}

private struct AgentPresetPickerView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.agentPresets) { preset in
                    Button {
                        model.selectAgentPresetFromUI(id: preset.id)
                        dismiss()
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            HarnessIconTile(
                                systemImage: systemImage(for: preset),
                                tint: preset.isMountable ? .accentColor : .secondary,
                                size: 32
                            )
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(preset.displayName)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    if preset.trust == .user {
                                        Text("Người dùng")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                if let description = preset.description {
                                    Text(description)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                if let broken = preset.broken {
                                    Label(broken, systemImage: "exclamationmark.triangle")
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                }
                            }
                            Spacer(minLength: 8)
                            if selectedPresetID == preset.id {
                                Image(systemName: "checkmark")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.tint)
                            } else if !preset.isMountable {
                                Image(systemName: "lock.fill")
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!preset.isMountable || model.isRunning)
                    .accessibilityLabel(preset.displayName)
                    .accessibilityValue(preset.broken ?? (selectedPresetID == preset.id ? "Đã chọn" : "Có thể chọn"))
                }
            }
            .navigationTitle("Preset Agent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hoàn thành") { dismiss() }
                }
            }
        }
        // All four presets must be reachable without a drag gesture; a medium
        // detent hides the lower half of the lazy list from the accessibility
        // tree as well as from the user.
        .presentationDetents([.large])
    }

    private var selectedPresetID: String {
        model.activeAgentPreset?.id ?? model.controlState.agentPresetID
    }

    private func systemImage(for preset: AgentPresetDefinition) -> String {
        switch preset.id {
        case "cordis": "wand.and.stars"
        case "minimal": "leaf"
        case "code": "chevron.left.forwardslash.chevron.right"
        default: "cpu"
        }
    }
}

private struct JobsPanelView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedJobID: String?
    @State private var isOutputPresented = false
    @State private var isRefreshing = false

    var body: some View {
        NavigationStack {
            Group {
                if model.visibleJobs.isEmpty {
                    HarnessContentUnavailableView(
                        "Chưa có tác vụ nền nào",
                        systemImage: "checkmark.circle",
                        description: Text("Công cụ nền và Agent con khi hoàn thành sẽ được giữ tại đây.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(HarnessTheme.pageBackground)
                } else {
                    List {
                        ForEach(model.visibleJobs, id: \.id) { job in
                            JobPanelRow(
                                job: job,
                                onOutput: {
                                    selectedJobID = job.id
                                    isOutputPresented = true
                                },
                                onStop: {
                                    Task {
                                        do {
                                            try await model.stopVisibleJob(job.id)
                                        } catch {
                                            model.presentError(error)
                                        }
                                    }
                                }
                            )
                        }
                    }
                    .listStyle(.insetGrouped)
                    .environment(\.defaultMinListRowHeight, 44)
                    .scrollContentBackground(.hidden)
                    .background(HarnessTheme.pageBackground)
                }
            }
            .safeAreaInset(edge: .top) {
                if !model.visibleSubagents.isEmpty {
                    SubagentTreeSection(
                        subagents: model.visibleSubagents,
                        onOpen: { subagent in
                            Task {
                                await model.openVisibleSubagent(subagent)
                                dismiss()
                            }
                        },
                        onStop: { subagent in
                            Task {
                                do {
                                    try await model.stopVisibleSubagent(subagent)
                                } catch {
                                    model.presentError(error)
                                }
                            }
                        }
                    )
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.bar)
                }
            }
            .navigationTitle("Tác vụ nền")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hoàn thành") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await refresh() }
                    } label: {
                        Image(systemName: isRefreshing ? "progress.indicator" : "arrow.clockwise")
                    }
                    .disabled(isRefreshing)
                    .accessibilityLabel("Làm mới tác vụ nền")
                }
            }
        }
        .task { await refresh() }
        .sheet(isPresented: $isOutputPresented) {
            if let selectedJobID {
                JobOutputPanelView(jobID: selectedJobID)
            }
        }
    }

    private func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        await model.refreshVisibleJobs()
        isRefreshing = false
    }
}

private struct SubagentTreeSection: View {
    let subagents: [HarnessSubagentSnapshot]
    let onOpen: (HarnessSubagentSnapshot) -> Void
    let onStop: (HarnessSubagentSnapshot) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Agent con", systemImage: "point.3.connected.trianglepath.dotted")
                .font(.subheadline.weight(.semibold))
            ForEach(subagents, id: \.id) { subagent in
                SubagentTreeRow(
                    subagent: subagent,
                    onOpen: { onOpen(subagent) },
                    onStop: { onStop(subagent) }
                )
            }
        }
    }
}

private struct SubagentTreeRow: View {
    let subagent: HarnessSubagentSnapshot
    let onOpen: () -> Void
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HarnessIconTile(systemImage: statusIcon, tint: statusColor, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(subagent.label)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Text("Độ sâu \(subagent.delegationDepth) · \(statusTitle)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button(action: onOpen) {
                Image(systemName: "arrow.up.forward.app")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Mở Agent con")
            if !subagent.status.isTerminal {
                Button(role: .destructive, action: onStop) {
                    Image(systemName: "stop.circle")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dừng Agent con")
            }
        }
        .padding(.leading, CGFloat(max(0, subagent.delegationDepth - 1)) * 16)
    }

    private var statusTitle: String {
        switch subagent.status {
        case .running: "Đang chạy"
        case .stopping: "Đang dừng"
        case .completed: "Đã xong"
        case .killed: "Đã dừng"
        case .failed: "Thất bại"
        }
    }

    private var statusIcon: String {
        switch subagent.status {
        case .running: "bolt.horizontal.circle"
        case .stopping: "hourglass"
        case .completed: "checkmark.circle"
        case .killed: "stop.circle"
        case .failed: "exclamationmark.triangle"
        }
    }

    private var statusColor: Color {
        switch subagent.status {
        case .running: .green
        case .stopping: .orange
        case .completed: .blue
        case .killed: .secondary
        case .failed: .red
        }
    }
}

private struct JobPanelRow: View {
    let job: HarnessJobSnapshot
    let onOutput: () -> Void
    let onStop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HarnessIconTile(systemImage: statusIcon, tint: statusColor, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.label)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                    Text("\(job.kind) · \(job.id.prefix(12))")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(statusTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(statusColor)
            }

            if let detail = job.detail, !detail.isEmpty {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            HStack(spacing: 12) {
                Button(action: onOutput) {
                    Label("Xem đầu ra", systemImage: "doc.text.magnifyingglass")
                }
                .buttonStyle(.borderless)
                if !job.status.isTerminal {
                    Button(role: .destructive, action: onStop) {
                        Label("Dừng", systemImage: "stop.circle")
                    }
                    .buttonStyle(.borderless)
                }
            }
            .font(.footnote.weight(.medium))
        }
        .padding(.vertical, 4)
    }

    private var statusTitle: String {
        switch job.status {
        case .running: "Đang chạy"
        case .stopping: "Đang dừng"
        case .completed: "Đã xong"
        case .killed: "Đã dừng"
        case .failed: "Thất bại"
        }
    }

    private var statusIcon: String {
        switch job.status {
        case .running: "bolt.horizontal.circle"
        case .stopping: "hourglass"
        case .completed: "checkmark.circle"
        case .killed: "stop.circle"
        case .failed: "exclamationmark.triangle"
        }
    }

    private var statusColor: Color {
        switch job.status {
        case .running: .green
        case .stopping: .orange
        case .completed: .blue
        case .killed: .secondary
        case .failed: .red
        }
    }
}

private struct JobOutputPanelView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let jobID: String
    @State private var read: HarnessJobRead?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if let read {
                    ScrollView {
                        Text(read.text)
                            .font(.caption.monospaced())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(16)
                    }
                } else if let errorMessage {
                    HarnessContentUnavailableView("Không đọc được đầu ra", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                } else {
                    ProgressView("Đang đọc")
                }
            }
            .navigationTitle("Đầu ra tác vụ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hoàn thành") { dismiss() }
                }
            }
        }
        .task {
            do {
                read = try await model.readVisibleJob(jobID)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}


/// Logo ngoi sao 8 canh ve bang SwiftUI (khong phu thuoc asset ngoai).
private struct AsteriskLogo: View {
    let color: Color
    let size: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            let radius = min(proxy.size.width, proxy.size.height) / 2
            let spokeWidth = radius * 0.16
            ForEach(0..<4) { index in
                let angle = Double(index) * .pi / 4
                Capsule()
                    .fill(color)
                    .frame(width: radius * 2, height: spokeWidth)
                    .rotationEffect(.radians(angle), anchor: .center)
                    .position(center)
            }
        }
        .frame(width: size, height: size)
    }
}
