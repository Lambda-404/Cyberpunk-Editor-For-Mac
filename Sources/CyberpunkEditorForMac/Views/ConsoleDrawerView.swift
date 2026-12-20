import SwiftUI
import AppKit
import CyberSaveCore

struct ConsoleDrawerView: View {
    @Bindable var state: AppState

    @State private var historyCursor: Int? = nil
    @State private var selectedSuggestionIndex: Int = 0
    @State private var suppressAutocomplete: Bool = false
    @State private var dragStartHeight: CGFloat? = nil
    @FocusState private var isInputFocused: Bool

    private var suggestions: [ConsoleSuggestion] {
        guard !suppressAutocomplete else { return [] }
        return ConsoleAutocomplete.suggestions(for: state.consoleInputDraft, language: state.appLanguage, limit: 8)
    }

    private var pendingStatementCount: Int {
        ConsoleCommandParser.splitStatements(state.consoleInputDraft).count
    }

    var body: some View {
        VStack(spacing: 0) {
            resizeHandle
            headerBar
            Divider().overlay(CyberTheme.border)

            ZStack(alignment: .bottomLeading) {
                logOutputArea

                if !suggestions.isEmpty {
                    autocompleteOverlay
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }

            Divider().overlay(CyberTheme.border)
            inputBar
        }
        .frame(height: state.consoleHeight)
        .background(Color(red: 0.045, green: 0.052, blue: 0.072))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(CyberTheme.neonCyan.opacity(0.45))
                .frame(height: 1)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isInputFocused = true
            }
        }
        .onChange(of: state.consoleInputDraft) { _, _ in
            suppressAutocomplete = false
            selectedSuggestionIndex = 0
        }
    }

    // MARK: - Resize Handle

    private var resizeHandle: some View {
        ZStack {
            Color.clear
            Capsule()
                .fill(Color.white.opacity(0.22))
                .frame(width: 44, height: 3)
        }
        .frame(height: 9)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                NSCursor.resizeUpDown.push()
            } else {
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(coordinateSpace: .global)
                .onChanged { value in
                    if dragStartHeight == nil {
                        dragStartHeight = state.consoleHeight
                    }
                    let base = dragStartHeight ?? state.consoleHeight
                    let proposed = base - value.translation.height
                    state.consoleHeight = min(560, max(175, proposed))
                }
                .onEnded { _ in
                    dragStartHeight = nil
                }
        )
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(CyberTheme.neonCyan)
                Text("CYBERCONSOLE")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                    .foregroundStyle(CyberTheme.neonCyan)
                FieldBadge(text: "CET / CLI", color: CyberTheme.cyberYellow)
            }

            Divider()
                .frame(height: 14)
                .overlay(CyberTheme.border)

            // Quick Preset Chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    quickChip(title: "+100万欧元", icon: "dollarsign.circle") {
                        runNow("Game.AddToInventory(\"Items.money\", 1000000)")
                    }
                    quickChip(title: "满级 60", icon: "star.fill") {
                        runNow("Game.SetLevel(\"Level\", 60, 1); Game.SetLevel(\"StreetCred\", 50, 1)")
                    }
                    quickChip(title: "异常修复", icon: "wrench.and.screwdriver") {
                        runNow("repair")
                    }
                    quickChip(title: "查 ID", icon: "magnifyingglass") {
                        state.consoleInputDraft = "search "
                        isInputFocused = true
                    }
                    quickChip(title: "状态", icon: "info.circle") {
                        runNow("status")
                    }
                    quickChip(title: "帮助", icon: "questionmark.circle") {
                        runNow("help")
                    }
                }
            }

            Spacer(minLength: 8)

            // Auto-Save Toggle
            HStack(spacing: 6) {
                Circle()
                    .fill(state.consoleAutoSave ? CyberTheme.emerald : CyberTheme.cyberYellow)
                    .frame(width: 7, height: 7)
                Toggle(isOn: $state.consoleAutoSave) {
                    Text("自动落盘")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(state.consoleAutoSave ? CyberTheme.textPrimary : CyberTheme.textSecondary)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .help("开启时，每次执行修改命令后会自动备份并覆盖写入 sav.dat；关闭则仅修改内存，需手动输入 save 或点击顶部保存。")
            }

            Button {
                state.clearConsoleLogs()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(CyberTheme.textSecondary)
            }
            .buttonStyle(.borderless)
            .help("清空控制台输出 (clear)")

            Button {
                state.isConsoleOpen = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CyberTheme.textSecondary)
            }
            .buttonStyle(.borderless)
            .help("关闭控制台 (⌘`)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(CyberTheme.surface)
    }

    private func quickChip(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(CyberTheme.surfaceElevated)
                    .overlay(Capsule().strokeBorder(CyberTheme.border, lineWidth: 0.8))
            )
            .foregroundStyle(CyberTheme.textPrimary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Log Output Area

    private var logOutputArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(state.consoleLogs) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            Text(entry.text)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(color(for: entry.kind))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if let insertCmd = entry.insertableCommand {
                                Button {
                                    state.consoleInputDraft = insertCmd
                                    suppressAutocomplete = true
                                    isInputFocused = true
                                } label: {
                                    Label("填入", systemImage: "arrow.turn.down.left")
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(
                                            Capsule()
                                                .fill(CyberTheme.neonCyan.opacity(0.14))
                                                .overlay(Capsule().strokeBorder(CyberTheme.neonCyan.opacity(0.4), lineWidth: 0.8))
                                        )
                                        .foregroundStyle(CyberTheme.neonCyan)
                                }
                                .buttonStyle(.plain)
                                .help("填入命令：\(insertCmd)")
                            }
                        }
                        .id(entry.id)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .onChange(of: state.consoleLogs.count) { _, _ in
                if let lastID = state.consoleLogs.last?.id {
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
            .onAppear {
                if let lastID = state.consoleLogs.last?.id {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
    }

    // MARK: - Autocomplete Overlay

    private var autocompleteOverlay: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { idx, item in
                let isSelected = idx == min(selectedSuggestionIndex, max(0, suggestions.count - 1))
                Button {
                    acceptSuggestion(item)
                } label: {
                    HStack(spacing: 10) {
                        Text(item.title)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(isSelected ? Color.black : CyberTheme.neonCyan)
                            .lineLimit(1)
                        Text(item.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(isSelected ? Color.black.opacity(0.75) : CyberTheme.textSecondary)
                            .lineLimit(1)
                        Spacer()
                        if isSelected {
                            Text("Tab 补全")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.black.opacity(0.7))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isSelected ? CyberTheme.cyberYellow : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .frame(maxWidth: 680)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(CyberTheme.surfaceElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(CyberTheme.neonCyan.opacity(0.35), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
        )
    }

    // MARK: - Input Bar

    private var inputBar: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("›")
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundStyle(CyberTheme.cyberYellow)

            TextField(
                "输入或批量粘贴 CET / CLI 命令（如 Game.AddToInventory(\"Items.Preset_Katana_Wakako\", 1) 或 add 白虎）...",
                text: $state.consoleInputDraft,
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, design: .monospaced))
            .foregroundStyle(CyberTheme.textPrimary)
            .lineLimit(1...5)
            .focused($isInputFocused)
            .onKeyPress(keys: [.return]) { press in
                if press.modifiers.contains(.shift) {
                    return .ignored
                }
                submitDraft()
                return .handled
            }
            .onKeyPress(keys: [.tab]) { _ in
                if !suggestions.isEmpty {
                    let idx = min(selectedSuggestionIndex, suggestions.count - 1)
                    acceptSuggestion(suggestions[idx])
                    return .handled
                }
                return .ignored
            }
            .onKeyPress(keys: [.escape]) { _ in
                if !suggestions.isEmpty {
                    suppressAutocomplete = true
                    return .handled
                }
                return .ignored
            }
            .onKeyPress(keys: [.upArrow]) { _ in
                if !suggestions.isEmpty {
                    selectedSuggestionIndex = (selectedSuggestionIndex - 1 + suggestions.count) % suggestions.count
                    return .handled
                }
                browseHistory(older: true)
                return .handled
            }
            .onKeyPress(keys: [.downArrow]) { _ in
                if !suggestions.isEmpty {
                    selectedSuggestionIndex = (selectedSuggestionIndex + 1) % suggestions.count
                    return .handled
                }
                browseHistory(older: false)
                return .handled
            }

            if pendingStatementCount > 1 {
                FieldBadge(text: "\(pendingStatementCount) 行批量", color: CyberTheme.cyberYellow)
            }

            Button {
                submitDraft()
            } label: {
                Text(pendingStatementCount > 1 ? "批量执行" : "执行")
                    .font(.system(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(state.consoleInputDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  ? CyberTheme.surfaceElevated
                                  : CyberTheme.cyberYellow)
                    )
                    .foregroundStyle(state.consoleInputDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                     ? CyberTheme.textSecondary
                                     : Color.black)
            }
            .buttonStyle(.plain)
            .disabled(state.consoleInputDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || state.isSaving)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(CyberTheme.surface)
    }

    // MARK: - Helpers

    private func submitDraft() {
        let input = state.consoleInputDraft
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        state.consoleInputDraft = ""
        historyCursor = nil
        suppressAutocomplete = true
        state.executeConsoleInput(input)
        isInputFocused = true
    }

    private func runNow(_ command: String) {
        state.executeConsoleInput(command)
        isInputFocused = true
    }

    private func acceptSuggestion(_ suggestion: ConsoleSuggestion) {
        state.consoleInputDraft = suggestion.completionText
        suppressAutocomplete = true
        isInputFocused = true
    }

    private func browseHistory(older: Bool) {
        guard !state.consoleHistory.isEmpty else { return }
        if older {
            if let cursor = historyCursor {
                historyCursor = max(0, cursor - 1)
            } else {
                historyCursor = state.consoleHistory.count - 1
            }
        } else {
            guard let cursor = historyCursor else { return }
            if cursor + 1 < state.consoleHistory.count {
                historyCursor = cursor + 1
            } else {
                historyCursor = nil
                state.consoleInputDraft = ""
                return
            }
        }
        if let idx = historyCursor, idx >= 0, idx < state.consoleHistory.count {
            state.consoleInputDraft = state.consoleHistory[idx]
            suppressAutocomplete = true
        }
    }

    private func color(for kind: ConsoleEntry.Kind) -> Color {
        switch kind {
        case .command: return CyberTheme.neonCyan
        case .success: return CyberTheme.emerald
        case .info: return CyberTheme.textPrimary.opacity(0.88)
        case .warning: return CyberTheme.cyberYellow
        case .error: return CyberTheme.crimson
        }
    }
}
