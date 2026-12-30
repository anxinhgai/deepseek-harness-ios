import SwiftUI

struct BackgroundSettingsView: View {
    @EnvironmentObject private var preferences: BackgroundPreferencesModel
    @State private var notificationAuthorization: BackgroundNotificationAuthorization = .notDetermined
    @State private var notificationErrorDescription: String?

    let runtimeStatus: BackgroundRuntimeStatus
    let locationSnapshot: BackgroundLocationKeepAliveSnapshot
    let systemProjection: BackgroundSystemProjection
    let requestLocationAuthorization: () -> Void

    private let notifier = BackgroundCompletionNotifier()

    var body: some View {
        Form {
            BackgroundExecutionSettingsSection(
                isEnabled: $preferences.isEnhancedBackgroundEnabled,
                isSystemSupported: isContinuedProcessingSupported
            )
            BackgroundLocationKeepAliveSettingsSection(
                isEnabled: $preferences.isBackgroundLocationKeepAliveEnabled,
                snapshot: locationSnapshot,
                requestAuthorization: requestLocationAuthorization
            )
            BackgroundLiveActivitySettingsSection(
                isEnabled: $preferences.isLiveActivityEnabled,
                isSystemSupported: isLiveActivitySupported,
                areActivitiesEnabled: areLiveActivitiesEnabled
            )
            BackgroundNotificationSettingsSection(
                isEnabled: $preferences.areTaskNotificationsEnabled,
                authorization: notificationAuthorization,
                errorDescription: notificationErrorDescription
            )
            BackgroundPrivacySettingsSection(
                isEnabled: $preferences.isPrivacyModeEnabled
            )
            BackgroundRuntimeStatusSection(
                status: runtimeStatus,
                privacyModeEnabled: preferences.isPrivacyModeEnabled,
                isContinuedProcessingSupported: isContinuedProcessingSupported,
                isLiveActivitySupported: isLiveActivitySupported,
                isLiveActivityEnabled: preferences.isLiveActivityEnabled
            )
            BackgroundSystemProjectionSection(projection: systemProjection)
            BackgroundSafetyBoundarySection()

            if let persistenceErrorDescription = preferences.persistenceErrorDescription {
                Section {
                    Text(persistenceErrorDescription)
                        .foregroundStyle(.red)
                } header: {
                    Text("Lưu trữ tùy chọn")
                } footer: {
                    Text("Cài đặt này đã không lưu thành công trên máy.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Tác vụ nền")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            notificationAuthorization = await notifier.authorizationStatus()
        }
        .onChange(of: preferences.areTaskNotificationsEnabled) { isEnabled in
            guard isEnabled else { return }
            Task {
                await requestNotificationAuthorization()
            }
        }
        .onChange(of: preferences.isLiveActivityEnabled) { isEnabled in
            guard !isEnabled else { return }
            Task {
                await HarnessLiveActivityManager.shared.endAll()
            }
        }
        .onChange(of: preferences.isPrivacyModeEnabled) { isEnabled in
            Task {
                await HarnessLiveActivityManager.shared.applyPrivacyMode(isEnabled)
            }
        }
    }

    private var isContinuedProcessingSupported: Bool {
        if #available(iOS 26.0, *) {
            true
        } else {
            false
        }
    }

    private var isLiveActivitySupported: Bool {
        HarnessLiveActivityManager.isSystemSupported
    }

    private var areLiveActivitiesEnabled: Bool {
        HarnessLiveActivityManager.shared.areActivitiesEnabled
    }

    private func requestNotificationAuthorization() async {
        do {
            notificationAuthorization = try await notifier.requestAuthorization()
            notificationErrorDescription = nil
        } catch {
            notificationAuthorization = await notifier.authorizationStatus()
            notificationErrorDescription = error.localizedDescription
        }
    }
}

private struct BackgroundSystemProjectionSection: View {
    let projection: BackgroundSystemProjection

    var body: some View {
        Section {
            HStack(spacing: HarnessTheme.Spacing.medium) {
                HarnessIconTile(systemImage: "bolt.horizontal.circle", tint: .accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Tác vụ đang hoạt động")
                    Text("\(projection.activeRunCount) mục")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                HarnessStatusPill(title: tierLabel, systemImage: tierIcon, tint: tierTint)
            }
            statusRow("Quyền thông báo", value: projection.notificationAuthorization, icon: "bell.badge")
            statusRow("Quyền vị trí", value: projection.locationAuthorization, icon: "location.fill")
            statusRow(
                "Quyền Live Activity",
                value: projection.liveActivitySupported
                    ? (projection.liveActivityEnabled ? "Đã bật" : "Đã tắt")
                    : "Không khả dụng",
                icon: "rectangle.topthird.inset.filled"
            )
            if !projection.degradedReasons.isEmpty {
                statusRow("Đang hạ cấp", value: degradedLabel, icon: "exclamationmark.triangle", tint: .orange)
            }
            if !projection.degradedDetails.isEmpty {
                LabeledContent("Bằng chứng sự cố", value: projection.degradedDetails.joined(separator: "、"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            BackgroundDetailsRow(
                title: "Phạm vi chiếu",
                text: "Tại đây hiển thị trạng thái tổng hợp của mọi tác vụ song song. Không hiển thị prompt, tham số công cụ, đầu ra công cụ hay nội dung mô hình; hạ cấp chỉ có nghĩa năng lực hệ thống tương ứng hiện không khả dụng."
            )
        } header: {
            Label("Chiếu hệ thống hiện tại", systemImage: "waveform.path.ecg")
        }
    }

    private var tierLabel: String {
        switch projection.survivalTier {
        case .foreground: "Tiền cảnh"
        case .finiteBackgroundTask: "Nền ngắn hạn"
        case .continuedProcessing: "Continued Processing"
        case .extendedAudio: "Mở rộng âm thanh nền"
        case .extendedLocation: "Mở rộng vị trí nền"
        case .degraded: "Hạ cấp"
        }
    }

    private var tierIcon: String {
        switch projection.survivalTier {
        case .foreground: "iphone"
        case .finiteBackgroundTask: "timer"
        case .continuedProcessing: "arrow.clockwise.icloud"
        case .extendedAudio: "speaker.wave.2"
        case .extendedLocation: "location.fill"
        case .degraded: "exclamationmark.triangle"
        }
    }

    private var tierTint: Color {
        switch projection.survivalTier {
        case .foreground: .secondary
        case .finiteBackgroundTask, .continuedProcessing: .blue
        case .extendedAudio, .extendedLocation: .green
        case .degraded: .orange
        }
    }

    private func statusRow(
        _ title: String,
        value: String,
        icon: String,
        tint: Color = .secondary
    ) -> some View {
        HStack(spacing: HarnessTheme.Spacing.medium) {
            HarnessIconTile(systemImage: icon, tint: tint, size: 28)
            Text(title)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private var degradedLabel: String {
        projection.degradedReasons.map {
            switch $0 {
            case .lowPowerMode: "Chế độ pin yếu"
            case .thermalPressure: "Áp lực nhiệt"
            case .audioUnavailable: "Âm thanh không khả dụng"
            case .locationUnavailable: "Vị trí không khả dụng"
            }
        }.sorted().joined(separator: "、")
    }
}

private struct BackgroundLiveActivitySettingsSection: View {
    @Binding var isEnabled: Bool
    let isSystemSupported: Bool
    let areActivitiesEnabled: Bool

    var body: some View {
        Section {
            if isSystemSupported {
                Toggle("Hoạt động trực tiếp (Live Activity)", isOn: $isEnabled)
                LabeledContent(
                    "Quyền hệ thống",
                    value: areActivitiesEnabled ? "Đã cho phép" : "Đã tắt trong Cài đặt hệ thống"
                )
            } else {
                Toggle("Hoạt động trực tiếp (Live Activity)", isOn: .constant(false))
                    .disabled(true)
            }
            BackgroundDetailsRow(
                title: "Thuyết minh Live Activity",
                text: isSystemSupported
                    ? "Hiển thị phiên hiện tại, bước, công cụ và tiến độ thật. Nó chỉ chiếu trạng thái tác vụ, không giúp App có năng lực chạy nền vĩnh viễn; tắt sẽ loại bỏ Live Activity hiện tại ngay."
                    : "Môi trường thiết bị hiện tại không hỗ trợ Live Activity của ActivityKit."
            )
        } header: {
            Label("Màn hình khóa & Dynamic Island", systemImage: "rectangle.topthird.inset.filled")
        }
    }
}

private struct BackgroundExecutionSettingsSection: View {
    @Binding var isEnabled: Bool
    let isSystemSupported: Bool

    var body: some View {
        Section {
            if isSystemSupported {
                Toggle("Xử lý nền nâng cao", isOn: $isEnabled)
            } else {
                Toggle("Xử lý nền nâng cao", isOn: .constant(false))
                    .disabled(true)
            }
            BackgroundDetailsRow(
                title: "Cách hoạt động & giới hạn",
                text: isSystemSupported
                    ? "Kết hợp Continued Processing của iOS 26 với mở rộng âm thanh/vị trí trong lúc chạy. Khi hạn ngạch thời gian nền hệ thống hết, miễn là lớp mở rộng còn khỏe sẽ kết thúc lease cũ, gia hạn lease giới hạn mới và tiếp tục cùng tác vụ và ngữ cảnh; đây không phải gia hạn hạn mức nhà cung cấp mô hình, hệ thống vẫn có thể chấm dứt App vì tài nguyên, nhiệt độ hoặc thao tác người dùng."
                    : "Hệ thống hiện tại không hỗ trợ Continued Processing. Trên iOS 18–25 chỉ dùng thời gian nền ngắn hạn hệ thống cung cấp, không đảm bảo chạy liên tục."
            )
        } header: {
            Label("Thực thi nền", systemImage: "arrow.clockwise.icloud")
        }
    }
}

private struct BackgroundLocationKeepAliveSettingsSection: View {
    @Binding var isEnabled: Bool
    let snapshot: BackgroundLocationKeepAliveSnapshot
    let requestAuthorization: () -> Void

    var body: some View {
        Section {
            Toggle("Giữ sống bằng vị trí thô ở nền", isOn: $isEnabled)
            LabeledContent("Quyền vị trí", value: authorizationLabel)
            if isEnabled && (snapshot.authorization == .notDetermined || snapshot.authorization == .whenInUse) {
                Button("Yêu cầu quyền vị trí Luôn luôn (Always)", action: requestAuthorization)
            }
            LabeledContent("Trạng thái hiện tại", value: phaseLabel)
            BackgroundDetailsRow(
                title: "Mục đích vị trí & quyền riêng tư",
                text: "Chỉ khi bật công tắc này, đã cho phép vị trí Luôn luôn, ở nền khoảng 15 giây mà vẫn còn tác vụ chạy thì mới dùng dịch vụ vị trí chính xác khoảng 3 km. Không lưu, hiển thị hay tải lên tọa độ; công cụ lấy vị trí một lần thông thường sẽ không kích hoạt quyền này."
            )
        } header: {
            Label("Giữ sống bằng vị trí tùy chọn", systemImage: "location.fill")
        }
    }

    private var authorizationLabel: String {
        switch snapshot.authorization {
        case .notDetermined: "Chưa yêu cầu"
        case .whenInUse: "Chỉ khi đang dùng"
        case .always: "Luôn cho phép"
        case .denied: "Đã từ chối"
        case .restricted: "Bị hệ thống hạn chế"
        case .unavailable: "Không khả dụng"
        }
    }

    private var phaseLabel: String {
        switch snapshot.phase {
        case .idle: "Chưa chạy"
        case .waitingForDelay: "Chờ độ trễ nền"
        case .waitingForPermission: "Chờ cấp quyền"
        case .running: "Đang chạy"
        case .degraded: "Không khả dụng"
        }
    }
}

private struct BackgroundNotificationSettingsSection: View {
    @Binding var isEnabled: Bool
    let authorization: BackgroundNotificationAuthorization
    let errorDescription: String?

    var body: some View {
        Section {
            Toggle("Thông báo tác vụ", isOn: $isEnabled)
            LabeledContent("Quyền hệ thống", value: authorizationLabel)
            if let errorDescription {
                Text("Cấp quyền thông báo thất bại: \(errorDescription)")
                    .foregroundStyle(.red)
            } else if authorization == .denied {
                Text("Tùy chọn thông báo đã lưu, nhưng quyền hệ thống bị từ chối; hãy cho phép Thông báo trong Cài đặt hệ thống để nhận nhắc hoàn thành tác vụ.")
                    .foregroundStyle(.orange)
            }
            BackgroundDetailsRow(
                title: "Thuyết minh thông báo",
                text: "Chỉ gửi thông báo cục bộ khi tác vụ kết thúc. Chỉ khi bật công tắc mới yêu cầu quyền thông báo hệ thống."
            )
        } header: {
            Label("Thông báo tác vụ", systemImage: "bell.badge")
        }
    }

    private var authorizationLabel: String {
        switch authorization {
        case .notDetermined:
            "Chưa yêu cầu"
        case .denied:
            "Đã từ chối"
        case .authorized:
            "Đã cho phép"
        case .unavailable:
            "Không khả dụng"
        }
    }
}

private struct BackgroundPrivacySettingsSection: View {
    @Binding var isEnabled: Bool

    var body: some View {
        Section {
            Toggle("Riêng tư trạng thái tác vụ", isOn: $isEnabled)
            BackgroundDetailsRow(
                title: "Thuyết minh hiển thị riêng tư",
                text: "Khi bật, màn hình khóa, trạng thái Dynamic Island và thông báo hoàn thành chỉ hiển thị trạng thái tác vụ chung, không hiển thị tiêu đề phiên, tên công cụ hay nội dung trả lời."
            )
        } header: {
            Label("Hiển thị riêng tư", systemImage: "eye.slash")
        }
    }
}

private struct BackgroundRuntimeStatusSection: View {
    let status: BackgroundRuntimeStatus
    let privacyModeEnabled: Bool
    let isContinuedProcessingSupported: Bool
    let isLiveActivitySupported: Bool
    let isLiveActivityEnabled: Bool

    var body: some View {
        Section {
            LabeledContent(
                "Continued Processing",
                value: isContinuedProcessingSupported ? "Có trên iOS 26" : "Hiện không khả dụng"
            )
            LabeledContent(
                "Hoạt động trực tiếp (Live Activity)",
                value: liveActivityStatus
            )
            runtimeContent
            BackgroundDetailsRow(
                title: "Thuyết minh trạng thái",
                text: "Continued Processing và Live Activity đều do iOS quản lý. Live Activity chỉ hiển thị trạng thái tác vụ thật; cả hai đều không phải bảo đảm chạy nền vô hạn hay tiến trình thường trú."
            )
        } header: {
            Label("Trạng thái", systemImage: "chart.bar.xaxis")
        }
    }

    private var liveActivityStatus: String {
        guard isLiveActivitySupported else { return "Hiện không khả dụng" }
        return isLiveActivityEnabled ? "Đã bật" : "Đã tắt"
    }

    @ViewBuilder
    private var runtimeContent: some View {
        switch status {
        case .idle:
            HarnessStatusPill(title: "Trống", systemImage: "pause.circle", tint: .secondary)
        case let .running(progress):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Tác vụ hiện tại")
                    Spacer()
                    HarnessStatusPill(title: "Đang chạy", systemImage: "bolt.fill", tint: .green)
                    Text("\(progress.completedUnitCount)/\(progress.totalUnitCount)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                ProgressView(
                    value: Double(progress.completedUnitCount),
                    total: Double(progress.totalUnitCount)
                )
                if privacyModeEnabled {
                    Text("Tác vụ đang tiến hành")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text(progress.title)
                        .font(.footnote)
                    Text(progress.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        case let .completed(success):
            HarnessStatusPill(
                title: success ? "Đã xong" : "Chưa hoàn thành",
                systemImage: success ? "checkmark.circle.fill" : "xmark.circle.fill",
                tint: success ? .green : .red
            )
        case .interrupted:
            HarnessStatusPill(title: "Đã bị hệ thống gián đoạn", systemImage: "pause.circle", tint: .orange)
        }
    }
}

private struct BackgroundDetailsRow: View {
    let title: String
    let text: String

    var body: some View {
        DisclosureGroup(title) {
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HarnessTheme.Spacing.xSmall)
        }
        .font(.footnote)
    }
}

private struct BackgroundSafetyBoundarySection: View {
    var body: some View {
        Section {
            Label("Âm thanh im lặng chỉ chạy khi đã bật, vẫn còn tác vụ và App ở nền", systemImage: "speaker.wave.2")
            Label("Định vị nền cần bật riêng và được cấp quyền Luôn luôn, không lưu hay tải lên tọa độ", systemImage: "location")
            Label("Không dùng Bluetooth hay VoIP giả dạng nghiệp vụ nền", systemImage: "checkmark.shield")
        } header: {
            Label("Ranh giới thực thi", systemImage: "checkmark.shield")
        }
    }
}
