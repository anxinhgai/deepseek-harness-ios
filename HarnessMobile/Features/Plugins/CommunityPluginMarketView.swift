import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum CommunityPluginMarketMode: String, CaseIterable, Identifiable {
    case catalog
    case installed

    var id: Self { self }

    var title: String {
        switch self {
        case .catalog: "Chợ"
        case .installed: "Đã cài đặt"
        }
    }
}

private enum CommunityPluginMarketSheet: String, Identifiable {
    case github

    var id: String { rawValue }
}

struct CommunityPluginMarketView: View {
    @EnvironmentObject private var model: AppModel
    @State private var mode = CommunityPluginMarketMode.catalog
    @State private var query = ""
    @State private var presentedSheet: CommunityPluginMarketSheet?
    @State private var isFileImporterPresented = false
    @State private var isActionsPresented = false

    var body: some View {
        List {
            HStack(spacing: 8) {
                Picker("Chế độ xem plugin", selection: $mode) {
                    ForEach(CommunityPluginMarketMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("community-plugin-market-mode")
                .controlSize(.small)

                Button {
                    isActionsPresented = true
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("community-plugin-market-actions")
                .accessibilityLabel("Thao tác plugin")
                .disabled(model.isISHPluginMarketplaceWorking)
            }
            .padding(.vertical, 0)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .listRowSeparator(.hidden)

            CommunityPluginMarketHeader()
            CommunityPluginMarketplaceStateSections()
            if let trace = model.nativePluginCompilationTrace {
                CommunityPluginCompilationTraceSection(trace: trace)
            }

            switch mode {
            case .catalog:
                catalogContent
            case .installed:
                installedContent
            }
        }
        .communityPluginListChrome()
        .navigationTitle("Plugin cộng đồng")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $query,
            prompt: Text("Tìm plugin, danh mục hoặc kho lưu trữ")
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await model.refreshISHPluginMarketplace(forceRefresh: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityIdentifier("community-plugin-market-refresh")
                .accessibilityLabel("Làm mới danh mục plugin")
                .disabled(model.isISHPluginMarketplaceWorking)
            }

        }
        .confirmationDialog(
            "Thao tác plugin",
            isPresented: $isActionsPresented,
            titleVisibility: .visible
        ) {
            Button("Làm mới danh mục") {
                Task { await model.refreshISHPluginMarketplace(forceRefresh: true) }
            }
            Button("Kho GitHub") {
                model.clearISHPluginMarketplaceFailure()
                presentedSheet = .github
            }
            Button("Nhập ZIP") {
                isFileImporterPresented = true
            }
            Button("Dọn bộ nhớ đệm tải xuống") {
                Task { await model.clearISHPluginMarketplaceCache() }
            }
            Button("Hủy", role: .cancel) {}
        }
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .github:
                CommunityPluginGitHubInstallSheet()
            }
        }
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: [.zip],
            allowsMultipleSelection: false
        ) { result in
            guard case let .success(urls) = result, let url = urls.first else {
                if case let .failure(error) = result {
                    model.reportISHPluginMarketplaceError(error)
                }
                return
            }
            Task {
                _ = await model.importISHMarketplacePluginArchive(from: url)
            }
        }
        .task {
            if model.ishPluginMarketplaceCatalog == nil, !isUITestingMarketplaceFixtureRequested {
                await model.refreshISHPluginMarketplace()
            }
        }
        .refreshable {
            await model.refreshISHPluginMarketplace(forceRefresh: true)
        }
    }

    private var isUITestingMarketplaceFixtureRequested: Bool {
#if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-present-plugin-market-for-ui-testing")
            || arguments.contains("-present-plugin-compilation-failure-for-ui-testing")
#else
        false
#endif
    }

    @ViewBuilder
    private var catalogContent: some View {
        if model.ishPluginMarketplaceCatalog == nil {
            if !model.isISHPluginMarketplaceWorking,
               model.ishPluginMarketplaceFailure == nil {
                CommunityPluginEmptyRow(
                    title: "Chưa tải danh mục plugin",
                    detail: "Có thể đọc lại danh mục cộng đồng, hoặc cài từ GitHub và ZIP cục bộ.",
                    systemImage: "shippingbox"
                ) {
                    Button {
                        Task { await model.refreshISHPluginMarketplace(forceRefresh: true) }
                    } label: {
                        Label("Tải lại", systemImage: "arrow.clockwise")
                    }
                }
            }
        } else if filteredCatalogItems.isEmpty {
            CommunityPluginEmptyRow(
                title: query.isEmpty ? "Danh mục trống plugin" : "Không có plugin phù hợp",
                detail: query.isEmpty ? "Làm mới danh mục sau, hoặc dùng nút góc trên bên phải để cài từ GitHub, ZIP." : "Thử tên, danh mục hoặc từ khóa kho khác.",
                systemImage: query.isEmpty ? "shippingbox" : "magnifyingglass"
            )
        } else {
            Section {
                ForEach(filteredCatalogItems) { item in
                    NavigationLink {
                        CommunityPluginCatalogDetailView(itemID: item.id)
                    } label: {
                        CommunityPluginCatalogRow(item: item)
                    }
                    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 12))
                }
            } header: {
                HStack {
                    Text("Danh mục cộng đồng")
                    Spacer()
                    if let catalog = model.ishPluginMarketplaceCatalog, catalog.stale {
                        Label("Bộ nhớ đệm", systemImage: "clock")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(filteredCatalogItems.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var installedContent: some View {
        if filteredInstalledPlugins.isEmpty {
            CommunityPluginEmptyRow(
                title: query.isEmpty ? "Chưa có plugin cộng đồng nào" : "Không có plugin phù hợp",
                detail: query.isEmpty
                    ? "Sau khi cài từ chợ, GitHub hoặc ZIP sẽ hiển thị tại đây."
                    : "Thử tên plugin, phiên bản hoặc từ khóa nguồn khác.",
                systemImage: query.isEmpty ? "shippingbox" : "magnifyingglass"
            )
        } else {
            Section {
                ForEach(filteredInstalledPlugins) { plugin in
                    NavigationLink {
                        CommunityInstalledPluginDetailView(pluginID: plugin.id)
                    } label: {
                        CommunityInstalledPluginRow(plugin: plugin)
                    }
                    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 12))
                }
            } header: {
                Label("Đã cài đặt", systemImage: "shippingbox.fill")
            }
        }
    }

    private var filteredCatalogItems: [ISHMarketplaceCatalogItem] {
        let items = model.ishPluginMarketplaceCatalog?.items ?? []
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return items }
        return items.filter { item in
            [
                item.name,
                item.description,
                item.category,
                item.repositoryKey
            ].joined(separator: " ").lowercased().contains(normalized)
        }
    }

    private var filteredInstalledPlugins: [ISHMarketplacePlugin] {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return model.ishMarketplacePlugins }
        return model.ishMarketplacePlugins.filter { plugin in
            [
                plugin.id,
                plugin.name,
                plugin.version,
                plugin.description ?? "",
                plugin.source.location,
                plugin.state.rawValue
            ].joined(separator: " ").lowercased().contains(normalized)
        }
    }
}

private struct CommunityPluginMarketplaceStateSections: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let operation = model.ishPluginMarketplaceOperation {
            HStack(alignment: .top, spacing: 11) {
                HarnessIconTile(systemImage: "arrow.triangle.2.circlepath", tint: .accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(operation.title(hostState: model.ishPluginHostState))
                        .font(.subheadline.weight(.semibold))
                    Text(operation.detail(hostState: model.ishPluginHostState))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 6)
            .harnessCardListRow()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("community-plugin-market-status")
        }

        if let failure = model.ishPluginMarketplaceFailure {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 11) {
                    HarnessIconTile(systemImage: "exclamationmark.triangle.fill", tint: .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Thao tác thất bại")
                            .font(.subheadline.weight(.semibold))
                        Text(failure.message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 10) {
                    if failure.canRetry {
                        Button {
                            Task { await model.retryISHPluginMarketplaceOperation() }
                        } label: {
                            Label("Thử lại", systemImage: "arrow.clockwise")
                        }
                        .accessibilityIdentifier("community-plugin-market-retry")
                        .frame(minHeight: 44)
                    }
                    Button {
                        model.clearISHPluginMarketplaceFailure()
                    } label: {
                        Label("Đóng", systemImage: "xmark")
                    }
                    .frame(minHeight: 44)
                }
                .font(.subheadline)
                .buttonStyle(.borderless)
            }
            .padding(.vertical, 6)
            .harnessCardListRow()
            .accessibilityIdentifier("community-plugin-market-error")
        }
    }
}

private struct CommunityPluginCompilationTraceSection: View {
    let trace: NativePluginCompilationTrace
    @State private var isExpanded = true
    @State private var areLogsExpanded = false

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(trace.steps) { step in
                        CommunityPluginCompilationStepRow(step: step)
                    }
                }

                if !trace.logs.isEmpty {
                    DisclosureGroup(isExpanded: $areLogsExpanded) {
                        LazyVStack(alignment: .leading, spacing: 7) {
                            ForEach(trace.logs) { entry in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(entry.timestamp.formatted(
                                        .dateTime.hour().minute().second()
                                            .locale(Locale(identifier: "zh_CN"))
                                    ))
                                        .foregroundStyle(.tertiary)
                                    Text(entry.stage.title)
                                        .foregroundStyle(entry.state.tint)
                                    Text(entry.message)
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .font(.caption2.monospaced())
                                .textSelection(.enabled)
                            }
                        }
                        .padding(.top, 6)
                        .accessibilityIdentifier("community-plugin-compilation-logs")
                    } label: {
                        HStack {
                            Text("Nhật ký chi tiết")
                        }
                        .accessibilityIdentifier("community-plugin-compilation-logs-toggle")
                    }
                    .font(.caption)
                    .padding(.top, 8)
                }

                if let diagnostic = trace.diagnostic {
                    VStack(alignment: .leading, spacing: 5) {
                        HarnessStatusPill(
                            title: diagnostic.retryable ? "Có thể thử lại" : "Cần xử lý",
                            systemImage: diagnostic.retryable ? "arrow.triangle.2.circlepath" : "hand.raised.fill",
                            tint: diagnostic.retryable ? .orange : .red
                        )
                        Text("Chẩn đoán có cấu trúc · \(diagnostic.code)")
                            .font(.caption.weight(.semibold))
                        Text(diagnostic.message)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(diagnostic.suggestedAction)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 10)
                    .accessibilityIdentifier("community-plugin-compilation-diagnostic")
                }
            } label: {
                HStack(spacing: 10) {
                    HarnessIconTile(
                        systemImage: hasFailure
                            ? "xmark.octagon.fill"
                            : trace.isFinished ? "checklist.checked" : "hammer.fill",
                        tint: hasFailure ? .red : trace.isFinished ? .green : .accentColor
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(trace.isFinished ? "Kết quả biên dịch gần nhất" : "Agent trên điện thoại đang biên dịch")
                            .font(.subheadline.weight(.semibold))
                        Text(trace.outcome ?? currentSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    HarnessStatusPill(
                        title: hasFailure ? "Thất bại" : trace.isFinished ? "Đã kết thúc" : "Đang tiến hành",
                        systemImage: hasFailure ? "xmark" : trace.isFinished ? "checkmark" : "ellipsis",
                        tint: hasFailure ? .red : trace.isFinished ? .green : .accentColor
                    )
                }
                .accessibilityIdentifier("community-plugin-compilation-summary")
            }
        } header: {
            Text("Biên dịch gốc bằng Agent")
        } footer: {
            Label {
                Text(trace.source)
            } icon: {
                Image(systemName: "shippingbox")
            }
                .fontDesign(.monospaced)
                .textSelection(.enabled)
                .accessibilityIdentifier("community-plugin-compilation-source")
        }
        .onChange(of: trace.id) { _ in
            isExpanded = true
            areLogsExpanded = false
        }
    }

    private var currentSummary: String {
        trace.steps.last(where: { $0.state == .running })?.detail
            ?? trace.steps.last(where: { $0.state == .failed })?.detail
            ?? "Chờ bắt đầu"
    }

    private var hasFailure: Bool {
        trace.steps.contains { $0.state == .failed }
    }
}

private struct CommunityPluginCompilationStepRow: View {
    let step: NativePluginCompilationStep

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if step.state == .running {
                    HarnessIconTile(systemImage: "ellipsis", tint: .accentColor, size: 28)
                } else {
                    HarnessIconTile(systemImage: step.state.iconName, tint: step.state.tint, size: 28)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(step.stage.title)
                    .font(.subheadline.weight(.medium))
                Text(step.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HarnessStatusPill(
                title: step.state.title,
                systemImage: step.state.iconName,
                tint: step.state.tint
            )
        }
        .padding(.vertical, 7)
    }
}

private extension NativePluginCompilationStageState {
    var iconName: String {
        switch self {
        case .pending: "clock"
        case .running: "circle.dotted"
        case .succeeded: "checkmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .skipped: "minus.circle"
        }
    }

    var tint: Color {
        switch self {
        case .pending, .skipped: .secondary
        case .running: .accentColor
        case .succeeded: .green
        case .failed: .red
        }
    }

    var title: String {
        switch self {
        case .pending: "Đang chờ"
        case .running: "Đang tiến hành"
        case .succeeded: "Hoàn thành"
        case .failed: "Thất bại"
        case .skipped: "Bỏ qua"
        }
    }
}

/// A compact, Minis-style summary sits above the catalog so the page remains
/// useful while the Host is starting or the remote catalog is unavailable.
private struct CommunityPluginMarketHeader: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Section {
            HStack(spacing: 12) {
                HarnessIconTile(
                    systemImage: "puzzlepiece.extension.fill",
                    tint: .accentColor,
                    size: 36
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text("Ưu tiên gốc (native)")
                        .font(.headline)
                    Text("Danh mục \(catalogCount) · Đã native \(model.nativeInstalledMarketplaceCount) · iSH \(model.ishFallbackMarketplaceCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)
                hostStatus
            }
        } footer: {
            Text("Cài đặt sẽ thử biên dịch native trước, không tương thích mới chuyển sang iSH trên điện thoại.")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("community-plugin-market-summary")
    }

    private var catalogCount: String {
        model.ishPluginMarketplaceCatalog.map { "\($0.items.count)" } ?? "-"
    }

    private var hostStatus: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Image(systemName: model.ishPluginHostState.iconName)
                .foregroundStyle(model.ishPluginHostState.tint)
            Text(model.ishPluginHostState.title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(minWidth: 54)
    }

}

private struct CommunityPluginEmptyRow<Actions: View>: View {
    let title: String
    let detail: String
    let systemImage: String
    let actions: Actions

    init(
        title: String,
        detail: String,
        systemImage: String,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.actions = actions()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(Color.secondary.opacity(0.1), in: Circle())

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                actions
                    .font(.subheadline)
                    .buttonStyle(.borderless)
                    .padding(.top, 2)
            }
        }
        .padding(.vertical, 10)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .listRowSeparator(.hidden)
    }
}

private extension CommunityPluginEmptyRow where Actions == EmptyView {
    init(title: String, detail: String, systemImage: String) {
        self.init(title: title, detail: detail, systemImage: systemImage) {
            EmptyView()
        }
    }
}

private extension ISHPluginMarketplaceOperation {
    func title(hostState: ISHPluginHostRuntimeState) -> String {
        switch self {
        case .preparingHost:
            switch hostState {
            case .installing: "Đang cài Host plugin iSH"
            case .starting: "Đang khởi động Host plugin iSH"
            case .running: "Đang kiểm tra Host plugin iSH"
            case .stopped, .failed: "Đang chuẩn bị Host plugin iSH"
            }
        case .loadingCatalog: "Đang đọc danh mục plugin cộng đồng"
        case .preparingNativePlugin: "Đang tải và phân tích mã nguồn plugin"
        case .installingPlugin: "Đang tải và cài plugin"
        case .updatingPlugin: "Đang tải và cập nhật plugin"
        case .compilingNativePlugin: "Agent trên điện thoại đang biên dịch plugin native"
        case .enablingPlugin: "Đang bật plugin"
        case .disablingPlugin: "Đang tắt plugin"
        case .uninstallingPlugin: "Đang gỡ plugin"
        case .clearingCache: "Đang dọn bộ nhớ đệm plugin"
        }
    }

    func detail(hostState: ISHPluginHostRuntimeState) -> String {
        switch self {
        case .preparingHost:
            switch hostState {
            case .installing:
                "Lần đầu cài Node và phụ thuộc Cordis thường mất 40–60 giây, hãy giữ App ở tiền cảnh."
            case .starting:
                "Phụ thuộc đã sẵn sàng, đang khởi động Host cục bộ trên điện thoại."
            case .running:
                "Đang xác nhận phiên bản Host và các plugin đã cài."
            case .stopped, .failed:
                "Đang kiểm tra môi trường iSH và phụ thuộc Host trên điện thoại."
            }
        case .loadingCatalog:
            "Mạng khách iSH mặc định bật; việc đọc danh mục vẫn hoàn toàn thực hiện trên điện thoại, cũng có thể chủ động tắt tại trang lệnh."
        case .preparingNativePlugin:
            "Trước tiên chuẩn bị ảnh chụp mã nguồn bị giới hạn trên điện thoại, ưu tiên thử biên dịch thành công cụ native chạy được bởi engine tích hợp đã ký."
        case .installingPlugin, .updatingPlugin:
            "Chuyển đổi native chưa đạt yêu cầu, đang quay lui về iSH; kiểm tra và cài phụ thuộc vẫn hoàn toàn thực hiện trên điện thoại."
        case .compilingNativePlugin:
            "Mã nguồn đã được bàn giao từ môi trường cách ly cho Agent trên điện thoại; kết quả tạo ra sẽ do Swift kiểm tra và đăng ký, không tải mã nhị phân mới."
        case .enablingPlugin, .disablingPlugin:
            "Đang đồng bộ trạng thái đóng góp Host và công cụ native."
        case .uninstallingPlugin:
            "Đang gỡ plugin, phụ thuộc và các đóng góp runtime."
        case .clearingCache:
            "Chỉ dọn bộ nhớ đệm tải plugin, không xóa tệp trong không gian làm việc."
        }
    }
}

private struct CommunityPluginCatalogRow: View {
    let item: ISHMarketplaceCatalogItem

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            HarnessIconTile(systemImage: item.compatibility.iconName, tint: item.compatibility.tint)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)

                if !item.description.isEmpty {
                    Text(item.description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(item.category)
                    Text("·")
                        .accessibilityHidden(true)
                    Label(
                        // Desktop parity (D-010): entries without an explicit
                        // strategy install into the local host runtime by
                        // default; only entries tagged native-first show the
                        // native manifest compile.
                        item.nativeInstallStrategy?.title
                            ?? ISHMarketplaceInstallPreference.hostLoad.label,
                        systemImage: item.nativeInstallStrategy?.iconName
                            ?? "shippingbox"
                    )
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 8)
            if item.installed {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityLabel("Đã cài đặt")
            }
        }
        .contentShape(Rectangle())
    }
}

private struct CommunityInstalledPluginRow: View {
    let plugin: ISHMarketplacePlugin

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            HarnessIconTile(systemImage: plugin.state.iconName, tint: plugin.state.tint)

            VStack(alignment: .leading, spacing: 3) {
                Text(plugin.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)

                if let description = plugin.description, !description.isEmpty {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(plugin.state.title)
                    Text("·")
                        .accessibilityHidden(true)
                    Text(
                        plugin.id.hasPrefix(NativeAgentCompiledPlugin.idPrefix)
                            ? "Native"
                            : "Quay lui iSH"
                    )
                    Text("·")
                        .accessibilityHidden(true)
                    Text("v\(plugin.version)")
                    Text("·")
                        .accessibilityHidden(true)
                    Text("\(plugin.entryCount) điểm vào")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
    }
}

private struct CommunityPluginCatalogDetailView: View {
    @EnvironmentObject private var model: AppModel
    let itemID: String
    @State private var isConfirmationPresented = false

    var body: some View {
        Group {
            if let item {
                List {
                    CommunityPluginMarketplaceStateSections()

                    Section {
                        LabeledContent("Danh mục", value: item.category)
                        LabeledContent("Khả năng tương thích", value: item.compatibility.title)
                        if let installedVersion = item.installedVersion {
                            LabeledContent("Đã cài đặt", value: installedVersion)
                        }
                        LabeledContent(
                            "Đường dẫn cài đặt",
                            value: (item.nativeInstallStrategy ?? .nativeFirst).title
                        )
                    } header: {
                        Label("Plugin", systemImage: "puzzlepiece.extension")
                    }

                    if !item.description.isEmpty {
                        Section {
                            Text(item.description)
                                .textSelection(.enabled)
                        } header: {
                            Label("Mô tả", systemImage: "text.alignleft")
                        }
                    }

                    Section {
                        Text(item.repositoryURL)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                    } header: {
                        Label("Nguồn", systemImage: "link")
                    }

                    if let reason = item.unsupportedReason {
                        Section {
                            Label(reason, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(item.compatibility == .unsupported ? .orange : .secondary)
                        } header: {
                            Label("Tương thích điện thoại", systemImage: "iphone.gen3")
                        }
                    }

                    Section {
                        Button {
                            isConfirmationPresented = true
                        } label: {
                            Label(
                                item.installed ? "Cài lại" : "Cài đặt ưu tiên native",
                                systemImage: "arrow.down.app"
                            )
                        }
                        .disabled(
                            model.isISHPluginMarketplaceWorking
                        )
                    } footer: {
                        Text("Cài đặt sẽ phân tích mã nguồn trên điện thoại và thử đăng ký công cụ native đã ký trước; chỉ chạy trong iSH khi không phù hợp.")
                    }
                }
                .communityPluginListChrome()
                .confirmationDialog(
                    item.installed ? "Cài lại plugin?" : "Cài plugin cộng đồng?",
                    isPresented: $isConfirmationPresented,
                    titleVisibility: .visible
                ) {
                    Button(item.installed ? "Cập nhật và giữ trạng thái bật/tắt" : "Cài đặt") {
                        Task {
                            _ = await model.installISHMarketplacePlugin(
                                source: ISHMarketplacePluginSource(
                                    kind: .market,
                                    location: item.repositoryURL
                                ),
                                replace: item.installed,
                                preference: item.nativeInstallStrategy == .nativeFirst
                                    ? .nativeCompile
                                    : .hostLoad
                            )
                        }
                    }
                } message: {
                    Text("Desktop parity (D-010): plugin mặc định nạp vào runtime cục bộ; mục đánh dấu ưu tiên native sẽ biên dịch thành công cụ native. Plugin không nhận khóa mô hình.")
                }
            } else {
                HarnessContentUnavailableView("Plugin không khả dụng", systemImage: "shippingbox")
            }
        }
        .navigationTitle(item?.name ?? "Plugin")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var item: ISHMarketplaceCatalogItem? {
        model.ishPluginMarketplaceCatalog?.items.first { $0.id == itemID }
    }
}

private enum CommunityInstalledPluginAction: String {
    case enable
    case reinstall
    case uninstall
}

private struct CommunityInstalledPluginDetailView: View {
    @EnvironmentObject private var model: AppModel
    let pluginID: String
    @State private var pendingAction: CommunityInstalledPluginAction?

    var body: some View {
        Group {
            if let plugin {
                List {
                    CommunityPluginMarketplaceStateSections()

                    Section {
                        LabeledContent("Trạng thái", value: plugin.state.title)
                        LabeledContent("Phiên bản", value: plugin.version)
                        LabeledContent("Số điểm vào", value: "\(plugin.entryCount)")
                        Toggle(
                            "Bật plugin",
                            isOn: Binding(
                                get: { plugin.enabled },
                                set: { enabled in
                                    if enabled {
                                        pendingAction = .enable
                                    } else {
                                        Task {
                                            await model.setISHMarketplacePluginEnabled(
                                                id: pluginID,
                                                enabled: false
                                            )
                                        }
                                    }
                                }
                            )
                        )
                        .disabled(model.isISHPluginMarketplaceWorking)
                    } header: {
                        Label("Trạng thái chạy", systemImage: "power")
                    }

                    if let nativeClient {
                        Section {
                            NavigationLink {
                                NativeClientContributionsView(pluginID: pluginID)
                            } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Client native")
                                        Text(
                                            "\(nativeClient.contributions.inspectors.count) inspectors · "
                                                + "\(nativeClient.contributions.settings.count) settings · "
                                                + "\(nativeClient.contributions.commands.count) commands"
                                        )
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    }
                                } icon: {
                                    Image(systemName: "puzzlepiece.extension")
                                }
                            }
                            .accessibilityIdentifier("native-client-open-\(pluginID)")
                        } header: {
                            Label("Phần mở rộng native", systemImage: "puzzlepiece.extension")
                        }
                    }

                    if nativeAgentPlugin?.settings != nil {
                        Section {
                            NavigationLink {
                                NativeAgentPluginSettingsView(pluginID: pluginID)
                            } label: {
                                Label("Cài đặt plugin", systemImage: "slider.horizontal.3")
                            }
                            .accessibilityIdentifier("native-agent-settings-\(pluginID)")
                        } header: {
                            Label("Plugin native", systemImage: "swift")
                        }
                    }

                    if !nativeClientFailures.isEmpty {
                        Section {
                            ForEach(nativeClientFailures) { failure in
                                Text(failure.message)
                                    .font(.footnote.monospaced())
                                    .foregroundStyle(.red)
                                    .textSelection(.enabled)
                            }
                        } header: {
                            Label("Tải phần mở rộng native thất bại", systemImage: "exclamationmark.triangle")
                        }
                    }

                    if let description = plugin.description, !description.isEmpty {
                        Section {
                            Text(description)
                                .textSelection(.enabled)
                        } header: {
                            Label("Mô tả", systemImage: "text.alignleft")
                        }
                    }

                    if let notes = nativeAgentPlugin?.compatibilityNotes,
                       !notes.isEmpty {
                        Section {
                            ForEach(notes, id: \.self) { note in
                                Label(note, systemImage: "info.circle")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        } header: {
                            Label("Ghi chú tương thích", systemImage: "info.circle")
                        }
                    }

                    Section {
                        LabeledContent("Loại", value: plugin.source.kind.title)
                        Text(plugin.source.location)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                        if let license = plugin.license {
                            LabeledContent("Giấy phép", value: license)
                        }
                    } header: {
                        Label("Nguồn", systemImage: "link")
                    }

                    if let error = plugin.lastError {
                        Section {
                            Text(error)
                                .font(.footnote.monospaced())
                                .foregroundStyle(.red)
                                .textSelection(.enabled)
                        } header: {
                            Label("Tải thất bại", systemImage: "exclamationmark.triangle")
                        }
                    }

                    Section {
                        if plugin.source.kind != .localZip {
                            Button {
                                pendingAction = .reinstall
                            } label: {
                                Label("Tải lại và cập nhật", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .disabled(model.isISHPluginMarketplaceWorking)
                        }
                        Button(role: .destructive) {
                            pendingAction = .uninstall
                        } label: {
                            Label("Gỡ plugin", systemImage: "trash")
                        }
                        .disabled(model.isISHPluginMarketplaceWorking)
                    } header: {
                        Label("Quản lý", systemImage: "slider.horizontal.3")
                    }
                }
                .communityPluginListChrome()
                .confirmationDialog(
                    "Xác nhận thao tác plugin",
                    isPresented: Binding(
                        get: { pendingAction != nil },
                        set: { presented in
                            if !presented { pendingAction = nil }
                        }
                    ),
                    titleVisibility: .visible,
                    presenting: pendingAction
                ) { action in
                    switch action {
                    case .enable:
                        Button("Bật mã bên thứ ba") {
                            Task {
                                await model.setISHMarketplacePluginEnabled(
                                    id: pluginID,
                                    enabled: true
                                )
                            }
                        }
                    case .reinstall:
                        Button("Cập nhật và giữ trạng thái bật/tắt") {
                            Task {
                                _ = await model.installISHMarketplacePlugin(
                                    source: ISHMarketplacePluginSource(
                                        kind: plugin.source.kind,
                                        location: plugin.source.location
                                    ),
                                    replace: true
                                )
                            }
                        }
                    case .uninstall:
                        Button("Gỡ", role: .destructive) {
                            Task { await model.uninstallISHMarketplacePlugin(id: pluginID) }
                        }
                    }
                } message: { action in
                    switch action {
                    case .enable:
                        Text(
                            nativeAgentPlugin == nil
                                ? "Plugin sẽ thực thi trong Host iSH trên máy này và có thể truy cập không gian làm việc riêng của App."
                                : "Plugin sẽ do runtime Swift đã ký của App nạp, chỉ nhận các năng lực điện thoại được khai báo trong manifest và đã qua kiểm tra."
                        )
                    case .reinstall:
                        Text("Nếu nạp phiên bản mới thất bại sẽ quay lại phiên bản đã cài hiện tại.")
                    case .uninstall:
                        Text("Gỡ sẽ xóa plugin này và các phụ thuộc nó cài trong iSH.")
                    }
                }
            } else {
                HarnessContentUnavailableView("Đã gỡ plugin", systemImage: "shippingbox")
            }
        }
        .navigationTitle(plugin?.name ?? pluginID)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var plugin: ISHMarketplacePlugin? {
        model.ishMarketplacePlugins.first { $0.id == pluginID }
    }

    private var nativeClient: ISHNativeClientPlugin? {
        model.ishNativeClientPlugins.first { $0.pluginId == pluginID }
    }

    private var nativeAgentPlugin: NativeAgentCompiledPlugin? {
        model.nativeAgentPlugins.first { $0.id == pluginID }
    }

    private var nativeClientFailures: [ISHNativeClientSynchronizationFailure] {
        model.ishNativeClientFailures.filter { $0.pluginID == pluginID }
    }
}

private struct CommunityPluginGitHubInstallSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var location = ""
    @State private var replaceExisting = false

    var body: some View {
        NavigationStack {
            List {
                CommunityPluginMarketplaceStateSections()

                Section {
                    TextField("https://github.com/owner/repository", text: $location)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Toggle("Ghi đè plugin trùng tên", isOn: $replaceExisting)
                } header: {
                    Label("GitHub", systemImage: "link")
                } footer: {
                    Text("Trước tiên phân tích mã nguồn trên điện thoại và thử cài native; không tương thích mới chuyển sang iSH. Plugin không nhận API Key mô hình.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Kho cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cài đặt") {
                        Task {
                            let installed = await model.installISHMarketplacePlugin(
                                source: ISHMarketplacePluginSource(
                                    kind: .github,
                                    location: normalizedLocation
                                ),
                                replace: replaceExisting
                            )
                            if installed { dismiss() }
                        }
                    }
                    .disabled(
                        model.isISHPluginMarketplaceWorking
                            || normalizedLocation.isEmpty
                    )
                }
            }
            .interactiveDismissDisabled(model.isISHPluginMarketplaceWorking)
        }
        .presentationDetents([.height(340), .medium])
    }

    private var normalizedLocation: String {
        location.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension View {
    func communityPluginListChrome() -> some View {
        listStyle(.insetGrouped)
            .environment(\.defaultMinListRowHeight, 52)
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemGroupedBackground))
    }
}

private extension ISHMarketplaceCompatibility {
    var title: String {
        switch self {
        case .supported: "Tương thích Host"
        case .review: "Cần kiểm tra khi cài"
        case .unsupported: "Chỉ client desktop"
        }
    }

    var iconName: String {
        switch self {
        case .supported: "checkmark.shield.fill"
        case .review: "shield.lefthalf.filled"
        case .unsupported: "desktopcomputer.trianglebadge.exclamationmark"
        }
    }

    var tint: Color {
        switch self {
        case .supported: .green
        case .review: .orange
        case .unsupported: .secondary
        }
    }
}

private extension ISHMarketplacePluginState {
    var title: String {
        switch self {
        case .enabled: "Đang chạy"
        case .disabled: "Đã tắt"
        case .failed: "Tải thất bại"
        }
    }

    var iconName: String {
        switch self {
        case .enabled: "checkmark.circle.fill"
        case .disabled: "pause.circle"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .enabled: .green
        case .disabled: .secondary
        case .failed: .red
        }
    }
}

private extension ISHMarketplacePluginSourceKind {
    var title: String {
        switch self {
        case .market: "Chợ cộng đồng"
        case .github: "GitHub"
        case .localZip: "ZIP cục bộ"
        }
    }
}

private extension ISHPluginHostRuntimeState {
    var title: String {
        switch self {
        case .installing: "Đang cài"
        case .starting: "Đang khởi động"
        case .running(_, _): "Đang chạy"
        case .stopped: "Chưa khởi động"
        case .failed(_): "Bất thường"
        }
    }

    var iconName: String {
        switch self {
        case .installing, .starting: "hourglass"
        case .running(_, _): "checkmark.circle.fill"
        case .stopped: "pause.circle"
        case .failed(_): "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .installing, .starting: .orange
        case .running(_, _): .green
        case .stopped: .secondary
        case .failed(_): .red
        }
    }
}
