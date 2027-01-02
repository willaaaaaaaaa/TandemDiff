# TandemDiff

> 并排比较本地 APFS 文件夹与文本文件，逐段挑选并合入你想保留的改动。

[English](README.md) · **简体中文** · [安装](#安装) · [核心特性](#核心特性) · [安全与隐私](#安全与隐私) · [从源码构建](#从源码构建) · [Releases](https://github.com/willaaaaaaaaa/TandemDiff/releases) · [更新日志](CHANGELOG.md)

[![Latest release](https://img.shields.io/github/v/release/willaaaaaaaaa/TandemDiff?style=flat-square&color=175653)](https://github.com/willaaaaaaaaa/TandemDiff/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0a0a0c?style=flat-square)](docs/design/compatibility.md)
[![Universal Binary](https://img.shields.io/badge/arch-arm64_%7C_x86__64-1f2937?style=flat-square)](docs/design/compatibility.md)
[![Swift 5.10](https://img.shields.io/badge/Swift-5.10-f05138?style=flat-square)](Package.swift)
[![Zero Dependencies](https://img.shields.io/badge/dependencies-0-16a34a?style=flat-square)](Package.swift)
[![Homebrew](https://img.shields.io/badge/brew-willaaaaaaaaa%2Ftap%2Ftandemdiff-d97706?style=flat-square)](https://github.com/willaaaaaaaaa/homebrew-tap)
[![License: MIT](https://img.shields.io/badge/license-MIT-2563eb?style=flat-square)](LICENSE)

<p align="left"><img src="assets/TandemDiff.png" alt="TandemDiff 应用图标" width="84" /></p>

TandemDiff 是一款基于 Swift 5.10 编写、零外部 Swift 包依赖的原生 macOS 14+ 应用，用于本地 APFS 文件夹与文本文件的双向比较和选择性编辑。你可以先定位磁盘上的文件变动，再并排打开成对文本文件查看行内字符差异，按差异段双向合入内容，并独立保存任意一侧。

**适用范围与非目标。** TandemDiff 专注于本地 APFS 文件夹与 UTF-8 或带 BOM 的 UTF-16 文本文件的双向比较、选择性编辑，以及符合条件文本文件的整文件复制。二进制差异比较、压缩包内容检查、目录镜像或删除、远程路径、网络挂载卷、云托管目录以及三方合并均不在范围内。

![TandemDiff 主页，左侧选中了发布检查会话，右侧提供文件夹比较与文本比较入口](assets/screenshots/home.png)

## 为什么选择 TandemDiff

- **逐字节流式比较，不轻信时间戳与大小。** 文件夹比较直接对磁盘上的符合条件文本文件做流式逐字节比对直至 EOF，不依赖文件大小、修改时间或摘要，也无需将整棵目录树载入编辑器内存。
- **逐段选择性合入与双侧独立保存。** 文本比较采用确定性逻辑行对齐，在每个差异段和空白对齐处提供双向复制箭头，两侧各自保留撤销历史，并按各自的编码和换行符独立保存。
- **先预览再复核的目录复制与元数据保留。** 每次文件夹复制前都会展示相对于两侧根目录的目标路径、新建、替换与跳过清单，写入前再次核对源与目标状态，并在原子替换时保留目标文件的 POSIX 权限、标志位、ACL 和扩展属性。
- **原生 AppKit 编辑器与零外部依赖。** SwiftUI 负责工作区与目录表格，原生 AppKit 文本视图负责输入法组合、字素边界行内高亮，单侧支持最大 16 MiB 与 20 万逻辑行，全程仅依赖 Apple 系统框架。
- **严格的本地 APFS 边界与安静默认行为。** 打开、恢复和写入路径仅接受本地 APFS 卷，拒绝符号链接、网络挂载卷和云托管位置。默认不发起任何后台网络请求，仅在你手动触发或主动勾选自动检查更新时访问 GitHub Releases。

## 安装

### Homebrew 安装

通过自定义 Homebrew Tap（`willaaaaaaaaa/homebrew-tap`）安装和升级：

```sh
brew install --cask willaaaaaaaaa/tap/tandemdiff
brew upgrade --cask willaaaaaaaaa/tap/tandemdiff
```

在 Homebrew 7 及更高版本上，如果 Homebrew 提示确认第三方 Tap 信任，请先执行一次 `brew trust --cask willaaaaaaaaa/tap/tandemdiff`。Cask 会从 GitHub Releases 下载 Universal 通用压缩包并校验其 SHA-256 摘要。打 tag 发布时会通过 `.github/workflows/release.yml` 自动渲染并按配置同步 `Casks/tandemdiff.rb`（也可手动运行 `./script/render_homebrew_cask.sh`），完整流程及进入官方 `Homebrew/homebrew-cask` 的要求见[兼容性与分发说明](docs/design/compatibility.md#homebrew-cask-distribution)。

### 从 GitHub Releases 下载

要求 macOS 14.0（Sonoma）或更高版本，Universal 通用包同时包含 Apple silicon（`arm64`）与 Intel（`x86_64`）架构。

1. 从 [GitHub Releases](https://github.com/willaaaaaaaaa/TandemDiff/releases) 下载 `TandemDiff-<version>-universal-macos.zip` 与对应的 `TandemDiff-<version>-universal-macos.zip.sha256` 到同一目录。
2. 解压前校验 SHA-256 校验和：

```sh
shasum -a 256 -c TandemDiff-<version>-universal-macos.zip.sha256
```

3. 确认命令输出 `OK` 后解压压缩包，将 `TandemDiff.app` 移入 `/Applications` 并打开。

> **首次启动说明。** 经 Developer ID 签名并由 Apple 公证的正式版本可直接打开，不再弹出 Gatekeeper 开发者警告。对于较早期的 ad hoc 签名版本（如 `v0.2.0`）或本地未公证构建，若首次启动时 macOS 提示无法验证开发者，请前往**系统设置 → 隐私与安全性**，点击**仍要打开**并确认**打开**。若系统提示应用已损坏、包含恶意软件或将损坏你的电脑，请立即停止且不要打开。参考 [Apple 安全打开应用指南](https://support.apple.com/zh-cn/102445)。

### 从源码构建

本页的功能说明与截图对应当前源码树。若使用已打包版本，请查看对应版本的 [Release 说明](https://github.com/willaaaaaaaaa/TandemDiff/releases/latest)。从源码构建需要运行 macOS 14.0 或更高版本的 Mac，并安装 Xcode 与 macOS SDK（Swift 工具版本 5.10）。

```sh
git clone https://github.com/willaaaaaaaaa/TandemDiff.git
cd TandemDiff
swift test
./script/build_and_run.sh
```

`./script/build_and_run.sh` 会构建应用、安装到 `/Applications/TandemDiff.app`、移除当前仓库下之前构建的 `dist/TandemDiff.app` 并自动打开。若仅构建 Universal（`arm64` + `x86_64`）发布包到 `dist/TandemDiff.app` 而不改动 `/Applications`，执行：

```sh
./script/build_and_run.sh --universal --build-only
```

执行 `./script/build_and_run.sh --help` 可在不触发构建的情况下查看全部构建、签名、公证、打包（`--zip`）与运行选项；本地 Developer ID 签名与公证命令见[兼容性与分发说明](docs/design/compatibility.md#verify-a-build)。

## 核心特性

### 文件夹比较

- **单侧浏览与双侧目录对齐。** 在任意一侧输入目录即可直接浏览子目录并打开编辑文本文件；填入另一侧目录后按相对路径对齐，标注**相同**、**有差异**、**仅左侧**、**仅右侧**、**未比较**与**类型冲突**状态。
- **文件与文件夹独立名称筛选。** 打开**名称筛选**，可在**排除文件夹**中按行填写 `build` 等目录规则，在**排除文件**中填写 `*.log` 等文件规则。工具栏快速筛选同时支持 `-agents/` 等写法；开启**显示已排除项**后仅可只读查看。
- **按住 `⌘` 跨行配对比较。** 先点击一侧项目，再按住 `⌘` 点击另一侧任意项目，名称和所在行均无需相同。扫描进行中即可按回车、点**打开**或右键**比较所选文件**打开文本对；扫描完成后可右键选择**将两侧目录设为基点文件夹**。
- **带路径预览的定向文件复制。** 选中行后将鼠标移到来源侧并点击工具栏**复制**箭头，或通过旁边的菜单指定方向。确认前会按两侧根目录列出目标相对路径、新建、替换与跳过条目。
- **可控的扫描与刷新机制。** 点击**停止**可保留当前已显示的行，并在重新完成完整扫描前禁用复制。TandemDiff 自身写入且未改动内容的迟到通知会保持停止状态；若自动监控不可用，点击**刷新**即可重试。

![基准版本与发布版本的目录树并排展示，状态列标出相同、有差异、仅左侧和仅右侧的条目](assets/screenshots/folders.png)

### 文本比较与选择性编辑

- **确定性行对齐、概览条与字符详情。** 从目录直接打开差异文件即可查看对齐后的双侧文本、左侧差异概览条，以及选中差异行底部的逐字符差异对比。
- **按差异段合入与独立保存。** 点击差异段旁的箭头可将整段复制到对侧，点击空白对齐处的箭头会删除对侧对应行。合入后焦点自动移至目标窗格，可直接按 **⌘S** 保存，两侧各自维护撤销栈与保存按钮。
- **原地编码转换与显式 Unicode 行分隔符标记。** 支持无 BOM / 带 BOM 的 UTF-8 以及带 BOM 的 UTF-16LE / UTF-16BE。通过**文件 → 当前文件另存为…**选择原路径和新编码即可原地转换并沿用新编码。编辑器将 Unicode U+0085（NEXT LINE）、U+2028（LINE SEPARATOR）与 U+2029（PARAGRAPH SEPARATOR）分别显示为 `␤`、`↵`、`¶`，复制和保存时原样保留字符。
- **视图聚焦与空白草稿比较。** 支持切换**全部**、**差异**、**相同**视图与可调**上下文**行数，可临时隐藏大小写或空白次要差异而不影响磁盘字节结果，默认按 **Esc** 返回目录选中行。也可从主页打开空白**文本比较**直接粘贴片段比对。

![同一份 site.toml 的两个版本，显示行内高亮、新增设置和逐段复制箭头](assets/screenshots/files.png)

### 会话管理与原生设置

- **可复用的主页会话。** 将两个文件夹或两个文本文件拖入主页并确认左右顺序即可开始；保存为命名会话后会记住路径、筛选规则、目录展开与选中状态。重新打开命名文件夹比较时，会回到仍然存活的子编辑器窗口并同步写保护规则。
- **原生 macOS 设置窗口与双语界面。** 打开 **TandemDiff → 设置…** 使用原生偏好设置工具栏切换**通用**与**关于**标签页，支持简体中文与英文、跟随系统 / 浅色 / 深色外观免重启即时切换。
- **手动与可选自动更新检查。** 通过 **TandemDiff → 检查更新…** 或**设置 → 关于**按需检查 GitHub Releases，查看更新摘要、打开经校验的下载页面，或一键拷贝 `brew upgrade --cask willaaaaaaaaa/tap/tandemdiff`。24 小时自动检查默认关闭。

## 典型使用场景

| 使用场景 | 起始输入 | TandemDiff 的处理方式 |
| --- | --- | --- |
| 发布快照与基准目录核对 | 两个包含构建产物的本地项目目录 | 在**名称筛选**中排除 `build` 等目录，查看逐字节比对结果，预览相对路径后再复制确认过的文本文件。 |
| 挑拣配置或文档改动 | 两份出现分歧的 `.toml`、`.json` 或 Markdown 文件 | 从目录直接打开成对文件，通过行旁箭头逐段合入差异、直接编辑文本，并在目标侧按 **⌘S** 保存。 |
| 比较不同名文件或子目录 | 两侧名称或行位置不同的两个条目 | 先点一侧再按住 `⌘` 点另一侧，直接执行**比较所选文件**或**将两侧目录设为基点文件夹**。 |
| 原地转换文本编码 | 需要转为 UTF-8 的 UTF-16 或带 BOM 文本文件 | 选择**文件 → 当前文件另存为…**，选定原路径与目标编码，后续保存自动沿用新编码。 |
| 临时对比两段文本或日志 | 两段尚未落盘的剪贴板内容 | 从主页打开空白**文本比较**会话，分别粘贴到两侧查看字符差异，按需保存任一侧。 |

## 安全与隐私

- **零遥测，自动更新默认关闭。** TandemDiff 不收集任何使用数据，默认不发起任何后台网络请求。仅在你主动点击**检查更新…**或在**设置 → 关于**中勾选自动检查（`autoCheckForUpdates`，默认关闭，节流为每 24 小时最多一次）时向 `api.github.com/repos/willaaaaaaaaa/TandemDiff/releases/latest` 发起 HTTPS 请求，并将下载链接严格校验在 `github.com/willaaaaaaaaa/TandemDiff/` 下。
- **严格的本地 APFS 边界。** 打开、恢复与写入路径仅允许本地 APFS 卷上的常规文件与目录；符号链接、替身、文件包、压缩包、网络挂载卷与已识别的云托管目录均会被拒绝或保持不透明，不进行穿透遍历。
- **先预览再复核的目录复制屏障。** 文件夹复制必须经用户确认包含目标相对路径、替换与跳过清单的预览，并在写入前复核源与目标状态。已排除项目即便在界面中显示，也始终禁止复制与编辑。
- **目标目录暂存的原子写入与元数据保留。** 每次写入都在目标目录内暂存后原子安装，新建文件使用独占安装，覆盖写入保留目标文件的属主、属组、权限模式、标志位、ACL 及应用可写扩展属性。保存失败时保留内存中的未保存草稿；安装后校验失败会标记为**未验证**，不静默丢弃状态。
- **无需特殊 macOS 系统权限。** TandemDiff 不申请完全磁盘访问权限、辅助功能、屏幕录制、钥匙串访问或特权助手。保存的会话记录仅存于本机 Application Support 目录（`MarginDiff/sessions.json`）。

## 平台支持与验证状态

| 项目 | 状态 |
| --- | --- |
| 构建目标 | macOS 14.0（Sonoma）及以上；Universal 通用二进制（`arm64` 与 `x86_64`）；Swift 5.10；零外部依赖。 |
| 本机实测 | Apple silicon（`arm64`）、macOS 27.3（26C62）、Xcode 27.3 与 Swift 6.4.4。 |
| 自动化 CI | GitHub 托管的 `macos-15`（Apple silicon）与 `macos-26-intel`（Intel）运行 `swift test`；`macos-15` 同时构建并验证 Universal 应用包。 |
| 待验证环境 | Intel Mac 上的桌面交互，以及 TandemDiff 在 macOS 14 上的实际运行；欢迎反馈实测结果。 |
| 输入支持 | 本地 APFS 目录与常规文件。文本编辑器支持 UTF-8 与带 BOM 的 UTF-16，单侧上限 16 MiB 与 20 万逻辑行。成对二进制文件标为**未比较**。 |
| 界面支持 | 简体中文与英文，跟随系统、浅色与深色外观，可在 **TandemDiff → 设置…** 中切换。 |

## 文档导航

- [产品与技术设计](docs/design/product-design.md)。本地 APFS 策略、扫描、对齐、写入、会话、设置与更新检查。
- [验收用例](docs/design/acceptance.md)。可复现测试样例、边界条件与性能验收场景。
- [视觉样式规范](docs/design/visual-style.md)。外观配色令牌、控件规范、差异色板与图标设计。
- [兼容性与分发说明](docs/design/compatibility.md)。最低系统要求、Universal 构建校验、GitHub Releases 与 Homebrew Cask 分发。
- [开发指南](AGENTS.md)。源码模块职责、核心约束与测试构建命令。
- [安全策略](SECURITY.md)。安全漏洞私密上报渠道与受理范围。
- [更新日志](CHANGELOG.md)。按版本记录的发布历史。

## 参与贡献

报告比较问题时，请提供能复现问题的最小一次性示例文件对、预期与实际结果、macOS 版本及 Mac 芯片架构。源码模块与验证命令见[开发指南](AGENTS.md)，比较与写入契约见[产品与技术设计](docs/design/product-design.md)，可复现场景见[验收用例](docs/design/acceptance.md)。如需私密上报安全漏洞，请查看[安全策略](SECURITY.md)。

## 开源协议

TandemDiff 基于 [MIT 许可证](LICENSE)开源，涵盖全部源码与项目自有素材，包括为 TandemDiff 生成的[应用图标](assets/TandemDiff.png)以及 `assets/screenshots/` 截图中属于项目的部分。
