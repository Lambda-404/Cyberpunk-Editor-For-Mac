import XCTest
@testable import CyberSaveCore

final class ConsoleEngineTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CyberpunkEditorForMacConsoleTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot, FileManager.default.fileExists(atPath: tempRoot.path) {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    private func realSaveFolderIfAvailable() -> URL? {
        if let override = ProcessInfo.processInfo.environment["CPEM_TEST_SAVE_DIR"], !override.isEmpty {
            let url = URL(fileURLWithPath: override, isDirectory: true)
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("sav.dat").path) {
                return url
            }
        }
        let savesRoot = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CD Projekt Red/Cyberpunk 2077/Saves", isDirectory: true)
        let entries = (try? FileManager.default.contentsOfDirectory(at: savesRoot, includingPropertiesForKeys: nil)) ?? []
        return entries
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("sav.dat").path) }
    }

    // MARK: - Parser Tests

    func testSplitStatementsHandlesCommentsAndSemicolons() {
        let script = """
        -- Add some eddies and katana
        Game.AddToInventory("Items.money", 50000); Game.AddToInventory('Items.Preset_Katana_Wakako', 1)
        # Comment line
        // Another comment
        set level 60 -- inline lua comment
        """
        let stmts = ConsoleCommandParser.splitStatements(script)
        XCTAssertEqual(stmts.count, 3)
        XCTAssertEqual(stmts[0], "Game.AddToInventory(\"Items.money\", 50000)")
        XCTAssertEqual(stmts[1], "Game.AddToInventory('Items.Preset_Katana_Wakako', 1)")
        XCTAssertEqual(stmts[2], "set level 60")
    }

    func testParseCETCommands() throws {
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("Game.AddToInventory(\"Items.Preset_Katana_Wakako\", 2)"),
            .addItem(target: "Items.Preset_Katana_Wakako", quantity: 2, tier: nil, level: nil, force: false, fromCET: true)
        )
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("Game.AddToInventory('Items.Preset_Katana_Saburo')"),
            .addItem(target: "Items.Preset_Katana_Saburo", quantity: 1, tier: nil, level: nil, force: false, fromCET: true)
        )
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("Game.AddToInventory(\"Items.Unknown_Test\", 1) --force --tier 5+ --lvl 45"),
            .addItem(
                target: "Items.Unknown_Test",
                quantity: 1,
                tier: ConsoleTierSpec(quality: .legendary, plusLevel: 1),
                level: 45,
                force: true,
                fromCET: true
            )
        )
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("Game.GiveDevPoints(\"Attribute\", 15)"),
            .giveStat(field: "Attribute", delta: 15)
        )
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("Game.SetLevel(\"Level\", 60, 1)"),
            .setStat(field: "Level", mutation: .absolute(60))
        )
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("Game.SetAtt(\"Strength\", 20)"),
            .setStat(field: "Strength", mutation: .absolute(20))
        )
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("Game.RemoveItem(\"Items.Preset_Katana_Wakako\", 1)"),
            .removeItem(target: "Items.Preset_Katana_Wakako", quantity: 1)
        )
    }

    func testParseCLICommands() throws {
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("add Items.Preset_Katana_Wakako 1 --tier 5++ --lvl 60"),
            .addItem(
                target: "Items.Preset_Katana_Wakako",
                quantity: 1,
                tier: ConsoleTierSpec(quality: .legendary, plusLevel: 2),
                level: 60,
                force: false,
                fromCET: false
            )
        )
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("set level +5"),
            .setStat(field: "level", mutation: .delta(5))
        )
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("set eddies 1000000"),
            .setStat(field: "eddies", mutation: .absolute(1_000_000))
        )
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("give attr 10"),
            .giveStat(field: "attr", delta: 10)
        )
        XCTAssertEqual(
            try ConsoleCommandParser.parseStatement("search 白虎 --limit 5"),
            .searchCatalog(query: "白虎", limit: 5)
        )
        XCTAssertEqual(try ConsoleCommandParser.parseStatement("repair"), .repairIssues)
        XCTAssertEqual(try ConsoleCommandParser.parseStatement("save"), .save)
    }

    // MARK: - Autocomplete & Dictionary Tests

    func testTweakDBLookupAndAutocomplete() {
        let byakko = TweakDBDictionary.lookup(tweakDBID: "items.preset_katana_wakako")
        XCTAssertNotNil(byakko)
        XCTAssertEqual(byakko?.info.tweakDBID, "Items.Preset_Katana_Wakako")

        let cetSuggestions = ConsoleAutocomplete.suggestions(for: "Game.AddToInventory(\"Items.Preset_Katana_W")
        XCTAssertTrue(cetSuggestions.contains(where: { $0.title == "Items.Preset_Katana_Wakako" }))

        let rootSuggestions = ConsoleAutocomplete.suggestions(for: "Game.Add")
        XCTAssertEqual(rootSuggestions.first?.title, "Game.AddToInventory")

        let setSuggestions = ConsoleAutocomplete.suggestions(for: "set le")
        XCTAssertTrue(setSuggestions.contains(where: { $0.title == "set level" }))

        // Multi-line input should not pop autocomplete
        XCTAssertTrue(ConsoleAutocomplete.suggestions(for: "add a\nadd b").isEmpty)
    }

    // MARK: - End-to-End Session Execution Tests

    func testBatchCETExecutionUnknownBlockAndRoundTrip() throws {
        guard let sourceFolder = realSaveFolderIfAvailable() else {
            throw XCTSkip("No local Cyberpunk 2077 save found for integration test")
        }

        let savesDir = tempRoot.appendingPathComponent("Saves", isDirectory: true)
        let backupsDir = tempRoot.appendingPathComponent("Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: savesDir, withIntermediateDirectories: true)

        let slotName = sourceFolder.lastPathComponent
        let copyFolder = savesDir.appendingPathComponent(slotName, isDirectory: true)
        try FileManager.default.copyItem(at: sourceFolder, to: copyFolder)

        let summary = SaveMetadataDocument.scanSaves(in: savesDir)[0]
        let backupManager = BackupManager(rootDirectory: backupsDir)
        let session = try SaveSession(summary: summary, backupManager: backupManager)

        let initialEddies = session.eddies
        let initialAttr = session.playerState.devPoint(type: "Attribute")
        let initialItemCount = session.items.count

        // Execute multi-line batch including one typo (should skip typo with suggestions, apply valid ones)
        let batch = """
        -- Batch CET script
        Game.AddToInventory("Items.money", 12345)
        Game.AddToInventory("Items.Preset_Katana_Wakako", 1)
        Game.AddToInventory("Items.Preset_Katana_Wakako_TYPO", 1)
        Game.GiveDevPoints("Attribute", 7)
        Game.SetLevel("Level", 58, 1)
        Game.SetAtt("Strength", 19)
        """

        let result = ConsoleEngine.executeBatch(batch, on: session, language: .zhHans)
        XCTAssertTrue(result.didMutate)
        XCTAssertTrue(result.didMutateBaseAttributes)
        XCTAssertEqual(result.mutatedCount, 5)
        XCTAssertEqual(result.errorCount, 1)

        // Verify unknown ID returned suggestions
        XCTAssertTrue(result.entries.contains(where: { $0.insertableCommand?.contains("Items.Preset_Katana_Wakako") == true }))

        // Verify session mutated properly
        XCTAssertEqual(session.eddies, initialEddies + 12345)
        XCTAssertEqual(session.playerState.devPoint(type: "Attribute"), initialAttr + 7)
        XCTAssertEqual(session.playerState.level, 58)
        XCTAssertEqual(session.playerState.attributes.first(where: { $0.typeName == "Strength" })?.value, 19)
        XCTAssertGreaterThan(session.items.count, initialItemCount)

        // Persist once with backup and reload to verify round-trip integrity
        _ = try session.saveInPlace(backupManager: backupManager)
        XCTAssertEqual(backupManager.listBackups(for: slotName).count, 1)

        let reloadedSummary = SaveMetadataDocument.scanSaves(in: savesDir)[0]
        let reloaded = try SaveSession(summary: reloadedSummary, backupManager: backupManager)
        XCTAssertEqual(reloaded.eddies, initialEddies + 12345)
        XCTAssertEqual(reloaded.playerState.level, 58)
        XCTAssertEqual(reloaded.playerState.devPoint(type: "Attribute"), initialAttr + 7)

        // Verify --force allows inserting an unknown ID with a warning
        let forceResult = ConsoleEngine.executeBatch(
            "Game.AddToInventory(\"Items.Custom_Modded_Test_Item_999\", 1) --force",
            on: reloaded,
            language: .zhHans
        )
        XCTAssertTrue(forceResult.didMutate)
        XCTAssertEqual(forceResult.errorCount, 0)
        XCTAssertTrue(forceResult.entries.contains(where: { $0.kind == .warning && $0.text.contains("--force") }))
    }

    func testPlayerTrainerBoostPresetAndRoundTrip() throws {
        guard let sourceFolder = realSaveFolderIfAvailable() else {
            throw XCTSkip("No local save")
        }
        let savesDir = tempRoot.appendingPathComponent("Saves", isDirectory: true)
        let backupsDir = tempRoot.appendingPathComponent("Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: savesDir, withIntermediateDirectories: true)

        let copyFolder = savesDir.appendingPathComponent(sourceFolder.lastPathComponent, isDirectory: true)
        try FileManager.default.copyItem(at: sourceFolder, to: copyFolder)

        let summary = SaveMetadataDocument.scanSaves(in: savesDir)[0]
        let backupManager = BackupManager(rootDirectory: backupsDir)
        let session = try SaveSession(summary: summary, backupManager: backupManager)

        let originalHumanity = session.statsManager?.readPlayerAdditiveBonus(statName: "Humanity") ?? 0

        // Start from a clean trainer baseline in case the local save already has boosts applied
        _ = ConsoleEngine.executeBatch("boost reset", on: session, language: .zhHans)

        // Execute console boost & preset commands
        let batch = """
        boost ram 120
        boost zerocw on
        preset god
        """
        let res = ConsoleEngine.executeBatch(batch, on: session, language: .zhHans)
        XCTAssertTrue(res.didMutate)
        XCTAssertEqual(res.errorCount, 0)

        // Save in-place and reload from disk
        _ = try session.saveInPlace(backupManager: backupManager)
        let reloadedSummary = SaveMetadataDocument.scanSaves(in: savesDir)[0]
        let reloaded = try SaveSession(summary: reloadedSummary, backupManager: backupManager)

        let bonuses = PlayerTrainerService.readAllBonuses(from: reloaded)
        XCTAssertEqual(bonuses["Memory"] ?? 0, 120, accuracy: 0.01)
        XCTAssertEqual(bonuses["Health"] ?? 0, 9999, accuracy: 0.01)
        XCTAssertEqual(bonuses["Armor"] ?? 0, 5000, accuracy: 0.01)
        XCTAssertEqual(bonuses["HealthInCombatRegenRate"] ?? 0, 500, accuracy: 0.01)
        XCTAssertEqual(bonuses["Humanity"] ?? 0, originalHumanity, accuracy: 0.01)
        XCTAssertTrue(PlayerTrainerService.isZeroCyberwareCostEnabled(in: reloaded))

        // Reset should clear boosts & zeroCW while preserving legit Humanity shards
        let resetRes = ConsoleEngine.executeBatch("boost reset", on: reloaded, language: .zhHans)
        XCTAssertTrue(resetRes.didMutate)
        let afterReset = PlayerTrainerService.readAllBonuses(from: reloaded)
        XCTAssertEqual(afterReset["Memory"] ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(afterReset["Health"] ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(afterReset["Humanity"] ?? 0, originalHumanity, accuracy: 0.01)
        XCTAssertFalse(PlayerTrainerService.isZeroCyberwareCostEnabled(in: reloaded))
    }
}
