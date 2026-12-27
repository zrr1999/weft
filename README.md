<p align="center">
  <img src="brand/weft-icon.svg" alt="weft logo" width="128" height="128">
</p>

<h1 align="center">weft</h1>

<p align="center">
  面向开发者与本地 AI Agent 的原生 macOS / iPhone 浏览器。<br>
  <sub>A native macOS and iPhone browser built for developers and local AI agents.</sub>
</p>

<p align="center">
  <img src="docs/screenshots/weft-welcome.jpg" alt="weft macOS 欢迎界面（简体中文）" width="760">
</p>

weft 基于 Swift（AppKit / SwiftUI）与 Chromium 引擎打造，专为 **Apple silicon Mac** 与 **iPhone** 设计。它将本地 AI Agent 控制协议（MCP）、开发者工作流与多空间浏览整合在同一个原生外壳中：支持完整 Chrome 扩展生态、简体中文一等体验，并且零账号、零云端 AI，所有数据留在你自己的设备上。

## 核心能力

### 面向本地 AI Agent 的原生 MCP 控制

weft 原生内置 [Model Context Protocol（MCP）](docs/mcp.md)，让本机运行的 AI 编码与通用 Agent 直接复用你的浏览器、空间和已登录会话，而无需将页面内容交给浏览器侧的云端模型：

- **一键接入主流 Agent**：在 **设置 ▸ 高级** 中开启 **允许本地智能体控制 weft** 后，可直接写入 Claude Code、Claude Cowork、Codex、Cursor、T3 Code、Conductor、VS Code、Windsurf、Gemini CLI、LM Studio 的 MCP 配置。
- **并行与静默协作**：Agent 可操作后台标签页、最小化或被遮挡窗口，也能通过 `splitWith` 在分屏中与你并排工作，或开启独立无窗口页面处理登录态文件下载，不打断当前焦点。
- **可见且随时接管**：Agent 操作当前页面时，窗口底部会显示实时操作胶囊，页面内以平滑光标指示点击与滚动目标；随时按 <kbd>⌘</kbd> <kbd>.</kbd> 或点击 **接管** 立即断开该 Agent 会话。
- **明确的安全边界**：首次连接需要人工授权；私密窗口与小窗对 Agent 完全不可见；输入框内容与密码不会进入页面快照；读取历史记录与执行页面 JavaScript 默认关闭。

### 为开发者准备的工作流

- **动态文件夹与插件系统**：内置 **GitHub**（PR 列表及悬浮 CI 检查状态）、**GitLab**（MR）、**Jira**、**Azure DevOps** 与 **RSS** 动态文件夹，直接复用所在空间的登录 Cookie，无需配置额外 API Token；支持通过 ZIP 包安装自定义 JavaScript 插件，运行于隔离的 JavaScriptCore 沙盒中（[插件开发文档](docs/live-folder-plugins.md)）。
- **调试与扩展兼容**：采用 Chromium 引擎框架，站点兼容与 Chrome 扩展行为与 Chrome 保持一致；内置开发者模式（<kbd>⌃</kbd> <kbd>D</kbd>）、DevTools（<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>I</kbd>）、AppleScript 自动化及站点级 CSS/JS 定制（Boosts / Zap）。
- **多空间与键盘优先交互**：空间、收藏、固定标签、自动归档今日标签、分屏视图、小窗（Little Window）、Peek 预览、Air Traffic Control 链接路由与全局命令栏（<kbd>⌘</kbd> <kbd>T</kbd>，支持中英文命令混合检索，[查看中文命令栏](docs/screenshots/weft-zh-hans-command-bar.png)）。
- **同步窗口与本地空间版本恢复**：参考 Zen 的同机窗口同步，可将当前标签或分屏直接带入新窗口并共享侧栏；参考 Vivaldi 的会话快照，通过本机 SQLite 自动保留最近 7 天内最多 48 个空间版本，误清空或删除空间时可预览分屏结构并一键恢复为新空间。

### 用 Rill 选取网页元素

此功能需要同一开发团队签名的 weft 和 Rill 正式版。使用 weft 默认数据目录时，在 **设置 ▸ 高级 ▸ 截屏** 开启 **用 Rill 选取网页元素**。让普通网页保持在前台，把指针移到页面内，启动 Rill 截图并按 <kbd>Tab</kbd>。悬停可预选代码块等元素，按住 <kbd>⌥</kbd> 可选更小的元素。滚动可换位置，拖动可自由框选。点选或松开拖动后，在 Rill 中预览并决定是否复制或保存。按 <kbd>Esc</kbd> 取消。

联动默认关闭，独立于 MCP。weft 只把所选区域的可见像素交给本机的 Rill。无痕、内部页、小窗和分屏中未聚焦的页面不参与联动。weft 自带的 <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>2</kbd> 仍可单独使用。

### Apple 生态原生体验与简体中文优先

- **简体中文一等公民**：简体中文是 weft 优先支持的界面语言，Mac 与 iPhone 的所有新功能、小组件、分享扩展、Siri 短语与内置插件同步交付中英文，并支持在系统设置中为 weft 单独指定语言。
- **DRM 流媒体无缝播放**：Netflix、Disney+、Spotify、Prime Video 等受保护媒体自动切换至 Safari 的 WebKit + FairPlay 引擎播放；遇到 Widevine 失败的站点会自动带登录态迁移，其余页面继续留在 Chromium 中享受扩展生态（[受保护媒体说明](docs/protected-media.md)）。
- **端侧 Apple Intelligence**：Mac 端支持页面问答（Ask on Page）、即时链接（Instant Links）、整理标签与 5 秒预览；iPhone 端支持 Browse for Me 与摘要，全部依托设备本地模型运行。

### 同步窗口与空间版本

**空间 ▸ 在同步窗口中打开空间** 会让另一个窗口停在当前标签或分屏上。两个窗口共享侧栏和正在打开的页面，之后可以各自切换标签或空间。

**空间 ▸ 保存空间版本** 把当前空间记在这台 Mac 上。weft 还会在启动、每 30 分钟和退出时检查变化，并在清空「今天」或删除空间之前先保存一版。每个空间保留最近 7 天内最多 48 个不同版本。空白窗口和无痕窗口有自己的侧栏，不进入这段历史。

**空间 ▸ 恢复空间历史版本…** 先选择空间，版本按天分组。用 ↑ 和 ↓ 预览当时的标签与文件夹；分屏图显示各窗格大小，并标出当时的焦点窗格。**恢复为新空间** 按所选版本新建空间，删除过的空间也在同一个选择器里。副本保留原来的配置文件、文件夹和分屏。动态文件夹恢复成装着当时标签的普通文件夹。开启共享收藏时，保存的收藏出现在副本里一个固定的 **恢复的收藏** 文件夹中。清除浏览历史时，所选时间范围内的版本一并删除。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/weft-space-history-zh-hans-dark.png">
  <img src="docs/screenshots/weft-space-history-zh-hans.png" width="704" alt="简体中文的空间历史，显示已保存的分屏和当时的焦点窗格">
</picture>

## weft 与 Cra、Arc 的区别

Arc 将于 2026 年 12 月 22 日停止服务。面对同样源自这一生态的同类浏览器，weft 选择以**开发者与本地 Agent 工作流**为核心独立演进，而不是止步于对 Arc 的像素级复刻：

| 维度 | weft | Cra | Arc |
|---|---|---|---|
| **产品定位** | 面向开发者与本地 AI Agent 的原生工作空间浏览器 | 以 Arc 像素级复刻为核心的开源浏览器 | 原创侧栏工作空间浏览器（2026 年 12 月 22 日停服） |
| **界面语言** | **简体中文一等支持**，Mac 与 iPhone 同步交付中英文 | 以英文为主 | 以英文为主 |
| **本地 AI Agent（MCP）** | **核心能力**：本机 Unix Socket、一键配置主流编码 Agent、分屏协作与 <kbd>⌘</kbd><kbd>.</kbd> 接管 | 支持本地 MCP | 无原生支持 |
| **空间与窗口增强** | 在多空间基础上吸收现代交互：同机同步窗口，以及 7 天内最多 48 个本地空间版本 | 严格遵循 Arc 的空间与窗口模型 | 空间、分屏、Little Arc 与 Peek |
| **功能取舍** | **克制做减法**：移除独立白板（Easels），保留截图轻标注，聚焦网页与效率 | 保留白板并尽量对齐 Arc 细节 | 保留白板，已移除 Notes |
| **从 Arc 迁移** | 空间/凭证/扩展迁移，并支持按空间恢复 Chromium 历史、原生书签与 `Arc Data Export.md` | 侧重侧栏、密码、登录态与扩展迁移 | — |
| **账号与遥测** | 无账号、无云端 AI，默认不配置数据上报端点 | 无账号；发行版默认每日匿名签入上报，可选统计与崩溃报告 | 需要云账号并依赖云端同步 |
| **端侧 AI** | 仅使用设备本地 Apple Intelligence | 仅使用设备本地 Apple Intelligence | Arc Max（云端服务） |

## 从其他浏览器迁移

首次启动时可以导入数据。之后也可以打开 **weft ▸ 从其他浏览器导入…**。

- **Cra 和使用 Cra 目录的旧版 weft**　选择 **Cra**，勾选要复制的空间。收藏、固定标签、文件夹、分屏和普通标签会随空间一起复制。归档、部分偏好设置、浏览历史和 Chromium 书签可单独选择。密码和登录状态需要在导入向导中另行解锁。重启 weft 后，登录数据、历史和书签在对应的配置文件中生效。

- **Arc**：空间、固定标签、文件夹、收藏、归档、密码与登录态，并在重启后按所选空间将浏览历史与 Chromium 原生书签合并到对应配置文件；亦可通过 **书签或 Arc 导出文件** 直接导入 `Arc Data Export.md`。
- **Dia、Chrome、Brave、Edge、Opera、Opera GX、Vivaldi、Chromium、Helium**：标签、书签、历史、密码、登录态与扩展。
- **Zen 与 Firefox**：打开的标签、书签与历史，以及 Zen 的空间、Essentials 与固定标签。
- **Yab、Ardia、Phi、Crest**：空间、固定标签、文件夹、收藏以及对应的密码、登录态与扩展。
- **Safari**：通过 Safari「文件 ▸ 导出浏览数据」导出的书签、历史与密码。

导入会新建空间。同名空间会加上序号，重复导入也会新建空间。确认迁移结果前请保留原始数据。

## 常用快捷键

默认快捷键兼容 Arc 使用习惯，所有按键均可在 **设置 ▸ 快捷键** 中自定义并配置浏览器与网页的响应优先级：

| 快捷键 | 功能 |
|---|---|
| <kbd>⌘</kbd> <kbd>T</kbd> | 打开命令栏 / 新建标签 |
| <kbd>⌘</kbd> <kbd>L</kbd> | 编辑当前地址 |
| <kbd>⌘</kbd> <kbd>W</kbd> | 关闭 / 归档标签 |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>T</kbd> | 恢复上次关闭的标签 |
| <kbd>⌘</kbd> <kbd>D</kbd> | 固定或取消固定标签 |
| <kbd>⌘</kbd> <kbd>S</kbd> | 显示或隐藏侧边栏 |
| <kbd>⌃</kbd> <kbd>1</kbd>…<kbd>9</kbd> | 切换空间 |
| <kbd>⌘</kbd> <kbd>1</kbd>…<kbd>9</kbd> | 切换标签 |
| <kbd>⌃</kbd> <kbd>Tab</kbd> | 切换到最近使用的标签 |
| <kbd>⌃</kbd> <kbd>⇧</kbd> <kbd>=</kbd> | 新建分屏视图 |
| <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>N</kbd> | 新建小窗（Little Window） |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>N</kbd> | 新建无痕窗口 |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>C</kbd> | 复制当前链接（自动清除追踪参数） |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>K</kbd> | 清空「今天」标签 |
| <kbd>⌘</kbd> <kbd>Y</kbd> | 历史记录与归档 |
| <kbd>⌃</kbd> <kbd>D</kbd> | 切换开发者模式 |
| <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>I</kbd> | 打开 DevTools |
| <kbd>⌘</kbd> <kbd>.</kbd> | 立即接管正在操作页面的本地 Agent |

未保留的快捷键会优先交由网页响应（例如 Google Docs 中的 <kbd>⌘</kbd> <kbd>F</kbd>）。完整快捷键清单可在应用内 **设置 ▸ 快捷键** 查看。

## 隐私与安全

- **本地存储**　空间、标签与归档以 JSON 保存在本机。weft 使用独立的 `~/Library/Application Support/Weft` 目录和 `Weft Safe Storage` 钥匙串项目。原有的 `Cra` 目录仅作可选导入来源，导入后两边的数据各自保存。同步通过你自己的 iCloud 或本地同步文件夹完成。
- **数据上报与拦截**　weft 默认没有上报端点。手动配置接收地址后，可上报的数据及对应开关见[数据分享说明](docs/sharing.md)。内置拦截器覆盖超过 22,000 个广告与追踪域名，并支持隐藏 Cookie 同意横幅。
- **沙盒与加密**：网页运行于 Chromium 沙盒与站点隔离中，密码与 Cookie 使用 macOS 钥匙串密钥加密。如发现安全漏洞，请按 [SECURITY.md](SECURITY.md) 私密报告。

## iPhone 端

weft 提供独立的原生 iPhone / iPad 应用（UIKit + WebKit，要求 iOS 17+），包含主应用、桌面小组件与分享扩展，与 Mac 端同步空间与中英文界面，并在端侧 Apple Intelligence 上提供 Browse for Me 与网页摘要。源码位于 [`iOS/`](iOS)，架构与构建方式见 [docs/ios.md](docs/ios.md) 与 [docs/ios-parity.md](docs/ios-parity.md)。

## 从源码构建

Mac 端要求 **Apple silicon**、**macOS 14+** 与 **Xcode 16+**；iPhone 端要求 **Xcode 26** 及 iOS 平台支持（无需 Chromium）：

```sh
scripts/build.sh          # 首次运行自动拉取引擎，构建 build/weft.app
scripts/run.sh            # 按需构建并启动
scripts/dev.sh            # 开发循环：保存后自动构建并重启
scripts/ios.sh build      # 构建 iPhone 应用
```

浏览器引擎基于 Chrome 官方框架与 weft 桥接层（[docs/chromium-engine.md](docs/chromium-engine.md)）；默认构建脚本会自动下载固定版本的预编译引擎，如需从 Chromium 源码完整编译可运行 `scripts/build-chromium.sh`。项目代码结构、测试套件与贡献规范见 [CONTRIBUTING.md](CONTRIBUTING.md) 和 [docs/development.md](docs/development.md)。

## 开源许可与致谢

本项目采用 [MIT License](LICENSE) 开源。

weft 的早期代码库起始于 Victor Kildahl 的 [Cra 浏览器](https://github.com/VictorKildahl/cra/commit/b828c7be823ee03be659dc213533d561f07f7fcb)（初始导入贡献者名单见 [CONTRIBUTORS.md](CONTRIBUTORS.md)），目前作为独立项目持续演进与维护。第三方许可与声明位于 [应用素材](resources/licenses)、[原始图标作品](brand/arc-icons/LICENSE)、[Chromium 补丁](engine/chromium/patches/ungoogled/LICENSE) 与 [拦截列表](resources/blocklist/NOTICE.txt)。Arc 是 The Browser Company 的商标，weft 与 The Browser Company 无关。
