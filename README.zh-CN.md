<div align="center">

<img src="assets/navi_fairy.png" alt="TodoNavi" width="96" />

# TodoNavi

**离线优先的 Windows / macOS 双平台桌面效率应用：共享 Liquid Glass 界面与任务数据逻辑，分别提供原生窗口、小组件或悬浮窗、音效，以及可选的 Navi AI 计划搭档。**

[English](README.md) · **简体中文**

<br />

<img src="docs/screenshots/todonavi-today-dark-zh.png" alt="TodoNavi 今日视图 — 暗色暖案炭黑磨砂背景与 Liquid Glass 界面" width="100%" />

</div>

> **非官方二次开发声明**：**TodoNavi** 基于开源项目 [2HIK4/Todorbit](https://github.com/2HIK4/Todorbit)（原作者：[Hussam Alkhatib](https://2hik4.github.io/)，MIT 协议）进行个人二次开发。本项目保持**离线优先**，完整兼容 SQLite **Schema 22** 与原生 Windows 桌面小组件；AI 助手**默认关闭、按需启用**，且已禁用上游自动更新。

---

## 实机界面预览

### ✨ Navi AI 助手 — 磨砂玻璃变更草案卡片与精灵伴飞
<img src="docs/screenshots/todonavi-navi-ai-dark-zh.png" alt="TodoNavi Navi AI 助手与磨砂草案确认卡片" width="100%" />

### 🗓️ 暖案浅主题 — 日历多天跨天横条与液态玻璃控件
<img src="docs/screenshots/todonavi-calendar-light-zh.png" alt="TodoNavi 浅色日历月视图" width="100%" />

---

## 核心亮点与 TodoNavi 专属增强

### ✨ Navi AI 计划搭档（可选，默认关闭）
- **双语人格与全工作区精灵动效**：Navi 平时栖息在侧边栏左上角品牌徽标旁；进入 AI 助手页面时会拖着星尘轨迹飞入输入框周围做真实 Z 轴遮挡的 3D 环绕飞行，回复流式输出时飞到最新消息旁轻舞，离开页面后自动飞回栖息位。
- **基于真实数据的只读查询**：回答计划与统计问题前先通过只读工具获取本地任务、日程、工作时段、分类、项目与可用时间，不编造任何日期或数据。
- **智能找空档与排工作时段**：支持按用户配置的可用时间查找不重叠空档（`find_free_slots`，当天起始时间自动向上取整到整 5 分钟），并可直接草拟工作时段（`draft_schedule_session`）；支持同一张草案中串联**「新建任务 + 立刻为其安排工作时段」**（`$temp_ref`），同时检测已有日历与同批次草案中的时间重叠并给出警告。
- **草案确认机制 + 完整一键撤销**：所有写操作都会先生成绑定 SHA-256 哈希的磨砂玻璃草案卡片，支持逐项勾选、写入前防并发脏数据校验（`updatedAt`）、高风险回收站操作的危险态单次显式确认、执行成功一次性勾画徽章，以及基于操作日志的一键**撤销**。
- **隐私与安全隔离**：支持 OpenAI 兼容 / DeepSeek 接口，API Key 存于系统凭据管理器（`flutter_secure_storage`）；未启用或应用锁定时零网络请求；所有用户任务文本均包裹在 `untrusted_user_content` 边界内防范提示词注入。

### 🪟 Liquid Glass 液态玻璃界面 & Windows 11 原生体验
- **Apple 风格液态玻璃交互**：全应用统一柔光描边玻璃按钮、水滴挤出与元球颈缩动效的弹出菜单与下拉选择框、侧边栏连续丝滑滑动的液态玻璃选中胶囊，以及带方向感的视图切换过渡。
- **离线预烘焙磨砂工作区背景**：按主题色板将双环境光源的高斯模糊光晕预烘焙为 `320×200` 离屏纹理复用，切换页面和缩放窗口零实时模糊开销；高对比度模式下自动回退为纯色背景。
- **Windows 11 一体化无边框标题栏**：通过 Win32 `WM_NCCALCSIZE` 与子窗口子类化将工作区自然延伸至顶部标题区，完整保留原生拖拽、8 方向缩放、双击最大化（严格裁剪在显示器工作区内），以及悬停最大化按钮触发 **Windows 11 贴靠布局（Snap Layouts）**。
- **中英双语 & 暖调主题**：完整的简体中文与英文界面本地化，内置「暖案浅 / 暖案炭黑」等精选色板，并支持色轮自定义与 JSON 主题导入导出。

### 🔊 原生 Win32 多声道音效系统
- **零外部依赖多音轨引擎**：直接基于 Win32 `winmm`（`waveOut`）实现，内置 23 个 16-bit PCM `.wav` 精灵与交互音效。
- **克制的声音编排**：高频日常点击保持安静，避免长期使用听觉疲劳；音效聚焦于任务完成、专注计时器、与 Navi 互动、AI 执行/撤销/报错，以及设置页试听，支持总开关与音量调节。

### 📋 离线优先核心效率能力（继承并增强自 Todorbit）
- **计划与执行分离**：独立管理任务计划日期与截止日期，通过专注计时器和工作时段追踪实际投入。
- **增强日历视图**：日 / 周 / 月视图支持多天任务单条跨天横条展示、固定日程、工作时段，以及可先预览再执行的**智能重排（Smart Reschedule）**。
- **完整生活与工作管理**：分类、项目、子任务、重复规则、习惯打卡、目标与里程碑、统计报表、已保存筛选视图、归档与可恢复回收站。
- **原生 Windows 桌面小组件**：内置 `.NET 10` 独立小组件（`TodoNaviWidget.exe`），支持快速添加、编辑、勾选完成和日历概览，主窗口关闭时仍可独立运行。
- **本地数据完全自主**：SQLite 本地数据库、受管备份、校验后恢复、以及 SQLite / JSON 导入导出。

---

## Windows / macOS 双平台支持

同一个仓库、同一个分支同时包含两个平台的实现。克隆后在对应系统安装开发环境并构建，无需修改源码或切换平台分支；程序运行时自动选择当前系统的实现。

| 平台 | 构建入口 | 原生实现 |
| --- | --- | --- |
| Windows | `./tools/build-windows-release.ps1` | 保留 Windows runner、Win32 音效与 .NET 桌面小组件 |
| macOS | `./tools/build-macos.sh` | AppKit 窗口与文件面板、AVFoundation 音效、NSPanel 悬浮窗 |

Flutter 界面、任务逻辑和 SQLite Schema 22 由两个平台共享。两个平台分别生成 Windows 应用和 Mac `.app`，各有独立的 GitHub Actions 检查；当前 Mac 构建已在本地验证，本次修改的 Windows 构建仍需在 Windows 或 GitHub CI 上复验。Mac 系统后台提醒暂未实现，其他差异见 [macOS 说明](docs/MACOS.md)。

跨系统迁移任务请使用应用的备份导出与恢复功能。平台自动选择不代表两台电脑的数据会自动同步。

## macOS 版本

已添加 macOS 主应用工程，支持 Command 快捷键、原生文件选择和音效。构建命令：`./tools/build-macos.sh`。运行产物为 `build/macos/Build/Products/Release/TodoNavi.app`。Mac 提供 AppKit 悬浮任务窗与日历窗、菜单栏入口和实时专注计时，关闭主窗口后可继续使用。系统后台通知暂未适配；详细环境、数据路径和功能边界见 [macOS 说明](docs/MACOS.md)。

## 从源码构建（Windows x64）

### 环境要求
- **Flutter SDK**（开启 Windows 桌面支持，当前基于 Flutter 3.50+ 验证）
- **Visual Studio 2022**（勾选「使用 C++ 的桌面开发」工作负载）
- **.NET 10 SDK**（用于构建原生桌面小组件 `TodoNaviWidget.exe`）
- 开启 **Windows 开发者模式**（Flutter 插件符号链接所需）

### 构建命令

```powershell
flutter pub get
flutter analyze
flutter test
./tools/build-windows-release.ps1
```

编译产物位于 `build\windows\x64\runner\Release`。分发或移动时请保留完整文件夹（包含 `TodoNavi.exe`、`TodoNaviWidget.exe`、各类 DLL、`data/` 目录与 `LICENSE`）。

---

## 数据目录与便携说明

- **安装版数据目录**：`%APPDATA%\TodoPilot\life_manager.sqlite`
- **便携版数据目录**：`%APPDATA%\TodoPilot\portable-<location-id>`（移动便携文件夹路径会映射到新的独立配置目录，移动前请先在 **设置 → 备份与云端** 导出备份）。
- **数据库兼容**：严格保持 SQLite **Schema 22**，与原生 Windows 桌面小组件完全互通。
- **PIN 锁说明**：可选 PIN 锁用于锁定应用界面并在锁定期间阻止 AI 读写工具运行，不会对底层 SQLite 文件做磁盘加密。

---

## 相关文档

- [AI 集成架构与工具映射](docs/AI_INTEGRATION_MAP.md)
- [开发环境与工具链说明](docs/DEVELOPMENT.md)
- [项目架构概览](docs/ARCHITECTURE.md)
- [主题与设计系统](docs/THEMING.md)
- [安装与便携版使用说明](docs/INSTALLATION.md)
- [测试指南](docs/TESTING.md)
- [开发进度日志](docs/PROGRESS.md)

---

## 致谢与开源协议

- **上游项目**：[2HIK4/Todorbit](https://github.com/2HIK4/Todorbit) —— 由 **[Hussam Alkhatib](https://2hik4.github.io/)** 创立与开发（原始创意、核心架构与主体功能）。
- **开源协议**：[MIT License](LICENSE)。第三方运行时与依赖声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
