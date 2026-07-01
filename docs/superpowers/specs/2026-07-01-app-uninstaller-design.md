# AppSweep 设计说明

## 目标

做一个独立 macOS App，用于卸载已安装应用，并识别当前用户目录里已经删除 App 后遗留的残留文件。

## 第一版范围

- 扫描 `/Applications` 和 `~/Applications` 中的 `.app`。
- 读取 App 名称、Bundle ID、路径和大小。
- 扫描用户目录下的常见残留位置：`Application Support`、`Caches`、`Preferences`、`Containers`、`Group Containers`、`Saved Application State`、`Logs`、`WebKit`、`HTTPStorages`、`Cookies`。
- 支持两类清理对象：已安装 App 卸载、孤儿残留清理。
- 删除动作统一使用系统废纸篓，不做永久删除。

## 明确不做

- 不扫描 `/Library` 系统级目录。
- 不请求管理员权限。
- 不清理系统 App、驱动、系统扩展、LaunchDaemon、Privileged Helper。
- 不自动静默删除，所有清理都需要用户确认。

## 架构

- `AppUninstallerCore`：纯 Foundation 逻辑，负责 App 扫描、残留匹配、孤儿残留分组、大小计算。该层可测试。
- `AppUninstaller`：AppKit 桌面界面，负责展示列表、勾选清理项、确认弹窗和移动到废纸篓。
- `scripts`：生成图标、打包 `.app`。

## 删除安全策略

第一版只移动到废纸篓。低风险项默认可选，高风险项展示风险标记但不做自动永久删除。用户可以从废纸篓恢复误删内容。

