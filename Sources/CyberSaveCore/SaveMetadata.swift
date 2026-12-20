import Foundation

public struct SaveSummary: Identifiable, Hashable {
    public let id: String
    public let folderURL: URL
    public let savDatURL: URL
    public let metadataURL: URL?
    public let screenshotURL: URL?
    public let name: String
    public let timestampString: String
    public let lifePath: String
    public let level: Int
    public let streetCred: Int
    public let playTimeSeconds: Double
    public let saveVersion: Int
    public let gameVersion: Int
    public let buildPatch: String
    public let isModded: Bool
    public let modCount: Int
    public let modifiedDate: Date

    public var formattedPlayTime: String {
        let total = Int(playTimeSeconds)
        let hours = total / 3600
        let mins = (total % 3600) / 60
        return "\(hours)h \(mins)m"
    }

    public var chineseLifePath: String {
        switch lifePath {
        case "StreetKid": return "街头小子"
        case "Corporate": return "公司员工"
        case "Nomad": return "流浪者"
        default: return lifePath.isEmpty ? "未知" : lifePath
        }
    }

    public var category: SaveCategory {
        if name.hasPrefix("ManualSave") { return .manual }
        if name.hasPrefix("QuickSave") { return .quick }
        if name.hasPrefix("AutoSave") { return .auto }
        return .other
    }
}

public enum SaveCategory: String, CaseIterable, Identifiable {
    case all = "全部"
    case manual = "手动"
    case quick = "快速"
    case auto = "自动"
    case other = "其他"

    public var id: String { rawValue }
}

public enum SaveMetadataError: Error, LocalizedError {
    case invalidJSON
    case missingMetadataObject

    public var errorDescription: String? {
        switch self {
        case .invalidJSON: return "metadata JSON 格式无效"
        case .missingMetadataObject: return "未找到 Data.metadata 字段"
        }
    }
}

/// Lossless reader/patcher for `metadata.9.json` (preserves all unknown keys).
public final class SaveMetadataDocument {
    public let url: URL
    private var root: [String: Any]

    public init(url: URL) throws {
        self.url = url
        let data = try Data(contentsOf: url)
        guard let obj = try JSONSerialization.jsonObject(with: data, options: [.mutableContainers]) as? [String: Any] else {
            throw SaveMetadataError.invalidJSON
        }
        self.root = obj
    }

    public var metadataDict: [String: Any]? {
        (root["Data"] as? [String: Any])?["metadata"] as? [String: Any]
    }

    public func update(
        fileSize: Int,
        level: Int? = nil,
        streetCred: Int? = nil,
        slotName: String? = nil,
        timestampString: String? = nil
    ) throws {
        guard var dataObj = root["Data"] as? [String: Any],
              var meta = dataObj["metadata"] as? [String: Any] else {
            throw SaveMetadataError.missingMetadataObject
        }

        meta["fileSize"] = fileSize
        if let level {
            meta["level"] = Double(level)
        }
        if let streetCred {
            meta["streetCred"] = Double(streetCred)
        }
        if let slotName {
            meta["name"] = slotName
        }
        if let timestampString {
            meta["timestampString"] = timestampString
        }

        dataObj["metadata"] = meta
        root["Data"] = dataObj
    }

    public func writeAtomically(to targetURL: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        let dir = targetURL.deletingLastPathComponent()
        let tempURL = dir.appendingPathComponent(".\(targetURL.lastPathComponent).tmp-\(UUID().uuidString)")
        try data.write(to: tempURL, options: .atomic)
        if FileManager.default.fileExists(atPath: targetURL.path) {
            _ = try FileManager.default.replaceItemAt(targetURL, withItemAt: tempURL)
        } else {
            try FileManager.default.moveItem(at: tempURL, to: targetURL)
        }
    }

    public static func currentMetadataTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss, d.M.yyyy"
        return formatter.string(from: Date())
    }

    public static func findMetadataFile(in saveFolder: URL) -> URL? {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: saveFolder, includingPropertiesForKeys: nil) else {
            return nil
        }
        if let exact = items.first(where: { $0.lastPathComponent == "metadata.9.json" }) {
            return exact
        }
        return items.first { $0.lastPathComponent.hasPrefix("metadata") && $0.pathExtension == "json" }
    }

    public static func scanSaves(in rootURL: URL) -> [SaveSummary] {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var summaries = [SaveSummary]()
        for folder in folders {
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                continue
            }
            let savDat = folder.appendingPathComponent("sav.dat")
            guard fm.fileExists(atPath: savDat.path) else {
                continue
            }

            let metaURL = findMetadataFile(in: folder)
            let screenshot = folder.appendingPathComponent("screenshot.png")
            let screenshotURL = fm.fileExists(atPath: screenshot.path) ? screenshot : nil

            let modDate = (try? savDat.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                ?? (try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                ?? Date.distantPast

            var name = folder.lastPathComponent
            var timestampString = ""
            var lifePath = ""
            var level = 1
            var streetCred = 1
            var playTime = 0.0
            var saveVersion = 0
            var gameVersion = 0
            var buildPatch = ""
            var isModded = false
            var modCount = 0

            if let metaURL, let doc = try? SaveMetadataDocument(url: metaURL), let m = doc.metadataDict {
                name = (m["name"] as? String) ?? name
                timestampString = (m["timestampString"] as? String) ?? ""
                lifePath = (m["lifePath"] as? String) ?? ""
                level = Int((m["level"] as? Double) ?? Double(m["level"] as? Int ?? 1))
                streetCred = Int((m["streetCred"] as? Double) ?? Double(m["streetCred"] as? Int ?? 1))
                playTime = (m["playTime"] as? Double) ?? 0
                saveVersion = (m["saveVersion"] as? Int) ?? 0
                gameVersion = (m["gameVersion"] as? Int) ?? 0
                buildPatch = (m["buildPatch"] as? String) ?? ""
                isModded = (m["isModded"] as? Bool) ?? false
                if let mods = m["enabledModioInfo"] as? [[String: Any]] {
                    modCount = mods.count
                }
            }

            summaries.append(SaveSummary(
                id: folder.lastPathComponent,
                folderURL: folder,
                savDatURL: savDat,
                metadataURL: metaURL,
                screenshotURL: screenshotURL,
                name: name,
                timestampString: timestampString,
                lifePath: lifePath,
                level: level,
                streetCred: streetCred,
                playTimeSeconds: playTime,
                saveVersion: saveVersion,
                gameVersion: gameVersion,
                buildPatch: buildPatch,
                isModded: isModded,
                modCount: modCount,
                modifiedDate: modDate
            ))
        }

        return summaries.sorted { $0.modifiedDate > $1.modifiedDate }
    }
}
