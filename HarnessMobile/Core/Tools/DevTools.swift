import CryptoKit
import Foundation

#if os(iOS)
import UIKit
#endif

// MARK: - Toolkit registry

/// Dev-oriented local tools: Mach-O inspection (reverse engineering aid),
/// data decoding, source scanning, Theos packaging (deb/ipa/dylib) inside
/// iSH, and shared app-group I/O. Everything runs on-device; no remote
/// execution primitive is used.
enum DevToolKit {
    static let approvedNames: Set<String> = [
        "macho_inspect", "decode_data", "hash_data", "source_scan",
        "theos_install", "theos_scaffold", "theos_build", "theos_package",
        "app_group_list", "app_group_read", "app_group_write"
    ]

    static func makeTools(store: WorkspaceStore) -> [any LocalAgentTool] {
        [
            MachOInspectTool(store: store),
            DecodeDataTool(),
            HashDataTool(),
            SourceScanTool(store: store),
            TheosInstallTool(store: store),
            TheosScaffoldTool(store: store),
            TheosBuildTool(store: store),
            TheosPackageTool(store: store),
            AppGroupListTool(),
            AppGroupReadTool(),
            AppGroupWriteTool()
        ]
    }
}

// MARK: - Shared helpers

private enum DevToolError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        if case let .invalid(message) = self { return message }
        return "Lỗi công cụ dev"
    }
}

private func devString(_ arguments: [String: JSONValue], _ key: String, maximumBytes: Int = 4096) throws -> String {
    try arguments.requiredString(key, maximumUTF8Bytes: maximumBytes)
}

private extension JSONValue {
    var numberValue: Double? {
        guard case let .number(value) = self else { return nil }
        return value
    }
}

private func devObject(_ properties: [String: JSONValue], required: [String]) -> JSONValue {
    .object([
        "type": .string("object"),
        "properties": .object(properties),
        "required": .array(required.map { .string($0) }),
        "additionalProperties": .bool(false)
    ])
}

// MARK: - Mach-O inspect (reverse engineering aid, on-device parser)

/// Parses a Mach-O (thin or fat) file from the workspace and reports
/// architectures, load commands, segments, imported dylibs, symbol table
/// size, entry point and UUID — a first-pass static analysis tool.
struct MachOInspectTool: LocalAgentTool {
    let store: WorkspaceStore

    let definition = ModelToolDefinition(
        name: "macho_inspect",
        description: "Đọc cấu trúc Mach-O của một tệp nhị phân iOS/macOS trong workspace (fat/thin, kiến trúc, load commands, segments, dylib liên kết, số symbol, entry point, UUID) để phân tích đảo ngược trên máy.",
        parameters: devObject([
            "path": .object(["type": .string("string"), "description": .string("Đường dẫn tương đối trong workspace, vd: tweaks/Tweak.dylib")])
        ], required: ["path"])
    )
    let risk: ToolRisk = .sensitiveRead

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["path"])
        _ = try devString(arguments, "path", maximumBytes: 1024)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Đọc cấu trúc Mach-O của \(arguments["path"]?.stringValue ?? "")"
    }

    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        let path = try devString(arguments, "path", maximumBytes: 1024)
        return ["workspace:file:\(path)"]
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let path = try devString(arguments, "path", maximumBytes: 1024)
        let data = try await store.readWorkspaceBytes(path: path, maximumBytes: 64 * 1024 * 1024)
        let report = MachOParser.inspect(data)
        return report
    }
}

enum MachOParser {
    private static let magic32LE: UInt32 = 0xfeedface
    private static let magic64LE: UInt32 = 0xfeedfacf
    private static let magic32BE: UInt32 = 0xcefaedfe
    private static let magic64BE: UInt32 = 0xcffaedfe
    private static let fatMagic: UInt32 = 0xcafebabe
    private static let fatMagic64: UInt32 = 0xcafebabf

    static func inspect(_ data: Data) -> String {
        guard data.count >= 8 else { return "Tệp quá nhỏ để là Mach-O." }
        let magic = data.withUnsafeBytes { $0.load(fromByteOffset: 0, as: UInt32.self).bigEndian }
        var lines: [String] = []
        if magic == fatMagic || magic == fatMagic64 {
            let is64 = magic == fatMagic64
            let count = Int(data.withUnsafeBytes { UInt32(bigEndian: $0.load(fromByteOffset: 4, as: UInt32.self)) })
            lines.append("Fat binary: \(count) lát cắt")
            let archSize = is64 ? 32 : 20
            for index in 0..<min(count, 8) {
                let base = 8 + index * archSize
                guard data.count >= base + archSize else { break }
                let offset = UInt32(bigEndian: data.withUnsafeBytes { $0.load(fromByteOffset: base + (is64 ? 8 : 8), as: UInt32.self) })
                let size = UInt32(bigEndian: data.withUnsafeBytes { $0.load(fromByteOffset: base + (is64 ? 12 : 12), as: UInt32.self) })
                let slice = data.subdata(in: Int(offset)..<min(Int(offset + size), data.count))
                lines.append("--- Lát #\(index) (offset \(offset), \(size) byte) ---")
                lines.append(contentsOf: parseThin(slice))
            }
        } else {
            lines.append(contentsOf: parseThin(data))
        }
        return lines.joined(separator: "\n")
    }

    private static func parseThin(_ data: Data) -> [String] {
        guard data.count >= 28 else { return ["Không đủ dữ liệu header."] }
        let rawMagic = data.withUnsafeBytes { $0.load(fromByteOffset: 0, as: UInt32.self) }
        let is64: Bool
        let bigEndian: Bool
        switch rawMagic {
        case magic64LE.bigEndian, magic64BE: is64 = true; bigEndian = rawMagic == magic64BE
        case magic32LE.bigEndian, magic32BE: is64 = false; bigEndian = rawMagic == magic32BE
        default: return ["Không phải Mach-O (magic=\(String(format: "0x%08x", rawMagic))]."]
        }
        func u32(_ offset: Int) -> UInt32 {
            data.withUnsafeBytes { raw in
                let value = raw.load(fromByteOffset: offset, as: UInt32.self)
                return bigEndian ? UInt32(bigEndian: value) : value
            }
        }
        let cputype = u32(4)
        let filetype = u32(12)
        let ncmds = u32(16)
        var lines = [
            "Mach-O \(is64 ? "64-bit" : "32-bit") \(bigEndian ? "BE" : "LE")",
            "CPU: \(cpuName(cputype)) (0x\(String(format: "%x", cputype)))",
            "Filetype: \(filetypeName(filetype)) (\(filetype))",
            "Số load command: \(ncmds)"
        ]
        var offset = is64 ? 32 : 28
        var segments: [String] = []
        var dylibs: [String] = []
        var symtab: String?
        var entrypoint: String?
        var uuidString: String?
        var minOS: String?
        var commandIndex = 0
        while commandIndex < ncmds, offset + 8 <= data.count {
            let cmd = u32(offset)
            let cmdsize = u32(offset + 4)
            guard cmdsize >= 8, offset + Int(cmdsize) <= data.count else { break }
            switch cmd {
            case 0x19: // LC_SEGMENT_64
                let name = data.subdata(in: offset + 8..<offset + 24).withUnsafeBytes {
                    String(bytes: $0, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }
                segments.append(name)
            case 0x1: // LC_SEGMENT
                let name = data.subdata(in: offset + 8..<offset + 24).withUnsafeBytes {
                    String(bytes: $0, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }
                segments.append(name)
            case 0xC: // LC_LOAD_DYLIB
                if let name = loadCommandString(data, offset: offset, pathOffset: 24) {
                    dylibs.append(name)
                }
            case 0x2: // LC_SYMTAB
                let nsyms = u32(offset + 16)
                symtab = "\(nsyms) symbol"
            case 0x28 | 0x80000000: // LC_MAIN
                entrypoint = "0x\(String(format: "%llx", UInt64(u32(offset + 8))))"
            case 0x1B: // LC_UUID
                let uuidData = data.subdata(in: offset + 8..<offset + 24)
                uuidString = uuidData.map { String(format: "%02x", $0) }.joined().uppercased()
                if uuidString?.count == 32 {
                    uuidString = "\(uuidString!.prefix(8))-\(uuidString!.dropFirst(8).prefix(4))-\(uuidString!.dropFirst(12).prefix(4))-\(uuidString!.dropFirst(16).prefix(4))-\(uuidString!.dropFirst(20))"
                }
            case 0x32: // LC_BUILD_VERSION
                let platform = u32(offset + 8)
                let minosRaw = u32(offset + 12)
                minOS = "platform \(platform), minOS \(versionString(minosRaw))"
            case 0x29: // LC_VERSION_MIN_MACOSX etc
                minOS = "minOS \(versionString(u32(offset + 8)))"
            default:
                break
            }
            offset += Int(cmdsize)
            commandIndex += 1
        }
        if !segments.isEmpty { lines.append("Segments: \(segments.joined(separator: ", "))") }
        if let symtab { lines.append("Symtab: \(symtab)") }
        if let entrypoint { lines.append("Entry point (LC_MAIN): \(entrypoint)") }
        if let uuidString { lines.append("UUID: \(uuidString)") }
        if let minOS { lines.append(minOS) }
        if !dylibs.isEmpty {
            lines.append("Dylib liên kết (\(dylibs.count), hiện tối đa 24):")
            lines.append(contentsOf: dylibs.prefix(24).map { "  - \($0)" })
        }
        return lines
    }

    private static func loadCommandString(_ data: Data, offset: Int, pathOffset: Int) -> String? {
        let start = offset + pathOffset
        guard start < data.count else { return nil }
        let end = data[start...].firstIndex(of: 0) ?? data.count
        return String(data: data.subdata(in: start..<min(Int(end), data.count)), encoding: .utf8)
    }

    private static func cpuName(_ type: UInt32) -> String {
        switch type {
        case 0x0100000C: return "arm64"
        case 0x0000000C: return "arm"
        case 0x01000007: return "x86_64"
        case 0x00000007: return "x86"
        default: return "khác"
        }
    }

    private static func filetypeName(_ type: UInt32) -> String {
        switch type {
        case 1: return "object"
        case 2: return "executable"
        case 5: return "dylib"
        case 6: return "dylinker"
        case 7: return "bundle"
        case 8: return "dylib stub"
        case 0xA: return "dsym"
        default: return "type \(type)"
        }
    }

    private static func versionString(_ raw: UInt32) -> String {
        let major = raw >> 16
        let minor = (raw >> 8) & 0xFF
        let patch = raw & 0xFF
        return "\(major).\(minor).\(patch)"
    }
}

private extension String {
    var whitespacesAndNewlinesAndZeros: CharacterSet {
        var set = CharacterSet.whitespacesAndNewlines
        set.insert(charactersIn: "\0")
        return set
    }
}

// MARK: - decode_data / hash_data

struct DecodeDataTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "decode_data",
        description: "Giải mã dữ liệu trên máy: base64, base32, hex, URL-encode, ROT13, đảo chuỗi, hoặc giải mã JWT (header/payload JSON). Không cần mạng.",
        parameters: devObject([
            "mode": .object(["type": .string("string"), "enum": .array([.string("base64"), .string("base32"), .string("hex"), .string("url"), .string("rot13"), .string("reverse"), .string("jwt")])]),
            "input": .object(["type": .string("string"), "maxLength": .number(256 * 1024)])
        ], required: ["mode", "input"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["mode", "input"])
        _ = try devString(arguments, "mode", maximumBytes: 32)
        _ = try devString(arguments, "input", maximumBytes: 256 * 1024)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Giải mã \(arguments["mode"]?.stringValue ?? "") \(arguments["input"]?.stringValue?.count ?? 0) ký tự"
    }

    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        return ["tool"]
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let mode = try devString(arguments, "mode", maximumBytes: 32)
        let input = try devString(arguments, "input", maximumBytes: 256 * 1024)
        var result: String
        switch mode {
        case "base64":
            guard let data = Data(base64Encoded: input.replacingOccurrences(of: " ", with: "")),
                  let text = String(data: data, encoding: .utf8) else {
                throw DevToolError.invalid("Không giải mã base64 được (có thể là base64url hoặc dữ liệu nhị phân).")
            }
            result = text
        case "base32":
            result = String(decoding: Data(base32Encoded: input.uppercased()) ?? Data(), as: UTF8.self)
        case "hex":
            let cleaned = input.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "0x", with: "")
            var bytes = Data()
            var index = cleaned.startIndex
            while index < cleaned.endIndex {
                let next = cleaned.index(index, offsetBy: 2, limitedBy: cleaned.endIndex) ?? cleaned.endIndex
                let byte = cleaned[index..<next]
                if let value = UInt8(byte, radix: 16) { bytes.append(value) }
                index = next
            }
            result = String(decoding: bytes, as: UTF8.self)
        case "url":
            result = input.removingPercentEncoding ?? input
        case "rot13":
            result = input.rot13()
        case "reverse":
            result = String(input.reversed())
        case "jwt":
            let parts = input.split(separator: ".")
            guard parts.count >= 2 else { throw DevToolError.invalid("JWT cần có ít nhất 2 phần (header.payload).") }
            func decodePart(_ part: Substring) -> String {
                var base64 = String(part).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
                while base64.count % 4 != 0 { base64 += "=" }
                guard let data = Data(base64Encoded: base64),
                      let text = String(data: data, encoding: .utf8) else { return "(không giải mã được)" }
                return text
            }
            result = "HEADER:\n\(prettyJSON(decodePart(parts[0])))\n\nPAYLOAD:\n\(prettyJSON(decodePart(parts[1])))"
            if parts.count >= 3 { result += "\n\nSIGNATURE (base64url, \(parts[2].count) ký tự): \(parts[2])" }
        default:
            throw DevToolError.invalid("Mode không hỗ trợ: \(mode)")
        }
        let bounded = String(result.prefix(16_000))
        return JSONValue.object([
            "mode": .string(mode),
            "output": .string(bounded),
            "truncated": .bool(result.count > 16_000)
        ]).displayText
    }

    private func prettyJSON(_ text: String) -> String {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let out = String(data: pretty, encoding: .utf8) else { return text }
        return out
    }
}

private extension String {
    func rot13() -> String {
        map { char -> Character in
            switch char {
            case "a"..."m": return Character(UnicodeScalar(char.asciiValue! + 13))
            case "n"..."z": return Character(UnicodeScalar(char.asciiValue! - 13))
            case "A"..."M": return Character(UnicodeScalar(char.asciiValue! + 13))
            case "N"..."Z": return Character(UnicodeScalar(char.asciiValue! - 13))
            default: return char
            }
        }.reduce(into: "") { $0.append($1) }
    }
}

private extension Data {
    init?(base32Encoded string: String) {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var bits = 0
        var value: UInt32 = 0
        var output = Data()
        for char in string.uppercased() {
            guard let index = alphabet.firstIndex(of: char) else { continue }
            value = (value << 5) | UInt32(index)
            bits += 5
            if bits >= 8 {
                bits -= 8
                output.append(UInt8((value >> UInt32(bits)) & 0xFF))
            }
        }
        self = output
    }
}

struct HashDataTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "hash_data",
        description: "Băm hoặc nhận dạng hash trên máy: tính md5/sha1/sha256/sha512 của chuỗi/file, hoặc đoán loại hash từ độ dài (32=md5, 40=sha1, 64=sha256, 128=sha512...).",
        parameters: devObject([
            "action": .object(["type": .string("string"), "enum": .array([.string("hash"), .string("identify")])]),
            "algorithm": .object(["type": .string("string"), "enum": .array([.string("md5"), .string("sha1"), .string("sha256"), .string("sha512")])]),
            "input": .object(["type": .string("string"), "maxLength": .number(1024 * 1024)])
        ], required: ["action", "input"])
    )
    let risk: ToolRisk = .pure

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["action", "algorithm", "input"])
        _ = try devString(arguments, "action", maximumBytes: 32)
        _ = try devString(arguments, "input", maximumBytes: 1024 * 1024)
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "\(arguments["action"]?.stringValue ?? "hash") dữ liệu"
    }

    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        return ["tool"]
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let action = try devString(arguments, "action", maximumBytes: 32)
        let input = try devString(arguments, "input", maximumBytes: 1024 * 1024)
        if action == "identify" {
            let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let guess: String
            switch cleaned.count {
            case 32: guess = "md5 (có thể)"
            case 40: guess = "sha1 (có thể)"
            case 64: guess = "sha256 (có thể)"
            case 128: guess = "sha512 (có thể)"
            case 8: guess = "crc32 (có thể)"
            default: guess = "không rõ — độ dài \(cleaned.count) không khớp hash phổ biến"
            }
            return JSONValue.object(["inputLength": .number(Double(cleaned.count)), "likely": .string(guess)]).displayText
        }
        let algorithm = arguments["algorithm"]?.stringValue ?? "sha256"
        let data = Data(input.utf8)
        let digest: String
        switch algorithm {
        case "md5": digest = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
        case "sha1": digest = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
        case "sha256": digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        case "sha512": digest = SHA512.hash(data: data).map { String(format: "%02x", $0) }.joined()
        default: throw DevToolError.invalid("Thuật toán không hỗ trợ: \(algorithm)")
        }
        return JSONValue.object([
            "algorithm": .string(algorithm),
            "digest": .string(digest),
            "inputBytes": .number(Double(data.count))
        ]).displayText
    }
}

// MARK: - source_scan

/// Quick source-code reader: walks a workspace directory and extracts
/// top-level symbols (functions/classes/structs/…) per language so the agent
/// can map a codebase without dumping every file into the context.
struct SourceScanTool: LocalAgentTool {
    let store: WorkspaceStore

    let definition = ModelToolDefinition(
        name: "source_scan",
        description: "Quét nhanh mã nguồn trong workspace: liệt kê các file mã nguồn và trích các symbol cấp cao nhất (func/class/struct/enum/def/function/export) theo ngôn ngữ, để AI đọc và hiểu cấu trúc dự án mà không tốn token đọc toàn bộ file.",
        parameters: devObject([
            "path": .object(["type": .string("string"), "description": .string("Thư mục trong workspace, mặc định \".\"")]),
            "max_files": .object(["type": .string("integer")]),
            "max_symbols_per_file": .object(["type": .string("integer")])
        ], required: [])
    )
    let risk: ToolRisk = .sensitiveRead

    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["path", "max_files", "max_symbols_per_file"])
    }

    func summary(arguments: [String: JSONValue]) -> String {
        "Quét mã nguồn tại \(arguments["path"]?.stringValue ?? ".")"
    }

    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        return ["workspace:root"]
    }

    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let root = try arguments["path"]?.stringValue ?? "."
        let maxFiles = Int(arguments["max_files"]?.numberValue ?? 200)
        let maxSymbols = Int(arguments["max_symbols_per_file"]?.numberValue ?? 40)
        let rootURL = try await store.rootURL().appendingPathComponent(root, isDirectory: true)
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: rootURL.path) else {
            throw DevToolError.invalid("Không có thư mục: \(root)")
        }
        var files: [URL] = []
        if let enumerator = fileManager.enumerator(at: rootURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for url in (enumerator.allObjects as? [URL] ?? []) {
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
                if values?.isDirectory == true { continue }
                if SourceScanTool.sourceExtensions.contains(url.pathExtension.lowercased()) {
                    files.append(url)
                    if files.count >= maxFiles { break }
                }
            }
        }
        var lines: [String] = ["Đã quét \(files.count) file mã nguồn:"]
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let text = try? String(contentsOf: file, encoding: .utf8), text.count < 512 * 1024 else { continue }
            let relative = file.path.replacingOccurrences(of: rootURL.path + "/", with: "")
            let symbols = extractSymbols(text, language: file.pathExtension.lowercased())
            lines.append("\n## \(relative)")
            if symbols.isEmpty {
                lines.append("  (không trích được symbol)")
            } else {
                lines.append(contentsOf: symbols.prefix(maxSymbols).map { "  - \($0)" })
                if symbols.count > maxSymbols {
                    lines.append("  … thêm \(symbols.count - maxSymbols) symbol khác")
                }
            }
        }
        return String(lines.joined(separator: "\n").prefix(24_000))
    }

    private static let sourceExtensions: Set<String> = [
        "swift", "m", "mm", "h", "c", "cc", "cpp", "hpp", "py", "js", "ts", "jsx", "tsx",
        "java", "kt", "go", "rs", "rb", "sh", "pl", "lua", "dart", "cs", "php"
    ]

    private func extractSymbols(_ text: String, language: String) -> [String] {
        var symbols: [String] = []
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let patterns: [(String, NSRegularExpression?)]
        switch language {
        case "swift":
            patterns = [("func", try? NSRegularExpression(pattern: "^\\s*(?:public|private|internal|fileprivate|open|static|final|override|@\\w+\\s*)*(?:func)\\s+([A-Za-z_][A-Za-z0-9_]*)")),
                        ("type", try? NSRegularExpression(pattern: "^\\s*(?:public|private|internal|fileprivate|open|final|indirect)?\\s*(class|struct|enum|protocol|actor|extension)\\s+([A-Za-z_][A-Za-z0-9_]*)"))]
        case "m", "mm", "c", "cc", "cpp", "h", "hpp":
            patterns = [("func", try? NSRegularExpression(pattern: "^[A-Za-z_][A-Za-z0-9_ \\*&:<>,]*\\b([A-Za-z_][A-Za-z0-9_]*)\\s*\\([^;]*\\)\\s*\\{"))]
        case "py":
            patterns = [("def/class", try? NSRegularExpression(pattern: "^\\s*(def|class)\\s+([A-Za-z_][A-Za-z0-9_]*)"))]
        case "js", "ts", "jsx", "tsx":
            patterns = [("fn", try? NSRegularExpression(pattern: "(?:^|\\n)\\s*(?:export\\s+)?(?:async\\s+)?(?:function\\s+([A-Za-z_$][A-Za-z0-9_$]*)|const\\s+([A-Za-z_$][A-Za-z0-9_$]*)\\s*=\\s*(?:async\\s*)?\\(|class\\s+([A-Za-z_$][A-Za-z0-9_$]*))"))]
        case "go":
            patterns = [("func/type", try? NSRegularExpression(pattern: "^func\\s+(?:\\([^)]*\\)\\s+)?([A-Za-z_][A-Za-z0-9_]*)|^type\\s+([A-Za-z_][A-Za-z0-9_]*)"))]
        case "rs":
            patterns = [("fn/struct", try? NSRegularExpression(pattern: "^\\s*(?:pub\\s+)?fn\\s+([A-Za-z_][A-Za-z0-9_]*)|^\\s*(?:pub\\s+)?struct\\s+([A-Za-z_][A-Za-z0-9_]*)"))]
        case "java", "kt", "cs":
            patterns = [("decl", try? NSRegularExpression(pattern: "^\\s*(?:public|private|protected|static|final|abstract|\\s)*\\s*(?:class|interface|enum|fun|void|int|String|[A-Za-z_][A-Za-z0-9_<>]*)\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*[({]"))]
        default:
            patterns = [("decl", try? NSRegularExpression(pattern: "^\\s*(?:function|def|func|sub)\\s+([A-Za-z_][A-Za-z0-9_]*)"))]
        }
        for (lineIndex, line) in lines.enumerated() {
            let trimmed = String(line)
            for (label, regex) in patterns {
                guard let regex else { continue }
                let range = NSRange(trimmed.startIndex..., in: trimmed)
                if let match = regex.firstMatch(in: trimmed, range: range) {
                    var name = ""
                    for group in 1..<match.numberOfRanges {
                        let r = match.range(at: group)
                        if r.location != NSNotFound, let swiftRange = Range(r, in: trimmed) {
                            name = String(trimmed[swiftRange])
                            break
                        }
                    }
                    if !name.isEmpty {
                        symbols.append("\(label) \(name) (dòng \(lineIndex + 1))")
                    }
                }
            }
        }
        return symbols
    }
}

// MARK: - Theos (build .deb/.ipa/.dylib inside iSH)

/// Runs a shell command inside the embedded iSH Alpine guest with the same
/// system guard as `ish_shell`, reused by the Theos tools.
private actor ISHCommandRunner {
    static let shared = ISHCommandRunner()

    func run(store: WorkspaceStore, command: String, timeout: TimeInterval = 600) async throws -> String {
        switch ISHSystemGuard.evaluate(command) {
        case .allowed, .flagged:
            break
        case let .denied(reason):
            throw DevToolError.invalid("Lệnh bị chặn bởi rào bảo vệ: \(reason)")
        }
        let workspaceURL = try await store.rootURL()
        let result = try await ISHSandboxCoordinator.shared.execute(
            sessionID: "devtools.\(UUID().uuidString.lowercased())",
            command: command,
            workspaceURL: workspaceURL,
            timeout: timeout,
            policy: ISHSandboxExecutionPolicy(mode: .dangerFullAccess, workspaceRoot: workspaceURL)
        )
        let output = result.combinedOutput
        return String(output.prefix(16_000))
    }
}

struct TheosInstallTool: LocalAgentTool {
    let store: WorkspaceStore
    let definition = ModelToolDefinition(
        name: "theos_install",
        description: "Cài Theos (bộ công cụ build tweak .deb/.ipa/.dylib cho iOS) vào Linux iSH nhúng của app: ưu tiên dùng bản Theos + SDK iOS đóng gói sẵn trong app (bung tại /workspace/.theos, không cần mạng); nếu không có bản đóng gói thì mới cài gói và clone từ GitHub. Chạy trên máy.",
        parameters: devObject([:], required: [])
    )
    let risk: ToolRisk = .sideEffect
    func validate(arguments: [String: JSONValue]) throws { try arguments.requireOnlyKeys([]) }
    func summary(arguments: [String: JSONValue]) -> String { "Cài Theos vào iSH" }
    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        return ["ish-sandbox:/workspace"]
    }
    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        // Nap ban Theos + SDK dong goi san trong app (neu co) vao workspace
        // de guest iSH thay o /workspace/.theos-bundle/ va bung ngay,
        // khong can mang cho phan nay.
        if let rootURL = try? await store.rootURL() {
            let bundleDirectory = rootURL.appendingPathComponent(".theos-bundle", isDirectory: true)
            try? FileManager.default.createDirectory(at: bundleDirectory, withIntermediateDirectories: true)
            let bundledFiles: [(String, String)] = [
                ("theos", "theos.tar.gz"),
                ("iphoneos16.5.sdk", "iphoneos16.5.sdk.tar.gz"),
                ("theos-tools", "theos-tools.tar.gz")
            ]
            for (resource, fileName) in bundledFiles {
                guard let source = Bundle.main.url(forResource: resource, withExtension: "tar.gz") else { continue }
                let destination = bundleDirectory.appendingPathComponent(fileName)
                let sourceSize = (try? FileManager.default.attributesOfItem(atPath: source.path)[.size] as? NSNumber)?.int64Value
                let destinationSize = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.int64Value
                if sourceSize != nil, sourceSize == destinationSize { continue }
                try? FileManager.default.removeItem(at: destination)
                try? FileManager.default.copyItem(at: source, to: destination)
            }
        }
        let script = """
        set -e
        cd /workspace
        if [ -f .theos-bundle/theos.tar.gz ]; then
          if [ -f .theos-bundle/theos-tools.tar.gz ]; then
            rm -rf .theos-tools-extract
            mkdir -p .theos-tools-extract
            tar -xzf .theos-bundle/theos-tools.tar.gz -C .theos-tools-extract 2>/dev/null || true
            if [ -f .theos-tools-extract/usr/bin/make ]; then
              cp .theos-tools-extract/usr/bin/make /usr/local/bin/make 2>/dev/null || true
              chmod +x /usr/local/bin/make 2>/dev/null || true
            fi
            tar -xzf .theos-bundle/theos-tools.tar.gz -C / 2>/dev/null || true
            rm -rf .theos-tools-extract
          fi
          command -v make >/dev/null 2>&1 || apk add --no-cache make 2>&1 | tail -3 || true
          export PATH=/usr/local/bin:$PATH
          echo "make: $(command -v make || echo THIEU) $(make --version 2>/dev/null | head -1)"
          echo "perl: $(command -v perl || echo THIEU)"
          echo "dpkg-deb: $(command -v dpkg-deb || echo THIEU)"
          if [ -d .theos/makefiles ]; then echo "Theos da co san tai /workspace/.theos (tools da kiem tra o tren)"; rm -rf .theos-bundle; exit 0; fi
          rm -rf .theos .theos-tmp
          mkdir -p .theos .theos-tmp
          tar -xzf .theos-bundle/theos.tar.gz -C .theos-tmp
          for dir in .theos-tmp/*/; do mv "$dir"* .theos/ 2>/dev/null || true; done
          rm -rf .theos-tmp
          if [ -f .theos-bundle/iphoneos16.5.sdk.tar.gz ]; then
            mkdir -p .theos/sdks
            tar -xzf .theos-bundle/iphoneos16.5.sdk.tar.gz -C .theos/sdks
          fi
          rm -rf .theos-bundle
          echo "Da cai Theos tu ban dong goi san trong app vao /workspace/.theos"
        else
          apk add --no-cache git perl make coreutils dpkg zip unzip 2>&1 | tail -5 || apk add --no-cache git perl make coreutils zip unzip
          git clone --depth 1 https://github.com/theos/theos.git .theos
          echo "Da cai Theos vao /workspace/.theos"
        fi
        """
        return try await ISHCommandRunner.shared.run(store: store, command: script, timeout: 1800)
    }
}

struct TheosScaffoldTool: LocalAgentTool {
    let store: WorkspaceStore
    let definition = ModelToolDefinition(
        name: "theos_scaffold",
        description: "Tạo khung dự án Theos mới trong workspace (Makefile, control, layout/, tweak.x) sẵn sàng để build .deb/.ipa.",
        parameters: devObject([
            "project": .object(["type": .string("string"), "description": .string("Tên thư mục dự án trong workspace")]),
            "package_id": .object(["type": .string("string"), "description": .string("Bundle ID, vd: com.example.tweak")]),
            "name": .object(["type": .string("string")])
        ], required: ["project", "package_id"])
    )
    let risk: ToolRisk = .sideEffect
    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["project", "package_id", "name"])
        _ = try devString(arguments, "project", maximumBytes: 128)
        _ = try devString(arguments, "package_id", maximumBytes: 192)
    }
    func summary(arguments: [String: JSONValue]) -> String {
        "Tạo dự án Theos \(arguments["project"]?.stringValue ?? "")"
    }
    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        return ["workspace:root", "ish-sandbox:/workspace"]
    }
    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let project = try devString(arguments, "project", maximumBytes: 128)
        let packageID = try devString(arguments, "package_id", maximumBytes: 192)
        let name = (try? devString(arguments, "name", maximumBytes: 128)) ?? project
        let script = """
        set -e
        cd /workspace
        mkdir -p \(project)/layout
        cat > \(project)/Makefile <<'EOF'
        TARGET := iphone:clang:latest:16.2
        include /workspace/.theos/makefiles/common.mk
        TWEAK_NAME = \(project)
        \(project)_FILES = Tweak.x
        \(project)_CFLAGS = -fobjc-arc
        include $(THEOS_MAKE_PATH)/tweak.mk
        EOF
        cat > \(project)/control <<'EOF'
        Package: \(packageID)
        Name: \(name)
        Version: 1.0.0
        Architecture: iphoneos-arm64
        Description: Tweak build bang Theos trong ung dung
        Depends: mobilesubstrate
        EOF
        cat > \(project)/Tweak.x <<'EOF'
        %hook NSObject
        - (id)description { return @"Tweak đã chạy"; }
        %end
        EOF
        echo "Đã tạo khung dự án /workspace/\(project)"
        """
        return try await ISHCommandRunner.shared.run(store: store, command: script, timeout: 120)
    }
}

struct TheosBuildTool: LocalAgentTool {
    let store: WorkspaceStore
    let definition = ModelToolDefinition(
        name: "theos_build",
        description: "Build dự án Theos trong workspace bằng make trong iSH: sinh .deb (dpkg-deb) và có thể kèm .dylib. Trả về đường dẫn artifact và log.",
        parameters: devObject([
            "project": .object(["type": .string("string"), "description": .string("Thư mục dự án trong workspace")])
        ], required: ["project"])
    )
    let risk: ToolRisk = .sideEffect
    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["project"])
        _ = try devString(arguments, "project", maximumBytes: 128)
    }
    func summary(arguments: [String: JSONValue]) -> String {
        "Build Theos project \(arguments["project"]?.stringValue ?? "")"
    }
    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        return ["workspace:root", "ish-sandbox:/workspace"]
    }
    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let project = try devString(arguments, "project", maximumBytes: 128)
        let script = """
        set -e
        command -v make >/dev/null 2>&1 || { echo "HARNESS_THEOS_ERROR: thieu lenh make - hay chay theos_install truoc de cai tools dong goi san"; exit 1; }
        [ -d /workspace/.theos/makefiles ] || { echo "HARNESS_THEOS_ERROR: chua cai Theos - hay chay theos_install truoc"; exit 1; }
        export THEOS=/workspace/.theos
        export PATH=$THEOS/bin:$PATH
        cd /workspace/\(project)
        make clean >/dev/null 2>&1 || true
        make package 2>&1 | tail -n 40
        echo "--- artifacts ---"
        find . -name "*.deb" -o -name "*.dylib" | head -20
        """
        let output = try await ISHCommandRunner.shared.run(store: store, command: script, timeout: 900)
        if let marker = output.range(of: "HARNESS_THEOS_ERROR:") {
            throw DevToolError.invalid(String(output[marker.lowerBound...].prefix(320)))
        }
        return output
    }
}

struct TheosPackageTool: LocalAgentTool {
    let store: WorkspaceStore
    let definition = ModelToolDefinition(
        name: "theos_package",
        description: "Đóng gói .deb của dự án Theos thành .ipa (cấu trúc Payload/) hoặc bung .deb để lấy .dylib, rồi trả về đường dẫn file trong workspace để tải về.",
        parameters: devObject([
            "project": .object(["type": .string("string")]),
            "artifact": .object(["type": .string("string"), "enum": .array([.string("ipa"), .string("dylib"), .string("deb")])])
        ], required: ["project", "artifact"])
    )
    let risk: ToolRisk = .sideEffect
    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["project", "artifact"])
        _ = try devString(arguments, "project", maximumBytes: 128)
        _ = try devString(arguments, "artifact", maximumBytes: 16)
    }
    func summary(arguments: [String: JSONValue]) -> String {
        "Đóng gói \(arguments["artifact"]?.stringValue ?? "") cho \(arguments["project"]?.stringValue ?? "")"
    }
    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        return ["workspace:root", "ish-sandbox:/workspace"]
    }
    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let project = try devString(arguments, "project", maximumBytes: 128)
        let artifact = try devString(arguments, "artifact", maximumBytes: 16)
        let script: String
        switch artifact {
        case "ipa":
            script = """
            set -e
            cd /workspace/\(project)
            DEB=$(find . -name "*.deb" | head -1)
            [ -n "$DEB" ] || { echo "Không tìm thấy .deb — chạy theos_build trước"; exit 1; }
            rm -rf /tmp/pkgroot
            mkdir -p /tmp/pkgroot/Payload
            dpkg-deb -x "$DEB" /tmp/pkgroot/Payload/.. 2>/dev/null || dpkg-deb -x "$DEB" /tmp/pkgroot
            cd /tmp/pkgroot
            zip -qr /workspace/\(project)/\(project).ipa Payload
            echo "Đã tạo /workspace/\(project)/\(project).ipa"
            ls -la /workspace/\(project)/\(project).ipa
            """
        case "dylib":
            script = """
            set -e
            cd /workspace/\(project)
            DEB=$(find . -name "*.deb" | head -1)
            if [ -n "$DEB" ]; then
              dpkg-deb -x "$DEB" /tmp/pkgx 2>/dev/null || true
              find /tmp/pkgx -name "*.dylib" -exec cp {} /workspace/\(project)/ \\; 2>/dev/null || true
            fi
            find . -name "*.dylib" | head -10
            echo "---"
            ls -la /workspace/\(project)/*.dylib 2>/dev/null || echo "Chưa có .dylib ở thư mục gốc dự án"
            """
        default:
            script = """
            set -e
            cd /workspace/\(project)
            find . -name "*.deb" | head -5
            DEB=$(find . -name "*.deb" | head -1)
            [ -n "$DEB" ] && cp "$DEB" /workspace/\(project)/\(project).deb
            ls -la /workspace/\(project)/\(project).deb 2>/dev/null || ls -la "$DEB"
            """
        }
        return try await ISHCommandRunner.shared.run(store: store, command: script, timeout: 300)
    }
}

// MARK: - App group (ghi/đọc với ứng dụng khác qua container chung)

private enum AppGroupContainer {
    static let identifier = "group.com.llf.harnessmobile.share"

    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }
}

struct AppGroupListTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "app_group_list",
        description: "Liệt kê các tệp trong container App Group chung (dùng để trao đổi dữ liệu với Share Extension và các app khác của cùng nhà phát triển).",
        parameters: devObject([:], required: [])
    )
    let risk: ToolRisk = .sensitiveRead
    func validate(arguments: [String: JSONValue]) throws { try arguments.requireOnlyKeys([]) }
    func summary(arguments: [String: JSONValue]) -> String { "Liệt kê App Group chung" }
    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        return ["app-group:share"]
    }
    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        guard let url = AppGroupContainer.url else {
            throw DevToolError.invalid("App Group chưa được cấu hình (cần entitlement com.apple.security.application-groups).")
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        let list = files.map { "- \($0.lastPathComponent)" }
        return JSONValue.object([
            "container": .string(url.path),
            "count": .number(Double(files.count)),
            "files": .array(list.map { .string($0) })
        ]).displayText
    }
}

struct AppGroupReadTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "app_group_read",
        description: "Đọc một tệp văn bản (tối đa 1 MiB) từ App Group chung mà app khác (vd Share Extension) đã ghi vào.",
        parameters: devObject([
            "name": .object(["type": .string("string"), "description": .string("Tên tệp trong App Group")])
        ], required: ["name"])
    )
    let risk: ToolRisk = .sensitiveRead
    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["name"])
        _ = try devString(arguments, "name", maximumBytes: 256)
    }
    func summary(arguments: [String: JSONValue]) -> String {
        "Đọc \(arguments["name"]?.stringValue ?? "") từ App Group"
    }
    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        return ["app-group:share"]
    }
    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let name = try devString(arguments, "name", maximumBytes: 256)
        guard let url = AppGroupContainer.url?.appendingPathComponent(name) else {
            throw DevToolError.invalid("App Group chưa được cấu hình.")
        }
        let data = try Data(contentsOf: url)
        guard data.count <= 1024 * 1024 else { throw DevToolError.invalid("Tệp quá lớn (>1 MiB).") }
        let text = String(data: data, encoding: .utf8) ?? "(dữ liệu nhị phân \(data.count) byte)"
        return JSONValue.object([
            "name": .string(name),
            "byteCount": .number(Double(data.count)),
            "content": .string(String(text.prefix(16_000)))
        ]).displayText
    }
}

struct AppGroupWriteTool: LocalAgentTool {
    let definition = ModelToolDefinition(
        name: "app_group_write",
        description: "Ghi tệp văn bản (tối đa 4 MiB) vào App Group chung để ứng dụng khác (vd Share Extension) đọc được — đây là cách ghi giữa các ứng dụng trong cùng app group.",
        parameters: devObject([
            "name": .object(["type": .string("string")]),
            "content": .object(["type": .string("string"), "maxLength": .number(4 * 1024 * 1024)])
        ], required: ["name", "content"])
    )
    let risk: ToolRisk = .sideEffect
    func validate(arguments: [String: JSONValue]) throws {
        try arguments.requireOnlyKeys(["name", "content"])
        _ = try devString(arguments, "name", maximumBytes: 256)
        _ = try devString(arguments, "content", maximumBytes: 4 * 1024 * 1024)
    }
    func summary(arguments: [String: JSONValue]) -> String {
        "Ghi \(arguments["name"]?.stringValue ?? "") vào App Group chung"
    }
    func approvalResources(arguments: [String: JSONValue]) throws -> Set<String> {
        try validate(arguments: arguments)
        return ["app-group:share:write"]
    }
    func execute(arguments: [String: JSONValue]) async throws -> String {
        try validate(arguments: arguments)
        let name = try devString(arguments, "name", maximumBytes: 256)
        let content = try devString(arguments, "content", maximumBytes: 4 * 1024 * 1024)
        guard let base = AppGroupContainer.url else {
            throw DevToolError.invalid("App Group chưa được cấu hình (cần entitlement com.apple.security.application-groups).")
        }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let url = base.appendingPathComponent(name)
        try Data(content.utf8).write(to: url, options: .atomic)
        return JSONValue.object([
            "written": .bool(true),
            "name": .string(name),
            "path": .string(url.path),
            "byteCount": .number(Double(content.utf8.count))
        ]).displayText
    }
}
