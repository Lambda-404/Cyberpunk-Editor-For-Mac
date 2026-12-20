import XCTest
@testable import CyberSaveCore

final class SaveRoundTripTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CyberpunkEditorForMacTests-\(UUID().uuidString)", isDirectory: true)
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

    func testRealSaveContainerAndREDPackageRoundTrip() throws {
        guard let sourceFolder = realSaveFolderIfAvailable() else {
            throw XCTSkip("No local Cyberpunk 2077 save folder found (set CPEM_TEST_SAVE_DIR to run)")
        }

        let copyFolder = tempRoot.appendingPathComponent("ManualSave-1", isDirectory: true)
        try FileManager.default.copyItem(at: sourceFolder, to: copyFolder)

        let savURL = copyFolder.appendingPathComponent("sav.dat")
        let originalContainer = try SaveContainer.load(from: savURL)
        XCTAssertGreaterThan(originalContainer.saveVersion, 0)
        XCTAssertGreaterThanOrEqual(originalContainer.gameVersion, 2000)
        XCTAssertGreaterThan(originalContainer.nodes.count, 200)

        // Round-trip serialize without changes
        let serialized = originalContainer.serialize()
        let reparsed = try SaveContainer.parse(data: serialized)
        XCTAssertEqual(reparsed.nodes.count, originalContainer.nodes.count)
        XCTAssertEqual(reparsed.uncompressedStream, originalContainer.uncompressedStream)
        for (a, b) in zip(originalContainer.nodes, reparsed.nodes) {
            XCTAssertEqual(a.name, b.name)
            XCTAssertEqual(a.nextId, b.nextId)
            XCTAssertEqual(a.childId, b.childId)
            XCTAssertEqual(a.dataSize, b.dataSize)
            XCTAssertEqual(a.dataOffset, b.dataOffset)
        }
    }

    func testEditCharacterEddiesBackupAndSaveAsNewSlot() throws {
        guard let sourceFolder = realSaveFolderIfAvailable() else {
            throw XCTSkip("No local Cyberpunk 2077 save folder found (set CPEM_TEST_SAVE_DIR to run)")
        }

        let savesDir = tempRoot.appendingPathComponent("Saves", isDirectory: true)
        let backupsDir = tempRoot.appendingPathComponent("Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: savesDir, withIntermediateDirectories: true)

        let copyFolder = savesDir.appendingPathComponent("ManualSave-1", isDirectory: true)
        try FileManager.default.copyItem(at: sourceFolder, to: copyFolder)

        let summaries = SaveMetadataDocument.scanSaves(in: savesDir)
        XCTAssertEqual(summaries.count, 1)
        let summary = summaries[0]

        let backupManager = BackupManager(rootDirectory: backupsDir)
        let session = try SaveSession(summary: summary, backupManager: backupManager)

        // Capture initial values dynamically so tests work on any valid save
        let initialEddies = session.eddies
        let initialAttr = session.playerState.devPoint(type: "Attribute")
        let initialPrimary = session.playerState.devPoint(type: "Primary")
        let initialLevel = session.playerState.level
        let initialCred = session.playerState.streetCred

        // Edit Eddies, Attribute, Primary, Espionage, Level, StreetCred
        session.eddies = 888_888
        session.playerState.setDevPoint(type: "Attribute", unspent: initialAttr + 25)
        session.playerState.setDevPoint(type: "Primary", unspent: initialPrimary + 42)
        session.playerState.setDevPoint(type: "Espionage", unspent: 9)
        session.playerState.level = 15
        session.playerState.streetCred = 20

        // Also update one weapon/clothing item's quality if found
        if let qIdx = session.items.firstIndex(where: { $0.qualityTier != nil && ($0.knownInfo?.supportsCustomStats ?? false) }) {
            session.items[qIdx].qualityTier = .legendary
        }

        // Save in-place (creates backup)
        let backupRecord = try session.saveInPlace(backupManager: backupManager)
        XCTAssertEqual(backupManager.listBackups(for: "ManualSave-1").count, 1)

        // Re-load modified save from disk and verify edits persisted
        let reloadedSummary = SaveMetadataDocument.scanSaves(in: savesDir)[0]
        XCTAssertEqual(reloadedSummary.level, 15)
        XCTAssertEqual(reloadedSummary.streetCred, 20)

        let reloadedSession = try SaveSession(summary: reloadedSummary, backupManager: backupManager)
        XCTAssertEqual(reloadedSession.eddies, 888_888)
        XCTAssertEqual(reloadedSession.playerState.devPoint(type: "Attribute"), initialAttr + 25)
        XCTAssertEqual(reloadedSession.playerState.devPoint(type: "Primary"), initialPrimary + 42)
        XCTAssertEqual(reloadedSession.playerState.devPoint(type: "Espionage"), 9)
        XCTAssertEqual(reloadedSession.playerState.level, 15)
        XCTAssertEqual(reloadedSession.playerState.streetCred, 20)

        // Verify unrelated nodes (e.g. DynamicEntityIDSystem, TypeDatabase_v2) remain intact
        let origContainer = try SaveContainer.load(from: sourceFolder.appendingPathComponent("sav.dat"))
        XCTAssertEqual(
            try reloadedSession.container.nodeData(for: 2),
            try origContainer.nodeData(for: 2)
        )
        XCTAssertEqual(
            try reloadedSession.container.nodeData(for: 3),
            try origContainer.nodeData(for: 3)
        )

        // Test Save as New Slot
        let newSlotURL = try reloadedSession.saveAsNewSlot()
        XCTAssertEqual(newSlotURL.lastPathComponent, "ManualSave-2")
        XCTAssertTrue(FileManager.default.fileExists(atPath: newSlotURL.appendingPathComponent("sav.dat").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: newSlotURL.appendingPathComponent("screenshot.png").path))

        // Test Rollback of ManualSave-1
        try backupManager.restoreBackup(backupRecord, to: copyFolder)
        let rolledBackSummary = try XCTUnwrap(
            SaveMetadataDocument.scanSaves(in: savesDir).first { $0.folderURL.lastPathComponent == "ManualSave-1" }
        )
        let rolledBackSession = try SaveSession(summary: rolledBackSummary, backupManager: backupManager)
        XCTAssertEqual(rolledBackSession.eddies, initialEddies)
        XCTAssertEqual(rolledBackSession.playerState.level, initialLevel)
        XCTAssertEqual(rolledBackSession.playerState.streetCred, initialCred)
    }

    func testPatch25ItemDatabaseCoverage() throws {
        XCTAssertGreaterThan(TweakDBDictionary.databaseCount, 10_000)
        XCTAssertGreaterThan(TweakDBDictionary.allCatalogItems.count, 10_000)

        // Check bilingual official zh-cn + en-us names + real TweakDBID + player-usable filtering
        let baseNue = TweakDBDictionary.lookup(key: 60733678112)
        XCTAssertEqual(baseNue?.tweakDBID, "Items.Base_Nue")
        XCTAssertEqual(baseNue?.isPlayerUsable, false)
        XCTAssertEqual(baseNue?.chineseName, "鵺")
        XCTAssertEqual(baseNue?.englishName, "Nue")
        XCTAssertEqual(baseNue?.localizedName(for: .zhHans), "鵺")
        XCTAssertEqual(baseNue?.localizedName(for: .english), "Nue")
        XCTAssertEqual(baseNue?.localizedName(for: .bilingual), "鵺 · Nue")

        let presetUnityKey = TweakDBDictionary.makeKey(tweakDBID: "Items.Preset_Unity_Default")
        let presetUnity = TweakDBDictionary.lookup(key: presetUnityKey)
        XCTAssertEqual(presetUnity?.isPlayerUsable, true)
        XCTAssertEqual(presetUnity?.slotParts.count, 4)

        let apogeeKey = TweakDBDictionary.makeKey(tweakDBID: "Items.AdvancedSandevistanApogeePlusPlus")
        let apogee = TweakDBDictionary.lookup(key: apogeeKey)
        XCTAssertEqual(apogee?.isPlayerUsable, true)
        XCTAssertEqual(apogee?.nativeTierBadge, "Tier 5++")
        XCTAssertEqual(apogee?.supportsCustomStats, false)

        guard let sourceFolder = realSaveFolderIfAvailable() else {
            throw XCTSkip("No local Cyberpunk 2077 save folder found (set CPEM_TEST_SAVE_DIR to run)")
        }
        let copyFolder = tempRoot.appendingPathComponent("ManualSave-DB", isDirectory: true)
        try FileManager.default.copyItem(at: sourceFolder, to: copyFolder)

        let summary = SaveMetadataDocument.scanSaves(in: tempRoot)[0]
        let session = try SaveSession(summary: summary)
        XCTAssertFalse(session.items.isEmpty)

        let recognized = session.items.filter { $0.knownInfo != nil }.count
        let ratio = Double(recognized) / Double(session.items.count)
        XCTAssertGreaterThanOrEqual(ratio, 0.95, "Expected >=95% recognition, got \(recognized)/\(session.items.count)")
    }

    func testAddEditAndDeleteItemsRoundTrip() throws {
        guard let sourceFolder = realSaveFolderIfAvailable() else {
            throw XCTSkip("No local Cyberpunk 2077 save folder found (set CPEM_TEST_SAVE_DIR to run)")
        }
        let copyFolder = tempRoot.appendingPathComponent("ManualSave-AddEdit", isDirectory: true)
        try FileManager.default.copyItem(at: sourceFolder, to: copyFolder)

        let summary = SaveMetadataDocument.scanSaves(in: tempRoot)[0]
        let session = try SaveSession(summary: summary)
        let initialNodeCount = session.container.nodes.count
        let initialItemCount = session.items.count

        // 1. Add a stackable material item (Tier 5 Item Components)
        let matKey = TweakDBDictionary.makeKey(tweakDBID: "Items.LegendaryMaterial1")
        let matItem = try XCTUnwrap(TweakDBDictionary.allCatalogItems.first(where: { $0.info.rawKey == matKey }))
        try session.addItem(catalogItem: matItem, quantity: 500, mergeIfStackableExists: false)
        XCTAssertEqual(session.container.nodes.count, initialNodeCount + 1)
        XCTAssertEqual(session.items.count, initialItemCount + 1)

        // 2. Add an extended Weapon with SlotParts (Items.Preset_Unity_Default) at Level 50, Tier 5++
        let unityKey = TweakDBDictionary.makeKey(tweakDBID: "Items.Preset_Unity_Default")
        let unityItem = try XCTUnwrap(TweakDBDictionary.allCatalogItems.first(where: { $0.info.rawKey == unityKey }))
        let weaponNodeId = try session.addItem(
            catalogItem: unityItem,
            quantity: 1,
            level: 50,
            qualityTier: .legendary,
            plusLevel: 2
        )
        XCTAssertEqual(session.container.nodes.count, initialNodeCount + 2)
        XCTAssertEqual(session.items.count, initialItemCount + 2)

        // Verify root ItemSlotPart is SlotParts[0] (NOT 0!) and has a non-zero seed
        let weaponPayload = try session.container.nodeData(for: weaponNodeId)
        let rootPartLo = UInt64(try BinaryReader.readUInt32(from: weaponPayload, at: 41))
        let rootPartHi = UInt64(try BinaryReader.readUInt32(from: weaponPayload, at: 45))
        let rootPartKey = rootPartLo | (rootPartHi << 32)
        let rootPartSeed = try BinaryReader.readUInt32(from: weaponPayload, at: 49)
        XCTAssertEqual(rootPartKey, unityItem.info.slotParts[0].itemPartPreset)
        XCTAssertNotEqual(rootPartSeed, 0)

        // 3. Add a Patch 2.5 Quickhack (Items.EMPOverloadLvl4PlusPlusProgram) and Cyberware (Items.AdvancedSandevistanApogeePlusPlus)
        let qhKey = TweakDBDictionary.makeKey(tweakDBID: "Items.EMPOverloadLvl4PlusPlusProgram")
        let qhItem = try XCTUnwrap(TweakDBDictionary.allCatalogItems.first(where: { $0.info.rawKey == qhKey }))
        let qhNodeId = try session.addItem(catalogItem: qhItem, quantity: 1)
        let qhPayload = try session.container.nodeData(for: qhNodeId)
        let qhRootLo = UInt64(try BinaryReader.readUInt32(from: qhPayload, at: 41))
        let qhRootHi = UInt64(try BinaryReader.readUInt32(from: qhPayload, at: 45))
        XCTAssertEqual(qhRootLo | (qhRootHi << 32), qhKey)
        let qhSlotLo = UInt64(try BinaryReader.readUInt32(from: qhPayload, at: 62))
        let qhSlotHi = UInt64(try BinaryReader.readUInt32(from: qhPayload, at: 66))
        XCTAssertEqual(qhSlotLo | (qhSlotHi << 32), TweakDBDictionary.cyberdeckProgramSlot1Key)

        let cwKey = TweakDBDictionary.makeKey(tweakDBID: "Items.AdvancedSandevistanApogeePlusPlus")
        let cwItem = try XCTUnwrap(TweakDBDictionary.allCatalogItems.first(where: { $0.info.rawKey == cwKey }))
        let cwNodeId = try session.addItem(catalogItem: cwItem, quantity: 1)
        let cwPayload = try session.container.nodeData(for: cwNodeId)
        let cwRootLo = UInt64(try BinaryReader.readUInt32(from: cwPayload, at: 41))
        let cwRootHi = UInt64(try BinaryReader.readUInt32(from: cwPayload, at: 45))
        XCTAssertEqual(cwRootLo | (cwRootHi << 32), TweakDBDictionary.genericItemRootKey)

        // 4. Edit weapon level/tier/flags & test repairItem on weapon
        try session.updateItem(
            nodeId: weaponNodeId,
            quantity: nil,
            level: 60,
            qualityTier: .epic,
            plusLevel: 1,
            isQuestItem: true,
            isNotUnequippable: false
        )
        try session.repairItem(nodeId: weaponNodeId)

        // Save in-place and re-parse from disk
        _ = try session.saveInPlace(backupManager: BackupManager(rootDirectory: tempRoot.appendingPathComponent("Backups")))

        let reloadedSummary = SaveMetadataDocument.scanSaves(in: tempRoot)[0]
        let reloaded = try SaveSession(summary: reloadedSummary)
        XCTAssertEqual(reloaded.container.nodes.count, initialNodeCount + 4)
        XCTAssertEqual(reloaded.items.count, initialItemCount + 4)

        // Verify every node in EDON has sequential id == index and matching embedded 4-byte nodeId
        for (idx, node) in reloaded.container.nodes.enumerated() {
            XCTAssertEqual(node.id, idx)
            let payload = try reloaded.container.nodeData(for: idx)
            let embeddedId = try BinaryReader.readUInt32(from: payload, at: 0)
            XCTAssertEqual(Int(embeddedId), idx, "Embedded nodeId mismatch at \(node.name)[\(idx)]")
        }

        // Verify added material item
        let reloadedMat = reloaded.items.last(where: { $0.tweakRawKey == matKey })
        XCTAssertEqual(reloadedMat?.quantity, 500)

        // Verify added & edited weapon
        let reloadedWeapon = try XCTUnwrap(reloaded.items.last(where: { $0.tweakRawKey == unityKey }))
        XCTAssertEqual(reloadedWeapon.qualityTier, .epic)
        XCTAssertEqual(reloadedWeapon.isItemPlus, 1)
        XCTAssertEqual(reloadedWeapon.itemLevel, 60)
        XCTAssertTrue(reloadedWeapon.isQuestItem)

        // Verify Quickhack & Cyberware did NOT get conflicting StatsSystem records
        let reloadedQH = try XCTUnwrap(reloaded.items.last(where: { $0.tweakRawKey == qhKey }))
        XCTAssertFalse(reloadedQH.hasStatsRecord)
        let reloadedCW = try XCTUnwrap(reloaded.items.last(where: { $0.tweakRawKey == cwKey }))
        XCTAssertFalse(reloadedCW.hasStatsRecord)

        // 5. Delete the added material item and verify round-trip again
        try reloaded.deleteItem(nodeId: try XCTUnwrap(reloadedMat).id)
        _ = try reloaded.saveInPlace(backupManager: BackupManager(rootDirectory: tempRoot.appendingPathComponent("Backups")))
        let afterDelete = try SaveSession(summary: SaveMetadataDocument.scanSaves(in: tempRoot)[0])
        XCTAssertEqual(afterDelete.container.nodes.count, initialNodeCount + 3)
        XCTAssertEqual(afterDelete.items.count, initialItemCount + 3)
    }

    func testScanAndBatchRepairAllBrokenItems() throws {
        guard let sourceFolder = realSaveFolderIfAvailable() else {
            throw XCTSkip("No local Cyberpunk 2077 save folder found (set CPEM_TEST_SAVE_DIR to run)")
        }
        let copyFolder = tempRoot.appendingPathComponent("ManualSave-BatchRepair", isDirectory: true)
        try FileManager.default.copyItem(at: sourceFolder, to: copyFolder)

        let summary = SaveMetadataDocument.scanSaves(in: tempRoot)[0]
        let session = try SaveSession(summary: summary)
        let beforeIssues = session.scanInventoryIssues()
        let repairableBefore = beforeIssues.filter(\.isRepairable).count

        let result = try session.batchRepairAllIssues()
        XCTAssertEqual(result.repairedCount, repairableBefore)

        _ = try session.saveInPlace(backupManager: BackupManager(rootDirectory: tempRoot.appendingPathComponent("Backups")))
        let reloaded = try SaveSession(summary: SaveMetadataDocument.scanSaves(in: tempRoot)[0])
        let afterRepairable = reloaded.scanInventoryIssues().filter(\.isRepairable)
        XCTAssertTrue(afterRepairable.isEmpty, "Expected 0 repairable issues after batch repair, got \(afterRepairable.count)")

        // Verify EDON node integrity after batch repair
        for (idx, node) in reloaded.container.nodes.enumerated() {
            XCTAssertEqual(node.id, idx)
            let payload = try reloaded.container.nodeData(for: idx)
            let embeddedId = try BinaryReader.readUInt32(from: payload, at: 0)
            XCTAssertEqual(Int(embeddedId), idx)
        }
    }
}
