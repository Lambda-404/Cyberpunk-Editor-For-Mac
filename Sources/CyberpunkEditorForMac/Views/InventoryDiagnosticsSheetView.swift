import SwiftUI
import CyberSaveCore

struct InventoryDiagnosticsSheetView: View {
    @Bindable var state: AppState
    @Environment(\.dismiss) private var dismiss

    private var repairableCount: Int {
        state.inventoryIssues.filter(\.isRepairable).count
    }

    private var unrepairableCount: Int {
        state.inventoryIssues.filter { !$0.isRepairable }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(state.appLanguage.effectiveLanguage == .english ? "Save Inventory Auto-Scanner & Batch Repair" : "存档背包自动检索与批量修复")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(CyberTheme.cyberYellow)
                    Text("自动检测存档中透明武器（根模型缺失）、异常义体/快速破解插槽以及冲突的 StatsSystem 词条")
                        .font(.caption)
                        .foregroundStyle(CyberTheme.textSecondary)
                }
                Spacer()
                Button {
                    state.refreshInventoryDiagnostics()
                } label: {
                    Label("重新扫描", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)

                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)
            .background(CyberTheme.surface)

            Divider().overlay(CyberTheme.border)

            // Summary Banner
            HStack(spacing: 12) {
                FieldBadge(text: "已扫描随身背包/储藏处", color: CyberTheme.neonCyan)
                FieldBadge(text: "可批量修复: \(repairableCount) 项", color: repairableCount > 0 ? .orange : CyberTheme.emerald)
                if unrepairableCount > 0 {
                    FieldBadge(text: "无模型 NPC/基础物品: \(unrepairableCount) 项", color: CyberTheme.crimson)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(CyberTheme.background)

            Divider().overlay(CyberTheme.border)

            if state.inventoryIssues.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(CyberTheme.emerald)
                    Text("存档背包全部正常！")
                        .font(.headline)
                    Text("未检测到根模型缺失、冲突 StatsSystem 词条或损坏的义体/快速破解插槽。")
                        .font(.caption)
                        .foregroundStyle(CyberTheme.textSecondary)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(state.inventoryIssues) { diag in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 7) {
                                        Text(diag.item.displayName(for: state.appLanguage))
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(CyberTheme.textPrimary)

                                        FieldBadge(text: diag.item.category(for: state.appLanguage), color: CyberTheme.neonCyan)

                                        FieldBadge(
                                            text: diag.item.subInventoryId == 1 ? "随身背包" : "储藏处",
                                            color: diag.item.subInventoryId == 1 ? CyberTheme.emerald : .orange
                                        )

                                        FieldBadge(text: "Node #\(diag.item.id)", color: .gray)
                                    }

                                    Text(diag.item.tweakIDDisplay)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(CyberTheme.textSecondary)

                                    HStack(spacing: 6) {
                                        ForEach(diag.reasons, id: \.self) { r in
                                            Label(r, systemImage: diag.isRepairable ? "exclamationmark.triangle.fill" : "xmark.octagon.fill")
                                                .font(.caption2)
                                                .foregroundStyle(diag.isRepairable ? .orange : CyberTheme.crimson)
                                        }
                                    }
                                }

                                Spacer()

                                if diag.isRepairable {
                                    Button {
                                        state.repairItem(nodeId: diag.item.id)
                                    } label: {
                                        Label("修复", systemImage: "wrench.and.screwdriver")
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(CyberTheme.neonCyan)
                                } else {
                                    Button(role: .destructive) {
                                        state.deleteItem(nodeId: diag.item.id)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(CyberTheme.crimson)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(CyberTheme.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .strokeBorder(diag.isRepairable ? Color.orange.opacity(0.35) : CyberTheme.crimson.opacity(0.35), lineWidth: 1)
                                    )
                            )
                        }
                    }
                    .padding(16)
                }
            }

            Divider().overlay(CyberTheme.border)

            // Footer Actions
            HStack(spacing: 12) {
                if unrepairableCount > 0 {
                    Button(role: .destructive) {
                        state.deleteAllUnrepairableItems()
                    } label: {
                        Label("清理全部不可修复物品 (\(unrepairableCount))", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .tint(CyberTheme.crimson)
                }

                Spacer()

                Button {
                    state.batchRepairAllIssues()
                } label: {
                    Label("一键批量修复全部 (\(repairableCount) 项)", systemImage: "wrench.and.screwdriver.fill")
                        .font(.system(size: 13, weight: .bold))
                }
                .buttonStyle(.borderedProminent)
                .tint(CyberTheme.cyberYellow)
                .foregroundStyle(.black)
                .disabled(repairableCount == 0)
            }
            .padding(16)
            .background(CyberTheme.surface)
        }
        .background(CyberTheme.background)
        .frame(width: 820, height: 580)
        .onAppear {
            state.refreshInventoryDiagnostics()
        }
    }
}
