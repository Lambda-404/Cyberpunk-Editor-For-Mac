import Foundation

public enum LZ4Error: Error, LocalizedError {
    case corruptedStream(String)
    case sizeMismatch(expected: Int, actual: Int)

    public var errorDescription: String? {
        switch self {
        case let .corruptedStream(msg):
            return "LZ4 数据块损坏：\(msg)"
        case let .sizeMismatch(expected, actual):
            return "LZ4 解压长度不匹配：期望 \(expected)，实际 \(actual)"
        }
    }
}

/// Pure-Swift LZ4 block codec matching Cyberpunk 2077's 4ZLX chunk format.
public enum LZ4Codec {
    public static func decompressBlock(_ input: Data, expectedSize: Int) throws -> Data {
        if expectedSize == 0 {
            return Data()
        }
        var output = [UInt8]()
        output.reserveCapacity(expectedSize)

        try input.withUnsafeBytes { rawBuf in
            guard let src = rawBuf.bindMemory(to: UInt8.self).baseAddress else {
                throw LZ4Error.corruptedStream("Empty input")
            }
            let count = rawBuf.count
            var i = 0

            while i < count {
                let token = Int(src[i])
                i += 1

                var literalLen = token >> 4
                if literalLen == 15 {
                    while true {
                        guard i < count else {
                            throw LZ4Error.corruptedStream("Truncated literal length")
                        }
                        let b = Int(src[i])
                        i += 1
                        literalLen += b
                        if b != 255 { break }
                    }
                }

                guard i + literalLen <= count else {
                    throw LZ4Error.corruptedStream("Literal length out of bounds")
                }
                if literalLen > 0 {
                    let slice = UnsafeBufferPointer(start: src + i, count: literalLen)
                    output.append(contentsOf: slice)
                    i += literalLen
                }

                if i >= count {
                    break
                }

                guard i + 2 <= count else {
                    throw LZ4Error.corruptedStream("Truncated match offset")
                }
                let matchOffset = Int(src[i]) | (Int(src[i + 1]) << 8)
                i += 2
                guard matchOffset > 0 && matchOffset <= output.count else {
                    throw LZ4Error.corruptedStream("Invalid match offset \(matchOffset) at output \(output.count)")
                }

                var matchLen = (token & 0x0F) + 4
                if (token & 0x0F) == 15 {
                    while true {
                        guard i < count else {
                            throw LZ4Error.corruptedStream("Truncated match length")
                        }
                        let b = Int(src[i])
                        i += 1
                        matchLen += b
                        if b != 255 { break }
                    }
                }

                // Byte-by-byte copy handles overlapping matches (matchOffset < matchLen).
                let startIdx = output.count - matchOffset
                for offsetIdx in 0..<matchLen {
                    output.append(output[startIdx + offsetIdx])
                }
            }
        }

        guard output.count == expectedSize else {
            throw LZ4Error.sizeMismatch(expected: expectedSize, actual: output.count)
        }
        return Data(output)
    }

    /// Standard fast LZ4 block compressor with a 64 KiB hash table.
    public static func compressBlock(_ input: Data) -> Data {
        let count = input.count
        if count == 0 {
            return Data()
        }

        var out = [UInt8]()
        out.reserveCapacity(count + (count / 255) + 16)

        input.withUnsafeBytes { rawBuf in
            let src = rawBuf.bindMemory(to: UInt8.self).baseAddress!

            let minMatch = 4
            let mfLimit = 12
            let lastLiterals = 5

            if count < mfLimit {
                appendLiterals(src: src, start: 0, length: count, matchLength: nil, out: &out)
                return
            }

            let hashLog = 14
            let hashSize = 1 << hashLog
            var hashTable = [Int32](repeating: -1, count: hashSize)

            @inline(__always)
            func read32(_ idx: Int) -> UInt32 {
                UInt32(src[idx])
                    | (UInt32(src[idx + 1]) << 8)
                    | (UInt32(src[idx + 2]) << 16)
                    | (UInt32(src[idx + 3]) << 24)
            }

            @inline(__always)
            func hash32(_ val: UInt32) -> Int {
                Int((val &* 2654435761) >> (32 - hashLog))
            }

            var anchor = 0
            var ip = 0
            let limit = count - mfLimit

            while ip <= limit {
                let seq = read32(ip)
                let h = hash32(seq)
                let ref = Int(hashTable[h])
                hashTable[h] = Int32(ip)

                let offset = ip - ref
                if ref >= 0 && offset > 0 && offset <= 65535 && read32(ref) == seq {
                    // Extend backward while matching within literal range
                    var matchStart = ip
                    var refStart = ref
                    while matchStart > anchor && refStart > 0 && src[matchStart - 1] == src[refStart - 1] {
                        matchStart -= 1
                        refStart -= 1
                    }

                    // Extend forward up to count - lastLiterals
                    var matchEnd = ip + minMatch
                    var refEnd = ref + minMatch
                    let matchLimit = count - lastLiterals
                    while matchEnd < matchLimit && src[matchEnd] == src[refEnd] {
                        matchEnd += 1
                        refEnd += 1
                    }

                    let literalLen = matchStart - anchor
                    let matchLen = matchEnd - matchStart
                    appendLiterals(src: src, start: anchor, length: literalLen, matchLength: (offset: matchStart - refStart, length: matchLen), out: &out)

                    ip = matchEnd
                    anchor = ip
                    if ip <= limit {
                        let prevIdx = ip - 2
                        if prevIdx >= 0 {
                            hashTable[hash32(read32(prevIdx))] = Int32(prevIdx)
                        }
                    }
                } else {
                    ip += 1
                }
            }

            // Final literals
            let remaining = count - anchor
            if remaining > 0 {
                appendLiterals(src: src, start: anchor, length: remaining, matchLength: nil, out: &out)
            }
        }

        return Data(out)
    }

    private static func appendLiterals(
        src: UnsafePointer<UInt8>,
        start: Int,
        length literalLen: Int,
        matchLength: (offset: Int, length: Int)?,
        out: inout [UInt8]
    ) {
        let litNibble = min(literalLen, 15)
        let matchNibble: Int
        if let m = matchLength {
            matchNibble = min(m.length - 4, 15)
        } else {
            matchNibble = 0
        }
        out.append(UInt8((litNibble << 4) | matchNibble))

        if literalLen >= 15 {
            var rem = literalLen - 15
            while rem >= 255 {
                out.append(255)
                rem -= 255
            }
            out.append(UInt8(rem))
        }

        if literalLen > 0 {
            out.append(contentsOf: UnsafeBufferPointer(start: src + start, count: literalLen))
        }

        if let m = matchLength {
            out.append(UInt8(m.offset & 0xFF))
            out.append(UInt8((m.offset >> 8) & 0xFF))
            if m.length - 4 >= 15 {
                var rem = (m.length - 4) - 15
                while rem >= 255 {
                    out.append(255)
                    rem -= 255
                }
                out.append(UInt8(rem))
            }
        }
    }
}
