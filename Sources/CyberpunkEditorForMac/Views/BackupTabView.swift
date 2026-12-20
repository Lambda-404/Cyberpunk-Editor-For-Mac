import SwiftUI
import CyberSaveCore

struct BackupTabView: View {
    @Bindable var state: AppState
    @State private var confirmRecord: SaveBackupRecord?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("存档快照与一键回滚")
                        .font(.headline)
                        .foregroundStyle(CyberTheme.textPrimary)
                    Text("每次执行「保存覆盖」前都会自动在此建立完整快照，随时可一键还原。")
                        .font(.caption)
                        .foregroundStyle(CyberTheme.textSecondary)
                }
                Spacer()
                Button {
                    state.createManualBackup()
                } label: {
                    Label("立即创建手动备份", systemImage: "camera.aperture")
                }
                .buttonStyle(.borderedProminent)
                .tint(CyberTheme.neonCyan)
                .foregroundStyle(.black)
            }
            .cyberCard()
            .padding(.horizontal, 20)
            .padding(.top, 16)

            if state.backups.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "clock.badge.questionmark")
                            .font(.system(size: 32))
                            .foregroundStyle(CyberTheme.textSecondary)
                        Text("当前存档暂无备份记录")
                            .foregroundStyle(CyberTheme.textSecondary)
                        Text("点击右上角「立即创建手动备份」或执行一次「保存覆盖」即可生成快照")
                            .font(.caption)
                            .foregroundStyle(CyberTheme.textSecondary)
                    }
                    Spacer()
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(state.backups) { record in
                            HStack(spacing: 12) {
                                Image(systemName: "archivebox.fill")
                                    .font(.title3)
                                    .foregroundStyle(CyberTheme.cyberYellow)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(record.formattedDate)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(CyberTheme.textPrimary)
                                    Text("目录: \(record.timestampFolderName) · 大小: \(record.formattedSize)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(CyberTheme.textSecondary)
                                }

                                Spacer()

                                Button {
                                    state.revealBackupInFinder(record)
                                } label: {
                                    Label("访达", systemImage: "folder")
                                }
                                .buttonStyle(.bordered)

                                Button {
                                    confirmRecord = record
                                } label: {
                                    Label("回滚到此版本", systemImage: "arrow.uturn.backward.circle.fill")
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(CyberTheme.crimson)
                            }
                            .cyberCard()
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
        }
        .alert("确认回滚存档？", item: $confirmRecord) { record in
            Button("取消", role: .cancel) {}
            Button("确认回滚", role: .destructive) {
                state.rollback(to: record)
            }
        } message: { record in
            Text("将使用 \(record.formattedDate) 的快照替换当前存档目录中的所有文件。")
        }
    }
}

private extension View {
    func alert<Item: Identifiable>(
        _ title: String,
        item: Binding<Item?>,
        @ViewBuilder actions: (Item) -> some View,
        @ViewBuilder message: (Item) -> some View
    ) -> some View {
        alert(
            title,
            isPresented: Binding(
                get: { item.wrappedValue != nil },
                set: { if !$0 { item.wrappedValue = nil } }
            ),
            presenting: item.wrappedValue,
            actions: actions,
            message: message
        )
    }
}
