import SwiftUI
import CyberSaveCore

struct CharacterTabView: View {
    @Bindable var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !state.activeWarnings.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(state.activeWarnings, id: \.self) { warning in
                            Label(warning, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(CyberTheme.cyberYellow)
                        }
                    }
                    .cyberCard(accent: CyberTheme.cyberYellow.opacity(0.6))
                }

                // Section 1: Core Points
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("发展点数 (Development Points)")
                            .font(.headline)
                            .foregroundStyle(CyberTheme.textPrimary)
                        Spacer()
                        Text("安全修改未分配点数，进游戏自由加点")
                            .font(.caption)
                            .foregroundStyle(CyberTheme.textSecondary)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12)], spacing: 12) {
                        PointCardView(
                            title: "可用属性点",
                            badge: "AttributePoint · Attribute",
                            value: $state.attributePoints,
                            maxSuggested: 200,
                            onChange: { state.markDirty() }
                        )
                        PointCardView(
                            title: "可用专长点 (技能点)",
                            badge: "PerkPoint · Primary",
                            value: $state.perkPoints,
                            maxSuggested: 500,
                            onChange: { state.markDirty() }
                        )
                        PointCardView(
                            title: "Relic 专长点 (往日之影)",
                            badge: "RelicPoint · Espionage",
                            value: $state.relicPoints,
                            maxSuggested: 50,
                            onChange: { state.markDirty() }
                        )
                    }
                }

                // Section 2: Level & Street Cred
                VStack(alignment: .leading, spacing: 12) {
                    Text("角色等级与声望")
                        .font(.headline)
                        .foregroundStyle(CyberTheme.textPrimary)

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("角色等级")
                                    .font(.system(size: 14, weight: .semibold))
                                FieldBadge(text: "Level")
                                Spacer()
                                Text("常规上限 60")
                                    .font(.caption2)
                                    .foregroundStyle(CyberTheme.textSecondary)
                            }
                            HStack(spacing: 10) {
                                Text("等级")
                                    .foregroundStyle(CyberTheme.textSecondary)
                                TextField("1", value: $state.level, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 90)
                                    .onChange(of: state.level) { _, _ in state.markDirty() }
                                Stepper("", value: $state.level, in: 1...99)
                                    .labelsHidden()
                                    .onChange(of: state.level) { _, _ in state.markDirty() }
                                Spacer()
                                Text("经验:")
                                    .foregroundStyle(CyberTheme.textSecondary)
                                TextField("0", value: $state.levelExp, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 100)
                                    .onChange(of: state.levelExp) { _, _ in state.markDirty() }
                            }
                        }
                        .cyberCard()

                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("街头声望")
                                    .font(.system(size: 14, weight: .semibold))
                                FieldBadge(text: "StreetCred")
                                Spacer()
                                Text("常规上限 50")
                                    .font(.caption2)
                                    .foregroundStyle(CyberTheme.textSecondary)
                            }
                            HStack(spacing: 10) {
                                Text("声望")
                                    .foregroundStyle(CyberTheme.textSecondary)
                                TextField("1", value: $state.streetCred, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 90)
                                    .onChange(of: state.streetCred) { _, _ in state.markDirty() }
                                Stepper("", value: $state.streetCred, in: 1...99)
                                    .labelsHidden()
                                    .onChange(of: state.streetCred) { _, _ in state.markDirty() }
                                Spacer()
                                Text("经验:")
                                    .foregroundStyle(CyberTheme.textSecondary)
                                TextField("0", value: $state.streetCredExp, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 100)
                                    .onChange(of: state.streetCredExp) { _, _ in state.markDirty() }
                            }
                        }
                        .cyberCard()
                    }
                }

                // Section 3: Base Attributes (Locked by default)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("已分配基础属性 (Body / Reflexes / Tech / Int / Cool)")
                            .font(.headline)
                            .foregroundStyle(CyberTheme.textPrimary)
                        Spacer()
                        Toggle("解锁高风险编辑", isOn: $state.unlockBaseAttributes)
                            .toggleStyle(.switch)
                            .tint(CyberTheme.crimson)
                    }

                    if state.unlockBaseAttributes {
                        Label("警告：直接修改基础属性不会自动触发部分等级被动校验，建议优先修改上方的「可用属性点」。", systemImage: "exclamationmark.shield.fill")
                            .font(.caption)
                            .foregroundStyle(CyberTheme.crimson)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                        ForEach($state.baseAttributes) { $attr in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(attr.chineseLabel)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(attr.typeName)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(CyberTheme.textSecondary)
                                }
                                Spacer()
                                if state.unlockBaseAttributes {
                                    TextField("3", value: $attr.value, format: .number)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 60)
                                        .onChange(of: attr.value) { _, _ in state.markDirty() }
                                } else {
                                    Text("\(attr.value)")
                                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.neonCyan)
                                }
                            }
                            .cyberCard()
                        }
                    }
                }

                // Section 4: Proficiencies / Skills
                VStack(alignment: .leading, spacing: 12) {
                    Text("专精技能等级 (Proficiencies)")
                        .font(.headline)
                        .foregroundStyle(CyberTheme.textPrimary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                        ForEach(state.proficiencies.filter { $0.typeName != "Level" && $0.typeName != "StreetCred" }) { prof in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(prof.chineseLabel)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(prof.typeName)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(CyberTheme.textSecondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("Lv.\(prof.currentLevel)")
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CyberTheme.cyberYellow)
                                    Text("EXP \(prof.currentExp)")
                                        .font(.caption2)
                                        .foregroundStyle(CyberTheme.textSecondary)
                                }
                            }
                            .cyberCard()
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}

struct PointCardView: View {
    let title: String
    let badge: String
    @Binding var value: Int
    let maxSuggested: Int
    let onChange: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CyberTheme.textPrimary)
                Spacer()
                FieldBadge(text: badge, color: CyberTheme.neonCyan)
            }

            HStack(spacing: 10) {
                TextField("0", value: $value, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .frame(width: 100)
                    .onChange(of: value) { _, _ in onChange() }

                Stepper("", value: $value, in: 0...9999)
                    .labelsHidden()
                    .onChange(of: value) { _, _ in onChange() }

                Spacer()

                HStack(spacing: 6) {
                    ForEach([5, 15, 50], id: \.self) { delta in
                        Button("+\(delta)") {
                            value += delta
                            onChange()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(CyberTheme.cyberYellow)
                    }
                }
            }

            if value > maxSuggested {
                Text("当前数值较高（建议 ≤ \(maxSuggested)）")
                    .font(.caption2)
                    .foregroundStyle(CyberTheme.cyberYellow)
            }
        }
        .cyberCard(accent: CyberTheme.neonCyan.opacity(0.25))
    }
}
