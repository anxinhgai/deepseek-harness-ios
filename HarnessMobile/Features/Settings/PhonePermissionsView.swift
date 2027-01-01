import SwiftUI
import UIKit

struct PhonePermissionsView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var snapshots = DevicePermissionCapability.allCases.map {
        DevicePermissionSnapshot(capability: $0, status: .notDetermined)
    }
    @State private var isRefreshing = false
    // Che do "AI tu kich hoat": khi bat, cong cu cua AI duoc phep tu dong xin
    // quyen he thong tuong ung (iOS van hien prompt xac nhan).
    @State private var aiAutoGrant: Set<String> = Set(DevicePermissionPolicy.allAIAutoGrant().compactMap { $1 ? $0.key : nil })

    private let center: DevicePermissionCenter

    init(center: DevicePermissionCenter = .system) {
        self.center = center
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { aiAutoGrant.count == DevicePermissionCapability.allCases.count },
                    set: { all in
                        for capability in DevicePermissionCapability.allCases {
                            DevicePermissionPolicy.setAIAutoRequest(capability, all)
                        }
                        aiAutoGrant = all ? Set(DevicePermissionCapability.allCases.map(\.rawValue)) : []
                    }
                )) {
                    Label("Cho phép AI tự kích hoạt mọi quyền", systemImage: "bolt.shield")
                }
            } footer: {
                Text("Khi bật theo từng quyền, công cụ của AI được phép tự động xin quyền hệ thống tương ứng (iOS vẫn hỏi bạn xác nhận). Tắt để AI phải xin phê duyệt thủ công trong khung chat.")
            }

            permissionSection("Truy cập riêng tư", capabilities: [
                .camera, .microphone, .speech, .location, .motion,
                .contacts, .photos, .calendar, .reminders, .mediaLibrary,
            ])
            permissionSection("Kết nối hệ thống", capabilities: [
                .notifications, .bluetooth, .localNetwork,
            ])
            permissionSection("Năng lực bổ sung", capabilities: [
                .healthKit, .homeKit, .nfc,
            ])

            Section {
                Button {
                    openURL(URL(string: UIApplication.openSettingsURLString)!)
                } label: {
                    Label("Mở Cài đặt iOS", systemImage: "gear")
                }
            } footer: {
                Text("Trang này chỉ đọc trạng thái hiện tại. Quyền chỉ do iOS yêu cầu khi bạn chủ động dùng chức năng tương ứng hoặc phê duyệt lượt gọi công cụ liên quan.")
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(HarnessTheme.pageBackground)
        .navigationTitle("Quyền điện thoại")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await refresh()
        }
        .task {
            await refresh()
        }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            Task { await refresh() }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isRefreshing)
                .accessibilityLabel("Làm mới trạng thái quyền")
                .help("Làm mới trạng thái quyền")
            }
        }
    }

    @ViewBuilder
    private func permissionSection(
        _ title: String,
        capabilities: [DevicePermissionCapability]
    ) -> some View {
        Section {
            ForEach(capabilities) { capability in
                DevicePermissionRow(
                    capability: capability,
                    status: status(for: capability),
                    aiAutoRequest: Binding(
                        get: { aiAutoGrant.contains(capability.rawValue) },
                        set: { enabled in
                            DevicePermissionPolicy.setAIAutoRequest(capability, enabled)
                            if enabled { aiAutoGrant.insert(capability.rawValue) }
                            else { aiAutoGrant.remove(capability.rawValue) }
                        }
                    )
                )
            }
        } header: {
            Label(title, systemImage: sectionIcon(for: title))
        }
    }

    private func sectionIcon(for title: String) -> String {
        switch title {
        case "Truy cập riêng tư": return "hand.raised"
        case "Kết nối hệ thống": return "point.3.connected.trianglepath.dotted"
        default: return "sparkles"
        }
    }

    private func status(for capability: DevicePermissionCapability) -> DevicePermissionStatus {
        snapshots.first(where: { $0.capability == capability })?.status ?? .unavailable
    }

    private func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        snapshots = await center.refresh()
        isRefreshing = false
    }
}

private struct DevicePermissionRow: View {
    let capability: DevicePermissionCapability
    let status: DevicePermissionStatus
    let aiAutoRequest: Binding<Bool>
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            Text(capability.purpose(for: status))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 44)
                .padding(.top, HarnessTheme.Spacing.xSmall)
            Toggle(isOn: aiAutoRequest) {
                Label("AI tự xin quyền này", systemImage: "bolt")
                    .font(.caption)
            }
            .padding(.leading, 44)
            .accessibilityIdentifier("phone-permission-ai-auto-\(capability.rawValue)")
        } label: {
            HStack(spacing: 12) {
                HarnessIconTile(systemImage: capability.systemImage, tint: capability.tint)
                Text(capability.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HarnessStatusPill(
                    title: status.title,
                    systemImage: status.systemImage,
                    tint: status.tint
                )
            }
        }
        .padding(.vertical, HarnessTheme.Spacing.xSmall)
        .accessibilityIdentifier("phone-permission-\(capability.rawValue)")
    }
}

private extension DevicePermissionCapability {
    var title: String {
        switch self {
        case .camera: "Máy ảnh"
        case .microphone: "Micrô"
        case .speech: "Nhận dạng giọng nói"
        case .location: "Vị trí"
        case .motion: "Vận động & Thể dục"
        case .notifications: "Thông báo"
        case .bluetooth: "Bluetooth"
        case .localNetwork: "Mạng cục bộ"
        case .contacts: "Danh bạ"
        case .photos: "Ảnh"
        case .calendar: "Lịch"
        case .reminders: "Nhắc việc"
        case .mediaLibrary: "Thư viện đa phương tiện"
        case .healthKit: "HealthKit"
        case .homeKit: "HomeKit"
        case .nfc: "NFC"
        }
    }

    func purpose(for status: DevicePermissionStatus) -> String {
        switch self {
        case .camera: "Dùng để chụp ảnh và OCR trên máy."
        case .microphone: "Dùng cho nhập giọng nói trên điện thoại."
        case .speech: "Dùng để chuyển giọng nói thành văn bản."
        case .location: "Công cụ vị trí chỉ lấy vị trí hiện tại một lần."
        case .motion: "Đọc ước lượng hoạt động trong khoảng thời gian giới hạn."
        case .notifications: "Dùng cho nhắc cục bộ và thông báo hoàn thành tác vụ."
        case .bluetooth: "Dùng cho thao tác thiết bị BLE sau khi phê duyệt."
        case .localNetwork: "iOS không có truy vấn trạng thái chỉ đọc; thao tác LAN thật mới kích hoạt quy trình hệ thống."
        case .contacts: "Tìm danh bạ chỉ trả về tên, điện thoại và email giới hạn."
        case .photos: "Phân biệt quyền đọc/ghi ảnh, truy cập giới hạn và chỉ thêm."
        case .calendar: "Hỗ trợ chỉ ghi hoặc truy cập đầy đủ tùy theo yêu cầu thật của công cụ."
        case .reminders: "Hỗ trợ chỉ ghi hoặc truy cập đầy đủ tùy theo yêu cầu thật của công cụ."
        case .mediaLibrary: "Dùng để truy cập thư viện nhạc trên máy."
        case .healthKit:
            switch status {
            case .notIntegrated:
                "Chữ ký hiện tại không chứa năng lực HealthKit; hãy dùng bản dựng thiết bị bật entitlement này."
            case .unavailable:
                "Thiết bị này không hỗ trợ HealthKit."
            default:
                "Đã nối truy vấn typed Swift HealthKit; loại dữ liệu cụ thể vẫn do app Sức khỏe quản lý quyền."
            }
        case .homeKit: "Hiện chưa cấu hình năng lực HomeKit."
        case .nfc: "Không có quyền vĩnh viễn; mỗi lần quét dùng phiên hệ thống."
        }
    }

    var systemImage: String {
        switch self {
        case .camera: "camera"
        case .microphone: "mic"
        case .speech: "waveform"
        case .location: "location"
        case .motion: "figure.walk.motion"
        case .notifications: "bell"
        case .bluetooth: "bluetooth"
        case .localNetwork: "network"
        case .contacts: "person.crop.circle"
        case .photos: "photo.on.rectangle"
        case .calendar: "calendar"
        case .reminders: "checklist"
        case .mediaLibrary: "music.note.list"
        case .healthKit: "heart"
        case .homeKit: "house"
        case .nfc: "wave.3.right"
        }
    }

    var tint: Color {
        switch self {
        case .camera, .photos: .blue
        case .microphone, .speech, .mediaLibrary: .purple
        case .location, .motion: .green
        case .notifications, .calendar, .reminders: .orange
        case .bluetooth: .cyan
        case .localNetwork: .gray
        case .contacts: .indigo
        case .healthKit: .red
        case .homeKit: .teal
        case .nfc: .secondary
        }
    }
}

private extension DevicePermissionStatus {
    var title: String {
        switch self {
        case .notDetermined: "Chưa yêu cầu"
        case .authorized: "Đã cho phép"
        case .limited: "Truy cập giới hạn"
        case .writeOnly: "Chỉ thêm/ghi"
        case .denied: "Đã từ chối"
        case .restricted: "Bị hạn chế"
        case .unavailable: "Không khả dụng"
        case .notIntegrated: "Chưa nối"
        case .systemManaged: "Hệ thống quản lý"
        case .sessionOnly: "Quyền phiên"
        }
    }

    var systemImage: String {
        switch self {
        case .authorized: "checkmark.circle.fill"
        case .limited, .sessionOnly: "circle.lefthalf.filled"
        case .writeOnly: "arrow.up.circle"
        case .notDetermined: "questionmark.circle"
        case .denied: "xmark.circle.fill"
        case .restricted: "lock.circle"
        case .unavailable: "minus.circle"
        case .notIntegrated: "wrench.and.screwdriver"
        case .systemManaged: "gearshape.circle"
        }
    }

    var tint: Color {
        switch self {
        case .authorized: .green
        case .limited, .sessionOnly, .writeOnly, .systemManaged: .orange
        case .denied, .restricted: .red
        case .notDetermined, .unavailable, .notIntegrated: .secondary
        }
    }
}
