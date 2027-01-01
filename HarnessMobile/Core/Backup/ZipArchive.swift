import Foundation

/// Minimal ZIP archive reader/writer using STORED entries (no compression).
/// Deliberately dependency-free so `swift test` on macOS and the on-device
/// backup/restore path share one implementation. CRC32 is computed with a
/// table-based implementation (no zlib dependency).
enum ZipArchive {
    struct Entry: Sendable, Equatable {
        let path: String
        var data: Data
    }

    enum ZipError: LocalizedError, Sendable {
        case notAZip
        case entryNotFound(String)
        case unsupportedCompression(UInt16)
        case corrupt

        var errorDescription: String? {
            switch self {
            case .notAZip: return "Không phải tệp ZIP."
            case let .entryNotFound(path): return "Không có mục \(path) trong ZIP."
            case let .unsupportedCompression(method): return "ZIP dùng phương thức nén \(method) chưa hỗ trợ (chỉ hỗ trợ lưu trữ không nén)."
            case .corrupt: return "ZIP bị hỏng."
            }
        }
    }

    // MARK: - Write

    /// Builds a ZIP (stored) from entries. Paths must use "/" separators.
    static func makeArchive(entries: [Entry]) throws -> Data {
        var localParts: [Data] = []
        var centralParts: [Data] = []
        var offset: UInt32 = 0
        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            var local = Data()
            local.append(u32(0x04034b50)) // local file header signature
            local.append(u16(20))         // version needed
            local.append(u16(0x0800))     // UTF-8 flag
            local.append(u16(0))          // method: stored
            local.append(u16(0))          // mod time
            local.append(u16(0x21))       // mod date (1980-01-01)
            local.append(u32(crc))
            local.append(u32(size))       // compressed
            local.append(u32(size))       // uncompressed
            local.append(u16(UInt16(nameData.count)))
            local.append(u16(0))          // extra len
            local.append(nameData)
            local.append(entry.data)
            localParts.append(local)

            var central = Data()
            central.append(u32(0x02014b50)) // central directory signature
            central.append(u16(20))         // version made by
            central.append(u16(20))         // version needed
            central.append(u16(0x0800))
            central.append(u16(0))
            central.append(u16(0))
            central.append(u16(0x21))
            central.append(u32(crc))
            central.append(u32(size))
            central.append(u32(size))
            central.append(u16(UInt16(nameData.count)))
            central.append(u16(0))
            central.append(u16(0))
            central.append(u16(0))
            central.append(u16(0))
            central.append(u32(0))          // external attrs
            central.append(u32(offset))     // local header offset
            central.append(nameData)
            centralParts.append(central)

            offset += UInt32(local.count)
        }
        let localData = localParts.reduce(Data(), +)
        let centralData = centralParts.reduce(Data(), +)
        var out = localData
        let centralOffset = UInt32(localData.count)
        let centralSize = UInt32(centralData.count)
        out.append(centralData)
        out.append(u32(0x06054b50)) // EOCD
        out.append(u16(0))
        out.append(u16(0))
        out.append(u16(UInt16(entries.count)))
        out.append(u16(UInt16(entries.count)))
        out.append(u32(centralSize))
        out.append(u32(centralOffset))
        out.append(u16(0))
        return out
    }

    // MARK: - Read

    /// Parses a ZIP and returns all stored entries. Only method 0 (stored) is
    /// supported; anything else throws (our own writer always uses stored).
    static func parse(_ data: Data) throws -> [Entry] {
        guard data.count > 22 else { throw ZipError.notAZip }
        // Find End Of Central Directory (scan last 64 KiB).
        let searchStart = max(0, data.count - 65_557)
        var eocdOffset = -1
        var index = data.count - 22
        while index >= searchStart {
            if data.withUnsafeBytes({ $0.load(fromByteOffset: index, as: UInt32.self) }) == 0x06054b50 {
                eocdOffset = index
                break
            }
            index -= 1
        }
        guard eocdOffset >= 0 else { throw ZipError.notAZip }
        func u16at(_ offset: Int) -> UInt16 {
            data.withUnsafeBytes { $0.load(fromByteOffset: offset, as: UInt16.self) }
        }
        func u32at(_ offset: Int) -> UInt32 {
            data.withUnsafeBytes { $0.load(fromByteOffset: offset, as: UInt32.self) }
        }
        let entryCount = Int(u16at(eocdOffset + 10))
        let centralOffset = Int(u32at(eocdOffset + 16))
        var entries: [Entry] = []
        var cursor = centralOffset
        for _ in 0..<entryCount {
            guard cursor + 46 <= data.count, u32at(cursor) == 0x02014b50 else {
                throw ZipError.corrupt
            }
            let method = u16at(cursor + 10)
            let compressedSize = u32at(cursor + 20)
            let nameLen = Int(u16at(cursor + 28))
            let extraLen = Int(u16at(cursor + 30))
            let commentLen = Int(u16at(cursor + 32))
            let localOffset = Int(u32at(cursor + 42))
            let nameStart = cursor + 46
            let nameData = data.subdata(in: nameStart..<(nameStart + nameLen))
            guard let name = String(data: nameData, encoding: .utf8) else { throw ZipError.corrupt }
            if method != 0 { throw ZipError.unsupportedCompression(method) }
            // Read from local header to find the data offset.
            guard localOffset + 30 <= data.count, u32at(localOffset) == 0x04034b50 else {
                throw ZipError.corrupt
            }
            let localNameLen = Int(u16at(localOffset + 26))
            let localExtraLen = Int(u16at(localOffset + 28))
            let dataStart = localOffset + 30 + localNameLen + localExtraLen
            let dataEnd = dataStart + Int(compressedSize)
            guard dataEnd <= data.count else { throw ZipError.corrupt }
            entries.append(Entry(path: name, data: data.subdata(in: dataStart..<dataEnd)))
            cursor = nameStart + nameLen + extraLen + commentLen
        }
        return entries
    }

    static func entry(_ path: String, in data: Data) throws -> Entry {
        guard let found = try parse(data).first(where: { $0.path == path }) else {
            throw ZipError.entryNotFound(path)
        }
        return found
    }

    // MARK: - CRC32

    private static let table: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            table[i] = c
        }
        return table
    }()

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    // MARK: - Little-endian append helpers

    private static func u16(_ value: UInt16) -> Data {
        var v = value.littleEndian
        return Data(bytes: &v, count: 2)
    }

    private static func u32(_ value: UInt32) -> Data {
        var v = value.littleEndian
        return Data(bytes: &v, count: 4)
    }
}
