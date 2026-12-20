import SwiftUI
import CyberSaveCore

struct TrainerTabView: View {
    @Bindable var state: AppState

    private let presetColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private let statColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerBanner
                zeroCyberwareBanner
                presetsSection
                individualStatsSection
            }
            .padding(20)
        }
    }

    private var zeroCyberwareBanner: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill((state.zeroCyberwareCost ? CyberTheme.emerald : CyberTheme.neonCyan).opacity(0.16))
                    .frame(width: 42, height: 42)
                Image(systemName: "infinity.circle.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(state.zeroCyberwareCost ? CyberTheme.emerald : CyberTheme.neonCyan)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("突破 500 义体硬上限：义体零占用模式")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(CyberTheme.textPrimary)
                    FieldBadge(
                        text: state.zeroCyberwareCost ? "已开启 · HumanityAllocated × 0" : "HumanityAllocated × 0",
                        color: state.zeroCyberwareCost ? CyberTheme.emerald : CyberTheme.neonCyan
                    )
                }
                Text("2.0+ 原版引擎将义体容量硬顶锁死在 500；开启本开关后，已装备义体的容量占用乘数归零（始终显示 0 / 500），可全身无限制装满所有顶级 5++ 不朽义体。")
                    .font(.caption)
                    .foregroundStyle(CyberTheme.textSecondary)
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { state.zeroCyberwareCost },
                set: { state.setZeroCyberwareCost($0) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .tint(CyberTheme.emerald)
        }
        .cyberCard(accent: state.zeroCyberwareCost ? CyberTheme.emerald.opacity(0.6) : CyberTheme.neonCyan.opacity(0.35))
    }

    private var headerBanner: some View {
        HStack(spacing: 14) {
            Image(systemName: "bolt.shield.fill")
                .font(.system(size: 28))
                .foregroundStyle(CyberTheme.cyberYellow)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("Mac 版超级强化面板（免关 SIP · 永久生效）")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(CyberTheme.textPrimary)
                    FieldBadge(text: "StatsSystem · EntityID #1", color: CyberTheme.neonCyan)
                }
                Text("直接向主角 V 的存档属性系统写入原生 Additive 永久增益，无需注入进程、不触发闪退；点右上角「保存覆盖」后进游戏读档即生效，随时可一键还原。")
                    .font(.caption)
                    .foregroundStyle(CyberTheme.textSecondary)
            }

            Spacer()

            Button(role: .destructive) {
                state.resetAllPlayerStatBonuses()
            } label: {
                Label("一键清零强化", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(.bordered)
            .tint(CyberTheme.crimson)
            .help("清零除义体容量芯片外的全部永久强化加成，恢复原版手感")
        }
        .cyberCard(accent: CyberTheme.cyberYellow.opacity(0.35))
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("一键神装流派（风灵月影式预设）")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(CyberTheme.textPrimary)
                Spacer()
                Text("可叠加使用 · 自动保留原有义体容量芯片")
                    .font(.caption)
                    .foregroundStyle(CyberTheme.textSecondary)
            }

            LazyVGrid(columns: presetColumns, spacing: 12) {
                ForEach(PlayerTrainerService.presets) { preset in
                    let accent = accentColor(for: preset.accentHex)
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(accent.opacity(0.14))
                                .frame(width: 42, height: 42)
                            Image(systemName: preset.systemImage)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(accent)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(preset.title(for: state.appLanguage))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(CyberTheme.textPrimary)
                            Text(preset.subtitle(for: state.appLanguage))
                                .font(.caption)
                                .foregroundStyle(CyberTheme.textSecondary)
                                .lineLimit(2)
                        }

                        Spacer(minLength: 8)

                        Button {
                            state.applyTrainerPreset(preset)
                        } label: {
                            Text("一键开启")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(accent)
                                )
                                .foregroundStyle(preset.accentHex == "crimson" ? Color.white : Color.black)
                        }
                        .buttonStyle(.plain)
                    }
                    .cyberCard(accent: accent.opacity(0.35))
                }
            }
        }
    }

    private var individualStatsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("单项永久属性微调")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(CyberTheme.textPrimary)
                Spacer()
                Text("控制台快捷指令：boost ram 100 / boost hp 9999 / boost list")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(CyberTheme.neonCyan.opacity(0.85))
            }

            LazyVGrid(columns: statColumns, spacing: 12) {
                ForEach(PlayerTrainerService.descriptors) { desc in
                    StatBoostCard(
                        descriptor: desc,
                        language: state.appLanguage,
                        value: state.playerStatBonuses[desc.statName] ?? 0,
                        onUpdate: { newVal in
                            state.setPlayerStatBonus(statName: desc.statName, value: newVal)
                        }
                    )
                }
            }
        }
    }

    private func accentColor(for key: String) -> Color {
        switch key {
        case "cyan": return CyberTheme.neonCyan
        case "emerald": return CyberTheme.emerald
        case "crimson": return CyberTheme.crimson
        case "yellow": return CyberTheme.cyberYellow
        default: return CyberTheme.neonCyan
        }
    }
}

private struct StatBoostCard: View {
    let descriptor: PlayerStatBoostDescriptor
    let language: AppLanguage
    let value: Float
    let onUpdate: (Float) -> Void

    @State private var draftText: String = ""

    private var isActive: Bool {
        value > 0.001
    }

    private var formattedValue: String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(value))"
        }
        return String(format: "%.1f", value)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: descriptor.systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isActive ? CyberTheme.neonCyan : CyberTheme.textSecondary)
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(descriptor.localizedName(for: language))
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(CyberTheme.textPrimary)
                        FieldBadge(text: descriptor.statName, color: isActive ? CyberTheme.neonCyan : CyberTheme.textSecondary)
                    }
                    Text(descriptor.localizedDescription(for: language))
                        .font(.caption2)
                        .foregroundStyle(CyberTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                Text(isActive ? "+\(formattedValue)\(descriptor.unit.isEmpty ? "" : " \(descriptor.unit)")" : "未强化")
                    .font(.system(size: 13, weight: .heavy, design: .monospaced))
                    .foregroundStyle(isActive ? CyberTheme.emerald : CyberTheme.textSecondary)
            }

            HStack(spacing: 6) {
                Button {
                    onUpdate(0)
                } label: {
                    Text("归零")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isActive ? CyberTheme.surfaceElevated : CyberTheme.surfaceElevated.opacity(0.4))
                        )
                        .foregroundStyle(isActive ? CyberTheme.crimson : CyberTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .disabled(!isActive)

                ForEach(descriptor.quickValues, id: \.self) { qv in
                    let selected = abs(value - Float(qv)) < 0.01
                    Button {
                        onUpdate(Float(qv))
                    } label: {
                        Text("+\(qv)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(selected ? CyberTheme.cyberYellow : CyberTheme.surfaceElevated)
                            )
                            .foregroundStyle(selected ? Color.black : CyberTheme.textPrimary)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    TextField("数值", text: $draftText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, design: .monospaced))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 62)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(CyberTheme.background)
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(CyberTheme.border, lineWidth: 1))
                        )
                        .onSubmit { commitDraft() }

                    Button("设") {
                        commitDraft()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .cyberCard(accent: isActive ? CyberTheme.neonCyan.opacity(0.4) : CyberTheme.border)
        .onAppear { draftText = formattedValue }
        .onChange(of: value) { _, _ in
            draftText = formattedValue
        }
    }

    private func commitDraft() {
        let cleaned = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = Float(cleaned) else {
            draftText = formattedValue
            return
        }
        let clamped = max(0, min(Float(descriptor.maxValue), parsed))
        onUpdate(clamped)
    }
}
