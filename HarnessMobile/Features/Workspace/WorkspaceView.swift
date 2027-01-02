import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @EnvironmentObject private var model: AppModel
    @State private var importMode: WorkspaceImportMode?
    @State private var reauthorizingMountID: UUID?
    @State private var mountPendingRemoval: WorkspaceStore.MountSnapshot?
    @State private var isRemovalConfirmationPresented = false
    @State private var isFileExporterPresented = false
    @State private var exportDocument: ConversationExportFileDocument?
    @State private var exportContentType: UTType = .data
    @State private var exportFilename = "workspace-file"

    private enum WorkspaceImportMode: String, Identifiable {
        case files
        case folder
        case reauthorizeFolder

        var id: String { rawValue }
    }

    var body: some View {
        List {
            WorkspaceMountsSection(
                mounts: model.workspaceMounts,
                onToggleWritable: toggleWritable,
                onReauthorize: reauthorize,
                onRemove: requestRemoval
            )

            Section {
                if model.workspaceFiles.isEmpty {
                    VStack(spacing: HarnessTheme.Spacing.medium) {
                        HarnessContentUnavailableView(
                            "Chưa có tệp nào",
                            systemImage: "folder.badge.plus",
                            description: Text("Nhập một tệp, hoặc gắn thư mục ngoài để bắt đầu dùng không gian làm việc.")
                        )

                        HStack(spacing: HarnessTheme.Spacing.small) {
                            Button("Nhập tệp", systemImage: "doc.badge.plus") {
                                importMode = .files
                            }
                            .buttonStyle(.bordered)

                            Button("Gắn thư mục", systemImage: "externaldrive.badge.plus") {
                                reauthorizingMountID = nil
                                importMode = .folder
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, HarnessTheme.Spacing.large)
                } else {
                    ForEach(model.workspaceFiles, id: \.path) { file in
                        WorkspaceFileRow(
                            file: file,
                            onExport: { export(file) },
                            onDelete: {
                                Task { await model.deleteWorkspaceFile(path: file.path) }
                            }
                        )
                    }
                }
            } header: { Label("Tệp", systemImage: "doc.text") }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Không gian làm việc")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Nhập tệp", systemImage: "doc.badge.plus") {
                        importMode = .files
                    }
                    Button("Gắn thư mục", systemImage: "externaldrive.badge.plus") {
                        reauthorizingMountID = nil
                        importMode = .folder
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Thêm vào không gian làm việc")
            }
        }
        .refreshable {
            await model.refreshWorkspace(forceMountRefresh: true)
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
        .sheet(item: $importMode) { mode in
            HarnessDocumentPicker(
                allowedContentTypes: mode == .files ? [.data] : [.folder],
                allowsMultipleSelection: mode == .files
            ) { urls in
                importMode = nil
                switch mode {
                case .files:
                    guard !urls.isEmpty else { return }
                    Task {
                        for url in urls {
                            await model.importDocument(url)
                        }
                        await model.refreshWorkspace(forceMountRefresh: false)
                    }
                case .folder:
                    guard let url = urls.first else { return }
                    Task { await model.mountWorkspaceFolder(url) }
                case .reauthorizeFolder:
                    guard let url = urls.first, let mountID = reauthorizingMountID else {
                        reauthorizingMountID = nil
                        return
                    }
                    reauthorizingMountID = nil
                    Task { await model.reauthorizeWorkspaceMount(id: mountID, url: url) }
                }
            } onCancel: {
                importMode = nil
                reauthorizingMountID = nil
            }
        }
        .confirmationDialog(
            "Gỡ thư mục này?",
            isPresented: $isRemovalConfirmationPresented,
            titleVisibility: .visible,
            presenting: mountPendingRemoval
        ) { mount in
            Button("Gỡ \(mount.name)", role: .destructive) {
                mountPendingRemoval = nil
                Task {
                    await model.removeWorkspaceMount(id: mount.id)
                }
            }
            Button("Hủy", role: .cancel) {
                mountPendingRemoval = nil
            }
        } message: { mount in
            Text("Thư mục gốc không bị xóa, chỉ gỡ khỏi /workspace/mounts/\(mount.name).")
        }
    }

    private func toggleWritable(_ mount: WorkspaceStore.MountSnapshot) {
        Task {
            await model.setWorkspaceMountWritable(
                id: mount.id,
                writable: !mount.access.allowsWriting
            )
        }
    }

    private func reauthorize(_ mount: WorkspaceStore.MountSnapshot) {
        reauthorizingMountID = mount.id
        importMode = .reauthorizeFolder
    }

    private func requestRemoval(_ mount: WorkspaceStore.MountSnapshot) {
        mountPendingRemoval = mount
        isRemovalConfirmationPresented = true
    }

    private func export(_ file: WorkspaceStore.FileEntry) {
        Task {
            do {
                let data = try await model.workspaceFileData(path: file.path)
                exportDocument = ConversationExportFileDocument(data: data)
                exportContentType = UTType(filenameExtension: URL(fileURLWithPath: file.path).pathExtension) ?? .data
                exportFilename = URL(fileURLWithPath: file.path).lastPathComponent
                isFileExporterPresented = true
            } catch {
                model.presentError(error)
            }
        }
    }
}

private struct WorkspaceMountsSection: View {
    let mounts: [WorkspaceStore.MountSnapshot]
    let onToggleWritable: (WorkspaceStore.MountSnapshot) -> Void
    let onReauthorize: (WorkspaceStore.MountSnapshot) -> Void
    let onRemove: (WorkspaceStore.MountSnapshot) -> Void

    var body: some View {
        Section {
            if mounts.isEmpty {
                Label("Chưa gắn thư mục ngoài", systemImage: "externaldrive")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(mounts) { mount in
                    WorkspaceMountRow(
                        mount: mount,
                        onToggleWritable: { onToggleWritable(mount) },
                        onReauthorize: { onReauthorize(mount) },
                        onRemove: { onRemove(mount) }
                    )
                }
            }
        } header: { Label("Thư mục gắn kết", systemImage: "externaldrive") }
    }
}

private struct WorkspaceMountRow: View {
    let mount: WorkspaceStore.MountSnapshot
    let onToggleWritable: () -> Void
    let onReauthorize: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HarnessIconTile(systemImage: statusIcon, tint: statusColor)

            VStack(alignment: .leading, spacing: 3) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Text(mount.name).lineLimit(1)
                        accessPill
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(mount.name)
                            .fixedSize(horizontal: false, vertical: true)
                        accessPill
                    }
                }
                Text(mount.guestPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(statusColor)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            Menu {
                Button(
                    mount.access.allowsWriting ? "Chuyển sang chỉ đọc" : "Cho phép ghi",
                    systemImage: mount.access.allowsWriting ? "lock" : "lock.open"
                ) {
                    onToggleWritable()
                }
                .disabled(!mount.sourceWritable && !mount.access.allowsWriting)

                Button("Cấp quyền lại", systemImage: "arrow.clockwise") {
                    onReauthorize()
                }

                Button("Gỡ", systemImage: "eject", role: .destructive) {
                    onRemove()
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Quản lý gắn kết \(mount.name)")
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: onRemove) {
                Label("Gỡ thư mục", systemImage: "trash")
            }
        }
    }

    private var statusIcon: String {
        switch mount.status {
        case .active:
            mount.effectiveWritable
                ? "externaldrive.fill.badge.checkmark"
                : "externaldrive.badge.checkmark"
        case .staleBookmark:
            "externaldrive.badge.exclamationmark"
        case .permissionDenied, .unavailable:
            "externaldrive.badge.xmark"
        }
    }

    private var statusColor: Color {
        switch mount.status {
        case .active: .green
        case .staleBookmark: .orange
        case .permissionDenied, .unavailable: .red
        }
    }

    private var statusText: String {
        switch mount.status {
        case .active:
            mount.sourceDisplayName
        case .staleBookmark:
            mount.failureMessage ?? "Quyền đã hết hạn"
        case .permissionDenied:
            mount.failureMessage ?? "Cần cấp quyền lại"
        case .unavailable:
            mount.failureMessage ?? "Thư mục hiện không khả dụng"
        }
    }

    private var accessPill: some View {
        HarnessStatusPill(
            title: mount.effectiveWritable ? "Đọc/ghi" : "Chỉ đọc",
            systemImage: mount.effectiveWritable ? "lock.open" : "lock",
            tint: mount.effectiveWritable ? .green : .secondary
        )
    }
}

private struct WorkspaceFileRow: View {
    let file: WorkspaceStore.FileEntry
    let onExport: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HarnessIconTile(
                systemImage: file.path.hasPrefix("mounts/") ? "doc.on.doc" : "doc.text",
                tint: .secondary
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(file.path)
                    .lineLimit(2)
                Text(
                    ByteCountFormatter.string(
                        fromByteCount: file.size,
                        countStyle: .file
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Menu {
                Button("Xuất tệp", systemImage: "square.and.arrow.up", action: onExport)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Xuất \(file.path)")
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if !file.path.hasPrefix("mounts/") {
                Button(role: .destructive, action: onDelete) {
                    Label("Xóa", systemImage: "trash")
                }
            }
        }
    }
}

/// UIDocumentPickerViewController dùng trực tiếp (thay .fileImporter của
/// SwiftUI): trên iOS 16, .fileImporter với UTType .item làm bảng chọn file
/// không hiện, hoặc hiện nhưng bấm "Mở" không đóng bảng / không phản hồi,
/// còn 2 .fileImporter trên cùng một view cũng hay trục trặc. Picker UIKit
/// với .data (tệp) / .folder (thư mục) ổn định hơn; asCopy trả bản sao tạm
/// trong tmp nên phía đọc không cần giữ security-scope.
struct HarnessDocumentPicker: UIViewControllerRepresentable {
    let allowedContentTypes: [UTType]
    let allowsMultipleSelection: Bool
    let onPick: ([URL]) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: allowedContentTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: ([URL]) -> Void
        private let onCancel: () -> Void

        init(onPick: @escaping ([URL]) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}

/// Workspace riêng của phiên đang mở: liệt kê tệp/thư mục AI tạo trong
/// phiên này, vuốt để xóa, bấm vào tệp để mở/chia sẻ ra ngoài máy.
struct SessionWorkspaceView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var shareItem: ShareItem?
    @State private var isImporterPresented = false
    @State private var folderPendingDeletion: String?

    var body: some View {
        Group {
            if model.sessionWorkspaceFiles.isEmpty {
                HarnessContentUnavailableView(
                    "Phiên này chưa có tệp nào",
                    systemImage: "folder.badge.plus",
                    description: Text("Tệp bạn gửi kèm trong phiên sẽ nằm ở thư mục uploads, file AI tạo được sao vào đây sau mỗi lượt chạy. Anh/chị cũng nhập thêm tệp từ nút + ở trên.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    if !folders.isEmpty {
                        Section("Thư mục") {
                            ForEach(folders, id: \.self) { folder in
                                folderRow(folder)
                            }
                        }
                    }
                    Section("Tệp") {
                        ForEach(model.sessionWorkspaceFiles, id: \.path) { file in
                            fileRow(file)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Workspace của phiên")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Xong") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isImporterPresented = true
                } label: {
                    Image(systemName: "doc.badge.plus")
                }
                .accessibilityLabel("Nhập tệp vào workspace của phiên")
            }
        }
        .task { await model.refreshSessionWorkspace() }
        .refreshable { await model.refreshSessionWorkspace() }
        .sheet(item: $shareItem) { item in
            ActivityShareSheet(url: item.url)
        }
        .sheet(isPresented: $isImporterPresented) {
            HarnessDocumentPicker(
                allowedContentTypes: [.data],
                allowsMultipleSelection: true
            ) { urls in
                isImporterPresented = false
                Task {
                    for url in urls {
                        await model.importDocumentToSession(url)
                    }
                }
            } onCancel: {
                isImporterPresented = false
            }
        }
        .confirmationDialog(
            "Xóa thư mục này?",
            isPresented: Binding(
                get: { folderPendingDeletion != nil },
                set: { presented in
                    if !presented { folderPendingDeletion = nil }
                }
            ),
            titleVisibility: .visible
        ) {
            if let folder = folderPendingDeletion {
                Button("Xóa “\(lastComponent(folder))”", role: .destructive) {
                    let target = folder
                    folderPendingDeletion = nil
                    Task { await model.deleteSessionWorkspaceEntry(relativePath: target) }
                }
            }
            Button("Hủy", role: .cancel) { folderPendingDeletion = nil }
        } message: {
            Text("Toàn bộ tệp trong thư mục này của phiên sẽ bị xóa khỏi máy.")
        }
    }

    private func folderRow(_ folder: String) -> some View {
        HStack(spacing: 10) {
            HarnessIconTile(systemImage: "folder.fill", tint: .orange, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(lastComponent(folder))
                Text(folder)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text("\(fileCount(in: folder)) tệp")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                folderPendingDeletion = folder
            } label: {
                Label("Xóa thư mục", systemImage: "trash")
            }
        }
        .accessibilityLabel("Thư mục \(folder), vuốt để xóa")
    }

    private func fileRow(_ file: WorkspaceStore.FileEntry) -> some View {
        Button {
            open(file)
        } label: {
            HStack(spacing: 10) {
                HarnessIconTile(systemImage: Self.fileIcon(for: file.path), tint: .secondary, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(lastComponent(file.path))
                        .lineLimit(1)
                    Text("\(relativePath(of: file.path)) · \(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                Task {
                    await model.deleteSessionWorkspaceEntry(
                        relativePath: relativePath(of: file.path)
                    )
                }
            } label: {
                Label("Xóa", systemImage: "trash")
            }
        }
        .accessibilityLabel("Tệp \(lastComponent(file.path)), chạm để mở, vuốt để xóa")
    }

    private func open(_ file: WorkspaceStore.FileEntry) {
        Task {
            do {
                let data = try await model.workspaceFileData(path: file.path)
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(
                        "harness-\(UUID().uuidString.lowercased())-\(lastComponent(file.path))"
                    )
                try data.write(to: tempURL, options: [.atomic])
                shareItem = ShareItem(url: tempURL)
            } catch {
                model.presentError(error)
            }
        }
    }

    private func relativePath(of path: String) -> String {
        let parts = path.split(separator: "/")
        if parts.count > 2, parts[0] == "Sessions", parts[1].hasPrefix("session-") {
            return parts.dropFirst(2).joined(separator: "/")
        }
        return path
    }

    private func lastComponent(_ path: String) -> String {
        (path as NSString).lastPathComponent
    }

    private var folders: [String] {
        var set = Set<String>()
        for file in model.sessionWorkspaceFiles {
            let rel = relativePath(of: file.path)
            var current = ""
            for dir in rel.split(separator: "/").dropLast() {
                current = current.isEmpty ? String(dir) : "\(current)/\(dir)"
                set.insert(current)
            }
        }
        return set.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func fileCount(in folder: String) -> Int {
        model.sessionWorkspaceFiles.filter {
            relativePath(of: $0.path).hasPrefix(folder + "/")
        }.count
    }

    private static func fileIcon(for path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "gif", "heic", "webp":
            return "photo"
        case "zip", "tar", "gz", "xz", "7z":
            return "archivebox"
        case "pdf":
            return "doc.richtext"
        case "swift", "m", "h", "c", "cpp", "py", "js", "ts", "json", "sh", "html", "css", "x":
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
