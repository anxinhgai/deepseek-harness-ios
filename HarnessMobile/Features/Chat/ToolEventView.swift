import SwiftUI

struct ToolEventTreeView: View {
    let events: [AgentToolEvent]
    let isLive: Bool

    @State private var showsAllEvents = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if hiddenEventCount > 0 {
                Button {
                    showsAllEvents = true
                } label: {
                    Label("Hiển thị \(hiddenEventCount) lượt gọi công cụ đầu tiên", systemImage: "ellipsis")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            ForEach(displayRows) { row in
                switch row {
                case let .single(event):
                    ToolEventNodeView(event: event, isLive: isLive)
                case let .commands(group):
                    ShellCommandGroupView(events: group, isLive: isLive)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isLive ? "Công cụ đang thực thi" : "Lượt gọi công cụ")
    }

    private var visibleEvents: ArraySlice<AgentToolEvent> {
        showsAllEvents ? events[...] : events.suffix(isLive ? 5 : 4)
    }

    private var hiddenEventCount: Int {
        showsAllEvents ? 0 : max(0, events.count - visibleEvents.count)
    }

    /// Gom các lệnh iSH/bash chạy liên tiếp thành một nhóm thu gọn mặc định,
    /// tránh một hàng dài card lệnh làm chậm và rối màn hình chat.
    private var displayRows: [DisplayRow] {
        var rows: [DisplayRow] = []
        var pending: [AgentToolEvent] = []
        func flush() {
            if pending.count >= 2 {
                rows.append(.commands(pending))
            } else if let first = pending.first {
                rows.append(.single(first))
            }
            pending.removeAll()
        }
        for event in visibleEvents {
            if Self.isShellCommand(event) {
                pending.append(event)
            } else {
                flush()
                rows.append(.single(event))
            }
        }
        flush()
        return rows
    }

    private static func isShellCommand(_ event: AgentToolEvent) -> Bool {
        let name = event.name.lowercased()
        return name == "shell_execute"
            || name.hasPrefix("ish_")
            || name.contains("bash")
            || name.contains("shell")
            || name.contains("terminal")
    }

    private enum DisplayRow: Identifiable {
        case single(AgentToolEvent)
        case commands([AgentToolEvent])

        var id: String {
            switch self {
            case let .single(event):
                return "event-\(event.id.uuidString)"
            case let .commands(group):
                return "commands-\(group.first?.id.uuidString ?? "")-\(group.count)"
            }
        }
    }
}

/// Một nhóm lệnh terminal chạy liên tiếp: mặc định thu gọn thành một hàng,
/// chạm vào để mở xem từng lệnh (kiểu "Ran commands" của Gemini CLI).
private struct ShellCommandGroupView: View {
    let events: [AgentToolEvent]
    let isLive: Bool

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "terminal")
                        .font(.subheadline.weight(.semibold))
                    Text("Đã chạy \(events.count) lệnh")
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 8)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    Color(uiColor: .secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Nhóm \(events.count) lệnh terminal")
            .accessibilityValue(isExpanded ? "Đã mở" : "Đã thu gọn")
            .accessibilityIdentifier("shell-command-group")

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(events) { event in
                        ToolEventNodeView(event: event, isLive: isLive)
                    }
                }
                .padding(.leading, 8)
            }
        }
    }
}

private struct ToolEventNodeView: View {
    let event: AgentToolEvent
    let isLive: Bool

    @State private var selectedEvent: AgentToolEvent?
    @State private var showsAllChildren = false

    var body: some View {
        let displayEvent = presentedEvent
        VStack(alignment: .leading, spacing: 8) {
            ToolEventCard(event: displayEvent, isLive: isLive) {
                selectedEvent = displayEvent
            }

            if !displayEvent.children.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if hiddenChildCount > 0 {
                        Button {
                            showsAllChildren = true
                        } label: {
                            Text("Hiển thị \(hiddenChildCount) công cụ con đầu tiên")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(visibleChildren) { child in
                        ToolEventNodeView(event: child, isLive: isLive)
                    }
                }
                .padding(.leading, 14)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color(uiColor: .separator))
                        .frame(width: 1)
                        .accessibilityHidden(true)
                }
            }
        }
        .sheet(item: $selectedEvent) { selectedEvent in
            ToolEventInspectorView(event: selectedEvent)
        }
    }

    private var presentedEvent: AgentToolEvent {
        guard !isLive else { return event }
        var presented = event
        presented.finishNonterminalRecursively(
            status: .interrupted,
            message: "Công cụ chưa trả về trạng thái cuối trước khi tác vụ kết thúc.",
            at: event.finishedAt ?? .now
        )
        return presented
    }

    private var visibleChildren: ArraySlice<AgentToolEvent> {
        showsAllChildren
            ? presentedEvent.children[...]
            : presentedEvent.children.suffix(3)
    }

    private var hiddenChildCount: Int {
        showsAllChildren ? 0 : max(0, presentedEvent.children.count - visibleChildren.count)
    }
}

/// Shared compact tool row for durable events and legacy orphaned results.
struct ToolEventCard: View {
    let event: AgentToolEvent
    let isLive: Bool
    let onInspect: () -> Void

    @State private var isExpanded = false

    var body: some View {
        let presentation = NativeToolEventPresentation.derive(for: event)
        let summary = NativeToolEventRowSummary.make(
            event: event,
            presentation: presentation
        )

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        isExpanded.toggle()
                    }
                } label: {
                    ConversationMeasuredBlock(
                        itemID: .toolEvent(eventID: event.id, callID: event.callID),
                        kind: "tool-summary",
                        content: measurementContent(summary: summary)
                    ) {
                        ToolEventSummaryRow(
                            event: event,
                            isLive: isLive,
                            isExpanded: isExpanded,
                            summary: summary,
                            terminalExitCode: presentation.terminalExitCode
                        )
                        .contentShape(.rect)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    "\(ToolEventPresentation.title(for: event.name))，\(summary.text)，\(ToolEventPresentation.statusTitle(event.status))"
                )
                .accessibilityHint(isExpanded ? "Thu gọn nội dung công cụ" : "Mở rộng nội dung công cụ")

                Button(action: onInspect) {
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Xem chi tiết công cụ")
            }

            if isExpanded {
                NativeToolEventBody(presentation: presentation, event: event)
                    .padding(.leading, 22)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func measurementContent(summary: NativeToolEventRowSummary) -> String {
        [
            event.callID,
            event.name,
            event.status.rawValue,
            summary.text,
            summary.suffix ?? "",
            isLive ? "live" : "settled"
        ].joined(separator: "\u{1f}")
    }
}

private struct ToolEventSummaryRow: View {
    let event: AgentToolEvent
    let isLive: Bool
    let isExpanded: Bool
    let summary: NativeToolEventRowSummary
    let terminalExitCode: Int?

    var body: some View {
        HStack(spacing: 6) {
            HarnessIconTile(
                systemImage: isExpanded
                    ? "chevron.down"
                    : ToolEventPresentation.icon(for: event.name),
                tint: summary.isError ? .red : ToolEventPresentation.tint(for: event.status),
                size: 28
            )

            Text(ToolEventPresentation.title(for: event.name))
                .font(.footnote.weight(.medium))
                .lineLimit(1)

            if !summary.text.isEmpty {
                Circle()
                    .fill(.tertiary)
                    .frame(width: 2, height: 2)
                    .accessibilityHidden(true)

                Text(summary.text)
                    .font(.caption)
                    .foregroundStyle(summary.isError ? .red : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let suffix = summary.suffix {
                    Text(suffix)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            Spacer(minLength: 6)
            ToolEventStatusView(
                status: event.status,
                isLive: isLive,
                terminalExitCode: terminalExitCode
            )
        }
        .frame(minHeight: 44)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ToolEventStatusView: View {
    let status: AgentToolEventStatus
    let isLive: Bool
    let terminalExitCode: Int?

    var body: some View {
        HStack(spacing: 5) {
            if isLive, status == .pending || status == .awaitingApproval || status == .running {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Image(systemName: statusIcon)
                    .foregroundStyle(statusTint)
            }
            Text(statusTitle)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var hasFailingExit: Bool {
        status == .succeeded && (terminalExitCode ?? 0) != 0
    }

    private var statusTitle: String {
        if hasFailingExit, let terminalExitCode {
            return "Thoát \(terminalExitCode)"
        }
        return ToolEventPresentation.statusTitle(status)
    }

    private var statusIcon: String {
        hasFailingExit ? "xmark.circle.fill" : ToolEventPresentation.statusIcon(status)
    }

    private var statusTint: Color {
        hasFailingExit ? .red : ToolEventPresentation.tint(for: status)
    }
}

private struct ToolEventOutputView: View {
    let event: AgentToolEvent
    let maximumCharacters: Int

    var body: some View {
        if !event.output.isEmpty {
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(event.output) { chunk in
                        Text(limited(chunk.text))
                            .font(.caption.monospaced())
                            .foregroundStyle(ToolEventPresentation.outputTint(chunk.channel))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .textSelection(.enabled)
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: 180)
            .padding(8)
            .background(.black.opacity(0.86), in: .rect(cornerRadius: 6))
            .accessibilityLabel("Đầu ra công cụ")
        } else if let result = event.result, !result.isEmpty {
            Text(limited(result))
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func limited(_ text: String) -> String {
        guard text.count > maximumCharacters else { return text }
        return String(text.prefix(maximumCharacters)) + "\n[UI output truncated]"
    }
}

private struct ToolEventInspectorView: View {
    @Environment(\.dismiss) private var dismiss

    let event: AgentToolEvent

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Công cụ", value: ToolEventPresentation.title(for: event.name))
                    LabeledContent("Trạng thái", value: ToolEventPresentation.statusTitle(event.status))
                    if !event.summary.isEmpty {
                        Text(event.summary)
                            .textSelection(.enabled)
                    }
                    if let startedAt = event.startedAt {
                        LabeledContent("Bắt đầu") {
                            Text(startedAt, format: .dateTime.hour().minute().second())
                        }
                    }
                    if let finishedAt = event.finishedAt {
                        LabeledContent("Kết thúc") {
                            Text(finishedAt, format: .dateTime.hour().minute().second())
                        }
                    }
                } header: {
                    Label("Trạng thái", systemImage: "waveform.path.ecg")
                }

                Section {
                    Text(event.arguments)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                } header: {
                    Label("Tham số", systemImage: "slider.horizontal.3")
                }

                if !event.output.isEmpty {
                    Section {
                        ToolEventOutputView(event: event, maximumCharacters: 64 * 1_024)
                    } header: {
                        Label("Đầu ra", systemImage: "arrow.up.doc")
                    }
                }

                if let result = event.result, !result.isEmpty {
                    Section {
                        Text(result)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                    } header: {
                        Label("Giá trị trả về", systemImage: "return")
                    }
                }

                if let errorMessage = event.errorMessage, !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                    } header: {
                        Label("Lỗi", systemImage: "exclamationmark.triangle")
                    }
                }

                if !event.children.isEmpty {
                    Section {
                        ForEach(event.children) { child in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ToolEventPresentation.title(for: child.name))
                                    .font(.headline)
                                Text(child.summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Label("Công cụ con", systemImage: "point.3.connected.trianglepath.dotted")
                    }
                }
            }
            .navigationTitle("Chi tiết công cụ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hoàn thành") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

enum ToolEventPresentation {
    static func title(for name: String) -> String {
        switch name {
        case "shell_execute": "Terminal iSH"
        case "run_code": "Code Mode"
        case "code_execute": "Mã trên máy"
        case "read": "Đọc tệp"
        case "write": "Ghi tệp"
        case "edit": "Sửa tệp"
        case "job_output": "Đầu ra tác vụ nền"
        case "job_list": "Danh sách tác vụ nền"
        case "job_kill": "Dừng tác vụ nền"
        case "schedule_create": "Tạo tác vụ hẹn giờ"
        case "schedule_list": "Danh sách tác vụ hẹn giờ"
        case "schedule_delete": "Hủy tác vụ hẹn giờ"
        case "workspace_list_files": "Danh sách tệp"
        case "workspace_read_text": "Đọc tệp"
        case "workspace_write_text": "Ghi tệp"
        case "camera_ocr": "OCR máy ảnh"
        case "vision_analyze": "Phân tích thị giác trên máy"
        case "natural_language_analyze": "Phân tích văn bản trên máy"
        case "speech_synthesize": "Đọc thành tiếng hệ thống"
        case "speech_transcribe": "Chuyển giọng nói thành văn bản"
        case "maps_search": "Tìm kiếm bản đồ"
        case "maps_route": "Lộ trình bản đồ"
        case "system_open": "Mở đích hệ thống"
        case "photo_library_list": "Thư viện ảnh"
        case "media_library_search": "Tìm kiếm đa phương tiện"
        case "media_playback": "Phát đa phương tiện"
        case "health_query": "Dữ liệu sức khỏe"
        case "bluetooth_scan": "Quét Bluetooth"
        case "calendar_events": "Sự kiện lịch"
        case "reminders_list": "Nhắc việc"
        case "clipboard_read": "Đọc bộ nhớ tạm"
        case "clipboard_write": "Ghi vào bộ nhớ tạm"
        case "device_status": "Trạng thái thiết bị"
        case "ask_user_question": "Hỏi người dùng"
        case "exit_plan_mode": "Duyệt kế hoạch"
        case "work_state_set_goal": "Cập nhật mục tiêu"
        case "work_state_replace_plan": "Cập nhật kế hoạch"
        case "work_state_replace_todos": "Cập nhật việc cần làm"
        case "contacts_search": "Tìm danh bạ"
        case "location_current": "Vị trí hiện tại"
        case "motion_activity": "Hoạt động thể chất"
        case "notification_schedule": "Thông báo cục bộ"
        case "secure_authenticate": "Xác minh thiết bị"
        case "device_time": "Thời gian thiết bị"
        case "device_capabilities": "Năng lực thiết bị"
        case "web_fetch": "Đọc trang web"
        case "plugin_marketplace": "Chợ plugin"
        case "cordis_inspect_list": "Kiểm tra plugin Cordis"
        case "cordis_inspect_query": "Truy vấn năng lực Cordis"
        case "cordis_inspect_self": "Kiểm tra plugin Cordis hiện tại"
        case "cordis_define": "Định nghĩa plugin Cordis"
        case "cordis_run": "Chạy plugin Cordis"
        case "cordis_stop": "Dừng plugin Cordis"
        case "cordis_undefine": "Gỡ plugin Cordis"
        default: name.replacingOccurrences(of: "_", with: " ")
        }
    }

    static func icon(for name: String) -> String {
        switch name {
        case "shell_execute": "terminal"
        case "run_code": "curlybraces.square"
        case "code_execute": "chevron.left.forwardslash.chevron.right"
        case "read": "doc.text.magnifyingglass"
        case "write": "doc.badge.plus"
        case "edit": "square.and.pencil"
        case "job_output": "text.append"
        case "job_list": "list.bullet.rectangle"
        case "job_kill": "stop.circle"
        case "schedule_create": "calendar.badge.plus"
        case "schedule_list": "calendar"
        case "schedule_delete": "calendar.badge.minus"
        case "workspace_list_files": "folder"
        case "workspace_read_text": "doc.text.magnifyingglass"
        case "workspace_write_text": "square.and.pencil"
        case "camera_ocr": "text.viewfinder"
        case "vision_analyze": "viewfinder"
        case "natural_language_analyze": "text.magnifyingglass"
        case "speech_synthesize": "speaker.wave.2"
        case "speech_transcribe": "waveform.badge.mic"
        case "maps_search": "map"
        case "maps_route": "point.topleft.down.to.point.bottomright.curvepath"
        case "system_open": "arrow.up.forward.app"
        case "photo_library_list": "photo.on.rectangle.angled"
        case "media_library_search": "music.note.list"
        case "media_playback": "play.circle"
        case "health_query": "heart.text.square"
        case "bluetooth_scan": "antenna.radiowaves.left.and.right"
        case "calendar_events": "calendar"
        case "reminders_list": "checklist"
        case "clipboard_read", "clipboard_write": "clipboard"
        case "device_status": "iphone.gen3"
        case "ask_user_question": "questionmark.bubble"
        case "exit_plan_mode": "checkmark.rectangle.stack"
        case "work_state_set_goal": "scope"
        case "work_state_replace_plan": "list.bullet.clipboard"
        case "work_state_replace_todos": "checklist"
        case "contacts_search": "person.crop.circle.badge.magnifyingglass"
        case "location_current": "location"
        case "motion_activity": "figure.walk.motion"
        case "notification_schedule": "bell.badge"
        case "secure_authenticate": "faceid"
        case "device_time": "clock"
        case "device_capabilities": "iphone.gen3"
        case "web_fetch": "network"
        case "plugin_marketplace": "puzzlepiece.extension"
        case "cordis_inspect_list", "cordis_inspect_query", "cordis_inspect_self":
            "point.3.connected.trianglepath.dotted"
        case "cordis_define": "plus.square.dashed"
        case "cordis_run": "play.circle"
        case "cordis_stop": "stop.circle"
        case "cordis_undefine": "arrow.uturn.backward.circle"
        default: "wrench.and.screwdriver"
        }
    }

    static func statusTitle(_ status: AgentToolEventStatus) -> String {
        switch status {
        case .pending: "Đang chờ"
        case .awaitingApproval: "Chờ cấp quyền"
        case .running: "Đang chạy"
        case .succeeded: "Hoàn thành"
        case .failed: "Thất bại"
        case .denied: "Đã từ chối"
        case .interrupted: "Đã bị gián đoạn"
        }
    }

    static func statusIcon(_ status: AgentToolEventStatus) -> String {
        switch status {
        case .pending: "clock"
        case .awaitingApproval: "hand.raised"
        case .running: "arrow.trianglehead.2.clockwise.rotate.90"
        case .succeeded: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .denied: "hand.raised.slash.fill"
        case .interrupted: "stop.circle.fill"
        }
    }

    static func tint(for status: AgentToolEventStatus) -> Color {
        switch status {
        case .pending: .secondary
        case .awaitingApproval: .orange
        case .running: .blue
        case .succeeded: .green
        case .failed: .red
        case .denied: .orange
        case .interrupted: .secondary
        }
    }

    static func background(for status: AgentToolEventStatus) -> Color {
        switch status {
        case .pending, .interrupted: Color(uiColor: .tertiarySystemBackground)
        case .awaitingApproval, .denied: .orange.opacity(0.10)
        case .running: .blue.opacity(0.08)
        case .succeeded: .green.opacity(0.07)
        case .failed: .red.opacity(0.08)
        }
    }

    static func outputTint(_ channel: AgentToolOutputChannel) -> Color {
        switch channel {
        case .stdout: Color(white: 0.92)
        case .stderr: .red.opacity(0.92)
        case .progress: .cyan.opacity(0.92)
        case .system: .yellow.opacity(0.92)
        }
    }
}
