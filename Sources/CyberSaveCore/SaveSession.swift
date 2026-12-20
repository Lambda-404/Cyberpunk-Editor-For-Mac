import Foundation

public struct NodeSearchResult: Identifiable, Hashable {
    public enum MatchSource: String {
        case nodeName = "节点名称"
        case redPackageSymbol = "REDPackage 字段/符号"
        case inventoryItem = "背包物品"
    }

    public let id: String
    public let nodeId: Int
    public let nodeName: String
    public let matchSource: MatchSource
    public let detail: String
    public let dataSize: Int
}

public struct BrokenItemDiagnostic: Identifiable, Hashable {
    public var id: Int { item.id }
    public let item: InventoryItemModel
    public let reasons: [String]
    public let isRepairable: Bool

    public init(item: InventoryItemModel, reasons: [String], isRepairable: Bool) {
        self.item = item
        self.reasons = reasons
        self.isRepairable = isRepairable
    }
}

public final class SaveSession {
    public let summary: SaveSummary
    public let container: SaveContainer
    public let playerDevEditor: PlayerDevelopmentEditor
    public var playerState: PlayerDevelopmentState
    public var items: [InventoryItemModel]
    public private(set) var statsManager: OptimizedStatsManager?
    private var insertionTarget: SubInventoryInsertionTarget?

    private var originalItemsById: [Int: InventoryItemModel]
    private var packageSymbolCache: [Int: [String]] = [:]

    public init(summary: SaveSummary, backupManager: BackupManager = BackupManager()) throws {
        self.summary = summary
        let container = try SaveContainer.load(from: summary.savDatURL)
        self.container = container

        guard let sscNode = container.findFirstNode(named: "ScriptableSystemsContainer") else {
            throw REDPackageError.missingSymbol("ScriptableSystemsContainer")
        }
        let sscPayload = try container.nodeData(for: sscNode.id)
        let devEditor = try PlayerDevelopmentEditor(scriptableSystemsPayload: sscPayload)
        self.playerDevEditor = devEditor
        self.playerState = try devEditor.readState()

        let (parsedItems, mgr, target) = try InventoryAndStatsParser.parseInventory(container: container)
        self.items = parsedItems
        self.statsManager = mgr
        self.insertionTarget = target
        self.originalItemsById = Dictionary(uniqueKeysWithValues: parsedItems.map { ($0.id, $0) })

        // Pre-index REDPackage symbols for instant search
        for node in container.nodes where node.name == "ScriptableSystemsContainer" || node.name == "StatsSystem" {
            if let payload = try? container.nodeData(for: node.id),
               let pkg = try? REDPackage.parse(nodePayload: payload) {
                packageSymbolCache[node.id] = pkg.names
            }
        }
        _ = backupManager
    }

    public var eddies: UInt32 {
        get { items.first(where: { $0.isMoney })?.quantity ?? 0 }
        set {
            if let idx = items.firstIndex(where: { $0.isMoney }) {
                items[idx].quantity = min(newValue, 999_999_999)
            }
        }
    }

    public func reloadInventoryFromContainer() throws {
        let (parsedItems, mgr, target) = try InventoryAndStatsParser.parseInventory(container: container)
        self.items = parsedItems
        if let mgr, self.statsManager == nil {
            self.statsManager = mgr
        }
        self.insertionTarget = target
        self.originalItemsById = Dictionary(uniqueKeysWithValues: parsedItems.map { ($0.id, $0) })
    }

    @discardableResult
    public func addItem(
        catalogItem: TweakDBCatalogItem,
        quantity: UInt32 = 1,
        level: Int = 50,
        qualityTier: ItemQualityTier = .legendary,
        plusLevel: Int = 2,
        mergeIfStackableExists: Bool = true
    ) throws -> Int {
        // Flush any pending statsManager changes before reading insertionTarget or modifying stats
        if mergeIfStackableExists && catalogItem.info.isSingleInstance && catalogItem.info.rawType != "Gadget" {
            if let idx = items.firstIndex(where: { $0.subInventoryId == 1 && $0.tweakRawKey == catalogItem.info.rawKey && $0.hasQuantity }) {
                let current = items[idx].quantity ?? 0
                let updated = min(UInt32(999_999_999), current &+ max(1, quantity))
                items[idx].quantity = updated
                try InventoryAndStatsParser.updateItemQuantityAndFlags(
                    container: container,
                    nodeId: items[idx].id,
                    quantity: updated,
                    flags: items[idx].flags
                )
                originalItemsById[items[idx].id] = items[idx]
                return items[idx].id
            }
        }

        // Persist any pending item edits into container before shifting node IDs
        try applyPendingInventoryEdits()

        guard let target = insertionTarget else {
            throw REDPackageError.missingSymbol("inventory SubInventory(1)")
        }

        let newNodeId = try InventoryAndStatsParser.addItemToPlayerInventory(
            container: container,
            statsManager: statsManager,
            target: target,
            catalogItem: catalogItem,
            quantity: quantity,
            level: level,
            qualityTier: qualityTier,
            plusLevel: plusLevel
        )

        // Flush StatsSystem immediately if needed, then refresh items preserving our statsManager
        try statsManager?.flushIfNeeded(into: container)
        let (parsedItems, _, newTarget) = try InventoryAndStatsParser.parseInventory(container: container)
        // Re-read newly added item's stats from our active statsManager
        self.items = parsedItems
        self.insertionTarget = newTarget
        self.originalItemsById = Dictionary(uniqueKeysWithValues: parsedItems.map { ($0.id, $0) })
        return newNodeId
    }

    public func updateItem(
        nodeId: Int,
        quantity: UInt32?,
        level: Int?,
        qualityTier: ItemQualityTier?,
        plusLevel: Int,
        isQuestItem: Bool,
        isNotUnequippable: Bool
    ) throws {
        guard let idx = items.firstIndex(where: { $0.id == nodeId }) else { return }
        if items[idx].hasQuantity, let q = quantity {
            items[idx].quantity = min(max(1, q), 999_999_999)
        }
        items[idx].isQuestItem = isQuestItem
        items[idx].isNotUnequippable = isNotUnequippable

        if let qualityTier {
            items[idx].qualityTier = qualityTier
        }
        items[idx].isItemPlus = plusLevel
        if let level {
            items[idx].itemLevel = Float(max(1, min(60, level)))
        }

        try InventoryAndStatsParser.updateItemQuantityAndFlags(
            container: container,
            nodeId: nodeId,
            quantity: items[idx].hasQuantity ? items[idx].quantity : nil,
            flags: items[idx].flags
        )

        if let statsManager, (items[idx].knownInfo?.supportsCustomStats ?? !items[idx].hasQuantity), (qualityTier != nil || level != nil || plusLevel > 0 || !items[idx].hasQuantity) {
            statsManager.setItemStats(
                tweakKey: items[idx].tweakRawKey,
                seed: items[idx].seed,
                uniqueCounter: items[idx].uniqueCounter,
                quality: items[idx].qualityTier,
                plusLevel: items[idx].isItemPlus,
                itemLevel: items[idx].itemLevel
            )
            try statsManager.flushIfNeeded(into: container)
        }

        originalItemsById[nodeId] = items[idx]
    }

    public func repairItem(nodeId: Int) throws {
        try applyPendingInventoryEdits()
        guard let item = items.first(where: { $0.id == nodeId }) else { return }
        try InventoryAndStatsParser.repairItemSlotParts(container: container, statsManager: statsManager, item: item)
        try statsManager?.flushIfNeeded(into: container)
        try reloadInventoryFromContainer()
    }

    /// Scans all items in Player Inventory (1) and Stash (1_000_000) for structural/stats anomalies
    /// (e.g., invisible weapons with zero root ItemSlotPart, broken Cyberware/Quickhacks, conflicting StatsSystem entries).
    public func scanInventoryIssues(language: AppLanguage = .zhHans) -> [BrokenItemDiagnostic] {
        let isEnglish = language.effectiveLanguage == .english
        var diagnostics = [BrokenItemDiagnostic]()

        for item in items where item.subInventoryId == 1 || item.subInventoryId == 1_000_000 {
            guard item.hasExtendedData, let info = item.knownInfo else { continue }
            var reasons = [String]()
            var repairable = true

            if item.rootSlotPartPresetKey == 0 {
                if info.isPlayerUsable && !info.slotParts.isEmpty {
                    reasons.append(isEnglish ? "Missing root ItemSlotPart mesh/part" : "根模型/插槽部件缺失 (SlotPart = 0)")
                } else if info.isPlayerUsable && info.isCyberware {
                    reasons.append(isEnglish ? "Missing Cyberware root slot (GenericItemRoot)" : "义体根插槽缺失 (需 GenericItemRoot)")
                } else if info.isPlayerUsable && info.isQuickhack && ((item.requiredLevel ?? 0) > 100 || item.hasStatsRecord) {
                    reasons.append(isEnglish ? "Invalid Quickhack slot/level metadata" : "快速破解插槽或等级标识异常")
                } else if !info.isPlayerUsable && (info.rawType == "Weapon" || info.rawType == "WeaponItem") && info.slotParts.isEmpty {
                    let tid = info.tweakDBID.lowercased()
                    if !tid.contains("fists") {
                        reasons.append(isEnglish ? "NPC/Base weapon with no 3D mesh (delete & use Preset_)" : "NPC/基础无模型武器（不可修复，建议删除后改用 Preset_）")
                        repairable = false
                    }
                }
            }

            if item.hasStatsRecord && !info.supportsCustomStats {
                reasons.append(isEnglish ? "Conflicting StatsSystem modifiers" : "存在冲突的 StatsSystem 词条")
            }

            if !reasons.isEmpty {
                diagnostics.append(BrokenItemDiagnostic(item: item, reasons: reasons, isRepairable: repairable))
            }
        }

        return diagnostics
    }

    /// Batch-repairs all repairable items detected in the save in one pass.
    @discardableResult
    public func batchRepairAllIssues() throws -> (repairedCount: Int, unrepairableCount: Int) {
        try applyPendingInventoryEdits()
        let issues = scanInventoryIssues()
        let repairableItems = issues.filter(\.isRepairable)
        let unrepairableCount = issues.count - repairableItems.count

        for diag in repairableItems {
            try InventoryAndStatsParser.repairItemSlotParts(container: container, statsManager: statsManager, item: diag.item)
        }

        try statsManager?.flushIfNeeded(into: container)
        try reloadInventoryFromContainer()
        return (repairableItems.count, unrepairableCount)
    }

    public func deleteItem(nodeId: Int) throws {
        try applyPendingInventoryEdits()
        guard let item = items.first(where: { $0.id == nodeId }) else { return }
        try InventoryAndStatsParser.deleteItemFromInventory(container: container, item: item)
        let (parsedItems, _, newTarget) = try InventoryAndStatsParser.parseInventory(container: container)
        self.items = parsedItems
        self.insertionTarget = newTarget
        self.originalItemsById = Dictionary(uniqueKeysWithValues: parsedItems.map { ($0.id, $0) })
    }

    public func validationWarnings() -> [String] {
        var warnings = [String]()
        if playerState.devPoint(type: "Attribute") > 200 {
            warnings.append("可用属性点超过 200（建议适度修改以免溢出游戏 UI）。")
        }
        if playerState.devPoint(type: "Primary") > 500 {
            warnings.append("可用专长点超过 500（建议适度修改）。")
        }
        if playerState.level > 60 {
            warnings.append("角色等级超过 60（往日之影上限为 60 级）。")
        }
        if playerState.streetCred > 50 {
            warnings.append("街头声望超过 50（游戏上限为 50 级）。")
        }
        return warnings
    }

    private func applyPendingInventoryEdits() throws {
        for item in items {
            guard let orig = originalItemsById[item.id] else { continue }
            let qtyChanged = item.hasQuantity && orig.quantity != item.quantity
            let flagsChanged = orig.flags != item.flags
            if qtyChanged || flagsChanged {
                try InventoryAndStatsParser.updateItemQuantityAndFlags(
                    container: container,
                    nodeId: item.id,
                    quantity: item.hasQuantity ? item.quantity : nil,
                    flags: item.flags
                )
            }

            let statsChanged = orig.qualityTier != item.qualityTier
                || orig.isItemPlus != item.isItemPlus
                || orig.itemLevel != item.itemLevel
            if statsChanged,
               (item.knownInfo?.supportsCustomStats ?? !item.hasQuantity),
               let statsManager {
                statsManager.setItemStats(
                    tweakKey: item.tweakRawKey,
                    seed: item.seed,
                    uniqueCounter: item.uniqueCounter,
                    quality: item.qualityTier,
                    plusLevel: item.isItemPlus,
                    itemLevel: item.itemLevel
                )
            }
            originalItemsById[item.id] = item
        }
        try statsManager?.flushIfNeeded(into: container)
    }

    public func applyEditsToContainer() throws {
        guard let sscNode = container.findFirstNode(named: "ScriptableSystemsContainer") else {
            throw REDPackageError.missingSymbol("ScriptableSystemsContainer")
        }
        playerDevEditor.package.nodeId = UInt32(sscNode.id)
        let newSSCPayload = try playerDevEditor.writeState(playerState)
        try container.replaceNodeData(nodeId: sscNode.id, with: newSSCPayload)

        try applyPendingInventoryEdits()
    }

    @discardableResult
    public func saveInPlace(backupManager: BackupManager = BackupManager()) throws -> SaveBackupRecord {
        let backup = try backupManager.createBackup(of: summary.folderURL)
        try applyEditsToContainer()
        try container.writeAtomically(to: summary.savDatURL)

        let fileAttrs = try FileManager.default.attributesOfItem(atPath: summary.savDatURL.path)
        let newSize = (fileAttrs[.size] as? Int) ?? 0

        if let metaURL = summary.metadataURL {
            let meta = try SaveMetadataDocument(url: metaURL)
            try meta.update(
                fileSize: newSize,
                level: Int(playerState.level),
                streetCred: Int(playerState.streetCred)
            )
            try meta.writeAtomically(to: metaURL)
        }

        return backup
    }

    @discardableResult
    public func saveAsNewSlot() throws -> URL {
        let savesRoot = summary.folderURL.deletingLastPathComponent()
        let nextName = Self.nextManualSaveSlotName(in: savesRoot)
        let newFolder = savesRoot.appendingPathComponent(nextName, isDirectory: true)
        let fm = FileManager.default

        try fm.createDirectory(at: newFolder, withIntermediateDirectories: true)

        if let screenshotURL = summary.screenshotURL {
            let destShot = newFolder.appendingPathComponent("screenshot.png")
            try fm.copyItem(at: screenshotURL, to: destShot)
        }

        try applyEditsToContainer()
        let newSavDat = newFolder.appendingPathComponent("sav.dat")
        try container.writeAtomically(to: newSavDat)

        let fileAttrs = try fm.attributesOfItem(atPath: newSavDat.path)
        let newSize = (fileAttrs[.size] as? Int) ?? 0

        if let metaURL = summary.metadataURL {
            let meta = try SaveMetadataDocument(url: metaURL)
            try meta.update(
                fileSize: newSize,
                level: Int(playerState.level),
                streetCred: Int(playerState.streetCred),
                slotName: nextName,
                timestampString: SaveMetadataDocument.currentMetadataTimestamp()
            )
            let destMeta = newFolder.appendingPathComponent(metaURL.lastPathComponent)
            try meta.writeAtomically(to: destMeta)
        }

        return newFolder
    }

    public static func nextManualSaveSlotName(in savesRoot: URL) -> String {
        let fm = FileManager.default
        let existing = (try? fm.contentsOfDirectory(atPath: savesRoot.path)) ?? []
        var maxNum = -1
        for name in existing where name.hasPrefix("ManualSave-") {
            if let num = Int(name.dropFirst("ManualSave-".count)), num > maxNum {
                maxNum = num
            }
        }
        return "ManualSave-\(maxNum + 1)"
    }

    public func searchNodesAndFields(query: String, language: AppLanguage = .zhHans) -> [NodeSearchResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            return container.topLevelNodes().map {
                NodeSearchResult(
                    id: "node-\($0.id)",
                    nodeId: $0.id,
                    nodeName: $0.name,
                    matchSource: .nodeName,
                    detail: "顶层节点 · 偏移 0x\(String($0.dataOffset, radix: 16).uppercased())",
                    dataSize: Int($0.dataSize)
                )
            }
        }

        var results = [NodeSearchResult]()
        let lowerQ = q.lowercased()

        // 1. Node names
        for node in container.nodes where node.name.lowercased().contains(lowerQ) {
            results.append(NodeSearchResult(
                id: "node-\(node.id)",
                nodeId: node.id,
                nodeName: node.name,
                matchSource: .nodeName,
                detail: "节点 #\(node.id) · 偏移 0x\(String(node.dataOffset, radix: 16).uppercased())",
                dataSize: Int(node.dataSize)
            ))
            if results.count >= 250 { break }
        }

        // 2. REDPackage symbols
        for (nodeId, symbols) in packageSymbolCache {
            let nodeName = container.nodes[nodeId].name
            let nodeSize = Int(container.nodes[nodeId].dataSize)
            var matched = [String]()
            for sym in symbols where sym.lowercased().contains(lowerQ) {
                matched.append(sym)
                if matched.count >= 8 { break }
            }
            if !matched.isEmpty {
                results.append(NodeSearchResult(
                    id: "pkg-\(nodeId)-\(matched.first ?? "")",
                    nodeId: nodeId,
                    nodeName: nodeName,
                    matchSource: .redPackageSymbol,
                    detail: "匹配符号: " + matched.joined(separator: ", "),
                    dataSize: nodeSize
                ))
            }
        }

        // 3. Inventory items (searches Chinese, English, and TweakDBID)
        for item in items {
            let zh = item.knownInfo?.chineseName?.lowercased() ?? ""
            let en = item.knownInfo?.englishName?.lowercased() ?? ""
            if item.displayName(for: language).lowercased().contains(lowerQ)
                || zh.contains(lowerQ)
                || en.contains(lowerQ)
                || item.tweakIDDisplay.lowercased().contains(lowerQ) {
                results.append(NodeSearchResult(
                    id: "item-\(item.id)",
                    nodeId: item.id,
                    nodeName: "itemData (\(item.displayName(for: language)))",
                    matchSource: .inventoryItem,
                    detail: "\(item.tweakIDDisplay) · 数量: \(item.quantity.map(String.init) ?? "-")",
                    dataSize: Int(container.nodes[item.id].dataSize)
                ))
            }
        }

        return results
    }
}
