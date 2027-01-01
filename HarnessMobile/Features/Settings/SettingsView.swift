import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isResetConfirmationPresented = false
    @State private var isRemoveConfirmationPresented = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Nhà cung cấp", value: activeProfileName)
                LabeledContent("API", value: endpointHost)
                LabeledContent("Mô hình", value: model.configuration.model)
                LabeledContent("Suy luận", value: model.configuration.reasoningMode.title)
                if let compatibilityNotice = provider.compatibilityNotice {
                    Label(compatibilityNotice, systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                NavigationLink {
                    ProviderProfilesView()
                } label: {
                    SettingsLinkLabel(title: "Mô hình & Nhà cung cấp", systemImage: "server.rack", tint: .blue)
                }
                .accessibilityIdentifier("settings-model-providers")
                Toggle(isOn: Binding(
                    get: { model.appPreferences.tokenSaverMode },
                    set: { enabled in
                        var preferences = model.appPreferences
                        preferences.tokenSaverMode = enabled
                        model.appPreferences = (try? preferences.validated()) ?? preferences
                        try? model.settingsStore.saveAppPreferences(model.appPreferences)
                    }
                )) {
                    Label("Tiết kiệm token", systemImage: "leaf.arrow.circlepath")
                }
                .accessibilityIdentifier("token-saver-toggle")
            } header: { Label("Mô hình", systemImage: "server.rack") }

            Section {
                NavigationLink {
                    BackgroundSettingsView(
                        runtimeStatus: model.backgroundRuntimeStatus,
                        locationSnapshot: model.backgroundLocationKeepAliveSnapshot,
                        systemProjection: model.backgroundSystemProjection,
                        requestLocationAuthorization: model.requestBackgroundLocationAuthorization
                    )
                } label: {
                    SettingsLinkLabel(title: "Tác vụ nền & Khôi phục", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90", tint: .orange)
                }
                .accessibilityIdentifier("settings-background-tasks")
                LabeledContent("Trạng thái hiện tại", value: backgroundStatusLabel)
                LabeledContent("Tác vụ đang hoạt động", value: "\(model.backgroundSystemProjection.activeRunCount) mục")
            } header: { Label("Nền", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90") }

            Section {
                NavigationLink {
                    MCPSettingsView()
                } label: {
                    SettingsLinkLabel(title: "Máy chủ MCP", systemImage: "server.rack", tint: .purple)
                }
                .accessibilityIdentifier("settings-mcp-servers")
            } header: { Label("Công cụ mở rộng", systemImage: "puzzlepiece.extension") }

            Section {
                NavigationLink {
                    BackupRestoreView()
                } label: {
                    SettingsLinkLabel(title: "Sao lưu & Khôi phục", systemImage: "externaldrive.badge.timemachine", tint: .green)
                }
                .accessibilityIdentifier("settings-backup-restore")
                NavigationLink {
                    GeneralPreferencesView()
                } label: {
                    SettingsLinkLabel(title: "Cài đặt chung", systemImage: "slider.horizontal.3", tint: .teal)
                }
                .accessibilityIdentifier("settings-general-preferences")
                NavigationLink {
                    WebSearchSettingsView()
                } label: {
                    SettingsLinkLabel(title: "Tìm kiếm trực tuyến", systemImage: "magnifyingglass", tint: .cyan)
                }
                .accessibilityIdentifier("settings-web-search")
            } header: { Label("Tìm kiếm", systemImage: "magnifyingglass") }

            Section {
                NavigationLink {
                    LocalWebhookSettingsView()
                } label: {
                    SettingsLinkLabel(title: "GitHub Webhook", systemImage: "arrow.down.circle", tint: .purple)
                }
                .accessibilityIdentifier("settings-github-webhook")
            } header: { Label("Tiếp nhận sự kiện", systemImage: "arrow.down.circle") }

            Section {
                NavigationLink {
                    AgentProviderBundlesView()
                } label: {
                    SettingsLinkLabel(title: "Bundle điều phối Agent", systemImage: "arrow.triangle.branch", tint: .indigo)
                }
                .accessibilityIdentifier("settings-agent-bundles")
                NavigationLink {
                    PhonePermissionsView()
                } label: {
                    SettingsLinkLabel(title: "Quyền điện thoại", systemImage: "hand.raised", tint: .green)
                }
                .accessibilityIdentifier("settings-phone-permissions")
            } header: { Label("Agent & Quyền", systemImage: "person.crop.circle.badge.checkmark") }

            Section {
                NavigationLink {
                    PluginManagementView()
                } label: {
                    SettingsLinkLabel(title: "Plugin Cordis", systemImage: "puzzlepiece.extension", tint: .purple)
                }
                NavigationLink {
                    ToolApprovalSettingsView()
                } label: {
                    HStack {
                        SettingsLinkLabel(title: "Ủy quyền công cụ", systemImage: "checkmark.shield", tint: .teal)
                        Spacer()
                        Text("Chỉ lần này")
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("settings-tool-approvals")
                LabeledContent("Công cụ trên máy", value: "\(ProductionToolCatalog.approvedNames.count) mục")
            } header: { Label("Công cụ & Plugin", systemImage: "puzzlepiece.extension") }

            Section {
                NavigationLink {
                    WorkspaceView()
                } label: {
                    SettingsLinkLabel(title: "Không gian làm việc trên máy", systemImage: "folder", tint: .orange)
                }
                .accessibilityIdentifier("settings-workspace")
                NavigationLink {
                    MemoryManagementView()
                } label: {
                    SettingsLinkLabel(title: "Bộ nhớ", systemImage: "brain", tint: .purple)
                }
                .accessibilityIdentifier("settings-memory")
                LabeledContent("Lưu trữ phiên", value: "Lưu bền trên máy")
                NavigationLink {
                    CloudSyncSettingsView()
                } label: {
                    HStack {
                        SettingsLinkLabel(title: "Đồng bộ", systemImage: "icloud.and.arrow.up", tint: .blue)
                        Spacer()
                        Text(model.isSyncEnabled ? "Đang bật" : "Chưa bật")
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("settings-cloud-sync")
                Text("Phiên, quỹ đạo và tệp không gian làm việc lưu tại iPhone này. Bật “Đồng bộ” để sao lưu tiêu đề và nội dung các phiên chat lên iCloud (Apple ID của thiết bị) để khôi phục khi đổi máy. API key không bao giờ được đồng bộ.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: { Label("Lưu trữ & Đồng bộ", systemImage: "externaldrive") }

            Section {
                Button {
                    isResetConfirmationPresented = true
                } label: {
                    Label("Xóa phiên hiện tại", systemImage: "trash")
                }
                .foregroundStyle(.red)

                Button {
                    isRemoveConfirmationPresented = true
                } label: {
                    Label("Đặt lại mọi kết nối mô hình", systemImage: "arrow.counterclockwise")
                }
                .foregroundStyle(.red)
            } header: {
                Label("Thao tác nguy hiểm", systemImage: "exclamationmark.triangle")
            } footer: {
                Text("Các thao tác này chỉ ảnh hưởng cấu hình trên máy hoặc phiên hiện tại; tệp không gian làm việc sẽ không bị xóa.")
            }

            Section {
                DisclosureGroup("Ranh giới thực thi") {
                    LabeledContent("Suy luận mô hình", value: "API bạn cấu hình")
                    LabeledContent("Agent Loop", value: "Trên máy")
                    LabeledContent("Công cụ & Tệp", value: "Trên máy")
                    LabeledContent("Thực thi lệnh", value: "iSH / Alpine trên điện thoại")
                    Toggle(isOn: Binding(
                        get: { model.appPreferences.ishNetworkEnabled },
                        set: { enabled in
                            var preferences = model.appPreferences
                            preferences.ishNetworkEnabled = enabled
                            model.appPreferences = (try? preferences.validated()) ?? preferences
                            try? model.settingsStore.saveAppPreferences(model.appPreferences)
                            Task {
                                await ISHSandboxCoordinator.shared.setGuestNetworkEnabled(enabled)
                            }
                        }
                    )) {
                        Label("Mạng Linux (iSH)", systemImage: "network")
                    }
                    .accessibilityIdentifier("ish-network-toggle")
                    Button {
                        Task {
                            let workspaceURL = try await model.workspaceStore.rootURL()
                            _ = try? await ISHSandboxCoordinator.shared.execute(
                                sessionID: "maintenance.\(UUID().uuidString.lowercased())",
                                command: "apk cache clean 2>/dev/null; rm -rf /tmp/* 2>/dev/null; sync; echo 'Đã dọn dẹp iSH'",
                                workspaceURL: workspaceURL,
                                timeout: 60,
                                policy: ISHSandboxExecutionPolicy(mode: .dangerFullAccess, workspaceRoot: workspaceURL)
                            )
                        }
                    } label: {
                        Label("Dọn dẹp & tối ưu iSH", systemImage: "wind")
                    }
                    .accessibilityIdentifier("ish-optimize-button")
                    Text("Nhà cung cấp mô hình chỉ phụ trách suy luận. shell_execute, tệp và vòng Agent đều thực thi trong iPhone bằng Linux iSH nhúng. Tắt mạng Linux khi không cần để giảm overhead; nút dọn dẹp giải phóng cache và /tmp của khách.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                NavigationLink {
                    DiagnosticLogView()
                } label: {
                    SettingsLinkLabel(title: "Nhật ký chi tiết", systemImage: "doc.text.magnifyingglass", tint: .gray)
                }
                .accessibilityIdentifier("settings-diagnostics")
                if let usage = model.latestUsage {
                    LabeledContent("Mức dùng gần đây", value: "Vào \(usage.promptTokens) · Ra \(usage.completionTokens)")
                }
                Text("Xuất chẩn đoán sẽ lược bỏ dữ liệu nhạy cảm trên máy trước; mặc định không chứa API Key, Authorization, nội dung lệnh hay prompt mô hình.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: { Label("Riêng tư & Chẩn đoán", systemImage: "checkmark.shield") }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Cài đặt")
        .confirmationDialog(
            "Xóa phiên hiện tại?",
            isPresented: $isResetConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Xóa sạch", role: .destructive) {
                Task {
                    await model.resetConversation()
                }
            }
        } message: {
            Text("Thao tác này xóa hội thoại hiện tại lưu trên máy, không xóa tệp không gian làm việc.")
        }
        .confirmationDialog(
            "Đặt lại mọi kết nối mô hình?",
            isPresented: $isRemoveConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Gỡ bỏ", role: .destructive) {
                Task {
                    await model.removeConfiguration()
                }
            }
        } message: {
            Text("Mọi Provider Profile và API Key sẽ bị gỡ, phiên cục bộ và tệp không gian làm việc được giữ lại.")
        }
    }

    private var provider: ModelProviderDescriptor {
        ModelProviderCatalog.descriptor(for: model.configuration.providerID)
    }

    private var activeProfileName: String {
        model.activeProviderProfile?.displayName ?? provider.displayName
    }

    private var endpointHost: String {
        URLComponents(string: model.configuration.baseURL)?.host ?? "Địa chỉ không hợp lệ"
    }

    private var backgroundStatusLabel: String {
        switch model.backgroundSystemProjection.survivalTier {
        case .foreground: "Tiền cảnh"
        case .finiteBackgroundTask: "Nền ngắn hạn"
        case .continuedProcessing: "Continued Processing"
        case .extendedAudio: "Mở rộng âm thanh nền"
        case .extendedLocation: "Mở rộng vị trí nền"
        case .degraded: "Hạ cấp"
        }
    }
}

struct SettingsLinkLabel: View {
    let title: String
    let systemImage: String
    let tint: Color

    var body: some View {
        HStack(spacing: 11) {
            HarnessIconTile(systemImage: systemImage, tint: tint, size: 30)
            Text(title)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
    }
}

private struct WebSearchSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selectedProvider = "none"
    @State private var apiKey = ""
    @State private var credentialStatus: ProviderCredentialStatus = .unknown
    @State private var errorMessage: String?
    @State private var isSaving = false

    private let providers = [
        (id: "none", name: "Tắt tìm kiếm", detail: "Không đăng ký công cụ tìm kiếm trực tuyến"),
        (id: DeepSeekSearchProvider.identifierValue, name: "DeepSeek", detail: "Dùng năng lực tìm kiếm của nhà cung cấp mô hình hiện tại"),
        (id: ExaSearchProvider.identifierValue, name: "Exa", detail: "Exa Search API"),
        (id: PerplexitySearchProvider.identifierValue, name: "Perplexity", detail: "Perplexity Sonar API")
    ]

    var body: some View {
        Form {
            Section {
                Picker("Nhà cung cấp tìm kiếm", selection: $selectedProvider) {
                    ForEach(providers, id: \.id) { provider in
                        VStack(alignment: .leading) {
                            Text(provider.name)
                            Text(provider.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        .disabled(provider.id == DeepSeekSearchProvider.identifierValue && model.effectiveConfiguration.providerID != .deepSeekOfficial)
                        .tag(provider.id)
                    }
                }
                .accessibilityIdentifier("web-search-provider-picker")
                .onChange(of: selectedProvider) { newValue in
                    model.setWebSearchProvider(newValue == "none" ? nil : newValue)
                    Task { await refreshCredentialStatus(for: newValue) }
                }
            } header: {
                Text("Tìm kiếm trực tuyến")
            } footer: {
                Text("Kết quả tìm kiếm sẽ kèm URL, tiêu đề và tóm tắt nhà cung cấp trả về. DeepSeek chỉ khả dụng khi nhà cung cấp mô hình hiện tại là DeepSeek chính thức.")
            }

            if selectedProvider == ExaSearchProvider.identifierValue || selectedProvider == PerplexitySearchProvider.identifierValue {
                Section {
                    SecureField("API Key", text: $apiKey)
                        .textContentType(.password)
                        .accessibilityIdentifier("web-search-api-key")
                    LabeledContent("Trạng thái thông tin đăng nhập", value: credentialStatusLabel)
                    HStack {
                        Button("Lưu") { saveKey() }
                            .buttonStyle(.borderedProminent)
                            .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                        if credentialStatus == .configured {
                            Button("Xóa Key", role: .destructive) { deleteKey() }
                                .disabled(isSaving)
                        }
                        if isSaving { ProgressView().controlSize(.small) }
                    }
                } header: {
                    Text("Thông tin đăng nhập \(selectedProvider.capitalized)")
                } footer: {
                    Text("Key chỉ lưu vào Keychain trên máy; khi chưa cấu hình Key, công cụ tìm kiếm sẽ trả lỗi rõ ràng.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Tìm kiếm trực tuyến")
        .task {
            let saved = UserDefaults.standard.string(forKey: "harness.web-search-provider")
            selectedProvider = saved ?? (model.effectiveConfiguration.providerID == .deepSeekOfficial ? DeepSeekSearchProvider.identifierValue : "none")
            await refreshCredentialStatus(for: selectedProvider)
        }
        .alert("Cài đặt tìm kiếm thất bại", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var credentialStatusLabel: String {
        switch credentialStatus {
        case .unknown: "Đang kiểm tra"
        case .configured: "Đã cấu hình"
        case .missing: "Thiếu Key"
        case .originMismatch: "Nguồn không khớp"
        }
    }

    private func refreshCredentialStatus(for providerID: String) async {
        guard providerID == ExaSearchProvider.identifierValue || providerID == PerplexitySearchProvider.identifierValue else {
            credentialStatus = .unknown
            return
        }
        credentialStatus = await model.searchProviderCredentialStatus(for: providerID)
    }

    private func saveKey() {
        isSaving = true
        Task {
            do {
                try await model.saveSearchProviderAPIKey(apiKey, providerID: selectedProvider)
                model.setWebSearchProvider(selectedProvider)
                apiKey = ""
                await refreshCredentialStatus(for: selectedProvider)
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }

    private func deleteKey() {
        isSaving = true
        Task {
            do {
                try await model.deleteSearchProviderAPIKey(providerID: selectedProvider)
                credentialStatus = .missing
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

private struct LocalWebhookSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var secret = ""
    @State private var configured = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var rules: [LocalWebhookRule] = []
    @State private var ruleID = ""
    @State private var providerKind = "github"
    @State private var eventName = "*"
    @State private var jobLabel = ""
    @State private var prompt = ""
    @State private var maximumAttempts = 1
    @State private var wakeActiveSession = false

    var body: some View {
        Form {
            Section {
                SecureField("Webhook Secret", text: $secret)
                    .textContentType(.password)
                    .accessibilityIdentifier("github-webhook-secret")
                LabeledContent("Kiểm tra chữ ký", value: configured ? "Đã bật" : "Chưa cấu hình")
                HStack {
                    Button("Lưu") { save() }
                        .buttonStyle(.borderedProminent)
                        .disabled(secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                    if configured {
                        Button("Xóa Secret", role: .destructive) { remove() }
                            .disabled(isSaving)
                    }
                    if isSaving { ProgressView().controlSize(.small) }
                }
            } header: {
                Text("Chữ ký GitHub")
            } footer: {
                Text("Sau khi thiết lập, POST /webhook/github phải kèm X-Hub-Signature-256 khớp. Sự kiện vẫn chỉ chiếu vào Job trên máy.")
            }

            Section {
                if rules.isEmpty {
                    Text("Khi chưa cấu hình, mọi sự kiện dùng Job cục bộ mặc định.")
                        .foregroundStyle(.secondary)
                }
                ForEach(rules) { rule in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(rule.id).font(.headline)
                        Text("\(rule.providerKind) / \(rule.eventName) → \(rule.jobLabel)")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            Task { try? await model.deleteLocalWebhookRule(id: rule.id); await reloadRules() }
                        } label: { Label("Xóa", systemImage: "trash") }
                    }
                }
                TextField("ID quy tắc", text: $ruleID)
                    .textInputAutocapitalization(.never)
                TextField("Provider (ví dụ github)", text: $providerKind)
                    .textInputAutocapitalization(.never)
                TextField("Sự kiện (* nghĩa là tất cả)", text: $eventName)
                    .textInputAutocapitalization(.never)
                TextField("Nhãn Job (tùy chọn)", text: $jobLabel)
                TextField("Gợi ý đánh thức (tùy chọn)", text: $prompt, axis: .vertical)
                Stepper("Thử lại khi lỗi: \(maximumAttempts) lần", value: $maximumAttempts, in: 1...5)
                Toggle("Đánh thức Agent hiện tại sau sự kiện", isOn: $wakeActiveSession)
                Button("Lưu quy tắc") { saveRule() }
                    .disabled(ruleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("Webhook Rules")
            } footer: {
                Text("Quy tắc khớp theo provider và event; {event}, {delivery}, {payload} có thể dùng trong gợi ý đánh thức.")
            }

            Section {
                LabeledContent("Địa chỉ trên máy", value: "127.0.0.1")
                Text("iOS không cung cấp nghe liên tục trên Internet công cộng; khi cần cổng vào bên ngoài hãy dùng đường hầm hoặc chuyển tiếp đẩy do người dùng tự cấu hình, đồng thời giữ bằng chứng sự kiện trên máy.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Phạm vi lắng nghe")
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("GitHub Webhook")
        .task { configured = await model.localWebhookSecretConfigured(); await reloadRules() }
        .alert("Thiết lập Webhook thất bại", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func save() {
        isSaving = true
        Task {
            do {
                try await model.saveLocalWebhookSecret(secret)
                secret = ""
                configured = true
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }

    private func remove() {
        isSaving = true
        Task {
            do {
                try await model.deleteLocalWebhookSecret()
                configured = false
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }

    private func reloadRules() async {
        rules = await model.localWebhookRules()
    }

    private func saveRule() {
        Task {
            do {
                let rule = try LocalWebhookRule(
                    id: ruleID,
                    providerKind: providerKind,
                    eventName: eventName,
                    jobLabel: jobLabel.isEmpty ? nil : jobLabel,
                    prompt: prompt.isEmpty ? nil : prompt,
                    maximumAttempts: maximumAttempts,
                    wakeActiveSession: wakeActiveSession
                )
                try await model.saveLocalWebhookRule(rule)
                ruleID = ""; jobLabel = ""; prompt = ""; wakeActiveSession = false
                await reloadRules()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct DiagnosticLogView: View {
    @EnvironmentObject private var model: AppModel

    @State private var isRefreshing = false
    @State private var isPreparingExport = false
    @State private var isFileExporterPresented = false
    @State private var exportDocument: ConversationExportFileDocument?
    @State private var exportFilename = "Harness-Diagnostics"
    @State private var workspaceExportPath: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Agent", value: model.isRunning ? "Đang chạy" : "Trống")
                LabeledContent("Bước hiện tại", value: "\(model.currentStep)")
                LabeledContent("Quỹ đạo phiên", value: "\(model.trajectoryEvents.count) mục")
                LabeledContent("Harness Trace", value: "\(model.harnessTraceEvents.count) mục")
            } header: {
                Label("Lần chạy hiện tại", systemImage: "waveform.path.ecg")
            }

            Section {
                Text(model.diagnosticHostStateDescription)
                    .font(.footnote)
                    .textSelection(.enabled)

                if let diagnostics = model.ishPluginHostDiagnostics {
                    LabeledContent("RPC đang chờ", value: "\(diagnostics.pendingRequestCount)")
                    LabeledContent(
                        "Chờ ghi stdin",
                        value: ByteCountFormatter.string(
                            fromByteCount: Int64(diagnostics.outboundQueuedBytes),
                            countStyle: .memory
                        )
                    )
                    LabeledContent(
                        "Ghi stdin",
                        value: diagnostics.outboundWriteInFlight ? "Đang tiến hành" : "Trống"
                    )
                    LabeledContent("Số lần stdin bị từ chối", value: "\(diagnostics.rejectedWriteCount)")
                    if let failure = diagnostics.lastTransportFailure {
                        LabeledContent("Lỗi truyền gần đây") {
                            Text(failure)
                                .font(.caption.monospaced())
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    if !diagnostics.stderrTail.isEmpty {
                        DisclosureGroup("Đầu ra stderr gần đây") {
                            Text(diagnostics.stderrTail)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }

                if let failure = model.ishPluginMarketplaceFailure {
                    Text(failure.message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            } header: {
                Label("Cordis Host", systemImage: "terminal")
            }

            Section {
                Button("Làm mới nhật ký", systemImage: "arrow.clockwise") {
                    refresh()
                }
                .disabled(isRefreshing || isPreparingExport)

                Button("Xuất nhật ký chi tiết", systemImage: "square.and.arrow.up") {
                    prepareExport()
                }
                .disabled(isRefreshing || isPreparingExport)

                if isRefreshing || isPreparingExport {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(isPreparingExport ? "Đang tạo nhật ký đã lược bỏ dữ liệu nhạy cảm…" : "Đang làm mới trạng thái trên máy…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                DisclosureGroup("Nội dung xuất & lược bỏ nhạy cảm") {
                    Text("Bản xuất gồm trạng thái thiết bị & chạy, plugin Cordis, stderr của Plugin Host, telemetry runtime giới hạn, Harness Trace và toàn bộ quỹ đạo phiên hiện tại. API Key, Authorization và các trường mật khẩu/Secret thường gặp sẽ được lược bỏ trên điện thoại trước khi ghi tệp; đồng thời ghi vào không gian làm việc Downloads cục bộ của phiên hiện tại.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Lược bỏ dữ liệu nhạy cảm trên máy trước khi xuất, và lưu vào Downloads của phiên hiện tại.")
            }

            Section {
                Toggle("Ghi mẫu hiệu năng/tài nguyên giới hạn", isOn: Binding(get: { model.backgroundPreferences.isPerformanceResourceSamplingEnabled }, set: { model.backgroundPreferences.isPerformanceResourceSamplingEnabled = $0 }))
                    .onChange(of: model.backgroundPreferences.isPerformanceResourceSamplingEnabled) { _ in
                        Task { await model.configureRuntimePerformanceSampling() }
                    }

                DisclosureGroup("Nội dung lấy mẫu & riêng tư") {
                    Text("Khi bật chỉ ghi các dấu số học giới hạn về nhiệt, pin yếu và tiền/hậu cảnh; không ghi prompt, tham số hay đầu ra công cụ, URL, header, Cookie, biến môi trường và call stack.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Lấy mẫu hiệu năng & tài nguyên")
            } footer: {
                Text("Mặc định tắt, chỉ ghi dấu số học hệ thống giới hạn.")
            }

            if let workspaceExportPath {
                Section {
                    Text(workspaceExportPath)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                } header: {
                    Text("Bản sao cục bộ")
                } footer: {
                    Text("Đây là đường dẫn tương đối trong không gian làm việc cách ly theo băm của phiên hiện tại, không chứa ID gốc của phiên.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Nhật ký chi tiết")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $isFileExporterPresented,
            document: exportDocument,
            contentType: ConversationExportFileDocument.logContentType,
            defaultFilename: exportFilename
        ) { result in
            exportDocument = nil
            if case let .failure(error) = result {
                model.presentError(error)
            }
        }
    }

    private func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task { @MainActor in
            await model.refreshDiagnostics()
            isRefreshing = false
        }
    }

    private func prepareExport() {
        guard !isPreparingExport else { return }
        isPreparingExport = true
        Task { @MainActor in
            defer { isPreparingExport = false }
            do {
                let export = try await model.diagnosticReportExport()
                exportDocument = ConversationExportFileDocument(data: export.data)
                workspaceExportPath = export.workspacePath
                exportFilename = "Harness-Diagnostics-\(Self.filenameTimestamp())"
                isFileExporterPresented = true
            } catch {
                model.presentError(error)
            }
        }
    }

    private static func filenameTimestamp(date: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}

private struct ToolApprovalSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isRevokeAllConfirmationPresented = false

    var body: some View {
        Form {
            if model.trustedToolApprovals.isEmpty {
                Section {
                    Label("Chưa có ủy quyền công cụ dài hạn", systemImage: "checkmark.shield")
                } footer: {
                    Text("Chỉ khi chọn “Luôn cho phép” trong hộp thoại đầu tiên mới lưu; quyền riêng tư hệ thống iOS vẫn do hệ thống quản lý riêng.")
                }
            } else {
                Section {
                    ForEach(model.trustedToolApprovals) { grant in
                        ToolApprovalGrantRow(grant: grant) {
                            model.revokeToolApproval(id: grant.id)
                        }
                    }
                    Button("Thu hồi mọi ủy quyền công cụ", role: .destructive) {
                        isRevokeAllConfirmationPresented = true
                    }
                } header: {
                    Text("Ủy quyền dài hạn")
                } footer: {
                    Text("Quyền riêng tư hệ thống iOS vẫn do hệ thống quản lý riêng.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Ủy quyền công cụ")
        .confirmationDialog(
            "Thu hồi mọi ủy quyền công cụ?",
            isPresented: $isRevokeAllConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Thu hồi tất cả", role: .destructive) {
                model.revokeAllToolApprovals()
            }
        } message: {
            Text("Sau khi xóa, lần gọi công cụ trúng cùng phạm vi tiếp theo sẽ hỏi lại.")
        }
    }
}

private struct ToolApprovalGrantRow: View {
    let grant: ToolApprovalGrant
    let onRevoke: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            HarnessIconTile(
                systemImage: grant.scope.risk.systemImage,
                tint: grant.scope.risk.tint,
                size: 30
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(grant.scope.toolName)
                    .font(.headline)
                Text(grant.scope.risk.title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(grant.scope.resourceSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Text(grant.scope.modelDestination)
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button(role: .destructive, action: onRevoke) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Thu hồi ủy quyền \(grant.scope.toolName)")
        }
        .accessibilityElement(children: .contain)
    }
}

private extension ToolRisk {
    var systemImage: String {
        switch self {
        case .pure:
            "equal.circle"
        case .localState:
            "iphone"
        case .sensitiveRead:
            "eye"
        case .sideEffect:
            "hammer"
        case .destructive:
            "exclamationmark.triangle"
        }
    }

    var tint: Color {
        switch self {
        case .pure, .localState:
            .secondary
        case .sensitiveRead:
            .blue
        case .sideEffect:
            .orange
        case .destructive:
            .red
        }
    }
}

private extension ToolApprovalScope {
    var resourceSummary: String {
        if toolName == Self.allLocalToolsMarker,
           resources == [Self.allLocalToolsResource] {
            return "Công cụ trên máy (mọi mức rủi ro)"
        }
        return resources.map { resource in
            switch resource {
            case "tool":
                "Toàn bộ công cụ"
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

// MARK: - Máy chủ MCP (stdio chạy trong iSH)

private struct MCPServerDraft: Identifiable {
    let id = UUID()
    var originalName: String?
    var serverName = ""
    var transport: MCPTransportKind = .stdio
    var url = ""
    var token = ""
    var noTokenNeeded = false
    var command = ""
    var argsText = ""
    var envText = ""
    var cwd = ""
    var isEnabled = true

    init(configured: MCPConfiguredServer? = nil) {
        if let configured {
            originalName = configured.server.serverName
            serverName = configured.server.serverName
            transport = configured.server.transport
            url = configured.server.url ?? ""
            // Token chi doc tu Keychain de biet may chu da cau hinh token;
            // gia tri that khong bao gio duoc dien vao truong nay.
            noTokenNeeded = configured.server.tokenReference == nil
            token = ""
            command = configured.server.command
            argsText = configured.server.args.joined(separator: "\n")
            envText = configured.server.env
                .sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value)" }
                .joined(separator: "\n")
            cwd = configured.server.cwd ?? ""
            isEnabled = configured.isEnabled
        }
    }

    func makeConfigured() -> MCPConfiguredServer {
        var env: [String: String] = [:]
        for rawLine in envText.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, let separatorIndex = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<separatorIndex]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: separatorIndex)...])
            guard !key.isEmpty else { continue }
            env[key] = value
        }
        let args = argsText
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let trimmedCwd = cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = serverName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokenReference: CredentialReference?
        if transport == .http, !noTokenNeeded, !trimmedToken.isEmpty {
            tokenReference = CredentialReference(rawValue: "mcp.\(trimmedName.lowercased()).token")
        } else {
            tokenReference = nil
        }
        return MCPConfiguredServer(
            server: MCPStdioServerConfiguration(
                serverName: trimmedName,
                command: command.trimmingCharacters(in: .whitespacesAndNewlines),
                args: args,
                env: env,
                cwd: trimmedCwd.isEmpty ? nil : trimmedCwd,
                transport: transport,
                url: transport == .http && !trimmedURL.isEmpty ? trimmedURL : nil,
                tokenReference: tokenReference
            ),
            isEnabled: isEnabled
        )
    }

    /// Token nhap trong editor chi ton tai trong bo nho, sau do luu vao
    /// Keychain qua AppModel; khong ghi vao file cau hinh JSON.
    var pendingToken: String? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private struct MCPSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var servers: [MCPConfiguredServer] = []
    @State private var loadError: String?
    @State private var editorDraft: MCPServerDraft?
    @State private var deleteCandidate: MCPConfiguredServer?
    @State private var testServer: MCPConfiguredServer?
    @State private var testingServerName: String?
    @State private var testMessage: String?

    var body: some View {
        List {
            Section {
                if servers.isEmpty {
                    Text("Chưa có máy chủ MCP nào. Thêm một máy chủ stdio chạy trong Linux iSH của ứng dụng (ví dụ lệnh python3, npx hoặc đường dẫn script trong workspace).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(servers, id: \.server.serverName) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(entry.server.serverName)
                                .font(.body.weight(.medium))
                            Spacer()
                            snapshotLabel(for: entry)
                        }
                        Text(serverSubtitle(for: entry))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        HStack {
                            Toggle("Bật", isOn: binding(for: entry))
                                .font(.subheadline)
                            Spacer()
                            Button {
                                testServer = entry
                            } label: {
                                Label("Test kết nối", systemImage: "waveform.path.ecg")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(testingServerName != nil)
                            .accessibilityIdentifier("mcp-test-\(entry.server.serverName)")
                        }
                        if testingServerName == entry.server.serverName, let testMessage {
                            Text(testMessage)
                                .font(.caption)
                                .foregroundStyle(testMessage.hasPrefix("Kết nối thành công") ? .green : .red)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { editorDraft = MCPServerDraft(configured: entry) }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            deleteCandidate = entry
                        } label: {
                            Label("Xóa", systemImage: "trash")
                        }
                    }
                }
            } header: {
                Text("Máy chủ MCP (stdio trong iSH hoặc HTTP từ xa)")
            }

            Section {
                Button {
                    editorDraft = MCPServerDraft()
                } label: {
                    Label("Thêm máy chủ MCP", systemImage: "plus")
                }
                Button {
                    Task { await model.replaceMCPConfigurations(servers) }
                } label: {
                    Label("Kết nối lại tất cả", systemImage: "arrow.clockwise")
                }
            } footer: {
                Text("Công cụ MCP chỉ xuất hiện khi máy chủ kết nối thành công, với tên dạng mcp__<may_chu>__<cong_cu>. Máy chủ stdio chạy trong Linux iSH nhúng của ứng dụng; máy chủ HTTP kết nối tới URL từ xa và token (nếu có) chỉ lưu trong Keychain, không bao giờ ghi vào file cấu hình. Tên máy chủ chỉ gồm chữ, số, dấu gạch dưới và gạch ngang (tối đa 32 ký tự).")
            }
        }
        .navigationTitle("Máy chủ MCP")
        .task { await load() }
        .alert(
            "Lỗi MCP",
            isPresented: Binding(
                get: { loadError != nil },
                set: { presented in if !presented { loadError = nil } }
            )
        ) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(loadError ?? "")
        }
        .sheet(item: $editorDraft) { draft in
            MCPServerEditorView(draft: draft) { updated in
                editorDraft = nil
                Task {
                    if let token = draft.pendingToken,
                       let url = updated.server.url {
                        try? await model.saveMCPServerToken(
                            token,
                            forServerName: updated.server.serverName,
                            url: url
                        )
                    } else if updated.server.transport == .http && draft.noTokenNeeded {
                        try? await model.saveMCPServerToken(
                            "",
                            forServerName: updated.server.serverName,
                            url: updated.server.url ?? ""
                        )
                    }
                    save(updated, replacing: draft.originalName)
                }
            }
        }
        .task(id: testServer?.server.serverName) {
            guard let server = testServer else { return }
            testingServerName = server.server.serverName
            testMessage = nil
            let result = await model.testMCPServer(server)
            testMessage = result
            testingServerName = nil
            testServer = nil
        }
        .confirmationDialog(
            "Xóa máy chủ MCP?",
            isPresented: Binding(
                get: { deleteCandidate != nil },
                set: { presented in if !presented { deleteCandidate = nil } }
            )
        ) {
            Button("Xóa", role: .destructive) {
                if let candidate = deleteCandidate { delete(candidate) }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text(deleteCandidate.map { "Máy chủ \($0.server.serverName) sẽ bị gỡ khỏi cấu hình." } ?? "")
        }
    }

    private func serverSubtitle(for entry: MCPConfiguredServer) -> String {
        if entry.server.transport == .http {
            let url = entry.server.url ?? ""
            return "HTTP · \(url)" + (entry.server.tokenReference != nil ? " · có token (Keychain)" : " · không cần token")
        }
        return entry.server.command + " " + entry.server.args.joined(separator: " ")
    }

    @ViewBuilder
    private func snapshotLabel(for entry: MCPConfiguredServer) -> some View {
        if let snapshot = model.mcpServerSnapshots.first(where: { $0.serverName == entry.server.serverName }) {
            Text("\(snapshot.toolCount) công cụ")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func binding(for entry: MCPConfiguredServer) -> Binding<Bool> {
        Binding(
            get: {
                servers.first(where: { $0.server.serverName == entry.server.serverName })?.isEnabled
                    ?? entry.isEnabled
            },
            set: { enabled in
                if let index = servers.firstIndex(where: { $0.server.serverName == entry.server.serverName }) {
                    servers[index] = MCPConfiguredServer(
                        server: servers[index].server,
                        isEnabled: enabled
                    )
                }
                Task { await persist() }
            }
        )
    }

    private func load() async {
        do {
            servers = try await model.mcpConfigurationStore.load()
            loadError = nil
        } catch {
            servers = []
            loadError = error.localizedDescription
        }
        await model.refreshMCPSnapshots()
    }

    private func persist() async {
        await model.replaceMCPConfigurations(servers)
        await model.refreshMCPSnapshots()
    }

    private func save(_ updated: MCPConfiguredServer, replacing originalName: String?) {
        if let originalName, originalName != updated.server.serverName {
            servers.removeAll { $0.server.serverName == originalName }
        }
        if let index = servers.firstIndex(where: { $0.server.serverName == updated.server.serverName }) {
            servers[index] = updated
        } else {
            servers.append(updated)
        }
        Task { await persist() }
    }

    private func delete(_ entry: MCPConfiguredServer) {
        servers.removeAll { $0.server.serverName == entry.server.serverName }
        deleteCandidate = nil
        Task { await persist() }
    }
}

private struct MCPServerEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MCPServerDraft
    let onSave: (MCPConfiguredServer) -> Void

    init(draft: MCPServerDraft, onSave: @escaping (MCPConfiguredServer) -> Void) {
        _draft = State(initialValue: draft)
        self.onSave = onSave
    }

    private var trimmedName: String {
        draft.serverName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedURL: String {
        draft.url.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        guard !trimmedName.isEmpty else { return false }
        if draft.transport == .http {
            return trimmedURL.hasPrefix("https://")
        }
        return !draft.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Máy chủ") {
                    TextField("Tên máy chủ (vd: filesystem)", text: $draft.serverName)
                        .autocorrectionDisabled()
                    Picker("Loại kết nối", selection: $draft.transport) {
                        Text("HTTP từ xa (URL)").tag(MCPTransportKind.http)
                        Text("Lệnh cục bộ trong iSH (stdio)").tag(MCPTransportKind.stdio)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Bật khi mở ứng dụng", isOn: $draft.isEnabled)
                }

                if draft.transport == .http {
                    // Don gian theo yeu cau: chi URL + token + nut "khong can token".
                    Section("Kết nối HTTP") {
                        TextField("URL máy chủ MCP (https://…)", text: $draft.url)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                        SecureField("Token (Bearer) — để trống nếu không cần", text: $draft.token)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Toggle("Máy chủ này không cần token", isOn: $draft.noTokenNeeded)
                            .onChange(of: draft.noTokenNeeded) { needed in
                                if needed { draft.token = "" }
                            }
                        Text("Token chỉ được lưu trong Keychain của máy này (không ghi vào file cấu hình, không gửi kèm prompt hay log).")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        TextField("Lệnh (vd: python3, npx, /le/duong/dan/script.py)", text: $draft.command)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    Section {
                        TextEditor(text: $draft.argsText)
                            .frame(minHeight: 70)
                    } header: {
                        Text("Đối số (mỗi dòng một đối số)")
                    }
                    Section {
                        TextEditor(text: $draft.envText)
                            .frame(minHeight: 70)
                    } header: {
                        Text("Biến môi trường (KEY=GIÁ_TRỊ, mỗi dòng một mục)")
                    }
                    Section("Thư mục làm việc") {
                        TextField("Để trống = thư mục workspace", text: $draft.cwd)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                }
            }
            .navigationTitle(draft.originalName == nil ? "Thêm máy chủ MCP" : "Sửa máy chủ MCP")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        onSave(draft.makeConfigured())
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}

