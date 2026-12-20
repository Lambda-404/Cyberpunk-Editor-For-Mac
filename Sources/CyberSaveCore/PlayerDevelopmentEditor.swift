import Foundation

public struct DevelopmentPointsModel: Identifiable, Hashable {
    public var id: String { typeName }
    public let typeName: String
    public var unspent: Int32
    public var spent: Int32

    public var chineseLabel: String {
        switch typeName {
        case "Attribute": return "可用属性点"
        case "Primary": return "可用专长点 (技能点)"
        case "Secondary": return "次要专长点"
        case "Espionage": return "Relic 专长点 (往日之影)"
        default: return typeName
        }
    }

    public var fieldBadge: String {
        switch typeName {
        case "Attribute": return "AttributePoint · Attribute"
        case "Primary": return "PerkPoint · Primary"
        case "Espionage": return "RelicPoint · Espionage"
        default: return typeName
        }
    }
}

public struct ProficiencyModel: Identifiable, Hashable {
    public var id: String { typeName }
    public let typeName: String
    public var currentLevel: Int32
    public var currentExp: Int32
    public var expToLevel: Int32

    public var chineseLabel: String {
        switch typeName {
        case "Level": return "角色等级"
        case "StreetCred": return "街头声望"
        case "StrengthSkill": return "肉体专精 (2.0+)"
        case "ReflexesSkill": return "反应专精 (2.0+)"
        case "TechnicalAbilitySkill": return "技术能力专精 (2.0+)"
        case "IntelligenceSkill": return "智力专精 (2.0+)"
        case "CoolSkill": return "镇定专精 (2.0+)"
        case "Espionage": return "Relic 专精"
        case "Athletics": return "运动"
        case "Brawling": return "斗殴"
        case "ColdBlood": return "冷血"
        case "CombatHacking": return "快速破解"
        case "Crafting": return "制作"
        case "Demolition": return "歼灭"
        case "Engineering": return "工程"
        case "Gunslinger": return "手枪"
        case "Hacking": return "入侵协议"
        case "Kenjutsu": return "刀剑"
        case "Stealth": return "潜行"
        case "Assault": return "突击"
        default: return typeName
        }
    }
}

public struct BaseAttributeModel: Identifiable, Hashable {
    public var id: String { typeName }
    public let typeName: String
    public var value: Int32

    public var chineseLabel: String {
        switch typeName {
        case "Strength": return "肉体 (Body)"
        case "Reflexes": return "反应 (Reflexes)"
        case "TechnicalAbility": return "技术能力 (Tech)"
        case "Intelligence": return "智力 (Intelligence)"
        case "Cool": return "镇定 (Cool)"
        case "Espionage": return "Relic"
        case "Gunslinger": return "枪手"
        default: return typeName
        }
    }
}

public struct PlayerDevelopmentState {
    public var devPoints: [DevelopmentPointsModel]
    public var proficiencies: [ProficiencyModel]
    public var attributes: [BaseAttributeModel]
    public var lifePath: String

    public func devPoint(type: String) -> Int32 {
        devPoints.first(where: { $0.typeName == type })?.unspent ?? 0
    }

    public mutating func setDevPoint(type: String, unspent: Int32) {
        let clamped = max(0, unspent)
        if let idx = devPoints.firstIndex(where: { $0.typeName == type }) {
            devPoints[idx].unspent = clamped
        } else {
            devPoints.append(DevelopmentPointsModel(typeName: type, unspent: clamped, spent: 0))
        }
    }

    public var level: Int32 {
        get { proficiencies.first(where: { $0.typeName == "Level" })?.currentLevel ?? 1 }
        set {
            if let idx = proficiencies.firstIndex(where: { $0.typeName == "Level" }) {
                proficiencies[idx].currentLevel = max(1, newValue)
            }
        }
    }

    public var levelExp: Int32 {
        get { proficiencies.first(where: { $0.typeName == "Level" })?.currentExp ?? 0 }
        set {
            if let idx = proficiencies.firstIndex(where: { $0.typeName == "Level" }) {
                proficiencies[idx].currentExp = max(0, newValue)
            }
        }
    }

    public var streetCred: Int32 {
        get { proficiencies.first(where: { $0.typeName == "StreetCred" })?.currentLevel ?? 1 }
        set {
            if let idx = proficiencies.firstIndex(where: { $0.typeName == "StreetCred" }) {
                proficiencies[idx].currentLevel = max(1, newValue)
            }
        }
    }

    public var streetCredExp: Int32 {
        get { proficiencies.first(where: { $0.typeName == "StreetCred" })?.currentExp ?? 0 }
        set {
            if let idx = proficiencies.firstIndex(where: { $0.typeName == "StreetCred" }) {
                proficiencies[idx].currentExp = max(0, newValue)
            }
        }
    }
}

public final class PlayerDevelopmentEditor {
    public let package: REDPackage
    private let pddObjectIndex: Int

    public init(scriptableSystemsPayload: Data) throws {
        let pkg = try REDPackage.parse(nodePayload: scriptableSystemsPayload)
        guard let idx = pkg.firstObjectIndex(named: "PlayerDevelopmentData") else {
            throw REDPackageError.missingSymbol("PlayerDevelopmentData")
        }
        self.package = pkg
        self.pddObjectIndex = idx
    }

    public func readState() throws -> PlayerDevelopmentState {
        let objData = package.objects[pddObjectIndex].data
        let props = try REDPackage.parseProperties(in: objData)

        var devPoints = [DevelopmentPointsModel]()
        var proficiencies = [ProficiencyModel]()
        var attributes = [BaseAttributeModel]()
        var lifePath = ""

        for prop in props {
            let pName = package.name(at: prop.nameIndex)
            switch pName {
            case "devPoints":
                devPoints = try parseDevPoints(prop.data)
            case "proficiencies":
                proficiencies = try parseProficiencies(prop.data)
            case "attributes":
                attributes = try parseAttributes(prop.data)
            case "lifePath":
                if prop.data.count >= 2 {
                    let enumIdx = try BinaryReader.readUInt16(from: prop.data, at: 0)
                    lifePath = package.name(at: enumIdx)
                }
            default:
                break
            }
        }

        // Ensure core point types exist in UI model even if not yet serialized in save
        for coreType in ["Attribute", "Primary", "Espionage"] {
            if !devPoints.contains(where: { $0.typeName == coreType }) {
                devPoints.append(DevelopmentPointsModel(typeName: coreType, unspent: 0, spent: 0))
            }
        }

        return PlayerDevelopmentState(
            devPoints: devPoints,
            proficiencies: proficiencies,
            attributes: attributes,
            lifePath: lifePath
        )
    }

    public func writeState(_ state: PlayerDevelopmentState) throws -> Data {
        let objData = package.objects[pddObjectIndex].data
        var props = try REDPackage.parseProperties(in: objData)

        if let dpIdx = props.firstIndex(where: { package.name(at: $0.nameIndex) == "devPoints" }) {
            props[dpIdx].data = try serializeDevPoints(state.devPoints, existingData: props[dpIdx].data)
        }
        if let prIdx = props.firstIndex(where: { package.name(at: $0.nameIndex) == "proficiencies" }) {
            props[prIdx].data = try serializeProficiencies(state.proficiencies, existingData: props[prIdx].data)
        }
        if let atIdx = props.firstIndex(where: { package.name(at: $0.nameIndex) == "attributes" }) {
            props[atIdx].data = try serializeAttributes(state.attributes, existingData: props[atIdx].data)
        }

        package.objects[pddObjectIndex].data = REDPackage.serializeProperties(props)
        return package.serializeNodePayload()
    }

    // MARK: - Array Struct Parsers & Serializers

    private func parseDevPoints(_ data: Data) throws -> [DevelopmentPointsModel] {
        guard data.count >= 4 else { return [] }
        let count = Int(try BinaryReader.readUInt32(from: data, at: 0))
        var offset = 4
        var result = [DevelopmentPointsModel]()
        for _ in 0..<count {
            let (entries, nextOff) = try package.parseArrayStruct(in: data, at: offset)
            offset = nextOff

            var typeName = "Attribute" // Enum index 0 default
            var unspent: Int32 = 0
            var spent: Int32 = 0

            for entry in entries {
                switch package.name(at: entry.nameIndex) {
                case "type":
                    if entry.data.count >= 2 {
                        typeName = package.name(at: try BinaryReader.readUInt16(from: entry.data, at: 0))
                    }
                case "unspent":
                    if entry.data.count >= 4 {
                        unspent = Int32(bitPattern: try BinaryReader.readUInt32(from: entry.data, at: 0))
                    }
                case "spent":
                    if entry.data.count >= 4 {
                        spent = Int32(bitPattern: try BinaryReader.readUInt32(from: entry.data, at: 0))
                    }
                default:
                    break
                }
            }
            result.append(DevelopmentPointsModel(typeName: typeName, unspent: unspent, spent: spent))
        }
        return result
    }

    private func serializeDevPoints(_ items: [DevelopmentPointsModel], existingData: Data) throws -> Data {
        // Parse existing struct entries to preserve unknown properties / exact property ordering where possible
        var existingByType = [String: [REDPropertyEntry]]()
        if existingData.count >= 4 {
            let count = Int(try BinaryReader.readUInt32(from: existingData, at: 0))
            var offset = 4
            for _ in 0..<count {
                let (entries, nextOff) = try package.parseArrayStruct(in: existingData, at: offset)
                offset = nextOff
                var typeName = "Attribute"
                for e in entries where package.name(at: e.nameIndex) == "type" && e.data.count >= 2 {
                    typeName = package.name(at: try BinaryReader.readUInt16(from: e.data, at: 0))
                }
                existingByType[typeName] = entries
            }
        }

        let typePropName = package.ensureName("type")
        let typePropType = package.ensureName("gamedataDevelopmentPointType")
        let unspentPropName = package.ensureName("unspent")
        let spentPropName = package.ensureName("spent")
        let int32Type = package.ensureName("Int32")

        // Filter: keep items that existed originally OR have non-zero values
        let activeItems = items.filter { item in
            existingByType[item.typeName] != nil || item.unspent != 0 || item.spent != 0
        }

        var w = BinaryWriter()
        w.writeUInt32(UInt32(activeItems.count))

        for item in activeItems {
            var entries = existingByType[item.typeName] ?? []

            // Ensure `type` property (omit only if Attribute and wasn't explicitly stored)
            if item.typeName != "Attribute" {
                let enumIdx = package.ensureName(item.typeName)
                var enumWriter = BinaryWriter(capacity: 2)
                enumWriter.writeUInt16(enumIdx)
                if let idx = entries.firstIndex(where: { package.name(at: $0.nameIndex) == "type" }) {
                    entries[idx].data = enumWriter.data
                } else {
                    entries.insert(REDPropertyEntry(nameIndex: typePropName, typeIndex: typePropType, data: enumWriter.data), at: 0)
                }
            }

            // Set `unspent`
            var unspentWriter = BinaryWriter(capacity: 4)
            unspentWriter.writeInt32(item.unspent)
            if let idx = entries.firstIndex(where: { package.name(at: $0.nameIndex) == "unspent" }) {
                entries[idx].data = unspentWriter.data
            } else if item.unspent != 0 || entries.isEmpty {
                entries.append(REDPropertyEntry(nameIndex: unspentPropName, typeIndex: int32Type, data: unspentWriter.data))
            }

            // Set `spent` if present or non-zero
            if let idx = entries.firstIndex(where: { package.name(at: $0.nameIndex) == "spent" }) {
                var spentWriter = BinaryWriter(capacity: 4)
                spentWriter.writeInt32(item.spent)
                entries[idx].data = spentWriter.data
            } else if item.spent != 0 {
                var spentWriter = BinaryWriter(capacity: 4)
                spentWriter.writeInt32(item.spent)
                entries.append(REDPropertyEntry(nameIndex: spentPropName, typeIndex: int32Type, data: spentWriter.data))
            }

            let baseRel = 2 + entries.count * 8
            w.writeBytes(package.serializeArrayStruct(entries, baseRelOffset: baseRel))
        }

        return w.data
    }

    private func parseProficiencies(_ data: Data) throws -> [ProficiencyModel] {
        guard data.count >= 4 else { return [] }
        let count = Int(try BinaryReader.readUInt32(from: data, at: 0))
        var offset = 4
        var result = [ProficiencyModel]()
        for _ in 0..<count {
            let (entries, nextOff) = try package.parseArrayStruct(in: data, at: offset)
            offset = nextOff

            var typeName = "Athletics" // enum index 0 default
            var currentLevel: Int32 = 0
            var currentExp: Int32 = 0
            var expToLevel: Int32 = 0

            for entry in entries {
                switch package.name(at: entry.nameIndex) {
                case "type":
                    if entry.data.count >= 2 {
                        typeName = package.name(at: try BinaryReader.readUInt16(from: entry.data, at: 0))
                    }
                case "currentLevel":
                    if entry.data.count >= 4 {
                        currentLevel = Int32(bitPattern: try BinaryReader.readUInt32(from: entry.data, at: 0))
                    }
                case "currentExp":
                    if entry.data.count >= 4 {
                        currentExp = Int32(bitPattern: try BinaryReader.readUInt32(from: entry.data, at: 0))
                    }
                case "expToLevel":
                    if entry.data.count >= 4 {
                        expToLevel = Int32(bitPattern: try BinaryReader.readUInt32(from: entry.data, at: 0))
                    }
                default:
                    break
                }
            }
            result.append(ProficiencyModel(
                typeName: typeName,
                currentLevel: currentLevel,
                currentExp: currentExp,
                expToLevel: expToLevel
            ))
        }
        return result
    }

    private func serializeProficiencies(_ items: [ProficiencyModel], existingData: Data) throws -> Data {
        guard existingData.count >= 4 else { return existingData }
        let count = Int(try BinaryReader.readUInt32(from: existingData, at: 0))
        var offset = 4

        let currentLevelName = package.ensureName("currentLevel")
        let currentExpName = package.ensureName("currentExp")
        let int32Type = package.ensureName("Int32")

        var w = BinaryWriter(capacity: existingData.count + 64)
        w.writeUInt32(UInt32(count))

        for i in 0..<count {
            var (entries, nextOff) = try package.parseArrayStruct(in: existingData, at: offset)
            offset = nextOff

            var typeName = "Athletics"
            for e in entries where package.name(at: e.nameIndex) == "type" && e.data.count >= 2 {
                typeName = package.name(at: try BinaryReader.readUInt16(from: e.data, at: 0))
            }

            if let updated = items.first(where: { $0.typeName == typeName }) ?? (i < items.count ? items[i] : nil) {
                var lvlW = BinaryWriter(capacity: 4)
                lvlW.writeInt32(updated.currentLevel)
                if let idx = entries.firstIndex(where: { package.name(at: $0.nameIndex) == "currentLevel" }) {
                    entries[idx].data = lvlW.data
                } else if updated.currentLevel != 0 {
                    entries.append(REDPropertyEntry(nameIndex: currentLevelName, typeIndex: int32Type, data: lvlW.data))
                }

                if let idx = entries.firstIndex(where: { package.name(at: $0.nameIndex) == "currentExp" }) {
                    var expW = BinaryWriter(capacity: 4)
                    expW.writeInt32(updated.currentExp)
                    entries[idx].data = expW.data
                } else if updated.currentExp != 0 {
                    var expW = BinaryWriter(capacity: 4)
                    expW.writeInt32(updated.currentExp)
                    entries.append(REDPropertyEntry(nameIndex: currentExpName, typeIndex: int32Type, data: expW.data))
                }
            }

            w.writeBytes(package.serializeArrayStruct(entries, baseRelOffset: 2 + entries.count * 8))
        }

        return w.data
    }

    private func parseAttributes(_ data: Data) throws -> [BaseAttributeModel] {
        guard data.count >= 4 else { return [] }
        let count = Int(try BinaryReader.readUInt32(from: data, at: 0))
        var offset = 4
        var result = [BaseAttributeModel]()
        for _ in 0..<count {
            let (entries, nextOff) = try package.parseArrayStruct(in: data, at: offset)
            offset = nextOff
            var attrName = "Strength"
            var value: Int32 = 3
            for entry in entries {
                switch package.name(at: entry.nameIndex) {
                case "attributeName":
                    if entry.data.count >= 2 {
                        attrName = package.name(at: try BinaryReader.readUInt16(from: entry.data, at: 0))
                    }
                case "value":
                    if entry.data.count >= 4 {
                        value = Int32(bitPattern: try BinaryReader.readUInt32(from: entry.data, at: 0))
                    }
                default:
                    break
                }
            }
            result.append(BaseAttributeModel(typeName: attrName, value: value))
        }
        return result
    }

    private func serializeAttributes(_ items: [BaseAttributeModel], existingData: Data) throws -> Data {
        guard existingData.count >= 4 else { return existingData }
        let count = Int(try BinaryReader.readUInt32(from: existingData, at: 0))
        var offset = 4

        let valueName = package.ensureName("value")
        let int32Type = package.ensureName("Int32")

        var w = BinaryWriter(capacity: existingData.count)
        w.writeUInt32(UInt32(count))

        for i in 0..<count {
            var (entries, nextOff) = try package.parseArrayStruct(in: existingData, at: offset)
            offset = nextOff
            var attrName = "Strength"
            for e in entries where package.name(at: e.nameIndex) == "attributeName" && e.data.count >= 2 {
                attrName = package.name(at: try BinaryReader.readUInt16(from: e.data, at: 0))
            }
            if let updated = items.first(where: { $0.typeName == attrName }) ?? (i < items.count ? items[i] : nil) {
                var valW = BinaryWriter(capacity: 4)
                valW.writeInt32(updated.value)
                if let idx = entries.firstIndex(where: { package.name(at: $0.nameIndex) == "value" }) {
                    entries[idx].data = valW.data
                } else {
                    entries.append(REDPropertyEntry(nameIndex: valueName, typeIndex: int32Type, data: valW.data))
                }
            }
            w.writeBytes(package.serializeArrayStruct(entries, baseRelOffset: 2 + entries.count * 8))
        }
        return w.data
    }
}
