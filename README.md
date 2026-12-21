# 拾笺 Noteleaf

一个仅在 macOS 本地运行的轻量悬浮待办便签。支持快速记录、勾选完成、完成事项到期自动消散、全局快捷键显隐、窗口置顶、拖动与自由缩放。

## 功能特性

- **快速记录**：在输入框中输入待办，按回车添加。
- **完成管理**：点击圆圈或待办文字切换完成状态；支持单条删除和立即清除已完成事项。
- **到期消散**：已完成事项保留 24 小时，到期后自动淡出并删除；应用启动时也会清理已过期数据。
- **全局快捷键**：默认使用 `fn + F2` 显示或隐藏窗口，并可在菜单栏图标中自行录制快捷键。
- **悬浮显示**：窗口悬浮在普通窗口和多个桌面空间之上，可在全屏应用的辅助空间中显示。
- **拖动与缩放**：按住顶部标题区域移动窗口，拖拽窗口边缘调整大小；窗口位置和尺寸自动记忆。
- **本地存储**：待办以 JSON 形式保存在本机，不依赖网络或账号。
- **菜单栏入口**：通过状态栏图标显示、隐藏、设置快捷键或退出应用。

## 系统要求

- macOS 13.0（Ventura）或更高版本。
- 从源码构建需要 Xcode Command Line Tools：

```bash
xcode-select --install
```

构建脚本默认生成同时包含 `arm64` 与 `x86_64` 的 Universal Binary。

## 构建与安装

### 1. 构建应用

```bash
cd noteleaf
bash build.sh
```

构建产物为：

```text
build/拾笺 Noteleaf.app
```

如需只构建当前架构，可执行：

```bash
ARCHS="$(uname -m)" bash build.sh
```

### 2. 本地启动

```bash
open "build/拾笺 Noteleaf.app"
```

### 3. 安装

将 `build/拾笺 Noteleaf.app` 拖入“应用程序”文件夹即可。

当前版本使用本地 ad-hoc 签名，未使用 Apple Developer ID 公证。首次打开时，如果 Gatekeeper 拦截，可在“系统设置 → 隐私与安全性”中允许打开，或在确认来源可信后执行：

```bash
xattr -dr com.apple.quarantine "/Applications/拾笺 Noteleaf.app"
```

## 打包分发包

```bash
mkdir -p dist
ditto -c -k --keepParent \
  "build/拾笺 Noteleaf.app" \
  "dist/Noteleaf-v1.1.0-macOS.zip"
```

生成的压缩包位于 `dist/` 目录。

## 使用说明

- 输入待办后按回车添加。
- 点击左侧圆圈或待办文字可切换完成状态。
- 点击右侧 `×` 可删除单条待办。
- 已完成事项会显示删除线和弱化样式，并在完成 24 小时后自动消散。
- 按住窗口顶部标题区域可以拖动窗口。
- 拖拽窗口边缘可以调整窗口大小，最小尺寸为 `260 × 220`。
- 点击菜单栏中的 Noteleaf 图标，可以显示/隐藏窗口、录制快捷键或退出应用。

## 快捷键

默认快捷键为：

```text
fn + F2
```

如果系统将 F2 用作亮度键，请按住 `fn` 再按 F2；也可以在“系统设置 → 键盘”中开启“将 F1、F2 等键用作标准功能键”。

若 F2 与系统功能或其他应用冲突，可点击菜单栏 Noteleaf 图标，选择“设置快捷键…”，然后录制新的组合：

- 可直接使用 F1–F15；
- 也可使用 `⌘`、`⌥`、`⌃` 与普通按键组成快捷键；
- 按 `Esc` 取消录制，或选择恢复默认 F2。

macOS 不提供完整的第三方应用热键占用查询接口，因此即使注册成功，系统快捷键或其他应用仍可能优先响应；遇到冲突时更换组合即可。

## 数据保存与旧版兼容

### 默认数据位置

```text
~/Library/Application Support/Noteleaf/todos.json
```

数据格式为 JSON 数组，每条记录包含：

```json
{
  "id": "UUID",
  "text": "待办内容",
  "isDone": false,
  "createdAt": "2026-12-21T00:00:00Z",
  "completedAt": null
}
```

其中：

- `createdAt` 为创建时间；
- `completedAt` 为完成时间，未完成时为 `null`；
- 24 小时清理以 `completedAt` 为准；
- 对缺少 `completedAt` 的历史已完成数据，会在加载时补充时间字段。

### 从 FnTodo 迁移

如果首次启动 Noteleaf 时满足以下条件：

- `~/Library/Application Support/Noteleaf/todos.json` 尚不存在；
- 旧版 `~/Library/Application Support/FnTodo/todos.json` 存在；

应用会将旧版 JSON **复制**到 Noteleaf 数据目录。原 FnTodo 数据会保留，不会被移动、删除或改写。

复制完成后，Noteleaf 与 FnTodo 的数据相互独立；后续在其中一个应用中的修改不会自动同步到另一个应用。

### 使用隔离数据测试

可通过 `NOTELEAF_DATA_DIR` 环境变量指定独立数据目录，避免访问真实数据：

```bash
NOTELEAF_DATA_DIR="/tmp/noteleaf-test-data" \
  "./build/拾笺 Noteleaf.app/Contents/MacOS/Noteleaf"
```

通过 `open` 启动 `.app` 时通常不会继承临时 shell 环境变量；需要隔离数据时，请直接运行应用可执行文件，或在启动前通过适合当前 launchd 会话的方式设置环境变量。

## 项目结构

```text
noteleaf/
├── Info.plist
├── README.md
├── build.sh
├── .gitignore
└── Sources/
    └── NoteleafApp.swift
```

## 当前限制

- 仅支持 macOS，没有 Windows 或 Linux 版本。
- 数据仅保存在本地，暂无云同步、多设备同步或账号体系。
- 从 FnTodo 的数据迁移是一次性复制，不提供双向实时同步。
- 全局快捷键可能与系统功能或第三方应用冲突，需要手动更换。
- 分发包未经过 Apple Developer ID 签名和公证。
- 当前未包含自动化测试套件。
