import CryptoKit
import Darwin
import Foundation

#if os(iOS)
import UIKit
#endif

/// Pure, on-device utility tools. None of them touch the network, spawn a
/// child handle, evaluate dynamic code, or leave the app container; they only
/// transform bounded in-memory text or read immutable device facts.
enum UtilityToolKit {
    static let approvedNames: Set<String> = [
        "text_stats",
        "hash_text",
        "base64_codec",
        "url_codec",
        "json_tool",
        "diff_text",
        "random_secret",
        "uuid_generate",
        "device_storage",
        "clipboard_history"
    ]

    static func makeTools() -> [any LocalAgentTool] {
        [
            TextStatsTool(),
            HashTextTool(),
            Base64CodecTool(),
            URLCodecTool(),
            JSONTool(),
            DiffTextTool(),
            RandomSecretTool(),
            UUIDGenerateTool(),
            DeviceStorageTool(),
            ClipboardHistoryTool()
        ]
    }
}

private enum UtilityArgs {
    static func text(_ arguments: [String: JSONValue], key: String, maximumBytes: Int) throws -> String {
        guard let raw = arguments[key],
              case let .string(value) = raw,
              !value.isEmpty,
              value.utf8.count <= maximumBytes else {
            throw LocalToolError.missingArgument(key)
        }
        return value
    }

    static func optionalText(_ arguments: [String: JSONValue], key: String, maximumBytes: Int) throws -> String? {
        guard let raw = arguments[key] else { return nil }
        guard case let .string(value) = raw,
              value.utf8.count <= maximumBytes else {
            throw LocalToolError.invalidArguments
        }
        return value
    }

    static func choice(_ arguments: [String: JSONValue], key: String, default defaultValue: String, allowed: Set<String>) throws -> String {
        guard let raw = arguments[key] else { return defaultValue }
        guard case let .string(value) = raw, allowed.contains(value) else {
            throw LocalToolError.invalidArguments
        }
        return value
    }

    static func integer(_ arguments: [String: JSONValue], key: String, default defaultValue: Int, range: ClosedRange<Int>) throws -> Int {
        guard let raw = arguments[key] else { return defaultValue }
        guard case let .number(value) = raw,
              value.isFinite,
              value.rounded(.towardZero) == value,
              Double(range.lowerBound) <= value,
              value <= Double(range.upperBound) else {
            throw LocalToolError.invalidArguments
        }
        return Int(value)
    }

    static func boolean(_ arguments: [String: JSONValue], key: String, default defaultValue: Bool) throws -> Bool {
        guard let raw = arguments[key] else { return defaultValue }
        guard case let .bool(value) = raw else { throw LocalToolError.invalidArguments }
        return value
    }

    static func bounded(_ text: String, maximumBytes: Int) -> String {
        guard text.utf8.count > maximumBytes else { return text }
        var result = ""
        result.reserveCapacity(maximumBytes)
        var used = 0
        for scalar in text.unicodeScalars {
            let fragment = String(scalar)
            let bytes = fragment.utf8.count
            guard used + bytes <= maximumBytes else { break }
            result.unicodeScalars.append(scalar)
            used += bytes
        }
        return result + "\n…[đã cắt để giới hạn dung lượng]"
    }
}

// MARK: - text_stats

struct TextStatsTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "text_stats",
        description: "Count characters, words, lines, sentences and paragraphs of a bounded text entirely on-device.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "text": .object(["type": .string("string"), "maxLength": .number(256 * 1_024)])
            ]),
            "required": .array([.string("text")]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Thống kê văn bản trên máy (từ, dòng, câu)"
    }

    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        let text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
        let characters = text.count
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        let lines = text.split(whereSeparator: \.isNewline).count
        let sentences = text.components(separatedBy: CharacterSet(charactersIn: ".!?。！？"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .count
        let paragraphs = text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .count
        return JSONValue.object([
            "characters": .number(Double(characters)),
            "charactersNoWhitespace": .number(Double(text.filter { !$0.isWhitespace && !$0.isNewline }.count)),
            "words": .number(Double(words)),
            "lines": .number(Double(lines)),
            "sentences": .number(Double(sentences)),
            "paragraphs": .number(Double(paragraphs)),
            "utf8Bytes": .number(Double(text.utf8.count))
        ]).displayText
    }
}

// MARK: - hash_text

struct HashTextTool: LocalAgentTool {
    private static let algorithms: Set<String> = ["md5", "sha1", "sha256", "sha512"]

    let definition = ModelToolDefinition(
        name: "hash_text",
        description: "Compute an on-device cryptographic digest (MD5/SHA-1/SHA-256/SHA-512) of bounded text, or of a text file inside the workspace.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "text": .object(["type": .string("string"), "maxLength": .number(1_024 * 1_024)]),
                "algorithm": .object([
                    "type": .string("string"),
                    "enum": .array(["md5", "sha1", "sha256", "sha512"].map(JSONValue.string))
                ])
            ]),
            "required": .array([.string("text")]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["text", "algorithm"])
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 1_024 * 1_024)
        _ = try UtilityArgs.choice(arguments, key: "algorithm", default: "sha256", allowed: Self.algorithms)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        let algorithm = (try? UtilityArgs.choice(arguments, key: "algorithm", default: "sha256", allowed: Self.algorithms)) ?? "sha256"
        return "Băm \(algorithm) văn bản trên máy"
    }

    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 1_024 * 1_024)
        let algorithm = try UtilityArgs.choice(arguments, key: "algorithm", default: "sha256", allowed: Self.algorithms)
        let data = Data(text.utf8)
        let digest: String
        switch algorithm {
        case "md5": digest = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
        case "sha1": digest = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
        case "sha256": digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        default: digest = SHA512.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
        return JSONValue.object([
            "algorithm": .string(algorithm),
            "digest": .string(digest),
            "inputUtf8Bytes": .number(Double(data.count))
        ]).displayText
    }
}

// MARK: - base64_codec

struct Base64CodecTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "base64_codec",
        description: "Encode text to Base64 or decode a Base64 string, entirely on-device.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "mode": .object(["type": .string("string"), "enum": .array([.string("encode"), .string("decode")])]),
                "text": .object(["type": .string("string"), "maxLength": .number(1_024 * 1_024)])
            ]),
            "required": .array([.string("mode"), .string("text")]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["mode", "text"])
        _ = try UtilityArgs.choice(arguments, key: "mode", default: "encode", allowed: ["encode", "decode"])
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 1_024 * 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        let mode = (try? UtilityArgs.choice(arguments, key: "mode", default: "encode", allowed: ["encode", "decode"])) ?? "encode"
        return mode == "encode" ? "Mã hóa Base64 trên máy" : "Giải mã Base64 trên máy"
    }

    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let mode = try UtilityArgs.choice(arguments, key: "mode", default: "encode", allowed: ["encode", "decode"])
        let text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 1_024 * 1_024)
        let result: String
        if mode == "encode" {
            result = Data(text.utf8).base64EncodedString()
        } else {
            guard let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let decoded = String(data: data, encoding: .utf8) else {
                throw LocalToolError.invalidField(field: "text", reason: "không phải chuỗi Base64 hợp lệ")
            }
            result = decoded
        }
        return JSONValue.object([
            "mode": .string(mode),
            "result": .string(UtilityArgs.bounded(result, maximumBytes: 2 * 1_024 * 1_024))
        ]).displayText
    }
}

// MARK: - url_codec

struct URLCodecTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "url_codec",
        description: "Percent-encode or percent-decode a bounded URL component string on-device.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "mode": .object(["type": .string("string"), "enum": .array([.string("encode"), .string("decode")])]),
                "text": .object(["type": .string("string"), "maxLength": .number(256 * 1_024)])
            ]),
            "required": .array([.string("mode"), .string("text")]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["mode", "text"])
        _ = try UtilityArgs.choice(arguments, key: "mode", default: "encode", allowed: ["encode", "decode"])
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Mã hóa/giải mã URL component trên máy"
    }

    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let mode = try UtilityArgs.choice(arguments, key: "mode", default: "encode", allowed: ["encode", "decode"])
        let text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
        let result: String
        if mode == "encode" {
            result = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
        } else {
            result = text.removingPercentEncoding ?? text
        }
        return JSONValue.object([
            "mode": .string(mode),
            "result": .string(result)
        ]).displayText
    }
}

// MARK: - json_tool

struct JSONTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "json_tool",
        description: "Validate, pretty-print, minify, or read a dot-separated path from a bounded JSON string, entirely on-device with JSONSerialization.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "operation": .object(["type": .string("string"), "enum": .array([.string("validate"), .string("pretty"), .string("minify"), .string("get")].map(JSONValue.string))]),
                "json": .object(["type": .string("string"), "maxLength": .number(1_024 * 1_024)]),
                "path": .object(["type": .string("string"), "description": .string("Dot path for get, e.g. items.0.name. Array indices are numeric segments.")])
            ]),
            "required": .array([.string("operation"), .string("json")]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["operation", "json", "path"])
        _ = try UtilityArgs.choice(arguments, key: "operation", default: "validate", allowed: ["validate", "pretty", "minify", "get"])
        _ = try UtilityArgs.text(arguments, key: "json", maximumBytes: 1_024 * 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        let operation = (try? UtilityArgs.choice(arguments, key: "operation", default: "validate", allowed: ["validate", "pretty", "minify", "get"])) ?? "validate"
        return "Xử lý JSON trên máy: \(operation)"
    }

    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let operation = try UtilityArgs.choice(arguments, key: "operation", default: "validate", allowed: ["validate", "pretty", "minify", "get"])
        let json = try UtilityArgs.text(arguments, key: "json", maximumBytes: 1_024 * 1_024)
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            if operation == "validate" {
                return JSONValue.object(["valid": .bool(false)]).displayText
            }
            throw LocalToolError.invalidField(field: "json", reason: "không phân tích được JSON")
        }
        switch operation {
        case "validate":
            return JSONValue.object(["valid": .bool(true)]).displayText
        case "pretty":
            let pretty = JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            return JSONValue.object([
                "result": .string(String(data: pretty, encoding: .utf8) ?? json)
            ]).displayText
        case "minify":
            let min = JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
            return JSONValue.object([
                "result": .string(String(data: min, encoding: .utf8) ?? json)
            ]).displayText
        default:
            let path = try UtilityArgs.optionalText(arguments, key: "path", maximumBytes: 4 * 1_024) ?? ""
            var current: Any = object
            for segment in path.split(separator: ".") where !segment.isEmpty {
                if let index = Int(segment), let array = current as? [Any], array.indices.contains(index) {
                    current = array[index]
                } else if let dict = current as? [String: Any] {
                    guard let next = dict[String(segment)] else {
                        throw LocalToolError.invalidField(field: "path", reason: "không có khóa \(segment)")
                    }
                    current = next
                } else {
                    throw LocalToolError.invalidField(field: "path", reason: "không đi qua được tại \(segment)")
                }
            }
            let rendered = JSONSerialization.isValidJSONObject(current)
                ? String(data: try JSONSerialization.data(withJSONObject: current, options: [.sortedKeys, .withoutEscapingSlashes]), encoding: .utf8) ?? "null"
                : String(describing: current)
            return JSONValue.object(["value": .string(rendered)]).displayText
        }
    }
}

// MARK: - diff_text

struct DiffTextTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "diff_text",
        description: "Compute a bounded line-based unified-style diff between two texts on-device (LCS over lines).",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "old": .object(["type": .string("string"), "maxLength": .number(512 * 1_024)]),
                "new": .object(["type": .string("string"), "maxLength": .number(512 * 1_024)])
            ]),
            "required": .array([.string("old"), .string("new")]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["old", "new"])
        _ = try UtilityArgs.text(arguments, key: "old", maximumBytes: 512 * 1_024)
        _ = try UtilityArgs.text(arguments, key: "new", maximumBytes: 512 * 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "So sánh diff theo dòng giữa hai văn bản trên máy"
    }

    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let oldText = try UtilityArgs.text(arguments, key: "old", maximumBytes: 512 * 1_024)
        let newText = try UtilityArgs.text(arguments, key: "new", maximumBytes: 512 * 1_024)
        let oldLines = oldText.split(whereSeparator: \.isNewline, omittingEmptySubsequences: false)
        let newLines = newText.split(whereSeparator: \.isNewline, omittingEmptySubsequences: false)
        // Classic LCS table; bounded by the 512 KiB input cap which keeps the
        // matrix small enough for a phone.
        let n = oldLines.count
        let m = newLines.count
        var table = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                if oldLines[i] == newLines[j] {
                    table[i][j] = table[i + 1][j + 1] + 1
                } else {
                    table[i][j] = max(table[i + 1][j], table[i][j + 1])
                }
            }
        }
        var hunks: [String] = []
        var i = 0
        var j = 0
        while i < n, j < m {
            if oldLines[i] == newLines[j] {
                i += 1
                j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                hunks.append("- \(oldLines[i])")
                i += 1
            } else {
                hunks.append("+ \(newLines[j])")
                j += 1
            }
        }
        while i < n {
            hunks.append("- \(oldLines[i])")
            i += 1
        }
        while j < m {
            hunks.append("+ \(newLines[j])")
            j += 1
        }
        let capped = Array(hunks.prefix(2_000))
        return JSONValue.object([
            "changedLines": .number(Double(hunks.count)),
            "truncated": .bool(hunks.count > capped.count),
            "diff": .string(capped.joined(separator: "\n"))
        ]).displayText
    }
}

// MARK: - random_secret

struct RandomSecretTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "random_secret",
        description: "Generate a cryptographically random string (hex/base64url/alphanumeric) on-device with CryptoKit.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "length": .object(["type": .string("integer"), "minimum": .number(8), "maximum": .number(256)]),
                "alphabet": .object(["type": .string("string"), "enum": .array([.string("hex"), .string("base64url"), .string("alphanumeric")].map(JSONValue.string))])
            ]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .localState

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["length", "alphabet"])
        _ = try UtilityArgs.integer(arguments, key: "length", default: 32, range: 8...256)
        _ = try UtilityArgs.choice(arguments, key: "alphabet", default: "hex", allowed: ["hex", "base64url", "alphanumeric"])
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Tạo chuỗi ngẫu nhiên an toàn trên máy"
    }

    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let length = try UtilityArgs.integer(arguments, key: "length", default: 32, range: 8...256)
        let alphabet = try UtilityArgs.choice(arguments, key: "alphabet", default: "hex", allowed: ["hex", "base64url", "alphanumeric"])
        var bytes = [UInt8](repeating: 0, count: length)
        _ = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, length, $0.baseAddress!) }
        let result: String
        switch alphabet {
        case "hex":
            result = bytes.map { String(format: "%02x", $0) }.joined()
        case "base64url":
            result = Data(bytes).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        default:
            let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
            result = String(bytes.map { chars[Int($0) % chars.count] })
        }
        return JSONValue.object([
            "length": .number(Double(result.count)),
            "alphabet": .string(alphabet),
            "value": .string(result)
        ]).displayText
    }
}

// MARK: - uuid_generate

struct UUIDGenerateTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "uuid_generate",
        description: "Generate one or more random UUIDs on-device.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "count": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(64)])
            ]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["count"])
        _ = try UtilityArgs.integer(arguments, key: "count", default: 1, range: 1...64)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Tạo UUID ngẫu nhiên trên máy"
    }

    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        let count = try UtilityArgs.integer(arguments, key: "count", default: 1, range: 1...64)
        return JSONValue.object([
            "uuids": .array((0..<count).map { _ in UUID().uuidString.lowercased() }.map(JSONValue.string))
        ]).displayText
    }
}

// MARK: - device_storage

struct DeviceStorageTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "device_storage",
        description: "Read on-device storage capacity facts for the app's container volume (total/available bytes) plus process memory footprint.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([:]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .localState

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys([])
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Đọc dung lượng bộ nhớ trống của máy"
    }

    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let values = try home.resourceValues(forKeys: [
            .volumeAvailableCapacityKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ])
        var footprint: UInt64 = 0
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            footprint = info.resident_size
        }
        return JSONValue.object([
            "volumeTotalBytes": .number(Double(values.volumeTotalCapacity ?? 0)),
            "volumeAvailableBytes": .number(Double(values.volumeAvailableCapacity ?? 0)),
            "volumeAvailableForImportantUsageBytes": .number(Double(values.volumeAvailableCapacityForImportantUsage ?? 0)),
            "processResidentBytes": .number(Double(footprint))
        ]).displayText
    }
}

// MARK: - clipboard_history

struct ClipboardHistoryTool: LocalAgentTool {
    private static let storageKey = "harness.utility.clipboard-history.v1"
    private static let maximumEntries = 20
    private static let maximumEntryBytes = 8 * 1_024

    let definition = ModelToolDefinition(
        name: "clipboard_history",
        description: "Read or clear the local clipboard-write history kept by this app (last writes made through clipboard_write). Stored only in this app's container.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([
                "operation": .object(["type": .string("string"), "enum": .array([.string("list"), .string("clear")].map(JSONValue.string))]),
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(20)])
            ]),
            "required": .array([.string("operation")]),
            "additionalProperties": .bool(false)
        ])
    )
    let risk: ToolRisk = .sensitiveRead

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["operation", "limit"])
        _ = try UtilityArgs.choice(arguments, key: "operation", default: "list", allowed: ["list", "clear"])
        _ = try UtilityArgs.integer(arguments, key: "limit", default: 10, range: 1...20)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        let operation = (try? UtilityArgs.choice(arguments, key: "operation", default: "list", allowed: ["list", "clear"])) ?? "list"
        return operation == "clear" ? "Xóa lịch sử clipboard cục bộ" : "Đọc lịch sử clipboard cục bộ"
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let operation = try UtilityArgs.choice(arguments, key: "operation", default: "list", allowed: ["list", "clear"])
        let defaults = UserDefaults.standard
        if operation == "clear" {
            defaults.removeObject(forKey: Self.storageKey)
            return JSONValue.object(["cleared": .bool(true)]).displayText
        }
        let limit = try UtilityArgs.integer(arguments, key: "limit", default: 10, range: 1...20)
        let entries = (defaults.array(forKey: Self.storageKey) as? [[String: Any]] ?? [])
        let rendered = entries.prefix(limit).map { entry -> JSONValue in
            .object([
                "at": .string(entry["at"] as? String ?? ""),
                "preview": .string(UtilityArgs.bounded(entry["preview"] as? String ?? "", maximumBytes: 512))
            ])
        }
        return JSONValue.object([
            "count": .number(Double(entries.count)),
            "entries": .array(rendered)
        ]).displayText
    }

    /// Called by the native clipboard write tool so history stays local.
    static func record(_ text: String) {
        let defaults = UserDefaults.standard
        var entries = (defaults.array(forKey: storageKey) as? [[String: Any]]) ?? []
        entries.insert([
            "at": ISO8601DateFormatter().string(from: Date.now),
            "preview": String(text.prefix(maximumEntryBytes))
        ], at: 0)
        if entries.count > maximumEntries {
            entries = Array(entries.prefix(maximumEntries))
        }
        defaults.set(entries, forKey: storageKey)
    }
}
