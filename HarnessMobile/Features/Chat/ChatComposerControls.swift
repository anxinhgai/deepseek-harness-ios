import AVFoundation
import PhotosUI
import Speech
import SwiftUI
import UIKit

struct ChatInputBar: View {
    @Binding var draft: String
    @State private var isPhotoPickerPresented = false

    let isRunning: Bool
    let isSubmitting: Bool
    let submissionStatus: String?
    let stagedImages: [AgentImageAttachmentRef]
    let stagedFiles: [AgentFileAttachmentRef]
    let isInputFocused: FocusState<Bool>.Binding
    let onDismissKeyboard: () -> Void
    let onShowQuickControls: () -> Void
    let modelChipTitle: String
    let onOpenModelEffort: () -> Void
    let onRemoveStagedImage: (UUID) -> Void
    let onRemoveStagedFile: (UUID) -> Void
    let queuedInputs: [QueuedAgentInput]
    let triggerGroups: [InputTriggerSuggestionGroup]
    let onCamera: () -> Void
    let onPickFile: () -> Void
    let onPickPhotos: ([Data]) -> Void
    let onStartInput: () -> Void
    let onShowCommands: () -> Void
    let onSelectSuggestion: (InputTriggerSuggestion) -> Void
    let onSend: (QueuedInputDisposition) -> Void
    let onCancel: () -> Void
    let onEditQueuedInput: (QueuedAgentInput) -> Void
    let onRemoveQueuedInput: (UUID) -> Void
    let onSteerQueuedInput: (UUID) -> Void
    let onSteerAll: () -> Void

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canSend: Bool {
        hasDraft || !stagedImages.isEmpty || !stagedFiles.isEmpty
    }

    var body: some View {
        VStack(spacing: 8) {
            if !queuedInputs.isEmpty {
                QueuedInputList(
                    inputs: queuedInputs,
                    onEdit: onEditQueuedInput,
                    onRemove: onRemoveQueuedInput,
                    onSteer: onSteerQueuedInput,
                    onSteerAll: onSteerAll
                )
            }

            if !triggerGroups.isEmpty {
                InputTriggerPalette(
                    groups: triggerGroups,
                    onSelect: onSelectSuggestion
                )
            }

            if !stagedImages.isEmpty || !stagedFiles.isEmpty {
                AttachmentChipRow(
                    images: stagedImages,
                    files: stagedFiles,
                    onRemoveImage: onRemoveStagedImage,
                    onRemoveFile: onRemoveStagedFile
                )
            }

            if isSubmitting {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(submissionStatus ?? "Đang chuẩn bị yêu cầu")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(submissionStatus ?? "Đang chuẩn bị yêu cầu")
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.accentColor.opacity(0.08), in: Capsule())
            }

            // Kieu Claude: mot card bo tron chua ô nhap o tren va hang nut o duoi.
            VStack(alignment: .leading, spacing: 6) {
                TextField(
                    isRunning ? "Nhập để thêm vào hàng đợi" : "Bạn cần giúp gì hôm nay?",
                    text: $draft,
                    axis: .vertical
                )
                .accessibilityIdentifier("chat-input")
                .accessibilityLabel(isRunning ? "Tin nhắn trong hàng đợi" : "Bạn cần giúp gì hôm nay?")
                .lineLimit(1...6)
                .font(.body)
                .submitLabel(.send)
                .onSubmit {
                    guard canSend, !isSubmitting else { return }
                    onSend(.queued)
                }

                HStack(spacing: 8) {
                    Menu {
                        Button {
                            // Chờ menu đóng hẳn rồi mới trình bày bộ chọn ảnh:
                            // bật ngay trong lúc menu đang đóng làm thư viện
                            // ảnh báo "Unable to Load Photos" trên iOS 16.
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                isPhotoPickerPresented = true
                            }
                        } label: {
                            Label("Chọn nhiều ảnh từ thư viện", systemImage: "photo.on.rectangle.angled")
                        }
                        Button(action: onCamera) {
                            Label("Chụp ảnh", systemImage: "camera")
                        }
                        .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                        Button(action: onPickFile) {
                            Label("Chọn nhiều tệp đính kèm (PDF, ảnh, video, zip…)", systemImage: "doc.on.doc")
                        }
                        Divider()
                        Button(action: onShowCommands) {
                            Label("Lệnh (dấu /)", systemImage: "slash.circle")
                        }
                        Button(action: onShowQuickControls) {
                            Label("Điều khiển nhanh của phiên", systemImage: "brain")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 30)
                            .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                    }
                    .accessibilityLabel("Thêm nội dung và tùy chọn")
                    .accessibilityIdentifier("chat-plus-menu")

                    // Chip mô hình + mức nỗ lực: bấm mở sheet chọn effort/suy nghĩ/tốc độ.
                    Button(action: onOpenModelEffort) {
                        HStack(spacing: 4) {
                            Text(modelChipTitle)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mô hình và mức nỗ lực: \(modelChipTitle)")
                    .accessibilityIdentifier("chat-model-effort-chip")

                    Spacer()

                    if isInputFocused.wrappedValue {
                        Button(action: onDismissKeyboard) {
                            Image(systemName: "keyboard.chevron.compact.down")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 30, height: 30)
                                .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ẩn bàn phím")
                        .accessibilityIdentifier("chat-dismiss-keyboard-button")
                    }

                    VoiceDictationButton { text in
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        draft = draft.isEmpty ? trimmed : draft + " " + trimmed
                        onStartInput()
                    }

                    if isRunning {
                        Button {
                            onSend(.steer)
                        } label: {
                            Image(systemName: "arrow.triangle.branch")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.orange)
                                .frame(width: 30, height: 30)
                                .background(Color.orange.opacity(0.14), in: Circle())
                        }
                        .disabled(!hasDraft || isSubmitting)
                        .accessibilityLabel("Gửi dạng điều hướng (steer)")
                        .accessibilityIdentifier("chat-steer-button")
                    }

                    Button {
                        onSend(.queued)
                    } label: {
                        Group {
                            if isSubmitting {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "arrow.up")
                                    .font(.headline)
                            }
                        }
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(
                            canSend && !isSubmitting
                                ? Color.accentColor
                                : Color.secondary.opacity(0.28),
                            in: Circle()
                        )
                    }
                    .disabled(!canSend || isSubmitting)
                    .accessibilityLabel(isRunning ? "Thêm vào hàng đợi" : "Gửi")
                    .accessibilityIdentifier("chat-send-button")

                    if isRunning {
                        Button(action: onCancel) {
                            Image(systemName: "stop.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 32)
                                .background(Color.red, in: Circle())
                        }
                        .accessibilityLabel("Dừng lần chạy hiện tại")
                        .accessibilityIdentifier("chat-stop-button")
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 9)
        .padding(.bottom, 8)
        .background(
            .regularMaterial,
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(.quaternary, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.08), radius: 10, y: -2)
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
        .fullScreenCover(isPresented: $isPhotoPickerPresented) {
            HarnessPhotoPicker(
                onPick: { datas in
                    isPhotoPickerPresented = false
                    if !datas.isEmpty {
                        onPickPhotos(datas)
                    }
                },
                onCancel: {
                    isPhotoPickerPresented = false
                }
            )
            .ignoresSafeArea()
        }
    }
}

/// Nut mic nho trong composer: nhan vao bat nhan dang giong noi bang Speech
/// framework cua Apple (tren may), chep thang vao khung nhap.
private struct VoiceDictationButton: View {
    let onTranscript: (String) -> Void

    @State private var isRecording = false
    @State private var recognizer: SFSpeechRecognizer?
    @State private var recognitionTask: SFSpeechRecognitionTask?
    @State private var audioEngine = AVAudioEngine()
    @State private var errorMessage: String?

    var body: some View {
        Button {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        } label: {
            Image(systemName: isRecording ? "mic.fill" : "mic")
                .font(.body.weight(.medium))
                .foregroundStyle(isRecording ? .red : .secondary)
                .frame(width: 30, height: 30)
                .background(Color(uiColor: .tertiarySystemFill), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? "Dừng nhập giọng nói" : "Nhập bằng giọng nói")
        .accessibilityIdentifier("chat-voice-button")
        .alert("Lỗi nhập giọng nói", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func startRecording() {
        let locale = Locale(identifier: "vi-VN")
        let speechRecognizer = SFSpeechRecognizer(locale: locale)
            ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let speechRecognizer, speechRecognizer.isAvailable else {
            errorMessage = "Nhận dạng giọng nói chưa sẵn sàng trên máy này."
            return
        }
        recognizer = speechRecognizer
        recognitionTask?.cancel()
        recognitionTask = nil

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        recognitionTask = speechRecognizer.recognitionTask(with: request) { result, error in
            if let result, result.isFinal {
                onTranscript(result.bestTranscription.formattedString)
                stopRecording()
            } else if let error {
                errorMessage = error.localizedDescription
                stopRecording()
            }
        }

        let inputNode = audioEngine.inputNode
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputNode.outputFormat(forBus: 0)) { buffer, _ in
            request.append(buffer)
        }
        audioEngine.prepare()
        do {
            try audioEngine.start()
            isRecording = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func stopRecording() {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionTask?.cancel()
        recognitionTask = nil
        isRecording = false
    }
}

private struct InputTriggerPalette: View {
    let groups: [InputTriggerSuggestionGroup]
    let onSelect: (InputTriggerSuggestion) -> Void

    var body: some View {
        ScrollView(.vertical) {
            // Candidates are capped at ~20 rows; LazyVStack mis-estimates
            // height here and lets content spill past the 280pt frame.
            VStack(spacing: 0) {
                ForEach(groups) { group in
                    Text(title(for: group.source))
                        .font(.caption2.weight(.semibold))
                        // UIKit semantic colors render reliably here; SwiftUI
                        // .secondary vibrancy text drops out on this
                        // secondarySystemBackground container in the simulator.
                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                        .textCase(.uppercase)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        .padding(.top, 8)
                        .padding(.bottom, 4)

                    ForEach(group.suggestions.prefix(10)) { suggestion in
                        Button {
                            onSelect(suggestion)
                        } label: {
                            HStack(spacing: 10) {
                                HarnessIconTile(
                                    systemImage: suggestion.systemImage ?? "terminal",
                                    tint: .accentColor,
                                    size: 28
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(displayName(for: suggestion))
                                        .font(.body.weight(.medium))
                                    if let description = suggestion.description {
                                        Text(description)
                                            .font(.caption)
                                            .foregroundStyle(Color(uiColor: .secondaryLabel))
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 8)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxHeight: 280)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 14))
        .accessibilityLabel("Gợi ý nhập")
    }

    private func title(for source: String) -> String {
        switch source {
        case "command": "Lệnh"
        case "skill": "Skills"
        case "file": "Tệp"
        case "history": "Phiên cũ"
        case "subagent": "Agent con"
        case "model": "Mô hình"
        case "agent": "Agent"
        case "plugin": "Plugin"
        case "session": "Phiên"
        default: source
        }
    }

    private func displayName(for suggestion: InputTriggerSuggestion) -> String {
        if case .completion = suggestion.kind { return suggestion.name }
        return "\(suggestion.trigger.rawValue)\(suggestion.name)"
    }
}

struct SlashCommandInteractionSheet: View {
    let pending: PendingSlashCommandInteraction
    let onResolve: (SlashCommandInteractionResponse) -> Void

    @State private var search = ""
    @State private var gatedOption: SlashCommandSelectOption?
    @State private var acknowledged = false

    var body: some View {
        NavigationStack {
            Group {
                switch pending.request {
                case let .popupSelect(title, options):
                    popup(title: title, options: options)
                case let .confirmation(confirmation):
                    confirmationView(confirmation)
                }
            }
            .navigationTitle("/\(pending.commandName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { onResolve(.cancelled) }
                }
            }
        }
    }

    private func popup(
        title: String,
        options: [SlashCommandSelectOption]
    ) -> some View {
        List {
            Section {
                TextField("Tìm kiếm", text: $search)
            } header: {
                Text(title)
            }
            if let gatedOption, let confirmation = gatedOption.confirmation {
                Section(confirmation.title) {
                    Text(confirmation.description)
                    Toggle(confirmation.acknowledgeLabel, isOn: $acknowledged)
                    Button(confirmation.confirmLabel) {
                        onResolve(.selected(optionID: gatedOption.id))
                    }
                    .disabled(!acknowledged)
                    Button(confirmation.cancelLabel, role: .cancel) {
                        self.gatedOption = nil
                        acknowledged = false
                    }
                }
            } else {
                Section {
                    ForEach(filtered(options)) { option in
                        Button {
                            if option.confirmation == nil {
                                onResolve(.selected(optionID: option.id))
                            } else {
                                gatedOption = option
                                acknowledged = false
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(option.label)
                                    if let detail = option.detail {
                                        Text(detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if option.active {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func confirmationView(
        _ confirmation: SlashCommandConfirmation
    ) -> some View {
        Form {
            Section(confirmation.title) {
                Text(confirmation.description)
                Toggle(confirmation.acknowledgeLabel, isOn: $acknowledged)
            }
            Section {
                Button(confirmation.confirmLabel) { onResolve(.confirmed) }
                    .disabled(!acknowledged)
                Button(confirmation.cancelLabel, role: .destructive) {
                    onResolve(.denied)
                }
            }
        }
    }

    private func filtered(
        _ options: [SlashCommandSelectOption]
    ) -> [SlashCommandSelectOption] {
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return options }
        return options.filter {
            $0.label.lowercased().contains(needle)
                || ($0.detail?.lowercased().contains(needle) ?? false)
        }
    }
}

private struct QueuedInputList: View {
    let inputs: [QueuedAgentInput]
    let onEdit: (QueuedAgentInput) -> Void
    let onRemove: (UUID) -> Void
    let onSteer: (UUID) -> Void
    let onSteerAll: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Label("Hàng đợi \(inputs.count)", systemImage: "text.line.last.and.arrowtriangle.forward")
                    .font(.caption.weight(.semibold))
                Spacer()
                Button(action: onSteerAll) {
                    Image(systemName: "arrow.triangle.branch")
                }
                .disabled(inputs.allSatisfy { $0.disposition == .steer })
                .accessibilityLabel("Đặt tất cả tin nhắn trong hàng đợi thành steer")
            }
            .foregroundStyle(.secondary)

            ForEach(inputs) { input in
                HStack(spacing: 8) {
                    Image(systemName: input.disposition == .steer ? "arrow.triangle.branch" : "clock")
                        .foregroundStyle(input.disposition == .steer ? .orange : .secondary)
                    Text(input.text)
                        .font(.callout)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Menu {
                        Button {
                            onEdit(input)
                        } label: {
                            Label("Sửa tin nhắn trong hàng đợi", systemImage: "pencil")
                        }

                        Button {
                            onSteer(input.id)
                        } label: {
                            Label("Đặt tin nhắn trong hàng đợi thành steer", systemImage: "arrow.triangle.branch")
                        }
                        .disabled(input.disposition == .steer)

                        Button(role: .destructive) {
                            onRemove(input.id)
                        } label: {
                            Label("Xóa tin nhắn khỏi hàng đợi", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Thao tác hàng đợi")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.thinMaterial, in: .rect(cornerRadius: 11))
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(.quaternary, lineWidth: 0.5)
                }
            }
        }
        .padding(8)
        .background(Color(uiColor: .secondarySystemBackground).opacity(0.72), in: .rect(cornerRadius: 14))
    }
}

struct EditQueuedInputView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var text: String

    let disposition: QueuedInputDisposition
    let onSave: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section(disposition == .steer ? "Steer" : "Tin nhắn trong hàng đợi") {
                    TextField("Nội dung", text: $text, axis: .vertical)
                        .lineLimit(3...10)
                }
            }
            .navigationTitle("Sửa tin nhắn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu", action: onSave)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct DirectCommandOutputView: View {
    @Environment(\.dismiss) private var dismiss
    let output: DirectCommandOutput

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(output.text)
                    .font(.body.monospaced())
                    .foregroundStyle(output.isError ? .red : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle(output.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hoàn thành") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Attachment chips (multi-file upload tray)

/// Antigravity-style attachment tray: every staged image/file shows as a chip
/// with a remove button, so users can attach many files at once and review
/// them before sending.
private struct AttachmentChipRow: View {
    let images: [AgentImageAttachmentRef]
    let files: [AgentFileAttachmentRef]
    let onRemoveImage: (UUID) -> Void
    let onRemoveFile: (UUID) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(images, id: \.id) { ref in
                    chip(
                        icon: "photo",
                        title: "ảnh · \(ref.byteCount.formattedByteCount())",
                        tint: .accentColor
                    ) {
                        onRemoveImage(ref.id)
                    }
                }
                ForEach(files, id: \.id) { ref in
                    chip(
                        icon: "doc.fill",
                        title: "\(ref.displayName) · \(ref.byteCount.formattedByteCount())",
                        tint: .orange
                    ) {
                        onRemoveFile(ref.id)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(icon: String, title: String, tint: Color, onRemove: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(title)
                .lineLimit(1)
                .truncationMode(.middle)
                .font(.caption)
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Gỡ đính kèm")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
        .overlay {
            Capsule().stroke(.quaternary, lineWidth: 0.5)
        }
    }
}

private extension Int {
    func formattedByteCount() -> String {
        let value = Int64(self)
        return ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}
