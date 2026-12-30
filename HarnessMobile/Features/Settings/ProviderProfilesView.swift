import SwiftUI

struct ProviderProfilesView: View {
    @EnvironmentObject private var model: AppModel

    @State private var presentedEditor: ProviderEditorRoute?
    @State private var pendingDeletion: ProviderProfile?
    @State private var workingProfileID: String?
    @State private var operationError: String?

    var body: some View {
        List {
            Section {
                if model.providerProfiles.isEmpty {
                    HarnessContentUnavailableView(
                        "Không có nhà cung cấp",
                        systemImage: "server.rack",
                        description: Text("Thêm nhà cung cấp từ danh mục hoặc nhà cung cấp OpenAI-compatible tùy chỉnh.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(model.providerProfiles) { profile in
                        ProviderProfileListRow(
                            profile: profile,
                            credentialStatus: model.credentialStatus(for: profile),
                            isActive: model.providerDirectory.activeProfileID == profile.id,
                            isWorking: workingProfileID == profile.id,
                            onEdit: { presentedEditor = .edit(profile.id) },
                            onActivate: { activate(profile) }
                        )
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if model.providerDirectory.activeProfileID != profile.id {
                                Button {
                                    activate(profile)
                                } label: {
                                    Label("Đặt làm mặc định", systemImage: "checkmark.circle")
                                }
                                .tint(.green)
                                .disabled(!canActivate(profile))
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                pendingDeletion = profile
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }

                            Button {
                                presentedEditor = .edit(profile.id)
                            } label: {
                                Label("Sửa", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                        .contextMenu {
                            if model.providerDirectory.activeProfileID != profile.id {
                                Button("Đặt làm mặc định", systemImage: "checkmark.circle") {
                                    activate(profile)
                                }
                                .disabled(!canActivate(profile))
                            }
                            Button("Sửa", systemImage: "pencil") {
                                presentedEditor = .edit(profile.id)
                            }
                            Button("Kiểm tra nhanh", systemImage: "bolt.horizontal.circle") {
                                quickTest(profile)
                            }
                            .disabled(!canActivate(profile))
                            Button("Xóa", systemImage: "trash", role: .destructive) {
                                pendingDeletion = profile
                            }
                        }
                    }
                }
            } header: {
                Label("Cấu hình nhà cung cấp", systemImage: "server.rack")
            } footer: {
                Text("Profile mặc định dùng cho yêu cầu mới; yêu cầu đang chạy sẽ không chuyển giữa chừng. API Key chỉ lưu trong mục Keychain riêng trên máy.")
            }

            Section {
                NavigationLink {
                    List {
                        providerBehaviorSections
                    }
                    .navigationTitle("Hành vi mô hình")
                    .navigationBarTitleDisplayMode(.inline)
                } label: {
                    LabeledContent {
                        Text("Nén, thời gian, tiêu đề")
                            .foregroundStyle(.secondary)
                    } label: {
                        Label("Hành vi mô hình", systemImage: "slider.horizontal.3")
                    }
                }
                .accessibilityIdentifier("provider-behavior-settings")
            } header: { Label("Hành vi yêu cầu", systemImage: "slider.horizontal.3") }

            Section {
                ForEach(catalogProviders) { descriptor in
                    Button {
                        presentedEditor = .addCatalog(descriptor.id)
                    } label: {
                        LabeledContent {
                            if hasCatalogProfile(descriptor.id) {
                                Text("Đã thêm")
                                    .foregroundStyle(.secondary)
                            } else if !descriptor.supportsCurrentInferenceWire {
                                Text("Giao thức chờ nối")
                                    .foregroundStyle(.orange)
                            }
                        } label: {
                            Label(descriptor.displayName, systemImage: descriptor.systemImage)
                        }
                    }
                    .disabled(
                        hasCatalogProfile(descriptor.id)
                            || !descriptor.supportsCurrentInferenceWire
                    )
                }

                Button {
                    presentedEditor = .addCustom
                } label: {
                    Label("OpenAI-compatible tùy chỉnh", systemImage: "plus.rectangle.on.rectangle")
                }
            } header: { Label("Thêm", systemImage: "plus.circle") }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Mô hình & Nhà cung cấp")
        .task {
            await model.refreshProviderCredentialStatuses()
        }
        .sheet(item: $presentedEditor) { route in
            SetupView(mode: route.setupMode)
        }
        .confirmationDialog(
            deletionTitle,
            isPresented: deletionPresented,
            titleVisibility: .visible
        ) {
            Button("Xóa Profile & API Key", role: .destructive) {
                deletePendingProfile()
            }
            Button("Hủy", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            Text("Phiên cục bộ và tệp không gian làm việc sẽ được giữ. Phiên cũ tham chiếu Profile này cần chọn lại mô hình mới tiếp tục yêu cầu được.")
        }
        .alert("Thao tác nhà cung cấp thất bại", isPresented: operationErrorPresented) {
            Button("OK") {
                operationError = nil
            }
        } message: {
            Text(operationError ?? "")
        }
    }

    @ViewBuilder
    private var providerBehaviorSections: some View {
        Section {
            Picker("Mô hình tóm tắt", selection: compactionSummaryRouteBinding) {
                Text("Theo phiên hiện tại")
                    .tag(nil as CompactionSummaryRoute?)
                ForEach(compactionSummaryRouteOptions) { option in
                    Text("\(option.profileName) / \(option.route.model)")
                        .tag(Optional(option.route))
                }
            }
            .disabled(model.isRunning)
        } header: {
            Text("Nén ngữ cảnh")
        } footer: {
            Text("Định tuyến tóm tắt độc lập chỉ quay lui khi chưa đầu ra nội dung; đầu ra nửa chừng, hủy, cắt ngắn hoặc gọi công cụ sẽ không âm thầm thử lại.")
        }

        Section {
            Toggle("Cung cấp thời gian hiện tại cho Agent", isOn: timeContextEnabledBinding)
                .disabled(model.isRunning)
            if model.timeContextSettings.isEnabled {
                Picker("Hiển thị múi giờ", selection: timeContextTimeZoneBinding) {
                    Text("Theo iPhone (\(TimeZone.current.identifier))")
                        .tag(nil as String?)
                    Text("UTC")
                        .tag(Optional("UTC"))
                }
                Picker("Khoảng làm mới", selection: timeContextRefreshBinding) {
                    Text("Mỗi bước mô hình").tag(0)
                    Text("1 phút").tag(60_000)
                    Text("5 phút").tag(300_000)
                    Text("15 phút").tag(900_000)
                }
            }
        } header: {
            Text("Ngữ cảnh thời gian")
        } footer: {
            Text("Thời gian được thêm vào cuối tin nhắn dưới dạng ảnh chụp bền; trong khoảng làm mới không tiêm trùng lặp.")
        }

        Section {
            Picker("Tiêu đề tự động", selection: sessionTitleModeBinding) {
                ForEach(SessionTitleAutomaticMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .disabled(model.isRunning)
            if model.sessionTitleSettings.automaticMode != .disabled {
                Picker("Mô hình tiêu đề", selection: sessionTitleRouteBinding) {
                    Text("Theo mô hình phiên")
                        .tag(nil as CompactionSummaryRoute?)
                    ForEach(compactionSummaryRouteOptions) { option in
                        Text("\(option.profileName) / \(option.route.model)")
                            .tag(Optional(option.route))
                    }
                }
                .disabled(model.isRunning)
            }
        } header: {
            Text("Tiêu đề phiên")
        } footer: {
            Text("Yêu cầu tiêu đề không kèm công cụ; thất bại sẽ giữ tiêu đề trên máy tạo từ câu hỏi đầu.")
        }
    }

    private var catalogProviders: [ModelProviderDescriptor] {
        ModelProviderCatalog.providers.filter { $0.id != .customOpenAICompatible }
    }

    private var deletionTitle: String {
        guard let pendingDeletion else { return "Xóa Provider Profile?" }
        return "Xóa “\(pendingDeletion.displayName)”?"
    }

    private var deletionPresented: Binding<Bool> {
        Binding(
            get: { pendingDeletion != nil },
            set: { presented in
                if !presented {
                    pendingDeletion = nil
                }
            }
        )
    }

    private var operationErrorPresented: Binding<Bool> {
        Binding(
            get: { operationError != nil },
            set: { presented in
                if !presented {
                    operationError = nil
                }
            }
        )
    }

    private var compactionSummaryRouteOptions: [CompactionSummaryRouteOption] {
        model.providerProfiles.flatMap { profile in
            profile.models.map { providerModel in
                CompactionSummaryRouteOption(
                    profileName: profile.displayName,
                    route: CompactionSummaryRoute(
                        profileID: profile.id,
                        model: providerModel.id
                    )
                )
            }
        }
    }

    private var compactionSummaryRouteBinding: Binding<CompactionSummaryRoute?> {
        Binding(
            get: { model.compactionSummaryRoute },
            set: { route in
                do {
                    try model.setCompactionSummaryRoute(route)
                    operationError = nil
                } catch {
                    operationError = error.localizedDescription
                }
            }
        )
    }

    private var timeContextEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.timeContextSettings.isEnabled },
            set: { enabled in
                updateTimeContextSettings { $0.isEnabled = enabled }
            }
        )
    }

    private var timeContextTimeZoneBinding: Binding<String?> {
        Binding(
            get: { model.timeContextSettings.timeZoneIdentifier },
            set: { identifier in
                updateTimeContextSettings { $0.timeZoneIdentifier = identifier }
            }
        )
    }

    private var timeContextRefreshBinding: Binding<Int> {
        Binding(
            get: { model.timeContextSettings.refreshIntervalMilliseconds },
            set: { interval in
                updateTimeContextSettings { $0.refreshIntervalMilliseconds = interval }
            }
        )
    }

    private func updateTimeContextSettings(
        _ update: (inout TimeContextSettings) -> Void
    ) {
        var settings = model.timeContextSettings
        update(&settings)
        do {
            try model.setTimeContextSettings(settings)
            operationError = nil
        } catch {
            operationError = error.localizedDescription
        }
    }

    private var sessionTitleModeBinding: Binding<SessionTitleAutomaticMode> {
        Binding(
            get: { model.sessionTitleSettings.automaticMode },
            set: { mode in
                updateSessionTitleSettings { $0.automaticMode = mode }
            }
        )
    }

    private var sessionTitleRouteBinding: Binding<CompactionSummaryRoute?> {
        Binding(
            get: { model.sessionTitleSettings.route },
            set: { route in
                updateSessionTitleSettings { $0.route = route }
            }
        )
    }

    private func updateSessionTitleSettings(
        _ update: (inout SessionTitleSettings) -> Void
    ) {
        var settings = model.sessionTitleSettings
        update(&settings)
        do {
            try model.setSessionTitleSettings(settings)
            operationError = nil
        } catch {
            operationError = error.localizedDescription
        }
    }

    private func hasCatalogProfile(_ providerID: ModelProviderID) -> Bool {
        model.providerProfiles.contains { profile in
            !profile.isCustom && profile.providerID == providerID
        }
    }

    private func canActivate(_ profile: ProviderProfile) -> Bool {
        profile.descriptor.supportsCurrentInferenceWire
            && model.credentialStatus(for: profile) == .configured
            && workingProfileID == nil
            && !model.isRunning
    }

    private func activate(_ profile: ProviderProfile) {
        guard canActivate(profile) else { return }
        workingProfileID = profile.id
        operationError = nil
        Task {
            do {
                try await model.activateProviderProfile(id: profile.id)
            } catch {
                operationError = error.localizedDescription
            }
            workingProfileID = nil
        }
    }

    private func deletePendingProfile() {
        guard let profile = pendingDeletion else { return }
        pendingDeletion = nil
        workingProfileID = profile.id
        operationError = nil
        Task {
            do {
                try await model.removeProviderProfile(id: profile.id)
            } catch {
                operationError = error.localizedDescription
            }
            workingProfileID = nil
        }
    }

    private func quickTest(_ profile: ProviderProfile) {
        guard canActivate(profile) else { return }
        workingProfileID = profile.id
        operationError = nil
        Task {
            do {
                _ = try await model.quickTestProviderProfile(id: profile.id)
            } catch {
                operationError = error.localizedDescription
            }
            workingProfileID = nil
        }
    }
}

private struct CompactionSummaryRouteOption: Identifiable {
    let profileName: String
    let route: CompactionSummaryRoute

    var id: String { route.profileID + "\u{0}" + route.model }
}

private enum ProviderEditorRoute: Identifiable {
    case edit(String)
    case addCatalog(ModelProviderID)
    case addCustom

    var id: String {
        switch self {
        case let .edit(profileID):
            return "edit-\(profileID)"
        case let .addCatalog(providerID):
            return "add-\(providerID.rawValue)"
        case .addCustom:
            return "add-custom"
        }
    }

    var setupMode: SetupMode {
        switch self {
        case let .edit(profileID):
            return .profile(profileID)
        case let .addCatalog(providerID):
            return .addingCatalog(providerID)
        case .addCustom:
            return .addingCustom
        }
    }
}

private struct ProviderProfileListRow: View {
    let profile: ProviderProfile
    let credentialStatus: ProviderCredentialStatus
    let isActive: Bool
    let isWorking: Bool
    let onEdit: () -> Void
    let onActivate: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onEdit) {
                HStack(spacing: 12) {
                    HarnessIconTile(
                        systemImage: profile.descriptor.systemImage,
                        tint: .accentColor
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(profile.displayName)
                                .font(.body.weight(.medium))
                            if profile.isCustom {
                                Text("Tùy chỉnh")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if profile.isCustom {
                            Text(profile.id)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Text(profile.defaultModel)
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            VStack(alignment: .trailing, spacing: 5) {
                ProviderCredentialStatusLabel(
                    status: credentialStatus,
                    supportsInference: profile.descriptor.supportsCurrentInferenceWire
                )

                if isWorking {
                    ProgressView()
                        .controlSize(.small)
                } else if isActive {
                    HarnessStatusPill(
                        title: "Mặc định",
                        systemImage: "checkmark.circle.fill",
                        tint: .green
                    )
                    .accessibilityLabel("Nhà cung cấp mặc định")
                } else {
                    Button(action: onActivate) {
                        Image(systemName: "circle")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .disabled(
                        credentialStatus != .configured
                            || !profile.descriptor.supportsCurrentInferenceWire
                    )
                    .accessibilityLabel("Đặt làm nhà cung cấp mặc định")
                    .help("Đặt làm nhà cung cấp mặc định")
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct ProviderCredentialStatusLabel: View {
    let status: ProviderCredentialStatus
    let supportsInference: Bool

    var body: some View {
        HarnessStatusPill(
            title: title,
            systemImage: systemImage,
            tint: foregroundColor
        )
    }

    private var title: String {
        guard supportsInference else { return "Giao thức chờ nối" }
        switch status {
        case .unknown:
            return "Đang kiểm tra"
        case .configured:
            return "Đã cấu hình"
        case .missing:
            return "Thiếu Key"
        case .originMismatch:
            return "Cần cập nhật Key"
        }
    }

    private var systemImage: String {
        guard supportsInference else { return "exclamationmark.triangle.fill" }
        switch status {
        case .unknown:
            return "ellipsis.circle"
        case .configured:
            return "checkmark.circle.fill"
        case .missing:
            return "key.slash"
        case .originMismatch:
            return "arrow.trianglehead.2.clockwise.rotate.90.circle"
        }
    }

    private var foregroundColor: Color {
        guard supportsInference else { return .orange }
        switch status {
        case .unknown: return .secondary
        case .configured: return .green
        case .missing: return .red
        case .originMismatch: return .orange
        }
    }
}

private extension ModelProviderDescriptor {
    var systemImage: String {
        switch id {
        case .deepSeekOfficial:
            return "brain.head.profile"
        case .openAI:
            return "sparkles"
        case .anthropic:
            return "text.bubble"
        case .openRouter:
            return "arrow.triangle.branch"
        case .customOpenAICompatible:
            return "server.rack"
        }
    }
}
