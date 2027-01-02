import SwiftUI
import UIKit

struct MessageBubble: View, Equatable {
    nonisolated let message: AgentMessage
    let canRerunUserMessage: Bool
    let retryUserMessageID: UUID?
    let onRetryUserMessage: (UUID) -> Void
    let onEditUserMessage: (AgentMessage) -> Void
    let onToggleFeedback: (UUID, MessageFeedbackRating) -> Void
    let onUpdateFeedbackNote: (UUID, String) -> Void
    let workspaceFiles: [WorkspaceStore.FileEntry]
    let onOpenWorkspaceFile: (WorkspaceStore.FileEntry) -> Void

    @State private var feedbackNoteEditor: FeedbackNoteEditor?
    @State private var visibleToolCallLimit = 4
    @State private var copied = false
    @State private var copyResetTask: Task<Void, Never>?

    var body: some View {
        HStack {
            if message.role == .user {
                Spacer(minLength: 40)
            }

            VStack(alignment: .leading, spacing: 8) {
                if message.role == .assistant {
                    HStack(spacing: 7) {
                        Image("WhaleAvatar")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityHidden(true)
                        Text("DeepSeek Harness")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }

                if let reasoning = message.reasoning, !reasoning.isEmpty {
                    ReasoningDisclosure(
                        reasoning: reasoning,
                        isStreaming: false,
                        presentationID: .reasoning(messageID: message.id)
                    )
                }

                if message.role == .assistant, !message.toolEvents.isEmpty {
                    ToolEventTreeView(events: message.toolEvents, isLive: false)
                } else if message.role == .assistant, !message.toolCalls.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if hiddenToolCallCount > 0 {
                            Button {
                                visibleToolCallLimit = min(
                                    message.toolCalls.count,
                                    visibleToolCallLimit + Self.toolCallPageSize
                                )
                            } label: {
                                Label(
                                    "Hiển thị \(min(hiddenToolCallCount, Self.toolCallPageSize)) lượt gọi công cụ đầu tiên",
                                    systemImage: "arrow.up.circle"
                                )
                            }
                            .font(.caption.weight(.medium))
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("load-earlier-tool-calls")
                            .accessibilityValue("Còn \(hiddenToolCallCount) lượt gọi công cụ cũ hơn")
                        }

                        ForEach(visibleToolCalls) { call in
                            DisclosureGroup {
                                ConversationMeasuredBlock(
                                    itemID: .toolCall(messageID: message.id, callID: call.id),
                                    kind: "tool-arguments",
                                    content: call.arguments
                                ) {
                                    Text(call.arguments)
                                        .font(.caption.monospaced())
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 4)
                                }
                            } label: {
                                Label(call.name, systemImage: "wrench.and.screwdriver")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
                            }
                        }
                    }
                }

                if message.role == .user,
                   !message.imageAttachments.isEmpty || !message.fileAttachments.isEmpty {
                    UserMessageAttachmentsView(
                        images: message.imageAttachments,
                        files: message.fileAttachments,
                        onOpen: onOpenWorkspaceFile
                    )
                }

                if !message.content.isEmpty, message.role != .tool {
                    // The durable message is the source of truth. Do not cap,
                    // elide, or append a synthetic end marker to model output.
                    // Long-chat performance belongs to the list window, not the
                    // contents of an individual message.
                    NativeMarkdownText(
                        source: message.content,
                        documentID: "message-\(message.id.uuidString)"
                    )

                    if message.role == .assistant {
                        WorkspaceFileCardsView(
                            messageText: message.content,
                            files: workspaceFiles,
                            onOpen: onOpenWorkspaceFile
                        )
                    }
                }

                if message.role == .tool {
                    ToolEventCard(event: legacyToolEvent, isLive: false) {}
                }

                if message.role != .tool {
                    messageActions
                }
            }
            .padding(message.role == .user ? 12 : 0)
            .background {
                if message.role == .user {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(background)
                }
            }
            .overlay {
                if message.role == .user {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.accentColor.opacity(0.10), lineWidth: 0.5)
                }
            }
            .frame(
                maxWidth: message.role == .user ? 320 : 620,
                alignment: .leading
            )

            if message.role != .user {
                Spacer(minLength: 12)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("message-\(message.role.rawValue)")
        .contextMenu {
            if message.role != .tool, !message.content.isEmpty {
                Button(action: copyMessage) {
                    Label("Sao chép", systemImage: "doc.on.doc")
                }
            }

            if let retryUserMessageID {
                Button {
                    onRetryUserMessage(retryUserMessageID)
                } label: {
                    Label(
                        message.role == .assistant ? "Tạo lại câu trả lời" : "Thử lại tin nhắn này",
                        systemImage: "arrow.clockwise"
                    )
                }
                .disabled(!canRerunUserMessage)
            }

            if message.role == .user {
                Button {
                    onEditUserMessage(message)
                } label: {
                    Label("Sửa và chạy lại", systemImage: "pencil")
                }
                .disabled(!canRerunUserMessage)
            }
        }
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }
        .sheet(item: $feedbackNoteEditor) { editor in
            MessageFeedbackNoteSheet(
                editor: editor,
                onSave: { note in
                    onUpdateFeedbackNote(message.id, note)
                }
            )
        }
    }

    private var messageActions: some View {
        HStack(spacing: 2) {
            actionButton(
                systemImage: copied ? "checkmark" : "doc.on.doc",
                label: copied ? "Đã sao chép" : "Sao chép",
                disabled: message.content.isEmpty,
                action: copyMessage
            )

            if let retryUserMessageID {
                actionButton(
                    systemImage: "arrow.clockwise",
                    label: message.role == .assistant ? "Tạo lại câu trả lời" : "Thử lại tin nhắn này",
                    disabled: !canRerunUserMessage
                ) {
                    onRetryUserMessage(retryUserMessageID)
                }
            }

            if message.role == .user {
                actionButton(
                    systemImage: "pencil",
                    label: "Sửa và chạy lại",
                    disabled: !canRerunUserMessage
                ) {
                    onEditUserMessage(message)
                }
            }

            if message.role == .assistant {
                feedbackButton(
                    rating: .positive,
                    systemImage: "hand.thumbsup",
                    label: "Hữu ích"
                )
                feedbackButton(
                    rating: .negative,
                    systemImage: "hand.thumbsdown",
                    label: "Cần cải thiện"
                )
            }

            if message.role == .assistant, let feedback = message.feedback {
                Button {
                    feedbackNoteEditor = FeedbackNoteEditor(note: feedback.note ?? "")
                } label: {
                    Image(systemName: feedback.note == nil ? "note.text.badge.plus" : "note.text")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel(feedback.note == nil ? "Thêm ghi chú phản hồi" : "Sửa ghi chú phản hồi")
                .help(feedback.note == nil ? "Thêm ghi chú phản hồi" : "Sửa ghi chú phản hồi")
            }
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, HarnessTheme.Spacing.xSmall)
        .background(HarnessTheme.subtleFill, in: Capsule())
        .frame(
            maxWidth: .infinity,
            alignment: message.role == .user ? .trailing : .leading
        )
    }

    private func actionButton(
        systemImage: String,
        label: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(copied && label == "Đã sao chép" ? Color.accentColor : Color.secondary)
        .disabled(disabled)
        .accessibilityLabel(label)
        .help(label)
    }

    private func copyMessage() {
        guard !message.content.isEmpty else { return }
        UIPasteboard.general.string = message.content
        copied = true
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(1.5))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            copied = false
            copyResetTask = nil
        }
    }

    private func feedbackButton(
        rating: MessageFeedbackRating,
        systemImage: String,
        label: String
    ) -> some View {
        let isSelected = message.feedback?.rating == rating
        return Button {
            onToggleFeedback(message.id, rating)
        } label: {
            Image(systemName: isSelected ? "\(systemImage).fill" : systemImage)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(label)
    }

    private var legacyToolEvent: AgentToolEvent {
        let call = AgentToolCall(
            id: message.toolCallID ?? message.id.uuidString,
            name: message.toolName ?? "local_tool",
            arguments: "{}"
        )
        let status: AgentToolEventStatus = message.isToolError == true ? .failed : .succeeded
        return AgentToolEvent(
            id: message.id,
            call: call,
            summary: firstResultLine,
            status: status,
            result: message.content,
            errorMessage: message.isToolError == true ? message.content : nil,
            createdAt: message.createdAt,
            startedAt: message.createdAt,
            finishedAt: message.createdAt
        )
    }

    private var firstResultLine: String {
        message.content
            .split(whereSeparator: \Character.isNewline)
            .first
            .map(String.init)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            ?? ""
    }

    private var background: Color {
        switch message.role {
        case .user:
            return Color(uiColor: .secondarySystemBackground)
        case .assistant:
            return .clear
        case .tool:
            return Color(uiColor: .tertiarySystemBackground)
        }
    }

    private static let toolCallPageSize = 20

    private var visibleToolCalls: ArraySlice<AgentToolCall> {
        message.toolCalls.suffix(visibleToolCallLimit)
    }

    private var hiddenToolCallCount: Int {
        max(0, message.toolCalls.count - visibleToolCalls.count)
    }

    nonisolated static func == (lhs: MessageBubble, rhs: MessageBubble) -> Bool {
        lhs.message == rhs.message
            && lhs.canRerunUserMessage == rhs.canRerunUserMessage
            && lhs.retryUserMessageID == rhs.retryUserMessageID
            && lhs.workspaceFiles == rhs.workspaceFiles
    }
}

struct EditUserMessageView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var text: String
    let onRerun: () -> Void

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .padding(.horizontal, 12)
                .navigationTitle("Sửa tin nhắn")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Hủy") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Chạy lại") {
                            onRerun()
                            dismiss()
                        }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct FeedbackNoteEditor: Identifiable {
    let id = UUID()
    let note: String
}

private struct MessageFeedbackNoteSheet: View {
    let editor: FeedbackNoteEditor
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var note: String

    init(editor: FeedbackNoteEditor, onSave: @escaping (String) -> Void) {
        self.editor = editor
        self.onSave = onSave
        _note = State(initialValue: editor.note)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $note)
                        .frame(minHeight: 120)
                        .accessibilityLabel("Ghi chú phản hồi")

                    Text("\(note.utf8.count) / \(MessageFeedback.maximumNoteUTF8Bytes) bytes")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(
                            note.utf8.count > MessageFeedback.maximumNoteUTF8Bytes
                                ? Color.red
                                : Color.secondary
                        )
                } header: {
                    Label("Ghi chú", systemImage: "note.text")
                }
            }
            .navigationTitle("Ghi chú phản hồi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        onSave(note)
                        dismiss()
                    }
                    .disabled(note.utf8.count > MessageFeedback.maximumNoteUTF8Bytes)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct StreamingMessageBubble: View {
    let runID: String
    let reasoning: String
    let text: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image("WhaleAvatar")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityHidden(true)
                    Text("DeepSeek Harness")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)

                if !reasoning.isEmpty {
                    ReasoningDisclosure(
                        reasoning: reasoning,
                        isStreaming: true,
                        presentationID: .streaming(runID: runID, kind: "reasoning")
                    )
                }
                if !text.isEmpty {
                    Text(text)
                        .id(ConversationPresentationItemID.streaming(runID: runID, kind: "text"))
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            Spacer(minLength: 12)
        }
    }
}

private struct ReasoningDisclosure: View {
    let reasoning: String
    let isStreaming: Bool
    let presentationID: ConversationPresentationItemID

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "brain.head.profile")
                        .foregroundStyle(.secondary)
                    Text("Suy luận")
                        .fontWeight(.semibold)
                    Text(summary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 6)
                    if isStreaming {
                        ProgressView()
                            .controlSize(.mini)
                    }
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isStreaming ? "Đang suy nghĩ" : "Quá trình suy luận")
            .accessibilityValue(summary)
            .accessibilityHint(isExpanded ? "Thu gọn toàn bộ quá trình suy luận" : "Mở rộng toàn bộ quá trình suy luận")

            if isExpanded {
                if isStreaming {
                    expandedReasoningText
                } else {
                    ConversationMeasuredBlock(
                        itemID: presentationID,
                        kind: "reasoning-expanded",
                        content: reasoning
                    ) {
                        expandedReasoningText
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.quaternary, lineWidth: 0.5)
        }
    }

    private var expandedReasoningText: some View {
        Text(reasoning)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 23)
    }

    private var summary: String {
        let sample = isStreaming
            ? String(reasoning.suffix(800))
            : String(reasoning.prefix(1_600))
        let lines = sample
            .split(whereSeparator: \Character.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return isStreaming ? "Đang suy luận" : "Đã xong" }
        let value: String
        if isStreaming {
            value = lines.last ?? "Đang suy luận"
        } else {
            value = lines.first(where: { !$0.hasPrefix("[") }) ?? lines[0]
        }
        guard value.count > 160 else { return value }
        return String(value.prefix(160)) + "…"
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Thẻ tải tệp kiểu Gemini: khi AI nhắc tới tệp có thật trong workspace,
/// hiện thẻ tên tệp + loại + dung lượng và nút "Mở" để lưu/chia sẻ ra máy.
private struct WorkspaceFileCardsView: View {
    let messageText: String
    let files: [WorkspaceStore.FileEntry]
    let onOpen: (WorkspaceStore.FileEntry) -> Void

    var body: some View {
        let matched = Self.matchedFiles(in: messageText, files: files)
        if !matched.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(matched, id: \.path) { file in
                    fileCard(file)
                }
            }
        }
    }

    private func fileCard(_ file: WorkspaceStore.FileEntry) -> some View {
        let name = (file.path as NSString).lastPathComponent
        let ext = (file.path as NSString).pathExtension.uppercased()
        let sizeText = ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file)
        return HStack(spacing: 10) {
            HarnessIconTile(systemImage: Self.fileIcon(for: file.path), tint: .accentColor, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(ext.isEmpty ? sizeText : "\(ext) · \(sizeText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Mở") {
                onOpen(file)
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .accessibilityLabel("Mở tệp \(name)")
            .accessibilityIdentifier("open-workspace-file-\(name)")
        }
        .padding(12)
        .background(
            Color(uiColor: .secondarySystemBackground),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(uiColor: .separator).opacity(0.5), lineWidth: 0.5)
        }
    }

    /// Tìm trong nội dung tin nhắn các đường dẫn tệp có thật: dạng
    /// `/workspace/<path>`, đường dẫn tương đối đầy đủ, hoặc tên tệp thuần
    /// trùng với tệp trong workspace. Tối đa 4 thẻ, không trùng lặp.
    static func matchedFiles(
        in text: String,
        files: [WorkspaceStore.FileEntry]
    ) -> [WorkspaceStore.FileEntry] {
        guard !files.isEmpty, !text.isEmpty else { return [] }
        let byPath = Dictionary(files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let byName = Dictionary(
            files.map { ((($0.path as NSString).lastPathComponent), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var found: [WorkspaceStore.FileEntry] = []
        var seen: Set<String> = []
        let separators = CharacterSet.whitespacesAndNewlines.union(
            CharacterSet(charactersIn: "\"'`()[]{}<>")
        )
        for token in text.split(whereSeparator: { character in character.unicodeScalars.allSatisfy { separators.contains($0) } }) {
            var candidate = String(token).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:"))
            if candidate.hasPrefix("/workspace/") {
                candidate = String(candidate.dropFirst("/workspace/".count))
            } else if candidate.hasPrefix("workspace/") {
                candidate = String(candidate.dropFirst("workspace/".count))
            }
            candidate = candidate.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:"))
            guard !candidate.isEmpty else { continue }
            if let file = byPath[candidate], seen.insert(file.path).inserted {
                found.append(file)
            } else if candidate.contains("/"),
                      let file = files.first(where: { $0.path.hasSuffix("/" + candidate) }),
                      seen.insert(file.path).inserted {
                found.append(file)
            } else if !candidate.contains("/"), candidate.contains("."),
                      let file = byName[candidate],
                      seen.insert(file.path).inserted {
                found.append(file)
            }
            if found.count >= 4 { break }
        }
        return found
    }

    static func fileIcon(for path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "gif", "heic", "webp":
            return "photo"
        case "zip", "tar", "gz", "xz", "7z", "deb", "ipa":
            return "archivebox"
        case "pdf":
            return "doc.richtext"
        case "swift", "m", "h", "c", "cpp", "py", "js", "ts", "json", "sh", "html", "css", "x", "plist":
            return "chevron.left.forwardslash.chevron.right"
        case "mp3", "wav", "m4a", "aac":
            return "music.note"
        case "mp4", "mov", "m4v":
            return "film"
        default:
            return "doc.text"
        }
    }
}

/// Đính kèm của tin nhắn người dùng: thumbnail ảnh thật + chip tệp, bấm để
/// mở bằng share sheet như thẻ file của AI. Trước đây bong bóng tin nhắn
/// chỉ hiện chữ nên người dùng tưởng tệp gửi kèm đã bị mất.
private struct UserMessageAttachmentsView: View {
    @EnvironmentObject private var model: AppModel

    let images: [AgentImageAttachmentRef]
    let files: [AgentFileAttachmentRef]
    let onOpen: (WorkspaceStore.FileEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !images.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(images, id: \.id) { ref in
                            AttachmentThumbnail(
                                path: ref.path,
                                byteCount: ref.byteCount,
                                loadData: { await model.messageAttachmentData(path: ref.path) }
                            )
                            .onTapGesture {
                                onOpen(WorkspaceStore.FileEntry(
                                    path: ref.path,
                                    size: Int64(ref.byteCount),
                                    modifiedAt: nil
                                ))
                            }
                        }
                    }
                }
            }
            ForEach(files, id: \.id) { ref in
                Button {
                    onOpen(WorkspaceStore.FileEntry(
                        path: ref.path,
                        size: Int64(ref.byteCount),
                        modifiedAt: nil
                    ))
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.fill")
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(ref.displayName)
                                .font(.footnote.weight(.medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(ByteCountFormatter.string(
                                fromByteCount: Int64(ref.byteCount),
                                countStyle: .file
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.forward.app")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        Color(uiColor: .tertiarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("user-message-attachment-\(ref.id.uuidString)")
            }
        }
    }
}

private struct AttachmentThumbnail: View {
    let path: String
    let byteCount: Int
    let loadData: () async -> Data?

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color(uiColor: .tertiarySystemBackground)
                    VStack(spacing: 4) {
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                        Text(ByteCountFormatter.string(
                            fromByteCount: Int64(byteCount),
                            countStyle: .file
                        ))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(width: 120, height: 120)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .task(id: path) {
            guard let data = await loadData() else { return }
            image = UIImage(data: data)
        }
    }
}
