# AppSweep 增量删除与左栏布局实现计划

> **面向 AI 代理的工作者：** 必需子技能：使用 superpowers:subagent-driven-development（推荐）或 superpowers:executing-plans 逐任务实现此计划。步骤使用复选框（`- [ ]`）语法来跟踪进度。

**目标：** 删除后局部更新列表，并完整展示左侧分组横条。

**架构：** 在 Core 中增加无副作用的删除结果归并器，由窗口控制器消费删除成功 URL。布局只调整左栏宽度和单元格滚动条避让，不改变右栏结构。

**技术栈：** Swift 5.9、AppKit、Swift Package Manager

---

### 任务 1：删除结果归并

**文件：**
- 创建：`Sources/AppUninstallerCore/CleanupDeletionReducer.swift`
- 修改：`Tests/AppUninstallerTests/TestRunner.swift`

- [x] 编写测试，验证成功项被移除、失败项保留、已删除 App 的剩余项转为残留。
- [x] 运行逻辑测试，确认因归并器缺失而失败。
- [x] 实现 `CleanupDeletionReducer.applying(succeededURLs:to:)`。
- [x] 运行逻辑测试，确认全部通过。

### 任务 2：窗口局部刷新与布局

**文件：**
- 修改：`Sources/AppUninstaller/MainWindowController.swift`

- [x] 将左栏宽度调整为 420pt，并为滚动条预留 24pt。
- [x] 删除后调用归并器刷新数据源，不调用 `scan()`。
- [x] 构建并更新本地 App；启动受当前系统自动化权限阻塞，交由用户直接打开验证。
