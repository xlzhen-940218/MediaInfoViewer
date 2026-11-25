# MediaInfoViewer

**English** | [简体中文](README.zh-CN.md)

A lightweight Windows desktop utility that batch-reads media parameters from audio/video files, displays them in a table, and lets you copy multiple selected rows as TSV straight into Excel.

> Despite the name, this project does **not** use MediaInfoLib / `MediaInfo.dll`, nor does it link any media parsing library. It invokes an external `ffprobe.exe` and parses its `flat` text output. The entire program is a single C++ source file built on the native Win32 API + Common Controls ListView, with no third-party dependencies.

## Screenshot

![Screenshot](docs/screenshot.png)

## Features

- **Automatic scan on startup**: a background thread scans every file in the current working directory as soon as the window opens, probing them one by one without freezing the UI.
- **Drag & drop batch import**: drop multiple files or folders onto the window; folders are scanned at the top level only. Dropping clears the existing list first.
- **Multi-select copy**: use `Ctrl` / `Shift` to select any rows, then `Ctrl+C` or right-click → `Copy`. All 7 columns of every selected row are written to the clipboard as `CF_UNICODETEXT`, tab-separated with CRLF line endings, ready to paste into Excel. The title bar shows a confirmation for 1.5 s and then restores itself — deliberately no `MessageBox`, which would steal the clipboard.
- **Smart M3U8 skip**: if a `.m3u8` playlist exists in the same directory or the same drop batch, all `.ts` segments are skipped, avoiding redundant HLS segment probing (extension matching is case-insensitive).
- **Full Unicode support**: wide-character APIs, UTF-8 decoding of ffprobe output, and a Unicode clipboard; Chinese, Korean, and filenames containing spaces all work.
- 7-column list with full-row selection, grid lines, and a resizable window.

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

stdout/stderr are captured and decoded from UTF-8 to UTF-16; `GetValue` locates `key=` entries and strips surrounding quotes. Worker threads only `PostMessage(WM_APP_ADD_ITEM)` results back to the UI thread, which inserts the ListView rows, so the main thread always stays responsive. Files with neither a video nor an audio stream — or with empty ffprobe output — are silently ignored.

## Requirements

- Windows + **Visual Studio 2022** (`v143` toolset) + Windows 10 SDK, with the *Desktop development with C++* workload installed.
- No CMake, vcpkg, NuGet, Python, or third-party SDKs; the only dependencies are the system libraries `comctl32` / `user32` / `shell32` and the MSVC CRT.
- **You must provide `ffprobe.exe`** (from the FFmpeg suite) at runtime: place it next to `MediaInfoViewer.exe`, in the current working directory, or on `PATH`. The binary is not shipped with this repository.

## Build

The **Release | x64** configuration is recommended:

```powershell
msbuild "c:\c++\MediaInfoViewer\MediaInfoViewer.sln" /p:Configuration=Release /p:Platform=x64 /m
```

Alternatively, open `MediaInfoViewer.sln` in VS 2022, select `Release | x64` → *Build Solution*. The output goes to `x64\Release\`.

Two caveats:

- Do not use the `Win32` (x86) configuration: it defines `_CONSOLE` and links the Console subsystem, which is incompatible with the GUI entry point `wWinMain`. The x64 configurations correctly use `_WINDOWS` + the Windows subsystem.
- The source contains a non-ASCII literal (the ✅ in the copy confirmation). If you hit warning `C4819`, save `MediaInfoViewer.cpp` as **UTF-8 with BOM**, or add the `/utf-8` compiler option to the project.

## Usage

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
│   └── screenshot.png        Screenshot
├── linux/                    Linux (GTK3) port — see linux/README.md
│   ├── MediaInfoViewerLinux.cpp
│   ├── Makefile
│   ├── build-deb.sh
│   └── tests/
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

## Known Limitations

- All stream fields are hard-coded to `streams.stream.0.*`, while `Type` is derived from the entire output. If the first stream does not match the detected type, columns can be inconsistent (e.g. `aac` shown as Video).
- No extension allow-list (directory scan uses `*.*`, so every file is handed to ffprobe), no recursion into subdirectories, no column sorting, no command-line arguments, and no configuration file.
- Uses `MAX_PATH` and a 256-character text buffer; very long paths or filenames get truncated.
- Files in a directory are probed serially, so large directories are slow.
- `std::stoi` / `std::stod` have no exception handling; non-UTF-8 ffprobe output will be garbled.

## License

This project is licensed under the [MIT](LICENSE) license, Copyright (c) 2026 xlzhen. `ffprobe.exe` is an external program whose license depends on the FFmpeg distribution you obtain (commonly GPL or LGPL builds); this project does not distribute that binary.
