# MediaInfoViewer

[English](README.md) | **简体中文**

一个轻量级的跨平台桌面小工具：批量读取音视频文件的媒体参数，以表格展示，并支持多选复制成 TSV 直接粘贴到 Excel。

> 名字虽含 "MediaInfo"，但本项目**并未使用 MediaInfoLib / MediaInfo.dll**，也没有链接任何媒体解析库——三个移植版都调用外部 `ffprobe`，解析其 `flat` 格式的文本输出。Windows 版是单文件 C++ + 原生 Win32 API + Common Controls ListView；Linux 版是原生 GTK3 C++；macOS 版是原生 Swift + AppKit。三者均无第三方媒体解析依赖。

## 界面预览

Windows（Win32）版：

![Windows 界面截图](docs/screenshot.png)

macOS（AppKit）版：

![macOS 界面截图](docs/macos-screenshot.png)

## 功能特性

- **启动自动扫描**：打开窗口即在后台线程扫描当前工作目录下的所有文件，逐个探测，界面不卡顿。（macOS 从 Finder 启动时工作目录是 `/`，此时显示空状态提示，不会扫描系统根目录。）
- **拖拽批量导入**：把多个文件或文件夹直接拖入窗口；文件夹只扫描其顶层文件。拖放会先清空已有列表。
- **多选复制**：`Ctrl` / `Shift` 多选任意行（macOS 为 `⌘` / `⇧`），按 `Ctrl+C`（macOS 为 `⌘C`）或右键菜单 `Copy`，把选中行的 7 列以 Tab 分隔、CRLF 换行写入剪贴板，可直接粘贴到 Excel。复制成功后标题栏提示 1.5 秒自动恢复——刻意不用弹窗，避免抢占剪贴板。
- **M3U8 智能跳过**：同一目录或同一批拖放文件中只要出现 `.m3u8`，就自动跳过全部 `.ts` 分片，避免对 HLS 切片重复探测（扩展名比较大小写不敏感）。
- **Unicode 全程支持**：原生 Unicode 文本 API、UTF-8 解码 ffprobe 输出、Unicode 剪贴板，中文/韩文/带空格的文件名均可正常处理。
- 7 列表格，整行高亮、随窗口缩放（Windows/Linux 为网格线，macOS 为系统交替行背景）。

## 表格字段

| 列 | 数据来源与格式 |
| --- | --- |
| `File Name` | 文件系统中的文件名 |
| `Type` | 输出中出现 `codec_type="video"` → `Video`；仅含音频 → `Audio` |
| `Codec` | `streams.stream.0.codec_name` |
| `Duration` | `format.duration` → `HH:MM:SS.mmm` |
| `Resolution/Sample Rate` | 视频：`宽 x 高`；音频：`采样率 Hz` |
| `FPS/Channels` | 视频：`avg_frame_rate`（缺失或 `0/0` 时回退 `r_frame_rate`）→ `xx.xx fps`；音频：`声道数 ch` |
| `Bitrate` | `format.bit_rate` ÷ 1000 → `kbps`；`N/A` 原样保留 |

## 工作原理

以隐藏窗口 + 匿名管道的方式调用外部命令：

```text
ffprobe -v quiet -print_format flat -show_format -show_streams "<文件路径>"
```

捕获 stdout/stderr 后解码，按 `key=` 提取值并剥离两端引号。Windows 版的工作线程只通过 `PostMessage(WM_APP_ADD_ITEM)` 把结果送回 UI 线程插入 ListView；Linux / macOS 版分别用 `popen()` / `Process` 执行同一命令，把结果送回 UI 主循环 / 主队列，因此主线程始终可响应。既无 video 也无 audio 流、或 ffprobe 无输出的文件会被静默忽略。

## 平台与构建方式

| 平台 | 实现 | 构建 |
| --- | --- | --- |
| Windows | Win32 + Common Controls，C++ | Visual Studio 2022 解决方案 |
| Linux | GTK3，C++ | `linux/` 下 `make` |
| macOS | Swift 6 + AppKit，SwiftPM | `macos/` 下 `make` |

### Windows 环境要求

- Windows + **Visual Studio 2022**（`v143` 工具集）+ Windows 10 SDK，勾选"使用 C++ 的桌面开发"工作负载。
- 不需要 CMake、vcpkg、NuGet、Python 或任何第三方 SDK；依赖仅为系统库 `comctl32` / `user32` / `shell32` 与 MSVC CRT。
- **运行期必须自备 `ffprobe.exe`**（FFmpeg 套件）：放在 `MediaInfoViewer.exe` 同目录、当前工作目录，或加入 `PATH` 均可。仓库不附带该二进制。

## Windows 构建

推荐使用 **Release | x64** 配置：

```powershell
msbuild "c:\c++\MediaInfoViewer\MediaInfoViewer.sln" /p:Configuration=Release /p:Platform=x64 /m
```

也可在 VS 2022 中打开 `MediaInfoViewer.sln`，选择 `Release | x64` → "生成解决方案"，产物位于 `x64\Release\`。

两点提醒：

- 请勿使用 `Win32`（x86）配置：它定义了 `_CONSOLE` 并链接 Console 子系统，与源码的 GUI 入口 `wWinMain` 不匹配；x64 配置才是 `_WINDOWS` + Windows 子系统。
- 源码含非 ASCII 字面量（复制成功提示中的 ✅）。若编译出现 `C4819`，把 `MediaInfoViewer.cpp` 另存为 **UTF-8 带 BOM**，或在工程中添加 `/utf-8` 编译选项。

## 使用方法（Windows）

1. 确认 `ffprobe.exe` 可被找到（否则窗口正常显示但列表为空且无报错）。
2. 运行 `MediaInfoViewer.exe`，启动时自动扫描**当前工作目录**；从 exe 所在目录启动最直观。
3. 也可把文件或文件夹拖入窗口批量导入（会清空列表）。
4. 选中一行或多行，按 `Ctrl+C` 或右键 `Copy`，粘贴到 Excel / 表格软件。

## 项目结构

```text
MediaInfoViewer/
├── README.md                 英文 README（默认）
├── README.zh-CN.md           中文 README（本文档）
├── LICENSE                   MIT 许可证
├── MediaInfoViewer.sln       VS 2022 解决方案
├── docs/
│   ├── screenshot.png        Windows 界面截图
│   └── macos-screenshot.png  macOS 界面截图
├── linux/                    Linux (GTK3) 移植版 — 见 linux/README.md
│   ├── MediaInfoViewerLinux.cpp
│   ├── Makefile
│   ├── build-deb.sh
│   └── tests/
├── macos/                    macOS (AppKit/Swift) 移植版 — 见 macos/README.md
│   ├── Package.swift
│   ├── Makefile
│   ├── Info.plist
│   ├── Sources/
│   ├── Tests/
│   └── scripts/
└── MediaInfoViewer/
    ├── MediaInfoViewer.cpp   全部程序逻辑（单编译单元）
    ├── MediaInfoViewer.vcxproj / .filters   工程文件
    ├── resource.h            图标资源 ID
    ├── MediaInfoViewer.rc    资源脚本
    ├── MediaInfoViewer.ico   程序图标
    └── MediaInfoViewer.svg   图标矢量源文件（不参与编译）
```

## Linux 版（GTK3）

仓库同时提供一个独立的 Linux 移植版，位于 `linux/` 目录，**与 Windows 工程完全隔离**，
不会影响上面的 VS 解决方案：

```bash
sudo apt-get install -y g++ pkg-config libgtk-3-dev ffmpeg
cd linux && make          # 生成 ./mediainfoviewer
./build-deb.sh             # 打包 amd64 与 arm64 两个 deb（输出到 dist/）
```

功能与 Windows 版一致：启动扫描、ffprobe 解析、7 列表格、多选复制为 TSV、M3U8 智能跳过。
详见 [linux/README.md](linux/README.md)。

## macOS 版（AppKit）

`macos/` 是独立的原生 macOS 移植版，使用 Swift Package Manager 构建（macOS 12+），无第三方依赖：

```bash
cd macos
make                 # 生成 build/MediaInfoViewer.app（当前架构）
make test            # 24 个单元测试 + 真实 ffmpeg CLI 集成测试
make universal       # arm64 + x86_64 通用包
make dmg             # 打包 dist/MediaInfoViewer-1.0.0.dmg
make run             # 启动并扫描当前目录
```

界面使用 AppKit `NSTableView`、`NSPasteboard`、原生拖放、`⌘C` / `⌘O` / `⌘R`、状态栏，
并提供 TSV 命令行模式（`MediaInfoViewer <路径>...`）。由于 LaunchServices 启动的 GUI app
`PATH` 通常不含 Homebrew，程序会额外搜索常见位置，也可在菜单中手动定位 `ffprobe`。
详见 [macos/README.md](macos/README.md)。

## 已知限制

- 所有流字段固定读取 `streams.stream.0.*`，而 `Type` 按整段输出判断；当首个流与判定类型不一致时可能出现错配（例如 `aac` 被标为 Video）。
- 无扩展名白名单、不递归子目录、不支持点击表头排序（三个平台一致）。
- 目录内文件串行逐个启动 ffprobe，文件较多时较慢。
- Windows 版没有命令行模式或配置文件；Linux / macOS 版提供 TSV 命令行模式。
- Windows 版使用 `MAX_PATH` 与 256 字符文本缓冲，超长路径会被截断；macOS 版使用 Foundation URL，无此限制。
- C++ 版的 `std::stoi` / `std::stod` 未做异常保护；macOS 版使用带校验的 Swift 解析，非 UTF-8 的 ffprobe 输出回退到 ISO Latin-1。

## 许可证

本项目采用 [MIT](LICENSE) 许可证，Copyright (c) 2026 xlzhen。`ffprobe` 属于外部程序，其许可取决于你自行获取的 FFmpeg 发行版（常见为 GPL 或 LGPL 构建），本项目不分发该二进制。
