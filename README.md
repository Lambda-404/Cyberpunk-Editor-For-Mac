<p align="center">
  <img src="Resources/AppIcon.png" alt="Cyberpunk Editor For Mac (CPEM)" width="144" height="144" />
</p>

<h1 align="center">Cyberpunk Editor For Mac (CPEM)</h1>

<p align="center">
  原生 macOS SwiftUI 编写的《赛博朋克 2077》存档修改器，面向 Patch 2.5 存档格式，支持中英双语界面。<br/>
  A native macOS SwiftUI save editor for <strong>Cyberpunk 2077 (Patch 2.5)</strong> with bilingual (Chinese / English) UI.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white" alt="Swift 5.9+" />
  <img src="https://img.shields.io/badge/Cyberpunk%202077-Patch%202.5-FCEE0A?labelColor=11141B" alt="Patch 2.5" />
  <img src="https://img.shields.io/badge/License-MITNC--1.0-00F0FF?labelColor=11141B" alt="License MITNC-1.0" />
</p>

---

## 功能特性 / Features

| 模块 | 说明 |
| --- | --- |
| **角色与点数** *(Character & Points)* | 查看与修改角色基础属性、等级、声望、技能与可用点数 |
| **金钱与背包** *(Money & Inventory)* | 编辑欧元（Eddies）、物品数量与品质；内置 Patch 2.5 双语数据库 `ItemDatabase25.json`；支持扫描与批量修复异常物品条目 |
| **超级强化** *(Super Trainer)* | 一键角色强化预设，支持安全回滚与往返保存 |
| **节点与字段搜索** *(Node & Field Search)* | 浏览与检索存档二进制容器及 `REDPackage` 内部节点树 |
| **备份与恢复** *(Backups & Rollback)* | 覆盖保存前自动备份，支持一键回滚与另存为新存档槽 |
| **内置控制台** *(Console Drawer)* | 兼容类 CET / CLI 命令语法、批量执行、注释与分号分隔、TweakDBID 自动补全（`⌘\`` 切换，`⌘K` 清空） |

---

## 安装与使用 / Installation

### 方式一：DMG 安装包（推荐）

从 [Releases](https://github.com/Lambda-404/Cyberpunk-Editor-For-Mac/releases) 下载 `Cyberpunk-Editor-For-Mac-1.0.0.dmg`，打开后将 **Cyberpunk Editor For Mac** 拖入 `Applications` 即可。

> **首次打开提示**：应用使用本地 ad-hoc 签名；若 macOS 提示“无法验证开发者”，请在 **系统设置 → 隐私与安全性** 中点击“仍要打开”，或在终端执行：
> ```bash
> xattr -cr "/Applications/Cyberpunk Editor For Mac.app"
> ```

### 方式二：从源码构建

**环境要求**：macOS 14.0+ · Swift 5.9+（Xcode 或 Xcode Command Line Tools）

```bash
# 编译并运行
swift build
swift run CyberpunkEditorForMac

# 打包为 .app（输出至 dist/Cyberpunk Editor For Mac.app）
chmod +x scripts/build_app.sh scripts/build_dmg.sh
./scripts/build_app.sh

# 打包为 .dmg（输出至 dist/Cyberpunk-Editor-For-Mac-1.0.0.dmg）
./scripts/build_dmg.sh
```

---

## 运行测试 / Tests

```bash
swift test
```

> 真实存档往返测试会自动选取本机 `~/Library/Application Support/CD Projekt Red/Cyberpunk 2077/Saves` 中的第一个有效存档（或通过环境变量 `CPEM_TEST_SAVE_DIR=/path/to/save` 指定）；若本机无存档，相关用例会自动跳过（`XCTSkip`）。

---

## 项目结构 / Project Structure

```text
.
├── Package.swift
├── Resources/
│   ├── AppIcon.png             # CPEM 应用图标原图 (1024×1024)
│   └── AppIcon.icns            # macOS .app 图标包
├── Sources/
│   ├── CyberSaveCore/          # 存档解析、LZ4 编解码、REDPackage、控制台引擎、备份管理
│   │   └── Resources/
│   │       └── ItemDatabase25.json
│   └── CyberpunkEditorForMac/  # SwiftUI 桌面端界面、设计系统与状态管理
│       └── Views/
├── Tests/
│   └── CyberSaveCoreTests/     # 单元测试（自动跳过缺失本地存档环境）
└── scripts/
    ├── build_app.sh            # Release 构建与 .app 打包脚本
    ├── build_dmg.sh            # DMG 安装包生成脚本
    └── update_item_db.py       # 生成/更新 ItemDatabase25.json 的辅助脚本
```

---

## 更新物品数据库（可选）

仓库已包含构建好的 `Sources/CyberSaveCore/Resources/ItemDatabase25.json`（约 1.7 MB），直接构建即可使用。如需重新生成：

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
- **CD PROJEKT RED / Cyberpunk 2077**：本地 Patch 2.5 游戏文件仅用于本地离线提取官方中英双语名称，仓库不包含任何游戏本体文件。

---

## 许可证 / License

本项目采用 **MIT + NO CLAUDE License (MITNC-1.0)**（`SPDX-License-Identifier: LicenseRef-MITNC-1.0`），详见 [LICENSE](LICENSE)。

---

## 免责声明 / Disclaimer

- 修改存档存在损坏风险，请在操作前务必保留原始存档备份。
- 本项目与 CD PROJEKT RED 无关，仅供个人学习与单机存档管理使用。
