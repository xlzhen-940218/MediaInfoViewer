# MediaInfoViewer

**English** | [简体中文](README.zh-CN.md)

A lightweight cross-platform desktop utility that batch-reads media parameters from audio/video files, displays them in a table, and lets you copy multiple selected rows as TSV straight into Excel.

> Despite the name, this project does **not** use MediaInfoLib / `MediaInfo.dll`, nor does it link any media parsing library. All three ports invoke an external `ffprobe` and parse its `flat` text output. The Windows build is a single C++ source file on the native Win32 API + Common Controls ListView; the Linux build is a native GTK3 C++ program; the macOS build is a native Swift + AppKit application. None has third-party media dependencies.

## Screenshots

Windows (Win32) build:

![Windows screenshot](docs/screenshot.png)

macOS (AppKit) build:

![macOS screenshot](docs/macos-screenshot.png)

## Features

- **Automatic scan on startup**: a background thread scans every file in the current working directory as soon as the window opens, probing them one by one without freezing the UI. (When the macOS app is launched from Finder, the working directory is `/`, so it shows an empty-state hint instead of scanning the filesystem root.)
- **Drag & drop batch import**: drop multiple files or folders onto the window; folders are scanned at the top level only. Dropping clears the existing list first.
- **Multi-select copy**: use `Ctrl` / `Shift` to select any rows (`⌘` / `⇧` on macOS), then `Ctrl+C` (`⌘C`) or right-click → `Copy`. All 7 columns of every selected row are written to the clipboard, tab-separated with CRLF line endings, ready to paste into Excel. The title bar shows a confirmation for 1.5 s and then restores itself — deliberately no `MessageBox`, which would steal the clipboard.
- **Smart M3U8 skip**: if a `.m3u8` playlist exists in the same directory or the same drop batch, all `.ts` segments are skipped, avoiding redundant HLS segment probing (extension matching is case-insensitive).
- **Full Unicode support**: native Unicode text APIs, UTF-8 decoding of ffprobe output, and a Unicode clipboard; Chinese, Korean, and filenames containing spaces all work.
- 7-column list with full-row selection and a resizable window (grid lines on Windows/Linux, alternating row backgrounds on macOS).

## Table Columns

| Column | Source & format |
| --- | --- |
| `File Name` | File name from the filesystem |
| `Type` | `codec_type="video"` anywhere in the output → `Video`; audio only → `Audio` |
| `Codec` | `streams.stream.0.codec_name` |
| `Duration` | `format.duration` → `HH:MM:SS.mmm` |
| `Resolution/Sample Rate` | Video: `W x H`; audio: `<sample rate> Hz` |
| `FPS/Channels` | Video: `avg_frame_rate` (falls back to `r_frame_rate` when missing or `0/0`) → `xx.xx fps`; audio: `<n> ch` |
| `Bitrate` | `format.bit_rate` ÷ 1000 → `kbps`; `N/A` is preserved as-is |

## How It Works

The external command is launched with a hidden window and an anonymous pipe:

```text
ffprobe -v quiet -print_format flat -show_format -show_streams "<file path>"
```

stdout/stderr are captured and decoded; the parser locates `key=` entries and strips surrounding quotes. On Windows, worker threads only `PostMessage(WM_APP_ADD_ITEM)` results back to the UI thread, which inserts the ListView rows. The Linux and macOS ports run the same command through `popen()` / `Process` and deliver results to the UI loop / main queue. Files with neither a video nor an audio stream — or with empty ffprobe output — are silently ignored.

## Platforms

| Platform | Implementation | Build |
| --- | --- | --- |
| Windows | Win32 + Common Controls, C++ | Visual Studio 2022 solution |
| Linux | GTK3, C++ | `make` in `linux/` |
| macOS | Swift 6 + AppKit, SwiftPM | `make` in `macos/` |

### Windows requirements

- Windows + **Visual Studio 2022** (`v143` toolset) + Windows 10 SDK, with the *Desktop development with C++* workload installed.
- No CMake, vcpkg, NuGet, Python, or third-party SDKs; the only dependencies are the system libraries `comctl32` / `user32` / `shell32` and the MSVC CRT.
- **You must provide `ffprobe.exe`** (from the FFmpeg suite) at runtime: place it next to `MediaInfoViewer.exe`, in the current working directory, or on `PATH`. The binary is not shipped with this repository.

## Windows build

The **Release | x64** configuration is recommended:

```powershell
msbuild "c:\c++\MediaInfoViewer\MediaInfoViewer.sln" /p:Configuration=Release /p:Platform=x64 /m
```

Alternatively, open `MediaInfoViewer.sln` in VS 2022, select `Release | x64` → *Build Solution*. The output goes to `x64\Release\`.

Two caveats:

- Do not use the `Win32` (x86) configuration: it defines `_CONSOLE` and links the Console subsystem, which is incompatible with the GUI entry point `wWinMain`. The x64 configurations correctly use `_WINDOWS` + the Windows subsystem.
- The source contains a non-ASCII literal (the ✅ in the copy confirmation). If you hit warning `C4819`, save `MediaInfoViewer.cpp` as **UTF-8 with BOM**, or add the `/utf-8` compiler option to the project.

## Usage (Windows)

1. Make sure `ffprobe.exe` can be found (otherwise the window opens normally but the list stays empty, with no error message).
2. Run `MediaInfoViewer.exe`; it automatically scans the **current working directory** on startup. Launching it from the exe's own directory is the simplest option.
3. Alternatively, drag files or folders onto the window to import them in a batch (this clears the list).
4. Select one or more rows, press `Ctrl+C` or right-click → `Copy`, and paste into Excel or any spreadsheet app.

## Project Structure

```text
MediaInfoViewer/
├── README.md                 English README (default)
├── README.zh-CN.md           Chinese README
├── LICENSE                   MIT license
├── MediaInfoViewer.sln       Visual Studio 2022 solution
├── docs/
│   ├── screenshot.png        Windows screenshot
│   └── macos-screenshot.png  macOS screenshot
├── linux/                    Linux (GTK3) port — see linux/README.md
│   ├── MediaInfoViewerLinux.cpp
│   ├── Makefile
│   ├── build-deb.sh
│   └── tests/
├── macos/                    macOS (AppKit/Swift) port — see macos/README.md
│   ├── Package.swift
│   ├── Makefile
│   ├── Info.plist
│   ├── Sources/
│   ├── Tests/
│   └── scripts/
└── MediaInfoViewer/
    ├── MediaInfoViewer.cpp   All program logic (single translation unit)
    ├── MediaInfoViewer.vcxproj / .filters   Project files
    ├── resource.h            Icon resource ID
    ├── MediaInfoViewer.rc    Resource script
    ├── MediaInfoViewer.ico   Application icon
    └── MediaInfoViewer.svg   Vector source of the icon (not compiled)
```

## Linux build (GTK3)

The repository also ships a self-contained Linux port in `linux/`, **fully isolated
from the Visual Studio solution** — building it never affects the Windows project:

```bash
sudo apt-get install -y g++ pkg-config libgtk-3-dev ffmpeg
cd linux && make          # produces ./mediainfoviewer
./build-deb.sh             # packages amd64 + arm64 .deb files into dist/
```

Feature parity with the Windows build: startup scan, ffprobe parsing, the 7-column
table, multi-select copy as TSV and the smart M3U8 skip. See
[linux/README.md](linux/README.md) for details.

## macOS build (AppKit)

A native macOS port lives in `macos/`, also isolated from the other builds. It is a
Swift Package Manager app (macOS 12+) with no third-party dependencies:

```bash
cd macos
make                 # builds build/MediaInfoViewer.app (native architecture)
make test            # 24 unit tests + real-ffmpeg CLI integration test
make universal       # arm64 + x86_64 app bundle
make dmg             # packages dist/MediaInfoViewer-1.0.0.dmg
make run             # launch and scan the current folder
```

It uses AppKit `NSTableView`, `NSPasteboard`, native drag & drop, `⌘C` / `⌘O` / `⌘R`,
a status bar, and a CLI/TSV mode (`MediaInfoViewer <path>...`). Because LaunchServices
starts GUI apps with a minimal `PATH`, it also searches Homebrew locations and can
locate `ffprobe` manually from the app menu. See [macos/README.md](macos/README.md).

## Known Limitations

- All stream fields are hard-coded to `streams.stream.0.*`, while `Type` is derived from the entire output. If the first stream does not match the detected type, columns can be inconsistent (e.g. `aac` shown as Video).
- No extension allow-list, no recursion into subdirectories, and no column sorting in any port.
- Files in a directory are probed serially, so large directories are slow.
- The Windows build has no command-line mode or configuration file; the Linux and macOS ports expose a TSV CLI.
- The Windows build uses `MAX_PATH` and a 256-character text buffer, so very long paths can be truncated. The macOS port uses Foundation URLs and has no such limit.
- `std::stoi` / `std::stod` have no exception handling in the C++ builds; the macOS port uses guarded Swift parsing and falls back to ISO Latin-1 for non-UTF-8 ffprobe output.

## License

This project is licensed under the [MIT](LICENSE) license, Copyright (c) 2026 xlzhen. `ffprobe.exe` is an external program whose license depends on the FFmpeg distribution you obtain (commonly GPL or LGPL builds); this project does not distribute that binary.
