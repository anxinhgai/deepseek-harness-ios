import Foundation

#if os(iOS)
import EventKit
#endif

/// Typed EventKit write tools. They request access through the system prompt
/// and never bypass the iOS calendar/reminders authorization sheet.
enum EventKitWriteToolKit {
    static let approvedNames: Set<String> = [
        "calendar_create_event",
        "reminder_create"
    ]

    static func makeTools() -> [any LocalAgentTool] {
        [
            CalendarCreateEventTool(),
            ReminderCreateTool()
        ]
    }
}

#if os(iOS)
private func requestEventStoreAccess(_ store: EKEventStore, entity: EKEntityType) async throws {
    let granted: Bool
    if #available(iOS 17.0, *) {
        granted = try await store.requestFullAccess(to: entity)
    } else {
        granted = try await store.requestAccess(to: entity)
    }
    guard granted else {
        throw MobileNativeToolError.permissionDenied("Lịch")
    }
}
#endif

struct CalendarCreateEventTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "calendar_create_event",
        description: "Create one calendar event on this iPhone after the system calendar authorization. Times are ISO-8601.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "title": .object(["type": .string("string"), "maxLength": .number(256)]),
                "start": .object(["type": .string("string"), "description": .string("ISO-8601 start time")]),
                "end": .object(["type": .string("string"), "description": .string("ISO-8601 end time")]),
                "notes": .object(["type": .string("string"), "maxLength": .number(4_096)]),
                "calendarTitle": .object(["type": .string("string"), "description": .string("Optional calendar title; defaults to the default calendar.")])
            ]),
            "required": .array([.string("title"), .string("start"), .string("end")]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .sideEffect

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["title", "start", "end", "notes", "calendarTitle"])
        _ = try arguments.requiredString("title", maximumUTF8Bytes: 512)
        _ = try arguments.requiredString("start", maximumUTF8Bytes: 64)
        _ = try arguments.requiredString("end", maximumUTF8Bytes: 64)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Tạo sự kiện lịch: \((arguments["title"]?.stringValue ?? "").prefix(60))"
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
#if os(iOS)
        let title = try arguments.requiredString("title", maximumUTF8Bytes: 512)
        let startText = try arguments.requiredString("start", maximumUTF8Bytes: 64)
        let endText = try arguments.requiredString("end", maximumUTF8Bytes: 64)
        let notes = arguments["notes"]?.stringValue
        let calendarTitle = arguments["calendarTitle"]?.stringValue
        let formatter = ISO8601DateFormatter()
        guard let start = formatter.date(from: startText),
              let end = formatter.date(from: endText),
              end > start else {
            throw LocalToolError.invalidField(field: "start/end", reason: "phải là thời điểm ISO-8601 hợp lệ và end > start")
        }
        let store = EKEventStore()
        try await requestEventStoreAccess(store, entity: .event)
        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = end
        event.notes = notes
        if let calendarTitle, !calendarTitle.isEmpty {
            guard let calendar = store.calendars(for: .event).first(where: { $0.title == calendarTitle }) else {
                throw LocalToolError.invalidField(field: "calendarTitle", reason: "không tìm thấy lịch tên đó")
            }
            event.calendar = calendar
        } else {
            event.calendar = store.defaultCalendarForNewEvents
        }
        try store.save(event, span: .thisEvent)
        return JSONValue.object([
            "eventID": .string(event.eventIdentifier ?? ""),
            "title": .string(title),
            "start": .string(startText),
            "end": .string(endText)
        ]).displayText
#else
        throw MobileNativeToolError.hardwareUnavailable("EventKit")
#endif
    }
}

struct ReminderCreateTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "reminder_create",
        description: "Create one reminder on this iPhone after the system reminders authorization.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "title": .object(["type": .string("string"), "maxLength": .number(256)]),
                "notes": .object(["type": .string("string"), "maxLength": .number(4_096)]),
                "dueDate": .object(["type": .string("string"), "description": .string("Optional ISO-8601 due date")])
            ]),
            "required": .array([.string("title")]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .sideEffect

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["title", "notes", "dueDate"])
        _ = try arguments.requiredString("title", maximumUTF8Bytes: 512)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Tạo lời nhắc: \((arguments["title"]?.stringValue ?? "").prefix(60))"
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
#if os(iOS)
        let title = try arguments.requiredString("title", maximumUTF8Bytes: 512)
        let notes = arguments["notes"]?.stringValue
        let store = EKEventStore()
        try await requestEventStoreAccess(store, entity: .reminder)
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.notes = notes
        reminder.calendar = store.defaultCalendarForNewReminders()
        if let dueText = arguments["dueDate"]?.stringValue, !dueText.isEmpty {
            guard let due = ISO8601DateFormatter().date(from: dueText) else {
                throw LocalToolError.invalidField(field: "dueDate", reason: "phải là thời điểm ISO-8601 hợp lệ")
            }
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
        }
        try store.save(reminder, commit: true)
        return JSONValue.object([
            "reminderID": .string(reminder.calendarItemIdentifier ?? ""),
            "title": .string(title)
        ]).displayText
#else
        throw MobileNativeToolError.hardwareUnavailable("EventKit")
#endif
    }
}
