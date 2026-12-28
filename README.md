# LumiBar

[English](README_EN.md) | 简体中文

免费开源（MIT）、100% 本地离线的纯原生 macOS 菜单栏图标管理与刘海屏聚合工具。与 `pikecode/LumiShot`、`pikecode/LumiRest` 共同组成 **Lumi 开源效率套件**。

## 核心特性

- **三区菜单栏收纳**：支持 **常驻显示区** / **折叠收纳区（`|` 左侧）** / **彻底隐藏区（`•` 左侧）**，按住 `⌘` 即可直接在系统菜单栏拖动图标跨越分隔符完成分区。
- **刘海屏自适应聚合悬浮条**：自动检测屏幕刘海（`safeAreaInsets.top` / `auxiliaryTopLeftArea`），在刘海屏弹出原生毛玻璃聚合悬浮条展示隐藏图标并转发点击；外接大屏自动切换为原位展开（也可在设置中固定模式）。
- **全局快捷键搜索（`⌥⇧B`）**：呼出轻量 Spotlight 风格浮窗，支持应用名、Title、Bundle ID 与首字母模糊搜索，回车直达隐藏图标菜单。
- **一键压缩菜单栏间距**：提供 `系统默认` / `紧凑 (6pt)` / `极简超紧 (2pt)` 一键切换与恢复（读写全局 `NSStatusItemSpacing` / `NSStatusItemSelectionPadding`），让刘海屏多容纳 4–5 个图标。
- **渐进式权限与优雅降级**：零后台轮询、零强制弹窗。未授权辅助功能或屏幕录制时，自动退化为纯原生分隔符展开/收起模式，核心隐藏功能 100% 可用。
- **极简轻量**：纯 Swift + AppKit 零第三方依赖，常驻空闲 CPU `< 0.1%`、内存 `< 20 MB`，支持 Apple Silicon 与 Intel Universal Binary。

## 系统要求

- macOS 14.0 (Sonoma) 或更高版本

## 安装与构建

### 方式一：下载 Release DMG
前往 [GitHub Releases](https://github.com/pikecode/LumiBar/releases) 下载 `LumiBar-<version>-universal.dmg`，拖入「应用程序」即可。

### 方式二：源码构建与打包
```bash
# 运行核心自检与 XCTest
swift run LumiBarSelfTest
swift test

# 打包 Universal .app 与 .dmg（输出到 dist/）
bash scripts/bundle.sh
```

## 默认快捷键

| 操作 | 默认快捷键 | 说明 |
| --- | --- | --- |
| 展开 / 收起隐藏区 | `⌥⇧L` | 也可左键点击菜单栏 LumiBar 图标 |
| 搜索所有菜单栏图标 | `⌥⇧B` | 模糊匹配并直接触发目标菜单 |
| 切换永久隐藏区 | `⌥⇧H` | 也可按住 `⌥` 临时展开或 `⌥`+左键点击 |

## 开源协议

[MIT License](LICENSE) © 2026 pikecode
