import XCTest
@testable import CyberSaveCore

final class LZ4CodecTests: XCTestCase {
    func testPackedIntRoundTrip() throws {
        let values = [0, 1, -1, 11, -11, 63, -63, 64, -64, 228, -228, 10000, -10000, 1_000_000]
        for val in values {
            var writer = BinaryWriter()
            writer.writePackedInt(val)
            var reader = BinaryReader(data: writer.data)
            let decoded = try reader.readPackedInt()
            XCTAssertEqual(decoded, val, "PackedInt mismatch for \(val)")
            XCTAssertTrue(reader.isAtEnd)
        }
    }

    func testLZ4RoundTripRepetitiveAndRandom() throws {
        // 1. Repetitive 256 KiB payload
        let pattern = Data("Cyberpunk2077_NightCity_SaveChunk_Test_".utf8)
        var repetitive = Data()
        while repetitive.count < 262_144 {
            repetitive.append(pattern)
        }
        repetitive = repetitive.prefix(262_144)

        let comp1 = LZ4Codec.compressBlock(repetitive)
        XCTAssertLessThan(comp1.count, repetitive.count / 10)
        let decomp1 = try LZ4Codec.decompressBlock(comp1, expectedSize: repetitive.count)
        XCTAssertEqual(decomp1, repetitive)

        // 2. High-entropy pseudo-random payload
        var rng: UInt64 = 0x1234_5678_9ABC_DEF0
        var randomBytes = [UInt8](repeating: 0, count: 65_536)
        for i in 0..<randomBytes.count {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            randomBytes[i] = UInt8((rng >> 33) & 0xFF)
        }
        let randomData = Data(randomBytes)
        let comp2 = LZ4Codec.compressBlock(randomData)
        let decomp2 = try LZ4Codec.decompressBlock(comp2, expectedSize: randomData.count)
        XCTAssertEqual(decomp2, randomData)

        // 3. Empty & tiny payloads
        let tiny = Data([1, 2, 3])
        XCTAssertEqual(try LZ4Codec.decompressBlock(LZ4Codec.compressBlock(tiny), expectedSize: tiny.count), tiny)
        XCTAssertEqual(try LZ4Codec.decompressBlock(LZ4Codec.compressBlock(Data()), expectedSize: 0), Data())
    }
}
