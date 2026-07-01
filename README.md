# AppSweep

一个 macOS 13+ 桌面工具，用于扫描已安装 App 和当前用户目录下的已删除 App 残留文件，并提供移动到废纸篓的清理流程。

## 功能

- 扫描 `/Applications` 和用户级应用目录中的已安装 App。
- 展示 App 图标、体积和相关残留文件。
- 单独区分「App」和「残留文件」结果。
- 支持搜索扫描结果。
- 支持批量选择残留文件并移动到废纸篓。
- 删除 App 后做增量更新，避免每次都完整重新扫描。
- 对 `com.apple`、系统组件、常见系统容器做更严格过滤，降低误删风险。

## 安全边界

AppSweep 默认只处理当前用户可访问范围内的应用和残留文件。删除动作使用移动到废纸篓，而不是直接永久删除。

系统组件、Apple 自带服务、当前仍安装 App 的容器和偏好文件会尽量排除。清理前仍建议检查路径，尤其是大型目录和不熟悉的 bundle identifier。

## 构建

```bash
cd AppUninstaller
./scripts/package-app.sh
```

生成文件：

```text
dist/AppSweep.app
```

如果本机 Command Line Tools 存在 Swift SDK 小版本不匹配问题，可以指定已安装 SDK：

```bash
APPSWEEP_SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk \
  ./scripts/package-app.sh
```

## 运行

```bash
open dist/AppSweep.app
```

## 自动化检查

逻辑测试：

```bash
swift run AppUninstallerLogicTests
```

发布构建：

```bash
swift build -c release
```

