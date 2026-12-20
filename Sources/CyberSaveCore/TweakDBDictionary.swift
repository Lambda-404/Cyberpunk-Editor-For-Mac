import Foundation

public struct TweakDBSlotPart: Hashable, Sendable {
    public let itemPartPreset: UInt64
    public let slot: UInt64

    public init(itemPartPreset: UInt64, slot: UInt64) {
        self.itemPartPreset = itemPartPreset
        self.slot = slot
    }
}

public struct TweakDBItemInfo: Hashable, Sendable {
    public let tweakDBID: String
    public let rawKey: UInt64
    public let chineseName: String?
    public let englishName: String?
    public let rawType: String
    public let isSingleInstance: Bool
    public let defaultIsItemPlus: Int
    public let defaultQuality: String?
    public let slotParts: [TweakDBSlotPart]
    public let isPlayerUsable: Bool
    public let cyberwareArea: String?

    public var crc32: UInt32 {
        UInt32(truncatingIfNeeded: rawKey & 0xFFFFFFFF)
    }

    public var length: UInt8 {
        UInt8(truncatingIfNeeded: (rawKey >> 32) & 0xFF)
    }

    public var isStackable: Bool {
        isSingleInstance
    }

    public var hasDisplayName: Bool {
        !(chineseName ?? "").isEmpty || !(englishName ?? "").isEmpty
    }

    public var isQuickhack: Bool {
        rawType == "Part" && tweakDBID.contains("Program")
    }

    public var isCyberware: Bool {
        rawType == "Cyberware"
    }

    /// Weapons and Clothing use StatsSystem modifiers for custom Quality / ItemLevel in Patch 2.5.
    /// Cyberware, Quickhacks, and WeaponMods derive their tier natively from their TweakDB record.
    public var supportsCustomStats: Bool {
        rawType == "Weapon" || rawType == "WeaponItem" || rawType == "Clothing"
    }

    public var nativeTierBadge: String? {
        let tid = tweakDBID
        if tid.contains("LegendaryPlusPlus") || tid.contains("Lvl4PlusPlus") || tid.contains("ApogeePlusPlus") {
            return "Tier 5++"
        }
        if tid.contains("LegendaryPlus") || tid.contains("ApogeePlus") {
            return "Tier 5+"
        }
        if tid.contains("Legendary") || tid.contains("Lvl4Program") || tid.contains("BlackWallProgramLvl4") || tid.contains("IconicProgram") {
            return "Tier 5"
        }
        if tid.contains("EpicPlus") { return "Tier 4+" }
        if tid.contains("Epic") || tid.contains("Lvl3") { return "Tier 4" }
        if tid.contains("RarePlus") { return "Tier 3+" }
        if tid.contains("Rare") || tid.contains("Lvl2") { return "Tier 3" }
        if tid.contains("UncommonPlus") { return "Tier 2+" }
        if tid.contains("Uncommon") || tid.contains("Lvl1") { return "Tier 2" }
        if tid.contains("Common") && !tid.contains("Material") { return "Tier 1" }

        if let q = defaultQuality {
            let plus = defaultIsItemPlus >= 2 ? "++" : (defaultIsItemPlus == 1 ? "+" : "")
            switch q {
            case "Common": return "Tier 1\(plus)"
            case "Uncommon": return "Tier 2\(plus)"
            case "Rare": return "Tier 3\(plus)"
            case "Epic": return "Tier 4\(plus)"
            case "Legendary": return "Tier 5\(plus)"
            default: break
            }
        }
        return nil
    }

    public func localizedCyberwareArea(for language: AppLanguage) -> String? {
        guard let area = cyberwareArea, !area.isEmpty else { return nil }
        if language.effectiveLanguage == .english { return area }
        switch area {
        case "SystemReplacementCW": return "操作系统 (OS)"
        case "EyesCW": return "眼部义体"
        case "HandsCW": return "手掌义体"
        case "ArmsCW": return "手臂义体"
        case "LegsCW": return "腿部义体"
        case "FrontalCortexCW": return "额叶皮质"
        case "NervousSystemCW": return "神经系统"
        case "CardiovascularSystemCW": return "循环系统"
        case "ImmuneSystemCW": return "免疫系统"
        case "IntegumentarySystemCW": return "表皮系统"
        case "SkeletonCW": return "骨骼系统"
        default: return area
        }
    }

    public func localizedName(for language: AppLanguage) -> String {
        let mode = language.effectiveLanguage
        let zh = chineseName?.isEmpty == false ? chineseName : nil
        let en = englishName?.isEmpty == false ? englishName : nil

        switch mode {
        case .zhHans, .system:
            if let zh { return zh }
            if let en { return en }
        case .english:
            if let en { return en }
            if let zh { return zh }
        case .bilingual:
            if let zh, let en {
                return zh == en ? zh : "\(zh) · \(en)"
            }
            if let zh { return zh }
            if let en { return en }
        }
        return String(format: "%@ (0x%08X)", localizedCategory(for: language), crc32)
    }

    public func localizedCategory(for language: AppLanguage) -> String {
        let isEnglish = language.effectiveLanguage == .english
        if isQuickhack {
            return isEnglish ? "Quickhack" : "快速破解"
        }
        switch rawType {
        case "Weapon", "WeaponItem":
            return isEnglish ? "Weapon" : "武器"
        case "Clothing":
            return isEnglish ? "Clothing" : "服装"
        case "Cyberware":
            return isEnglish ? "Cyberware" : "义体"
        case "Consumable":
            return isEnglish ? "Consumable" : "消耗品"
        case "Gadget":
            return isEnglish ? "Gadget / Grenade" : "手雷/道具"
        case "ItemRecipe":
            return isEnglish ? "Crafting Spec" : "制作规范"
        case "WeaponMod":
            return isEnglish ? "Weapon Mod" : "武器配件"
        case "Part":
            return isEnglish ? "Mod / Part" : "插件/配件"
        case "UIGlamdocCustomizationItem":
            return isEnglish ? "Customization" : "外观定制"
        case "Currency":
            return isEnglish ? "Currency" : "货币"
        case "Material":
            return isEnglish ? "Material" : "制作材料"
        case "QuickhackMaterial":
            return isEnglish ? "Quickhack Component" : "破解组件"
        case "Ammo":
            return isEnglish ? "Ammo" : "弹药"
        case "General", "Item":
            return isEnglish ? "Item" : "通用物品"
        default:
            return isEnglish ? rawType : "通用物品"
        }
    }
}

public struct TweakDBCatalogItem: Identifiable, Hashable, Sendable {
    public var id: UInt64 { info.rawKey }
    public let info: TweakDBItemInfo

    public init(info: TweakDBItemInfo) {
        self.info = info
    }
}

private struct BundledDBRoot: Decodable {
    let version: String
    let source: String
    let items: [String: BundledDBEntry]
}

private struct BundledDBEntry: Decodable {
    let id: String?
    let pl: Bool?
    let cw: String?
    let en: String?
    let zh: String?
    let t: String
    let s: Bool
    let ip: Int?
    let q: String?
    let p: [[UInt64]]?
}

public enum TweakDBDictionary {
    /// Key matches Cyberpunk 2077's native little-endian TweakDBID UInt64: `crc32 | (length << 32)`.
    public static func makeKey(crc32: UInt32, length: UInt8) -> UInt64 {
        UInt64(crc32) | (UInt64(length) << 32)
    }

    public static func makeKey(tweakDBID: String) -> UInt64 {
        makeKey(crc32: CRC32.hash(tweakDBID), length: UInt8(tweakDBID.utf8.count))
    }

    // Standard attachment & root TweakDBID keys verified from Patch 2.5 AutoSave-0
    public static let genericItemRootKey = makeKey(tweakDBID: "Items.GenericItemRoot")
    public static let genericItemRootSlotKey = makeKey(tweakDBID: "AttachmentSlots.GenericItemRoot")
    public static let cyberdeckProgramSlot1Key = makeKey(tweakDBID: "AttachmentSlots.CyberdeckProgram1")
    public static let genericWeaponMod1SlotKey = makeKey(tweakDBID: "AttachmentSlots.GenericWeaponMod1")

    private static let curatedByKey: [UInt64: TweakDBItemInfo] = {
        var map = [UInt64: TweakDBItemInfo]()
        for entry in knownItems {
            map[entry.rawKey] = entry
        }
        return map
    }()

    private static let bundledDB: (version: String, items: [UInt64: TweakDBItemInfo]) = {
        guard let url = locateDatabaseURL(),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(BundledDBRoot.self, from: data) else {
            return ("2.5", [:])
        }

        var map = [UInt64: TweakDBItemInfo]()
        map.reserveCapacity(decoded.items.count)
        for (keyStr, entry) in decoded.items {
            guard let key = UInt64(keyStr) else { continue }
            let crc = UInt32(truncatingIfNeeded: key & 0xFFFFFFFF)
            let len = UInt8(truncatingIfNeeded: (key >> 32) & 0xFF)
            let curated = curatedByKey[key]

            let slotParts = (entry.p ?? []).compactMap { pair -> TweakDBSlotPart? in
                guard pair.count == 2 else { return nil }
                return TweakDBSlotPart(itemPartPreset: pair[0], slot: pair[1])
            }

            let idText = curated?.tweakDBID ?? entry.id ?? String(format: "TweakDB:%llu (0x%08X/%d)", key, crc, len)
            map[key] = TweakDBItemInfo(
                tweakDBID: idText,
                rawKey: key,
                chineseName: curated?.chineseName ?? entry.zh,
                englishName: curated?.englishName ?? entry.en,
                rawType: curated?.rawType ?? entry.t,
                isSingleInstance: entry.s,
                defaultIsItemPlus: entry.ip ?? 0,
                defaultQuality: entry.q,
                slotParts: slotParts,
                isPlayerUsable: curated?.isPlayerUsable ?? (entry.pl ?? false),
                cyberwareArea: entry.cw
            )
        }
        return (decoded.version, map)
    }()

    public static let allCatalogItems: [TweakDBCatalogItem] = {
        var merged = bundledDB.items
        for (key, item) in curatedByKey where merged[key] == nil {
            merged[key] = item
        }
        return merged.values
            .sorted { a, b in
                if a.isPlayerUsable != b.isPlayerUsable {
                    return a.isPlayerUsable && !b.isPlayerUsable
                }
                if a.hasDisplayName != b.hasDisplayName {
                    return a.hasDisplayName && !b.hasDisplayName
                }
                let an = a.chineseName ?? a.englishName ?? a.tweakDBID
                let bn = b.chineseName ?? b.englishName ?? b.tweakDBID
                let cmp = an.localizedCaseInsensitiveCompare(bn)
                if cmp != .orderedSame {
                    return cmp == .orderedAscending
                }
                return a.tweakDBID < b.tweakDBID
            }
            .map(TweakDBCatalogItem.init)
    }()

    private static func locateDatabaseURL() -> URL? {
        if let url = Bundle.module.url(forResource: "ItemDatabase25", withExtension: "json") {
            return url
        }
        if let url = Bundle.main.url(forResource: "ItemDatabase25", withExtension: "json") {
            return url
        }
        if let bundleURL = Bundle.main.url(forResource: "CyberpunkEditorForMac_CyberSaveCore", withExtension: "bundle"),
           let subBundle = Bundle(url: bundleURL),
           let url = subBundle.url(forResource: "ItemDatabase25", withExtension: "json") {
            return url
        }
        return nil
    }

    public static var databaseCount: Int {
        bundledDB.items.count
    }

    public static var databaseVersion: String {
        bundledDB.version
    }

    public static func lookup(crc32: UInt32, length: UInt8) -> TweakDBItemInfo? {
        let key = makeKey(crc32: crc32, length: length)
        return lookup(key: key)
    }

    public static func lookup(key: UInt64) -> TweakDBItemInfo? {
        if let dbEntry = bundledDB.items[key] {
            return dbEntry
        }
        return curatedByKey[key]
    }

    private static let catalogByLowercaseID: [String: TweakDBCatalogItem] = {
        var map = [String: TweakDBCatalogItem]()
        map.reserveCapacity(allCatalogItems.count)
        for item in allCatalogItems {
            let lower = item.info.tweakDBID.lowercased()
            if map[lower] == nil || (item.info.isPlayerUsable && !(map[lower]?.info.isPlayerUsable ?? false)) {
                map[lower] = item
            }
        }
        return map
    }()

    /// Case-insensitive exact lookup by TweakDBID string (e.g. `"Items.Preset_Katana_Wakako"`),
    /// falling back to raw CRC32+length key lookup in the 2.5 database.
    public static func lookup(tweakDBID: String) -> TweakDBCatalogItem? {
        let trimmed = tweakDBID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let exact = catalogByLowercaseID[trimmed.lowercased()] {
            return exact
        }
        if trimmed.utf8.count <= 255 {
            let key = makeKey(tweakDBID: trimmed)
            if let info = lookup(key: key) {
                return TweakDBCatalogItem(info: info)
            }
        }
        return nil
    }

    /// Creates a synthetic catalog entry for `--force` console insertion when an ID is not in the bundled 2.5 DB.
    public static func makeSyntheticCatalogItem(tweakDBID: String) -> TweakDBCatalogItem {
        let trimmed = tweakDBID.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawKey = makeKey(tweakDBID: trimmed)
        let lower = trimmed.lowercased()
        let isSingle = lower.contains("material") || lower.contains("ammo") || lower.contains("money")
            || lower.contains("consumable") || lower.contains("skillbook") || lower.contains("shard")
        let info = TweakDBItemInfo(
            tweakDBID: trimmed,
            rawKey: rawKey,
            chineseName: nil,
            englishName: trimmed,
            rawType: isSingle ? "Item" : "General",
            isSingleInstance: isSingle,
            defaultIsItemPlus: 0,
            defaultQuality: nil,
            slotParts: [],
            isPlayerUsable: false,
            cyberwareArea: nil
        )
        return TweakDBCatalogItem(info: info)
    }

    /// Searches the bundled 2.5 catalog by TweakDBID, Chinese name, or English name with relevance ranking.
    public static func searchCatalog(query: String, limit: Int = 15, usableOnly: Bool = false) -> [TweakDBCatalogItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else {
            return Array(allCatalogItems.prefix(limit))
        }

        let tokens = q.split(whereSeparator: { $0.isWhitespace || $0 == "_" || $0 == "." }).map(String.init)
        var scored = [(item: TweakDBCatalogItem, score: Int)]()
        scored.reserveCapacity(64)

        for item in allCatalogItems {
            if usableOnly && !item.info.isPlayerUsable { continue }
            let tid = item.info.tweakDBID.lowercased()
            let zh = item.info.chineseName?.lowercased() ?? ""
            let en = item.info.englishName?.lowercased() ?? ""

            var score = 0
            if tid == q || zh == q || en == q {
                score = 1000
            } else if tid.hasPrefix(q) || zh.hasPrefix(q) || en.hasPrefix(q) {
                score = 700
            } else if tid.contains(q) || zh.contains(q) || en.contains(q) {
                score = 450
            } else if tokens.count > 1 && tokens.allSatisfy({ tid.contains($0) || zh.contains($0) || en.contains($0) }) {
                score = 300
            } else {
                continue
            }

            if item.info.isPlayerUsable { score += 120 }
            if item.info.hasDisplayName { score += 40 }
            scored.append((item, score))
        }

        scored.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.item.info.tweakDBID.count < b.item.info.tweakDBID.count
        }

        return scored.prefix(limit).map(\.item)
    }

    /// Finds the closest TweakDB catalog items for typo suggestions when an unknown ID is entered.
    public static func suggestSimilar(to rawQuery: String, limit: Int = 5) -> [TweakDBCatalogItem] {
        let q = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }

        let direct = searchCatalog(query: q, limit: limit, usableOnly: false)
        if direct.count >= limit { return direct }

        let normalized = q.hasPrefix("items.") ? String(q.dropFirst("items.".count)) : q
        let tokens = normalized
            .split(whereSeparator: { $0 == "_" || $0 == "." || $0 == "-" || $0.isWhitespace })
            .map(String.init)
            .filter { $0.count >= 2 }

        var scored = [(item: TweakDBCatalogItem, score: Int)]()
        var seen = Set<UInt64>()
        for item in direct {
            seen.insert(item.id)
            scored.append((item, 1000))
        }

        if !tokens.isEmpty {
            for item in allCatalogItems where !seen.contains(item.id) {
                let tid = item.info.tweakDBID.lowercased()
                let zh = item.info.chineseName?.lowercased() ?? ""
                let en = item.info.englishName?.lowercased() ?? ""

                var matchedTokens = 0
                for tok in tokens {
                    if tid.contains(tok) || zh.contains(tok) || en.contains(tok) {
                        matchedTokens += 1
                    }
                }
                guard matchedTokens > 0 else { continue }
                var score = matchedTokens * 100
                if item.info.isPlayerUsable { score += 45 }
                if item.info.hasDisplayName { score += 15 }
                // Bonus for shorter, cleaner IDs
                score -= min(40, abs(tid.count - q.count))
                scored.append((item, score))
            }
        }

        scored.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.item.info.tweakDBID < b.item.info.tweakDBID
        }
        return scored.prefix(limit).map(\.item)
    }

    public static let moneyCRC32: UInt32 = CRC32.hash("Items.money")
    public static let moneyLength: UInt8 = UInt8("Items.money".utf8.count)

    private static func makeCurated(
        id: String,
        zh: String,
        en: String,
        type: String,
        single: Bool
    ) -> TweakDBItemInfo {
        TweakDBItemInfo(
            tweakDBID: id,
            rawKey: makeKey(tweakDBID: id),
            chineseName: zh,
            englishName: en,
            rawType: type,
            isSingleInstance: single,
            defaultIsItemPlus: 0,
            defaultQuality: nil,
            slotParts: [],
            isPlayerUsable: true,
            cyberwareArea: nil
        )
    }

    public static let knownItems: [TweakDBItemInfo] = [
        makeCurated(id: "Items.money", zh: "欧元 (Eddies)", en: "Eurodollars", type: "Currency", single: true),

        makeCurated(id: "Items.CommonMaterial1", zh: "普通物品组件 (Tier 1)", en: "Tier 1 Item Components", type: "Material", single: true),
        makeCurated(id: "Items.UncommonMaterial1", zh: "精良物品组件 (Tier 2)", en: "Tier 2 Item Components", type: "Material", single: true),
        makeCurated(id: "Items.RareMaterial1", zh: "稀有物品组件 (Tier 3)", en: "Tier 3 Item Components", type: "Material", single: true),
        makeCurated(id: "Items.RareMaterial2", zh: "稀有升级组件", en: "Rare Upgrade Components", type: "Material", single: true),
        makeCurated(id: "Items.EpicMaterial1", zh: "史诗物品组件 (Tier 4)", en: "Tier 4 Item Components", type: "Material", single: true),
        makeCurated(id: "Items.EpicMaterial2", zh: "史诗升级组件", en: "Epic Upgrade Components", type: "Material", single: true),
        makeCurated(id: "Items.LegendaryMaterial1", zh: "传说物品组件 (Tier 5)", en: "Tier 5 Item Components", type: "Material", single: true),
        makeCurated(id: "Items.LegendaryMaterial2", zh: "传说升级组件", en: "Legendary Upgrade Components", type: "Material", single: true),

        makeCurated(id: "Items.QuickHackUncommonMaterial1", zh: "精良快速破解组件", en: "Tier 2 Quickhack Components", type: "QuickhackMaterial", single: true),
        makeCurated(id: "Items.QuickHackRareMaterial1", zh: "稀有快速破解组件", en: "Tier 3 Quickhack Components", type: "QuickhackMaterial", single: true),
        makeCurated(id: "Items.QuickHackEpicMaterial1", zh: "史诗快速破解组件", en: "Tier 4 Quickhack Components", type: "QuickhackMaterial", single: true),
        makeCurated(id: "Items.QuickHackLegendaryMaterial1", zh: "传说快速破解组件", en: "Tier 5 Quickhack Components", type: "QuickhackMaterial", single: true),

        makeCurated(id: "Ammo.HandgunAmmo", zh: "手枪弹药", en: "Handgun Ammo", type: "Ammo", single: true),
        makeCurated(id: "Ammo.RifleAmmo", zh: "步枪弹药", en: "Rifle Ammo", type: "Ammo", single: true),
        makeCurated(id: "Ammo.ShotgunAmmo", zh: "霰弹枪弹药", en: "Shotgun Ammo", type: "Ammo", single: true),
        makeCurated(id: "Ammo.SniperRifleAmmo", zh: "狙击步枪弹药", en: "Sniper Rifle Ammo", type: "Ammo", single: true),
        makeCurated(id: "Ammo.Special", zh: "特殊弹药", en: "Special Ammo", type: "Ammo", single: true),

        makeCurated(id: "Items.FirstAidWhiffV0", zh: "倾力一搏 Mk.1", en: "MaxDoc Mk.1", type: "Consumable", single: true),
        makeCurated(id: "Items.FirstAidWhiffV1", zh: "倾力一搏 Mk.2", en: "MaxDoc Mk.2", type: "Consumable", single: true),
        makeCurated(id: "Items.FirstAidWhiffV2", zh: "倾力一搏 Mk.3", en: "MaxDoc Mk.3", type: "Consumable", single: true),
        makeCurated(id: "Items.BonesMcCoy70V0", zh: "复康注射剂 Mk.1", en: "Bounce Back Mk.1", type: "Consumable", single: true),
        makeCurated(id: "Items.BonesMcCoy70V1", zh: "复康注射剂 Mk.2", en: "Bounce Back Mk.2", type: "Consumable", single: true),
        makeCurated(id: "Items.BonesMcCoy70V2", zh: "复康注射剂 Mk.3", en: "Bounce Back Mk.3", type: "Consumable", single: true),
        makeCurated(id: "Items.CarryCapacityBooster", zh: "负重强化剂", en: "Capacity Booster", type: "Consumable", single: true),
        makeCurated(id: "Items.HealthBooster", zh: "生命强化剂", en: "Health Booster", type: "Consumable", single: true),
        makeCurated(id: "Items.StaminaBooster", zh: "耐力强化剂", en: "Stamina Booster", type: "Consumable", single: true),
        makeCurated(id: "Items.MemoryBooster", zh: "RAM 强化剂", en: "RAM Jolt", type: "Consumable", single: true),
        makeCurated(id: "Items.BlackLaceV0", zh: "黑蕾丝", en: "Black Lace Mk.1", type: "Consumable", single: true),

        makeCurated(id: "Items.Skillbook_Attribute_Reward", zh: "属性点芯片", en: "Attribute Shard", type: "Item", single: true),
        makeCurated(id: "Items.PerkPointSkillbook", zh: "专长点芯片", en: "Perk Shard", type: "Item", single: true),
        makeCurated(id: "Items.CarryCapacitySkillbook", zh: "负重芯片", en: "Carry Capacity Shard", type: "Item", single: true),

        makeCurated(id: "Items.Preset_Liberty_Dex", zh: "退路", en: "Plan B", type: "Weapon", single: false),
        makeCurated(id: "Items.Preset_Katana_Saburo", zh: "觉", en: "Satori", type: "Weapon", single: false),
        makeCurated(id: "Items.Preset_Katana_Wakako", zh: "白虎", en: "Byakko", type: "Weapon", single: false),
        makeCurated(id: "Items.Preset_Overture_Kerry", zh: "大天使", en: "Archangel", type: "Weapon", single: false),
        makeCurated(id: "Items.Preset_Malorian_Arms_3516", zh: "马洛里安武器公司 3516", en: "Malorian Arms 3516", type: "Weapon", single: false),
        makeCurated(id: "Items.Preset_Ajax_Moron", zh: "莫伦·拉贝", en: "Moron Labe", type: "Weapon", single: false),
        makeCurated(id: "Items.Preset_Carnage_Mox", zh: "莫克斯", en: "Mox", type: "Weapon", single: false),
        makeCurated(id: "Items.Preset_Grad_Panam", zh: "守望", en: "Overwatch", type: "Weapon", single: false),
        makeCurated(id: "Items.Preset_Baton_Meredith", zh: "飞天舞", en: "Sir John Phallustiff", type: "Weapon", single: false)
    ]
}
