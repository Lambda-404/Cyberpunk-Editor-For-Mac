import SwiftUI
import CyberSaveCore

struct ItemEditorSheetView: View {
    @Bindable var state: AppState
    let item: InventoryItemModel
    @Environment(\.dismiss) private var dismiss

    @State private var quantity: Int
    @State private var level: Int
    @State private var hasLevelEdit: Bool
    @State private var qualityTier: ItemQualityTier
    @State private var hasQualityEdit: Bool
    @State private var plusLevel: Int
    @State private var isQuestItem: Bool
    @State private var isNotUnequippable: Bool

    private var supportsCustomStats: Bool {
        item.knownInfo?.supportsCustomStats ?? !item.hasQuantity
    }

    init(state: AppState, item: InventoryItemModel) {
        self.state = state
        self.item = item
        _quantity = State(initialValue: Int(item.quantity ?? 1))
        _level = State(initialValue: max(1, min(60, Int((item.itemLevel ?? Float(state.level)).rounded()))))
        let custom = item.knownInfo?.supportsCustomStats ?? !item.hasQuantity
        _hasLevelEdit = State(initialValue: custom && (item.itemLevel != nil || item.hasStatsRecord))
        _qualityTier = State(initialValue: item.qualityTier ?? .common)
        _hasQualityEdit = State(initialValue: custom && (item.qualityTier != nil || !item.hasQuantity))
        _plusLevel = State(initialValue: item.isItemPlus)
        _isQuestItem = State(initialValue: item.isQuestItem)
        _isNotUnequippable = State(initialValue: item.isNotUnequippable)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayName(for: state.appLanguage))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(CyberTheme.cyberYellow)
                    HStack(spacing: 8) {
                        if let zh = item.knownInfo?.chineseName, let en = item.knownInfo?.englishName, zh != en {
                            Text("\(zh) / \(en)")
                                .font(.caption)
                                .foregroundStyle(CyberTheme.textSecondary)
                        }
                        FieldBadge(text: "Node #\(item.id)")
                    }
                    Text(item.tweakIDDisplay)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(CyberTheme.textSecondary)
                        .textSelection(.enabled)
                }
                Spacer()
                Button("取消") { dismiss() }
            }

            if item.hasQuantity {
                VStack(alignment: .leading, spacing: 8) {
                    Text("数量 (Quantity)")
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 10) {
                        TextField("1", value: $quantity, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 15, design: .monospaced))
                            .frame(width: 120)
                        Stepper("", value: $quantity, in: 1...999_999_999)
                            .labelsHidden()
                        Spacer()
                        Button("+100") { quantity += 100 }.buttonStyle(.bordered).controlSize(.small)
                        Button("+1000") { quantity += 1000 }.buttonStyle(.bordered).controlSize(.small)
                    }
                }
                .cyberCard()
            }

            if supportsCustomStats {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("等级与品质 (Level & Quality Tier)")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button("一键 Tier 5++ Lv.60") {
                            hasLevelEdit = true
                            hasQualityEdit = true
                            level = 60
                            qualityTier = .legendary
                            plusLevel = 2
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(CyberTheme.cyberYellow)
                    }

                    HStack {
                        Toggle("调整物品等级 (ItemLevel)", isOn: $hasLevelEdit)
                        Spacer()
                        TextField("50", value: $level, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 75)
                            .disabled(!hasLevelEdit)
                        Stepper("", value: $level, in: 1...60)
                            .labelsHidden()
                            .disabled(!hasLevelEdit)
                    }

                    HStack {
                        Toggle("调整品质阶位 (Quality)", isOn: $hasQualityEdit)
                        Spacer()
                        Picker("品质", selection: $qualityTier) {
                            ForEach(ItemQualityTier.allCases) { t in
                                Text(t.localizedName(for: state.appLanguage)).tag(t)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 180)
                        .disabled(!hasQualityEdit)
                    }

                    HStack {
                        Text("强化后缀 (IsItemPlus)")
                            .foregroundStyle(CyberTheme.textSecondary)
                        Spacer()
                        Picker("强化", selection: $plusLevel) {
                            Text("标准").tag(0)
                            Text("+").tag(1)
                            Text("++").tag(2)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 160)
                        .disabled(!hasQualityEdit)
                    }
                }
                .cyberCard()
            } else if !item.hasQuantity {
                VStack(alignment: .leading, spacing: 6) {
                    Label("原生阶位装备（义体 / 快速破解 / 插件）", systemImage: "cpu")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CyberTheme.neonCyan)
                    Text("此类装备由 TweakDB 原生决定阶位；如之前误添加导致无法挂载，请点击下方「一键修复模型与插槽结构」。")
                        .font(.caption)
                        .foregroundStyle(CyberTheme.textSecondary)
                }
                .cyberCard()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("物品标志 (Item Flags)")
                    .font(.subheadline.weight(.semibold))
                Toggle("任务物品标记 (IsQuestItem · 防止误拆解但不可丢弃)", isOn: $isQuestItem)
                Toggle("不可卸下标记 (IsNotUnequippable)", isOn: $isNotUnequippable)
            }
            .cyberCard()

            // Repair CTA for extended items
            if !item.hasQuantity || item.knownInfo?.rawType == "Gadget" {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("修复透明模型 / 无法挂载问题")
                            .font(.caption.weight(.semibold))
                        Text("按 Patch 2.5 规范重建 ItemSlotPart 根节点、子配件 Seed 与清理冲突词条")
                            .font(.caption2)
                            .foregroundStyle(CyberTheme.textSecondary)
                    }
                    Spacer()
                    Button {
                        state.repairItem(nodeId: item.id)
                        dismiss()
                    } label: {
                        Label("一键修复模型与插槽结构", systemImage: "wrench.and.screwdriver.fill")
                    }
                    .buttonStyle(.bordered)
                    .tint(CyberTheme.neonCyan)
                }
                .cyberCard(accent: CyberTheme.neonCyan.opacity(0.35))
            }

            HStack {
                Button(role: .destructive) {
                    state.deleteItem(nodeId: item.id)
                    dismiss()
                } label: {
                    Label("删除该物品", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .tint(CyberTheme.crimson)

                Spacer()

                Button("应用修改") {
                    state.updateItem(
                        nodeId: item.id,
                        quantity: item.hasQuantity ? UInt32(max(1, min(quantity, 999_999_999))) : nil,
                        level: (supportsCustomStats && hasLevelEdit) ? level : nil,
                        qualityTier: (supportsCustomStats && hasQualityEdit) ? qualityTier : nil,
                        plusLevel: (supportsCustomStats && hasQualityEdit) ? plusLevel : item.isItemPlus,
                        isQuestItem: isQuestItem,
                        isNotUnequippable: isNotUnequippable
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(CyberTheme.cyberYellow)
                .foregroundStyle(.black)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .background(CyberTheme.background)
        .frame(width: 540)
    }
}
