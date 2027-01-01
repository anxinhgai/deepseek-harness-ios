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
        "clipboard_history",
        "regex_find",
        "regex_replace",
        "text_transform",
        "url_parse",
        "html_to_text",
        "strip_markdown",
        "csv_to_json",
        "base_convert",
        "timestamp_tool",
        "color_convert",
        "unit_convert",
        "password_generate",
        "word_frequency",
        "extract_contacts",
        "hex_codec",
        "string_escape",
        "roman_numeral",
        "jwt_decode",
        "semver_tool",
        "device_info",
        "cron_next"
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
            ClipboardHistoryTool(),
            RegexFindTool(),
            RegexReplaceTool(),
            TextTransformTool(),
            URLParseTool(),
            HTMLToTextTool(),
            StripMarkdownTool(),
            CSVToJSONTool(),
            BaseConvertTool(),
            TimestampTool(),
            ColorConvertTool(),
            UnitConvertTool(),
            PasswordGenerateTool(),
            WordFrequencyTool(),
            ExtractContactsTool(),
            HexCodecTool(),
            StringEscapeTool(),
            RomanNumeralTool(),
            JWTDecodeTool(),
            SemverTool(),
            DeviceInfoTool(),
            CronNextTool()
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
                "operation": .object(["type": .string("string"), "enum": .array([.string("validate"), .string("pretty"), .string("minify"), .string("get")])]),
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
            let pretty = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            return JSONValue.object([
                "result": .string(String(data: pretty, encoding: .utf8) ?? json)
            ]).displayText
        case "minify":
            let min = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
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
        let oldLines = oldText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let newLines = newText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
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
                "alphabet": .object(["type": .string("string"), "enum": .array([.string("hex"), .string("base64url"), .string("alphanumeric")])])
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
                "operation": .object(["type": .string("string"), "enum": .array([.string("list"), .string("clear")])]),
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

// MARK: - Bộ công cụ mở rộng (regex, chuyển đổi, phân tích văn bản/dữ liệu)
//
// Thêm theo các bộ công cụ phổ biến trên GitHub (filesystem/utility tool
// servers): tất cả chạy thuần trên máy như UtilityToolKit ở trên — không
// mạng, không tiến trình con, chỉ biến đổi dữ liệu được truyền vào.

private enum ExtraArgs {
    static func flag(_ arguments: [String: JSONValue], key: String, default defaultValue: Bool) throws -> Bool {
        guard let raw = arguments[key] else { return defaultValue }
        guard case let .bool(value) = raw else {
            throw LocalToolError.invalidArguments
        }
        return value
    }

    static func number(_ arguments: [String: JSONValue], key: String) throws -> Double {
        guard let raw = arguments[key], case let .number(value) = raw, value.isFinite else {
            throw LocalToolError.missingArgument(key)
        }
        return value
    }

    static func regex(_ pattern: String, insensitive: Bool) throws -> NSRegularExpression {
        do {
            return try NSRegularExpression(
                pattern: pattern,
                options: insensitive ? [.caseInsensitive] : []
            )
        } catch {
            throw LocalToolError.invalidField(field: "pattern", reason: "biểu thức chính quy không hợp lệ")
        }
    }

    static func parametersSchema(
        _ properties: [String: JSONValue],
        required: [String] = []
    ) -> JSONValue {
        .object([
            "type": .string("object"),
            "properties": .object(properties),
            "required": .array(required.map { .string($0) }),
            "additionalProperties": .bool(false)
        ])
    }
}

private func extraJSONValue(from value: Any) -> JSONValue {
    switch value {
    case is NSNull:
        return .null
    case let string as String:
        return .string(string)
    case let array as [Any]:
        return .array(array.map(extraJSONValue(from:)))
    case let dict as [String: Any]:
        return .object(dict.mapValues(extraJSONValue(from:)))
    case let number as NSNumber:
        if CFGetTypeID(number) == CFBooleanGetTypeID() {
            return .bool(number.boolValue)
        }
        return .number(number.doubleValue)
    case let bool as Bool:
        return .bool(bool)
    case let double as Double:
        return .number(double)
    case let int as Int:
        return .number(Double(int))
    default:
        return .string(String(describing: value))
    }
}

// MARK: - regex_find

struct RegexFindTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "regex_find",
        description: "Tìm tất cả các lần khớp của biểu thức chính quy (regex) trong văn bản, trả về danh sách chuỗi khớp (và các nhóm bắt nếu có). Chạy trên máy.",
        parameters: ExtraArgs.parametersSchema([
            "pattern": .object(["type": .string("string"), "maxLength": .number(4096)]),
            "text": .object(["type": .string("string"), "maxLength": .number(256 * 1024)]),
            "max_count": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(500), "default": .number(50)]),
            "insensitive": .object(["type": .string("boolean"), "default": .bool(false)])
        ], required: ["pattern", "text"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["pattern", "text", "max_count", "insensitive"])
        _ = try UtilityArgs.text(arguments, key: "pattern", maximumBytes: 4096)
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
        _ = try UtilityArgs.integer(arguments, key: "max_count", default: 50, range: 1...500)
        _ = try ExtraArgs.flag(arguments, key: "insensitive", default: false)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Tìm khớp regex trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let pattern = try UtilityArgs.text(arguments, key: "pattern", maximumBytes: 4096)
        let text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
        let maxCount = try UtilityArgs.integer(arguments, key: "max_count", default: 50, range: 1...500)
        let insensitive = try ExtraArgs.flag(arguments, key: "insensitive", default: false)
        let regex = try ExtraArgs.regex(pattern, insensitive: insensitive)
        let range = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: range)
        var rendered: [JSONValue] = []
        for match in matches.prefix(maxCount) {
            var groups: [String] = []
            for index in 0..<match.numberOfRanges {
                if let groupRange = Range(match.range(at: index), in: text) {
                    groups.append(String(text[groupRange]))
                } else {
                    groups.append("")
                }
            }
            if groups.count == 1 {
                rendered.append(.string(groups[0]))
            } else {
                rendered.append(.object([
                    "full": .string(groups[0]),
                    "groups": .array(groups.dropFirst().map { .string($0) })
                ]))
            }
        }
        return JSONValue.object([
            "count": .number(Double(matches.count)),
            "returned": .number(Double(rendered.count)),
            "matches": .array(rendered)
        ]).displayText
    }
}

// MARK: - regex_replace

struct RegexReplaceTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "regex_replace",
        description: "Thay thế theo biểu thức chính quy trong văn bản. Mẫu thay thế dùng $1, $2... cho các nhóm bắt và $$ cho dấu $. Chạy trên máy.",
        parameters: ExtraArgs.parametersSchema([
            "pattern": .object(["type": .string("string"), "maxLength": .number(4096)]),
            "text": .object(["type": .string("string"), "maxLength": .number(256 * 1024)]),
            "replacement": .object(["type": .string("string"), "maxLength": .number(64 * 1024)]),
            "insensitive": .object(["type": .string("boolean"), "default": .bool(false)])
        ], required: ["pattern", "text", "replacement"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["pattern", "text", "replacement", "insensitive"])
        _ = try UtilityArgs.text(arguments, key: "pattern", maximumBytes: 4096)
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
        _ = try UtilityArgs.text(arguments, key: "replacement", maximumBytes: 64 * 1_024)
        _ = try ExtraArgs.flag(arguments, key: "insensitive", default: false)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Thay thế regex trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let pattern = try UtilityArgs.text(arguments, key: "pattern", maximumBytes: 4096)
        let text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
        let replacement = try UtilityArgs.text(arguments, key: "replacement", maximumBytes: 64 * 1_024)
        let insensitive = try ExtraArgs.flag(arguments, key: "insensitive", default: false)
        let regex = try ExtraArgs.regex(pattern, insensitive: insensitive)
        let range = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: range)
        let result = regex.stringByReplacingMatches(
            in: text,
            range: range,
            withTemplate: replacement
        )
        return JSONValue.object([
            "replacements": .number(Double(matches.count)),
            "result": .string(result)
        ]).displayText
    }
}

// MARK: - text_transform

struct TextTransformTool: LocalAgentTool {
    private static let operations: Set<String> = [
        "upper", "lower", "title", "slug", "reverse_lines",
        "sort_lines", "sort_lines_desc", "dedupe_lines", "remove_blank_lines", "trim_lines"
    ]

    let definition = ModelToolDefinition(
        name: "text_transform",
        description: "Biến đổi văn bản trên máy: viết hoa/thường UPPER/lower, viết hoa đầu từ (title), tạo slug không dấu, đảo thứ tự dòng, sắp xếp dòng, khử dòng trùng, bỏ dòng trống, cắt khoảng trắng đầu/cuối mỗi dòng.",
        parameters: ExtraArgs.parametersSchema([
            "operation": .object(["type": .string("string"), "enum": .array([
                .string("upper"), .string("lower"), .string("title"), .string("slug"),
                .string("reverse_lines"), .string("sort_lines"), .string("sort_lines_desc"),
                .string("dedupe_lines"), .string("remove_blank_lines"), .string("trim_lines")
            ])]),
            "text": .object(["type": .string("string"), "maxLength": .number(256 * 1024)])
        ], required: ["operation", "text"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["operation", "text"])
        _ = try UtilityArgs.choice(arguments, key: "operation", default: "upper", allowed: Self.operations)
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        let operation = (try? UtilityArgs.choice(arguments, key: "operation", default: "upper", allowed: Self.operations)) ?? "upper"
        return "Biến đổi văn bản trên máy: \(operation)"
    }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let operation = try UtilityArgs.choice(arguments, key: "operation", default: "upper", allowed: Self.operations)
        let text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
        let result: String
        switch operation {
        case "upper":
            result = text.uppercased()
        case "lower":
            result = text.lowercased()
        case "title":
            result = text.split(whereSeparator: \.isWhitespace)
                .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
                .joined(separator: " ")
        case "slug":
            let stripped = text.applyingTransform(.stripDiacritics, reverse: false) ?? text
            let lowered = stripped.lowercased()
            var slug = ""
            var lastWasDash = true
            for character in lowered {
                if character.isLetter || character.isNumber {
                    slug.append(character)
                    lastWasDash = false
                } else if !lastWasDash {
                    slug.append("-")
                    lastWasDash = true
                }
            }
            result = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        case "reverse_lines":
            var lines = text.components(separatedBy: "\n")
            if lines.last == "" { lines.removeLast() }
            result = lines.reversed().joined(separator: "\n")
        case "sort_lines":
            result = text.components(separatedBy: "\n").sorted().joined(separator: "\n")
        case "sort_lines_desc":
            result = text.components(separatedBy: "\n").sorted(by: >).joined(separator: "\n")
        case "dedupe_lines":
            var seen = Set<String>()
            result = text.components(separatedBy: "\n").filter { seen.insert($0).inserted }.joined(separator: "\n")
        case "remove_blank_lines":
            result = text.components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .joined(separator: "\n")
        case "trim_lines":
            result = text.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .joined(separator: "\n")
        default:
            result = text
        }
        return JSONValue.object(["result": .string(result)]).displayText
    }
}

// MARK: - url_parse

struct URLParseTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "url_parse",
        description: "Phân tích một URL trên máy: scheme, host, port, đường dẫn, các tham số query, phân mảnh (fragment) và user/password nếu có.",
        parameters: ExtraArgs.parametersSchema([
            "url": .object(["type": .string("string"), "maxLength": .number(8192)])
        ], required: ["url"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["url"])
        let raw = try UtilityArgs.text(arguments, key: "url", maximumBytes: 8192)
        guard URL(string: raw) != nil else {
            throw LocalToolError.invalidField(field: "url", reason: "URL không hợp lệ")
        }
    }

    func summary(arguments: [String: JSONValue]) -> String { "Phân tích URL trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let raw = try UtilityArgs.text(arguments, key: "url", maximumBytes: 8192)
        guard let url = URL(string: raw) else {
            throw LocalToolError.invalidField(field: "url", reason: "URL không hợp lệ")
        }
        var query: [String: JSONValue] = [:]
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        for item in queryItems {
            if let value = item.value {
                if case let .array(existing) = query[item.name] {
                    query[item.name] = .array(existing + [.string(value)])
                } else if query[item.name] != nil {
                    query[item.name] = .array([query[item.name] ?? .null, .string(value)])
                } else {
                    query[item.name] = .string(value)
                }
            } else {
                query[item.name] = .null
            }
        }
        return JSONValue.object([
            "scheme": url.scheme.map { .string($0) } ?? .null,
            "host": url.host.map { .string($0) } ?? .null,
            "port": url.port.map { .number(Double($0)) } ?? .null,
            "user": url.user.map { .string($0) } ?? .null,
            "password_present": .bool(url.password != nil),
            "path": .string(url.path),
            "query": .object(query),
            "fragment": url.fragment.map { .string($0) } ?? .null,
            "absolute_string": .string(url.absoluteString)
        ]).displayText
    }
}

// MARK: - html_to_text

struct HTMLToTextTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "html_to_text",
        description: "Chuyển HTML thành văn bản thuần trên máy: bỏ thẻ, chuyển <br>/<p>/</div> thành xuống dòng, giải mã các thực thể (&amp; &lt; ...).",
        parameters: ExtraArgs.parametersSchema([
            "html": .object(["type": .string("string"), "maxLength": .number(512 * 1024)])
        ], required: ["html"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["html"])
        _ = try UtilityArgs.text(arguments, key: "html", maximumBytes: 512 * 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Chuyển HTML thành văn bản trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let html = try UtilityArgs.text(arguments, key: "html", maximumBytes: 512 * 1_024)
        var text = html
        // Bỏ khối script/style trước.
        for tag in ["script", "style"] {
            if let regex = try? NSRegularExpression(pattern: "<\(tag)[^>]*>[\\s\\S]*?</\(tag)>", options: [.caseInsensitive]) {
                text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
            }
        }
        if let regex = try? NSRegularExpression(pattern: "(?i)<br[^>]*>|</(p|div|li|tr|h[1-6])\\s*>") {
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "\n")
        }
        if let regex = try? NSRegularExpression(pattern: "<[^>]+>") {
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        let entities: [(String, String)] = [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
            ("&#39;", "'"), ("&apos;", "'"), ("&nbsp;", " ")
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        // Nhiều dòng trống liên tiếp -> tối đa một dòng trống.
        if let regex = try? NSRegularExpression(pattern: "\\n{3,}") {
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "\n\n")
        }
        return JSONValue.object([
            "result": .string(text.trimmingCharacters(in: .whitespacesAndNewlines))
        ]).displayText
    }
}

// MARK: - strip_markdown

struct StripMarkdownTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "strip_markdown",
        description: "Loại bỏ cú pháp Markdown (đầu đề #, đậm/nghiêng, gạch đầu dòng, link, khối mã) để lấy văn bản thuần. Chạy trên máy.",
        parameters: ExtraArgs.parametersSchema([
            "text": .object(["type": .string("string"), "maxLength": .number(256 * 1024)])
        ], required: ["text"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["text"])
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Bỏ cú pháp Markdown trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        var text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
        func replace(_ pattern: String, _ template: String, caseInsensitive: Bool = false) {
            guard let regex = try? NSRegularExpression(
                pattern: pattern,
                options: caseInsensitive ? [.caseInsensitive] : []
            ) else { return }
            text = regex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: template
            )
        }
        // Khối mã fenced: giữ nội dung bên trong.
        replace("```[^\\n]*\\n([\\s\\S]*?)```", "$1")
        // Ảnh: giữ alt text.
        replace("!\\[([^\\]]*)\\]\\([^)]*\\)", "$1")
        // Link: giữ chữ hiển thị.
        replace("\\[([^\\]]+)\\]\\([^)]*\\)", "$1")
        // Đậm / nghiêng / gạch ngang / code inline.
        replace("(\\*\\*|__)(.+?)\\1", "$2")
        replace("(\\*|_)(.+?)\\1", "$2")
        replace("`([^`]*)`", "$1")
        // Đầu đề, blockquote, gạch đầu dòng, số thứ tự, đường kẻ ngang.
        replace("(?m)^#{1,6}\\s+", "")
        replace("(?m)^>\\s?", "")
        replace("(?m)^\\s*[-*+]\\s+", "")
        replace("(?m)^\\s*\\d+[.)]\\s+", "")
        replace("(?m)^\\s*([-*_]{3,})\\s*$", "")
        return JSONValue.object([
            "result": .string(text.trimmingCharacters(in: .whitespacesAndNewlines))
        ]).displayText
    }
}

// MARK: - csv_to_json

struct CSVToJSONTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "csv_to_json",
        description: "Đọc CSV trên máy (hỗ trợ trường trích dấu nháy, dấu phân cách tuỳ chọn - mặc định dấu phẩy) và trả về mảng đối tượng JSON theo hàng tiêu đề đầu tiên, kèm số hàng/cột.",
        parameters: ExtraArgs.parametersSchema([
            "csv": .object(["type": .string("string"), "maxLength": .number(512 * 1024)]),
            "delimiter": .object(["type": .string("string"), "maxLength": .number(4), "default": .string(",")])
        ], required: ["csv"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["csv", "delimiter"])
        _ = try UtilityArgs.text(arguments, key: "csv", maximumBytes: 512 * 1_024)
        if let raw = try UtilityArgs.optionalText(arguments, key: "delimiter", maximumBytes: 4), raw.isEmpty {
            throw LocalToolError.invalidField(field: "delimiter", reason: "không được rỗng")
        }
    }

    func summary(arguments: [String: JSONValue]) -> String { "Đọc CSV thành JSON trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let csv = try UtilityArgs.text(arguments, key: "csv", maximumBytes: 512 * 1_024)
        let delimiterText = try UtilityArgs.optionalText(arguments, key: "delimiter", maximumBytes: 4) ?? ","
        let delimiter = delimiterText.first ?? ","
        let rows = Self.parse(csv, delimiter: delimiter)
        guard let headers = rows.first, !headers.isEmpty else {
            return JSONValue.object([
                "columns": .array([]),
                "row_count": .number(0),
                "rows": .array([])
            ]).displayText
        }
        var objects: [JSONValue] = []
        for row in rows.dropFirst() {
            var object: [String: JSONValue] = [:]
            for (index, header) in headers.enumerated() {
                let value = index < row.count ? row[index] : ""
                object[header] = .string(value)
            }
            objects.append(.object(object))
        }
        return JSONValue.object([
            "columns": .array(headers.map { .string($0) }),
            "row_count": .number(Double(objects.count)),
            "rows": .array(objects)
        ]).displayText
    }

    static func parse(_ csv: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = csv.makeIterator()
        func endField() {
            row.append(field)
            field = ""
        }
        func endRow() {
            endField()
            rows.append(row)
            row = []
        }
        while let character = iterator.next() {
            if inQuotes {
                if character == "\"" {
                    let following = iterator.next()
                    if following == "\"" {
                        field.append("\"")
                    } else {
                        inQuotes = false
                        if let following {
                            if following == delimiter {
                                endField()
                            } else if following == "\n" {
                                endRow()
                            } else if following != "\r" {
                                field.append(following)
                            }
                        }
                    }
                } else {
                    field.append(character)
                }
            } else if character == "\"" && field.isEmpty {
                inQuotes = true
            } else if character == delimiter {
                endField()
            } else if character == "\n" {
                endRow()
            } else if character != "\r" {
                field.append(character)
            }
        }
        if inQuotes || !field.isEmpty || !row.isEmpty {
            endRow()
        }
        return rows.filter { !($0.count == 1 && $0[0].isEmpty) }
    }
}

// MARK: - base_convert

struct BaseConvertTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "base_convert",
        description: "Đổi một số nguyên (kể cả rất lớn) giữa các hệ cơ số 2..36 trên máy. Tham số: value (chuỗi số), from_base (mặc định 10), to_base (mặc định 16).",
        parameters: ExtraArgs.parametersSchema([
            "value": .object(["type": .string("string"), "maxLength": .number(4096)]),
            "from_base": .object(["type": .string("integer"), "minimum": .number(2), "maximum": .number(36), "default": .number(10)]),
            "to_base": .object(["type": .string("integer"), "minimum": .number(2), "maximum": .number(36), "default": .number(16)])
        ], required: ["value"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["value", "from_base", "to_base"])
        _ = try UtilityArgs.text(arguments, key: "value", maximumBytes: 4096)
        _ = try UtilityArgs.integer(arguments, key: "from_base", default: 10, range: 2...36)
        _ = try UtilityArgs.integer(arguments, key: "to_base", default: 16, range: 2...36)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Đổi hệ cơ số trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let raw = try UtilityArgs.text(arguments, key: "value", maximumBytes: 4096)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fromBase = try UtilityArgs.integer(arguments, key: "from_base", default: 10, range: 2...36)
        let toBase = try UtilityArgs.integer(arguments, key: "to_base", default: 16, range: 2...36)
        var text = raw
        let negative = text.hasPrefix("-")
        if negative || text.hasPrefix("+") { text.removeFirst() }
        guard !text.isEmpty else {
            throw LocalToolError.invalidField(field: "value", reason: "giá trị rỗng")
        }
        let digitCharacters = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        func digitValue(_ character: Character) -> Int? {
            digitCharacters.firstIndex(of: character.lowercased().first ?? " ")
        }
        var digits: [Int] = [0]
        for character in text {
            guard let value = digitValue(character), value < fromBase else {
                throw LocalToolError.invalidField(field: "value", reason: "chữ số không hợp lệ cho hệ cơ số \(fromBase)")
            }
            var carry = value
            for index in digits.indices {
                let total = digits[index] * fromBase + carry
                digits[index] = total % toBase
                carry = total / toBase
            }
            while carry > 0 {
                digits.append(carry % toBase)
                carry /= toBase
            }
        }
        while digits.count > 1 && digits.last == 0 { digits.removeLast() }
        let rendered = (negative && digits != [0] ? "-" : "")
            + digits.reversed().map { digitCharacters[$0] }.map(String.init).joined()
        return JSONValue.object([
            "from_base": .number(Double(fromBase)),
            "to_base": .number(Double(toBase)),
            "result": .string(rendered)
        ]).displayText
    }
}

// MARK: - timestamp_tool

struct TimestampTool: LocalAgentTool {
    private static let operations: Set<String> = ["from_unix", "to_unix", "now"]

    let definition = ModelToolDefinition(
        name: "timestamp_tool",
        description: "Đổi mốc thời gian trên máy: from_unix (giây Unix -> ISO 8601 UTC + giờ địa phương), to_unix (ISO 8601 -> giây Unix), now (thời điểm hiện tại).",
        parameters: ExtraArgs.parametersSchema([
            "operation": .object(["type": .string("string"), "enum": .array([.string("from_unix"), .string("to_unix"), .string("now")])]),
            "value": .object(["type": .string("number")]),
            "iso": .object(["type": .string("string"), "maxLength": .number(64)])
        ], required: ["operation"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["operation", "value", "iso"])
        _ = try UtilityArgs.choice(arguments, key: "operation", default: "now", allowed: Self.operations)
        if arguments["value"] != nil { _ = try ExtraArgs.number(arguments, key: "value") }
        if arguments["iso"] != nil { _ = try UtilityArgs.text(arguments, key: "iso", maximumBytes: 64) }
    }

    func summary(arguments: [String: JSONValue]) -> String { "Đổi mốc thời gian trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let operation = try UtilityArgs.choice(arguments, key: "operation", default: "now", allowed: Self.operations)
        let date: Date
        switch operation {
        case "from_unix":
            date = Date(timeIntervalSince1970: try ExtraArgs.number(arguments, key: "value"))
        case "to_unix":
            let iso = try UtilityArgs.text(arguments, key: "iso", maximumBytes: 64)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            guard let parsed = formatter.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else {
                throw LocalToolError.invalidField(field: "iso", reason: "không phân tích được ISO 8601")
            }
            date = parsed
        default:
            date = Date()
        }
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let localFormatter = DateFormatter()
        localFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        localFormatter.locale = Locale(identifier: "vi_VN")
        return JSONValue.object([
            "unix": .number(date.timeIntervalSince1970),
            "iso8601_utc": .string(isoFormatter.string(from: date)),
            "local": .string(localFormatter.string(from: date)),
            "timezone": .string(TimeZone.current.identifier)
        ]).displayText
    }
}

// MARK: - color_convert

struct ColorConvertTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "color_convert",
        description: "Đổi màu sắc trên máy: nhập mã hex (#RRGGBB, #RGB) hoặc dạng \"r,g,b\"; trả về đủ hex, rgb và hsl.",
        parameters: ExtraArgs.parametersSchema([
            "color": .object(["type": .string("string"), "maxLength": .number(64)])
        ], required: ["color"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["color"])
        _ = try UtilityArgs.text(arguments, key: "color", maximumBytes: 64)
        _ = try Self.parse(try UtilityArgs.text(arguments, key: "color", maximumBytes: 64))
    }

    func summary(arguments: [String: JSONValue]) -> String { "Đổi màu hex/rgb/hsl trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let (red, green, blue) = try Self.parse(try UtilityArgs.text(arguments, key: "color", maximumBytes: 64))
        let (hue, saturation, lightness) = Self.hsl(red: red, green: green, blue: blue)
        func hexPair(_ value: Double) -> String {
            let clamped = min(255, max(0, Int(value.rounded())))
            return String(format: "%02X", clamped)
        }
        return JSONValue.object([
            "hex": .string("#\(hexPair(red))\(hexPair(green))\(hexPair(blue))"),
            "rgb": .object([
                "r": .number(min(255, max(0, red.rounded()))),
                "g": .number(min(255, max(0, green.rounded()))),
                "b": .number(min(255, max(0, blue.rounded())))
            ]),
            "hsl": .object([
                "h": .number(hue.rounded()),
                "s": .number((saturation * 100).rounded()),
                "l": .number((lightness * 100).rounded())
            ])
        ]).displayText
    }

    static func parse(_ raw: String) throws -> (Double, Double, Double) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") {
            var hex = String(text.dropFirst())
            if hex.count == 3 {
                hex = hex.map { "\($0)\($0)" }.joined()
            }
            guard hex.count == 6, let value = UInt64(hex, radix: 16) else {
                throw LocalToolError.invalidField(field: "color", reason: "mã hex không hợp lệ")
            }
            return (
                Double((value >> 16) & 0xFF),
                Double((value >> 8) & 0xFF),
                Double(value & 0xFF)
            )
        }
        let parts = text.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard parts.count == 3,
              let red = parts.first.flatMap({ Double($0) }),
              let green = parts.dropFirst().first.flatMap({ Double($0) }),
              let blue = parts.last.flatMap({ Double($0) }),
              (0...255).contains(red), (0...255).contains(green), (0...255).contains(blue) else {
            throw LocalToolError.invalidField(field: "color", reason: "định dạng không hợp lệ (dùng #RRGGBB hoặc r,g,b)")
        }
        return (red, green, blue)
    }

    static func hsl(red r: Double, green g: Double, blue b: Double) -> (Double, Double, Double) {
        let red = r / 255, green = g / 255, blue = b / 255
        let maxValue = max(red, green, blue)
        let minValue = min(red, green, blue)
        let lightness = (maxValue + minValue) / 2
        guard maxValue != minValue else { return (0, 0, lightness) }
        let delta = maxValue - minValue
        let saturation = lightness > 0.5
            ? delta / (2 - maxValue - minValue)
            : delta / (maxValue + minValue)
        var hue: Double
        switch maxValue {
        case red:
            hue = (green - blue) / delta + (green < blue ? 6 : 0)
        case green:
            hue = (blue - red) / delta + 2
        default:
            hue = (red - green) / delta + 4
        }
        return (hue * 60, saturation, lightness)
    }
}

// MARK: - unit_convert

struct UnitConvertTool: LocalAgentTool {
    private static let lengthFactors: [String: Double] = [
        "mm": 0.001, "cm": 0.01, "m": 1, "km": 1000,
        "in": 0.0254, "ft": 0.3048, "yd": 0.9144, "mi": 1609.344
    ]
    private static let massFactors: [String: Double] = [
        "mg": 0.000001, "g": 0.001, "kg": 1, "t": 1000,
        "oz": 0.028349523125, "lb": 0.45359237
    ]
    private static let dataFactors: [String: Double] = [
        "b": 1, "kb": 1024, "mb": 1024 * 1024, "gb": 1024 * 1024 * 1024, "tb": 1024.0 * 1024 * 1024 * 1024
    ]

    let definition = ModelToolDefinition(
        name: "unit_convert",
        description: "Đổi đơn vị trên máy. category: length (mm cm m km in ft yd mi), mass (mg g kg t oz lb), temperature (c f k), data (b kb mb gb tb, theo hệ 1024).",
        parameters: ExtraArgs.parametersSchema([
            "category": .object(["type": .string("string"), "enum": .array([.string("length"), .string("mass"), .string("temperature"), .string("data")])]),
            "value": .object(["type": .string("number")]),
            "from_unit": .object(["type": .string("string"), "maxLength": .number(8)]),
            "to_unit": .object(["type": .string("string"), "maxLength": .number(8)])
        ], required: ["category", "value", "from_unit", "to_unit"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["category", "value", "from_unit", "to_unit"])
        _ = try UtilityArgs.choice(arguments, key: "category", default: "length", allowed: ["length", "mass", "temperature", "data"])
        _ = try ExtraArgs.number(arguments, key: "value")
        _ = try UtilityArgs.text(arguments, key: "from_unit", maximumBytes: 8)
        _ = try UtilityArgs.text(arguments, key: "to_unit", maximumBytes: 8)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Đổi đơn vị đo trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let category = try UtilityArgs.choice(arguments, key: "category", default: "length", allowed: ["length", "mass", "temperature", "data"])
        let value = try ExtraArgs.number(arguments, key: "value")
        let from = try UtilityArgs.text(arguments, key: "from_unit", maximumBytes: 8).lowercased()
        let to = try UtilityArgs.text(arguments, key: "to_unit", maximumBytes: 8).lowercased()
        let result: Double
        if category == "temperature" {
            func toCelsius(_ v: Double, _ unit: String) throws -> Double {
                switch unit {
                case "c": return v
                case "f": return (v - 32) * 5 / 9
                case "k": return v - 273.15
                default: throw LocalToolError.invalidField(field: "from_unit", reason: "đơn vị nhiệt độ phải là c, f hoặc k")
                }
            }
            func fromCelsius(_ v: Double, _ unit: String) throws -> Double {
                switch unit {
                case "c": return v
                case "f": return v * 9 / 5 + 32
                case "k": return v + 273.15
                default: throw LocalToolError.invalidField(field: "to_unit", reason: "đơn vị nhiệt độ phải là c, f hoặc k")
                }
            }
            result = try fromCelsius(toCelsius(value, from), to)
        } else {
            let table: [String: Double]
            switch category {
            case "mass": table = Self.massFactors
            case "data": table = Self.dataFactors
            default: table = Self.lengthFactors
            }
            guard let fromFactor = table[from], let toFactor = table[to], toFactor != 0 else {
                throw LocalToolError.invalidField(field: "from_unit", reason: "đơn vị không thuộc nhóm \(category)")
            }
            result = value * fromFactor / toFactor
        }
        return JSONValue.object([
            "category": .string(category),
            "from_unit": .string(from),
            "to_unit": .string(to),
            "value": .number(value),
            "result": .number(result)
        ]).displayText
    }
}

// MARK: - password_generate

struct PasswordGenerateTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "password_generate",
        description: "Sinh mật khẩu ngẫu nhiên bền vững trên máy (độ dài 8...128, mặc định 20), có thể sinh nhiều chiếc và có/không ký tự đặc biệt.",
        parameters: ExtraArgs.parametersSchema([
            "length": .object(["type": .string("integer"), "minimum": .number(8), "maximum": .number(128), "default": .number(20)]),
            "count": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(20), "default": .number(1)]),
            "symbols": .object(["type": .string("boolean"), "default": .bool(true)])
        ])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["length", "count", "symbols"])
        _ = try UtilityArgs.integer(arguments, key: "length", default: 20, range: 8...128)
        _ = try UtilityArgs.integer(arguments, key: "count", default: 1, range: 1...20)
        _ = try ExtraArgs.flag(arguments, key: "symbols", default: true)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Sinh mật khẩu ngẫu nhiên trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let length = try UtilityArgs.integer(arguments, key: "length", default: 20, range: 8...128)
        let count = try UtilityArgs.integer(arguments, key: "count", default: 1, range: 1...20)
        let symbols = try ExtraArgs.flag(arguments, key: "symbols", default: true)
        var alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        if symbols { alphabet += Array("!@#$%^&*()-_=+[]{};:,.<>?") }
        var passwords: [String] = []
        for _ in 0..<count {
            var password = ""
            password.reserveCapacity(length)
            for _ in 0..<length {
                // SystemRandomNumberGenerator trên Apple dùng nguồn ngẫu nhiên
                // cấp hệ thống (arc4random) — đủ bền cho mật khẩu.
                let index = Int.random(in: 0..<alphabet.count)
                password.append(alphabet[index])
            }
            passwords.append(password)
        }
        return JSONValue.object([
            "count": .number(Double(count)),
            "length": .number(Double(length)),
            "passwords": .array(passwords.map { .string($0) })
        ]).displayText
    }
}

// MARK: - word_frequency

struct WordFrequencyTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "word_frequency",
        description: "Đếm tần suất từ trên máy: tách từ theo khoảng trắng/dấu câu, chuẩn hoá chữ thường, trả về các từ xuất hiện nhiều nhất.",
        parameters: ExtraArgs.parametersSchema([
            "text": .object(["type": .string("string"), "maxLength": .number(256 * 1024)]),
            "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(100), "default": .number(20)])
        ], required: ["text"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["text", "limit"])
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
        _ = try UtilityArgs.integer(arguments, key: "limit", default: 20, range: 1...100)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Đếm tần suất từ trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
        let limit = try UtilityArgs.integer(arguments, key: "limit", default: 20, range: 1...100)
        var counts: [String: Int] = [:]
        text.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "_") }.forEach { token in
            let word = String(token)
            guard word.count >= 2 else { return }
            counts[word, default: 0] += 1
        }
        let sorted = counts.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }
        return JSONValue.object([
            "total_unique": .number(Double(counts.count)),
            "top": .array(sorted.prefix(limit).map { word, count in
                .object(["word": .string(word), "count": .number(Double(count))])
            })
        ]).displayText
    }
}

// MARK: - extract_contacts

struct ExtractContactsTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "extract_contacts",
        description: "Trích từ văn bản trên máy: danh sách email, URL http/https và số điện thoại Việt Nam (dạng 0xxxxxxxxx hoặc +84...).",
        parameters: ExtraArgs.parametersSchema([
            "text": .object(["type": .string("string"), "maxLength": .number(256 * 1024)])
        ], required: ["text"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["text"])
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Trích email/URL/số điện thoại trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 256 * 1_024)
        func matches(_ pattern: String) -> [String] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
            let range = NSRange(text.startIndex..., in: text)
            var seen = Set<String>()
            var output: [String] = []
            for match in regex.matches(in: text, range: range) {
                guard let matchedRange = Range(match.range, in: text) else { continue }
                let value = String(text[matchedRange])
                if seen.insert(value).inserted { output.append(value) }
            }
            return output
        }
        let emails = matches("[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}")
        let urls = matches("https?://[^\\s\"'<>]+")
        var phones = matches("(?:\\+84|0)\\d{9}")
        for phone in matches("0\\d{2}[\\s.]\\d{3}[\\s.]\\d{3,4}") where !phones.contains(phone) {
            phones.append(phone)
        }
        return JSONValue.object([
            "emails": .array(emails.map { .string($0) }),
            "urls": .array(urls.map { .string($0) }),
            "phones": .array(phones.map { .string($0) })
        ]).displayText
    }
}

// MARK: - hex_codec

struct HexCodecTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "hex_codec",
        description: "Mã hoá/giải mã hex trên máy: encode chuyển văn bản UTF-8 thành chuỗi hex, decode chuyển chuỗi hex ngược lại thành văn bản.",
        parameters: ExtraArgs.parametersSchema([
            "operation": .object(["type": .string("string"), "enum": .array([.string("encode"), .string("decode")])]),
            "text": .object(["type": .string("string"), "maxLength": .number(128 * 1024)])
        ], required: ["operation", "text"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["operation", "text"])
        _ = try UtilityArgs.choice(arguments, key: "operation", default: "encode", allowed: ["encode", "decode"])
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 128 * 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Mã hoá/giải mã hex trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let operation = try UtilityArgs.choice(arguments, key: "operation", default: "encode", allowed: ["encode", "decode"])
        let text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 128 * 1_024)
        let result: String
        if operation == "encode" {
            result = text.utf8.map { String(format: "%02x", $0) }.joined()
        } else {
            let compact = text.filter { !$0.isWhitespace && $0 != ":" }
            guard compact.count.isMultiple(of: 2) else {
                throw LocalToolError.invalidField(field: "text", reason: "chuỗi hex phải có độ dài chẵn")
            }
            var bytes: [UInt8] = []
            var index = compact.startIndex
            while index < compact.endIndex {
                let next = compact.index(index, offsetBy: 2)
                guard let byte = UInt8(compact[index..<next], radix: 16) else {
                    throw LocalToolError.invalidField(field: "text", reason: "ký tự không phải hex")
                }
                bytes.append(byte)
                index = next
            }
            guard let decoded = String(bytes: bytes, encoding: .utf8) else {
                throw LocalToolError.invalidField(field: "text", reason: "dữ liệu hex không phải UTF-8 hợp lệ")
            }
            result = decoded
        }
        return JSONValue.object(["result": .string(result)]).displayText
    }
}

// MARK: - string_escape

struct StringEscapeTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "string_escape",
        description: "Thoát/giải thoát chuỗi trên máy: json_escape, json_unescape, shell_quote (đặt trong nháy đơn theo chuẩn POSIX).",
        parameters: ExtraArgs.parametersSchema([
            "operation": .object(["type": .string("string"), "enum": .array([.string("json_escape"), .string("json_unescape"), .string("shell_quote")])]),
            "text": .object(["type": .string("string"), "maxLength": .number(64 * 1024)])
        ], required: ["operation", "text"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["operation", "text"])
        _ = try UtilityArgs.choice(arguments, key: "operation", default: "json_escape", allowed: ["json_escape", "json_unescape", "shell_quote"])
        _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 64 * 1_024)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Thoát chuỗi trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let operation = try UtilityArgs.choice(arguments, key: "operation", default: "json_escape", allowed: ["json_escape", "json_unescape", "shell_quote"])
        let text = try UtilityArgs.text(arguments, key: "text", maximumBytes: 64 * 1_024)
        let result: String
        switch operation {
        case "json_escape":
            var escaped = text
            escaped = escaped.replacingOccurrences(of: "\\", with: "\\\\")
            escaped = escaped.replacingOccurrences(of: "\"", with: "\\\"")
            escaped = escaped.replacingOccurrences(of: "\n", with: "\\n")
            escaped = escaped.replacingOccurrences(of: "\r", with: "\\r")
            escaped = escaped.replacingOccurrences(of: "\t", with: "\\t")
            result = escaped
        case "json_unescape":
            let quoted = "\"" + text + "\""
            guard let data = quoted.data(using: .utf8),
                  let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
                  let string = value as? String else {
                throw LocalToolError.invalidField(field: "text", reason: "không giải thoát được chuỗi JSON")
            }
            result = string
        default:
            let safeCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_@%+=:,./-")
            if !text.isEmpty, text.unicodeScalars.allSatisfy({ safeCharacters.contains($0) }) {
                result = text
            } else {
                result = "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
            }
        }
        return JSONValue.object(["result": .string(result)]).displayText
    }
}

// MARK: - roman_numeral

struct RomanNumeralTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "roman_numeral",
        description: "Đổi số nguyên 1...3999 sang chữ số La Mã (to_roman) và ngược lại (from_roman), kiểm tra dạng chuẩn.",
        parameters: ExtraArgs.parametersSchema([
            "operation": .object(["type": .string("string"), "enum": .array([.string("to_roman"), .string("from_roman")])]),
            "value": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(3999)]),
            "text": .object(["type": .string("string"), "maxLength": .number(32)])
        ], required: ["operation"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["operation", "value", "text"])
        let operation = try UtilityArgs.choice(arguments, key: "operation", default: "to_roman", allowed: ["to_roman", "from_roman"])
        if operation == "to_roman" {
            _ = try UtilityArgs.integer(arguments, key: "value", default: 0, range: 1...3999)
        } else {
            _ = try UtilityArgs.text(arguments, key: "text", maximumBytes: 32)
        }
    }

    func summary(arguments: [String: JSONValue]) -> String { "Đổi số La Mã trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    private static let table: [(Int, String)] = [
        (1000, "M"), (900, "CM"), (500, "D"), (400, "CD"),
        (100, "C"), (90, "XC"), (50, "L"), (40, "XL"),
        (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")
    ]

    static func toRoman(_ value: Int) -> String {
        var remaining = value
        var result = ""
        for (amount, symbol) in table {
            while remaining >= amount {
                result += symbol
                remaining -= amount
            }
        }
        return result
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let operation = try UtilityArgs.choice(arguments, key: "operation", default: "to_roman", allowed: ["to_roman", "from_roman"])
        if operation == "to_roman" {
            let value = try UtilityArgs.integer(arguments, key: "value", default: 0, range: 1...3999)
            return JSONValue.object([
                "value": .number(Double(value)),
                "roman": .string(Self.toRoman(value))
            ]).displayText
        }
        let raw = try UtilityArgs.text(arguments, key: "text", maximumBytes: 32)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        let values: [Character: Int] = ["I": 1, "V": 5, "X": 10, "L": 50, "C": 100, "D": 500, "M": 1000]
        guard !raw.isEmpty, raw.allSatisfy({ values[$0] != nil }) else {
            throw LocalToolError.invalidField(field: "text", reason: "chỉ nhận các ký tự La Mã I V X L C D M")
        }
        var total = 0
        var previous = 0
        for character in raw.reversed() {
            let value = values[character] ?? 0
            if value < previous {
                total -= value
            } else {
                total += value
                previous = value
            }
        }
        guard (1...3999).contains(total), Self.toRoman(total) == raw else {
            throw LocalToolError.invalidField(field: "text", reason: "dạng La Mã không chuẩn")
        }
        return JSONValue.object([
            "roman": .string(raw),
            "value": .number(Double(total))
        ]).displayText
    }
}

// MARK: - jwt_decode

struct JWTDecodeTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "jwt_decode",
        description: "Giải mã JWT trên máy (chỉ đọc header/payload, KHÔNG xác thực chữ ký): trả về JSON của header và payload kèm thời hạn exp/iat nếu có.",
        parameters: ExtraArgs.parametersSchema([
            "token": .object(["type": .string("string"), "maxLength": .number(8192)])
        ], required: ["token"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["token"])
        _ = try UtilityArgs.text(arguments, key: "token", maximumBytes: 8192)
    }

    func summary(arguments: [String: JSONValue]) -> String { "Giải mã JWT trên máy (không xác thực)" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let token = try UtilityArgs.text(arguments, key: "token", maximumBytes: 8192)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2 else {
            throw LocalToolError.invalidField(field: "token", reason: "không phải định dạng JWT (thiếu dấu chấm phân tách)")
        }
        func decodePart(_ part: Substring) throws -> JSONValue {
            var base64 = String(part).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            while base64.count % 4 != 0 { base64.append("=") }
            guard let data = Data(base64Encoded: base64),
                  let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
                throw LocalToolError.invalidField(field: "token", reason: "một phần của JWT không giải mã được")
            }
            return extraJSONValue(from: object)
        }
        return JSONValue.object([
            "header": try decodePart(parts[0]),
            "payload": try decodePart(parts[1]),
            "signature_present": .bool(parts.count > 2 && !parts[2].isEmpty),
            "note": .string("Chỉ giải mã để đọc, không xác thực chữ ký.")
        ]).displayText
    }
}

// MARK: - semver_tool

struct SemverTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "semver_tool",
        description: "So sánh hai phiên bản semver (compare -> -1/0/1 theo chuẩn SemVer) hoặc tăng phiên bản (bump major/minor/patch, bỏ hậu tố tiền phát hành).",
        parameters: ExtraArgs.parametersSchema([
            "operation": .object(["type": .string("string"), "enum": .array([.string("compare"), .string("bump")])]),
            "version": .object(["type": .string("string"), "maxLength": .number(128)]),
            "other": .object(["type": .string("string"), "maxLength": .number(128)]),
            "level": .object(["type": .string("string"), "enum": .array([.string("major"), .string("minor"), .string("patch")])])
        ], required: ["operation", "version"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["operation", "version", "other", "level"])
        let operation = try UtilityArgs.choice(arguments, key: "operation", default: "compare", allowed: ["compare", "bump"])
        let version = try UtilityArgs.text(arguments, key: "version", maximumBytes: 128)
        _ = try Self.parse(version)
        if operation == "compare" {
            let other = try UtilityArgs.text(arguments, key: "other", maximumBytes: 128)
            _ = try Self.parse(other)
        } else {
            _ = try UtilityArgs.choice(arguments, key: "level", default: "patch", allowed: ["major", "minor", "patch"])
        }
    }

    func summary(arguments: [String: JSONValue]) -> String { "Xử lý phiên bản semver trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    struct Parsed {
        var core: [Int]
        var prerelease: [String]
    }

    static func parse(_ raw: String) throws -> Parsed {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        let withoutBuild = text.split(separator: "+", maxSplits: 1).first.map(String.init) ?? text
        let corePart: String
        var prerelease: [String] = []
        if let dash = withoutBuild.firstIndex(of: "-") {
            corePart = String(withoutBuild[..<dash])
            let pre = withoutBuild[withoutBuild.index(after: dash)...]
            prerelease = pre.split(separator: ".").map(String.init)
            guard !prerelease.isEmpty, prerelease.allSatisfy({ !$0.isEmpty }) else {
                throw LocalToolError.invalidField(field: "version", reason: "hậu tố tiền phát hành không hợp lệ")
            }
        } else {
            corePart = withoutBuild
        }
        let coreStrings = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard coreStrings.count == 3 else {
            throw LocalToolError.invalidField(field: "version", reason: "phiên bản phải có đủ major.minor.patch")
        }
        var core: [Int] = []
        for piece in coreStrings {
            guard let value = Int(piece), value >= 0,
                  piece.allSatisfy({ $0.isNumber }),
                  !(piece.count > 1 && piece.hasPrefix("0")) else {
                throw LocalToolError.invalidField(field: "version", reason: "thành phần phiên bản không hợp lệ")
            }
            core.append(value)
        }
        return Parsed(core: core, prerelease: prerelease)
    }

    static func compare(_ lhs: Parsed, _ rhs: Parsed) -> Int {
        for index in 0..<3 where lhs.core[index] != rhs.core[index] {
            return lhs.core[index] < rhs.core[index] ? -1 : 1
        }
        if lhs.prerelease.isEmpty && rhs.prerelease.isEmpty { return 0 }
        if lhs.prerelease.isEmpty { return 1 }
        if rhs.prerelease.isEmpty { return -1 }
        for index in 0..<min(lhs.prerelease.count, rhs.prerelease.count) {
            let left = lhs.prerelease[index], right = rhs.prerelease[index]
            if left == right { continue }
            let leftNumber = Int(left), rightNumber = Int(right)
            if let leftNumber, let rightNumber {
                return leftNumber < rightNumber ? -1 : 1
            }
            if leftNumber != nil { return -1 }
            if rightNumber != nil { return 1 }
            return left < right ? -1 : 1
        }
        if lhs.prerelease.count == rhs.prerelease.count { return 0 }
        return lhs.prerelease.count < rhs.prerelease.count ? -1 : 1
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let operation = try UtilityArgs.choice(arguments, key: "operation", default: "compare", allowed: ["compare", "bump"])
        let versionText = try UtilityArgs.text(arguments, key: "version", maximumBytes: 128)
        let version = try Self.parse(versionText)
        if operation == "compare" {
            let otherText = try UtilityArgs.text(arguments, key: "other", maximumBytes: 128)
            let other = try Self.parse(otherText)
            let comparison = Self.compare(version, other)
            let relation = comparison < 0 ? "<" : (comparison > 0 ? ">" : "=")
            return JSONValue.object([
                "version": .string(versionText),
                "other": .string(otherText),
                "comparison": .number(Double(comparison)),
                "relation": .string(relation)
            ]).displayText
        }
        let level = try UtilityArgs.choice(arguments, key: "level", default: "patch", allowed: ["major", "minor", "patch"])
        var core = version.core
        switch level {
        case "major":
            core = [core[0] + 1, 0, 0]
        case "minor":
            core = [core[0], core[1] + 1, 0]
        default:
            core = [core[0], core[1], core[2] + 1]
        }
        return JSONValue.object([
            "version": .string(versionText),
            "level": .string(level),
            "result": .string(core.map(String.init).joined(separator: "."))
        ]).displayText
    }
}

// MARK: - device_info

struct DeviceInfoTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "device_info",
        description: "Đọc thông tin thiết bị trên máy: kiểu máy, phiên bản iOS, bộ nhớ RAM, số nhân CPU, dung lượng đĩa trống/tổng và mức pin hiện tại.",
        parameters: ExtraArgs.parametersSchema([:])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys([])
    }

    func summary(arguments: [String: JSONValue]) -> String { "Đọc thông tin thiết bị trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        var object: [String: JSONValue] = [
            "processor_count": .number(Double(ProcessInfo.processInfo.processorCount)),
            "physical_memory_mb": .number(Double(ProcessInfo.processInfo.physicalMemory) / 1_048_576),
            "operating_system": .string(ProcessInfo.processInfo.operatingSystemVersionString)
        ]
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        if let total = (attributes?[.systemSize] as? NSNumber)?.doubleValue {
            object["disk_total_mb"] = .number(total / 1_048_576)
        }
        if let free = (attributes?[.systemFreeSize] as? NSNumber)?.doubleValue {
            object["disk_free_mb"] = .number(free / 1_048_576)
        }
#if os(iOS)
        let deviceValues: [String: JSONValue] = await MainActor.run {
            let device = UIDevice.current
            var values: [String: JSONValue] = [
                "model": .string(device.model),
                "name": .string(device.name),
                "system_name": .string(device.systemName),
                "system_version": .string(device.systemVersion)
            ]
            let wasMonitoring = device.isBatteryMonitoringEnabled
            device.isBatteryMonitoringEnabled = true
            let level = device.batteryLevel
            device.isBatteryMonitoringEnabled = wasMonitoring
            values["battery_level_percent"] = level >= 0 ? .number(Double(level) * 100) : .null
            switch device.batteryState {
            case .charging: values["battery_state"] = .string("charging")
            case .full: values["battery_state"] = .string("full")
            case .unplugged: values["battery_state"] = .string("discharging")
            @unknown default: values["battery_state"] = .null
            }
            return values
        }
        for (key, value) in deviceValues { object[key] = value }
#endif
        return JSONValue.object(object).displayText
    }
}

// MARK: - cron_next

struct CronNextTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "cron_next",
        description: "Tính các mốc chạy tiếp theo của một biểu thức cron 5 trường (phút giờ ngày tháng thứ-trong-tuần; hỗ trợ *, danh sách, khoảng a-b và bước /n). Tuỳ chọn from_iso để tính từ một mốc ISO 8601.",
        parameters: ExtraArgs.parametersSchema([
            "expression": .object(["type": .string("string"), "maxLength": .number(256)]),
            "count": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(20), "default": .number(5)]),
            "from_iso": .object(["type": .string("string"), "maxLength": .number(64)])
        ], required: ["expression"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["expression", "count", "from_iso"])
        let expression = try UtilityArgs.text(arguments, key: "expression", maximumBytes: 256)
        _ = try Self.parse(expression)
        _ = try UtilityArgs.integer(arguments, key: "count", default: 5, range: 1...20)
        if arguments["from_iso"] != nil {
            _ = try UtilityArgs.text(arguments, key: "from_iso", maximumBytes: 64)
        }
    }

    func summary(arguments: [String: JSONValue]) -> String { "Tính mốc chạy cron tiếp theo trên máy" }
    func isConcurrencySafe(arguments: [String: JSONValue]) throws -> Bool { true }

    struct Schedule {
        var minutes: Set<Int>
        var hours: Set<Int>
        var daysOfMonth: Set<Int>
        var months: Set<Int>
        var daysOfWeek: Set<Int>
        var domRestricted: Bool
        var dowRestricted: Bool
    }

    static func parseField(_ spec: String, range: ClosedRange<Int>) throws -> Set<Int> {
        var values = Set<Int>()
        for part in spec.split(separator: ",", omittingEmptySubsequences: false) {
            guard !part.isEmpty else {
                throw LocalToolError.invalidField(field: "expression", reason: "trường cron rỗng")
            }
            let stepParts = part.split(separator: "/", omittingEmptySubsequences: false)
            guard stepParts.count <= 2 else {
                throw LocalToolError.invalidField(field: "expression", reason: "không phân tích được trường cron")
            }
            let step = stepParts.count == 2 ? Int(stepParts[1]) : 1
            guard let step, step >= 1 else {
                throw LocalToolError.invalidField(field: "expression", reason: "bước nhảy cron không hợp lệ")
            }
            let base = stepParts[0]
            let bounds: (Int, Int)
            if base == "*" {
                bounds = (range.lowerBound, range.upperBound)
            } else if let dash = base.firstIndex(of: "-") {
                let lowText = base[..<dash]
                let highText = base[base.index(after: dash)...]
                guard let low = Int(lowText), let high = Int(highText), low <= high,
                      range.contains(low), range.contains(high) else {
                    throw LocalToolError.invalidField(field: "expression", reason: "khoảng cron không hợp lệ")
                }
                bounds = (low, high)
            } else {
                guard let single = Int(base), range.contains(single) else {
                    throw LocalToolError.invalidField(field: "expression", reason: "giá trị cron εκτός khoảng cho phép")
                }
                bounds = (single, single)
            }
            var value = bounds.0
            while value <= bounds.1 {
                values.insert(value)
                value += step
            }
        }
        guard !values.isEmpty else {
            throw LocalToolError.invalidField(field: "expression", reason: "trường cron rỗng")
        }
        return values
    }

    static func parse(_ expression: String) throws -> Schedule {
        let fields = expression.split(whereSeparator: \.isWhitespace)
        guard fields.count == 5 else {
            throw LocalToolError.invalidField(field: "expression", reason: "cron cần đúng 5 trường: phút giờ ngày tháng thứ")
        }
        var daysOfWeek = try parseField(String(fields[4]), range: 0...7)
        if daysOfWeek.contains(7) {
            daysOfWeek.remove(7)
            daysOfWeek.insert(0)
        }
        return Schedule(
            minutes: try parseField(String(fields[0]), range: 0...59),
            hours: try parseField(String(fields[1]), range: 0...23),
            daysOfMonth: try parseField(String(fields[2]), range: 1...31),
            months: try parseField(String(fields[3]), range: 1...12),
            daysOfWeek: daysOfWeek,
            domRestricted: fields[2] != "*",
            dowRestricted: fields[4] != "*"
        )
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let expression = try UtilityArgs.text(arguments, key: "expression", maximumBytes: 256)
        let count = try UtilityArgs.integer(arguments, key: "count", default: 5, range: 1...20)
        let schedule = try Self.parse(expression)
        let calendar = Calendar(identifier: .gregorian)
        var cursor: Date
        if let raw = arguments["from_iso"] {
            guard case let .string(iso) = raw else {
                throw LocalToolError.invalidField(field: "from_iso", reason: "phải là chuỗi ISO 8601")
            }
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            guard let parsed = formatter.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else {
                throw LocalToolError.invalidField(field: "from_iso", reason: "không phân tích được ISO 8601")
            }
            cursor = parsed
        } else {
            cursor = Date()
        }
        // Bắt đầu từ phút kế tiếp.
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: cursor)
        components.second = 0
        guard var candidate = calendar.date(from: components) else {
            throw LocalToolError.invalidField(field: "expression", reason: "không xác định được mốc bắt đầu")
        }
        candidate = candidate.addingTimeInterval(60)

        let outputFormatter = ISO8601DateFormatter()
        outputFormatter.formatOptions = [.withInternetDateTime]
        var results: [String] = []
        var iterations = 0
        let maximumIterations = 60 * 24 * 366 * 4
        while results.count < count, iterations < maximumIterations {
            iterations += 1
            let parts = calendar.dateComponents([.minute, .hour, .day, .month, .weekday], from: candidate)
            let minuteOK = parts.minute.map(schedule.minutes.contains) ?? false
            let hourOK = parts.hour.map(schedule.hours.contains) ?? false
            let monthOK = parts.month.map(schedule.months.contains) ?? false
            let domOK = parts.day.map(schedule.daysOfMonth.contains) ?? false
            let dowValue = (parts.weekday ?? 0) - 1  // Chủ Nhật = 0
            let dowOK = schedule.daysOfWeek.contains(dowValue)
            let dayOK: Bool
            if schedule.domRestricted && schedule.dowRestricted {
                dayOK = domOK || dowOK
            } else {
                dayOK = domOK && dowOK
            }
            if minuteOK && hourOK && monthOK && dayOK {
                results.append(outputFormatter.string(from: candidate))
            }
            candidate = candidate.addingTimeInterval(60)
        }
        return JSONValue.object([
            "expression": .string(expression),
            "count": .number(Double(results.count)),
            "next": .array(results.map { .string($0) }),
            "timezone": .string(TimeZone.current.identifier)
        ]).displayText
    }
}
