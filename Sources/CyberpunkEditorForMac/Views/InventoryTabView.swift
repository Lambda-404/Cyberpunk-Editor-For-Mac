import SwiftUI
import CyberSaveCore

struct InventoryTabView: View {
    @Bindable var state: AppState
    @State private var searchText: String = ""
    @State private var selectedCategory: String = "__ALL__"
    @State private var onlyStackable: Bool = false
    @State private var onlyPlayerBag: Bool = false
    @State private var showAddSheet: Bool = false
    @State private var showDiagnosticsSheet: Bool = false
    @State private var editingItem: InventoryItemModel?
    @State private var itemPendingDelete: InventoryItemModel?

    private var availableCategories: [String] {
        let cats = Set(state.inventoryItems.map { $0.category(for: state.appLanguage) })
        return cats.sorted()
    }

    private var filteredIndices: [Int] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lang = state.appLanguage
        return state.inventoryItems.indices.filter { idx in
            let item = state.inventoryItems[idx]
            if onlyPlayerBag && item.subInventoryId != 1 { return false }
            if selectedCategory != "__ALL__" && item.category(for: lang) != selectedCategory { return false }
            if onlyStackable && !item.hasQuantity { return false }
            if q.isEmpty { return true }
            let zh = item.knownInfo?.chineseName?.lowercased() ?? ""
            let en = item.knownInfo?.englishName?.lowercased() ?? ""
            return item.displayName(for: lang).lowercased().contains(q)
                || zh.contains(q)
                || en.contains(q)
                || item.tweakIDDisplay.lowercased().contains(q)
                || item.category(for: lang).lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            // Eddies Quick Editor Card + Add Item CTA
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(state.appLanguage.effectiveLanguage == .english ? "Eurodollars (Eddies)" : "欧元 (Eddies)")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(CyberTheme.cyberYellow)
                        FieldBadge(text: "Items.money · 0xF5E188EC", color: CyberTheme.cyberYellow)
                    }
                    Text("游戏内通用货币，支持直接修改数值或一键增加")
                        .font(.caption)
                        .foregroundStyle(CyberTheme.textSecondary)
                }

                Spacer()

                HStack(spacing: 8) {
                    Text("€$")
                        .font(.system(size: 18, weight: .bold, design: .monospaced))
                        .foregroundStyle(CyberTheme.cyberYellow)
                    TextField("0", value: $state.eddies, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .frame(width: 130)
                        .onChange(of: state.eddies) { _, _ in state.markDirty() }

                    Button("+10万") {
                        state.eddies = min(state.eddies + 100_000, 999_999_999)
                        state.markDirty()
                    }
                    .buttonStyle(.bordered)
                    .tint(CyberTheme.cyberYellow)

                    Button("+100万") {
                        state.eddies = min(state.eddies + 1_000_000, 999_999_999)
                        state.markDirty()
                    }
                    .buttonStyle(.bordered)
                    .tint(CyberTheme.cyberYellow)

                    Divider().frame(height: 24)

                    Button {
                        state.refreshInventoryDiagnostics()
                        showDiagnosticsSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: state.inventoryIssues.isEmpty ? "checkmark.shield" : "wrench.and.screwdriver.fill")
                            Text(
                                state.inventoryIssues.isEmpty
                                    ? (state.appLanguage.effectiveLanguage == .english ? "Scan Items" : "自动检索修复")
                                    : (state.appLanguage.effectiveLanguage == .english ? "Fix \(state.inventoryIssues.count)" : "异常 \(state.inventoryIssues.count) · 批量修复")
                            )
                        }
                        .fontWeight(.semibold)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(state.inventoryIssues.isEmpty ? CyberTheme.surfaceElevated : .orange)
                    .foregroundStyle(state.inventoryIssues.isEmpty ? CyberTheme.textPrimary : .black)

                    Button {
                        showAddSheet = true
                    } label: {
                        Label(
                            state.appLanguage.effectiveLanguage == .english ? "Add Item" : "添加物品",
                            systemImage: "plus.circle.fill"
                        )
                        .fontWeight(.semibold)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(CyberTheme.neonCyan)
                    .foregroundStyle(.black)
                }
            }
            .cyberCard(accent: CyberTheme.cyberYellow.opacity(0.45))
            .padding(.horizontal, 20)
            .padding(.top, 16)

            // Filter Bar
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(CyberTheme.textSecondary)
                    TextField("搜索中/英文物品名、分类或 TweakDBID...", text: $searchText)
                        .textFieldStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(CyberTheme.surfaceElevated))

                Picker("分类", selection: $selectedCategory) {
                    Text(state.appLanguage.effectiveLanguage == .english ? "All Categories" : "全部分类")
                        .tag("__ALL__")
                    ForEach(availableCategories, id: \.self) { cat in
                        Text(cat).tag(cat)
                    }
                }
                .labelsHidden()
                .frame(width: 130)

                Toggle("仅看随身背包", isOn: $onlyPlayerBag)
                    .toggleStyle(.checkbox)

                Toggle("仅看堆叠物品", isOn: $onlyStackable)
                    .toggleStyle(.checkbox)

                if TweakDBDictionary.databaseCount > 0 {
                    FieldBadge(text: "Patch \(TweakDBDictionary.databaseVersion) · \(TweakDBDictionary.databaseCount) 项", color: CyberTheme.neonCyan)
                }

                Text("\(filteredIndices.count) / \(state.inventoryItems.count)")
                    .font(.caption)
                    .foregroundStyle(CyberTheme.textSecondary)
            }
            .padding(.horizontal, 20)

            // Inventory Table / List
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(filteredIndices, id: \.self) { idx in
                        InventoryItemRow(
                            item: $state.inventoryItems[idx],
                            language: state.appLanguage,
                            onInlineEdit: {
                                if state.inventoryItems[idx].isMoney, let qty = state.inventoryItems[idx].quantity {
                                    state.eddies = Int(qty)
                                }
                                state.markDirty()
                            },
                            onOpenEditor: {
                                editingItem = state.inventoryItems[idx]
                            },
                            onRequestDelete: {
                                itemPendingDelete = state.inventoryItems[idx]
                            }
                        )
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .onChange(of: state.appLanguage) { _, _ in
            selectedCategory = "__ALL__"
        }
        .sheet(isPresented: $showAddSheet) {
            AddItemSheetView(state: state)
        }
        .sheet(isPresented: $showDiagnosticsSheet) {
            InventoryDiagnosticsSheetView(state: state)
        }
        .sheet(item: $editingItem) { item in
            ItemEditorSheetView(state: state, item: item)
        }
        .alert("确认删除物品？", isPresented: Binding(
            get: { itemPendingDelete != nil },
            set: { if !$0 { itemPendingDelete = nil } }
        )) {
            Button("取消", role: .cancel) { itemPendingDelete = nil }
            Button("删除", role: .destructive) {
                if let target = itemPendingDelete {
                    state.deleteItem(nodeId: target.id)
                    itemPendingDelete = nil
                }
            }
        } message: {
            if let target = itemPendingDelete {
                Text("将从存档背包中移除「\(target.displayName(for: state.appLanguage))」(Node #\(target.id))。")
            }
        }
    }
}

struct InventoryItemRow: View {
    @Binding var item: InventoryItemModel
    let language: AppLanguage
    let onInlineEdit: () -> Void
    let onOpenEditor: () -> Void
    let onRequestDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(item.displayName(for: language))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(item.isMoney ? CyberTheme.cyberYellow : CyberTheme.textPrimary)

                    FieldBadge(text: item.category(for: language), color: item.hasQuantity ? CyberTheme.neonCyan : .gray)

                    if let tier = item.tierBadgeText {
                        FieldBadge(text: tier, color: tierColor(for: item.qualityTier))
                    }

                    if let lvl = item.itemLevel, lvl > 0 {
                        FieldBadge(text: "Lv.\(Int(lvl.rounded()))", color: CyberTheme.emerald)
                    }

                    if item.subInventoryId == 1_000_000 {
                        FieldBadge(text: "储藏处", color: .orange)
                    }

                    if item.isQuestItem {
                        FieldBadge(text: "任务", color: CyberTheme.crimson)
                    }
                    if item.isNotUnequippable {
                        FieldBadge(text: "锁定", color: CyberTheme.crimson)
                    }
                }

                Text("\(item.tweakIDDisplay)  ·  Seed: \(item.seed)  ·  Node #\(item.id)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(CyberTheme.textSecondary)
            }

            Spacer()

            // Inline Quantity editor when item has quantity
            if item.hasQuantity, let qty = item.quantity {
                HStack(spacing: 5) {
                    Text("数量")
                        .font(.caption)
                        .foregroundStyle(CyberTheme.textSecondary)
                    TextField("1", value: Binding(
                        get: { Int(qty) },
                        set: { newVal in
                            item.quantity = UInt32(max(1, min(newVal, 999_999_999)))
                            onInlineEdit()
                        }
                    ), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(width: 85)
                }
            }

            Button {
                onOpenEditor()
            } label: {
                Label(language.effectiveLanguage == .english ? "Edit" : "编辑", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(role: .destructive) {
                onRequestDelete()
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(CyberTheme.crimson.opacity(0.85))
            .help("删除此物品")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(CyberTheme.surface)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(CyberTheme.border, lineWidth: 1))
        )
    }

    private func tierColor(for tier: ItemQualityTier?) -> Color {
        switch tier {
        case .legendary: return .orange
        case .epic: return .purple
        case .rare: return CyberTheme.neonCyan
        case .uncommon: return CyberTheme.emerald
        default: return .gray
        }
    }
}
