import SwiftUI

enum SetupMode: Equatable {
    case onboarding
    case editing
    case profile(String)
    case addingCatalog(ModelProviderID)
    case addingCustom
}

struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let mode: SetupMode

    @State private var draft = AgentConfiguration()
    @State private var profileID = ""
    @State private var displayName = ""
    @State private var isCustomProfile = false
    @State private var apiKey = ""
    @State private var oauthAccessToken = ""
    @State private var oauthRefreshToken = ""
    @State private var oauthExpiresAt = ""
    @State private var oauthTokenEndpoint = ""
    @State private var oauthClientID = ""
    @State private var catalog = SetupModelCatalog.builtIn(for: AgentConfiguration())
    @State private var isDiscoveringModels = false
    @State private var isSaving = false
    @State private var modelDiscoveryError: String?
    @State private var inlineError: String?
    @State private var didLoad = false
    @FocusState private var focusedField: Field?

    private enum Field {
        case profileID
        case displayName
        case baseURL
        case apiKey
        case model
    }

    private var provider: ModelProviderDescriptor {
        ModelProviderCatalog.descriptor(for: draft.providerID)
    }

    private var visibleCatalog: SetupModelCatalog {
        guard catalog.identity == ModelCatalogIdentity(configuration: draft) else {
            return .builtIn(for: draft)
        }
        return catalog
    }

    private var providerSelection: Binding<ModelProviderID> {
        Binding(
            get: { draft.providerID },
            set: { selectProvider($0) }
        )
    }

    private var existingProfile: ProviderProfile? {
        guard let existingProfileID else { return nil }
        return model.providerDirectory.profile(id: existingProfileID)
    }

    private var existingProfileID: String? {
        switch mode {
        case .onboarding:
            return model.providerDirectory.profile(id: profileID)?.id
        case .editing:
            return model.activeProviderProfile?.id
        case let .profile(id):
            return id
        case .addingCatalog, .addingCustom:
            return nil
        }
    }

    private var canChangeCatalogProvider: Bool {
        mode == .onboarding
    }

    private var isCreatingProfile: Bool {
        switch mode {
        case .addingCatalog, .addingCustom:
            true
        case .onboarding, .editing, .profile:
            false
        }
    }

    private var makeActiveAfterSave: Bool {
        switch mode {
        case .onboarding, .editing, .addingCatalog, .addingCustom:
            return true
        case let .profile(id):
            return model.providerDirectory.activeProfileID == id
        }
    }

    private var navigationTitle: String {
        switch mode {
        case .onboarding:
            "Cấu hình Harness"
        case .editing, .profile:
            "Sửa nhà cung cấp"
        case .addingCatalog:
            "Thêm nhà cung cấp"
        case .addingCustom:
            "Nhà cung cấp tùy chỉnh"
        }
    }

    private var keyPlaceholder: String {
        guard let existingProfile else { return "API Key" }
        return model.credentialStatus(for: existingProfile) == .configured
            ? "API Key (để trống để giữ nguyên)"
            : "API Key"
    }

    private var canRefreshModels: Bool {
        provider.supportsRemoteModelDiscovery
            && !isDiscoveringModels
            && (try? draft.modelsURL()) != nil
    }

    private var selectedModelLabel: String {
        guard !draft.model.isEmpty else { return "Chưa chọn" }
        return visibleCatalog.models.first(where: { $0.id == draft.model })?.name
            ?? draft.model
    }

    private var compatibilityForegroundStyle: AnyShapeStyle {
        provider.supportsCurrentInferenceWire
            ? AnyShapeStyle(.secondary)
            : AnyShapeStyle(.orange)
    }

    private var effectiveRetryPolicy: ProviderRetryPolicyConfiguration {
        draft.retryPolicy ?? .upstreamDefault
    }

    private var retryModeBinding: Binding<ProviderRetryPolicyConfiguration.Mode> {
        Binding(
            get: { effectiveRetryPolicy.mode },
            set: { mode in
                var policy = effectiveRetryPolicy
                policy.mode = mode
                draft.retryPolicy = policy
            }
        )
    }

    private var retryCountBinding: Binding<Int> {
        Binding(
            get: { effectiveRetryPolicy.maxRetries ?? 5 },
            set: { value in
                var policy = effectiveRetryPolicy
                policy.maxRetries = value
                draft.retryPolicy = policy
            }
        )
    }

    private var wireProfileBinding: Binding<OpenAICompatibleWireProfile> {
        Binding(
            get: { draft.openAIWireProfile ?? OpenAICompatibleWireProfile.resolve(draft) },
            set: { draft.openAIWireProfile = $0 }
        )
    }

    private var effectiveOpenAICompatibility: OpenAICompletionsCompatibility {
        (draft.openAIWireProfile ?? OpenAICompatibleWireProfile.resolve(draft))
            .compatibilityBaseline
            .overlaying(draft.openAICompatibility)
    }

    private func compatibilityBoolBinding(
        _ keyPath: WritableKeyPath<OpenAICompletionsCompatibility, Bool?>
    ) -> Binding<Bool> {
        Binding(
            get: { effectiveOpenAICompatibility[keyPath: keyPath] ?? false },
            set: { value in
                var compatibility = draft.openAICompatibility ?? .init()
                compatibility[keyPath: keyPath] = value
                draft.openAICompatibility = compatibility
            }
        )
    }

    private var maxTokensFieldBinding: Binding<OpenAICompletionsCompatibility.MaxTokensField> {
        Binding(
            get: { effectiveOpenAICompatibility.maxTokensField ?? .maxTokens },
            set: { value in
                var compatibility = draft.openAICompatibility ?? .init()
                compatibility.maxTokensField = value
                draft.openAICompatibility = compatibility
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                identitySection
                connectionSection
                modelSection
                if mode != .onboarding {
                    inferenceSection
                }
                securitySection

                if let inlineError {
                    Section {
                        Text(inlineError)
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                saveActionBar
            }
            .toolbar {
                if mode != .onboarding {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Hủy") {
                            dismiss()
                        }
                    }
                }
            }
            .task {
                guard !didLoad else { return }
                loadDraft()
                didLoad = true

                if existingProfile != nil,
                   existingProfile.map(model.credentialStatus(for:)) == .configured,
                   provider.supportsRemoteModelDiscovery {
                    await discoverModels(forceRefresh: false)
                }
            }
        }
    }

    private var saveActionBar: some View {
        VStack(spacing: 0) {
            Divider()
            Button {
                save()
            } label: {
                Group {
                    if isSaving {
                        ProgressView()
                    } else {
                        Text(mode == .onboarding ? "Lưu và bắt đầu" : "Lưu")
                            .fontWeight(.semibold)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 24)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(
                isSaving
                    || isDiscoveringModels
                    || !provider.supportsCurrentInferenceWire
            )
            .accessibilityIdentifier("save-configuration")
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(.bar)
    }

    @ViewBuilder
    private var identitySection: some View {
        Section {
            if canChangeCatalogProvider {
                HStack {
                    Text("Nhà cung cấp")
                    Spacer()
                    Picker("Nhà cung cấp", selection: providerSelection) {
                        ForEach(ModelProviderCatalog.providers) { provider in
                            Text(provider.displayName).tag(provider.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .disabled(isDiscoveringModels)
                    .accessibilityIdentifier("provider-picker")
                }
            } else {
                LabeledContent("Provider ID", value: profileID.isEmpty ? "Chưa điền" : profileID)
            }

            if mode == .addingCustom || (mode == .onboarding && isCustomProfile) {
                TextField("ví dụ acme-gateway", text: $profileID)
                    .accessibilityIdentifier("provider-id-field")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .profileID)
            }

            if mode != .onboarding || isCustomProfile {
                TextField("Tên hiển thị", text: $displayName)
                    .accessibilityIdentifier("provider-display-name-field")
                    .focused($focusedField, equals: .displayName)
            }

            if isCustomProfile {
                LabeledContent("Giao thức API", value: "OpenAI Chat Completions")
            } else {
                Text(provider.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Nhà cung cấp")
        } footer: {
            if mode == .onboarding {
                Text("Sau có thể sửa tên, địa chỉ, khóa và mô hình trong Cài đặt.")
            } else {
                Text("Provider ID sẽ ghi vào phiên và tham chiếu thông tin đăng nhập, lưu xong không đổi tên được; tên hiển thị, địa chỉ, khóa và danh mục mô hình vẫn sửa được.")
            }
        }
    }

    private var connectionSection: some View {
        Section {
            TextField("API Base URL", text: $draft.baseURL)
                .accessibilityIdentifier("base-url-field")
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: .baseURL)
                .disabled(isDiscoveringModels)

            SecureField(keyPlaceholder, text: $apiKey)
            .accessibilityIdentifier("api-key-field")
            .textContentType(.password)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focusedField, equals: .apiKey)
            .disabled(isDiscoveringModels)

            DisclosureGroup("OAuth grant (nâng cao)") {
                SecureField("Access token", text: $oauthAccessToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Refresh token (tùy chọn)", text: $oauthRefreshToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("URL HTTPS endpoint token (tùy chọn)", text: $oauthTokenEndpoint)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Client ID (tùy chọn)", text: $oauthClientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Thời gian hết hạn ISO 8601 (tùy chọn)", text: $oauthExpiresAt)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Text("Điền access token rồi lưu sẽ dùng làm thông tin đăng nhập của Profile này; không điền sẽ giữ grant đã có.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .disabled(isDiscoveringModels)
        } header: {
            Text("Kết nối")
        } footer: {
            Text(
                mode == .onboarding
                    ? "API Key hoặc OAuth grant chỉ lưu trong Keychain trên máy; yêu cầu mô hình gửi tới nhà cung cấp đã chọn, vòng Agent và công cụ vẫn thực thi trên iPhone này."
                    : "API Key hoặc OAuth grant chỉ ghi vào mục Keychain trên máy của Provider ID này, và gắn với tên miền và cổng HTTPS hiện tại. Suy luận mô hình đi qua nhà cung cấp đã chọn, vòng Agent và công cụ vẫn thực thi trong iPhone này."
            )
        }
    }

    private var modelSection: some View {
        Section {
            if visibleCatalog.models.isEmpty {
                Label("Danh mục hiện tại không có mô hình tích hợp", systemImage: "tray")
                    .foregroundStyle(.secondary)
            } else {
                NavigationLink {
                    ModelSelectionView(
                        models: visibleCatalog.models,
                        selection: $draft.model
                    )
                } label: {
                    LabeledContent("Chọn từ danh mục", value: selectedModelLabel)
                }
                .accessibilityIdentifier("model-catalog-link")
            }

            TextField("Nhập ID mô hình thủ công", text: $draft.model)
                .accessibilityIdentifier("model-field")
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: .model)

            ModelCatalogStatusView(
                catalog: visibleCatalog,
                isLoading: isDiscoveringModels
            )

            Button("Làm mới mô hình", systemImage: "arrow.clockwise") {
                Task {
                    await discoverModels(forceRefresh: true)
                }
            }
            .disabled(!canRefreshModels)
            .accessibilityIdentifier("refresh-models")

            if let compatibilityNotice = provider.compatibilityNotice {
                Label(
                    compatibilityNotice,
                    systemImage: provider.supportsCurrentInferenceWire
                        ? "info.circle"
                        : "exclamationmark.triangle.fill"
                )
                .font(.footnote)
                .foregroundStyle(compatibilityForegroundStyle)
            }

            if let modelDiscoveryError {
                Text(modelDiscoveryError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Mô hình")
        } footer: {
            Text(
                mode == .onboarding
                    ? "Có thể chọn từ danh mục hoặc điền thẳng ID mô hình; làm mới danh mục chỉ tạm dùng Key hiện tại."
                    : "Mô hình ngoài danh mục có thể điền trực tiếp. Khi làm mới, Key đang nhập chỉ dùng cho yêu cầu /models cùng nguồn lần này; yêu cầu xong trường này sẽ xóa sạch, cần nhập lại trước khi lưu."
            )
        }
    }

    private var inferenceSection: some View {
        Section {
            Picker("Chế độ suy luận", selection: $draft.reasoningMode) {
                ForEach(draft.supportedReasoningModes
                    ?? ReasoningMode.supportedModes(for: draft.providerID)) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            if provider.wireProtocol == .openAIChatCompletions {
                Picker("Giao thức tương thích", selection: wireProfileBinding) {
                    ForEach(OpenAICompatibleWireProfile.allCases) { profile in
                        Text(profile.title).tag(profile)
                    }
                }
                Text("Cổng riêng mặc định dùng chế độ thận trọng; chỉ bật trường mở rộng OpenAI hoặc DeepSeek khi cổng tường minh hỗ trợ.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                DisclosureGroup("Tương thích cổng nâng cao") {
                    Toggle(
                        "Gửi reasoning_effort",
                        isOn: compatibilityBoolBinding(\.supportsReasoningEffort)
                    )
                    Toggle(
                        "Trả mức dùng theo stream",
                        isOn: compatibilityBoolBinding(\.supportsUsageInStreaming)
                    )
                    Toggle(
                        "Dùng vai trò developer",
                        isOn: compatibilityBoolBinding(\.supportsDeveloperRole)
                    )
                    Picker("Trường Token đầu ra", selection: maxTokensFieldBinding) {
                        Text("max_tokens").tag(
                            OpenAICompletionsCompatibility.MaxTokensField.maxTokens
                        )
                        Text("max_completion_tokens").tag(
                            OpenAICompletionsCompatibility.MaxTokensField.maxCompletionTokens
                        )
                    }
                    Toggle(
                        "Kết quả công cụ kèm name",
                        isOn: compatibilityBoolBinding(\.requiresToolResultName)
                    )
                    Toggle(
                        "Bổ sung assistant sau kết quả công cụ",
                        isOn: compatibilityBoolBinding(\.requiresAssistantAfterToolResult)
                    )
                    Toggle(
                        "Chuyển nội dung suy luận thành thẻ văn bản",
                        isOn: compatibilityBoolBinding(\.requiresThinkingAsText)
                    )
                    Toggle(
                        "Phát lại reasoning_content",
                        isOn: compatibilityBoolBinding(
                            \.requiresReasoningContentOnAssistantMessages
                        )
                    )
                    Button("Khôi phục mục tương thích preset") {
                        draft.openAICompatibility = nil
                    }
                }
            }

            Picker("Thử lại khi lỗi", selection: retryModeBinding) {
                ForEach(ProviderRetryPolicyConfiguration.Mode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            if effectiveRetryPolicy.mode == .normal {
                TextField("Số lần thử lại tối đa", value: retryCountBinding, format: .number)
                    .keyboardType(.numberPad)
            } else {
                Text("Thử lại liên tục sẽ lùi giới hạn mỗi lần lỗi, cho đến thành công, dừng thủ công hoặc App kết thúc; mỗi lần thử lại vẫn ghi vào quỹ đạo.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }

            LabeledContent("Vòng lặp Agent", value: "Không giới hạn tổng số bước trong App")
            Text("Mỗi phản hồi mô hình đề xuất gọi tối đa 8 công cụ, điện thoại thực thi đồng thời tối đa 2 công cụ an toàn song song, còn lại tự xếp hàng. Suy luận mở rộng Anthropic cần lưu khối ký, hiện chỉ mở mặc định dịch vụ và tắt.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Label("Suy luận", systemImage: "cpu")
        }
    }

    private var securitySection: some View {
        Section {
            Label(
                "API Key và OAuth grant chỉ lưu trong Keychain trên máy, không vào phiên, nhật ký hay môi trường công cụ.",
                systemImage: "lock.shield"
            )
            Label(
                "BYOK trên di động không thể ẩn Key hoàn toàn như backend riêng; đề xuất dùng khóa riêng, có hạn mức, thu hồi được.",
                systemImage: "exclamationmark.shield"
            )
        } header: {
            Text("Ranh giới an toàn")
        }
    }

    private func selectProvider(_ providerID: ModelProviderID) {
        guard providerID != draft.providerID else { return }
        let profile: ProviderProfile
        if providerID != .customOpenAICompatible,
           let stored = model.providerDirectory.profile(id: providerID.rawValue) {
            profile = stored
        } else if providerID == .customOpenAICompatible {
            profile = ProviderProfile.customDraft(
                maxSteps: draft.maxSteps,
                maxOutputTokens: draft.maxOutputTokens
            )
        } else {
            profile = ProviderProfile.catalogDefault(
                for: providerID,
                maxSteps: draft.maxSteps,
                maxOutputTokens: draft.maxOutputTokens
            )
        }
        profileID = profile.id
        displayName = profile.displayName
        isCustomProfile = providerID == .customOpenAICompatible
        draft = profile.configuration()
        draft.profileID = nil
        draft.credentialReference = nil
        apiKey = ""
        oauthAccessToken = ""
        oauthRefreshToken = ""
        oauthExpiresAt = ""
        oauthTokenEndpoint = ""
        oauthClientID = ""
        catalog = .stored(for: profile)
        modelDiscoveryError = nil
        inlineError = nil
    }

    private func discoverModels(forceRefresh: Bool) async {
        guard canRefreshModels else { return }
        let requestConfiguration = draft
        let requestIdentity = ModelCatalogIdentity(configuration: requestConfiguration)
        let temporaryKey = normalizedAPIKey(apiKey)

        isDiscoveringModels = true
        modelDiscoveryError = nil
        defer {
            if let temporaryKey, normalizedAPIKey(apiKey) == temporaryKey {
                apiKey = ""
            }
            isDiscoveringModels = false
        }

        do {
            let snapshot = try await model.discoverModels(
                for: requestConfiguration,
                temporaryAPIKey: temporaryKey,
                forceRefresh: forceRefresh
            )
            guard requestIdentity == ModelCatalogIdentity(configuration: draft) else { return }
            let refreshedCatalog = SetupModelCatalog.merging(
                snapshot,
                existing: visibleCatalog.models,
                for: requestConfiguration
            )
            catalog = refreshedCatalog
            if draft.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let firstModel = refreshedCatalog.models.first {
                draft.model = firstModel.id
            }
            draft.inputModalities = refreshedCatalog.models.first(
                where: { $0.id == draft.model }
            )?.inputModalities
        } catch is CancellationError {
            return
        } catch {
            guard requestIdentity == ModelCatalogIdentity(configuration: draft) else { return }
            modelDiscoveryError = error.localizedDescription
        }
    }

    private func normalizedAPIKey(_ value: String) -> String? {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty ? nil : normalized
    }

    private func makeOAuthCredential() throws -> ProviderOAuthCredential? {
        let access = oauthAccessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let refresh = oauthRefreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let expiry = oauthExpiresAt.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpointText = oauthTokenEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let clientID = oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !access.isEmpty else {
            guard refresh.isEmpty, expiry.isEmpty, endpointText.isEmpty, clientID.isEmpty else {
                throw SetupOAuthError.accessTokenRequired
            }
            return nil
        }
        let tokenEndpoint: URL?
        if endpointText.isEmpty {
            tokenEndpoint = nil
        } else {
            guard let url = URL(string: endpointText) else {
                throw SetupOAuthError.invalidEndpoint
            }
            tokenEndpoint = url
        }
        if (tokenEndpoint == nil) != clientID.isEmpty {
            throw SetupOAuthError.endpointAndClientIDRequired
        }
        let expiresAt: Date?
        if expiry.isEmpty {
            expiresAt = nil
        } else {
            let formatter = ISO8601DateFormatter()
            guard let parsed = formatter.date(from: expiry) else {
                throw SetupOAuthError.invalidExpiry
            }
            expiresAt = parsed
        }
        return ProviderOAuthCredential(
            accessToken: access,
            refreshToken: refresh.isEmpty ? nil : refresh,
            expiresAt: expiresAt,
            tokenEndpoint: tokenEndpoint,
            clientID: clientID.isEmpty ? nil : clientID
        )
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        inlineError = nil
        Task {
            do {
                let routeID = profileID.trimmingCharacters(in: .whitespacesAndNewlines)
                let credentialReference = existingProfile?.id == routeID
                    ? existingProfile?.credentialReference
                    : .providerAPIKey(profileID: routeID)
                let profile = ProviderProfile(
                    id: routeID,
                    displayName: displayName,
                    providerID: draft.providerID,
                    wireProtocol: isCustomProfile
                        ? .openAIChatCompletions
                        : provider.wireProtocol,
                    baseURL: draft.baseURL,
                    credentialReference: credentialReference,
                    models: modelsEnsuringSelection(visibleCatalog.models),
                    defaultModel: draft.model,
                    reasoningMode: draft.reasoningMode,
                    openAIWireProfile: draft.openAIWireProfile,
                    openAICompatibility: draft.openAICompatibility,
                    retryPolicy: draft.retryPolicy ?? .upstreamDefault,
                    maxSteps: draft.maxSteps,
                    maxOutputTokens: draft.maxOutputTokens,
                    isCustom: isCustomProfile
                )
                let oauthCredential = try makeOAuthCredential()
                try await model.saveProviderProfile(
                    profile,
                    apiKey: apiKey,
                    makeActive: makeActiveAfterSave,
                    existingProfileID: existingProfile?.id == routeID
                        ? existingProfile?.id
                        : nil,
                    oauthCredential: oauthCredential
                )
                apiKey = ""
                oauthAccessToken = ""
                oauthRefreshToken = ""
                oauthExpiresAt = ""
                oauthTokenEndpoint = ""
                oauthClientID = ""
                if mode != .onboarding {
                    dismiss()
                }
            } catch {
                inlineError = error.localizedDescription
            }
            isSaving = false
        }
    }

    private func loadDraft() {
        let profile: ProviderProfile
        switch mode {
        case .onboarding, .editing:
            profile = model.activeProviderProfile ?? .catalogDefault(for: .deepSeekOfficial)
        case let .profile(id):
            profile = model.providerDirectory.profile(id: id)
                ?? .catalogDefault(for: .deepSeekOfficial)
        case let .addingCatalog(providerID):
            profile = .catalogDefault(
                for: providerID,
                maxSteps: model.configuration.maxSteps,
                maxOutputTokens: model.configuration.maxOutputTokens
            )
        case .addingCustom:
            profile = .customDraft(
                maxSteps: model.configuration.maxSteps,
                maxOutputTokens: model.configuration.maxOutputTokens
            )
        }

        profileID = profile.id
        displayName = profile.displayName
        isCustomProfile = profile.isCustom
        draft = profile.configuration()
        apiKey = ""
        oauthAccessToken = ""
        oauthRefreshToken = ""
        oauthExpiresAt = ""
        oauthTokenEndpoint = ""
        oauthClientID = ""
        if isCreatingProfile {
            draft.profileID = nil
            draft.credentialReference = nil
        }
        catalog = .stored(for: profile)
    }

    private func modelsEnsuringSelection(_ models: [ProviderModel]) -> [ProviderModel] {
        let selected = draft.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selected.isEmpty, !models.contains(where: { $0.id == selected }) else {
            return models
        }
        return models + [ProviderModel(id: selected)]
    }
}

private struct ModelCatalogIdentity: Equatable {
    let providerID: ModelProviderID
    let baseURL: String

    init(configuration: AgentConfiguration) {
        providerID = configuration.providerID
        baseURL = configuration.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct SetupModelCatalog {
    let identity: ModelCatalogIdentity
    let source: ModelCatalogSource
    let fetchedAt: Date?
    let models: [ProviderModel]

    static func builtIn(for configuration: AgentConfiguration) -> SetupModelCatalog {
        let snapshot = ModelProviderCatalog.builtInSnapshot(for: configuration.providerID)
        return SetupModelCatalog(
            identity: ModelCatalogIdentity(configuration: configuration),
            source: snapshot.source,
            fetchedAt: snapshot.fetchedAt,
            models: snapshot.models
        )
    }

    static func stored(for profile: ProviderProfile) -> SetupModelCatalog {
        SetupModelCatalog(
            identity: ModelCatalogIdentity(configuration: profile.configuration()),
            source: .builtIn,
            fetchedAt: nil,
            models: profile.models
        )
    }

    static func merging(
        _ snapshot: ModelCatalogSnapshot,
        existing: [ProviderModel],
        for configuration: AgentConfiguration
    ) -> SetupModelCatalog {
        guard snapshot.providerID == configuration.providerID else {
            return .builtIn(for: configuration)
        }

        let builtIn = ModelProviderCatalog.builtInSnapshot(for: configuration.providerID).models
        var models = existing.isEmpty ? builtIn : existing
        var positions = Dictionary(
            uniqueKeysWithValues: models.enumerated().map { ($0.element.id, $0.offset) }
        )
        for discoveredModel in snapshot.models {
            if let position = positions[discoveredModel.id] {
                let existing = models[position]
                let builtIn = ModelProviderCatalog.descriptor(for: configuration.providerID)
                    .builtInModels
                    .first(where: { $0.id == discoveredModel.id })
                let refreshedModalities = discoveredModel.inputModalities == [.text]
                    && builtIn?.inputModalities.contains(.image) == true
                    ? builtIn?.inputModalities ?? discoveredModel.inputModalities
                    : discoveredModel.inputModalities
                let resolvedName = discoveredModel.name ?? existing.name
                let resolvedDescription = discoveredModel.description ?? existing.description
                let resolvedContextWindow = discoveredModel.contextWindow ?? existing.contextWindow
                let resolvedMaxOutputTokens = discoveredModel.maxOutputTokens ?? existing.maxOutputTokens
                let resolvedReasoningModes = discoveredModel.reasoningModes ?? existing.reasoningModes
                let resolvedDefaultReasoningMode = discoveredModel.defaultReasoningMode
                    ?? existing.defaultReasoningMode
                let resolvedReasoningWireStyle = discoveredModel.reasoningWireStyle
                    ?? existing.reasoningWireStyle
                models[position] = ProviderModel(
                    id: discoveredModel.id,
                    name: resolvedName,
                    description: resolvedDescription,
                    contextWindow: resolvedContextWindow,
                    maxOutputTokens: resolvedMaxOutputTokens,
                    inputModalities: refreshedModalities,
                    reasoningModes: resolvedReasoningModes,
                    defaultReasoningMode: resolvedDefaultReasoningMode,
                    reasoningWireStyle: resolvedReasoningWireStyle,
                    // A refreshed provider catalog is authoritative for model
                    // capabilities. Keeping the cached value can leave a
                    // vision model marked as text-only after discovery.
                    openAICompatibility: existing.openAICompatibility
                )
            } else {
                positions[discoveredModel.id] = models.count
                models.append(discoveredModel)
            }
        }

        return SetupModelCatalog(
            identity: ModelCatalogIdentity(configuration: configuration),
            source: snapshot.source,
            fetchedAt: snapshot.fetchedAt,
            models: models
        )
    }
}

private struct ModelCatalogStatusView: View {
    let catalog: SetupModelCatalog
    let isLoading: Bool

    var body: some View {
        HStack(spacing: 8) {
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                Text("Đang lấy mô hình…")
            } else {
                Label("\(sourceTitle) · \(catalog.models.count) mục", systemImage: sourceIcon)
            }
            Spacer()
            if let fetchedAt = catalog.fetchedAt, !isLoading {
                Text(fetchedAt, format: .dateTime.month().day().hour().minute())
                    .foregroundStyle(.tertiary)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private var sourceTitle: String {
        switch catalog.source {
        case .builtIn:
            return "Danh mục tích hợp"
        case .remote:
            return "Nhà cung cấp trả về"
        case .cache:
            return "Bộ nhớ đệm trên máy"
        }
    }

    private var sourceIcon: String {
        switch catalog.source {
        case .builtIn:
            return "shippingbox"
        case .remote:
            return "network"
        case .cache:
            return "internaldrive"
        }
    }
}

private struct ModelSelectionView: View {
    @Environment(\.dismiss) private var dismiss

    let models: [ProviderModel]
    @Binding var selection: String

    @State private var searchText = ""

    private var filteredModels: [ProviderModel] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return models }
        return models.filter { model in
            model.id.localizedCaseInsensitiveContains(query)
                || model.name?.localizedCaseInsensitiveContains(query) == true
        }
    }

    var body: some View {
        List(filteredModels) { model in
            Button {
                selection = model.id
                dismiss()
            } label: {
                ModelSelectionRow(model: model, isSelected: model.id == selection)
            }
            .buttonStyle(.plain)
        }
        .harnessCompactListChrome()
        .overlay {
            if filteredModels.isEmpty {
                HarnessContentUnavailableView.search(text: searchText)
            }
        }
        .navigationTitle("Chọn mô hình")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Tìm ID hoặc tên mô hình")
    }
}

private struct ModelSelectionRow: View {
    let model: ProviderModel
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.name ?? model.id)
                    .foregroundStyle(.primary)
                if model.name != nil {
                    Text(model.id)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let capacity = capacityDescription {
                    Text(capacity)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "checkmark")
                .fontWeight(.semibold)
                .foregroundStyle(.tint)
                .opacity(isSelected ? 1 : 0)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var capacityDescription: String? {
        var parts: [String] = []
        if let contextWindow = model.contextWindow {
            parts.append("Ngữ cảnh \(contextWindow.formatted())")
        }
        if let maxOutputTokens = model.maxOutputTokens {
            parts.append("Đầu ra tối đa \(maxOutputTokens.formatted())")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private enum SetupOAuthError: LocalizedError {
    case accessTokenRequired
    case invalidExpiry
    case invalidEndpoint
    case endpointAndClientIDRequired

    var errorDescription: String? {
        switch self {
        case .accessTokenRequired:
            "Trước khi điền refresh token hoặc thời gian hết hạn, hãy điền access token trước."
        case .invalidExpiry:
            "Thời gian hết hạn OAuth phải đúng định dạng ISO 8601."
        case .invalidEndpoint:
            "URL endpoint token OAuth không hợp lệ."
        case .endpointAndClientIDRequired:
            "Khi điền token endpoint phải điền đồng thời client ID, ngược lại cũng vậy."
        }
    }
}
