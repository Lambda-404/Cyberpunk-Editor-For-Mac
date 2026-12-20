import Foundation

public enum BinaryIOError: Error, LocalizedError {
    case outOfBounds(offset: Int, needed: Int, available: Int)
    case invalidUTF8
    case invalidMagic(expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case let .outOfBounds(offset, needed, available):
            return "二进制读取越界：偏移 \(offset)，需要 \(needed) 字节，实际剩余 \(available) 字节"
        case .invalidUTF8:
            return "无效的 UTF-8 字符串编码"
        case let .invalidMagic(expected, actual):
            return "无效的文件标识：期望 \(expected)，实际 \(actual)"
        }
    }
}

public struct BinaryReader {
    public let data: Data
    public private(set) var offset: Int

    public init(data: Data, offset: Int = 0) {
        self.data = data
        self.offset = offset
    }

    public var remaining: Int {
        max(0, data.count - offset)
    }

    public var isAtEnd: Bool {
        offset >= data.count
    }

    public mutating func seek(_ newOffset: Int) throws {
        guard newOffset >= 0 && newOffset <= data.count else {
            throw BinaryIOError.outOfBounds(offset: newOffset, needed: 0, available: data.count)
        }
        offset = newOffset
    }

    public mutating func skip(_ count: Int) throws {
        try seek(offset + count)
    }

    private func ensure(_ count: Int) throws {
        guard count >= 0, offset + count <= data.count else {
            throw BinaryIOError.outOfBounds(offset: offset, needed: count, available: remaining)
        }
    }

    public mutating func readBytes(_ count: Int) throws -> Data {
        try ensure(count)
        let slice = data.subdata(in: offset..<(offset + count))
        offset += count
        return slice
    }

    public mutating func readUInt8() throws -> UInt8 {
        try ensure(1)
        let v = data[data.startIndex + offset]
        offset += 1
        return v
    }

    public mutating func readUInt16() throws -> UInt16 {
        try ensure(2)
        let base = data.startIndex + offset
        let v = UInt16(data[base]) | (UInt16(data[base + 1]) << 8)
        offset += 2
        return v
    }

    public mutating func readInt16() throws -> Int16 {
        Int16(bitPattern: try readUInt16())
    }

    public mutating func readUInt32() throws -> UInt32 {
        try ensure(4)
        let base = data.startIndex + offset
        let v = UInt32(data[base])
            | (UInt32(data[base + 1]) << 8)
            | (UInt32(data[base + 2]) << 16)
            | (UInt32(data[base + 3]) << 24)
        offset += 4
        return v
    }

    public mutating func readInt32() throws -> Int32 {
        Int32(bitPattern: try readUInt32())
    }

    public mutating func readUInt64() throws -> UInt64 {
        let low = UInt64(try readUInt32())
        let high = UInt64(try readUInt32())
        return low | (high << 32)
    }

    public mutating func readFloat() throws -> Float {
        Float(bitPattern: try readUInt32())
    }

    public mutating func readASCII(_ count: Int) throws -> String {
        let bytes = try readBytes(count)
        guard let str = String(bytes: bytes, encoding: .ascii) else {
            throw BinaryIOError.invalidUTF8
        }
        return str
    }

    /// Reads Cyberpunk 2077 PackedInt (VLQ with sign bit 0x80 on first byte and continuation bit 0x40).
    public mutating func readPackedInt() throws -> Int {
        let b0 = Int(try readUInt8())
        let isNegative = (b0 & 0x80) != 0
        var value = b0 & 0x3F
        var shift = 6
        if (b0 & 0x40) != 0 {
            while true {
                let b = Int(try readUInt8())
                value |= (b & 0x7F) << shift
                shift += 7
                if (b & 0x80) == 0 {
                    break
                }
            }
        }
        return isNegative ? -value : value
    }

    public static func readUInt32(from data: Data, at offset: Int) throws -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else {
            throw BinaryIOError.outOfBounds(offset: offset, needed: 4, available: max(0, data.count - offset))
        }
        let base = data.startIndex + offset
        return UInt32(data[base])
            | (UInt32(data[base + 1]) << 8)
            | (UInt32(data[base + 2]) << 16)
            | (UInt32(data[base + 3]) << 24)
    }

    public static func readUInt16(from data: Data, at offset: Int) throws -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else {
            throw BinaryIOError.outOfBounds(offset: offset, needed: 2, available: max(0, data.count - offset))
        }
        let base = data.startIndex + offset
        return UInt16(data[base]) | (UInt16(data[base + 1]) << 8)
    }
}

public struct BinaryWriter {
    public private(set) var data: Data

    public init(capacity: Int = 0) {
        self.data = Data(capacity: capacity)
    }

    public mutating func writeBytes(_ bytes: Data) {
        data.append(bytes)
    }

    public mutating func writeBytes(_ bytes: [UInt8]) {
        data.append(contentsOf: bytes)
    }

    public mutating func writeUInt8(_ value: UInt8) {
        data.append(value)
    }

    public mutating func writeUInt16(_ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    public mutating func writeInt16(_ value: Int16) {
        writeUInt16(UInt16(bitPattern: value))
    }

    public mutating func writeUInt32(_ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    public mutating func writeInt32(_ value: Int32) {
        writeUInt32(UInt32(bitPattern: value))
    }

    public mutating func writeUInt64(_ value: UInt64) {
        writeUInt32(UInt32(value & 0xFFFFFFFF))
        writeUInt32(UInt32((value >> 32) & 0xFFFFFFFF))
    }

    public mutating func writeFloat(_ value: Float) {
        writeUInt32(value.bitPattern)
    }

    public mutating func writeZeroes(_ count: Int) {
        guard count > 0 else { return }
        data.append(Data(repeating: 0, count: count))
    }

    public mutating func writeASCII(_ string: String) {
        data.append(contentsOf: string.utf8)
    }

    public mutating func writePackedInt(_ signedValue: Int) {
        let isNegative = signedValue < 0
        var mag = abs(signedValue)
        var b0 = UInt8(mag & 0x3F)
        mag >>= 6
        if isNegative {
            b0 |= 0x80
        }
        if mag > 0 {
            b0 |= 0x40
        }
        writeUInt8(b0)
        while mag > 0 {
            var b = UInt8(mag & 0x7F)
            mag >>= 7
            if mag > 0 {
                b |= 0x80
            }
            writeUInt8(b)
        }
    }

    public static func writeUInt32(_ value: UInt32, into data: inout Data, at offset: Int) {
        let base = data.startIndex + offset
        data[base] = UInt8(value & 0xFF)
        data[base + 1] = UInt8((value >> 8) & 0xFF)
        data[base + 2] = UInt8((value >> 16) & 0xFF)
        data[base + 3] = UInt8((value >> 24) & 0xFF)
    }

    public static func writeInt32(_ value: Int32, into data: inout Data, at offset: Int) {
        writeUInt32(UInt32(bitPattern: value), into: &data, at: offset)
    }
}

public enum CRC32 {
    private static let table: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    public static func hash(_ string: String) -> UInt32 {
        hash(Data(string.utf8))
    }

    public static func hash(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = table[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}
