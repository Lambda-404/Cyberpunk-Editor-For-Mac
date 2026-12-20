import SwiftUI
import AppKit
import CyberSaveCore

struct ContentView: View {
    @Bindable var state: AppState
    @State private var confirmOverwrite = false

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detailArea
        }
        .background(CyberTheme.background)
        .alert("确认覆盖保存？", isPresented: $confirmOverwrite) {
            Button("取消", role: .cancel) {}
            Button("自动备份并保存", role: .destructive) {
                state.saveOverwriteWithBackup()
            }
        } message: {
            Text("系统会在修改前自动将当前存档完整备份至本地备份库，随后更新 sav.dat 与 metadata.9.json。")
        }
    }

    private var sidebar: some View {
        VStack(spacing: 10) {
            // Top Brand + Folder Picker
            HStack(spacing: 10) {
                CPEMLogoBadge(size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("CPEM")
                        .font(.system(size: 15, weight: .black, design: .monospaced))
                        .foregroundStyle(CyberTheme.cyberYellow)
                    Text("Cyberpunk Editor For Mac")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(CyberTheme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(action: { state.chooseSavesFolder() }) {
                    Image(systemName: "folder.badge.gearshape")
                        .foregroundStyle(CyberTheme.textSecondary)
                }
                .help("更改存档目录")
                .buttonStyle(.borderless)

                Button(action: { state.refreshSaves() }) {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(CyberTheme.textSecondary)
                }
                .help("刷新存档列表")
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            Rectangle()
                .fill(CyberTheme.accentRule)
                .frame(height: 1)
                .padding(.horizontal, 12)

            // Search
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(CyberTheme.textSecondary)
                TextField("搜索存档名称、出身或等级...", text: $state.saveSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(CyberTheme.surfaceElevated))
            .padding(.horizontal, 12)

            // Filter Pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(SaveCategory.allCases) { cat in
                        Button {
                            state.categoryFilter = cat
                        } label: {
                            Text(cat.rawValue)
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule().fill(state.categoryFilter == cat ? CyberTheme.cyberYellow : CyberTheme.surfaceElevated)
                                )
                                .foregroundStyle(state.categoryFilter == cat ? Color.black : CyberTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }

            // Save List
            if state.filteredSaves.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "externaldrive.badge.questionmark")
                        .font(.system(size: 28))
                        .foregroundStyle(CyberTheme.textSecondary)
                    Text("未找到存档")
                        .font(.headline)
                    Text(state.savesRootURL.path)
                        .font(.caption2)
                        .foregroundStyle(CyberTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Button("选择存档目录") {
                        state.chooseSavesFolder()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(CyberTheme.cyberYellow)
                    .foregroundStyle(.black)
                }
                Spacer()
            } else {
                List(state.filteredSaves, selection: Binding(
                    get: { state.selectedSaveID },
                    set: { if let id = $0 { state.loadSave(id: id) } }
                )) { save in
                    SaveRowView(save: save, isSelected: state.selectedSaveID == save.id)
                        .tag(save.id)
                        .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                        .listRowBackground(Color.clear)
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
            }
        }
        .background(CyberTheme.background)
        .navigationSplitViewColumnWidth(min: 280, ideal: 310, max: 360)
    }

    @ViewBuilder
    private var detailArea: some View {
        ZStack(alignment: .bottomTrailing) {
            CyberTheme.ambientBackground.ignoresSafeArea()

            if state.isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(CyberTheme.cyberYellow)
                    Text("正在解压并解析 sav.dat 节点树...")
                        .foregroundStyle(CyberTheme.textSecondary)
                }
            } else if let error = state.errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(CyberTheme.crimson)
                    Text(error)
                        .foregroundStyle(CyberTheme.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
            } else if let session = state.session {
                VStack(spacing: 0) {
                    headerBar(summary: session.summary)
                    Rectangle()
                        .fill(CyberTheme.accentRule)
                        .frame(height: 1)
                    tabBar
                    Divider().overlay(CyberTheme.border)

                    Group {
                        switch state.activeTab {
                        case .character:
                            CharacterTabView(state: state)
                        case .inventory:
                            InventoryTabView(state: state)
                        case .trainer:
                            TrainerTabView(state: state)
                        case .inspector:
                            NodeInspectorTabView(session: session, language: state.appLanguage)
                        case .backups:
                            BackupTabView(state: state)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if state.isConsoleOpen {
                        ConsoleDrawerView(state: state)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.18), value: state.isConsoleOpen)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "tray")
                        .font(.system(size: 36))
                        .foregroundStyle(CyberTheme.textSecondary)
                    Text("请从左侧选择一个赛博朋克 2077 存档")
                        .foregroundStyle(CyberTheme.textSecondary)
                }
            }

            if let toast = state.statusBanner {
                HStack(spacing: 8) {
                    Image(systemName: toast.isError ? "xmark.octagon.fill" : "checkmark.circle.fill")
                        .foregroundStyle(toast.isError ? CyberTheme.crimson : CyberTheme.emerald)
                    Text(toast.message)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CyberTheme.textPrimary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(CyberTheme.surfaceElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(toast.isError ? CyberTheme.crimson : CyberTheme.emerald, lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
                )
                .padding(20)
                .padding(.bottom, state.isConsoleOpen ? state.consoleHeight : 0)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.statusBanner?.message)
    }

    private func headerBar(summary: SaveSummary) -> some View {
        HStack(spacing: 14) {
            SaveThumbnailView(url: summary.screenshotURL)
                .frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(CyberTheme.border, lineWidth: 1))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(summary.name)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(CyberTheme.textPrimary)

                    if state.hasUnsavedEdits {
                        FieldBadge(text: "未保存修改", color: CyberTheme.cyberYellow)
                    }

                    if !summary.buildPatch.isEmpty {
                        FieldBadge(text: "Patch \(summary.buildPatch) · v\(summary.saveVersion)", color: CyberTheme.neonCyan)
                    }

                    if summary.isModded {
                        FieldBadge(text: "已加载 \(summary.modCount) Mod", color: .purple)
                    }
                }

                HStack(spacing: 14) {
                    Label(summary.chineseLifePath, systemImage: "figure.stand")
                    Label("Lv.\(state.level)", systemImage: "star.fill")
                    Label("声望 \(state.streetCred)", systemImage: "flame.fill")
                    Label(summary.formattedPlayTime, systemImage: "clock")
                    if !summary.timestampString.isEmpty {
                        Text(summary.timestampString)
                    }
                }
                .font(.caption)
                .foregroundStyle(CyberTheme.textSecondary)
            }

            Spacer()

            HStack(spacing: 10) {
                Button {
                    state.revealCurrentSaveInFinder()
                } label: {
                    Label("访达", systemImage: "folder")
                }
                .buttonStyle(.bordered)

                Button {
                    state.saveAsNewSlot()
                } label: {
                    Label("另存为新存档槽", systemImage: "plus.square.on.square")
                }
                .buttonStyle(.bordered)
                .tint(CyberTheme.neonCyan)
                .disabled(state.isSaving)

                Button {
                    confirmOverwrite = true
                } label: {
                    Label("保存覆盖 (自动备份)", systemImage: "square.and.arrow.down.fill")
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                .tint(CyberTheme.cyberYellow)
                .foregroundStyle(.black)
                .disabled(state.isSaving)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(CyberTheme.surface)
    }

    private var tabBar: some View {
        HStack(spacing: 6) {
            ForEach(EditorTab.allCases) { tab in
                Button {
                    state.activeTab = tab
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.systemImage)
                        Text(tab.title(for: state.appLanguage))
                    }
                    .font(.system(size: 13, weight: state.activeTab == tab ? .semibold : .regular))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(state.activeTab == tab ? CyberTheme.cyberYellow.opacity(0.16) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(state.activeTab == tab ? CyberTheme.cyberYellow.opacity(0.6) : Color.clear, lineWidth: 1)
                    )
                    .foregroundStyle(state.activeTab == tab ? CyberTheme.cyberYellow : CyberTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Button {
                state.toggleConsole()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "terminal.fill")
                    Text(state.appLanguage.effectiveLanguage == .english ? "Console" : "控制台")
                }
                .font(.system(size: 12.5, weight: state.isConsoleOpen ? .semibold : .medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(state.isConsoleOpen ? CyberTheme.neonCyan.opacity(0.18) : CyberTheme.surfaceElevated)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(state.isConsoleOpen ? CyberTheme.neonCyan.opacity(0.75) : CyberTheme.border, lineWidth: 1)
                )
                .foregroundStyle(state.isConsoleOpen ? CyberTheme.neonCyan : CyberTheme.textPrimary)
            }
            .buttonStyle(.plain)
            .help("展开/收起 CET & CLI 控制台 (⌘`)")

            HStack(spacing: 6) {
                Image(systemName: "globe")
                    .foregroundStyle(CyberTheme.neonCyan)
                    .font(.caption)
                Picker("物品语言", selection: $state.appLanguage) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.pickerTitle).tag(lang)
                    }
                }
                .labelsHidden()
                .frame(width: 112)
                .help("切换物品名称显示语言（跟随系统 / 简体中文 / English / 中英双语）")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(CyberTheme.surface.opacity(0.6))
    }
}

struct SaveRowView: View {
    let save: SaveSummary
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            SaveThumbnailView(url: save.screenshotURL)
                .frame(width: 64, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 3) {
                Text(save.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? CyberTheme.cyberYellow : CyberTheme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(save.chineseLifePath)
                    Text("·")
                    Text("Lv.\(save.level)")
                    Text("·")
                    Text(save.formattedPlayTime)
                }
                .font(.caption2)
                .foregroundStyle(CyberTheme.textSecondary)
                .lineLimit(1)
            }
            Spacer()
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? CyberTheme.cyberYellow.opacity(0.12) : CyberTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(isSelected ? CyberTheme.cyberYellow.opacity(0.5) : CyberTheme.border, lineWidth: 1)
                )
        )
    }
}

struct SaveThumbnailView: View {
    let url: URL?

    var body: some View {
        Group {
            if let url, let img = NSImage(contentsOf: url) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    CyberTheme.surfaceElevated
                    Image(systemName: "photo")
                        .foregroundStyle(CyberTheme.textSecondary)
                }
            }
        }
    }
}
