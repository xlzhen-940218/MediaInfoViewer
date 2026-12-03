# MediaInfoViewer — macOS 版 (AppKit)

Windows 版（`MediaInfoViewer.sln`）和 Linux 版（`linux/`）**完全不受影响**。本目录是独立的
macOS 原生移植版：Swift + AppKit，使用 Swift Package Manager 构建，运行时只依赖外部的
`ffprobe`（FFmpeg），不链接任何媒体解析库。

![macOS 界面](../docs/macos-screenshot.png)

## 与其它移植版的关系

| Windows 版 | Linux 版 | macOS 版 |
| --- | --- | --- |
| Win32 `CreateWindowEx` + `ListView` | GTK3 `GtkTreeView` | AppKit `NSTableView`（view-based） |
| `CreateProcess` + 匿名管道 | `popen()` | `Foundation.Process` + `Pipe` |
| `CF_UNICODETEXT` 剪贴板 | `gtk_clipboard_set_text()` | `NSPasteboard`（UTI `public.utf8-plain-text`） |
| `WM_DROPFILES` | `drag-data-received` | `NSDraggingDestination` + `NSPasteboardTypeFileURL` |
| `PostMessage(WM_APP_ADD_ITEM)` | `g_idle_add()` | `DispatchQueue.main` |
| `Ctrl+C` | `Ctrl+C` | `⌘C` |
| 启动扫描当前工作目录 | 启动扫描当前工作目录 | 启动扫描当前工作目录；Finder 启动时 CWD 为 `/`，自动跳过 |

## 功能

- **启动自动扫描**：从终端启动时扫描当前工作目录；从 Finder 启动时工作目录是 `/`，此时显示空状态提示，不会去扫描系统根目录。
- **拖拽批量导入**：文件/文件夹均可拖进窗口，整个窗口都是 drop target，带高亮描边；文件夹只扫描顶层文件，导入前清空列表。
- **7 列表格**：`File Name` / `Type` / `Codec` / `Duration` / `Resolution/Sample Rate` / `FPS/Channels` / `Bitrate`，列宽可拖拽并自动记忆。
- **多选复制**：`⌘` / `⇧` 多选，`⌘C` 或右键 → `Copy`，把选中行按 TSV（Tab 分隔、CRLF 换行）写入剪贴板，可直接粘贴到 Excel / Numbers。标题栏显示 ✅ 提示，1.5 秒后自动恢复。
- **M3U8 智能跳过**：同目录或同一批拖放文件中出现 `.m3u8` 时跳过全部 `.ts` 分片，扩展名大小写不敏感。
- **原生菜单**：`⌘O` 打开文件/文件夹、`⌘R` 重新扫描、`⌘A` 全选、`⌘C` 复制、`⇧⌘C` 复制文件路径、右键 `Reveal in Finder`。
- **状态栏**：显示扫描进度、结果数量、被忽略/跳过的数量，以及当前 ffprobe 路径的 tooltip。
- **ffprobe 自动定位**：GUI app 由 LaunchServices 启动时 `PATH` 通常不包含 Homebrew，程序会额外搜索常见安装位置；找不到时弹窗并提供“Locate ffprobe…”手动选择，选择结果记入 `UserDefaults`。
- **命令行模式**：`MediaInfoViewer <文件|目录>...` 直接输出 TSV，便于脚本化；`--gui` 可强制打开窗口。
- 深色模式、动态字体、Retina、全 Unicode 文件名、自动布局。

## 环境要求

- macOS 12 Monterey 或更高版本（`make universal` 同时生成 arm64 + x86_64）。
- Xcode 16+（或完整 Command Line Tools）与 Swift 6 工具链；本项目用 Xcode 27.2 验证。
- 运行期需要 **ffprobe**（FFmpeg 套件），仓库不附带该二进制：
  ```bash
  brew install ffmpeg
  ```
- 无 CMake、vcpkg、CocoaPods 或第三方 Swift 包。

## 构建

```bash
cd macos
make                  # 生成 build/MediaInfoViewer.app（当前架构）
make universal        # 生成 arm64 + x86_64 的 app
make run              # 从命令行启动并扫描当前目录
make run DIR=/path    # 启动并扫描指定目录
make open             # 用 Finder 打开已构建的 app
```

输出：

```text
macos/build/MediaInfoViewer.app/
├── Contents/
│   ├── Info.plist
│   ├── MacOS/MediaInfoViewer
│   └── Resources/AppIcon.icns
```

也可以在 Xcode 中直接打开 `macos/Package.swift`：

```bash
open Package.swift
```

选择 `MediaInfoViewer` scheme 即可运行。GUI 需要 app bundle 才能获得完整的 Dock 图标和
LaunchServices 文档关联；日常开发用 `make run` 最方便。

### 把 ffprobe 一起打包（可选）

```bash
make app BUNDLE_FFPROBE=/opt/homebrew/bin/ffprobe
```

会把 `ffprobe` 复制进 `Contents/Resources/ffprobe`，程序优先使用它。分发时请自行确认
FFmpeg 的许可证（常见为 GPL/LGPL），仓库不分发该二进制。

> **注意**：Homebrew 的 `ffprobe` 动态链接 `ffmpeg` 的 dylib，单独复制一个二进制到 app 内
> 并不能真正自包含；它只在已安装对应 FFmpeg 的机器上可用。要分发到干净系统，请使用静态
> 链接的 ffprobe，或把依赖的 dylib 一并打包并修正 `install_name`。另外 universal app 内的
> ffprobe 也必须是 universal（至少包含目标机器架构），否则另一个架构会启动失败。

### 签名

默认使用 ad-hoc 签名（`codesign --sign -`），本机可以直接运行。正式分发时用
Developer ID 构建 DMG（会同时签名 universal app）：

```bash
make dmg SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
```

对外分发还需要公证（notarization）：

```bash
xcrun notarytool submit ../dist/MediaInfoViewer-1.0.0.dmg \
    --keychain-profile "AC_PASSWORD" --wait
xcrun stapler staple ../dist/MediaInfoViewer-1.0.0.dmg
```

未签名/未公证的 app 首次打开时，可右键 →“打开”，或执行
`xattr -dr com.apple.quarantine MediaInfoViewer.app`。

## 打包 DMG

```bash
make dmg
# 输出 ../dist/MediaInfoViewer-1.0.0.dmg
```

DMG 内包含 `MediaInfoViewer.app` 和指向 `/Applications` 的快捷方式。新版 macOS 优先使用
`diskutil image create from`，旧系统自动回退到 `hdiutil`。使用 `BUNDLE_FFPROBE` 时，Makefile
会先给嵌套的 ffprobe 签名，再给整个 app 签名。

## 使用

1. 确认 `ffprobe` 可用：
   ```bash
   ffprobe -version
   ```
2. 从终端启动：
   ```bash
   make run
   # 或
   open build/MediaInfoViewer.app
   ```
   从 Finder 启动时不会扫描 `/`，直接拖入文件或按 `⌘O`。
3. 选中一行或多行 → `⌘C` / 右键 `Copy` → 粘贴到 Excel 或 Numbers。
4. `⌘R` 重新扫描上次的输入；`⌘O` 选择新的文件/文件夹。

### 命令行模式

```bash
build/MediaInfoViewer.app/Contents/MacOS/MediaInfoViewer /path/to/media
```

输出为 7 列 TSV（LF 换行）：

```text
demo.mp4	Video	mpeg4	00:00:02.000	640 x 360	30.00 fps	646 kbps
```

窗口模式与命令行模式互斥，除非显式指定：

```bash
MediaInfoViewer --gui /path/to/media    # 打开窗口并扫描指定路径
```

`--help`、`--version` 和 `--diagnose-ffprobe` 也可用。`--diagnose-ffprobe` 会打印
bundle 路径、当前目录、`PATH` 以及完整的 ffprobe 搜索顺序，用于排查“找不到 ffprobe”。

## ffprobe 查找顺序

1. 环境变量 `MEDIAINFOVIEWER_FFPROBE`
2. app bundle 的 `Contents/Resources/ffprobe`
3. 可执行文件同目录（`Contents/MacOS/ffprobe`）
4. 当前工作目录的 `./ffprobe`
5. `PATH` 中的每个目录
6. `/opt/homebrew/bin`、`/usr/local/bin`、`/opt/local/bin`、`/usr/bin`

菜单栏 `Media Info Viewer → Locate ffprobe…` 手动选择后，路径会保存到
`~/Library/Preferences/com.xlzhen.MediaInfoViewer.plist`。如果保存的路径失效，会自动回退到
自动搜索。

## 测试

```bash
make test
```

包含两部分：

- `swift test`：24 个单元测试，覆盖 ffprobe `flat` 解析、时长/FPS/码率格式化、TSV 的
  7 列 + CRLF、路径展开、`.m3u8`/`.ts` 跳过规则、隐藏文件、扫描取消、`Process` 执行、
  ffprobe 身份校验等。
- `scripts/integration-test.sh`：用 `ffmpeg` 现场生成 mp4 / m4a / ts / m3u8，运行真实的
  release CLI，验证输出列数、视频/音频字段、M3U8 跳过、`.ts` 保留、错误码和 CLI 参数。
  未安装 ffmpeg 时自动 SKIP。

单独运行集成测试：

```bash
MIV_BINARY=.build/release/MediaInfoViewer ./scripts/integration-test.sh
```

## 代码结构

```text
macos/
├── Package.swift                      SwiftPM 清单（macOS 12+，Swift 6 工具链 / Swift 5 语言模式）
├── Makefile                          构建 app / universal / dmg / test
├── Info.plist                        app bundle 元数据、文档类型
├── AppIcon.icns                      由 scripts/make-icon.sh 从共享 SVG 生成
├── Sources/
│   ├── MediaInfoCore/                与 UI 无关、可单测的核心
│   │   ├── MediaInfo.swift           行模型 + TSV 序列化
│   │   ├── FFprobeOutput.swift       flat 输出解析与格式化
│   │   ├── FFprobe.swift             ffprobe 定位、进程执行、身份校验
│   │   └── MediaScanner.swift        目录展开、M3U8 跳过、串行后台扫描
│   └── MediaInfoViewer/              AppKit 界面
│       ├── main.swift                入口：GUI / CLI 分派
│       ├── AppDelegate.swift         窗口、菜单、ffprobe 配置
│       ├── MainWindowController.swift NSTableView、状态栏、空状态、复制
│       ├── MediaTableView.swift      右键选中行为
│       ├── DropContainerView.swift   全窗口拖放目标
│       ├── DragHighlightView.swift   拖放高亮覆盖层
│       ├── LaunchArguments.swift     命令行解析与帮助
│       ├── CLI.swift                 TSV 输出 / ffprobe 诊断
│       └── AppInfo.swift             名称与版本
├── Tests/MediaInfoCoreTests/         24 个单元测试
└── scripts/
    ├── make-icon.sh                  从 ../MediaInfoViewer/MediaInfoViewer.svg 生成 icns
    └── integration-test.sh           真实 ffmpeg + release CLI 端到端测试
```

## 与 Windows 版的差异

- 窗口标题使用较短的 `Media Info Viewer`，副标题显示 `Multi-select copy · Smart M3U8 skip`。
- 复制后同样是标题栏 ✅ 提示 1.5 秒，但 macOS 标题栏会保留副标题。
- 用系统交替行背景代替 `LVS_EX_GRIDLINES` 网格线，更符合 macOS 视觉习惯。
- 文件夹扫描跳过隐藏文件（如 `.DS_Store`），避免无意义的 ffprobe 调用；显式拖入的隐藏文件仍会扫描。
- 额外提供 `⌘O` / `⌘R` / `⌘A`、右键 `Reveal in Finder`、状态栏、空状态、手动定位 ffprobe、
  CLI 模式和 `--diagnose-ffprobe`。
- 复制到剪贴板使用 CRLF（与 Windows 版一致，Excel 友好）；CLI 输出使用 LF（与 Linux 版一致）。
- 缺失的采样率/声道数显示 `-`，而 Windows 版会显示 `- Hz` / `- ch`；非法的时长/FPS/码率
  数值回退为 `-` 而不是抛异常。

## 已知限制（与其它移植版一致）

- 流字段固定读取 `streams.stream.0.*`，而 `Type` 按整段输出判断；首个流与判定类型不一致时
  可能出现错配（如 `aac` 被标为 Video）。
- 不支持点击表头排序。
- 不递归子目录，也没有扩展名白名单。
- 同一目录内的文件串行探测；超大的目录会较慢。
- 非 UTF-8 的 ffprobe 输出会回退到 ISO Latin-1 解码，极少数元数据仍可能乱码。
- App 未启用沙盒（需要执行外部 ffprobe 并读取任意用户文件）；首次访问“桌面/文稿/下载”等
  受保护目录时，macOS 可能弹出隐私授权。
- `make universal` 在 macOS 27 + 当前工具链上会给出 x86_64 已弃用的警告，但产物仍是
  合法的 arm64 + x86_64 universal binary。
- 仓库不附带 ffprobe；Apple 公证只覆盖 app 本体。
