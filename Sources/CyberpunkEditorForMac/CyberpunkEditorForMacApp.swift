import SwiftUI
import AppKit

@main
struct CyberpunkEditorForMacApp: App {
    @State private var appState = AppState()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("Cyberpunk Editor For Mac · 赛博朋克 2077 存档修改器") {
            ContentView(state: appState)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1120, minHeight: 740)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1240, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("刷新存档列表") {
                    appState.refreshSaves()
                }
                .keyboardShortcut("r", modifiers: [.command])

                Button("选择存档目录...") {
                    appState.chooseSavesFolder()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Divider()

                Button("切换控制台") {
                    appState.toggleConsole()
                }
                .keyboardShortcut("`", modifiers: [.command])

                Button("清空控制台日志") {
                    appState.clearConsoleLogs()
                }
                .keyboardShortcut("k", modifiers: [.command])
            }
        }
    }
}
