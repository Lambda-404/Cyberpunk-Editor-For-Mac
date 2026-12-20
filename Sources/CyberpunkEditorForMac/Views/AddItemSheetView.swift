import SwiftUI
import CyberSaveCore

struct AddItemSheetView: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var searchText: String = ""
    @State private var selectedRawType: String = "__ALL__"
    @State private var onlyPlayerUsable: Bool = true
    @State private var onlyNamed: Bool = true
    @State private var selectedCatalogItem: TweakDBCatalogItem?

    @State private var quantity: Int = 1
    @State private var level: Int = 50
    @State private var qualityTier: ItemQualityTier = .legendary
    @State private var plusLevel: Int = 2

    private static let rawTypeFilters: [(raw: String, zh: String, en: String)] = [
        ("__ALL__", "全部", "All"),
        ("Weapon", "武器", "Weapon"),
        ("Clothing", "服装", "Clothing"),
        ("Cyberware", "义体", "Cyberware"),
        ("Quickhack", "快速破解", "Quickhack"),
        ("Consumable", "消耗品", "Consumable"),
        ("Gadget", "手雷/道具", "Gadget"),
        ("WeaponMod", "武器配件", "WeaponMod"),
        ("Part", "插件/配件", "Part"),
        ("ItemRecipe", "制作规范", "Recipe"),
        ("General", "通用/材料", "General"),
    ]

    private var filteredCatalog: [TweakDBCatalogItem] {
        let terms = searchText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(separator: " ")
            .map(String.init)

        return TweakDBDictionary.allCatalogItems.filter { entry in
            let info = entry.info
            if onlyPlayerUsable && !info.isPlayerUsable { return false }
            if onlyNamed && !info.hasDisplayName { return false }
            if selectedRawType != "__ALL__" {
                if selectedRawType == "Weapon" {
                    if info.rawType != "Weapon" && info.rawType != "WeaponItem" { return false }
                } else if selectedRawType == "Quickhack" {
                    if !info.isQuickhack { return false }
                } else if selectedRawType == "Part" {
                    if info.rawType != "Part" || info.isQuickhack { return false }
                } else if selectedRawType == "General" {
                    if !["General", "Item", "Currency", "Material", "QuickhackMaterial", "Ammo"].contains(info.rawType) {
                        return false
                    }
                } else if info.rawType != selectedRawType {
                    return false
                }
            }
            if terms.isEmpty { return true }

            let zh = (info.chineseName ?? "").lowercased()
            let en = (info.englishName ?? "").lowercased()
            let tid = info.tweakDBID.lowercased()
            let catZh = info.localizedCategory(for: .zhHans).lowercased()
            let catEn = info.localizedCategory(for: .english).lowercased()
            let tier = (info.nativeTierBadge ?? "").lowercased()

            return terms.allSatisfy { term in
                zh.contains(term) || en.contains(term) || tid.contains(term) || catZh.contains(term) || catEn.contains(term) || tier.contains(term)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Sheet Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.appLanguage.effectiveLanguage == .english ? "Add Item from Patch 2.5 Catalog" : "从 Patch 2.5 全量物品库添加物品")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(CyberTheme.cyberYellow)
                    Text("包含全部 \(TweakDBDictionary.allCatalogItems.count) 条官方物品（已还原真实 TweakDBID，支持中英双语检索）")
                        .font(.caption)
                        .foregroundStyle(CyberTheme.textSecondary)
                }
                Spacer()

                Picker("语言", selection: $state.appLanguage) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.pickerTitle).tag(lang)
                    }
                }
                .labelsHidden()
                .frame(width: 112)

                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)
            .background(CyberTheme.surface)

            Divider().overlay(CyberTheme.border)

            // Search & Filter Bar
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(CyberTheme.neonCyan)
                        TextField("输入中文名、英文名、Tier 5++ 或 TweakDBID（如 Preset_Nue / Apogee / Lvl4）...", text: $searchText)
                            .textFieldStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(CyberTheme.surfaceElevated))

                    Toggle("仅显示 2.5 玩家可用", isOn: $onlyPlayerUsable)
                        .toggleStyle(.checkbox)
                        .help("自动隐藏无模型 NPC 武器、双持副手武器与 1.6 旧版废案义体")

                    Toggle("仅显示有名称条目", isOn: $onlyNamed)
                        .toggleStyle(.checkbox)

                    Text("匹配 \(filteredCatalog.count) 项")
                        .font(.caption)
                        .foregroundStyle(CyberTheme.textSecondary)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Self.rawTypeFilters, id: \.raw) { f in
                            let label = state.appLanguage.effectiveLanguage == .english ? f.en : f.zh
                            Button {
                                selectedRawType = f.raw
                            } label: {
                                Text(label)
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(selectedRawType == f.raw ? CyberTheme.neonCyan : CyberTheme.surfaceElevated))
                                    .foregroundStyle(selectedRawType == f.raw ? Color.black : CyberTheme.textSecondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(CyberTheme.background)

            Divider().overlay(CyberTheme.border)

            // Split List + Config Panel
            HSplitView {
                List(filteredCatalog, selection: $selectedCatalogItem) { entry in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(entry.info.localizedName(for: state.appLanguage))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(CyberTheme.textPrimary)
                                    .lineLimit(1)

                                if let tier = entry.info.nativeTierBadge {
                                    FieldBadge(text: tier, color: .orange)
                                }

                                if !entry.info.isPlayerUsable {
                                    FieldBadge(text: "NPC/旧版", color: CyberTheme.crimson)
                                }
                            }
                            HStack(spacing: 6) {
                                if let zh = entry.info.chineseName, let en = entry.info.englishName, zh != en {
                                    Text("\(zh) / \(en)")
                                        .lineLimit(1)
                                }
                                Text(entry.info.tweakDBID)
                                    .font(.system(size: 10, design: .monospaced))
                                    .lineLimit(1)
                            }
                            .font(.caption2)
                            .foregroundStyle(CyberTheme.textSecondary)
                        }
                        Spacer()
                        if let cwArea = entry.info.localizedCyberwareArea(for: state.appLanguage) {
                            FieldBadge(text: cwArea, color: .purple)
                        }
                        FieldBadge(text: entry.info.localizedCategory(for: state.appLanguage), color: entry.info.isStackable ? CyberTheme.neonCyan : .gray)
                    }
                    .padding(.vertical, 3)
                    .tag(entry)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .frame(minWidth: 480)

                // Right Panel: Add Config
                VStack(alignment: .leading, spacing: 14) {
                    if let selected = selectedCatalogItem {
                        let info = selected.info
                        VStack(alignment: .leading, spacing: 6) {
                            Text(info.localizedName(for: state.appLanguage))
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(CyberTheme.cyberYellow)

                            if let zh = info.chineseName {
                                Text("中文名称: \(zh)")
                                    .font(.caption)
                            }
                            if let en = info.englishName {
                                Text("English: \(en)")
                                    .font(.caption)
                                    .foregroundStyle(CyberTheme.textSecondary)
                            }
                            Text(info.tweakDBID)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(CyberTheme.textSecondary)
                                .textSelection(.enabled)

                            HStack(spacing: 6) {
                                FieldBadge(text: info.localizedCategory(for: state.appLanguage))
                                if let tier = info.nativeTierBadge {
                                    FieldBadge(text: tier, color: .orange)
                                }
                                if let cwArea = info.localizedCyberwareArea(for: state.appLanguage) {
                                    FieldBadge(text: cwArea, color: .purple)
                                }
                                FieldBadge(text: info.isStackable ? "可堆叠数量" : "独立装备/实例", color: info.isStackable ? CyberTheme.emerald : .orange)
                            }
                            .padding(.top, 2)

                            if !info.isPlayerUsable {
                                Label("注意：该条目为 NPC/旧版/无模型预设，可能无法正常装备或显示。", systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(CyberTheme.crimson)
                                    .padding(.top, 4)
                            }
                        }
                        .cyberCard()

                        if info.isStackable {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("添加数量 (Quantity)")
                                    .font(.subheadline.weight(.semibold))
                                HStack(spacing: 8) {
                                    TextField("1", value: $quantity, format: .number)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 15, design: .monospaced))
                                        .frame(width: 100)
                                    Stepper("", value: $quantity, in: 1...999_999)
                                        .labelsHidden()
                                }
                                HStack(spacing: 6) {
                                    ForEach([10, 100, 999, 10000], id: \.self) { q in
                                        Button("+\(q)") {
                                            quantity = min(999_999_999, quantity + q)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                }
                            }
                            .cyberCard()
                        } else if info.supportsCustomStats {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("等级与品质 (Level & Tier)")
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Button("一键 Tier 5++ Lv.60") {
                                        level = 60
                                        qualityTier = .legendary
                                        plusLevel = 2
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .tint(CyberTheme.cyberYellow)
                                }

                                HStack {
                                    Text("物品等级 (1–60)")
                                        .foregroundStyle(CyberTheme.textSecondary)
                                    Spacer()
                                    TextField("50", value: $level, format: .number)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 70)
                                    Stepper("", value: $level, in: 1...60)
                                        .labelsHidden()
                                }

                                HStack {
                                    Text("品质阶位")
                                        .foregroundStyle(CyberTheme.textSecondary)
                                    Spacer()
                                    Picker("品质", selection: $qualityTier) {
                                        ForEach(ItemQualityTier.allCases) { t in
                                            Text(t.localizedName(for: state.appLanguage)).tag(t)
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(width: 160)
                                }

                                HStack {
                                    Text("强化后缀")
                                        .foregroundStyle(CyberTheme.textSecondary)
                                    Spacer()
                                    Picker("强化", selection: $plusLevel) {
                                        Text("标准").tag(0)
                                        Text("+").tag(1)
                                        Text("++").tag(2)
                                    }
                                    .pickerStyle(.segmented)
                                    .frame(width: 150)
                                }
                            }
                            .cyberCard()
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Patch 2.5 原生阶位装备", systemImage: "checkmark.seal.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CyberTheme.emerald)
                                Text("义体、快速破解与武器插件的阶位由所选 TweakDB 条目原生决定，不会注入冲突的 StatsSystem 词条，可在义体医生或接入仓中正常挂载。")
                                    .font(.caption)
                                    .foregroundStyle(CyberTheme.textSecondary)
                            }
                            .cyberCard(accent: CyberTheme.emerald.opacity(0.35))
                        }

                        Spacer()

                        Button {
                            state.addItem(
                                catalogItem: selected,
                                quantity: quantity,
                                level: level,
                                qualityTier: qualityTier,
                                plusLevel: plusLevel
                            )
                        } label: {
                            HStack {
                                Spacer()
                                Label("添加到随身背包", systemImage: "plus.circle.fill")
                                    .font(.system(size: 14, weight: .bold))
                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(CyberTheme.cyberYellow)
                        .foregroundStyle(.black)
                    } else {
                        Spacer()
                        HStack {
                            Spacer()
                            Text("请从左侧列表选择要添加的物品")
                                .foregroundStyle(CyberTheme.textSecondary)
                            Spacer()
                        }
                        Spacer()
                    }
                }
                .padding(16)
                .frame(minWidth: 320, maxWidth: 370)
            }
        }
        .background(CyberTheme.background)
        .frame(width: 940, height: 650)
        .onAppear {
            if let lvl = state.session?.playerState.level {
                level = max(1, min(60, Int(lvl)))
            }
        }
        .onChange(of: selectedCatalogItem) { _, newItem in
            if let info = newItem?.info {
                quantity = info.isStackable ? 10 : 1
                if let qStr = info.defaultQuality {
                    switch qStr {
                    case "Common": qualityTier = .common
                    case "Uncommon": qualityTier = .uncommon
                    case "Rare": qualityTier = .rare
                    case "Epic": qualityTier = .epic
                    case "Legendary": qualityTier = .legendary
                    default: break
                    }
                }
                plusLevel = info.defaultIsItemPlus
            }
        }
    }
}
