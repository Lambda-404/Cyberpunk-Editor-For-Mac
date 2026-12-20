import Foundation
import AppKit
import Observation
import CyberSaveCore

enum EditorTab: String, CaseIterable, Identifiable {
    case character = "角色与点数"
    case inventory = "金钱与背包"
    case trainer = "超级强化"
    case inspector = "节点与字段搜索"
    case backups = "备份与恢复"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .character: return "person.crop.rectangle.stack"
        case .inventory: return "bag.fill"
        case .trainer: return "bolt.shield.fill"
        case .inspector: return "cpu"
        case .backups: return "clock.arrow.circlepath"
        }
    }

    func title(for language: AppLanguage) -> String {
        if language.effectiveLanguage == .english {
            switch self {
            case .character: return "Character & Points"
            case .inventory: return "Money & Inventory"
            case .trainer: return "Super Trainer"
            case .inspector: return "Node & Field Search"
            case .backups: return "Backups & Rollback"
            }
        }
        return rawValue
    }
}

@MainActor
@Observable
final class AppState {
    private static let languageDefaultsKey = "cyberpunkeditor.appLanguage"
    private static let consoleAutoSaveDefaultsKey = "cyberpunkeditor.consoleAutoSave"

    var appLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(appLanguage.rawValue, forKey: Self.languageDefaultsKey)
            refreshInventoryDiagnostics()
        }
    }

    var savesRootURL: URL
    var allSaves: [SaveSummary] = []
    var selectedSaveID: String?
    var categoryFilter: SaveCategory = .all
    var saveSearchText: String = ""
    var activeTab: EditorTab = .character

    // Active loaded save session
    var session: SaveSession?
    var backups: [SaveBackupRecord] = []
    var isLoading = false
    var isSaving = false
    var hasUnsavedEdits = false

    // Editable mirrored state for reactive SwiftUI controls
    var attributePoints: Int = 0
    var perkPoints: Int = 0
    var relicPoints: Int = 0
    var level: Int = 1
    var levelExp: Int = 0
    var streetCred: Int = 1
    var streetCredExp: Int = 0
    var eddies: Int = 0
    var unlockBaseAttributes: Bool = false
    var baseAttributes: [BaseAttributeModel] = []
    var proficiencies: [ProficiencyModel] = []
    var inventoryItems: [InventoryItemModel] = []
    var inventoryIssues: [BrokenItemDiagnostic] = []
    var playerStatBonuses: [String: Float] = [:]
    var zeroCyberwareCost: Bool = false

    // Toast / Alert feedback
    var statusBanner: (message: String, isError: Bool)?
    var errorMessage: String?

    // Console Drawer State
    var isConsoleOpen: Bool = false
    var consoleHeight: CGFloat = 270
    var consoleAutoSave: Bool {
        didSet {
            UserDefaults.standard.set(consoleAutoSave, forKey: Self.consoleAutoSaveDefaultsKey)
        }
    }
    var consoleLogs: [ConsoleEntry] = [
        ConsoleEntry(
            kind: .info,
            text: "CYBERCONSOLE 已就绪 · 支持直接粘贴多行 CET 命令（如 Game.AddToInventory(\"Items.Preset_Katana_Wakako\", 1)）或内置 CLI（输入 help 查看全部指令）。"
        )
    ]
    var consoleHistory: [String] = []
    var consoleInputDraft: String = ""

    private let backupManager = BackupManager()

    init() {
        let savedLang = UserDefaults.standard.string(forKey: Self.languageDefaultsKey)
            .flatMap(AppLanguage.init(rawValue:)) ?? .zhHans
        self.appLanguage = savedLang
        if UserDefaults.standard.object(forKey: Self.consoleAutoSaveDefaultsKey) != nil {
            self.consoleAutoSave = UserDefaults.standard.bool(forKey: Self.consoleAutoSaveDefaultsKey)
        } else {
            self.consoleAutoSave = true
        }

        let defaultPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CD Projekt Red/Cyberpunk 2077/Saves", isDirectory: true)
        self.savesRootURL = defaultPath
        refreshSaves()
    }

    var filteredSaves: [SaveSummary] {
        allSaves.filter { save in
            let matchesCategory = (categoryFilter == .all) || (save.category == categoryFilter)
            let q = saveSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchesQuery = q.isEmpty
                || save.name.lowercased().contains(q)
                || save.chineseLifePath.lowercased().contains(q)
                || "\(save.level)".contains(q)
            return matchesCategory && matchesQuery
        }
    }

    var selectedSummary: SaveSummary? {
        allSaves.first { $0.id == selectedSaveID }
    }

    func refreshSaves(selectID: String? = nil) {
        allSaves = SaveMetadataDocument.scanSaves(in: savesRootURL)
        if let selectID, allSaves.contains(where: { $0.id == selectID }) {
            loadSave(id: selectID)
        } else if let current = selectedSaveID, allSaves.contains(where: { $0.id == current }) {
            loadSave(id: current)
        } else if let first = allSaves.first {
            loadSave(id: first.id)
        } else {
            session = nil
            backups = []
            selectedSaveID = nil
        }
    }

    func chooseSavesFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择存档目录"
        panel.message = "请选择 Cyberpunk 2077 的 Saves 文件夹"
        panel.directoryURL = savesRootURL

        if panel.runModal() == .OK, let url = panel.url {
            savesRootURL = url
            selectedSaveID = nil
            refreshSaves()
        }
    }

    func loadSave(id: String) {
        guard let summary = allSaves.first(where: { $0.id == id }) else { return }
        selectedSaveID = id
        isLoading = true
        errorMessage = nil
        unlockBaseAttributes = false

        do {
            let loaded = try SaveSession(summary: summary, backupManager: backupManager)
            self.session = loaded
            syncFieldsFromSession(loaded)
            self.backups = backupManager.listBackups(for: summary.folderURL.lastPathComponent)
            self.hasUnsavedEdits = false
        } catch {
            self.session = nil
            self.errorMessage = "加载存档失败：\(error.localizedDescription)"
        }
        isLoading = false
    }

    private func syncFieldsFromSession(_ s: SaveSession) {
        attributePoints = Int(s.playerState.devPoint(type: "Attribute"))
        perkPoints = Int(s.playerState.devPoint(type: "Primary"))
        relicPoints = Int(s.playerState.devPoint(type: "Espionage"))
        level = Int(s.playerState.level)
        levelExp = Int(s.playerState.levelExp)
        streetCred = Int(s.playerState.streetCred)
        streetCredExp = Int(s.playerState.streetCredExp)
        eddies = Int(s.eddies)
        baseAttributes = s.playerState.attributes
        proficiencies = s.playerState.proficiencies
        inventoryItems = s.items
        inventoryIssues = s.scanInventoryIssues(language: appLanguage)
        playerStatBonuses = PlayerTrainerService.readAllBonuses(from: s)
        zeroCyberwareCost = PlayerTrainerService.isZeroCyberwareCostEnabled(in: s)
    }

    func refreshInventoryDiagnostics() {
        inventoryIssues = session?.scanInventoryIssues(language: appLanguage) ?? []
    }

    private func pushFieldsToSession(_ s: SaveSession) {
        s.playerState.setDevPoint(type: "Attribute", unspent: Int32(max(0, attributePoints)))
        s.playerState.setDevPoint(type: "Primary", unspent: Int32(max(0, perkPoints)))
        s.playerState.setDevPoint(type: "Espionage", unspent: Int32(max(0, relicPoints)))
        s.playerState.level = Int32(max(1, level))
        s.playerState.levelExp = Int32(max(0, levelExp))
        s.playerState.streetCred = Int32(max(1, streetCred))
        s.playerState.streetCredExp = Int32(max(0, streetCredExp))
        if unlockBaseAttributes {
            s.playerState.attributes = baseAttributes
        }
        s.items = inventoryItems
        s.eddies = UInt32(max(0, min(eddies, 999_999_999)))
    }

    func markDirty() {
        hasUnsavedEdits = true
    }

    // MARK: - Super Trainer (Permanent Player Stats)

    func setPlayerStatBonus(statName: String, value: Float) {
        guard let session else { return }
        if PlayerTrainerService.setBonus(statName: statName, value: value, on: session) {
            playerStatBonuses = PlayerTrainerService.readAllBonuses(from: session)
            hasUnsavedEdits = true
        }
    }

    func setZeroCyberwareCost(_ enabled: Bool) {
        guard let session else { return }
        if PlayerTrainerService.setZeroCyberwareCost(enabled, on: session) {
            zeroCyberwareCost = PlayerTrainerService.isZeroCyberwareCostEnabled(in: session)
            hasUnsavedEdits = true
            showToast(enabled
                      ? "已开启「义体零占用（无视 500 上限）」，点击右上角保存即可生效"
                      : "已关闭「义体零占用」，点击右上角保存即可恢复原版占用", isError: false)
        }
    }

    func applyTrainerPreset(_ preset: PlayerTrainerPreset) {
        guard let session else { return }
        if PlayerTrainerService.applyPreset(preset, on: session) {
            playerStatBonuses = PlayerTrainerService.readAllBonuses(from: session)
            hasUnsavedEdits = true
            let title = preset.title(for: appLanguage)
            showToast(appLanguage.effectiveLanguage == .english
                      ? "Applied preset: \(title) (remember to save)"
                      : "已应用「\(title)」永久强化（点击右上角保存即可生效）", isError: false)
        }
    }

    func resetAllPlayerStatBonuses() {
        guard let session else { return }
        if PlayerTrainerService.resetAllBonuses(on: session) {
            playerStatBonuses = PlayerTrainerService.readAllBonuses(from: session)
            zeroCyberwareCost = PlayerTrainerService.isZeroCyberwareCostEnabled(in: session)
            hasUnsavedEdits = true
            showToast(appLanguage.effectiveLanguage == .english
                      ? "Reset trainer stat boosts (legit cyberware capacity preserved)"
                      : "已一键清零全部强化属性（已保留原有义体容量芯片）", isError: false)
        }
    }

    // MARK: - Item Add / Edit / Delete

    func addItem(
        catalogItem: TweakDBCatalogItem,
        quantity: Int,
        level: Int,
        qualityTier: ItemQualityTier,
        plusLevel: Int
    ) {
        guard let session else { return }
        do {
            pushFieldsToSession(session)
            try session.addItem(
                catalogItem: catalogItem,
                quantity: UInt32(max(1, min(quantity, 999_999_999))),
                level: level,
                qualityTier: qualityTier,
                plusLevel: plusLevel
            )
            inventoryItems = session.items
            eddies = Int(session.eddies)
            refreshInventoryDiagnostics()
            hasUnsavedEdits = true
            let name = catalogItem.info.localizedName(for: appLanguage)
            showToast(appLanguage.effectiveLanguage == .english ? "Added: \(name)" : "已添加到背包：\(name)", isError: false)
        } catch {
            showToast("添加物品失败：\(error.localizedDescription)", isError: true)
        }
    }

    func updateItem(
        nodeId: Int,
        quantity: UInt32?,
        level: Int?,
        qualityTier: ItemQualityTier?,
        plusLevel: Int,
        isQuestItem: Bool,
        isNotUnequippable: Bool
    ) {
        guard let session else { return }
        do {
            try session.updateItem(
                nodeId: nodeId,
                quantity: quantity,
                level: level,
                qualityTier: qualityTier,
                plusLevel: plusLevel,
                isQuestItem: isQuestItem,
                isNotUnequippable: isNotUnequippable
            )
            inventoryItems = session.items
            eddies = Int(session.eddies)
            refreshInventoryDiagnostics()
            hasUnsavedEdits = true
            showToast(appLanguage.effectiveLanguage == .english ? "Item updated (remember to save)" : "已更新物品属性（别忘了点击保存）", isError: false)
        } catch {
            showToast("修改物品失败：\(error.localizedDescription)", isError: true)
        }
    }

    func deleteItem(nodeId: Int) {
        guard let session else { return }
        do {
            pushFieldsToSession(session)
            try session.deleteItem(nodeId: nodeId)
            inventoryItems = session.items
            eddies = Int(session.eddies)
            refreshInventoryDiagnostics()
            hasUnsavedEdits = true
            showToast(appLanguage.effectiveLanguage == .english ? "Item removed" : "已从背包移除该物品", isError: false)
        } catch {
            showToast("删除物品失败：\(error.localizedDescription)", isError: true)
        }
    }

    func repairItem(nodeId: Int) {
        guard let session else { return }
        do {
            pushFieldsToSession(session)
            try session.repairItem(nodeId: nodeId)
            inventoryItems = session.items
            eddies = Int(session.eddies)
            refreshInventoryDiagnostics()
            hasUnsavedEdits = true
            showToast(appLanguage.effectiveLanguage == .english ? "Rebuilt item model & slots (remember to save)" : "已按 2.5 规范重建模型与插槽结构（请点击保存）", isError: false)
        } catch {
            showToast("修复物品失败：\(error.localizedDescription)", isError: true)
        }
    }

    func batchRepairAllIssues() {
        guard let session else { return }
        do {
            pushFieldsToSession(session)
            let result = try session.batchRepairAllIssues()
            inventoryItems = session.items
            eddies = Int(session.eddies)
            refreshInventoryDiagnostics()
            hasUnsavedEdits = true
            if result.unrepairableCount > 0 {
                showToast("已批量修复 \(result.repairedCount) 项物品；另有 \(result.unrepairableCount) 项无模型 NPC/基础物品建议删除（请点击保存）", isError: false)
            } else {
                showToast("已一键批量修复全部 \(result.repairedCount) 项异常物品（别忘了点击保存）", isError: false)
            }
        } catch {
            showToast("批量修复失败：\(error.localizedDescription)", isError: true)
        }
    }

    func deleteAllUnrepairableItems() {
        guard let session else { return }
        do {
            pushFieldsToSession(session)
            let targets = session.scanInventoryIssues(language: appLanguage)
                .filter { !$0.isRepairable }
                .sorted { $0.item.id > $1.item.id }
            for diag in targets {
                try session.deleteItem(nodeId: diag.item.id)
            }
            inventoryItems = session.items
            eddies = Int(session.eddies)
            refreshInventoryDiagnostics()
            hasUnsavedEdits = true
            showToast("已清理 \(targets.count) 项无模型基础/NPC物品（请点击保存）", isError: false)
        } catch {
            showToast("批量清理失败：\(error.localizedDescription)", isError: true)
        }
    }

    var activeWarnings: [String] {
        var list = [String]()
        if attributePoints > 200 { list.append("可用属性点超过 200（建议适度修改）。") }
        if perkPoints > 500 { list.append("可用专长点超过 500（建议适度修改）。") }
        if level > 60 { list.append("角色等级超过 60（往日之影常规上限为 60）。") }
        if streetCred > 50 { list.append("街头声望超过 50（常规上限为 50）。") }
        return list
    }

    func saveOverwriteWithBackup() {
        guard let session else { return }
        isSaving = true
        defer { isSaving = false }

        do {
            pushFieldsToSession(session)
            let record = try session.saveInPlace(backupManager: backupManager)
            hasUnsavedEdits = false
            backups = backupManager.listBackups(for: session.summary.folderURL.lastPathComponent)
            refreshSaves(selectID: session.summary.id)
            showToast("已自动备份 (\(record.timestampFolderName)) 并保存修改！", isError: false)
        } catch {
            showToast("保存失败：\(error.localizedDescription)", isError: true)
        }
    }

    func saveAsNewSlot() {
        guard let session else { return }
        isSaving = true
        defer { isSaving = false }

        do {
            pushFieldsToSession(session)
            let newFolder = try session.saveAsNewSlot()
            hasUnsavedEdits = false
            let newID = newFolder.lastPathComponent
            refreshSaves(selectID: newID)
            showToast("已另存为新存档槽：\(newID)（原存档未改动）", isError: false)
        } catch {
            showToast("另存为失败：\(error.localizedDescription)", isError: true)
        }
    }

    func createManualBackup() {
        guard let summary = selectedSummary else { return }
        do {
            let record = try backupManager.createBackup(of: summary.folderURL)
            backups = backupManager.listBackups(for: summary.folderURL.lastPathComponent)
            showToast("已创建手动备份：\(record.timestampFolderName)", isError: false)
        } catch {
            showToast("创建备份失败：\(error.localizedDescription)", isError: true)
        }
    }

    func rollback(to record: SaveBackupRecord) {
        guard let summary = selectedSummary else { return }
        do {
            try backupManager.restoreBackup(record, to: summary.folderURL)
            refreshSaves(selectID: summary.id)
            showToast("已回滚至备份：\(record.formattedDate)", isError: false)
        } catch {
            showToast("回滚失败：\(error.localizedDescription)", isError: true)
        }
    }

    func revealCurrentSaveInFinder() {
        guard let summary = selectedSummary else { return }
        NSWorkspace.shared.activateFileViewerSelecting([summary.folderURL])
    }

    func revealBackupInFinder(_ record: SaveBackupRecord) {
        NSWorkspace.shared.activateFileViewerSelecting([record.backupURL])
    }

    // MARK: - Console Execution

    func toggleConsole() {
        isConsoleOpen.toggle()
    }

    func clearConsoleLogs() {
        consoleLogs.removeAll()
    }

    func executeConsoleInput(_ rawInput: String) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if consoleHistory.last != trimmed {
            consoleHistory.append(trimmed)
            if consoleHistory.count > 100 {
                consoleHistory.removeFirst(consoleHistory.count - 100)
            }
        }

        let lineCount = ConsoleCommandParser.splitStatements(trimmed).count
        let echoText = lineCount > 1
            ? "› [批量脚本 · \(lineCount) 条指令]\n" + trimmed
            : "› \(trimmed)"
        consoleLogs.append(ConsoleEntry(kind: .command, text: echoText))

        // Allow `clear` and `help` even before a save is loaded
        if trimmed.lowercased() == "clear" || trimmed.lowercased() == "cls" {
            clearConsoleLogs()
            return
        }

        guard let session else {
            consoleLogs.append(ConsoleEntry(kind: .error, text: "✗ 当前未加载任何存档，请先在左侧选择一个赛博朋克 2077 存档。"))
            return
        }

        pushFieldsToSession(session)
        let batchResult = ConsoleEngine.executeBatch(trimmed, on: session, language: appLanguage)

        if batchResult.action == .clear {
            clearConsoleLogs()
            return
        }

        consoleLogs.append(contentsOf: batchResult.entries)

        if batchResult.didMutateBaseAttributes {
            unlockBaseAttributes = true
        }

        if batchResult.didMutate {
            syncFieldsFromSession(session)
            if consoleAutoSave {
                isSaving = true
                defer { isSaving = false }
                do {
                    let record = try session.saveInPlace(backupManager: backupManager)
                    hasUnsavedEdits = false
                    backups = backupManager.listBackups(for: session.summary.folderURL.lastPathComponent)
                    allSaves = SaveMetadataDocument.scanSaves(in: savesRootURL)
                    consoleLogs.append(ConsoleEntry(
                        kind: .success,
                        text: "💾 已自动备份 (\(record.timestampFolderName)) 并落盘保存至 \(session.summary.name)。"
                    ))
                } catch {
                    hasUnsavedEdits = true
                    consoleLogs.append(ConsoleEntry(
                        kind: .error,
                        text: "✗ 自动落盘失败（修改仍保留在内存中）：\(error.localizedDescription)"
                    ))
                }
            } else {
                hasUnsavedEdits = true
                consoleLogs.append(ConsoleEntry(
                    kind: .warning,
                    text: "● 自动落盘已关闭：修改已应用到内存，输入 save 或点击顶部「保存覆盖」写入磁盘。"
                ))
            }
        }

        switch batchResult.action {
        case .none, .clear:
            break
        case .save:
            saveOverwriteWithBackup()
            consoleLogs.append(ConsoleEntry(kind: .success, text: "💾 已执行手动备份并保存覆盖。"))
        case .saveAs:
            saveAsNewSlot()
            consoleLogs.append(ConsoleEntry(kind: .success, text: "💾 已另存为新的手动存档槽（原存档未改动）。"))
        case .backup:
            createManualBackup()
            consoleLogs.append(ConsoleEntry(kind: .success, text: "🗂 已创建当前存档的手动备份快照。"))
        case .reload:
            if let id = selectedSaveID {
                loadSave(id: id)
                consoleLogs.append(ConsoleEntry(kind: .info, text: "↺ 已重新从磁盘加载当前存档（放弃所有未保存修改）。"))
            }
        }

        // Cap log buffer to keep UI snappy
        if consoleLogs.count > 400 {
            consoleLogs.removeFirst(consoleLogs.count - 400)
        }
    }

    func showToast(_ message: String, isError: Bool) {
        statusBanner = (message, isError)
        Task {
            try? await Task.sleep(for: .seconds(4))
            if statusBanner?.message == message {
                statusBanner = nil
            }
        }
    }
}
