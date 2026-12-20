import Foundation

public struct ConsoleEntry: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case command
        case success
        case info
        case warning
        case error
    }

    public let id: UUID
    public let timestamp: Date
    public let kind: Kind
    public let text: String
    public let insertableCommand: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        kind: Kind,
        text: String,
        insertableCommand: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.text = text
        self.insertableCommand = insertableCommand
    }
}

public enum ConsoleAction: Equatable, Sendable {
    case none
    case save
    case saveAs
    case backup
    case reload
    case clear
}

public struct ConsoleBatchResult: Sendable {
    public var entries: [ConsoleEntry]
    public var didMutate: Bool
    public var didMutateBaseAttributes: Bool
    public var mutatedCount: Int
    public var errorCount: Int
    public var action: ConsoleAction

    public init(
        entries: [ConsoleEntry] = [],
        didMutate: Bool = false,
        didMutateBaseAttributes: Bool = false,
        mutatedCount: Int = 0,
        errorCount: Int = 0,
        action: ConsoleAction = .none
    ) {
        self.entries = entries
        self.didMutate = didMutate
        self.didMutateBaseAttributes = didMutateBaseAttributes
        self.mutatedCount = mutatedCount
        self.errorCount = errorCount
        self.action = action
    }
}

public struct ConsoleSuggestion: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let completionText: String

    public init(id: String, title: String, subtitle: String, completionText: String) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.completionText = completionText
    }
}

public enum ConsoleEngine {
    /// Executes a single-line or multi-line batch of CET / CLI commands against `session`.
    public static func executeBatch(
        _ rawInput: String,
        on session: SaveSession,
        language: AppLanguage = .zhHans
    ) -> ConsoleBatchResult {
        let statements = ConsoleCommandParser.splitStatements(rawInput)
        guard !statements.isEmpty else {
            return ConsoleBatchResult()
        }

        var result = ConsoleBatchResult()

        for stmt in statements {
            do {
                let cmd = try ConsoleCommandParser.parseStatement(stmt)
                executeSingle(cmd, on: session, language: language, result: &result)
            } catch {
                result.errorCount += 1
                result.entries.append(ConsoleEntry(
                    kind: .error,
                    text: "✗ \(error.localizedDescription)"
                ))
            }
        }

        if statements.count > 1 {
            let summaryKind: ConsoleEntry.Kind = result.errorCount == 0 ? .success : (result.mutatedCount > 0 ? .warning : .error)
            result.entries.append(ConsoleEntry(
                kind: summaryKind,
                text: "批量执行完成：共 \(statements.count) 条，成功修改 \(result.mutatedCount) 项，失败 \(result.errorCount) 条。"
            ))
        }

        return result
    }

    private static func executeSingle(
        _ command: ConsoleCommand,
        on session: SaveSession,
        language: AppLanguage,
        result: inout ConsoleBatchResult
    ) {
        switch command {
        case .help(let topic):
            result.entries.append(contentsOf: helpEntries(topic: topic))

        case .status:
            let s = session.playerState
            let issues = session.scanInventoryIssues(language: language)
            let attrs = s.attributes
                .filter { ["Strength", "Reflexes", "TechnicalAbility", "Intelligence", "Cool"].contains($0.typeName) }
                .map { "\($0.typeName)=\($0.value)" }
                .joined(separator: "  ")
            let text = """
            存档：\(session.summary.name) (Patch \(session.summary.buildPatch) · v\(session.summary.saveVersion))
            等级：Lv.\(s.level)  声望：\(s.streetCred)  欧元：€$ \(session.eddies)
            点数：属性点 \(s.devPoint(type: "Attribute")) · 专长点 \(s.devPoint(type: "Primary")) · Relic点 \(s.devPoint(type: "Espionage"))
            属性：\(attrs)
            背包：\(session.items.count) 项物品（异常项：\(issues.count)）
            """
            result.entries.append(ConsoleEntry(kind: .info, text: text))

        case .addItem(let target, let quantity, let tier, let level, let force, let fromCET):
            executeAddItem(
                target: target,
                quantity: quantity,
                tier: tier,
                level: level,
                force: force,
                fromCET: fromCET,
                session: session,
                language: language,
                result: &result
            )

        case .removeItem(let target, let quantity):
            executeRemoveItem(target: target, quantity: quantity, session: session, language: language, result: &result)

        case .setStat(let field, let mutation):
            executeSetStat(field: field, mutation: mutation, session: session, result: &result)

        case .giveStat(let field, let delta):
            executeGiveStat(field: field, delta: delta, session: session, result: &result)

        case .boostStat(let statAlias, let value):
            executeBoostStat(statAlias: statAlias, value: value, session: session, language: language, result: &result)

        case .applyPreset(let presetID):
            executeApplyPreset(presetID: presetID, session: session, language: language, result: &result)

        case .searchCatalog(let query, let limit):
            let matches = TweakDBDictionary.searchCatalog(query: query, limit: limit, usableOnly: false)
            if matches.isEmpty {
                result.entries.append(ConsoleEntry(kind: .warning, text: "未在 2.5 物品库中找到匹配「\(query)」的条目。"))
            } else {
                result.entries.append(ConsoleEntry(kind: .info, text: "找到 \(matches.count) 条匹配「\(query)」的物品（点击下方条目可快速填入命令）："))
                for item in matches {
                    let name = item.info.localizedName(for: language)
                    let cat = item.info.localizedCategory(for: language)
                    let usableTag = item.info.isPlayerUsable ? "" : " [NPC/内部]"
                    result.entries.append(ConsoleEntry(
                        kind: .info,
                        text: "  • \(name) [\(cat)\(usableTag)] — \(item.info.tweakDBID)",
                        insertableCommand: "Game.AddToInventory(\"\(item.info.tweakDBID)\", 1)"
                    ))
                }
            }

        case .listInventory(let query):
            let q = query?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let filtered = session.items.filter { item in
                guard !q.isEmpty else { return true }
                let zh = item.knownInfo?.chineseName?.lowercased() ?? ""
                let en = item.knownInfo?.englishName?.lowercased() ?? ""
                return item.displayName(for: language).lowercased().contains(q)
                    || zh.contains(q)
                    || en.contains(q)
                    || item.tweakIDDisplay.lowercased().contains(q)
                    || "#\(item.id)".contains(q)
            }
            if filtered.isEmpty {
                result.entries.append(ConsoleEntry(kind: .warning, text: "背包中未找到匹配项。"))
            } else {
                let shown = filtered.prefix(25)
                result.entries.append(ConsoleEntry(kind: .info, text: "当前背包匹配 \(filtered.count) 项（显示前 \(shown.count) 项）："))
                for item in shown {
                    let qtyStr = item.quantity.map { "×\($0)" } ?? "×1"
                    let tierStr = item.tierBadgeText.map { " [\($0)]" } ?? ""
                    result.entries.append(ConsoleEntry(
                        kind: .info,
                        text: "  #\(item.id) \(item.displayName(for: language)) \(qtyStr)\(tierStr) — \(item.tweakIDDisplay)",
                        insertableCommand: "rm #\(item.id)"
                    ))
                }
            }

        case .scanIssues:
            let issues = session.scanInventoryIssues(language: language)
            if issues.isEmpty {
                result.entries.append(ConsoleEntry(kind: .success, text: "✓ 背包扫描完成，未发现模型缺失或词条冲突的异常物品。"))
            } else {
                let repairable = issues.filter(\.isRepairable).count
                result.entries.append(ConsoleEntry(
                    kind: .warning,
                    text: "发现 \(issues.count) 项异常物品（可自动修复 \(repairable) 项，建议删除 \(issues.count - repairable) 项）：",
                    insertableCommand: repairable > 0 ? "repair" : nil
                ))
                for diag in issues.prefix(15) {
                    let tag = diag.isRepairable ? "[可修复]" : "[建议删除]"
                    result.entries.append(ConsoleEntry(
                        kind: .warning,
                        text: "  #\(diag.item.id) \(diag.item.displayName(for: language)) \(tag) — \(diag.reasons.joined(separator: "; "))",
                        insertableCommand: diag.isRepairable ? "repair" : "rm #\(diag.item.id)"
                    ))
                }
            }

        case .repairIssues:
            do {
                let res = try session.batchRepairAllIssues()
                if res.repairedCount == 0 && res.unrepairableCount == 0 {
                    result.entries.append(ConsoleEntry(kind: .info, text: "当前背包没有需要修复的异常物品。"))
                } else {
                    if res.repairedCount > 0 {
                        result.didMutate = true
                        result.mutatedCount += res.repairedCount
                    }
                    var msg = "✓ 已批量修复 \(res.repairedCount) 项异常物品。"
                    if res.unrepairableCount > 0 {
                        msg += " 另有 \(res.unrepairableCount) 项无模型 NPC/基础物品不可修复（可输入 scan 查看并用 rm 删除）。"
                    }
                    result.entries.append(ConsoleEntry(kind: res.repairedCount > 0 ? .success : .warning, text: msg))
                }
            } catch {
                result.errorCount += 1
                result.entries.append(ConsoleEntry(kind: .error, text: "✗ 批量修复失败：\(error.localizedDescription)"))
            }

        case .searchNodes(let query):
            let matches = session.searchNodesAndFields(query: query, language: language)
            let shown = matches.prefix(20)
            result.entries.append(ConsoleEntry(kind: .info, text: "节点与符号搜索「\(query)」：共 \(matches.count) 项（显示前 \(shown.count) 项）"))
            for m in shown {
                result.entries.append(ConsoleEntry(
                    kind: .info,
                    text: "  [\(m.matchSource.rawValue)] #\(m.nodeId) \(m.nodeName) — \(m.detail)"
                ))
            }

        case .save:
            result.action = .save

        case .saveAs:
            result.action = .saveAs

        case .backup:
            result.action = .backup

        case .reload:
            result.action = .reload

        case .clear:
            result.action = .clear
        }
    }

    // MARK: - Specific Executors

    private static func executeAddItem(
        target: String,
        quantity: Int,
        tier: ConsoleTierSpec?,
        level: Int?,
        force: Bool,
        fromCET: Bool,
        session: SaveSession,
        language: AppLanguage,
        result: inout ConsoleBatchResult
    ) {
        let lowerTarget = target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Fast-path for currency: Items.money
        if lowerTarget == "items.money" || lowerTarget == "money" || lowerTarget == "eddies" {
            let before = Int(session.eddies)
            let after = min(999_999_999, max(0, before + quantity))
            session.eddies = UInt32(after)
            result.didMutate = true
            result.mutatedCount += 1
            result.entries.append(ConsoleEntry(
                kind: .success,
                text: "✓ 已增加欧元 +€$ \(quantity)（当前：€$ \(after)）"
            ))
            return
        }

        // Resolve catalog item
        var resolved: TweakDBCatalogItem? = TweakDBDictionary.lookup(tweakDBID: target)
        var isForcedSynthetic = false

        // For CLI `add <keyword>`, allow direct unique name lookup if not an explicit Items.xxx ID
        if resolved == nil && !fromCET && !target.contains(".") {
            let candidates = TweakDBDictionary.searchCatalog(query: target, limit: 5, usableOnly: true)
            if candidates.count == 1 {
                resolved = candidates[0]
            } else if candidates.count > 1 {
                result.errorCount += 1
                result.entries.append(ConsoleEntry(
                    kind: .warning,
                    text: "关键词「\(target)」匹配到多个物品，请点击下方精确 ID 执行："
                ))
                for c in candidates {
                    result.entries.append(ConsoleEntry(
                        kind: .info,
                        text: "  • \(c.info.localizedName(for: language)) — \(c.info.tweakDBID)",
                        insertableCommand: "add \(c.info.tweakDBID) \(quantity)"
                    ))
                }
                return
            }
        }

        if resolved == nil {
            if force {
                resolved = TweakDBDictionary.makeSyntheticCatalogItem(tweakDBID: target)
                isForcedSynthetic = true
            } else {
                result.errorCount += 1
                let suggestions = TweakDBDictionary.suggestSimilar(to: target, limit: 5)
                result.entries.append(ConsoleEntry(
                    kind: .error,
                    text: "✗ 未在内置 2.5 物品库中找到 ID：\(target)（已安全拦截，如需强制按原始哈希写入请追加 --force）"
                ))
                if !suggestions.isEmpty {
                    result.entries.append(ConsoleEntry(kind: .info, text: "相近候选 ID（点击即可填入）："))
                    for s in suggestions {
                        let cmd = fromCET
                            ? "Game.AddToInventory(\"\(s.info.tweakDBID)\", \(quantity))"
                            : "add \(s.info.tweakDBID) \(quantity)"
                        result.entries.append(ConsoleEntry(
                            kind: .info,
                            text: "  → \(s.info.localizedName(for: language)) — \(s.info.tweakDBID)",
                            insertableCommand: cmd
                        ))
                    }
                }
                return
            }
        }

        guard let catalogItem = resolved else { return }

        let effectiveLevel = max(1, min(60, level ?? Int(session.playerState.level)))
        let effectiveQuality: ItemQualityTier
        let effectivePlus: Int

        if let tier {
            effectiveQuality = tier.quality
            effectivePlus = tier.plusLevel
        } else if catalogItem.info.supportsCustomStats {
            // Smart default for weapons & clothing: Tier 5++
            effectiveQuality = .legendary
            effectivePlus = 2
        } else {
            effectiveQuality = .legendary
            effectivePlus = catalogItem.info.defaultIsItemPlus
        }

        do {
            let newNodeId = try session.addItem(
                catalogItem: catalogItem,
                quantity: UInt32(max(1, min(quantity, 999_999_999))),
                level: effectiveLevel,
                qualityTier: effectiveQuality,
                plusLevel: effectivePlus
            )
            result.didMutate = true
            result.mutatedCount += 1

            let name = catalogItem.info.localizedName(for: language)
            let tierDesc: String
            if catalogItem.info.supportsCustomStats {
                let plus = effectivePlus >= 2 ? "++" : (effectivePlus == 1 ? "+" : "")
                tierDesc = " · \(effectiveQuality.chineseName)\(plus) Lv.\(effectiveLevel)"
            } else if let native = catalogItem.info.nativeTierBadge {
                tierDesc = " · \(native)"
            } else {
                tierDesc = ""
            }

            if isForcedSynthetic {
                result.entries.append(ConsoleEntry(
                    kind: .warning,
                    text: "⚠ [--force] 已强制写入未知 ID：\(catalogItem.info.tweakDBID) ×\(quantity) (节点 #\(newNodeId))，缺少 2.5 插槽元数据，如遇无模型请删去或执行 repair。"
                ))
            } else {
                result.entries.append(ConsoleEntry(
                    kind: .success,
                    text: "✓ 已添加：\(name) ×\(quantity)\(tierDesc) [\(catalogItem.info.tweakDBID)] (#\(newNodeId))"
                ))
            }
        } catch {
            result.errorCount += 1
            result.entries.append(ConsoleEntry(
                kind: .error,
                text: "✗ 添加 \(catalogItem.info.tweakDBID) 失败：\(error.localizedDescription)"
            ))
        }
    }

    private static func executeRemoveItem(
        target: String,
        quantity: Int?,
        session: SaveSession,
        language: AppLanguage,
        result: inout ConsoleBatchResult
    ) {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        let numericIDString = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed

        let matchedItem: InventoryItemModel?
        if let nodeId = Int(numericIDString) {
            matchedItem = session.items.first(where: { $0.id == nodeId })
        } else {
            let lower = trimmed.lowercased()
            matchedItem = session.items.first(where: { $0.tweakIDDisplay.lowercased() == lower })
                ?? session.items.first(where: { $0.tweakIDDisplay.lowercased().contains(lower) })
        }

        guard let item = matchedItem else {
            result.errorCount += 1
            result.entries.append(ConsoleEntry(kind: .error, text: "✗ 背包中未找到目标物品：\(target)"))
            return
        }

        if item.isMoney {
            if let q = quantity {
                let next = max(0, Int(session.eddies) - max(0, q))
                session.eddies = UInt32(next)
                result.didMutate = true
                result.mutatedCount += 1
                result.entries.append(ConsoleEntry(kind: .success, text: "✓ 已扣除欧元 €$ \(q)（当前：€$ \(next)）"))
            } else {
                result.errorCount += 1
                result.entries.append(ConsoleEntry(kind: .error, text: "✗ 无法删除货币节点，请用 set eddies <数值> 修改欧元。"))
            }
            return
        }

        do {
            if let q = quantity, item.hasQuantity, let currentQty = item.quantity, currentQty > UInt32(max(0, q)) {
                let remaining = currentQty - UInt32(max(0, q))
                try session.updateItem(
                    nodeId: item.id,
                    quantity: remaining,
                    level: nil,
                    qualityTier: nil,
                    plusLevel: item.isItemPlus,
                    isQuestItem: item.isQuestItem,
                    isNotUnequippable: item.isNotUnequippable
                )
                result.didMutate = true
                result.mutatedCount += 1
                result.entries.append(ConsoleEntry(
                    kind: .success,
                    text: "✓ 已减少 \(item.displayName(for: language)) 数量 -\(q)（剩余：\(remaining)）"
                ))
            } else {
                let name = item.displayName(for: language)
                try session.deleteItem(nodeId: item.id)
                result.didMutate = true
                result.mutatedCount += 1
                result.entries.append(ConsoleEntry(
                    kind: .success,
                    text: "✓ 已从背包移除：\(name) (#\(item.id))"
                ))
            }
        } catch {
            result.errorCount += 1
            result.entries.append(ConsoleEntry(kind: .error, text: "✗ 移除失败：\(error.localizedDescription)"))
        }
    }

    private static func executeSetStat(
        field: String,
        mutation: ConsoleValueMutation,
        session: SaveSession,
        result: inout ConsoleBatchResult
    ) {
        func apply(_ current: Int, min minV: Int, max maxV: Int) -> Int {
            let raw: Int
            switch mutation {
            case .absolute(let v): raw = v
            case .delta(let d): raw = current + d
            }
            return Swift.max(minV, Swift.min(maxV, raw))
        }

        let key = field.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        switch key {
        case "level", "lvl":
            let next = apply(Int(session.playerState.level), min: 1, max: 60)
            session.playerState.level = Int32(next)
            result.didMutate = true
            result.mutatedCount += 1
            result.entries.append(ConsoleEntry(kind: .success, text: "✓ 角色等级已设为 Lv.\(next)"))

        case "cred", "streetcred", "sc":
            let next = apply(Int(session.playerState.streetCred), min: 1, max: 50)
            session.playerState.streetCred = Int32(next)
            result.didMutate = true
            result.mutatedCount += 1
            result.entries.append(ConsoleEntry(kind: .success, text: "✓ 街头声望已设为 \(next)"))

        case "eddies", "money", "eurodollars":
            let next = apply(Int(session.eddies), min: 0, max: 999_999_999)
            session.eddies = UInt32(next)
            result.didMutate = true
            result.mutatedCount += 1
            result.entries.append(ConsoleEntry(kind: .success, text: "✓ 欧元已设为 €$ \(next)"))

        case "attr", "attribute", "attributepoint", "attributepoints":
            let next = apply(Int(session.playerState.devPoint(type: "Attribute")), min: 0, max: 999)
            session.playerState.setDevPoint(type: "Attribute", unspent: Int32(next))
            result.didMutate = true
            result.mutatedCount += 1
            result.entries.append(ConsoleEntry(kind: .success, text: "✓ 可用属性点已设为 \(next)"))

        case "perk", "perks", "primary", "perkpoint", "perkpoints":
            let next = apply(Int(session.playerState.devPoint(type: "Primary")), min: 0, max: 999)
            session.playerState.setDevPoint(type: "Primary", unspent: Int32(next))
            result.didMutate = true
            result.mutatedCount += 1
            result.entries.append(ConsoleEntry(kind: .success, text: "✓ 可用专长点已设为 \(next)"))

        case "relic", "espionage", "relicpoint", "relicpoints":
            let next = apply(Int(session.playerState.devPoint(type: "Espionage")), min: 0, max: 999)
            session.playerState.setDevPoint(type: "Espionage", unspent: Int32(next))
            result.didMutate = true
            result.mutatedCount += 1
            result.entries.append(ConsoleEntry(kind: .success, text: "✓ Relic 专长点已设为 \(next)"))

        case "body", "strength", "str":
            setBaseAttribute("Strength", label: "肉体 (Strength)", mutation: mutation, session: session, result: &result)
        case "reflex", "reflexes", "ref":
            setBaseAttribute("Reflexes", label: "反应 (Reflexes)", mutation: mutation, session: session, result: &result)
        case "tech", "technicalability", "technical":
            setBaseAttribute("TechnicalAbility", label: "技术能力 (TechnicalAbility)", mutation: mutation, session: session, result: &result)
        case "int", "intelligence":
            setBaseAttribute("Intelligence", label: "智力 (Intelligence)", mutation: mutation, session: session, result: &result)
        case "cool":
            setBaseAttribute("Cool", label: "镇定 (Cool)", mutation: mutation, session: session, result: &result)

        default:
            // Try matching a proficiency by name (e.g. StrengthSkill, ReflexesSkill, etc.)
            if let idx = session.playerState.proficiencies.firstIndex(where: { $0.typeName.lowercased() == key }) {
                let next = apply(Int(session.playerState.proficiencies[idx].currentLevel), min: 1, max: 60)
                session.playerState.proficiencies[idx].currentLevel = Int32(next)
                result.didMutate = true
                result.mutatedCount += 1
                result.entries.append(ConsoleEntry(
                    kind: .success,
                    text: "✓ 专精 \(session.playerState.proficiencies[idx].chineseLabel) 已设为 Lv.\(next)"
                ))
            } else {
                result.errorCount += 1
                result.entries.append(ConsoleEntry(
                    kind: .error,
                    text: "✗ 未知字段：\(field)（支持 level / cred / eddies / attr / perk / relic / body / reflex / tech / int / cool）"
                ))
            }
        }
    }

    private static func setBaseAttribute(
        _ typeName: String,
        label: String,
        mutation: ConsoleValueMutation,
        session: SaveSession,
        result: inout ConsoleBatchResult
    ) {
        if let idx = session.playerState.attributes.firstIndex(where: { $0.typeName == typeName }) {
            let current = Int(session.playerState.attributes[idx].value)
            let raw: Int
            switch mutation {
            case .absolute(let v): raw = v
            case .delta(let d): raw = current + d
            }
            let clamped = max(3, min(20, raw))
            session.playerState.attributes[idx].value = Int32(clamped)
            result.didMutate = true
            result.didMutateBaseAttributes = true
            result.mutatedCount += 1
            result.entries.append(ConsoleEntry(kind: .success, text: "✓ 基础属性 \(label) 已设为 \(clamped)"))
        } else {
            result.errorCount += 1
            result.entries.append(ConsoleEntry(kind: .error, text: "✗ 当前存档中未找到属性节点：\(typeName)"))
        }
    }

    private static func executeGiveStat(
        field: String,
        delta: Int,
        session: SaveSession,
        result: inout ConsoleBatchResult
    ) {
        executeSetStat(field: field, mutation: .delta(delta), session: session, result: &result)
    }

    private static func executeBoostStat(
        statAlias: String,
        value: Float?,
        session: SaveSession,
        language: AppLanguage,
        result: inout ConsoleBatchResult
    ) {
        if statAlias == "list" {
            let map = PlayerTrainerService.readAllBonuses(from: session)
            let lines = PlayerTrainerService.descriptors.map { desc -> String in
                let v = map[desc.statName] ?? 0
                let formatted = v.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(v))" : String(format: "%.1f", v)
                return "  • \(desc.localizedName(for: language)) (\(desc.statName)): +\(formatted)\(desc.unit)"
            }
            result.entries.append(ConsoleEntry(kind: .info, text: "当前主角 V 永久属性增益（StatsSystem EntityID=1）：\n" + lines.joined(separator: "\n")))
            return
        }
        if statAlias == "reset" {
            if PlayerTrainerService.resetAllBonuses(on: session) {
                result.didMutate = true
                result.mutatedCount += 1
                result.entries.append(ConsoleEntry(kind: .success, text: "✓ 已重置全部永久强化属性（保留原有义体容量芯片）。"))
            } else {
                result.errorCount += 1
                result.entries.append(ConsoleEntry(kind: .error, text: "✗ 当前存档不支持 StatsSystem 永久属性写入。"))
            }
            return
        }
        if statAlias == "zerocw" {
            let enabled = (value ?? 1) > 0.5
            if PlayerTrainerService.setZeroCyberwareCost(enabled, on: session) {
                result.didMutate = true
                result.mutatedCount += 1
                result.entries.append(ConsoleEntry(
                    kind: .success,
                    text: enabled
                        ? "✓ 已开启「义体零占用」(HumanityAllocated × 0)，所有已装义体不再消耗容量，可无视 500 硬上限！"
                        : "✓ 已关闭「义体零占用」，恢复原版义体容量占用计算。"
                ))
            } else {
                result.errorCount += 1
                result.entries.append(ConsoleEntry(kind: .error, text: "✗ 当前存档未找到 StatsSystem 节点。"))
            }
            return
        }
        guard let statName = PlayerTrainerService.resolveStatName(alias: statAlias), let value else {
            result.errorCount += 1
            result.entries.append(ConsoleEntry(kind: .error, text: "✗ 未知强化属性：\(statAlias)（支持 ram / ramregen / hp / hpregen / armor / humanity / carry / crit / critdmg / stamina / speed / qhcd）"))
            return
        }
        if PlayerTrainerService.setBonus(statName: statName, value: value, on: session) {
            let label = PlayerTrainerService.descriptors.first(where: { $0.statName == statName })?.localizedName(for: language) ?? statName
            let formatted = value.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(value))" : String(format: "%.1f", value)
            result.didMutate = true
            result.mutatedCount += 1
            result.entries.append(ConsoleEntry(kind: .success, text: "✓ 已写入主角永久增益：\(label) (\(statName)) = +\(formatted)"))
        } else {
            result.errorCount += 1
            result.entries.append(ConsoleEntry(kind: .error, text: "✗ 当前存档未找到 StatsSystem 节点。"))
        }
    }

    private static func executeApplyPreset(
        presetID: String,
        session: SaveSession,
        language: AppLanguage,
        result: inout ConsoleBatchResult
    ) {
        guard let preset = PlayerTrainerService.presets.first(where: { $0.id == presetID }) else {
            result.errorCount += 1
            result.entries.append(ConsoleEntry(kind: .error, text: "✗ 未知预设：\(presetID)（支持 netrunner / god / oneshot / explorer）"))
            return
        }
        if PlayerTrainerService.applyPreset(preset, on: session) {
            result.didMutate = true
            result.mutatedCount += 1
            result.entries.append(ConsoleEntry(kind: .success, text: "✓ 已应用预设「\(preset.title(for: language))」：\(preset.subtitle(for: language))"))
        } else {
            result.errorCount += 1
            result.entries.append(ConsoleEntry(kind: .error, text: "✗ 当前存档未找到 StatsSystem 节点。"))
        }
    }

    private static func helpEntries(topic: String?) -> [ConsoleEntry] {
        let text = """
        ━━━ CET 原生兼容指令（支持直接批量粘贴） ━━━
          Game.AddToInventory("Items.Preset_Katana_Wakako", 1)   添加武器/义体/物品（默认当前等级 5++）
          Game.AddToInventory("Items.money", 1000000)            增加欧元
          Game.GiveDevPoints("Attribute"|"Primary"|"Espionage", 10)  增加属性点 / 专长点 / Relic点
          Game.SetLevel("Level"|"StreetCred", 60, 1)             设置角色等级 / 街头声望
          Game.SetAtt("Strength"|"Reflexes"|"TechnicalAbility"|"Intelligence"|"Cool", 20)  设置五维属性
          Game.RemoveItem("Items.xxx", 1)                        移除背包物品

        ━━━ 内置快捷 CLI 指令 ━━━
          add <ID|中文名> [数量] [--tier 1..5++] [--lvl 60] [--force]   添加物品
          set <level|cred|eddies|attr|perk|relic|body|reflex|tech|int|cool> <值|+增量>
          give <eddies|attr|perk|relic> <数量>                   增加金钱或点数
          boost <ram|hp|armor|humanity|carry|crit|critdmg|speed|list|reset> [值]  修改主角永久属性
          preset <netrunner|god|oneshot|explorer>                一键应用风灵月影式流派预设
          rm <nodeId|ID> [数量]                                  删除/减少背包物品
          search <关键词> [--limit 15]                           搜索 2.5 物品库（中/英/ID）
          inv [关键词]                                           列出/过滤当前背包物品
          scan / repair                                          扫描 / 一键修复异常物品
          nodes <关键词>                                         搜索 sav.dat 节点与符号
          status | save | saveas | backup | reload | clear       状态与存档管理
        """
        _ = topic
        return [ConsoleEntry(kind: .info, text: text)]
    }
}

// MARK: - Smart Autocomplete

public enum ConsoleAutocomplete {
    private static let rootTemplates: [(title: String, subtitle: String, completion: String)] = [
        ("Game.AddToInventory", "CET 添加物品或欧元", "Game.AddToInventory(\"Items."),
        ("Game.GiveDevPoints", "CET 增加属性/专长/Relic点", "Game.GiveDevPoints(\"Attribute\", 10)"),
        ("Game.SetLevel", "CET 设置等级或街头声望", "Game.SetLevel(\"Level\", 60, 1)"),
        ("Game.SetAtt", "CET 设置五维基础属性", "Game.SetAtt(\"Strength\", 20)"),
        ("Game.RemoveItem", "CET 移除物品", "Game.RemoveItem(\"Items."),
        ("add", "添加物品 (支持中文名/ID/--tier/--lvl/--force)", "add "),
        ("set", "设置等级/声望/欧元/点数/五维", "set "),
        ("give", "增加欧元或点数", "give "),
        ("boost", "修改主角永久属性 (RAM/生命/护甲/义体容量/负重等)", "boost ram 100"),
        ("preset", "一键应用神装流派预设 (netrunner/god/oneshot/explorer)", "preset netrunner"),
        ("search", "搜索内置 2.5 TweakDB 物品库", "search "),
        ("inv", "查看/搜索当前背包物品", "inv "),
        ("rm", "移除背包物品 (#nodeId 或 ID)", "rm "),
        ("scan", "扫描背包异常物品", "scan"),
        ("repair", "一键修复背包异常物品", "repair"),
        ("status", "显示当前存档角色与背包概览", "status"),
        ("nodes", "搜索 sav.dat 节点与 REDPackage 符号", "nodes "),
        ("save", "自动备份并保存修改到磁盘", "save"),
        ("saveas", "另存为新手动存档槽", "saveas"),
        ("backup", "立即创建手动备份", "backup"),
        ("reload", "放弃未保存修改并重新加载", "reload"),
        ("clear", "清空控制台输出", "clear"),
        ("help", "查看全部 CET / CLI 命令说明", "help")
    ]

    private static let setFields: [(title: String, subtitle: String)] = [
        ("level", "角色等级 (1~60)"),
        ("cred", "街头声望 (1~50)"),
        ("eddies", "欧元 (Eddies)"),
        ("attr", "可用属性点"),
        ("perk", "可用专长点"),
        ("relic", "Relic 专长点"),
        ("body", "肉体 (Strength 3~20)"),
        ("reflex", "反应 (Reflexes 3~20)"),
        ("tech", "技术能力 (TechnicalAbility 3~20)"),
        ("int", "智力 (Intelligence 3~20)"),
        ("cool", "镇定 (Cool 3~20)")
    ]

    public static func suggestions(
        for input: String,
        language: AppLanguage = .zhHans,
        limit: Int = 8
    ) -> [ConsoleSuggestion] {
        // Don't pop autocomplete for multi-line pasted scripts
        if input.contains("\n") { return [] }
        let trimmed = input.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }

        let lower = trimmed.lowercased()

        // 1. Inside Game.AddToInventory("...
        if lower.hasPrefix("game.addtoinventory(") {
            if let qStart = trimmed.firstIndex(of: "\"") ?? trimmed.firstIndex(of: "'") {
                let quoteChar = trimmed[qStart]
                let afterQuote = trimmed[trimmed.index(after: qStart)...]
                if !afterQuote.contains(quoteChar) {
                    let query = String(afterQuote)
                    let matches = TweakDBDictionary.searchCatalog(query: query, limit: limit, usableOnly: false)
                    return matches.map { item in
                        ConsoleSuggestion(
                            id: "cet-\(item.id)",
                            title: item.info.tweakDBID,
                            subtitle: "\(item.info.localizedName(for: language)) · \(item.info.localizedCategory(for: language))",
                            completionText: "Game.AddToInventory(\"\(item.info.tweakDBID)\", 1)"
                        )
                    }
                }
            }
            return []
        }

        // 2. CLI `add <query>` or `search <query>`
        if lower.hasPrefix("add ") || lower.hasPrefix("search ") || lower.hasPrefix("find ") {
            let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            let verb = String(parts[0])
            let rest = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
            guard !rest.isEmpty, !rest.contains(" --") else { return [] }
            let matches = TweakDBDictionary.searchCatalog(query: rest, limit: limit, usableOnly: verb.lowercased() == "add")
            return matches.map { item in
                let suffix = verb.lowercased() == "add" ? " 1" : ""
                return ConsoleSuggestion(
                    id: "cli-\(verb)-\(item.id)",
                    title: item.info.tweakDBID,
                    subtitle: "\(item.info.localizedName(for: language)) · \(item.info.localizedCategory(for: language))",
                    completionText: "\(verb) \(item.info.tweakDBID)\(suffix)"
                )
            }
        }

        // 3. CLI `set <field>` or `give <field>`
        if lower.hasPrefix("set ") || lower.hasPrefix("give ") {
            let parts = trimmed.split(separator: " ", omittingEmptySubsequences: true)
            if parts.count <= 2 && !trimmed.hasSuffix(" ") || (parts.count == 1 && trimmed.hasSuffix(" ")) {
                let verb = String(parts[0])
                let fieldPrefix = parts.count >= 2 ? parts[1].lowercased() : ""
                let candidates = verb.lowercased() == "give"
                    ? setFields.filter { ["eddies", "attr", "perk", "relic"].contains($0.title) }
                    : setFields
                return candidates
                    .filter { fieldPrefix.isEmpty || $0.title.hasPrefix(fieldPrefix) }
                    .prefix(limit)
                    .map {
                        ConsoleSuggestion(
                            id: "field-\(verb)-\($0.title)",
                            title: "\(verb) \($0.title)",
                            subtitle: $0.subtitle,
                            completionText: "\(verb) \($0.title) "
                        )
                    }
            }
            return []
        }

        // 4. Root command completion
        if !trimmed.contains(" ") {
            return rootTemplates
                .filter { $0.title.lowercased().contains(lower) }
                .prefix(limit)
                .map {
                    ConsoleSuggestion(
                        id: "cmd-\($0.title)",
                        title: $0.title,
                        subtitle: $0.subtitle,
                        completionText: $0.completion
                    )
                }
        }

        return []
    }
}
