import Foundation

public struct PlayerStatBoostDescriptor: Identifiable, Hashable, Sendable {
    public var id: String { statName }
    public let statName: String
    public let chineseName: String
    public let englishName: String
    public let unit: String
    public let descriptionZh: String
    public let descriptionEn: String
    public let quickValues: [Int]
    public let maxValue: Int
    public let systemImage: String

    public func localizedName(for language: AppLanguage) -> String {
        language.effectiveLanguage == .english ? englishName : chineseName
    }

    public func localizedDescription(for language: AppLanguage) -> String {
        language.effectiveLanguage == .english ? descriptionEn : descriptionZh
    }
}

public struct PlayerTrainerPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let chineseTitle: String
    public let englishTitle: String
    public let chineseSubtitle: String
    public let englishSubtitle: String
    public let systemImage: String
    public let accentHex: String
    public let statBonuses: [String: Float]

    public func title(for language: AppLanguage) -> String {
        language.effectiveLanguage == .english ? englishTitle : chineseTitle
    }

    public func subtitle(for language: AppLanguage) -> String {
        language.effectiveLanguage == .english ? englishSubtitle : chineseSubtitle
    }
}

public enum PlayerTrainerService {
    public static let descriptors: [PlayerStatBoostDescriptor] = [
        PlayerStatBoostDescriptor(
            statName: "Memory",
            chineseName: "最大 RAM 容量",
            englishName: "Max RAM",
            unit: "RAM",
            descriptionZh: "永久增加主角最大 RAM 上限（无限黑客核心）",
            descriptionEn: "Permanently increases Max RAM capacity",
            quickValues: [20, 50, 100, 500],
            maxValue: 9999,
            systemImage: "memorychip.fill"
        ),
        PlayerStatBoostDescriptor(
            statName: "MemoryInCombatRegenRate",
            chineseName: "战斗内 RAM 回复",
            englishName: "Combat RAM Regen",
            unit: "/s",
            descriptionZh: "大幅提升交战时的 RAM 自动恢复速度",
            descriptionEn: "Increases RAM regeneration speed in combat",
            quickValues: [10, 50, 200],
            maxValue: 9999,
            systemImage: "bolt.horizontal.fill"
        ),
        PlayerStatBoostDescriptor(
            statName: "Health",
            chineseName: "最大生命值",
            englishName: "Max Health",
            unit: "HP",
            descriptionZh: "永久叠加最大生命值上限（类锁血体验）",
            descriptionEn: "Permanently increases Max Health",
            quickValues: [500, 2000, 9999],
            maxValue: 999_999,
            systemImage: "heart.fill"
        ),
        PlayerStatBoostDescriptor(
            statName: "HealthInCombatRegenRate",
            chineseName: "战斗内生命回复",
            englishName: "Combat HP Regen",
            unit: "/s",
            descriptionZh: "交战中高速自动回血，配合高血量近似无敌",
            descriptionEn: "High-speed health regen during combat",
            quickValues: [50, 200, 1000],
            maxValue: 99_999,
            systemImage: "cross.case.fill"
        ),
        PlayerStatBoostDescriptor(
            statName: "Armor",
            chineseName: "护甲值",
            englishName: "Armor",
            unit: "",
            descriptionZh: "永久增加主角基础护甲，大幅减免伤害",
            descriptionEn: "Permanently increases player Armor",
            quickValues: [500, 2000, 9999],
            maxValue: 999_999,
            systemImage: "shield.fill"
        ),
        PlayerStatBoostDescriptor(
            statName: "Humanity",
            chineseName: "义体容量上限",
            englishName: "Cyberware Capacity",
            unit: "",
            descriptionZh: "永久增加义体容量上限，随意安装全部顶级义体",
            descriptionEn: "Permanently increases Cyberware Capacity",
            quickValues: [100, 300, 1000],
            maxValue: 99_999,
            systemImage: "cpu.fill"
        ),
        PlayerStatBoostDescriptor(
            statName: "CarryCapacity",
            chineseName: "最大负重",
            englishName: "Carry Capacity",
            unit: "kg",
            descriptionZh: "永久增加背包负重上限，彻底告别超重慢走",
            descriptionEn: "Permanently increases Carry Capacity",
            quickValues: [500, 2000, 9999],
            maxValue: 999_999,
            systemImage: "scalemass.fill"
        ),
        PlayerStatBoostDescriptor(
            statName: "CritChance",
            chineseName: "暴击率",
            englishName: "Crit Chance",
            unit: "%",
            descriptionZh: "永久增加暴击率（100 即刀刀暴击）",
            descriptionEn: "Permanently increases Crit Chance (%)",
            quickValues: [25, 50, 100],
            maxValue: 100,
            systemImage: "scope"
        ),
        PlayerStatBoostDescriptor(
            statName: "CritDamage",
            chineseName: "暴击伤害",
            englishName: "Crit Damage",
            unit: "%",
            descriptionZh: "永久增加暴击伤害倍率（配合满暴击即一击必杀）",
            descriptionEn: "Permanently increases Crit Damage (%)",
            quickValues: [100, 500, 2000],
            maxValue: 99_999,
            systemImage: "flame.fill"
        ),
        PlayerStatBoostDescriptor(
            statName: "Stamina",
            chineseName: "最大耐力",
            englishName: "Max Stamina",
            unit: "",
            descriptionZh: "永久增加耐力上限，连斩冲刺无压力",
            descriptionEn: "Permanently increases Max Stamina",
            quickValues: [100, 500, 2000],
            maxValue: 99_999,
            systemImage: "figure.run"
        ),
        PlayerStatBoostDescriptor(
            statName: "MaxSpeed",
            chineseName: "移动速度加成",
            englishName: "Move Speed Bonus",
            unit: "m/s",
            descriptionZh: "适度提升移速（建议 +1 ~ +4，过高易穿模）",
            descriptionEn: "Increases movement speed (+1 to +4 recommended)",
            quickValues: [1, 2, 4],
            maxValue: 15,
            systemImage: "wind"
        ),
        PlayerStatBoostDescriptor(
            statName: "QuickHacksCooldownReduction",
            chineseName: "快速破解冷却缩减",
            englishName: "Quickhack Cooldown Reduction",
            unit: "%",
            descriptionZh: "大幅缩短快速破解冷却时间",
            descriptionEn: "Reduces quickhack cooldown time (%)",
            quickValues: [30, 60, 90],
            maxValue: 95,
            systemImage: "waveform.path.ecg"
        )
    ]

    public static let presets: [PlayerTrainerPreset] = [
        PlayerTrainerPreset(
            id: "netrunner",
            chineseTitle: "无限黑客超频流",
            englishTitle: "Infinite Netrunner",
            chineseSubtitle: "RAM +100 · 战内回蓝 +50/s · 破解冷却 -80% · 义体容量 +500",
            englishSubtitle: "RAM +100 · Combat Regen +50/s · Cooldown -80% · CW Capacity +500",
            systemImage: "memorychip.fill",
            accentHex: "cyan",
            statBonuses: [
                "Memory": 100,
                "MemoryInCombatRegenRate": 50,
                "QuickHacksCooldownReduction": 80,
                "Humanity": 500
            ]
        ),
        PlayerTrainerPreset(
            id: "god",
            chineseTitle: "不死战神（类锁血）",
            englishTitle: "God Mode (Tank)",
            chineseSubtitle: "生命 +9999 · 战内回血 +500/s · 护甲 +5000 · 耐力 +500",
            englishSubtitle: "HP +9999 · Combat Regen +500/s · Armor +5000 · Stamina +500",
            systemImage: "shield.lefthalf.filled",
            accentHex: "emerald",
            statBonuses: [
                "Health": 9999,
                "HealthInCombatRegenRate": 500,
                "Armor": 5000,
                "Stamina": 500
            ]
        ),
        PlayerTrainerPreset(
            id: "oneshot",
            chineseTitle: "一击必杀（满暴高伤）",
            englishTitle: "One-Shot Crit",
            chineseSubtitle: "暴击率 +100% · 暴击伤害 +1500%",
            englishSubtitle: "Crit Chance +100% · Crit Damage +1500%",
            systemImage: "flame.fill",
            accentHex: "crimson",
            statBonuses: [
                "CritChance": 100,
                "CritDamage": 1500
            ]
        ),
        PlayerTrainerPreset(
            id: "explorer",
            chineseTitle: "夜之城无忧探索",
            englishTitle: "Night City Explorer",
            chineseSubtitle: "负重 +9999 · 义体容量 +500 · 移速 +2.5",
            englishSubtitle: "Carry +9999 · CW Capacity +500 · Move Speed +2.5",
            systemImage: "figure.walk.motion",
            accentHex: "yellow",
            statBonuses: [
                "CarryCapacity": 9999,
                "Humanity": 500,
                "MaxSpeed": 2.5
            ]
        )
    ]

    public static func resolveStatName(alias: String) -> String? {
        let key = alias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch key {
        case "ram", "memory", "maxram": return "Memory"
        case "ramregen", "memoryregen", "memoryincombatregenrate": return "MemoryInCombatRegenRate"
        case "hp", "health", "maxhp": return "Health"
        case "hpregen", "healthregen", "healthincombatregenrate": return "HealthInCombatRegenRate"
        case "armor", "armour": return "Armor"
        case "humanity", "cw", "cyberware", "cyberwarecapacity": return "Humanity"
        case "carry", "weight", "carrycapacity": return "CarryCapacity"
        case "crit", "critchance": return "CritChance"
        case "critdmg", "critdamage": return "CritDamage"
        case "stamina": return "Stamina"
        case "speed", "maxspeed", "movespeed": return "MaxSpeed"
        case "qhcd", "cooldown", "quickhackscooldownreduction": return "QuickHacksCooldownReduction"
        default:
            return descriptors.first(where: { $0.statName.lowercased() == key })?.statName
        }
    }

    public static func readAllBonuses(from session: SaveSession) -> [String: Float] {
        guard let mgr = session.statsManager else { return [:] }
        var map = [String: Float]()
        for desc in descriptors {
            map[desc.statName] = mgr.readPlayerAdditiveBonus(statName: desc.statName)
        }
        return map
    }

    public static func setBonus(statName: String, value: Float, on session: SaveSession) -> Bool {
        guard let mgr = session.statsManager else { return false }
        let clamped = max(0, value)
        mgr.setPlayerAdditiveBonus(statName: statName, value: clamped)
        if statName == "Humanity" {
            // Also raise HumanityTotalMaxValue so the 500 ceiling can lift if permitted
            mgr.setPlayerAdditiveBonus(statName: "HumanityTotalMaxValue", value: clamped)
        }
        return true
    }

    public static func isZeroCyberwareCostEnabled(in session: SaveSession) -> Bool {
        guard let mgr = session.statsManager,
              let mult = mgr.readPlayerMultiplier(statName: "HumanityAllocated") else {
            return false
        }
        return mult <= 0.001
    }

    public static func setZeroCyberwareCost(_ enabled: Bool, on session: SaveSession) -> Bool {
        guard let mgr = session.statsManager else { return false }
        mgr.setPlayerMultiplier(statName: "HumanityAllocated", value: enabled ? 0.0 : nil)
        return true
    }

    public static func applyPreset(_ preset: PlayerTrainerPreset, on session: SaveSession) -> Bool {
        guard let mgr = session.statsManager else { return false }
        for (stat, targetVal) in preset.statBonuses {
            let current = mgr.readPlayerAdditiveBonus(statName: stat)
            let nextVal = max(current, targetVal)
            mgr.setPlayerAdditiveBonus(statName: stat, value: nextVal)
            if stat == "Humanity" {
                mgr.setPlayerAdditiveBonus(statName: "HumanityTotalMaxValue", value: nextVal)
            }
        }
        return true
    }

    public static func resetAllBonuses(on session: SaveSession) -> Bool {
        guard let mgr = session.statsManager else { return false }
        for desc in descriptors where desc.statName != "Humanity" {
            mgr.setPlayerAdditiveBonus(statName: desc.statName, value: 0)
        }
        mgr.setPlayerAdditiveBonus(statName: "HumanityTotalMaxValue", value: 0)
        mgr.setPlayerMultiplier(statName: "HumanityAllocated", value: nil)
        return true
    }
}
