<p align="center">
  <img src="Resources/AppIcon.png" alt="Cyberpunk Editor For Mac (CPEM)" width="144" height="144" />
</p>

<h1 align="center">Cyberpunk Editor For Mac (CPEM)</h1>

<p align="center">
  原生 macOS SwiftUI 编写的《赛博朋克 2077》（Cyberpunk 2077）存档修改器，面向 Patch 2.5 存档格式，支持中英双语界面。<br/>
  A native macOS SwiftUI save editor for <strong>Cyberpunk 2077 (Patch 2.5)</strong> with bilingual (Chinese / English) UI support.
</p>

---

## 功能特性 / Features

- **角色与点数 (Character & Points)**：查看与修改角色基础属性、等级、技能与可用点数。
- **金钱与背包 (Money & Inventory)**：
  - 编辑欧元（Eddies）与物品数量、品质等级。
  - 基于内置 Patch 2.5 双语物品数据库 `ItemDatabase25.json` 搜索与添加武器、义体、程序、耗材等。
  - 扫描并批量修复损坏或缺失部件的物品条目（Inventory Diagnostics）。
- **超级强化 (Super Trainer)**：提供一键角色强化预设，支持安全回滚与往返保存。
- **节点与字段搜索 (Node & Field Search)**：浏览与检索存档二进制容器及 `REDPackage` 内部节点数据。
- **备份与恢复 (Backups & Rollback)**：修改前自动/手动备份存档槽位，支持一键恢复与另存为新槽位。
- **内置控制台 (Console Drawer)**：支持类 CET / CLI 命令语法、批量执行、注释与分号分隔、TweakDBID 自动补全（快捷键 `⌘\`` 切换，`⌘K` 清空日志）。

---

## 环境要求 / Requirements

- macOS 14.0+ (Sonoma 及更高版本)
- Swift 5.9+（Xcode 或 Xcode Command Line Tools）

---

## 快速开始 / Quick Start

### 1. 构建并运行

```bash
swift build
swift run CyberpunkEditorForMac
```

### 2. 打包为 macOS `.app`

```bash
chmod +x scripts/build_app.sh
./scripts/build_app.sh
```

打包完成后，应用位于 `dist/Cyberpunk Editor For Mac.app`（已内嵌 `CPEM` 图标并完成本地 ad-hoc 签名）。

### 3. 运行测试

```bash
swift test
```

> 说明：部分与真实存档往返相关的测试会读取本机默认存档目录；若本机无对应存档，可按测试环境自行调整。

---

## 项目结构 / Project Structure

```text
.
├── Package.swift
├── Resources/
│   ├── AppIcon.png             # CPEM 应用图标原图
│   └── AppIcon.icns            # macOS .app 图标包
├── Sources/
│   ├── CyberSaveCore/          # 存档解析、LZ4 编解码、REDPackage、控制台引擎、备份管理
│   │   └── Resources/
│   │       └── ItemDatabase25.json
│   └── CyberpunkEditorForMac/  # SwiftUI 桌面端界面与状态管理
│       └── Views/
├── Tests/
│   └── CyberSaveCoreTests/     # 单元测试
└── scripts/
    ├── build_app.sh            # Release 构建与 .app 打包脚本
    └── update_item_db.py       # 生成/更新 ItemDatabase25.json 的辅助脚本
```

---

## 更新物品数据库（可选）

仓库已包含构建好的 `Sources/CyberSaveCore/Resources/ItemDatabase25.json`（约 1.7 MB），直接构建即可使用。

如需重新生成，可运行：

```bash
python3 scripts/update_item_db.py
```

脚本会拉取上游公开数据，并在本机存在 `scripts/.cache/tweakdbstr.kark`、解压工具 `ooz_decompress` 及 `/Applications/Cyberpunk 2077` 游戏资源时合并生成中英双语的 Patch 2.5 物品数据库。

---

## 致谢与引用项目 / Acknowledgements & References

本项目在数据结构、物品字典、解压算法及控制台交互设计上参考或使用了以下开源项目与资源：

- **[Deweh/CyberCAT-SimpleGUI](https://github.com/Deweh/CyberCAT-SimpleGUI)**：`scripts/update_item_db.py` 引用其 `DisplayNames.json`、`ItemClasses.json` 和 `Cyberware.json` 作为物品名称、分类、插槽及义体槽位的基础数据来源。
- **[WolvenKit/WolvenKit](https://github.com/WolvenKit/WolvenKit)**：使用其提供的 `tweakdbstr.kark` 字符串字典还原真实 `TweakDBID`。
- **[powzix/ooz](https://github.com/powzix/ooz)**：Oodle Kraken / Bitknit 解压缩实现，用于在本地编译 `ooz_decompress` 以解压 `tweakdbstr.kark` 与游戏 `.archive` 资源包。
- **[maximegmd/CyberEngineTweaks](https://github.com/maximegmd/CyberEngineTweaks)**：内置控制台抽屉（Console Drawer）兼容其常用的 CET 命令语法（如 `Game.AddToInventory(...)`）。
- **[LZ4](https://github.com/lz4/lz4)**：存档容器分块压缩格式参考，本项目在 `Sources/CyberSaveCore/LZ4Codec.swift` 中以纯 Swift 实现。
- **CD PROJEKT RED / Cyberpunk 2077**：本地 Patch 2.5 游戏文件（`lang_zh-cn_text.archive`、`lang_en_text.archive`、`tweakdb.bin`、`tweakdb_ep1.bin`）仅用于本地离线提取官方中英双语名称，仓库不包含任何游戏本体文件。

---

## 许可证 / License

本项目采用 **MIT + NO CLAUDE License (MITNC-1.0)**（`SPDX-License-Identifier: LicenseRef-MITNC-1.0`），详见 [LICENSE](LICENSE)。

---

## 免责声明 / Disclaimer

- 修改存档存在损坏风险，请在操作前务必保留原始存档备份。
- 本项目与 CD PROJEKT RED 无关，仅供个人学习与单机存档管理使用。
