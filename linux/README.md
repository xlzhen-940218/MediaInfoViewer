# MediaInfoViewer — Linux 版 (GTK3)

Windows 版（`MediaInfoViewer.sln` + `MediaInfoViewer/MediaInfoViewer.cpp`）**完全不受影响**，
本目录是独立的 Linux 移植版：一份单独的源文件、一份 Makefile、独立的打包脚本。

## 与 Windows 版的关系

功能一一对应（后台扫描、ffprobe `flat` 解析、7 列表格、多选复制为 TSV、
M3U8 智能跳过、标题栏复制提示）：

| Windows 版 | Linux 版 |
| --- | --- |
| Win32 `CreateWindowEx` + Common Controls `ListView` | GTK3 `GtkTreeView` + `GtkListStore` |
| `LVS_EX_FULLROWSELECT \| LVS_EX_GRIDLINES` | `GTK_SELECTION_MULTIPLE` + `gtk_tree_view_set_grid_lines()` |
| `CreateProcess` + 匿名管道 | `popen()` + `2>/dev/null` |
| `CF_UNICODETEXT` 剪贴板 | `gtk_clipboard_set_text()`（UTF-8） |
| `WM_DROPFILES` | GTK `drag-data-received`（`text/uri-list`） |
| `PostMessage(WM_APP_ADD_ITEM)` | `g_idle_add()`（工作线程回主线程刷新） |

## 依赖

```bash
sudo apt-get install -y g++ pkg-config libgtk-3-dev ffmpeg
```

`ffprobe` 由 `ffmpeg` 包提供，运行期从 `PATH` 查找（放在程序同目录也可以）。

## 编译

```bash
cd linux
make                     # 生成 ./mediainfoviewer
```

## 打包 deb（amd64 + arm64）

```bash
cd linux
./build-deb.sh           # 生成 ../dist/mediainfoviewer_1.0.0_amd64.deb
                         #        ../dist/mediainfoviewer_1.0.0_arm64.deb
./build-deb.sh amd64     # 只打某一个架构
```

arm64 是**交叉编译**，需要一次性准备（Debian multiarch）：

```bash
sudo dpkg --add-architecture arm64
sudo apt-get update
sudo apt-get install -y crossbuild-essential-arm64 libgtk-3-dev:arm64
```

打包脚本会自动用 `aarch64-linux-gnu-g++` + arm64 的 GTK3 开发库交叉编译，
产物 `Architecture: arm64`，直接 `dpkg -i` 装到 arm64 机器上即可。

## 使用

1. 确认 `ffprobe` 可用（否则窗口照常打开，但列表为空，不报错）。
2. 运行 `mediainfoviewer`，启动时自动扫描**当前工作目录**。
3. 也可以把文件/文件夹拖进窗口批量导入（会先清空列表）。
4. `Ctrl` / `Shift` 多选 → `Ctrl+C` 或右键 → `Copy`，粘贴到 Excel 等表格软件。

## 集成测试

`linux/tests/gui_selftest.cpp` 直接 `#include` 应用源码（把 `main` 改名），
驱动**真实代码路径**完成端到端校验：目录扫描 → GtkListStore 填充 → 多选 →
`CopySelection()` → 剪贴板内容 → 标题栏复制提示。

```bash
make -C linux/tests
DISPLAY=:0 ./linux/tests/gui_selftest /path/to/media   # 退出码 0 = 全部通过
```

覆盖的断言包括：`.ts` 被 m3u8 跳过、非媒体文件被忽略、多选命中 2 行、
剪贴板为 7 列 TSV 且数值正确、窗口标题出现 ✅ 提示。

## 已知差异

- 复制提示改用窗口标题（GTK 没有 Win32 那样的标题栏消息），1.5 秒后自动还原。
- 剪贴板内容为 **LF** 分行的 TSV：GTK 的剪贴板会把 CRLF 归一化成 LF
  （`gtk_selection_data_set_text` 的固有行为）。Excel / Google Sheets 粘贴正常。
- 列宽可拖拽调整，初始宽度与 Windows 版一致。
- 不支持点击表头排序（与 Windows 版一致）。
- 额外提供了命令行模式：`mediainfoviewer <目录|文件>...` 直接把结果以 TSV 打到
  标准输出，不开窗口，便于脚本化。
