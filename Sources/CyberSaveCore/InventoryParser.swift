import Foundation

public enum ItemQualityTier: Int, CaseIterable, Identifiable, Sendable {
    case common = 0
    case uncommon = 1
    case rare = 2
    case epic = 3
    case legendary = 4

    public var id: Int { rawValue }

    public func localizedName(for language: AppLanguage, plusLevel: Int = 0) -> String {
        let plusSuffix = plusLevel >= 2 ? "++" : (plusLevel == 1 ? "+" : "")
        let isEnglish = language.effectiveLanguage == .english
        let base: String
        switch self {
        case .common: base = isEnglish ? "Tier 1 (Common)" : "普通 (Tier 1)"
        case .uncommon: base = isEnglish ? "Tier 2 (Uncommon)" : "精良 (Tier 2)"
        case .rare: base = isEnglish ? "Tier 3 (Rare)" : "稀有 (Tier 3)"
        case .epic: base = isEnglish ? "Tier 4 (Epic)" : "史诗 (Tier 4)"
        case .legendary: base = isEnglish ? "Tier 5 (Legendary)" : "传说 (Tier 5)"
        }
        return base + plusSuffix
    }

    public var chineseName: String {
        localizedName(for: .zhHans)
    }

    public var shortBadgeText: String {
        "Tier \(rawValue + 1)"
    }
}

public struct InventoryItemModel: Identifiable, Hashable {
    public let id: Int // nodeId of itemData
    public let subInventoryId: UInt64
    public let headerBytesBeforeNode: Int
    public let tweakCRC32: UInt32
    public let tweakLength: UInt8
    public let seed: UInt32
    public let itemStructure: UInt8
    public let uniqueCounter: UInt16
    public let itemInfoFlags: UInt8
    public var flags: UInt8
    public let creationTime: UInt32
    public var quantity: UInt32?
    public let hasQuantity: Bool
    public let hasExtendedData: Bool
    public var qualityTier: ItemQualityTier?
    public var isItemPlus: Int
    public var itemLevel: Float?
    public let hasStatsRecord: Bool
    public let rootSlotPartPresetKey: UInt64
    public let requiredLevel: Float?

    public var tweakRawKey: UInt64 {
        TweakDBDictionary.makeKey(crc32: tweakCRC32, length: tweakLength)
    }

    public var knownInfo: TweakDBItemInfo? {
        TweakDBDictionary.lookup(crc32: tweakCRC32, length: tweakLength)
    }

    public func displayName(for language: AppLanguage) -> String {
        knownInfo?.localizedName(for: language)
            ?? String(format: "%@ (0x%08X / %d)", language.effectiveLanguage == .english ? "Unknown Item" : "未知物品", tweakCRC32, tweakLength)
    }

    public var displayName: String {
        displayName(for: .zhHans)
    }

    public var tweakIDDisplay: String {
        knownInfo?.tweakDBID ?? String(format: "CRC32:0x%08X (len:%d)", tweakCRC32, tweakLength)
    }

    public func category(for language: AppLanguage) -> String {
        if let info = knownInfo {
            return info.localizedCategory(for: language)
        }
        let isEnglish = language.effectiveLanguage == .english
        return hasQuantity ? (isEnglish ? "Stackable Item" : "可堆叠物品") : (isEnglish ? "Equipment / Item" : "装备/独立物品")
    }

    public var category: String {
        category(for: .zhHans)
    }

    public var isMoney: Bool {
        tweakCRC32 == TweakDBDictionary.moneyCRC32 && tweakLength == TweakDBDictionary.moneyLength
    }

    public var isSimpleStackable: Bool {
        hasQuantity
    }

    public var isQuestItem: Bool {
        get { (flags & 0x01) != 0 }
        set {
            if newValue { flags |= 0x01 } else { flags &= ~0x01 }
        }
    }

    public var isNotUnequippable: Bool {
        get { (flags & 0x02) != 0 }
        set {
            if newValue { flags |= 0x02 } else { flags &= ~0x02 }
        }
    }

    public var tierBadgeText: String? {
        guard let q = qualityTier else { return nil }
        let suffix = isItemPlus >= 2 ? "++" : (isItemPlus == 1 ? "+" : "")
        return q.shortBadgeText + suffix
    }
}

public struct SubInventoryInsertionTarget {
    public let inventoryNodeId: Int
    public let playerSubInventoryCountOffsetInNode: Int
    public let insertNodeIndex: Int
    public let prevSiblingNodeId: Int?
    public let insertStreamOffset: Int
    public let existingSeeds: Set<UInt32>
}

// MARK: - Patch 2.5 Optimized Stats Manager

public final class OptimizedStatsManager {
    private static let sizeMask: UInt32 = 0x3FFF_FFFF
    private static let kindShift: UInt32 = 30
    private static let modifiersKind: UInt32 = 0

    private static let qualityHash = fnv1a64("Quality")
    private static let isItemPlusHash = fnv1a64("IsItemPlus")
    private static let itemLevelHash = fnv1a64("ItemLevel")
    private static let powerLevelHash = fnv1a64("PowerLevel")
    private static let lootLevelHash = fnv1a64("LootLevel")

    public static func fnv1a64(_ s: String) -> UInt64 {
        var h: UInt64 = 0xCBF29CE484222325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001B3
        }
        return h
    }

    private struct OptimizedEntry {
        var bufferSliceIndices: [UInt16]
        var inactiveStatsIndices: [UInt16]
        var entityHash: UInt64
        var seed: UInt32
        var recordIDIndex: UInt16
        var idType: String // "EntityID" or "ItemID"
        var rawProperties: [REDPropertyEntry]
    }

    private struct BufferSlice {
        var offset: UInt32
        var combined: UInt32
        var kind: UInt32 { combined >> OptimizedStatsManager.kindShift }
        var length: Int { Int(combined & OptimizedStatsManager.sizeMask) }
    }

    private enum ParsedModifier {
        case constant(statHash: UInt64, modifierType: UInt32, value: Float)
        case raw(Data)
    }

    private let package: REDPackage
    private var entries: [OptimizedEntry] = []
    private var slices: [BufferSlice] = []
    private var inactiveStats: [String] = []
    private var records: [UInt64] = []
    private var sharedDataBuffer: Data = Data()
    private var usedBufferEnd: Int = 0
    private var isDirty: Bool = false

    private var indexByHash: [UInt64: Int] = [:]
    private var indexByRecordAndSeed: [UInt64: Int] = [:]

    public init?(package: REDPackage) {
        guard !package.objects.isEmpty,
              let props = try? REDPackage.parseProperties(in: package.objects[0].data) else {
            return nil
        }
        self.package = package

        var valuesOptData: Data?
        var slicesData: Data?
        var inactiveData: Data?
        var recordsData: Data?
        var sdbData: Data?

        for prop in props {
            switch package.name(at: prop.nameIndex) {
            case "valuesOptimized": valuesOptData = prop.data
            case "sharedBufferSlices": slicesData = prop.data
            case "sharedInactiveStats": inactiveData = prop.data
            case "sharedRecordId": recordsData = prop.data
            case "sharedDataBuffer": sdbData = prop.data
            default: break
            }
        }

        guard let valuesOptData, let slicesData, let recordsData, let sdbData, sdbData.count >= 4 else {
            return nil
        }

        self.sharedDataBuffer = sdbData.subdata(in: 4..<sdbData.count)
        self.records = Self.parseRecords(recordsData)
        self.inactiveStats = Self.parseInactiveStats(inactiveData, pkg: package)
        self.slices = Self.parseSlices(slicesData, pkg: package)
        self.entries = Self.parseEntries(valuesOptData, pkg: package)
        self.usedBufferEnd = self.slices.map { Int($0.offset) + $0.length }.max() ?? 0
        rebuildIndices()
    }

    private func rebuildIndices() {
        indexByHash.removeAll(keepingCapacity: true)
        indexByRecordAndSeed.removeAll(keepingCapacity: true)
        for (i, entry) in entries.enumerated() {
            if entry.idType == "ItemID" {
                indexByHash[entry.entityHash] = i
            }
            if entry.recordIDIndex < records.count {
                let rec = records[Int(entry.recordIDIndex)]
                let fallbackKey = rec ^ (UInt64(entry.seed) &* 0x9E3779B97F4A7C15)
                indexByRecordAndSeed[fallbackKey] = i
            }
        }
    }

    public func readItemStats(tweakKey: UInt64, seed: UInt32, uniqueCounter: UInt16) -> (quality: ItemQualityTier?, plus: Int, level: Float?, found: Bool) {
        guard let idx = entryIndex(tweakKey: tweakKey, seed: seed, uniqueCounter: uniqueCounter) else {
            return (nil, 0, nil, false)
        }
        let entry = entries[idx]
        var qualitySum: Float = 0
        var hasQuality = false
        var plusSum: Float = 0
        var itemLevel: Float?
        var powerLevel: Float?
        var lootLevel: Float?

        for sliceIdx in entry.bufferSliceIndices where Int(sliceIdx) < slices.count {
            let slice = slices[Int(sliceIdx)]
            guard slice.kind == Self.modifiersKind else { continue }
            for mod in parseModifiers(in: slice) {
                if case let .constant(statHash, modType, val) = mod {
                    if statHash == Self.qualityHash {
                        hasQuality = true
                        if modType == 0 { qualitySum += val } else if modType == 2 && val > 0 { qualitySum = val }
                    } else if statHash == Self.isItemPlusHash {
                        plusSum += val
                    } else if statHash == Self.itemLevelHash {
                        itemLevel = val
                    } else if statHash == Self.powerLevelHash && val > 0 {
                        powerLevel = val
                    } else if statHash == Self.lootLevelHash && val > 0 {
                        lootLevel = val
                    }
                }
            }
        }

        let tier = hasQuality ? ItemQualityTier(rawValue: max(0, min(4, Int(qualitySum.rounded())))) : nil
        let plus = max(0, min(2, Int(plusSum.rounded())))
        let resolvedLevel = itemLevel ?? powerLevel ?? lootLevel
        return (tier, plus, resolvedLevel, true)
    }

    public func setItemStats(
        tweakKey: UInt64,
        seed: UInt32,
        uniqueCounter: UInt16,
        quality: ItemQualityTier?,
        plusLevel: Int,
        itemLevel: Float?
    ) {
        let entryIdx: Int
        if let existing = entryIndex(tweakKey: tweakKey, seed: seed, uniqueCounter: uniqueCounter) {
            entryIdx = existing
        } else {
            let recIdx = ensureRecordIndex(tweakKey)
            let hash = InventoryAndStatsParser.itemIdHash(tweakDBID: tweakKey, seed: seed, uniqueCounter: uniqueCounter)
            let newEntry = OptimizedEntry(
                bufferSliceIndices: [],
                inactiveStatsIndices: [],
                entityHash: hash,
                seed: seed,
                recordIDIndex: recIdx,
                idType: "ItemID",
                rawProperties: []
            )
            entries.append(newEntry)
            entryIdx = entries.count - 1
            rebuildIndices()
        }

        var entry = entries[entryIdx]
        var keptSliceIndices = [UInt16]()
        var existingMods = [ParsedModifier]()

        for sIdx in entry.bufferSliceIndices where Int(sIdx) < slices.count {
            let slice = slices[Int(sIdx)]
            if slice.kind == Self.modifiersKind {
                existingMods.append(contentsOf: parseModifiers(in: slice))
            } else {
                keptSliceIndices.append(sIdx)
            }
        }

        // Remove old Quality / IsItemPlus / ItemLevel / PowerLevel constant modifiers, keep everything else intact
        var newMods = existingMods.filter { mod in
            if case let .constant(h, _, _) = mod {
                return h != Self.qualityHash && h != Self.isItemPlusHash && h != Self.itemLevelHash && h != Self.powerLevelHash
            }
            return true
        }

        if let quality {
            newMods.append(.constant(statHash: Self.qualityHash, modifierType: 0, value: Float(quality.rawValue)))
        }
        if plusLevel > 0 {
            newMods.append(.constant(statHash: Self.isItemPlusHash, modifierType: 0, value: Float(plusLevel)))
            if let idx = ensureInactiveStat("IsItemPlus"), !entry.inactiveStatsIndices.contains(idx) {
                entry.inactiveStatsIndices.append(idx)
            }
        }
        if let itemLevel, itemLevel > 0 {
            newMods.append(.constant(statHash: Self.itemLevelHash, modifierType: 0, value: itemLevel))
            newMods.append(.constant(statHash: Self.powerLevelHash, modifierType: 0, value: itemLevel))
        }

        let newSliceBytes = serializeModifiers(newMods)
        if !newSliceBytes.isEmpty {
            let newSliceIdx = appendSlice(kind: Self.modifiersKind, bytes: newSliceBytes)
            keptSliceIndices.insert(newSliceIdx, at: 0)
        }
        entry.bufferSliceIndices = keptSliceIndices
        entries[entryIdx] = entry
        isDirty = true
    }

    public func containsSeed(_ seed: UInt32) -> Bool {
        entries.contains { $0.seed == seed }
    }

    public func removeItemStats(tweakKey: UInt64, seed: UInt32, uniqueCounter: UInt16) {
        guard let idx = entryIndex(tweakKey: tweakKey, seed: seed, uniqueCounter: uniqueCounter) else { return }
        entries.remove(at: idx)
        rebuildIndices()
        isDirty = true
    }

    // MARK: - Player Entity Permanent Stat Modifiers

    public static let playerEntityHash: UInt64 = 1

    public struct EntityStatModifier: Hashable, Sendable {
        public let statHash: UInt64
        public let modifierType: UInt32
        public let value: Float

        public init(statHash: UInt64, modifierType: UInt32, value: Float) {
            self.statHash = statHash
            self.modifierType = modifierType
            self.value = value
        }
    }

    /// Returns all `EntityID` entries (non-ItemID) and their entity hashes.
    public func entityEntryHashes() -> [UInt64] {
        entries.filter { $0.idType == "EntityID" }.map(\.entityHash)
    }

    /// Reads all constant stat modifiers on a given entity (defaults to Player V, `entityHash == 1`).
    public func readEntityConstantModifiers(entityHash: UInt64 = OptimizedStatsManager.playerEntityHash) -> [EntityStatModifier] {
        guard let idx = entries.firstIndex(where: { $0.idType == "EntityID" && $0.entityHash == entityHash }) else {
            return []
        }
        var result = [EntityStatModifier]()
        for sliceIdx in entries[idx].bufferSliceIndices where Int(sliceIdx) < slices.count {
            let slice = slices[Int(sliceIdx)]
            guard slice.kind == Self.modifiersKind else { continue }
            for mod in parseModifiers(in: slice) {
                if case let .constant(statHash, modType, val) = mod {
                    result.append(EntityStatModifier(statHash: statHash, modifierType: modType, value: val))
                }
            }
        }
        return result
    }

    /// Sums all Additive (`modifierType == 0`) constant modifiers for `statName` on Player V.
    public func readPlayerAdditiveBonus(statName: String) -> Float {
        let hash = Self.fnv1a64(statName)
        return readEntityConstantModifiers(entityHash: Self.playerEntityHash)
            .filter { $0.statHash == hash && $0.modifierType == 0 }
            .reduce(0) { $0 + $1.value }
    }

    /// Replaces all Additive (`modifierType == 0`) constant modifiers for `statName` on Player V
    /// with a single modifier of `value` (or removes them if `value == 0`), preserving all other modifiers verbatim.
    public func setPlayerAdditiveBonus(statName: String, value: Float) {
        let statHash = Self.fnv1a64(statName)
        let entryIdx: Int
        if let existing = entries.firstIndex(where: { $0.idType == "EntityID" && $0.entityHash == Self.playerEntityHash }) {
            entryIdx = existing
        } else {
            let newEntry = OptimizedEntry(
                bufferSliceIndices: [],
                inactiveStatsIndices: [],
                entityHash: Self.playerEntityHash,
                seed: 0,
                recordIDIndex: 0,
                idType: "EntityID",
                rawProperties: []
            )
            entries.append(newEntry)
            entryIdx = entries.count - 1
        }

        var entry = entries[entryIdx]
        var keptSliceIndices = [UInt16]()
        var existingMods = [ParsedModifier]()

        for sIdx in entry.bufferSliceIndices where Int(sIdx) < slices.count {
            let slice = slices[Int(sIdx)]
            if slice.kind == Self.modifiersKind {
                existingMods.append(contentsOf: parseModifiers(in: slice))
            } else {
                keptSliceIndices.append(sIdx)
            }
        }

        var newMods = existingMods.filter { mod in
            if case let .constant(h, modType, _) = mod {
                return !(h == statHash && modType == 0)
            }
            return true
        }

        if abs(value) > 0.0001 {
            newMods.append(.constant(statHash: statHash, modifierType: 0, value: value))
        }

        let newSliceBytes = serializeModifiers(newMods)
        if !newSliceBytes.isEmpty {
            let newSliceIdx = appendSlice(kind: Self.modifiersKind, bytes: newSliceBytes)
            keptSliceIndices.insert(newSliceIdx, at: 0)
        }
        entry.bufferSliceIndices = keptSliceIndices
        entries[entryIdx] = entry
        isDirty = true
    }

    /// Reads the Multiplier (`modifierType == 2`) constant modifier for `statName` on Player V, if any.
    public func readPlayerMultiplier(statName: String) -> Float? {
        let hash = Self.fnv1a64(statName)
        return readEntityConstantModifiers(entityHash: Self.playerEntityHash)
            .first(where: { $0.statHash == hash && $0.modifierType == 2 })?
            .value
    }

    /// Sets or removes a Multiplier (`modifierType == 2`) constant modifier for `statName` on Player V.
    /// Pass `nil` to remove the multiplier and restore vanilla calculation.
    public func setPlayerMultiplier(statName: String, value: Float?) {
        let statHash = Self.fnv1a64(statName)
        let entryIdx: Int
        if let existing = entries.firstIndex(where: { $0.idType == "EntityID" && $0.entityHash == Self.playerEntityHash }) {
            entryIdx = existing
        } else {
            guard value != nil else { return }
            let newEntry = OptimizedEntry(
                bufferSliceIndices: [],
                inactiveStatsIndices: [],
                entityHash: Self.playerEntityHash,
                seed: 0,
                recordIDIndex: 0,
                idType: "EntityID",
                rawProperties: []
            )
            entries.append(newEntry)
            entryIdx = entries.count - 1
        }

        var entry = entries[entryIdx]
        var keptSliceIndices = [UInt16]()
        var existingMods = [ParsedModifier]()

        for sIdx in entry.bufferSliceIndices where Int(sIdx) < slices.count {
            let slice = slices[Int(sIdx)]
            if slice.kind == Self.modifiersKind {
                existingMods.append(contentsOf: parseModifiers(in: slice))
            } else {
                keptSliceIndices.append(sIdx)
            }
        }

        var newMods = existingMods.filter { mod in
            if case let .constant(h, modType, _) = mod {
                return !(h == statHash && modType == 2)
            }
            return true
        }

        if let value {
            newMods.append(.constant(statHash: statHash, modifierType: 2, value: value))
        }

        let newSliceBytes = serializeModifiers(newMods)
        if !newSliceBytes.isEmpty {
            let newSliceIdx = appendSlice(kind: Self.modifiersKind, bytes: newSliceBytes)
            keptSliceIndices.insert(newSliceIdx, at: 0)
        }
        entry.bufferSliceIndices = keptSliceIndices
        entries[entryIdx] = entry
        isDirty = true
    }

    public func flushIfNeeded(into container: SaveContainer) throws {
        guard isDirty, let statsNode = container.findFirstNode(named: "StatsSystem") else { return }
        package.nodeId = UInt32(statsNode.id)
        var props = try REDPackage.parseProperties(in: package.objects[0].data)

        // Update valuesOptimized
        if let idx = props.firstIndex(where: { package.name(at: $0.nameIndex) == "valuesOptimized" }) {
            props[idx].data = serializeEntries()
        }
        // Update sharedBufferSlices
        if let idx = props.firstIndex(where: { package.name(at: $0.nameIndex) == "sharedBufferSlices" }) {
            props[idx].data = serializeSlices()
        }
        // Update sharedInactiveStats
        if let idx = props.firstIndex(where: { package.name(at: $0.nameIndex) == "sharedInactiveStats" }) {
            props[idx].data = serializeInactiveStats()
        }
        // Update sharedRecordId
        if let idx = props.firstIndex(where: { package.name(at: $0.nameIndex) == "sharedRecordId" }) {
            props[idx].data = serializeRecords()
        }
        // Update sharedDataBuffer
        if let idx = props.firstIndex(where: { package.name(at: $0.nameIndex) == "sharedDataBuffer" }) {
            var w = BinaryWriter(capacity: 4 + sharedDataBuffer.count)
            w.writeUInt32(UInt32(sharedDataBuffer.count))
            w.writeBytes(sharedDataBuffer)
            props[idx].data = w.data
        }

        package.objects[0].data = REDPackage.serializeProperties(props)
        let newPayload = package.serializeNodePayload()
        try container.replaceNodeData(nodeId: statsNode.id, with: newPayload)
        isDirty = false
    }

    // MARK: - Internals

    private func entryIndex(tweakKey: UInt64, seed: UInt32, uniqueCounter: UInt16) -> Int? {
        let h1 = InventoryAndStatsParser.itemIdHash(tweakDBID: tweakKey, seed: seed, uniqueCounter: uniqueCounter)
        if let idx = indexByHash[h1] { return idx }
        if uniqueCounter != 0 {
            let h0 = InventoryAndStatsParser.itemIdHash(tweakDBID: tweakKey, seed: seed, uniqueCounter: 0)
            if let idx = indexByHash[h0] { return idx }
        }
        let fallbackKey = tweakKey ^ (UInt64(seed) &* 0x9E3779B97F4A7C15)
        return indexByRecordAndSeed[fallbackKey]
    }

    private func ensureRecordIndex(_ tweakKey: UInt64) -> UInt16 {
        if let existing = records.firstIndex(of: tweakKey) {
            return UInt16(existing)
        }
        records.append(tweakKey)
        return UInt16(records.count - 1)
    }

    private func ensureInactiveStat(_ name: String) -> UInt16? {
        if let existing = inactiveStats.firstIndex(of: name) {
            return UInt16(existing)
        }
        _ = package.ensureName(name)
        inactiveStats.append(name)
        return UInt16(inactiveStats.count - 1)
    }

    private func appendSlice(kind: UInt32, bytes: Data) -> UInt16 {
        // Deduplicate if an identical slice already exists
        for (i, sl) in slices.enumerated() where sl.kind == kind && sl.length == bytes.count {
            let start = Int(sl.offset)
            let end = start + sl.length
            if end <= sharedDataBuffer.count && sharedDataBuffer.subdata(in: start..<end) == bytes {
                return UInt16(i)
            }
        }

        let needed = usedBufferEnd + bytes.count
        if needed > sharedDataBuffer.count {
            var cap = max(1024, sharedDataBuffer.count)
            while cap < needed { cap *= 2 }
            sharedDataBuffer.append(Data(repeating: 0, count: cap - sharedDataBuffer.count))
        }

        sharedDataBuffer.replaceSubrange(usedBufferEnd..<(usedBufferEnd + bytes.count), with: bytes)
        let newSlice = BufferSlice(
            offset: UInt32(usedBufferEnd),
            combined: UInt32(bytes.count) | (kind << Self.kindShift)
        )
        usedBufferEnd += bytes.count
        slices.append(newSlice)
        return UInt16(slices.count - 1)
    }

    private func parseModifiers(in slice: BufferSlice) -> [ParsedModifier] {
        let start = Int(slice.offset)
        let end = start + slice.length
        guard start >= 0 && end <= sharedDataBuffer.count else { return [] }
        let sub = sharedDataBuffer.subdata(in: start..<end)
        var r = BinaryReader(data: sub)
        var result = [ParsedModifier]()

        while !r.isAtEnd {
            let modStart = r.offset
            guard let clsLenRaw = try? r.readPackedInt() else { break }
            let clsLen = abs(clsLenRaw)
            guard let clsData = try? r.readBytes(clsLen),
                  let clsName = String(bytes: clsData, encoding: .utf8),
                  let statHash = try? r.readUInt64(),
                  let modType = try? r.readUInt32() else { break }

            switch clsName {
            case "gameConstantStatModifier":
                guard let val = try? r.readFloat() else { return result }
                result.append(.constant(statHash: statHash, modifierType: modType, value: val))
            case "gameCombinedStatModifier":
                guard (try? r.skip(20)) != nil else { return result } // refStat(8)+op(4)+rel(4)+val(4)
                result.append(.raw(sub.subdata(in: modStart..<r.offset)))
            case "gameCurveStatModifier":
                guard let l1 = try? r.readPackedInt(),
                      (try? r.skip(abs(l1))) != nil,
                      let l2 = try? r.readPackedInt(),
                      (try? r.skip(abs(l2) + 12)) != nil else { return result }
                result.append(.raw(sub.subdata(in: modStart..<r.offset)))
            default:
                // Unknown modifier type: preserve remainder of slice verbatim and stop
                result.append(.raw(sub.subdata(in: modStart..<sub.count)))
                return result
            }
        }
        return result
    }

    private func serializeModifiers(_ mods: [ParsedModifier]) -> Data {
        var w = BinaryWriter()
        let clsBytes = Data("gameConstantStatModifier".utf8)
        for mod in mods {
            switch mod {
            case let .constant(statHash, modType, val):
                w.writePackedInt(-clsBytes.count)
                w.writeBytes(clsBytes)
                w.writeUInt64(statHash)
                w.writeUInt32(modType)
                w.writeFloat(val)
            case let .raw(rawBytes):
                w.writeBytes(rawBytes)
            }
        }
        return w.data
    }

    // MARK: - Array Parsers / Serializers

    private static func parseRecords(_ data: Data) -> [UInt64] {
        guard data.count >= 4 else { return [] }
        let cnt = Int((try? BinaryReader.readUInt32(from: data, at: 0)) ?? 0)
        var res = [UInt64]()
        res.reserveCapacity(cnt)
        for i in 0..<cnt where 4 + i * 8 + 8 <= data.count {
            let lo = UInt64((try? BinaryReader.readUInt32(from: data, at: 4 + i * 8)) ?? 0)
            let hi = UInt64((try? BinaryReader.readUInt32(from: data, at: 8 + i * 8)) ?? 0)
            res.append(lo | (hi << 32))
        }
        return res
    }

    private func serializeRecords() -> Data {
        var w = BinaryWriter(capacity: 4 + records.count * 8)
        w.writeUInt32(UInt32(records.count))
        for rec in records {
            w.writeUInt64(rec)
        }
        return w.data
    }

    private static func parseInactiveStats(_ data: Data?, pkg: REDPackage) -> [String] {
        guard let data, data.count >= 4 else { return [] }
        let cnt = Int((try? BinaryReader.readUInt32(from: data, at: 0)) ?? 0)
        var res = [String]()
        for i in 0..<cnt where 4 + i * 2 + 2 <= data.count {
            let idx = (try? BinaryReader.readUInt16(from: data, at: 4 + i * 2)) ?? 0
            res.append(pkg.name(at: idx))
        }
        return res
    }

    private func serializeInactiveStats() -> Data {
        var w = BinaryWriter(capacity: 4 + inactiveStats.count * 2)
        w.writeUInt32(UInt32(inactiveStats.count))
        for s in inactiveStats {
            w.writeUInt16(package.ensureName(s))
        }
        return w.data
    }

    private static func parseSlices(_ data: Data, pkg: REDPackage) -> [BufferSlice] {
        guard data.count >= 4 else { return [] }
        let cnt = Int((try? BinaryReader.readUInt32(from: data, at: 0)) ?? 0)
        var res = [BufferSlice]()
        res.reserveCapacity(cnt)
        var pos = 4
        for _ in 0..<cnt {
            guard let (props, nextPos) = try? pkg.parseArrayStruct(in: data, at: pos) else { break }
            pos = nextPos
            var off: UInt32 = 0
            var comb: UInt32 = 0
            for p in props {
                switch pkg.name(at: p.nameIndex) {
                case "offset": if p.data.count >= 4 { off = (try? BinaryReader.readUInt32(from: p.data, at: 0)) ?? 0 }
                case "combined": if p.data.count >= 4 { comb = (try? BinaryReader.readUInt32(from: p.data, at: 0)) ?? 0 }
                default: break
                }
            }
            res.append(BufferSlice(offset: off, combined: comb))
        }
        return res
    }

    private func serializeSlices() -> Data {
        let offName = package.ensureName("offset")
        let combName = package.ensureName("combined")
        let uint32Type = package.ensureName("Uint32")

        var w = BinaryWriter(capacity: 4 + slices.count * 28)
        w.writeUInt32(UInt32(slices.count))
        for sl in slices {
            var props = [REDPropertyEntry]()
            if sl.offset != 0 {
                var ow = BinaryWriter(capacity: 4); ow.writeUInt32(sl.offset)
                props.append(REDPropertyEntry(nameIndex: offName, typeIndex: uint32Type, data: ow.data))
            }
            if sl.combined != 0 || props.isEmpty {
                var cw = BinaryWriter(capacity: 4); cw.writeUInt32(sl.combined)
                props.append(REDPropertyEntry(nameIndex: combName, typeIndex: uint32Type, data: cw.data))
            }
            w.writeBytes(package.serializeArrayStruct(props, baseRelOffset: 2 + props.count * 8))
        }
        return w.data
    }

    private static func parseEntries(_ data: Data, pkg: REDPackage) -> [OptimizedEntry] {
        guard data.count >= 4 else { return [] }
        let cnt = Int((try? BinaryReader.readUInt32(from: data, at: 0)) ?? 0)
        var res = [OptimizedEntry]()
        res.reserveCapacity(cnt)
        var pos = 4
        for _ in 0..<cnt {
            guard let (props, nextPos) = try? pkg.parseArrayStruct(in: data, at: pos) else { break }
            pos = nextPos
            var sliceIdxs = [UInt16]()
            var inactIdxs = [UInt16]()
            var eHash: UInt64 = 0
            var seed: UInt32 = 0
            var recIdx: UInt16 = 0
            var idType = "EntityID"

            for p in props {
                switch pkg.name(at: p.nameIndex) {
                case "bufferSliceIndices":
                    sliceIdxs = parseUInt16Array(p.data)
                case "inactiveStatsIndices":
                    inactIdxs = parseUInt16Array(p.data)
                case "entityHash":
                    if p.data.count >= 8 {
                        let lo = UInt64((try? BinaryReader.readUInt32(from: p.data, at: 0)) ?? 0)
                        let hi = UInt64((try? BinaryReader.readUInt32(from: p.data, at: 4)) ?? 0)
                        eHash = lo | (hi << 32)
                    }
                case "seed":
                    if p.data.count >= 4 { seed = (try? BinaryReader.readUInt32(from: p.data, at: 0)) ?? 0 }
                case "recordIDIndex":
                    if p.data.count >= 2 { recIdx = (try? BinaryReader.readUInt16(from: p.data, at: 0)) ?? 0 }
                case "idType":
                    if p.data.count >= 2 { idType = pkg.name(at: (try? BinaryReader.readUInt16(from: p.data, at: 0)) ?? 0) }
                default: break
                }
            }

            res.append(OptimizedEntry(
                bufferSliceIndices: sliceIdxs,
                inactiveStatsIndices: inactIdxs,
                entityHash: eHash,
                seed: seed,
                recordIDIndex: recIdx,
                idType: idType,
                rawProperties: props
            ))
        }
        return res
    }

    private func serializeEntries() -> Data {
        let bsName = package.ensureName("bufferSliceIndices")
        let inName = package.ensureName("inactiveStatsIndices")
        let ehName = package.ensureName("entityHash")
        let sdName = package.ensureName("seed")
        let rcName = package.ensureName("recordIDIndex")
        let itName = package.ensureName("idType")

        let arrU16Type = package.ensureName("array:Uint16")
        let u64Type = package.ensureName("Uint64")
        let u32Type = package.ensureName("Uint32")
        let u16Type = package.ensureName("Uint16")
        let idTypeEnum = package.ensureName("gameStatIDType")

        var w = BinaryWriter(capacity: 4 + entries.count * 72)
        w.writeUInt32(UInt32(entries.count))

        for entry in entries {
            var props = [REDPropertyEntry]()
            if !entry.bufferSliceIndices.isEmpty {
                props.append(REDPropertyEntry(nameIndex: bsName, typeIndex: arrU16Type, data: serializeUInt16Array(entry.bufferSliceIndices)))
            }
            if !entry.inactiveStatsIndices.isEmpty {
                props.append(REDPropertyEntry(nameIndex: inName, typeIndex: arrU16Type, data: serializeUInt16Array(entry.inactiveStatsIndices)))
            }
            if entry.entityHash != 0 {
                var hw = BinaryWriter(capacity: 8); hw.writeUInt64(entry.entityHash)
                props.append(REDPropertyEntry(nameIndex: ehName, typeIndex: u64Type, data: hw.data))
            }
            if entry.seed != 0 {
                var sw = BinaryWriter(capacity: 4); sw.writeUInt32(entry.seed)
                props.append(REDPropertyEntry(nameIndex: sdName, typeIndex: u32Type, data: sw.data))
            }
            if entry.recordIDIndex != 0 {
                var rw = BinaryWriter(capacity: 2); rw.writeUInt16(entry.recordIDIndex)
                props.append(REDPropertyEntry(nameIndex: rcName, typeIndex: u16Type, data: rw.data))
            }
            if entry.idType != "EntityID" {
                let enumIdx = package.ensureName(entry.idType)
                var tw = BinaryWriter(capacity: 2); tw.writeUInt16(enumIdx)
                props.append(REDPropertyEntry(nameIndex: itName, typeIndex: idTypeEnum, data: tw.data))
            }
            w.writeBytes(package.serializeArrayStruct(props, baseRelOffset: 2 + props.count * 8))
        }
        return w.data
    }

    private static func parseUInt16Array(_ data: Data) -> [UInt16] {
        guard data.count >= 4 else { return [] }
        let cnt = Int((try? BinaryReader.readUInt32(from: data, at: 0)) ?? 0)
        var res = [UInt16]()
        res.reserveCapacity(cnt)
        for i in 0..<cnt where 4 + i * 2 + 2 <= data.count {
            res.append((try? BinaryReader.readUInt16(from: data, at: 4 + i * 2)) ?? 0)
        }
        return res
    }

    private func serializeUInt16Array(_ arr: [UInt16]) -> Data {
        var w = BinaryWriter(capacity: 4 + arr.count * 2)
        w.writeUInt32(UInt32(arr.count))
        for v in arr { w.writeUInt16(v) }
        return w.data
    }
}

// MARK: - Inventory & Item Manipulation

public final class InventoryAndStatsParser {
    public static func itemIdHash(tweakDBID: UInt64, seed: UInt32, uniqueCounter: UInt16 = 0) -> UInt64 {
        let c: UInt64 = 0xC6A4A7935BD1E995
        var tmp: UInt64
        if uniqueCounter == 0 {
            tmp = UInt64(seed) &* c
            tmp = (tmp >> 0x2F) ^ tmp
        } else {
            tmp = UInt64(uniqueCounter) &* c
            tmp = ((((tmp >> 0x2F) ^ tmp) &* c) ^ UInt64(seed)) &* 0x35A98F4D286A90B9
            tmp = (tmp >> 0x2F) ^ tmp
        }
        return ((tmp &* c) ^ tweakDBID) &* c
    }

    public static func parseInventory(container: SaveContainer) throws -> (
        items: [InventoryItemModel],
        statsManager: OptimizedStatsManager?,
        insertionTarget: SubInventoryInsertionTarget?
    ) {
        guard let invNode = container.findFirstNode(named: "inventory") else {
            return ([], nil, nil)
        }

        var statsManager: OptimizedStatsManager? = nil
        if let statsNode = container.findFirstNode(named: "StatsSystem"),
           let statsPayload = try? container.nodeData(for: statsNode.id),
           let pkg = try? REDPackage.parse(nodePayload: statsPayload) {
            statsManager = OptimizedStatsManager(package: pkg)
        }

        let children = container.children(of: invNode.id)
        let invStartStream = Int(invNode.dataOffset) - container.firstChunkOffset
        let invData = try container.nodeData(for: invNode.id)

        // Walk SubInventory headers to map every child itemData to its SubInventory ID and locate Player SubInventory (1)
        var items = [InventoryItemModel]()
        items.reserveCapacity(children.count)

        var existingSeeds = Set<UInt32>()
        var playerCountOffsetInNode = 16
        var playerLastChildId: Int?
        var playerInsertNodeIndex = (children.first?.id ?? (invNode.id + 1))
        var playerInsertStreamOffset = invStartStream + 20

        if invData.count >= 8 {
            let subInvCount = Int(try BinaryReader.readUInt32(from: invData, at: 4))
            var invCursor = 8 // relative to invNode start
            var childIdx = 0

            for _ in 0..<subInvCount {
                guard invCursor + 12 <= invData.count else { break }
                let lo = UInt64(try BinaryReader.readUInt32(from: invData, at: invCursor))
                let hi = UInt64(try BinaryReader.readUInt32(from: invData, at: invCursor + 4))
                let subInvId = lo | (hi << 32)
                let countOffset = invCursor + 8
                let itemCount = Int(try BinaryReader.readUInt32(from: invData, at: countOffset))
                invCursor += 12

                if subInvId == 1 {
                    playerCountOffsetInNode = countOffset
                    playerInsertStreamOffset = invStartStream + invCursor
                    playerInsertNodeIndex = (childIdx < children.count) ? children[childIdx].id : (invNode.id + 1)
                }

                for itemInSub in 0..<itemCount {
                    guard childIdx < children.count else { break }
                    let child = children[childIdx]
                    childIdx += 1

                    let childStreamStart = Int(child.dataOffset) - container.firstChunkOffset
                    let childRelOffset = childStreamStart - invStartStream
                    let headerBefore = childRelOffset - invCursor
                    invCursor = childRelOffset + Int(child.dataSize)

                    let payload = try container.nodeData(for: child.id)
                    guard payload.count >= 25 else { continue }

                    let crc = try BinaryReader.readUInt32(from: payload, at: 4)
                    let tlen = payload[payload.startIndex + 8]
                    let seed = try BinaryReader.readUInt32(from: payload, at: 12)
                    let itemStructure = payload[payload.startIndex + 16]
                    let uniqueCounter = try BinaryReader.readUInt16(from: payload, at: 17)
                    let itemInfoFlags = payload[payload.startIndex + 19]
                    let flags = payload[payload.startIndex + 20]
                    let creationTime = try BinaryReader.readUInt32(from: payload, at: 21)

                    existingSeeds.insert(seed)

                    let hasQty = (itemStructure == 0 && seed == 2) || ((itemStructure & 0x02) != 0)
                    let hasExt = (itemStructure == 0 && seed != 2) || ((itemStructure & 0x01) != 0)
                    let qty: UInt32? = (hasQty && payload.count >= 29) ? (try BinaryReader.readUInt32(from: payload, at: 25)) : nil

                    var requiredLevel: Float?
                    var rootSlotPreset: UInt64 = 0
                    if hasExt {
                        let addInfoOff = hasQty ? 29 : 25
                        if addInfoOff + 16 <= payload.count {
                            let reqBits = try BinaryReader.readUInt32(from: payload, at: addInfoOff + 12)
                            requiredLevel = Float(bitPattern: reqBits)
                        }
                        let slotPartOff = addInfoOff + 16
                        if slotPartOff + 8 <= payload.count {
                            let spLo = UInt64(try BinaryReader.readUInt32(from: payload, at: slotPartOff))
                            let spHi = UInt64(try BinaryReader.readUInt32(from: payload, at: slotPartOff + 4))
                            rootSlotPreset = spLo | (spHi << 32)
                        }
                    }

                    let tweakKey = TweakDBDictionary.makeKey(crc32: crc, length: tlen)
                    let stats = statsManager?.readItemStats(tweakKey: tweakKey, seed: seed, uniqueCounter: uniqueCounter)

                    items.append(InventoryItemModel(
                        id: child.id,
                        subInventoryId: subInvId,
                        headerBytesBeforeNode: max(16, headerBefore),
                        tweakCRC32: crc,
                        tweakLength: tlen,
                        seed: seed,
                        itemStructure: itemStructure,
                        uniqueCounter: uniqueCounter,
                        itemInfoFlags: itemInfoFlags,
                        flags: flags,
                        creationTime: creationTime,
                        quantity: qty,
                        hasQuantity: hasQty,
                        hasExtendedData: hasExt,
                        qualityTier: stats?.quality,
                        isItemPlus: stats?.plus ?? 0,
                        itemLevel: stats?.level,
                        hasStatsRecord: stats?.found ?? false,
                        rootSlotPartPresetKey: rootSlotPreset,
                        requiredLevel: requiredLevel
                    ))

                    if subInvId == 1 {
                        playerLastChildId = child.id
                        playerInsertNodeIndex = child.id + 1
                        playerInsertStreamOffset = childStreamStart + Int(child.dataSize)
                    }
                    _ = itemInSub
                }
            }
        }

        let target = SubInventoryInsertionTarget(
            inventoryNodeId: invNode.id,
            playerSubInventoryCountOffsetInNode: playerCountOffsetInNode,
            insertNodeIndex: playerInsertNodeIndex,
            prevSiblingNodeId: playerLastChildId,
            insertStreamOffset: playerInsertStreamOffset,
            existingSeeds: existingSeeds
        )

        return (items, statsManager, target)
    }

    public static func updateItemQuantityAndFlags(
        container: SaveContainer,
        nodeId: Int,
        quantity: UInt32?,
        flags: UInt8
    ) throws {
        var payload = try container.nodeData(for: nodeId)
        guard payload.count >= 25 else { return }
        payload[payload.startIndex + 20] = flags
        if let quantity, payload.count >= 29 {
            BinaryWriter.writeUInt32(quantity, into: &payload, at: 25)
        }
        try container.replaceNodeData(nodeId: nodeId, with: payload)
    }

    /// Creates and inserts a new item into Player SubInventory (id == 1) and creates StatsSystem data if needed.
    public static func addItemToPlayerInventory(
        container: SaveContainer,
        statsManager: OptimizedStatsManager?,
        target: SubInventoryInsertionTarget,
        catalogItem: TweakDBCatalogItem,
        quantity: UInt32,
        level: Int,
        qualityTier: ItemQualityTier,
        plusLevel: Int
    ) throws -> Int {
        let info = catalogItem.info
        let isGrenade = info.rawType == "Gadget" && info.isSingleInstance
        let isSimpleStackable = info.isSingleInstance && !isGrenade

        let uniqueCounter = try container.nextUniqueItemCounter()
        let seed: UInt32
        let itemStructure: UInt8

        if isSimpleStackable {
            seed = 2
            itemStructure = 0x00 // SimpleItemData (quantity only, 29 bytes)
        } else if isGrenade {
            seed = 2
            itemStructure = 0x03 // Quantity | Extended
        } else {
            seed = generateUniqueSeed(existing: target.existingSeeds, statsManager: statsManager)
            itemStructure = 0x00 // Extended (non-2 seed)
        }

        // Build 16-byte ItemInfo header
        var itemInfoWriter = BinaryWriter(capacity: 16)
        itemInfoWriter.writeUInt64(info.rawKey)
        itemInfoWriter.writeUInt32(seed)
        itemInfoWriter.writeUInt8(itemStructure)
        itemInfoWriter.writeUInt16(uniqueCounter)
        itemInfoWriter.writeUInt8(0) // ItemInfo flags
        let itemInfoBytes = itemInfoWriter.data

        // Build nodePayloadWithoutId
        var body = BinaryWriter(capacity: 96)
        body.writeBytes(itemInfoBytes)
        body.writeUInt8(0) // ItemFlag.None
        body.writeUInt32(0) // CreationTime

        if isSimpleStackable || isGrenade {
            body.writeUInt32(max(1, quantity))
        }

        if !isSimpleStackable {
            // ItemAdditionalInfo: LootItemPoolId(8)=0, Unknown2(4)=0, RequiredLevel(Float)=Float.greatestFiniteMagnitude
            body.writeUInt64(0)
            body.writeUInt32(0)
            body.writeFloat(Float.greatestFiniteMagnitude)

            // ItemSlotPart: root must be SlotParts[0] (or self for Quickhacks/WeaponMods, or GenericItemRoot for bare Cyberware/Clothing)
            try writeRootSlotPartTree(
                to: &body,
                info: info,
                selfKey: info.rawKey,
                selfSeed: seed,
                selfCounter: uniqueCounter,
                container: container,
                existingSeeds: target.existingSeeds,
                statsManager: statsManager
            )
        }

        // Insert node into SaveContainer
        let newNodeId = try container.insertInventoryChildNode(
            inventoryNodeId: target.inventoryNodeId,
            insertNodeIndex: target.insertNodeIndex,
            prevSiblingNodeId: target.prevSiblingNodeId,
            streamInsertOffset: target.insertStreamOffset,
            precedingHeaderBytes: itemInfoBytes,
            nodePayloadWithoutId: body.data
        )

        // Increment SubInventory(1) itemCount inside `inventory` node payload
        let invStartStream = Int(container.nodes[target.inventoryNodeId].dataOffset) - container.firstChunkOffset
        let countStreamOff = invStartStream + target.playerSubInventoryCountOffsetInNode
        let currentCount = try BinaryReader.readUInt32(from: container.uncompressedStream, at: countStreamOff)
        try container.writeUInt32(currentCount + 1, atStreamOffset: countStreamOff)

        // Patch 2.5 StatsSystem: only Weapons and Clothing take Quality / ItemLevel / IsItemPlus modifiers;
        // Cyberware, Quickhacks (Part), and WeaponMods get their tier natively from TweakDB.
        if info.supportsCustomStats, let statsManager {
            statsManager.setItemStats(
                tweakKey: info.rawKey,
                seed: seed,
                uniqueCounter: uniqueCounter,
                quality: qualityTier,
                plusLevel: plusLevel,
                itemLevel: Float(max(1, min(60, level)))
            )
        }

        return newNodeId
    }

    /// Rebuilds the `ItemSlotPart` tree and cleans conflicting StatsSystem modifiers for an existing item
    /// (fixes previously added invisible weapons and unmountable cyberware/quickhacks).
    public static func repairItemSlotParts(
        container: SaveContainer,
        statsManager: OptimizedStatsManager?,
        item: InventoryItemModel
    ) throws {
        guard let info = item.knownInfo else { return }
        guard !info.isSingleInstance || info.rawType == "Gadget" else { return }

        var existingSeeds = Set<UInt32>()
        if let invNode = container.findFirstNode(named: "inventory") {
            for child in container.children(of: invNode.id) {
                if let p = try? container.nodeData(for: child.id), p.count >= 16,
                   let s = try? BinaryReader.readUInt32(from: p, at: 12) {
                    existingSeeds.insert(s)
                }
            }
        }

        var body = BinaryWriter(capacity: 128)
        body.writeUInt32(UInt32(item.id))
        body.writeUInt64(item.tweakRawKey)
        body.writeUInt32(item.seed)
        body.writeUInt8(item.itemStructure)
        body.writeUInt16(item.uniqueCounter)
        body.writeUInt8(item.itemInfoFlags)
        body.writeUInt8(item.flags)
        body.writeUInt32(item.creationTime)

        if item.hasQuantity, let qty = item.quantity {
            body.writeUInt32(qty)
        }

        // ItemAdditionalInfo
        body.writeUInt64(0)
        body.writeUInt32(0)
        body.writeFloat(Float.greatestFiniteMagnitude)

        try writeRootSlotPartTree(
            to: &body,
            info: info,
            selfKey: item.tweakRawKey,
            selfSeed: item.seed,
            selfCounter: item.uniqueCounter,
            container: container,
            existingSeeds: existingSeeds,
            statsManager: statsManager
        )

        try container.replaceNodeData(nodeId: item.id, with: body.data)

        // Strip conflicting StatsSystem modifiers if item is Cyberware / Quickhack / WeaponMod
        if !info.supportsCustomStats, let statsManager {
            statsManager.removeItemStats(tweakKey: item.tweakRawKey, seed: item.seed, uniqueCounter: item.uniqueCounter)
        }
    }

    public static func deleteItemFromInventory(
        container: SaveContainer,
        item: InventoryItemModel
    ) throws {
        guard let invNode = container.findFirstNode(named: "inventory") else { return }
        let invData = try container.nodeData(for: invNode.id)
        let invStartStream = Int(invNode.dataOffset) - container.firstChunkOffset

        // Locate the matching SubInventory count offset and decrement it
        if invData.count >= 8 {
            let subInvCount = Int(try BinaryReader.readUInt32(from: invData, at: 4))
            var cursor = 8
            for _ in 0..<subInvCount {
                guard cursor + 12 <= invData.count else { break }
                let lo = UInt64(try BinaryReader.readUInt32(from: invData, at: cursor))
                let hi = UInt64(try BinaryReader.readUInt32(from: invData, at: cursor + 4))
                let subId = lo | (hi << 32)
                let cnt = try BinaryReader.readUInt32(from: invData, at: cursor + 8)
                if subId == item.subInventoryId && cnt > 0 {
                    try container.writeUInt32(cnt - 1, atStreamOffset: invStartStream + cursor + 8)
                    break
                }
                // Advance cursor past this sub-inventory's items using node descriptors is unnecessary if we just find subInvId == 1 first,
                // for non-1 sub-inventories walk children:
                cursor += 12
                let subItems = container.children(of: invNode.id).filter { child in
                    let childRel = (Int(child.dataOffset) - container.firstChunkOffset) - invStartStream
                    return childRel >= cursor
                }
                if Int(cnt) > 0, subItems.count >= Int(cnt) {
                    let lastChild = subItems[Int(cnt) - 1]
                    cursor = ((Int(lastChild.dataOffset) - container.firstChunkOffset) - invStartStream) + Int(lastChild.dataSize)
                }
            }
        }

        try container.deleteInventoryChildNode(
            inventoryNodeId: invNode.id,
            nodeId: item.id,
            headerByteCountBeforeNode: 16
        )
    }

    private static func writeRootSlotPartTree(
        to w: inout BinaryWriter,
        info: TweakDBItemInfo,
        selfKey: UInt64,
        selfSeed: UInt32,
        selfCounter: UInt16,
        container: SaveContainer,
        existingSeeds: Set<UInt32>,
        statsManager: OptimizedStatsManager?
    ) throws {
        if let rootPart = info.slotParts.first {
            // Weapons & multi-part Cyberware: SlotParts[0] is the root receiver/body carrying the 3D model,
            // and SlotParts[1...] are its child attachments, each with a unique Seed and UniqueCounter.
            var allocatedSeeds = existingSeeds
            let rootSeed = generateUniqueSeed(existing: allocatedSeeds, statsManager: statsManager)
            allocatedSeeds.insert(rootSeed)
            let rootCounter = try container.nextUniqueItemCounter()

            var childNodes = [(presetKey: UInt64, slotKey: UInt64, seed: UInt32, counter: UInt16)]()
            for child in info.slotParts.dropFirst() {
                let cSeed = generateUniqueSeed(existing: allocatedSeeds, statsManager: statsManager)
                allocatedSeeds.insert(cSeed)
                let cCounter = try container.nextUniqueItemCounter()
                childNodes.append((child.itemPartPreset, child.slot, cSeed, cCounter))
            }

            writeSlotPartNode(
                to: &w,
                presetKey: rootPart.itemPartPreset,
                seed: rootSeed,
                counter: rootCounter,
                slotKey: rootPart.slot,
                children: childNodes
            )
        } else if info.isQuickhack || info.rawType == "Part" {
            // Quickhacks & program parts reference themselves in the root ItemSlotPart
            writeSlotPartNode(
                to: &w,
                presetKey: selfKey,
                seed: selfSeed,
                counter: selfCounter,
                slotKey: TweakDBDictionary.cyberdeckProgramSlot1Key,
                children: []
            )
        } else if info.rawType == "WeaponMod" {
            writeSlotPartNode(
                to: &w,
                presetKey: selfKey,
                seed: selfSeed,
                counter: selfCounter,
                slotKey: TweakDBDictionary.genericWeaponMod1SlotKey,
                children: []
            )
        } else {
            // Bare Cyberware / Clothing / Gadgets without sub-parts use Items.GenericItemRoot
            writeSlotPartNode(
                to: &w,
                presetKey: TweakDBDictionary.genericItemRootKey,
                seed: 2,
                counter: 0,
                slotKey: TweakDBDictionary.genericItemRootSlotKey,
                children: []
            )
        }
    }

    private static func writeSlotPartNode(
        to w: inout BinaryWriter,
        presetKey: UInt64,
        seed: UInt32,
        counter: UInt16,
        slotKey: UInt64,
        children: [(presetKey: UInt64, slotKey: UInt64, seed: UInt32, counter: UInt16)]
    ) {
        // ItemInfo (16 bytes)
        w.writeUInt64(presetKey)
        w.writeUInt32(seed)
        w.writeUInt8(0) // ItemStructure.None
        w.writeUInt16(counter)
        w.writeUInt8(0) // Flags

        // AppearanceName ("None", negative PackedInt length)
        let noneBytes = Data("None".utf8)
        w.writePackedInt(-noneBytes.count)
        w.writeBytes(noneBytes)

        // AttachmentSlotTdbId (8 bytes)
        w.writeUInt64(slotKey)

        // Children count (PackedInt)
        w.writePackedInt(children.count)
        for child in children {
            writeSlotPartNode(
                to: &w,
                presetKey: child.presetKey,
                seed: child.seed,
                counter: child.counter,
                slotKey: child.slotKey,
                children: []
            )
        }

        // Unknown2 (4 bytes)
        w.writeUInt32(0)

        // ItemAdditionalInfo (16 bytes)
        w.writeUInt64(0)
        w.writeUInt32(0)
        w.writeFloat(Float.greatestFiniteMagnitude)
    }

    private static func generateUniqueSeed(existing: Set<UInt32>, statsManager: OptimizedStatsManager?) -> UInt32 {
        for _ in 0..<64 {
            let candidate = UInt32.random(in: 1000...UInt32.max)
            if !existing.contains(candidate) && !(statsManager?.containsSeed(candidate) ?? false) {
                return candidate
            }
        }
        return UInt32.random(in: 1000...UInt32.max)
    }
}
