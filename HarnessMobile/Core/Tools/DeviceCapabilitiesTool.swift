import Foundation

/// A single, machine-readable description of a capability that the phone
/// can expose to the agent.  This deliberately includes capabilities which
/// are entitlement-gated or system-mediated: reporting them as unavailable is
/// more useful than making the model guess why an otherwise valid call fails.
struct DeviceCapabilityRecord: Sendable, Equatable {
    let id: String
    let title: String
    let status: String
    let tools: [String]
    let requiresSystemInteraction: Bool
    let entitlement: String?
    let notes: String
}

struct DeviceCapabilityInventory: Sendable, Equatable {
    let records: [DeviceCapabilityRecord]

    func filtered(to capabilityID: String?) -> [DeviceCapabilityRecord] {
        guard let capabilityID else { return records }
        return records.filter { $0.id == capabilityID }
    }
}

protocol DeviceCapabilityInventoryProviding: Sendable {
    func inventory() async -> DeviceCapabilityInventory
}

/// The catalog is intentionally data-only. Adding a new typed native provider
/// or Apple entitlement therefore has one obvious place to document its
/// user-visible boundary. Every listed tool is a signed Swift provider in this
/// build; unavailable capabilities stay explicit instead of using a bridge.
enum DeviceCapabilityCatalog {
    static let records: [DeviceCapabilityRecord] = [
        permission(
            "camera", "Máy ảnh", tools: ["camera_ocr"],
            interaction: true, notes: "Lần đầu dùng do iOS hiển thị cấp quyền máy ảnh; hình ảnh camera không âm thầm thu thập ở nền."
        ),
        permission(
            "microphone", "Micrô", tools: ["speech_transcribe"],
            interaction: true, notes: "Chỉ ghi âm trong lúc nhận dạng giọng nói giới hạn ở tiền cảnh, không nghe lén nền."
        ),
        permission(
            "speech", "Nhận dạng giọng nói", tools: ["speech_transcribe"],
            interaction: true, notes: "Dùng Apple Speech phiên âm tiền cảnh tối đa 60 giây, có thể yêu cầu nhận dạng trên thiết bị."
        ),
        permission(
            "location", "Vị trí", tools: ["location_current"],
            interaction: true, notes: "Cài đặt hiện tại chỉ xin vị trí khi đang dùng; không dùng để giữ sống hay vị trí giả."
        ),
        permission(
            "motion", "Vận động & Thể dục", tools: ["motion_activity"],
            interaction: true, notes: "Đọc ước lượng hoạt động trong cửa sổ thời gian giới hạn."
        ),
        permission(
            "notifications", "Thông báo", tools: ["notification_schedule"],
            interaction: true, notes: "Thông báo cục bộ do điện thoại lên lịch, không phụ thuộc máy chủ đẩy."
        ),
        permission(
            "bluetooth", "Bluetooth LE", tools: ["bluetooth_scan"],
            interaction: true, notes: "Hiện cung cấp quét BLE tiền cảnh tối đa 20 giây; kết nối và đọc/ghi đặc tính vẫn cần thêm provider typed theo giao thức thiết bị."
        ),
        permission(
            "contacts", "Danh bạ", tools: ["contacts_search"],
            interaction: true, notes: "Công cụ hiện tại chỉ đọc tên, điện thoại và email giới hạn."
        ),
        permission(
            "photos", "Thư viện ảnh", tools: ["photo_library_list"],
            interaction: true, notes: "Có thể truy vấn siêu dữ liệu ảnh/video giới hạn trong phạm vi hệ thống cấp; bộ chọn tệp đính kèm chat tiếp tục phụ trách nhập tường minh."
        ),
        permission(
            "calendar", "Lịch", tools: ["calendar_events"],
            interaction: true, notes: "iOS 17.4+ có thể phân biệt truy cập đầy đủ và chỉ ghi."
        ),
        permission(
            "reminders", "Nhắc việc", tools: ["reminders_list"],
            interaction: true, notes: "Ủy quyền Nhắc việc do EventKit quản lý."
        ),
        permission(
            "mediaLibrary", "Thư viện đa phương tiện", tools: ["media_library_search", "media_playback"],
            interaction: true, notes: "Truy cập thư viện nhạc trên máy, không có nghĩa đọc được dữ liệu riêng của dịch vụ bên thứ ba."
        ),
        permission(
            "healthKit", "HealthKit", tools: ["health_query"],
            interaction: true, entitlement: "com.apple.developer.healthkit",
            notes: "Chữ ký hiện tại chứa HealthKit; số bước, nhịp tim, HRV, cân nặng, giấc ngủ và luyện tập vẫn do từng loại dữ liệu cấp quyền riêng."
        ),
        permission(
            "homeKit", "HomeKit", status: "notIntegrated", tools: [],
            interaction: true, entitlement: "com.apple.developer.homekit",
            notes: "Cần entitlement HomeKit và ủy quyền truy cập gia đình."
        ),
        permission(
            "nfc", "NFC", status: "notIntegrated", tools: [],
            interaction: true, entitlement: "com.apple.developer.nfc.readersession.formats",
            notes: "Mỗi lần quét đều mở phiên hệ thống NFC nhìn thấy được, không ủy quyền im lặng vĩnh viễn được."
        ),
        staticRecord(
            "clipboard", "Bộ nhớ tạm", status: "session_only", tools: ["clipboard_read", "clipboard_write"],
            interaction: true, notes: "Đọc nội dung App khác ghi có thể kích hoạt nhắc quyền riêng tư dán của iOS."
        ),
        staticRecord(
            "biometric_auth", "Xác minh chủ thiết bị", status: "available", tools: ["secure_authenticate"],
            interaction: true, notes: "Giao diện Face ID/Touch ID/mật mã do hệ thống điều khiển; sinh trắc học không trả về cho mô hình."
        ),
        staticRecord(
            "device_status", "Trạng thái thiết bị", status: "available", tools: ["device_status", "device_time"],
            interaction: false, notes: "Pin, lưu trữ, trạng thái nhiệt và thời gian không cần quyền riêng tư."
        ),
        staticRecord(
            "vision", "Thị giác trên máy Vision", status: "available", tools: ["camera_ocr", "vision_analyze"],
            interaction: false, notes: "OCR, mã vạch, phân loại và phân tích hộp khuôn mặt thực thi trên điện thoại này."
        ),
        staticRecord(
            "natural_language", "Phân tích văn bản trên máy NaturalLanguage", status: "available", tools: ["natural_language_analyze"],
            interaction: false, notes: "Tách từ, nhận dạng ngôn ngữ, cảm xúc và phân tích thực thể không tải lên dịch vụ mô hình."
        ),
        staticRecord(
            "text_to_speech", "Đọc thành tiếng hệ thống", status: "available", tools: ["speech_synthesize"],
            interaction: false, notes: "Xuất qua AVSpeechSynthesizer trên máy, không cần quyền micrô."
        ),
        staticRecord(
            "maps", "Bản đồ & mã hóa địa lý", status: "available", tools: ["maps_search", "maps_route"],
            interaction: false, notes: "Truy vấn bản đồ vẫn chịu ảnh hưởng mạng MapKit và trạng thái định vị."
        ),
        staticRecord(
            "system_deep_links", "Cài đặt hệ thống & Deep Link App", status: "available", tools: ["system_open"],
            interaction: true, notes: "Có thể mở điện thoại, tin nhắn, email, web, cài đặt và scheme App đã đăng ký; iOS quyết định App đích có tồn tại hay không."
        ),
        staticRecord(
            "file_picker", "Bộ chọn tệp & ảnh", status: "available", tools: ["read", "camera_ocr"],
            interaction: true, notes: "Phạm vi an toàn của bộ chọn tệp/ảnh do người dùng cấp tại giao diện hệ thống."
        ),
        staticRecord(
            "local_network", "Mạng cục bộ", status: "system_managed", tools: ["web_fetch", "shell_execute"],
            interaction: true, notes: "Lần đầu truy cập thiết bị LAN có thể xuất hiện nhắc hệ thống Mạng cục bộ; App không tự phê duyệt im lặng được."
        ),
        staticRecord(
            "app_intents", "Siri, Phím tắt & Spotlight", status: "available", tools: ["AppIntents"],
            interaction: true, notes: "Do người dùng kích hoạt từ phím tắt hoặc cửa vào hệ thống, không cung cấp kênh lệnh nền tùy ý."
        ),
        staticRecord(
            "live_activity", "Hoạt động trực tiếp (Live Activity)", status: "available", tools: ["continued_processing"],
            interaction: true, notes: "ActivityKit chỉ hiển thị trạng thái tác vụ; iOS vẫn quyết định thời điểm thực thi nền."
        ),
        staticRecord(
            "background_location", "Định vị nền", status: "constrained", tools: [],
            interaction: true, notes: "Hiện không bật Vị trí Luôn luôn, cũng không coi định vị là phương tiện giữ sống."
        ),
        staticRecord(
            "background_bluetooth", "Bluetooth nền", status: "constrained", tools: [],
            interaction: true, notes: "Chỉ nghiệp vụ BLE thật mới nên xin chế độ nền; ứng dụng này không dùng giữ sống thường trú."
        ),
        staticRecord(
            "critical_alerts", "Thông báo quan trọng", status: "entitlement_required", tools: [],
            interaction: true, entitlement: "com.apple.developer.usernotifications.critical-alerts",
            notes: "Cần entitlement Apple xét duyệt cấp, chữ ký phát triển thường không mở được."
        ),
        staticRecord(
            "nearby_interaction", "Nearby Interaction / UWB", status: "entitlement_required", tools: [],
            interaction: true, entitlement: "com.apple.developer.nearby-interaction",
            notes: "Cần giao thức phụ kiện và entitlement; không có phụ kiện không dùng làm công cụ đo khoảng cách phổ thông được."
        ),
        staticRecord(
            "wifi_info", "Thông tin mạng Wi-Fi", status: "entitlement_or_system_managed", tools: [],
            interaction: true, entitlement: "com.apple.developer.networking.wifi-info",
            notes: "Truy cập SSID/BSSID bị entitlement, định vị và chính sách riêng tư hệ thống cùng hạn chế."
        ),
        staticRecord(
            "network_extension", "VPN/Mở rộng mạng", status: "entitlement_required", tools: [],
            interaction: true, entitlement: "com.apple.developer.networking.networkextension",
            notes: "Cần entitlement đặc biệt Network Extension và quy trình cấu hình hệ thống."
        ),
        staticRecord(
            "family_controls", "Kiểm soát Thời gian sử dụng màn hình", status: "entitlement_required", tools: [],
            interaction: true, entitlement: "com.apple.developer.family-controls",
            notes: "Cần entitlement Family Controls và ủy quyền người dùng, hiện không có nghiệp vụ cụ thể nên không bật."
        ),
        staticRecord(
            "sensor_kit", "Cảm biến nghiên cứu", status: "entitlement_required", tools: [],
            interaction: true, entitlement: "com.apple.developer.sensorkit",
            notes: "Chỉ hướng dự án nghiên cứu đã phê duyệt, không phải quyền phổ thông App thường lấy được."
        ),
        staticRecord(
            "screen_capture", "Ghi màn hình", status: "user_initiated_only", tools: [],
            interaction: true, notes: "ReplayKit phải do người dùng khởi động tại giao diện hệ thống tiền cảnh, không ghi màn hình im lặng được."
        ),
        staticRecord(
            "weatherkit", "WeatherKit", status: "service_entitlement_required", tools: [],
            interaction: true, entitlement: "com.apple.developer.weatherkit",
            notes: "Cần cấu hình dịch vụ WeatherKit; nó không phải quyền riêng tư hệ thống đọc tùy ý được."
        ),
        staticRecord(
            "alarmkit", "AlarmKit", status: "os_and_user_authorization_required", tools: [],
            interaction: true, notes: "Cấp quyền báo thức iOS 26+ và quy trình xác nhận hệ thống không bị công cụ bỏ qua im lặng được."
        ),
        staticRecord(
            "tracking", "Theo dõi liên ứng dụng", status: "intentionally_disabled", tools: [],
            interaction: true, notes: "Harness không chứa quảng cáo hay chức năng theo dõi liên ứng dụng, nên không yêu cầu ATT."
        ),
    ]

    static var ids: Set<String> { Set(records.map(\.id)) }

    private static func permission(
        _ id: String,
        _ title: String,
        status: String = "unknown",
        tools: [String],
        interaction: Bool,
        entitlement: String? = nil,
        notes: String
    ) -> DeviceCapabilityRecord {
        DeviceCapabilityRecord(
            id: id,
            title: title,
            status: status,
            tools: tools,
            requiresSystemInteraction: interaction,
            entitlement: entitlement,
            notes: notes
        )
    }

    private static func staticRecord(
        _ id: String,
        _ title: String,
        status: String,
        tools: [String],
        interaction: Bool,
        entitlement: String? = nil,
        notes: String
    ) -> DeviceCapabilityRecord {
        DeviceCapabilityRecord(
            id: id,
            title: title,
            status: status,
            tools: tools,
            requiresSystemInteraction: interaction,
            entitlement: entitlement,
            notes: notes
        )
    }
}

enum DeviceCapabilityInventoryBuilder {
    static func build(
        permissionSnapshots: [DevicePermissionSnapshot]
    ) -> DeviceCapabilityInventory {
        let statuses = Dictionary(
            uniqueKeysWithValues: permissionSnapshots.map {
                ($0.capability.rawValue, $0.status.rawValue)
            }
        )
        let records = DeviceCapabilityCatalog.records.map { record in
            guard record.status != "notIntegrated",
                  let status = statuses[record.id] else { return record }
            return DeviceCapabilityRecord(
                id: record.id,
                title: record.title,
                status: status,
                tools: record.tools,
                requiresSystemInteraction: record.requiresSystemInteraction,
                entitlement: record.entitlement,
                notes: record.notes
            )
        }
        return DeviceCapabilityInventory(records: records)
    }
}

#if os(iOS)
struct SystemDeviceCapabilityInventoryProvider: DeviceCapabilityInventoryProviding {
    func inventory() async -> DeviceCapabilityInventory {
        DeviceCapabilityInventoryBuilder.build(
            permissionSnapshots: await DevicePermissionCenter.system.refresh()
        )
    }
}
#else
struct SystemDeviceCapabilityInventoryProvider: DeviceCapabilityInventoryProviding {
    func inventory() async -> DeviceCapabilityInventory {
        DeviceCapabilityInventoryBuilder.build(
            permissionSnapshots: DevicePermissionCapability.allCases.map {
                DevicePermissionSnapshot(capability: $0, status: .unavailable)
            }
        )
    }
}
#endif

struct DeviceCapabilitiesTool: LocalAgentTool {
    private let provider: any DeviceCapabilityInventoryProviding

    let definition = ModelToolDefinition(
        name: "device_capabilities",
        description: "Inspect this iPhone's native tools, current iOS privacy authorization states, and entitlement or system-interaction limits. It only reports state; it never grants a permission or runs a remote command.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "capability": .object([
                    "type": .string("string"),
                    "enum": .array(DeviceCapabilityCatalog.records.map { .string($0.id) }),
                    "description": .string("Optional capability ID to inspect. Omit it to return the complete inventory.")
                ]),
                "include_unavailable": .object([
                    "type": .string("boolean"),
                    "description": .string("Include entitlement-gated and intentionally disabled capabilities. Defaults to true.")
                ])
            ]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .sensitiveRead

    init(provider: any DeviceCapabilityInventoryProviding) {
        self.provider = provider
    }

    #if os(iOS)
    init() {
        self.provider = SystemDeviceCapabilityInventoryProvider()
    }
    #endif

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["capability", "include_unavailable"])
        if let capability = arguments["capability"]?.stringValue {
            guard DeviceCapabilityCatalog.ids.contains(capability),
                  capability.utf8.count <= 80 else {
                throw LocalToolError.invalidArguments
            }
        } else if arguments["capability"] != nil {
            throw LocalToolError.invalidArguments
        }
        if let include = arguments["include_unavailable"] {
            guard case .bool = include else { throw LocalToolError.invalidArguments }
        }
    }

    func summary(arguments: [String: JSONValue]) -> String {
        if let capability = arguments["capability"]?.stringValue {
            return "Đọc trạng thái năng lực điện thoại: \(capability)"
        }
        return "Đọc năng lực gốc điện thoại và trạng thái quyền iOS"
    }

    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool {
        try validate(arguments: arguments)
        return true
    }

    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        return ["device-capabilities"]
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let inventory = await provider.inventory()
        let capabilityID = arguments["capability"]?.stringValue
        let includeUnavailable: Bool
        if case let .bool(value) = arguments["include_unavailable"] {
            includeUnavailable = value
        } else {
            includeUnavailable = true
        }

        let records = inventory.filtered(to: capabilityID).filter { record in
            includeUnavailable || ![
                "unavailable", "notIntegrated", "entitlement_required",
                "service_entitlement_required", "intentionally_disabled"
            ].contains(record.status)
        }
        let values = records.map { record in
            var value: [String: JSONValue] = [
                "id": .string(record.id),
                "title": .string(record.title),
                "status": .string(record.status),
                "tools": .array(record.tools.map(JSONValue.string)),
                "requiresSystemInteraction": .bool(record.requiresSystemInteraction),
                "notes": .string(record.notes)
            ]
            if let entitlement = record.entitlement {
                value["entitlement"] = .string(entitlement)
            }
            return JSONValue.object(value)
        }
        return JSONValue.object([
            "count": .number(Double(values.count)),
            "capabilities": .array(values),
            "executedOn": .string("iPhone")
        ]).displayText
    }
}
