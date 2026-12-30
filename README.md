# LumiBar

[English](README_EN.md) | 简体中文

免费开源（MIT）、100% 本地离线的纯原生 macOS 菜单栏图标管理与刘海屏聚合工具。与 [`pikecode/LumiShot`](https://github.com/pikecode/LumiShot)、[`pikecode/LumiRest`](https://github.com/pikecode/LumiRest) 共同组成 **Lumi 开源效率套件**。

## 核心特性

- **可视化「菜单栏布局」管理**：
  - 原生 macOS 侧边栏 + 分组卡片设置窗，实时列出全部菜单栏图标并自动友好化系统项名称与图标（如「声音」「输入法」「Wi-Fi」）。
  - 每行提供 **`常驻 | 隐藏 | 永久`** 三态彩色胶囊一键切换（支持顶部实时分区筛选与关键词过滤），并自动识别 macOS 锁定项（「控制中心」「时钟」）标注为「系统固定」。
  - 同时支持按住 `⌘` 在顶部菜单栏直接手动拖动排序。
- **刘海屏自适应毛玻璃聚合悬浮条（融合模式）**：
  - 自动检测刘海屏（`safeAreaInsets.top` / `auxiliaryTopLeftArea`），在刘海屏弹出原生毛玻璃聚合悬浮条，支持 **Dock 式零延迟悬停应用名提示**、点击转发（`AXPress` 优先 + 坐标回退）与右键一键「移回常驻显示区」。
  - 外接大屏默认「原位展开」，也可在「设置」中随时切换为「悬浮条」。
  - 点击外部桌面立刻收起，可选开启「光标移入菜单栏停留 0.3 秒自动展开」。
- **Raycast 风格全局搜索（`⌥⇧B`）**：
  - 键盘与鼠标双优先的毛玻璃搜索浮窗，支持应用名、Title、Bundle ID 与首字母缩写模糊匹配；带品牌蓝圆角选中胶囊、实时结果计数、键帽提示栏、空状态提示，支持回车或单击直达目标图标菜单。
- **极简原生右键菜单**：
  - 顶部带品牌图标与实时状态胶囊，仅保留「展开 / 收起」「全局搜索」「设置 (`⌘,`)」「退出 (`⌘Q`)」高频核心操作，所有偏好与布局配置统一收归设置窗（自动记忆上次停留标签页）。
- **菜单栏空间拯救：一键压缩图标间距**：
  - 提供 `默认` / `紧凑 (6pt)` / `超紧 (2pt)` 一键切换（读写系统全局 `NSStatusItemSpacing` / `NSStatusItemSelectionPadding`），让刘海屏多容纳 4–5 个图标。
- **克制、轻量、100% 离线**：
  - 纯 Swift + AppKit 零第三方依赖，常驻空闲 CPU `0.0%`、内存约 `17 MB`，支持 Apple Silicon 与 Intel Universal Binary。
  - 渐进式权限：未授屏幕录制时自动使用高清应用图标渲染悬浮条；未授辅助功能时仍可原生展开/收起与 `⌘` 手动拖动。

## 三区分区说明

| 分区 | 平时状态 | 左键点 LumiBar（或 `⌥⇧L`） | 适用场景 |
| --- | --- | --- | --- |
| **常驻** | 始终显示在菜单栏 | 始终显示 | 微信、企业微信、输入法等高频查看项 |
| **隐藏** | 收起隐藏 | **立即展开**（原位展开或弹出悬浮条） | 代理、远程、截图等偶尔点击的工具 |
| **永久** | 彻底隐藏 | **保持隐藏**（仅 `⌥`+左键、`⌥⇧H` 或 `⌥⇧B` 搜索时出现） | 常驻后台但几乎从不点击的图标 |

> **提示**：主「控制中心」与最右侧「时钟」受 macOS 系统限制不可拖动隐藏；若需精简控制中心子项，请在「系统设置 → 控制中心」中调整。另外请勿同时运行两款菜单栏管理工具（如 iBar / Bartender / Ice），以免分隔符互相推挤。

## 系统要求

- macOS 14.0 (Sonoma) 或更高版本（Apple Silicon & Intel Universal）

## 安装与构建

### 方式一：Homebrew 安装（推荐）
```bash
brew tap pikecode/tap
brew trust pikecode/tap
brew install --cask --no-quarantine pikecode/tap/lumibar

# 升级
brew upgrade --cask --no-quarantine pikecode/tap/lumibar
```
> 说明：免费开源版使用本地 ad-hoc 签名，附带 `--no-quarantine` 可跳过 macOS 隔离拦截提示。

### 方式二：下载 Release DMG
前往 [GitHub Releases](https://github.com/pikecode/LumiBar/releases) 下载 `LumiBar-<version>-universal.dmg`，将 `LumiBar.app` 拖入「应用程序」即可。

### 方式三：源码构建与测试
```bash
# 运行核心自检（76 项断言）与 XCTest 套件
swift run LumiBarSelfTest
swift test

# 构建 Universal .app / .dmg / .sha256（输出到 dist/）
bash scripts/bundle.sh
```

## 默认快捷键

| 操作 | 默认快捷键 | 说明 |
| --- | --- | --- |
| 展开 / 收起隐藏区 | `⌥⇧L` | 也可左键点击菜单栏 LumiBar 图标 |
| 搜索菜单栏图标 | `⌥⇧B` | 模糊匹配并直接触发目标菜单 |
| 切换永久隐藏区 | `⌥⇧H` | 也可 `⌥`+左键点击，或光标在菜单栏时按住 `⌥` |

## 开源协议

[MIT License](LICENSE) © 2026 pikecode
