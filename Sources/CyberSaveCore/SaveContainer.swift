import Foundation

public enum SaveContainerError: Error, LocalizedError {
    case invalidHeader(String)
    case missingChunkTable
    case missingFooter
    case invalidNodeIndex(Int)
    case nodeOutOfBounds(name: String, offset: Int, size: Int, streamSize: Int)

    public var errorDescription: String? {
        switch self {
        case let .invalidHeader(msg):
            return "无效的 sav.dat 文件头：\(msg)"
        case .missingChunkTable:
            return "未找到 FZLC 压缩块表"
        case .missingFooter:
            return "未找到 EDON/ENOD 节点表尾标记"
        case let .invalidNodeIndex(idx):
            return "无效的节点索引：\(idx)"
        case let .nodeOutOfBounds(name, offset, size, streamSize):
            return "节点 \(name) 越界：offset=\(offset), size=\(size), streamSize=\(streamSize)"
        }
    }
}

public struct SaveNodeDescriptor: Identifiable, Hashable {
    public var id: Int
    public let name: String
    public let nameWasNegative: Bool
    public var nextId: Int32
    public var childId: Int32
    public var dataOffset: Int32
    public var dataSize: Int32

    public init(
        id: Int,
        name: String,
        nameWasNegative: Bool = true,
        nextId: Int32,
        childId: Int32,
        dataOffset: Int32,
        dataSize: Int32
    ) {
        self.id = id
        self.name = name
        self.nameWasNegative = nameWasNegative
        self.nextId = nextId
        self.childId = childId
        self.dataOffset = dataOffset
        self.dataSize = dataSize
    }
}

public struct SaveChunkInfo {
    public let fileOffset: UInt32
    public let compressedSize: UInt32
    public let decompressedSize: UInt32
}

/// Parses, edits, and re-serializes Cyberpunk 2077 `sav.dat` containers (`VASC`/`FZLC`/`4ZLX`/`EDON`/`ENOD`).
public final class SaveContainer {
    public static let defaultChunkSize = 262_144
    public static let minChunkTableSlots = 512

    public let saveVersion: UInt32
    public let gameVersion: UInt32
    public let preFzlcHeader: Data
    public let fzlcOffset: Int
    public private(set) var firstChunkOffset: Int
    public private(set) var uncompressedStream: Data
    public private(set) var nodes: [SaveNodeDescriptor]

    public init(
        saveVersion: UInt32,
        gameVersion: UInt32,
        preFzlcHeader: Data,
        fzlcOffset: Int,
        firstChunkOffset: Int,
        uncompressedStream: Data,
        nodes: [SaveNodeDescriptor]
    ) {
        self.saveVersion = saveVersion
        self.gameVersion = gameVersion
        self.preFzlcHeader = preFzlcHeader
        self.fzlcOffset = fzlcOffset
        self.firstChunkOffset = firstChunkOffset
        self.uncompressedStream = uncompressedStream
        self.nodes = nodes
    }

    public static func load(from url: URL) throws -> SaveContainer {
        let data = try Data(contentsOf: url)
        return try parse(data: data)
    }

    public static func parse(data: Data) throws -> SaveContainer {
        guard data.count >= 32 else {
            throw SaveContainerError.invalidHeader("文件过小 (\(data.count) bytes)")
        }

        let magic = String(bytes: data.subdata(in: 0..<4), encoding: .ascii)
        guard magic == "VASC" else {
            throw SaveContainerError.invalidHeader("期望 VASC，实际 \(magic ?? "<non-ascii>")")
        }

        let saveVersion = try BinaryReader.readUInt32(from: data, at: 4)
        let gameVersion = try BinaryReader.readUInt32(from: data, at: 8)

        guard let fzlcRange = data.range(of: Data("FZLC".utf8), options: [], in: 12..<min(data.count, 512)) else {
            throw SaveContainerError.missingChunkTable
        }
        let fzlcOffset = fzlcRange.lowerBound
        let preFzlcHeader = data.subdata(in: 0..<fzlcOffset)

        var reader = BinaryReader(data: data, offset: fzlcOffset + 4)
        let chunkCount = Int(try reader.readUInt32())
        guard chunkCount > 0 else {
            throw SaveContainerError.missingChunkTable
        }

        var chunks = [SaveChunkInfo]()
        chunks.reserveCapacity(chunkCount)
        for _ in 0..<chunkCount {
            let fileOffset = try reader.readUInt32()
            let compressedSize = try reader.readUInt32()
            let decompressedSize = try reader.readUInt32()
            chunks.append(SaveChunkInfo(fileOffset: fileOffset, compressedSize: compressedSize, decompressedSize: decompressedSize))
        }

        let firstChunkOffset = Int(chunks[0].fileOffset)
        var stream = Data()
        let totalDecompressed = chunks.reduce(0) { $0 + Int($1.decompressedSize) }
        stream.reserveCapacity(totalDecompressed)

        for chunk in chunks {
            let start = Int(chunk.fileOffset)
            let end = start + Int(chunk.compressedSize)
            guard start >= 0 && end <= data.count else {
                throw SaveContainerError.invalidHeader("块偏移越界 \(start)..\(end)")
            }
            let chunkBytes = data.subdata(in: start..<end)
            if chunkBytes.count >= 8, String(bytes: chunkBytes.subdata(in: 0..<4), encoding: .ascii) == "4ZLX" {
                let headerDecomp = Int(try BinaryReader.readUInt32(from: chunkBytes, at: 4))
                let expected = headerDecomp > 0 ? headerDecomp : Int(chunk.decompressedSize)
                let payload = chunkBytes.subdata(in: 8..<chunkBytes.count)
                let decompressed = try LZ4Codec.decompressBlock(payload, expectedSize: expected)
                stream.append(decompressed)
            } else {
                stream.append(chunkBytes)
            }
        }

        // Parse footer: last 8 bytes = nodeTableOffset (UInt32) + "ENOD"
        guard data.count >= 8 else {
            throw SaveContainerError.missingFooter
        }
        let endMagic = String(bytes: data.subdata(in: (data.count - 4)..<data.count), encoding: .ascii)
        guard endMagic == "ENOD" else {
            throw SaveContainerError.missingFooter
        }
        let nodeTableOffset = Int(try BinaryReader.readUInt32(from: data, at: data.count - 8))
        guard nodeTableOffset >= 0 && nodeTableOffset + 4 < data.count - 8 else {
            throw SaveContainerError.missingFooter
        }
        let edonMagic = String(bytes: data.subdata(in: nodeTableOffset..<(nodeTableOffset + 4)), encoding: .ascii)
        guard edonMagic == "EDON" else {
            throw SaveContainerError.missingFooter
        }

        var nodeReader = BinaryReader(data: data, offset: nodeTableOffset + 4)
        let nodeCount = try nodeReader.readPackedInt()
        var nodes = [SaveNodeDescriptor]()
        nodes.reserveCapacity(nodeCount)

        for idx in 0..<nodeCount {
            let rawLen = try nodeReader.readPackedInt()
            let wasNeg = rawLen < 0
            let byteLen = abs(rawLen)
            let nameBytes = try nodeReader.readBytes(byteLen)
            let name = String(bytes: nameBytes, encoding: .utf8) ?? String(decoding: nameBytes, as: UTF8.self)
            let nextId = try nodeReader.readInt32()
            let childId = try nodeReader.readInt32()
            let dataOffset = try nodeReader.readInt32()
            let dataSize = try nodeReader.readInt32()
            nodes.append(SaveNodeDescriptor(
                id: idx,
                name: name,
                nameWasNegative: wasNeg,
                nextId: nextId,
                childId: childId,
                dataOffset: dataOffset,
                dataSize: dataSize
            ))
        }

        return SaveContainer(
            saveVersion: saveVersion,
            gameVersion: gameVersion,
            preFzlcHeader: preFzlcHeader,
            fzlcOffset: fzlcOffset,
            firstChunkOffset: firstChunkOffset,
            uncompressedStream: stream,
            nodes: nodes
        )
    }

    public func topLevelNodes() -> [SaveNodeDescriptor] {
        var result = [SaveNodeDescriptor]()
        var cur = nodes.isEmpty ? -1 : 0
        var guardSet = Set<Int>()
        while cur >= 0 && cur < nodes.count && !guardSet.contains(cur) {
            guardSet.insert(cur)
            let node = nodes[cur]
            result.append(node)
            cur = Int(node.nextId)
        }
        return result
    }

    public func children(of nodeId: Int) -> [SaveNodeDescriptor] {
        guard nodeId >= 0 && nodeId < nodes.count else { return [] }
        var result = [SaveNodeDescriptor]()
        var cur = Int(nodes[nodeId].childId)
        var guardSet = Set<Int>()
        while cur >= 0 && cur < nodes.count && !guardSet.contains(cur) {
            guardSet.insert(cur)
            let node = nodes[cur]
            result.append(node)
            cur = Int(node.nextId)
        }
        return result
    }

    public func findFirstNode(named name: String) -> SaveNodeDescriptor? {
        nodes.first { $0.name == name }
    }

    public func nodeData(for nodeId: Int) throws -> Data {
        guard nodeId >= 0 && nodeId < nodes.count else {
            throw SaveContainerError.invalidNodeIndex(nodeId)
        }
        let node = nodes[nodeId]
        let streamOffset = Int(node.dataOffset) - firstChunkOffset
        let size = Int(node.dataSize)
        guard streamOffset >= 0 && size >= 0 && streamOffset + size <= uncompressedStream.count else {
            throw SaveContainerError.nodeOutOfBounds(name: node.name, offset: streamOffset, size: size, streamSize: uncompressedStream.count)
        }
        return uncompressedStream.subdata(in: streamOffset..<(streamOffset + size))
    }

    /// Replaces node bytes and shifts downstream node offsets and enclosing parent sizes.
    public func replaceNodeData(nodeId: Int, with newData: Data) throws {
        guard nodeId >= 0 && nodeId < nodes.count else {
            throw SaveContainerError.invalidNodeIndex(nodeId)
        }
        let oldNode = nodes[nodeId]
        let oldOffset = Int(oldNode.dataOffset)
        let oldSize = Int(oldNode.dataSize)
        let streamOffset = oldOffset - firstChunkOffset
        guard streamOffset >= 0 && oldSize >= 0 && streamOffset + oldSize <= uncompressedStream.count else {
            throw SaveContainerError.nodeOutOfBounds(name: oldNode.name, offset: streamOffset, size: oldSize, streamSize: uncompressedStream.count)
        }

        let delta = newData.count - oldSize
        uncompressedStream.replaceSubrange(streamOffset..<(streamOffset + oldSize), with: newData)

        if delta == 0 {
            return
        }

        let oldEnd = oldOffset + oldSize
        for i in 0..<nodes.count {
            if i == nodeId {
                nodes[i].dataSize = Int32(newData.count)
                continue
            }
            let off = Int(nodes[i].dataOffset)
            let sz = Int(nodes[i].dataSize)
            if off > oldOffset {
                nodes[i].dataOffset = Int32(off + delta)
            } else if off <= oldOffset && (off + sz) >= oldEnd && sz > oldSize {
                // Enclosing ancestor node
                nodes[i].dataSize = Int32(sz + delta)
            }
        }
    }

    /// Inserts a new `itemData` child node inside `inventory` at `insertNodeIndex`,
    /// splicing `precedingHeaderBytes + Int32(insertNodeIndex) + nodePayloadWithoutId` into `uncompressedStream`
    /// and updating all downstream offsets, tree links, and embedded 4-byte node IDs.
    @discardableResult
    public func insertInventoryChildNode(
        inventoryNodeId: Int,
        insertNodeIndex: Int,
        prevSiblingNodeId: Int?,
        streamInsertOffset: Int,
        precedingHeaderBytes: Data,
        nodePayloadWithoutId: Data
    ) throws -> Int {
        guard inventoryNodeId >= 0 && inventoryNodeId < nodes.count else {
            throw SaveContainerError.invalidNodeIndex(inventoryNodeId)
        }
        guard insertNodeIndex > inventoryNodeId && insertNodeIndex <= nodes.count else {
            throw SaveContainerError.invalidNodeIndex(insertNodeIndex)
        }
        guard streamInsertOffset >= 0 && streamInsertOffset <= uncompressedStream.count else {
            throw SaveContainerError.nodeOutOfBounds(
                name: "inventory_insert",
                offset: streamInsertOffset,
                size: 0,
                streamSize: uncompressedStream.count
            )
        }

        var nodePayload = BinaryWriter(capacity: 4 + nodePayloadWithoutId.count)
        nodePayload.writeInt32(Int32(insertNodeIndex))
        nodePayload.writeBytes(nodePayloadWithoutId)

        var insertedBytes = Data(capacity: precedingHeaderBytes.count + nodePayload.data.count)
        insertedBytes.append(precedingHeaderBytes)
        insertedBytes.append(nodePayload.data)
        let delta = insertedBytes.count

        uncompressedStream.replaceSubrange(streamInsertOffset..<streamInsertOffset, with: insertedBytes)

        let insertVirtualOffset = firstChunkOffset + streamInsertOffset

        // Determine the new node's nextId (before shifting)
        let rawNextId: Int32
        if let prevId = prevSiblingNodeId {
            rawNextId = nodes[prevId].nextId
        } else {
            rawNextId = nodes[inventoryNodeId].childId
        }
        let newNextId = rawNextId >= Int32(insertNodeIndex) ? rawNextId + 1 : rawNextId

        // Shift offsets, tree links, and embedded node IDs on existing nodes
        for i in 0..<nodes.count {
            if Int(nodes[i].dataOffset) >= insertVirtualOffset {
                nodes[i].dataOffset = Int32(Int(nodes[i].dataOffset) + delta)
            }
            if nodes[i].nextId >= Int32(insertNodeIndex) {
                nodes[i].nextId += 1
            }
            if nodes[i].childId >= Int32(insertNodeIndex) {
                nodes[i].childId += 1
            }
            if i >= insertNodeIndex {
                nodes[i].id = i + 1
                let streamOff = Int(nodes[i].dataOffset) - firstChunkOffset
                if streamOff >= 0 && streamOff + 4 <= uncompressedStream.count {
                    BinaryWriter.writeInt32(Int32(i + 1), into: &uncompressedStream, at: streamOff)
                }
            }
        }

        // Increase inventory node's enclosing size
        nodes[inventoryNodeId].dataSize += Int32(delta)

        // Relink predecessor to point to the inserted node
        if let prevId = prevSiblingNodeId {
            nodes[prevId].nextId = Int32(insertNodeIndex)
        } else {
            nodes[inventoryNodeId].childId = Int32(insertNodeIndex)
        }

        let newDescriptor = SaveNodeDescriptor(
            id: insertNodeIndex,
            name: "itemData",
            nameWasNegative: true,
            nextId: newNextId,
            childId: -1,
            dataOffset: Int32(insertVirtualOffset + precedingHeaderBytes.count),
            dataSize: Int32(nodePayload.data.count)
        )
        nodes.insert(newDescriptor, at: insertNodeIndex)
        return insertNodeIndex
    }

    /// Removes an `itemData` child node and its preceding SubInventory ItemInfo header bytes.
    public func deleteInventoryChildNode(
        inventoryNodeId: Int,
        nodeId: Int,
        headerByteCountBeforeNode: Int
    ) throws {
        guard inventoryNodeId >= 0 && inventoryNodeId < nodes.count,
              nodeId > inventoryNodeId && nodeId < nodes.count else {
            throw SaveContainerError.invalidNodeIndex(nodeId)
        }

        let target = nodes[nodeId]
        let nodeStreamStart = Int(target.dataOffset) - firstChunkOffset
        let removeStart = nodeStreamStart - headerByteCountBeforeNode
        let removeEnd = nodeStreamStart + Int(target.dataSize)
        guard removeStart >= 0 && removeEnd <= uncompressedStream.count else {
            throw SaveContainerError.nodeOutOfBounds(
                name: target.name,
                offset: removeStart,
                size: removeEnd - removeStart,
                streamSize: uncompressedStream.count
            )
        }

        let delta = removeEnd - removeStart
        let deletedNextId = target.nextId

        // Relink predecessor (either inventory.childId or a sibling's nextId)
        if nodes[inventoryNodeId].childId == Int32(nodeId) {
            nodes[inventoryNodeId].childId = deletedNextId
        } else if let prevIdx = nodes.firstIndex(where: { $0.nextId == Int32(nodeId) }) {
            nodes[prevIdx].nextId = deletedNextId
        }

        uncompressedStream.removeSubrange(removeStart..<removeEnd)

        let removedVirtualStart = Int(target.dataOffset)
        nodes.remove(at: nodeId)
        nodes[inventoryNodeId].dataSize -= Int32(delta)

        for i in 0..<nodes.count {
            if Int(nodes[i].dataOffset) > removedVirtualStart {
                nodes[i].dataOffset -= Int32(delta)
            }
            if nodes[i].nextId > Int32(nodeId) {
                nodes[i].nextId -= 1
            }
            if nodes[i].childId > Int32(nodeId) {
                nodes[i].childId -= 1
            }
            if i >= nodeId {
                nodes[i].id = i
                let streamOff = Int(nodes[i].dataOffset) - firstChunkOffset
                if streamOff >= 0 && streamOff + 4 <= uncompressedStream.count {
                    BinaryWriter.writeInt32(Int32(i), into: &uncompressedStream, at: streamOff)
                }
            }
        }
    }

    public func nextUniqueItemCounter() throws -> UInt16 {
        guard let counterNode = findFirstNode(named: "UniqueItemCounter") else {
            return UInt16.random(in: 2000...60000)
        }
        var payload = try nodeData(for: counterNode.id)
        guard payload.count >= 6 else {
            return UInt16.random(in: 2000...60000)
        }
        let current = try BinaryReader.readUInt16(from: payload, at: 4)
        let nextVal = current &+ 1
        let base = payload.startIndex + 4
        payload[base] = UInt8(nextVal & 0xFF)
        payload[base + 1] = UInt8((nextVal >> 8) & 0xFF)
        try replaceNodeData(nodeId: counterNode.id, with: payload)
        return nextVal
    }

    public func writeUInt32(_ value: UInt32, atStreamOffset offset: Int) throws {
        guard offset >= 0 && offset + 4 <= uncompressedStream.count else {
            throw SaveContainerError.nodeOutOfBounds(name: "stream_write", offset: offset, size: 4, streamSize: uncompressedStream.count)
        }
        BinaryWriter.writeUInt32(value, into: &uncompressedStream, at: offset)
    }

    public func serialize() -> Data {
        let chunkSize = SaveContainer.defaultChunkSize
        let totalStream = uncompressedStream.count
        let numChunks = max(1, (totalStream + chunkSize - 1) / chunkSize)

        let existingSlots = max(SaveContainer.minChunkTableSlots, (firstChunkOffset - (fzlcOffset + 8)) / 12)
        let slots = max(existingSlots, numChunks)
        let targetFirstChunkOffset = fzlcOffset + 8 + slots * 12
        let offsetShift = targetFirstChunkOffset - firstChunkOffset

        var compressedChunks = [(compressed: Data, decompressedSize: Int)]()
        compressedChunks.reserveCapacity(numChunks)

        var cursor = 0
        while cursor < totalStream {
            let end = min(cursor + chunkSize, totalStream)
            let slice = uncompressedStream.subdata(in: cursor..<end)
            let lz4Payload = LZ4Codec.compressBlock(slice)
            var chunkWriter = BinaryWriter(capacity: 8 + lz4Payload.count)
            chunkWriter.writeASCII("4ZLX")
            chunkWriter.writeUInt32(UInt32(slice.count))
            chunkWriter.writeBytes(lz4Payload)
            compressedChunks.append((chunkWriter.data, slice.count))
            cursor = end
        }
        if compressedChunks.isEmpty {
            var chunkWriter = BinaryWriter(capacity: 8)
            chunkWriter.writeASCII("4ZLX")
            chunkWriter.writeUInt32(0)
            compressedChunks.append((chunkWriter.data, 0))
        }

        var writer = BinaryWriter(capacity: targetFirstChunkOffset + totalStream / 2 + nodes.count * 32)
        writer.writeBytes(preFzlcHeader)
        writer.writeASCII("FZLC")
        writer.writeUInt32(UInt32(compressedChunks.count))

        var currentFileOffset = targetFirstChunkOffset
        for chunk in compressedChunks {
            writer.writeUInt32(UInt32(currentFileOffset))
            writer.writeUInt32(UInt32(chunk.compressed.count))
            writer.writeUInt32(UInt32(chunk.decompressedSize))
            currentFileOffset += chunk.compressed.count
        }

        // Pad remaining table slots up to targetFirstChunkOffset
        let padding = targetFirstChunkOffset - writer.data.count
        if padding > 0 {
            writer.writeZeroes(padding)
        }

        // Write chunks
        for chunk in compressedChunks {
            writer.writeBytes(chunk.compressed)
        }

        // Write EDON node table
        let nodeTableOffset = writer.data.count
        writer.writeASCII("EDON")
        writer.writePackedInt(nodes.count)
        for node in nodes {
            let nameBytes = Data(node.name.utf8)
            let packedLen = node.nameWasNegative ? -nameBytes.count : nameBytes.count
            writer.writePackedInt(packedLen)
            writer.writeBytes(nameBytes)
            writer.writeInt32(node.nextId)
            writer.writeInt32(node.childId)
            writer.writeInt32(node.dataOffset + Int32(offsetShift))
            writer.writeInt32(node.dataSize)
        }

        writer.writeUInt32(UInt32(nodeTableOffset))
        writer.writeASCII("ENOD")
        return writer.data
    }

    public func writeAtomically(to url: URL) throws {
        let serialized = serialize()
        let dir = url.deletingLastPathComponent()
        let tempURL = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        try serialized.write(to: tempURL, options: .atomic)
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
        } else {
            try FileManager.default.moveItem(at: tempURL, to: url)
        }
    }
}
