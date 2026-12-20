import Foundation

public enum REDPackageError: Error, LocalizedError {
    case invalidPackage(String)
    case missingSymbol(String)
    case unsupportedPropertyFormat(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidPackage(msg):
            return "REDPackage 解析失败：\(msg)"
        case let .missingSymbol(sym):
            return "缺少必要的符号或属性：\(sym)"
        case let .unsupportedPropertyFormat(msg):
            return "不支持的属性格式：\(msg)"
        }
    }
}

public struct REDPropertyEntry {
    public var nameIndex: UInt16
    public var typeIndex: UInt16
    public var data: Data
}

public struct REDObjectChunk {
    public var typeNameIndex: UInt32
    public var data: Data
}

/// Parses and re-serializes Cyberpunk 2077 `REDPackage` v4 node payloads (e.g. `ScriptableSystemsContainer`, `StatsSystem`).
public final class REDPackage {
    public var nodeId: UInt32
    public let version: UInt16
    public let numSections: UInt16
    public let numCruidsOrRoots: UInt32
    public let numImports: UInt32
    public let cruidTableBytes: Data
    public private(set) var names: [String]
    public var objects: [REDObjectChunk]

    public init(
        nodeId: UInt32,
        version: UInt16,
        numSections: UInt16,
        numCruidsOrRoots: UInt32,
        numImports: UInt32,
        cruidTableBytes: Data,
        names: [String],
        objects: [REDObjectChunk]
    ) {
        self.nodeId = nodeId
        self.version = version
        self.numSections = numSections
        self.numCruidsOrRoots = numCruidsOrRoots
        self.numImports = numImports
        self.cruidTableBytes = cruidTableBytes
        self.names = names
        self.objects = objects
    }

    public static func parse(nodePayload: Data) throws -> REDPackage {
        guard nodePayload.count >= 32 else {
            throw REDPackageError.invalidPackage("Node payload too small (\(nodePayload.count) bytes)")
        }

        var r = BinaryReader(data: nodePayload)
        let nodeId = try r.readUInt32()
        let packageSize = Int(try r.readUInt32())
        guard 8 + packageSize <= nodePayload.count else {
            throw REDPackageError.invalidPackage("packageSize \(packageSize) exceeds payload \(nodePayload.count)")
        }

        let pkg = nodePayload.subdata(in: 8..<(8 + packageSize))
        var pr = BinaryReader(data: pkg)
        let version = try pr.readUInt16()
        let numSections = try pr.readUInt16()
        let numCruidsOrRoots = try pr.readUInt32()
        let numImports = try pr.readUInt32()
        let nameDataOffset = Int(try pr.readUInt32())
        let chunkHeadersOffset = Int(try pr.readUInt32())
        let dataSectionOffset = Int(try pr.readUInt32())

        guard version == 4 else {
            throw REDPackageError.invalidPackage("Unsupported REDPackage version \(version)")
        }

        // Detect optional CRUID table starting at offset 24
        var base = 24
        var cruidBytes = Data()
        let cruidEnd = 28 + Int(numCruidsOrRoots) * 8
        if pkg.count >= cruidEnd + 4 {
            let countAt24 = try BinaryReader.readUInt32(from: pkg, at: 24)
            let firstDescAtCruidEnd = try BinaryReader.readUInt32(from: pkg, at: cruidEnd)
            if countAt24 == numCruidsOrRoots && Int(firstDescAtCruidEnd & 0xFFFFFF) == nameDataOffset {
                cruidBytes = pkg.subdata(in: 24..<cruidEnd)
                base = cruidEnd
            }
        }

        guard base + dataSectionOffset <= pkg.count else {
            throw REDPackageError.invalidPackage("Section offsets out of bounds")
        }

        let numNames = nameDataOffset / 4
        var names = [String]()
        names.reserveCapacity(numNames)
        for i in 0..<numNames {
            let desc = try BinaryReader.readUInt32(from: pkg, at: base + i * 4)
            let strOff = base + Int(desc & 0xFFFFFF)
            let strLen = Int(desc >> 24)
            guard strLen >= 1 && strOff + strLen <= pkg.count else {
                throw REDPackageError.invalidPackage("Name string \(i) out of bounds")
            }
            let strData = pkg.subdata(in: strOff..<(strOff + strLen - 1)) // exclude NUL
            names.append(String(bytes: strData, encoding: .utf8) ?? String(decoding: strData, as: UTF8.self))
        }

        let numObjects = (dataSectionOffset - chunkHeadersOffset) / 8
        var objHeaders = [(typeIdx: UInt32, offset: Int)]()
        objHeaders.reserveCapacity(numObjects)
        for i in 0..<numObjects {
            let hdrOff = base + chunkHeadersOffset + i * 8
            let typeIdx = try BinaryReader.readUInt32(from: pkg, at: hdrOff)
            let objOffset = base + Int(try BinaryReader.readUInt32(from: pkg, at: hdrOff + 4))
            objHeaders.append((typeIdx, objOffset))
        }

        var objects = [REDObjectChunk]()
        objects.reserveCapacity(numObjects)
        for i in 0..<numObjects {
            let start = objHeaders[i].offset
            let end = (i + 1 < numObjects) ? objHeaders[i + 1].offset : pkg.count
            guard start >= base && end >= start && end <= pkg.count else {
                throw REDPackageError.invalidPackage("Object \(i) bounds invalid: \(start)..\(end)")
            }
            objects.append(REDObjectChunk(
                typeNameIndex: objHeaders[i].typeIdx,
                data: pkg.subdata(in: start..<end)
            ))
        }

        return REDPackage(
            nodeId: nodeId,
            version: version,
            numSections: numSections,
            numCruidsOrRoots: numCruidsOrRoots,
            numImports: numImports,
            cruidTableBytes: cruidBytes,
            names: names,
            objects: objects
        )
    }

    public func nameIndex(for symbol: String) -> UInt16? {
        guard let idx = names.firstIndex(of: symbol) else { return nil }
        return UInt16(idx)
    }

    @discardableResult
    public func ensureName(_ symbol: String) -> UInt16 {
        if let idx = names.firstIndex(of: symbol) {
            return UInt16(idx)
        }
        names.append(symbol)
        return UInt16(names.count - 1)
    }

    public func name(at index: UInt16) -> String {
        let i = Int(index)
        guard i >= 0 && i < names.count else { return "#\(index)" }
        return names[i]
    }

    public func firstObjectIndex(named typeName: String) -> Int? {
        objects.firstIndex { chunk in
            let idx = Int(chunk.typeNameIndex)
            return idx < names.count && names[idx] == typeName
        }
    }

    public func serializeNodePayload() -> Data {
        let nameDescriptorsSize = names.count * 4
        let nameDataOffset = nameDescriptorsSize

        var nameStringsWriter = BinaryWriter()
        var nameDescriptors = [UInt32]()
        nameDescriptors.reserveCapacity(names.count)

        for name in names {
            let strRelOffset = nameDataOffset + nameStringsWriter.data.count
            let bytes = Data(name.utf8)
            let lenWithNul = bytes.count + 1
            let desc = (UInt32(strRelOffset) & 0xFFFFFF) | (UInt32(lenWithNul & 0xFF) << 24)
            nameDescriptors.append(desc)
            nameStringsWriter.writeBytes(bytes)
            nameStringsWriter.writeUInt8(0)
        }

        let chunkHeadersOffset = nameDataOffset + nameStringsWriter.data.count
        let dataSectionOffset = chunkHeadersOffset + objects.count * 8

        var objDataWriter = BinaryWriter()
        var objOffsets = [UInt32]()
        objOffsets.reserveCapacity(objects.count)
        for obj in objects {
            objOffsets.append(UInt32(dataSectionOffset + objDataWriter.data.count))
            objDataWriter.writeBytes(obj.data)
        }

        var pkgWriter = BinaryWriter(capacity: 24 + cruidTableBytes.count + dataSectionOffset + objDataWriter.data.count)
        pkgWriter.writeUInt16(version)
        pkgWriter.writeUInt16(numSections)
        pkgWriter.writeUInt32(numCruidsOrRoots)
        pkgWriter.writeUInt32(numImports)
        pkgWriter.writeUInt32(UInt32(nameDataOffset))
        pkgWriter.writeUInt32(UInt32(chunkHeadersOffset))
        pkgWriter.writeUInt32(UInt32(dataSectionOffset))
        pkgWriter.writeBytes(cruidTableBytes)

        for desc in nameDescriptors {
            pkgWriter.writeUInt32(desc)
        }
        pkgWriter.writeBytes(nameStringsWriter.data)
        for (i, obj) in objects.enumerated() {
            pkgWriter.writeUInt32(obj.typeNameIndex)
            pkgWriter.writeUInt32(objOffsets[i])
        }
        pkgWriter.writeBytes(objDataWriter.data)

        var nodeWriter = BinaryWriter(capacity: 8 + pkgWriter.data.count)
        nodeWriter.writeUInt32(nodeId)
        nodeWriter.writeUInt32(UInt32(pkgWriter.data.count))
        nodeWriter.writeBytes(pkgWriter.data)
        return nodeWriter.data
    }

    // MARK: - Property Descriptor Table Helpers

    public static func parseProperties(in objectData: Data) throws -> [REDPropertyEntry] {
        guard objectData.count >= 2 else {
            throw REDPackageError.invalidPackage("Object buffer too small")
        }
        var r = BinaryReader(data: objectData)
        let propCount = Int(try r.readUInt16())
        let headerEnd = 2 + propCount * 8
        guard headerEnd <= objectData.count else {
            throw REDPackageError.invalidPackage("Property descriptor table out of bounds")
        }

        var metas = [(nameIdx: UInt16, typeIdx: UInt16, relOffset: Int)]()
        metas.reserveCapacity(propCount)
        for _ in 0..<propCount {
            let pn = try r.readUInt16()
            let pt = try r.readUInt16()
            let rel = Int(try r.readUInt32())
            metas.append((pn, pt, rel))
        }

        var result = [REDPropertyEntry]()
        result.reserveCapacity(propCount)
        for i in 0..<propCount {
            let start = metas[i].relOffset
            let end = (i + 1 < propCount) ? metas[i + 1].relOffset : objectData.count
            guard start >= headerEnd && end >= start && end <= objectData.count else {
                throw REDPackageError.invalidPackage("Property \(i) range invalid: \(start)..\(end)")
            }
            result.append(REDPropertyEntry(
                nameIndex: metas[i].nameIdx,
                typeIndex: metas[i].typeIdx,
                data: objectData.subdata(in: start..<end)
            ))
        }
        return result
    }

    public static func serializeProperties(_ properties: [REDPropertyEntry]) -> Data {
        let headerSize = 2 + properties.count * 8
        var w = BinaryWriter(capacity: headerSize + properties.reduce(0) { $0 + $1.data.count })
        w.writeUInt16(UInt16(properties.count))

        var currentOffset = headerSize
        for prop in properties {
            w.writeUInt16(prop.nameIndex)
            w.writeUInt16(prop.typeIndex)
            w.writeUInt32(UInt32(currentOffset))
            currentOffset += prop.data.count
        }
        for prop in properties {
            w.writeBytes(prop.data)
        }
        return w.data
    }

    /// Parses a nested struct inside a `REDPackage` array where the struct's end is inferred from its properties' fixed types.
    public func parseArrayStruct(in buffer: Data, at startOffset: Int) throws -> (properties: [REDPropertyEntry], nextOffset: Int) {
        guard startOffset + 2 <= buffer.count else {
            throw REDPackageError.invalidPackage("Array struct header out of bounds at \(startOffset)")
        }
        let propCount = Int(try BinaryReader.readUInt16(from: buffer, at: startOffset))
        let headerLen = 2 + propCount * 8
        guard startOffset + headerLen <= buffer.count else {
            throw REDPackageError.invalidPackage("Array struct descriptors out of bounds at \(startOffset)")
        }

        var metas = [(nameIdx: UInt16, typeIdx: UInt16, relOffset: Int)]()
        metas.reserveCapacity(propCount)
        for i in 0..<propCount {
            let off = startOffset + 2 + i * 8
            let pn = try BinaryReader.readUInt16(from: buffer, at: off)
            let pt = try BinaryReader.readUInt16(from: buffer, at: off + 2)
            let rel = Int(try BinaryReader.readUInt32(from: buffer, at: off + 4))
            metas.append((pn, pt, rel))
        }

        if propCount == 0 {
            return ([], startOffset + 2)
        }

        let firstRel = metas[0].relOffset
        let structOrigin = startOffset + headerLen - firstRel

        var entries = [REDPropertyEntry]()
        entries.reserveCapacity(propCount)
        var structEnd = startOffset + headerLen

        for i in 0..<propCount {
            let absStart = structOrigin + metas[i].relOffset
            let absEnd: Int
            if i + 1 < propCount {
                absEnd = structOrigin + metas[i + 1].relOffset
            } else {
                let typeName = name(at: metas[i].typeIdx)
                let size = try fixedSize(of: typeName, buffer: buffer, at: absStart)
                absEnd = absStart + size
                structEnd = absEnd
            }
            guard absStart >= startOffset + headerLen && absEnd >= absStart && absEnd <= buffer.count else {
                throw REDPackageError.invalidPackage("Array struct property \(i) out of bounds")
            }
            entries.append(REDPropertyEntry(
                nameIndex: metas[i].nameIdx,
                typeIndex: metas[i].typeIdx,
                data: buffer.subdata(in: absStart..<absEnd)
            ))
        }

        return (entries, structEnd)
    }

    public func serializeArrayStruct(_ properties: [REDPropertyEntry], baseRelOffset: Int) -> Data {
        let headerSize = 2 + properties.count * 8
        var w = BinaryWriter(capacity: headerSize + properties.reduce(0) { $0 + $1.data.count })
        w.writeUInt16(UInt16(properties.count))

        var rel = baseRelOffset
        for prop in properties {
            w.writeUInt16(prop.nameIndex)
            w.writeUInt16(prop.typeIndex)
            w.writeUInt32(UInt32(rel))
            rel += prop.data.count
        }
        for prop in properties {
            w.writeBytes(prop.data)
        }
        return w.data
    }

    private func fixedSize(of typeName: String, buffer: Data, at offset: Int) throws -> Int {
        switch typeName {
        case "Int8", "Uint8", "Bool":
            return 1
        case "Int16", "Uint16", "CName":
            return 2
        case "Int32", "Uint32", "Float":
            return 4
        case "Int64", "Uint64", "Double", "TweakDBID", "NodeRef":
            return 8
        case "CRUID":
            return 8
        default:
            if typeName.hasPrefix("gamedata") || typeName.hasPrefix("game") && !typeName.hasPrefix("array:") {
                // Most REDengine enums (e.g. gamedataDevelopmentPointType, gamedataProficiencyType, gamedataStatType) are 2-byte name indices.
                return 2
            }
            if typeName.hasPrefix("array:Int32") || typeName.hasPrefix("array:Uint32") || typeName.hasPrefix("array:Float") {
                let count = Int(try BinaryReader.readUInt32(from: buffer, at: offset))
                return 4 + count * 4
            }
            if typeName.hasPrefix("array:Uint16") || typeName.hasPrefix("array:Int16") || typeName.hasPrefix("array:CName") || typeName.hasPrefix("array:gamedata") {
                let count = Int(try BinaryReader.readUInt32(from: buffer, at: offset))
                return 4 + count * 2
            }
            throw REDPackageError.unsupportedPropertyFormat("Unknown fixed size for type \(typeName)")
        }
    }
}
