# AppSweep 实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 superpowers:subagent-driven-development（推荐）或 superpowers:executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 构建一个独立 macOS App，用于卸载已安装应用并清理用户目录中的 App 残留。

**架构：** 核心扫描逻辑放在 `AppUninstallerCore`，AppKit UI 只负责展示和调用清理动作。删除统一移动到系统废纸篓。

**技术栈：** Swift 5.9、Swift Package Manager、AppKit、Foundation。

---

### 任务 1：核心扫描模型

**文件：**
- 创建：`Sources/AppUninstallerCore/AppInventory.swift`
- 测试：`Tests/AppUninstallerTests/TestRunner.swift`

- [ ] 编写测试：创建临时 `.app`，验证扫描器读取名称、Bundle ID、路径和大小。
- [ ] 运行测试，预期因为 `InstalledApplicationScanner` 未定义而失败。
- [ ] 实现 `InstalledApplication`、`InstalledApplicationScanner` 和目录大小计算。
- [ ] 运行测试，预期通过。

### 任务 2：残留匹配

**文件：**
- 创建：`Sources/AppUninstallerCore/ResidueScanner.swift`
- 测试：`Tests/AppUninstallerTests/TestRunner.swift`

- [ ] 编写测试：创建 `Caches`、`Preferences`、`Application Support` 等残留，验证能按 Bundle ID 和 App 名称匹配。
- [ ] 运行测试，预期因为 `ResidueScanner` 未定义而失败。
- [ ] 实现 `ResidueItem`、`ResidueScanner.scanResidues(for:)`。
- [ ] 运行测试，预期通过。

### 任务 3：孤儿残留识别

**文件：**
- 修改：`Sources/AppUninstallerCore/ResidueScanner.swift`
- 测试：`Tests/AppUninstallerTests/TestRunner.swift`

- [ ] 编写测试：创建已安装 Bundle ID 和已删除 Bundle ID 的残留，验证只把未安装的 Bundle ID 分组为孤儿残留。
- [ ] 运行测试，预期失败。
- [ ] 实现 `OrphanResidueGroup` 和 `scanOrphanResidues(installedApplications:)`。
- [ ] 运行测试，预期通过。

### 任务 4：AppKit 桌面界面

**文件：**
- 创建：`Sources/AppUninstaller/AppUninstallerApp.swift`
- 创建：`Sources/AppUninstaller/MainWindowController.swift`
- 创建：`Sources/AppUninstaller/TrashDeletionService.swift`

- [ ] 实现普通桌面 App 生命周期。
- [ ] 实现左侧目标列表：已安装 App、孤儿残留。
- [ ] 实现右侧详情列表：App 本体和残留项。
- [ ] 实现“扫描”和“移到废纸篓”按钮。
- [ ] 删除前展示确认弹窗。

### 任务 5：资源与打包

**文件：**
- 创建：`Resources/Info.plist`
- 创建：`scripts/generate-app-icon.swift`
- 创建：`scripts/generate-app-icon.sh`
- 创建：`scripts/package-app.sh`

- [ ] 生成 App 图标。
- [ ] 打包 `dist/AppSweep.app`。
- [ ] 验证构建、测试和签名。

