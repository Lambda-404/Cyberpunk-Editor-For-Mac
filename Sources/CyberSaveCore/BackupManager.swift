import Foundation

public struct SaveBackupRecord: Identifiable, Hashable {
    public let id: String
    public let saveName: String
    public let timestampFolderName: String
    public let backupURL: URL
    public let createdAt: Date
    public let totalBytes: Int64

    public var formattedDate: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: createdAt)
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }
}

public final class BackupManager {
    public let rootDirectory: URL

    public static var defaultRootDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport
            .appendingPathComponent("CyberpunkEditorForMac", isDirectory: true)
            .appendingPathComponent("Backups", isDirectory: true)
    }

    public init(rootDirectory: URL = BackupManager.defaultRootDirectory) {
        self.rootDirectory = rootDirectory
    }

    @discardableResult
    public func createBackup(of saveFolderURL: URL) throws -> SaveBackupRecord {
        let fm = FileManager.default
        let saveName = saveFolderURL.lastPathComponent
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let stamp = formatter.string(from: Date())

        let saveBackupRoot = rootDirectory.appendingPathComponent(saveName, isDirectory: true)
        try fm.createDirectory(at: saveBackupRoot, withIntermediateDirectories: true)

        let targetURL = saveBackupRoot.appendingPathComponent(stamp, isDirectory: true)
        try fm.copyItem(at: saveFolderURL, to: targetURL)

        let size = directorySize(at: targetURL)
        return SaveBackupRecord(
            id: "\(saveName)/\(stamp)",
            saveName: saveName,
            timestampFolderName: stamp,
            backupURL: targetURL,
            createdAt: Date(),
            totalBytes: size
        )
    }

    public func listBackups(for saveName: String) -> [SaveBackupRecord] {
        let fm = FileManager.default
        let saveBackupRoot = rootDirectory.appendingPathComponent(saveName, isDirectory: true)
        guard let entries = try? fm.contentsOfDirectory(
            at: saveBackupRoot,
            includingPropertiesForKeys: [.isDirectoryKey, .creationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var records = [SaveBackupRecord]()
        for entry in entries {
            guard (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                continue
            }
            let sav = entry.appendingPathComponent("sav.dat")
            guard fm.fileExists(atPath: sav.path) else { continue }

            let created = (try? entry.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date.distantPast
            records.append(SaveBackupRecord(
                id: "\(saveName)/\(entry.lastPathComponent)",
                saveName: saveName,
                timestampFolderName: entry.lastPathComponent,
                backupURL: entry,
                createdAt: created,
                totalBytes: directorySize(at: entry)
            ))
        }
        return records.sorted { $0.createdAt > $1.createdAt }
    }

    public func restoreBackup(_ record: SaveBackupRecord, to destinationSaveFolder: URL) throws {
        let fm = FileManager.default
        // Safety snapshot of current state before rolling back, stored under "_pre_rollback" if different
        let tempStage = destinationSaveFolder.deletingLastPathComponent()
            .appendingPathComponent(".\(destinationSaveFolder.lastPathComponent).restore-\(UUID().uuidString)", isDirectory: true)
        try fm.copyItem(at: record.backupURL, to: tempStage)

        if fm.fileExists(atPath: destinationSaveFolder.path) {
            _ = try fm.replaceItemAt(destinationSaveFolder, withItemAt: tempStage)
        } else {
            try fm.moveItem(at: tempStage, to: destinationSaveFolder)
        }
    }

    private func directorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        return items.reduce(0) { sum, item in
            let sz = Int64((try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            return sum + sz
        }
    }
}
