import SwiftUI
import CyberSaveCore

struct NodeInspectorTabView: View {
    let session: SaveSession
    let language: AppLanguage

    @State private var query: String = ""
    @State private var selectedNodeId: Int?
    @State private var results: [NodeSearchResult] = []
    @State private var hexPreview: String = ""

    var body: some View {
        HSplitView {
            // Left: Search & Matching Nodes
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(CyberTheme.neonCyan)
                    TextField("输入关键字搜索节点或字段（如 Primary、devPoints、Quality、StreetCred）...", text: $query)
                        .textFieldStyle(.plain)
                        .onChange(of: query) { _, newValue in
                            results = session.searchNodesAndFields(query: newValue, language: language)
                        }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(CyberTheme.surfaceElevated))
                .padding(.horizontal, 14)
                .padding(.top, 14)

                HStack {
                    Text("快速定位：")
                        .font(.caption)
                        .foregroundStyle(CyberTheme.textSecondary)
                    ForEach(["devPoints", "Primary", "StreetCred", "Quality", "Items.money"], id: \.self) { tag in
                        Button(tag) {
                            query = tag
                            results = session.searchNodesAndFields(query: tag, language: language)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)

                List(results, selection: $selectedNodeId) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(item.nodeName)
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .foregroundStyle(CyberTheme.textPrimary)
                            Spacer()
                            FieldBadge(text: item.matchSource.rawValue, color: CyberTheme.neonCyan)
                        }
                        Text("\(item.detail) · \(ByteCountFormatter.string(fromByteCount: Int64(item.dataSize), countStyle: .binary))")
                            .font(.caption2)
                            .foregroundStyle(CyberTheme.textSecondary)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 4)
                    .tag(item.nodeId)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
            .frame(minWidth: 380)

            // Right: Node Inspector & Hex Preview
            VStack(alignment: .leading, spacing: 10) {
                if let nodeId = selectedNodeId, nodeId < session.container.nodes.count {
                    let node = session.container.nodes[nodeId]
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(node.name)
                                .font(.system(size: 16, weight: .bold, design: .monospaced))
                                .foregroundStyle(CyberTheme.cyberYellow)
                            Spacer()
                            FieldBadge(text: "Node #\(node.id)")
                        }
                        Text("虚拟偏移: 0x\(String(node.dataOffset, radix: 16).uppercased())  ·  大小: \(node.dataSize) bytes  ·  next: \(node.nextId)  ·  child: \(node.childId)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(CyberTheme.textSecondary)
                    }
                    .cyberCard()

                    Text("十六进制 / ASCII 预览（前 2048 字节）")
                        .font(.caption)
                        .foregroundStyle(CyberTheme.textSecondary)

                    ScrollView {
                        Text(hexPreview)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(CyberTheme.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .background(RoundedRectangle(cornerRadius: 10).fill(CyberTheme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(CyberTheme.border, lineWidth: 1))
                } else {
                    Spacer()
                    HStack {
                        Spacer()
                        Text("选择左侧任意节点或搜索结果以查看二进制详情")
                            .foregroundStyle(CyberTheme.textSecondary)
                        Spacer()
                    }
                    Spacer()
                }
            }
            .padding(14)
        }
        .onAppear {
            results = session.searchNodesAndFields(query: query, language: language)
        }
        .onChange(of: language) { _, newLang in
            results = session.searchNodesAndFields(query: query, language: newLang)
        }
        .onChange(of: selectedNodeId) { _, newId in
            guard let id = newId, let data = try? session.container.nodeData(for: id) else {
                hexPreview = ""
                return
            }
            hexPreview = formatHexDump(data.prefix(2048))
        }
    }

    private func formatHexDump(_ data: Data) -> String {
        var lines = [String]()
        let bytes = [UInt8](data)
        for offset in stride(from: 0, to: bytes.count, by: 16) {
            let chunk = bytes[offset..<min(offset + 16, bytes.count)]
            let hex = chunk.map { String(format: "%02X", $0) }.joined(separator: " ")
            let paddedHex = hex.padding(toLength: 47, withPad: " ", startingAt: 0)
            let ascii = chunk.map { ($0 >= 32 && $0 <= 126) ? String(UnicodeScalar($0)) : "." }.joined()
            lines.append(String(format: "%04X  %@  %@", offset, paddedHex, ascii))
        }
        return lines.joined(separator: "\n")
    }
}
