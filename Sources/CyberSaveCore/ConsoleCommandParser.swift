import Foundation

public enum ConsoleValueMutation: Equatable, Sendable {
    case absolute(Int)
    case delta(Int)
}

public struct ConsoleTierSpec: Equatable, Sendable {
    public let quality: ItemQualityTier
    public let plusLevel: Int

    public init(quality: ItemQualityTier, plusLevel: Int) {
        self.quality = quality
        self.plusLevel = plusLevel
    }
}

public enum ConsoleCommand: Equatable, Sendable {
    case help(topic: String?)
    case status
    case addItem(target: String, quantity: Int, tier: ConsoleTierSpec?, level: Int?, force: Bool, fromCET: Bool)
    case removeItem(target: String, quantity: Int?)
    case setStat(field: String, mutation: ConsoleValueMutation)
    case giveStat(field: String, delta: Int)
    case boostStat(statAlias: String, value: Float?)
    case applyPreset(presetID: String)
    case searchCatalog(query: String, limit: Int)
    case listInventory(query: String?)
    case scanIssues
    case repairIssues
    case searchNodes(query: String)
    case save
    case saveAs
    case backup
    case reload
    case clear
}

public enum ConsoleParseError: LocalizedError, Equatable, Sendable {
    case empty
    case invalidSyntax(String)
    case unknownCommand(String)

    public var errorDescription: String? {
        switch self {
        case .empty:
            return "空命令"
        case .invalidSyntax(let msg):
            return msg
        case .unknownCommand(let cmd):
            return "未知命令：\(cmd)（输入 help 查看所有支持的 CET / CLI 命令）"
        }
    }
}

public enum ConsoleCommandParser {
    /// Splits raw single-line or multi-line input into individual non-empty statements.
    /// Strips Lua (`--`), shell (`#`), and C-style (`//`) comments outside quotes, and splits on `;` outside quotes.
    public static func splitStatements(_ rawInput: String) -> [String] {
        var statements = [String]()
        let lines = rawInput.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        for line in lines {
            let cleaned = stripLineComment(line)
            let parts = splitBySemicolonOutsideQuotes(cleaned)
            for part in parts {
                let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    statements.append(trimmed)
                }
            }
        }
        return statements
    }

    public static func parseStatement(_ statement: String) throws -> ConsoleCommand {
        let trimmed = statement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ConsoleParseError.empty }

        // 1. Check CET-style `Game.<Method>(...)`
        if trimmed.lowercased().hasPrefix("game.") {
            return try parseCETStatement(trimmed)
        }

        // 2. Parse CLI-style space-delimited command with quote support
        let tokens = tokenizeShellLike(trimmed)
        guard let head = tokens.first?.lowercased() else {
            throw ConsoleParseError.empty
        }
        let args = Array(tokens.dropFirst())

        switch head {
        case "help", "?":
            return .help(topic: args.first)

        case "status", "info":
            return .status

        case "clear", "cls":
            return .clear

        case "save":
            return .save

        case "saveas", "save-as":
            return .saveAs

        case "backup":
            return .backup

        case "reload":
            return .reload

        case "scan", "diag":
            return .scanIssues

        case "repair", "fix":
            return .repairIssues

        case "inv", "inventory", "ls":
            let q = args.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            return .listInventory(query: q.isEmpty ? nil : q)

        case "nodes", "node":
            let q = args.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            return .searchNodes(query: q)

        case "search", "find":
            return try parseSearchCLI(args)

        case "add":
            return try parseAddCLI(args)

        case "rm", "del", "delete", "remove":
            guard let target = args.first else {
                throw ConsoleParseError.invalidSyntax("用法：rm <nodeId|TweakDBID> [数量]")
            }
            let qty = args.count >= 2 ? Int(args[1]) : nil
            return .removeItem(target: target, quantity: qty)

        case "set":
            guard args.count >= 2 else {
                throw ConsoleParseError.invalidSyntax("用法：set <level|cred|eddies|attr|perk|relic|body|reflex|tech|int|cool> <数值|+增量|-减量>")
            }
            let field = args[0]
            let mutation = try parseValueMutation(args[1])
            return .setStat(field: field, mutation: mutation)

        case "give":
            guard args.count >= 2 else {
                throw ConsoleParseError.invalidSyntax("用法：give <eddies|attr|perk|relic> <数量>")
            }
            guard let delta = Int(args[1]) else {
                throw ConsoleParseError.invalidSyntax("无效数值：\(args[1])")
            }
            return .giveStat(field: args[0], delta: delta)

        case "boost":
            guard let stat = args.first else {
                return .boostStat(statAlias: "list", value: nil)
            }
            let lowerStat = stat.lowercased()
            if lowerStat == "list" || lowerStat == "reset" {
                return .boostStat(statAlias: lowerStat, value: nil)
            }
            if lowerStat == "zerocw" || lowerStat == "nocw" || lowerStat == "zerocyberware" {
                let flag = args.count >= 2 ? args[1].lowercased() : "on"
                let enabled: Float = (flag == "0" || flag == "off" || flag == "false") ? 0 : 1
                return .boostStat(statAlias: "zerocw", value: enabled)
            }
            guard args.count >= 2, let val = Float(args[1]) else {
                throw ConsoleParseError.invalidSyntax("用法：boost <ram|hp|armor|humanity|carry|crit|critdmg|stamina|speed|qhcd|zerocw> <数值|on|off> 或 boost list / boost reset")
            }
            return .boostStat(statAlias: stat, value: val)

        case "preset":
            guard let id = args.first else {
                throw ConsoleParseError.invalidSyntax("用法：preset <netrunner|god|oneshot|explorer>")
            }
            return .applyPreset(presetID: id.lowercased())

        default:
            throw ConsoleParseError.unknownCommand(tokens[0])
        }
    }

    // MARK: - CET Parser

    private static func parseCETStatement(_ raw: String) throws -> ConsoleCommand {
        // Support optional trailing CLI flags after the closing parenthesis, e.g.:
        // Game.AddToInventory("Items.Custom", 1) --force --tier 5++
        guard let openParen = raw.firstIndex(of: "("),
              let closeParen = findMatchingCloseParen(in: raw, openIndex: openParen) else {
            throw ConsoleParseError.invalidSyntax("CET 语法错误，缺少成对括号：\(raw)")
        }

        let funcName = String(raw[..<openParen]).trimmingCharacters(in: .whitespacesAndNewlines)
        let argBody = String(raw[raw.index(after: openParen)..<closeParen])
        let trailing = String(raw[raw.index(after: closeParen)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        let trailingTokens = trailing.isEmpty ? [] : tokenizeShellLike(trailing)

        let args = splitCommaArgsOutsideQuotes(argBody).map { unquote($0) }
        let lowerFunc = funcName.lowercased()

        switch lowerFunc {
        case "game.addtoinventory":
            guard let itemID = args.first, !itemID.isEmpty else {
                throw ConsoleParseError.invalidSyntax("用法：Game.AddToInventory(\"Items.xxx\", 1)")
            }
            let qty: Int
            if args.count >= 2 {
                guard let parsed = parseNumericInt(args[1]) else {
                    throw ConsoleParseError.invalidSyntax("无效的数量参数：\(args[1])")
                }
                qty = max(1, parsed)
            } else {
                qty = 1
            }
            let (tier, level, force) = try parseAddFlags(trailingTokens)
            return .addItem(target: itemID, quantity: qty, tier: tier, level: level, force: force, fromCET: true)

        case "game.givedevpoints", "game.adddevpoints":
            guard args.count >= 2, let delta = parseNumericInt(args[1]) else {
                throw ConsoleParseError.invalidSyntax("用法：Game.GiveDevPoints(\"Attribute\"|\"Primary\"|\"Espionage\", 10)")
            }
            return .giveStat(field: args[0], delta: delta)

        case "game.setlevel", "game.setproficiencylevel":
            guard args.count >= 2, let value = parseNumericInt(args[1]) else {
                throw ConsoleParseError.invalidSyntax("用法：Game.SetLevel(\"Level\"|\"StreetCred\", 60, 1)")
            }
            return .setStat(field: args[0], mutation: .absolute(value))

        case "game.setatt", "game.setattribute":
            guard args.count >= 2, let value = parseNumericInt(args[1]) else {
                throw ConsoleParseError.invalidSyntax("用法：Game.SetAtt(\"Strength\", 20)")
            }
            return .setStat(field: args[0], mutation: .absolute(value))

        case "game.removeitem", "game.removeitemfrominventory":
            guard let itemID = args.first, !itemID.isEmpty else {
                throw ConsoleParseError.invalidSyntax("用法：Game.RemoveItem(\"Items.xxx\", 1)")
            }
            let qty = args.count >= 2 ? parseNumericInt(args[1]) : nil
            return .removeItem(target: itemID, quantity: qty)

        default:
            throw ConsoleParseError.unknownCommand(funcName)
        }
    }

    // MARK: - CLI Sub-Parsers

    private static func parseSearchCLI(_ args: [String]) throws -> ConsoleCommand {
        var queryParts = [String]()
        var limit = 15
        var i = 0
        while i < args.count {
            if args[i] == "--limit" || args[i] == "-n" {
                guard i + 1 < args.count, let n = Int(args[i + 1]) else {
                    throw ConsoleParseError.invalidSyntax("--limit 需要一个整数参数")
                }
                limit = max(1, min(50, n))
                i += 2
            } else {
                queryParts.append(args[i])
                i += 1
            }
        }
        let q = queryParts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            throw ConsoleParseError.invalidSyntax("用法：search <物品名或 TweakDBID 关键词> [--limit 15]")
        }
        return .searchCatalog(query: q, limit: limit)
    }

    private static func parseAddCLI(_ args: [String]) throws -> ConsoleCommand {
        var positional = [String]()
        var flagTokens = [String]()
        var i = 0
        while i < args.count {
            if args[i].hasPrefix("--") || args[i] == "-f" {
                flagTokens.append(args[i])
                if (args[i] == "--tier" || args[i] == "--lvl" || args[i] == "--level"), i + 1 < args.count {
                    flagTokens.append(args[i + 1])
                    i += 2
                } else {
                    i += 1
                }
            } else {
                positional.append(args[i])
                i += 1
            }
        }

        guard !positional.isEmpty else {
            throw ConsoleParseError.invalidSyntax("用法：add <TweakDBID|关键词> [数量] [--tier 1..5++] [--lvl 1..60] [--force]")
        }

        let target: String
        let quantity: Int
        if positional.count >= 2, let lastInt = Int(positional.last!) {
            target = positional.dropLast().joined(separator: " ")
            quantity = max(1, lastInt)
        } else {
            target = positional.joined(separator: " ")
            quantity = 1
        }

        let (tier, level, force) = try parseAddFlags(flagTokens)
        return .addItem(target: target, quantity: quantity, tier: tier, level: level, force: force, fromCET: false)
    }

    private static func parseAddFlags(_ tokens: [String]) throws -> (ConsoleTierSpec?, Int?, Bool) {
        var tier: ConsoleTierSpec?
        var level: Int?
        var force = false
        var i = 0
        while i < tokens.count {
            switch tokens[i].lowercased() {
            case "--force", "-f":
                force = true
                i += 1
            case "--tier":
                guard i + 1 < tokens.count else {
                    throw ConsoleParseError.invalidSyntax("--tier 需要品阶参数（如 1, 2, 3, 4, 5, 5+, 5++）")
                }
                tier = try parseTierSpec(tokens[i + 1])
                i += 2
            case "--lvl", "--level":
                guard i + 1 < tokens.count, let v = Int(tokens[i + 1]) else {
                    throw ConsoleParseError.invalidSyntax("--lvl 需要 1~60 的整数")
                }
                level = max(1, min(60, v))
                i += 2
            default:
                throw ConsoleParseError.invalidSyntax("未知参数：\(tokens[i])")
            }
        }
        return (tier, level, force)
    }

    public static func parseTierSpec(_ raw: String) throws -> ConsoleTierSpec {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "common", "t1":
            return ConsoleTierSpec(quality: .common, plusLevel: 0)
        case "1+", "common+":
            return ConsoleTierSpec(quality: .common, plusLevel: 1)
        case "2", "uncommon", "t2":
            return ConsoleTierSpec(quality: .uncommon, plusLevel: 0)
        case "2+", "uncommon+":
            return ConsoleTierSpec(quality: .uncommon, plusLevel: 1)
        case "3", "rare", "t3":
            return ConsoleTierSpec(quality: .rare, plusLevel: 0)
        case "3+", "rare+":
            return ConsoleTierSpec(quality: .rare, plusLevel: 1)
        case "4", "epic", "t4":
            return ConsoleTierSpec(quality: .epic, plusLevel: 0)
        case "4+", "epic+":
            return ConsoleTierSpec(quality: .epic, plusLevel: 1)
        case "5", "legendary", "t5":
            return ConsoleTierSpec(quality: .legendary, plusLevel: 0)
        case "5+", "legendary+":
            return ConsoleTierSpec(quality: .legendary, plusLevel: 1)
        case "5++", "legendary++", "max":
            return ConsoleTierSpec(quality: .legendary, plusLevel: 2)
        default:
            throw ConsoleParseError.invalidSyntax("无效品阶：\(raw)（支持 1, 2, 3, 4, 5, 5+, 5++）")
        }
    }

    private static func parseValueMutation(_ raw: String) throws -> ConsoleValueMutation {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("+"), let val = Int(trimmed.dropFirst()) {
            return .delta(val)
        }
        if trimmed.hasPrefix("-"), let val = Int(trimmed.dropFirst()) {
            return .delta(-val)
        }
        if let val = Int(trimmed) {
            return .absolute(val)
        }
        throw ConsoleParseError.invalidSyntax("无效数值：\(raw)")
    }

    // MARK: - String Helpers

    private static func stripLineComment(_ line: String) -> String {
        var inSingle = false
        var inDouble = false
        var escaped = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if escaped {
                escaped = false
                i += 1
                continue
            }
            if c == "\\" && (inSingle || inDouble) {
                escaped = true
                i += 1
                continue
            }
            if c == "'" && !inDouble {
                inSingle.toggle()
            } else if c == "\"" && !inSingle {
                inDouble.toggle()
            } else if !inSingle && !inDouble {
                if c == "#" {
                    return String(chars[..<i])
                }
                if c == "-" && i + 1 < chars.count && chars[i + 1] == "-" {
                    if !isKnownCLIFlag(chars: chars, at: i) {
                        return String(chars[..<i])
                    }
                }
                if c == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                    return String(chars[..<i])
                }
            }
            i += 1
        }
        return line
    }

    private static func isKnownCLIFlag(chars: [Character], at index: Int) -> Bool {
        let knownFlags = ["--force", "--tier", "--lvl", "--level", "--limit"]
        let rest = String(chars[index...]).lowercased()
        for flag in knownFlags {
            if rest == flag { return true }
            if rest.hasPrefix(flag) {
                let nextIdx = rest.index(rest.startIndex, offsetBy: flag.count)
                let nextChar = rest[nextIdx]
                if nextChar.isWhitespace || nextChar == ";" {
                    return true
                }
            }
        }
        return false
    }

    private static func splitBySemicolonOutsideQuotes(_ text: String) -> [String] {
        var result = [String]()
        var current = ""
        var inSingle = false
        var inDouble = false
        var escaped = false

        for c in text {
            if escaped {
                current.append(c)
                escaped = false
                continue
            }
            if c == "\\" && (inSingle || inDouble) {
                current.append(c)
                escaped = true
                continue
            }
            if c == "'" && !inDouble {
                inSingle.toggle()
                current.append(c)
            } else if c == "\"" && !inSingle {
                inDouble.toggle()
                current.append(c)
            } else if c == ";" && !inSingle && !inDouble {
                result.append(current)
                current = ""
            } else {
                current.append(c)
            }
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }

    private static func findMatchingCloseParen(in text: String, openIndex: String.Index) -> String.Index? {
        var depth = 0
        var inSingle = false
        var inDouble = false
        var escaped = false
        var idx = openIndex
        while idx < text.endIndex {
            let c = text[idx]
            if escaped {
                escaped = false
            } else if c == "\\" && (inSingle || inDouble) {
                escaped = true
            } else if c == "'" && !inDouble {
                inSingle.toggle()
            } else if c == "\"" && !inSingle {
                inDouble.toggle()
            } else if !inSingle && !inDouble {
                if c == "(" {
                    depth += 1
                } else if c == ")" {
                    depth -= 1
                    if depth == 0 {
                        return idx
                    }
                }
            }
            idx = text.index(after: idx)
        }
        return nil
    }

    private static func splitCommaArgsOutsideQuotes(_ text: String) -> [String] {
        var result = [String]()
        var current = ""
        var inSingle = false
        var inDouble = false
        var escaped = false

        for c in text {
            if escaped {
                current.append(c)
                escaped = false
                continue
            }
            if c == "\\" && (inSingle || inDouble) {
                escaped = true
                continue
            }
            if c == "'" && !inDouble {
                inSingle.toggle()
                current.append(c)
            } else if c == "\"" && !inSingle {
                inDouble.toggle()
                current.append(c)
            } else if c == "," && !inSingle && !inDouble {
                result.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            } else {
                current.append(c)
            }
        }
        let last = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !last.isEmpty {
            result.append(last)
        }
        return result
    }

    private static func tokenizeShellLike(_ text: String) -> [String] {
        var tokens = [String]()
        var current = ""
        var inSingle = false
        var inDouble = false
        var escaped = false

        for c in text {
            if escaped {
                current.append(c)
                escaped = false
                continue
            }
            if c == "\\" && (inSingle || inDouble) {
                escaped = true
                continue
            }
            if c == "'" && !inDouble {
                inSingle.toggle()
                continue
            }
            if c == "\"" && !inSingle {
                inDouble.toggle()
                continue
            }
            if c.isWhitespace && !inSingle && !inDouble {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            } else {
                current.append(c)
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }

    private static func unquote(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if (t.hasPrefix("\"") && t.hasSuffix("\"")) || (t.hasPrefix("'") && t.hasSuffix("'")), t.count >= 2 {
            return String(t.dropFirst().dropLast())
        }
        return t
    }

    private static func parseNumericInt(_ s: String) -> Int? {
        let cleaned = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "_", with: "")
        if let v = Int(cleaned) { return v }
        if let d = Double(cleaned) { return Int(d) }
        return nil
    }
}
