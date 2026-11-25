// MediaInfoViewer - Linux (GTK3) port
//
// A GTK3 re-implementation of the Win32 MediaInfoViewer. The Windows version
// (MediaInfoViewer/MediaInfoViewer.cpp) is left untouched; this file is a
// separate translation unit that mirrors the same behaviour:
//   - scans the current working directory on startup (background thread)
//   - probes each file with an external `ffprobe` and parses its `flat` output
//   - shows the result in a 7-column tree view
//   - multi-select + copy to clipboard as TSV
//   - skips .ts segments when a .m3u8 playlist is present
//
// Build:  make            (see Makefile in this directory)

#include <gtk/gtk.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <memory>
#include <sstream>
#include <string>
#include <sys/stat.h>
#include <thread>
#include <vector>

namespace {

constexpr int kColumnCount = 7;

const char* const kDefaultTitle =
    "Media Info Viewer (Supports Multi-select Copy & Smart M3U8 Skip)";
const char* const kCopiedTitle = "\xE2\x9C\x85 Successfully copied to clipboard!";

struct MediaInfo {
    std::string fileName;
    std::string type;
    std::string codec;
    std::string duration;
    std::string resOrSample;
    std::string fpsOrCh;
    std::string bitRate;
};

GtkWidget* g_window = nullptr;
GtkWidget* g_tree_view = nullptr;
GtkListStore* g_store = nullptr;
std::atomic<bool> g_running{true};

// ---------------------------------------------------------------------------
// ffprobe invocation & parsing
// ---------------------------------------------------------------------------

// Quote a path so it can be safely embedded in a shell command line.
std::string ShellQuote(const std::string& value) {
    std::string out = "'";
    for (char c : value) {
        if (c == '\'')
            out += "'\\''";
        else
            out += c;
    }
    out += "'";
    return out;
}

// Run a command and capture its stdout.
std::string ExecCmd(const std::string& cmd) {
    std::string result;
    FILE* pipe = popen(cmd.c_str(), "r");
    if (!pipe) return result;

    char buffer[4096];
    size_t read = 0;
    while ((read = fread(buffer, 1, sizeof(buffer) - 1, pipe)) > 0)
        result.append(buffer, read);

    pclose(pipe);
    return result;
}

// Locate `key=` inside ffprobe's flat output and strip the surrounding quotes.
// Mirrors GetValue() of the Windows build; returns "-" when the key is absent.
std::string GetValue(const std::string& text, const std::string& key) {
    const std::string prefix = key + "=";
    size_t pos = 0;
    while (pos <= text.size()) {
        size_t eol = text.find('\n', pos);
        std::string line = text.substr(
            pos, eol == std::string::npos ? std::string::npos : eol - pos);
        if (!line.empty() && line.back() == '\r') line.pop_back();

        if (line.size() >= prefix.size() &&
            line.compare(0, prefix.size(), prefix) == 0) {
            std::string value = line.substr(prefix.size());
            if (!value.empty() && value.front() == '"') {
                value = value.substr(1);
                size_t end = value.find('"');
                if (end != std::string::npos) value = value.substr(0, end);
            }
            return value;
        }

        if (eol == std::string::npos) break;
        pos = eol + 1;
    }
    return "-";
}

std::string FormatDuration(const std::string& secStr) {
    if (secStr == "-" || secStr == "N/A") return secStr;
    try {
        double totalSeconds = std::stod(secStr);
        int h = static_cast<int>(totalSeconds / 3600);
        int m = (static_cast<int>(totalSeconds) % 3600) / 60;
        int s = static_cast<int>(totalSeconds) % 60;
        int ms = static_cast<int>((totalSeconds - static_cast<int>(totalSeconds)) * 1000);

        char buf[64];
        snprintf(buf, sizeof(buf), "%02d:%02d:%02d.%03d", h, m, s, ms);
        return buf;
    } catch (...) {
        return "-";
    }
}

std::string FormatFps(const std::string& fpsStr) {
    if (fpsStr == "-") return "-";
    size_t slash = fpsStr.find('/');
    if (slash != std::string::npos) {
        try {
            double num = std::stod(fpsStr.substr(0, slash));
            double den = std::stod(fpsStr.substr(slash + 1));
            if (den != 0) {
                char buf[32];
                snprintf(buf, sizeof(buf), "%.2f fps", num / den);
                return buf;
            }
        } catch (...) {
            // fall through to the raw value
        }
    }
    return fpsStr + " fps";
}

std::string LowerExtension(const std::string& fileName) {
    size_t dot = fileName.find_last_of('.');
    if (dot == std::string::npos) return "";
    std::string ext = fileName.substr(dot);
    std::transform(ext.begin(), ext.end(), ext.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return ext;
}

std::string BaseName(const std::string& path) {
    size_t slash = path.find_last_of('/');
    return (slash != std::string::npos) ? path.substr(slash + 1) : path;
}

bool IsDirectory(const std::string& path) {
    struct stat st;
    if (::stat(path.c_str(), &st) != 0) return false;
    return S_ISDIR(st.st_mode);
}

// ---------------------------------------------------------------------------
// UI helpers
// ---------------------------------------------------------------------------

gboolean RestoreTitle(gpointer /*data*/) {
    if (g_window && g_running.load())
        gtk_window_set_title(GTK_WINDOW(g_window), kDefaultTitle);
    return G_SOURCE_REMOVE;
}

// Copy every selected row to the clipboard as tab separated values.
void CopySelection() {
    GtkTreeSelection* selection =
        gtk_tree_view_get_selection(GTK_TREE_VIEW(g_tree_view));
    GtkTreeModel* model = nullptr;
    GList* rows = gtk_tree_selection_get_selected_rows(selection, &model);
    if (!rows) return;

    std::string clipText;
    for (GList* item = rows; item; item = item->next) {
        GtkTreePath* path = static_cast<GtkTreePath*>(item->data);
        GtkTreeIter iter;
        if (!gtk_tree_model_get_iter(model, &iter, path)) continue;

        for (int col = 0; col < kColumnCount; ++col) {
            gchar* text = nullptr;
            gtk_tree_model_get(model, &iter, col, &text, -1);
            if (col > 0) clipText += '\t';
            if (text) clipText += text;
            g_free(text);
        }
        clipText += "\r\n";
    }
    g_list_free_full(rows, reinterpret_cast<GDestroyNotify>(gtk_tree_path_free));

    if (clipText.empty()) return;

    // NOTE: GTK normalises CRLF to LF on the clipboard, so the rows arrive in
    // Excel/Sheets with LF line endings. Both applications accept that.
    gtk_clipboard_set_text(gtk_clipboard_get(GDK_SELECTION_CLIPBOARD),
                           clipText.c_str(), -1);
    if (g_window) {
        gtk_window_set_title(GTK_WINDOW(g_window), kCopiedTitle);
        g_timeout_add(1500, RestoreTitle, nullptr);
    }
}

void OnCopyActivate(GtkWidget* /*widget*/, gpointer /*data*/) { CopySelection(); }

gboolean OnDeleteEvent(GtkWidget* /*widget*/, GdkEvent* /*event*/, gpointer /*data*/) {
    g_running.store(false);
    return FALSE;
}

void OnDestroy(GtkWidget* /*widget*/, gpointer /*data*/) {
    g_running.store(false);
    gtk_main_quit();
}

// ---------------------------------------------------------------------------
// Scanning
// ---------------------------------------------------------------------------

gboolean AppendItem(gpointer data) {
    std::unique_ptr<MediaInfo> info(static_cast<MediaInfo*>(data));
    if (!g_running.load() || !g_store) return G_SOURCE_REMOVE;

    GtkTreeIter iter;
    gtk_list_store_append(g_store, &iter);
    gtk_list_store_set(g_store, &iter,
                       0, info->fileName.c_str(),
                       1, info->type.c_str(),
                       2, info->codec.c_str(),
                       3, info->duration.c_str(),
                       4, info->resOrSample.c_str(),
                       5, info->fpsOrCh.c_str(),
                       6, info->bitRate.c_str(),
                       -1);
    return G_SOURCE_REMOVE;
}

// Probe one file and fill `out`. Returns false when the file carries neither a
// video nor an audio stream (such files are silently ignored).
bool AnalyzeFile(const std::string& fullPath, const std::string& fileName,
                 MediaInfo& out) {
    const std::string cmd = "ffprobe -v quiet -print_format flat -show_format "
                            "-show_streams " +
                            ShellQuote(fullPath) + " 2>/dev/null";
    const std::string output = ExecCmd(cmd);
    if (output.empty()) return false;

    const bool hasVideo = output.find("codec_type=\"video\"") != std::string::npos;
    const bool hasAudio = output.find("codec_type=\"audio\"") != std::string::npos;
    if (!hasVideo && !hasAudio) return false;

    MediaInfo& info = out;
    info.fileName = fileName;
    info.duration = FormatDuration(GetValue(output, "format.duration"));

    const std::string bitRateStr = GetValue(output, "format.bit_rate");
    if (bitRateStr == "N/A") {
        info.bitRate = "N/A";
    } else if (bitRateStr != "-") {
        try {
            info.bitRate =
                std::to_string(std::stoi(bitRateStr) / 1000) + " kbps";
        } catch (...) {
            info.bitRate = "-";
        }
    } else {
        info.bitRate = "-";
    }

    if (hasVideo) {
        info.type = "Video";
        info.codec = GetValue(output, "streams.stream.0.codec_name");
        const std::string w = GetValue(output, "streams.stream.0.width");
        const std::string h = GetValue(output, "streams.stream.0.height");
        info.resOrSample = (w != "-" && h != "-") ? (w + " x " + h) : "-";

        std::string fpsStr = GetValue(output, "streams.stream.0.avg_frame_rate");
        if (fpsStr == "-" || fpsStr == "0/0")
            fpsStr = GetValue(output, "streams.stream.0.r_frame_rate");
        info.fpsOrCh = FormatFps(fpsStr);
    } else if (hasAudio) {
        info.type = "Audio";
        info.codec = GetValue(output, "streams.stream.0.codec_name");
        info.resOrSample = GetValue(output, "streams.stream.0.sample_rate") + " Hz";
        info.fpsOrCh = GetValue(output, "streams.stream.0.channels") + " ch";
    }

    return true;
}

// Rows are handed over through this sink: the GUI posts them to the GTK main
// loop, the command line mode prints them.
using RowSink = std::function<void(MediaInfo&&)>;

void PostToGui(MediaInfo&& info) {
    g_idle_add(AppendItem, new MediaInfo(std::move(info)));
}

// Scan the top level of a directory. Skips .ts segments when a .m3u8 playlist
// lives in the same directory.
void ScanDirectory(const std::string& dirPath, const RowSink& sink) {
    std::string baseDir = dirPath;
    if (!baseDir.empty() && baseDir.back() != '/') baseDir += '/';

    GDir* dir = g_dir_open(baseDir.c_str(), 0, nullptr);
    if (!dir) return;

    std::vector<std::string> files;
    bool hasM3u8 = false;
    const char* entry = nullptr;
    while ((entry = g_dir_read_name(dir)) != nullptr) {
        const std::string full = baseDir + entry;
        if (IsDirectory(full)) continue;
        files.push_back(entry);
        if (LowerExtension(entry) == ".m3u8") hasM3u8 = true;
    }
    g_dir_close(dir);

    for (const std::string& fileName : files) {
        if (hasM3u8 && LowerExtension(fileName) == ".ts") continue;
        MediaInfo info;
        if (AnalyzeFile(baseDir + fileName, fileName, info))
            sink(std::move(info));
    }
}

// Handle a drag & drop batch: directories are scanned, loose files probed.
void ProcessDroppedPaths(const std::vector<std::string>& paths) {
    std::thread worker([paths]() {
        bool hasM3u8 = false;
        std::vector<std::string> individualFiles;

        for (const std::string& path : paths) {
            if (IsDirectory(path)) {
                ScanDirectory(path, PostToGui);
            } else {
                individualFiles.push_back(path);
                if (LowerExtension(path) == ".m3u8") hasM3u8 = true;
            }
        }

        for (const std::string& path : individualFiles) {
            if (hasM3u8 && LowerExtension(path) == ".ts") continue;
            MediaInfo info;
            if (AnalyzeFile(path, BaseName(path), info)) PostToGui(std::move(info));
        }
    });
    worker.detach();
}

void OnDragDataReceived(GtkWidget* /*widget*/, GdkDragContext* context, int /*x*/,
                        int /*y*/, GtkSelectionData* selection, guint /*info*/,
                        guint time) {
    std::vector<std::string> paths;
    gchar** uris = gtk_selection_data_get_uris(selection);
    if (uris) {
        for (int i = 0; uris[i]; ++i) {
            GError* error = nullptr;
            gchar* path = g_filename_from_uri(uris[i], nullptr, &error);
            if (path) {
                paths.push_back(path);
                g_free(path);
            }
            if (error) g_error_free(error);
        }
        g_strfreev(uris);
    }

    gtk_drag_finish(context, TRUE, FALSE, time);

    if (paths.empty()) return;
    gtk_list_store_clear(g_store);
    ProcessDroppedPaths(paths);
}

// ---------------------------------------------------------------------------
// Context menu & key bindings
// ---------------------------------------------------------------------------

void OnViewButtonPress(GtkWidget* /*widget*/, GdkEventButton* event, gpointer /*data*/) {
    if (event->type != GDK_BUTTON_PRESS || event->button != GDK_BUTTON_SECONDARY)
        return;

    GtkTreeSelection* selection =
        gtk_tree_view_get_selection(GTK_TREE_VIEW(g_tree_view));
    if (!gtk_tree_selection_count_selected_rows(selection)) return;

    GtkWidget* menu = gtk_menu_new();
    GtkWidget* item = gtk_menu_item_new_with_label("Copy");
    g_signal_connect(item, "activate", G_CALLBACK(OnCopyActivate), nullptr);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), item);
    gtk_widget_show_all(menu);

    g_signal_connect(menu, "selection-done", G_CALLBACK(gtk_widget_destroy), nullptr);
    gtk_menu_popup_at_pointer(GTK_MENU(menu), reinterpret_cast<GdkEvent*>(event));
}

gboolean OnKeyPress(GtkWidget* /*widget*/, GdkEventKey* event, gpointer /*data*/) {
    if (event->keyval == GDK_KEY_c &&
        (event->state & GDK_CONTROL_MASK) != 0) {
        CopySelection();
        return TRUE;
    }
    return FALSE;
}

// ---------------------------------------------------------------------------
// Window construction
// ---------------------------------------------------------------------------

void ApplyStyle() {
    GtkCssProvider* provider = gtk_css_provider_new();
    gtk_css_provider_load_from_data(
        provider,
        "treeview.view { -GtkTreeView-odd-row-color: #f5f5f5; }\n"
        "treeview.view:hover { background-color: #e8f0fe; }\n"
        "treeview.view:selected { background-color: #316AC5; color: #ffffff; }\n",
        -1, nullptr);
    gtk_style_context_add_provider_for_screen(
        gdk_screen_get_default(),
        GTK_STYLE_PROVIDER(provider),
        GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    g_object_unref(provider);
}

void OnWindowRealize(GtkWidget* /*widget*/, gpointer /*data*/) {
    gtk_widget_grab_focus(g_tree_view);
}

GtkWidget* BuildTreeView() {
    g_store = gtk_list_store_new(kColumnCount, G_TYPE_STRING, G_TYPE_STRING,
                                  G_TYPE_STRING, G_TYPE_STRING, G_TYPE_STRING,
                                  G_TYPE_STRING, G_TYPE_STRING);

    g_tree_view = gtk_tree_view_new_with_model(GTK_TREE_MODEL(g_store));
    gtk_tree_view_set_headers_visible(GTK_TREE_VIEW(g_tree_view), TRUE);
    gtk_tree_view_set_enable_search(GTK_TREE_VIEW(g_tree_view), TRUE);
    gtk_tree_view_set_search_column(GTK_TREE_VIEW(g_tree_view), 0);
    // Same look as the Win32 build (LVS_EX_GRIDLINES).
    gtk_tree_view_set_grid_lines(GTK_TREE_VIEW(g_tree_view),
                                 GTK_TREE_VIEW_GRID_LINES_BOTH);

    GtkTreeSelection* selection =
        gtk_tree_view_get_selection(GTK_TREE_VIEW(g_tree_view));
    gtk_tree_selection_set_mode(selection, GTK_SELECTION_MULTIPLE);

    const char* headers[kColumnCount] = {"File Name",           "Type",
                                         "Codec",               "Duration",
                                         "Resolution/Sample Rate", "FPS/Channels",
                                         "Bitrate"};
    const int widths[kColumnCount] = {200, 80, 80, 100, 150, 100, 100};

    for (int i = 0; i < kColumnCount; ++i) {
        GtkCellRenderer* renderer = gtk_cell_renderer_text_new();
        GtkTreeViewColumn* column = gtk_tree_view_column_new_with_attributes(
            headers[i], renderer, "text", i, nullptr);
        gtk_tree_view_column_set_resizable(column, TRUE);
        gtk_tree_view_column_set_fixed_width(column, widths[i]);
        gtk_tree_view_column_set_sizing(column, GTK_TREE_VIEW_COLUMN_FIXED);
        gtk_tree_view_append_column(GTK_TREE_VIEW(g_tree_view), column);
    }

    // Ctrl+C copies the selection.
    g_signal_connect(g_tree_view, "key-press-event", G_CALLBACK(OnKeyPress),
                     nullptr);

    g_signal_connect(g_tree_view, "button-press-event",
                     G_CALLBACK(OnViewButtonPress), nullptr);

    // Accept files dropped onto the list.
    gtk_drag_dest_set(g_tree_view, GTK_DEST_DEFAULT_ALL, nullptr, 0,
                      GDK_ACTION_COPY);
    gtk_drag_dest_add_uri_targets(g_tree_view);
    g_signal_connect(g_tree_view, "drag-data-received",
                     G_CALLBACK(OnDragDataReceived), nullptr);

    return g_tree_view;
}

void OnWindowRealized(GtkWidget* /*widget*/, gpointer /*data*/) {
    // Kick off the startup scan of the current working directory.
    std::thread worker([]() { ScanDirectory(".", PostToGui); });
    worker.detach();
}

// Command line mode: `mediainfoviewer <dir> [...]` prints the same rows as
// TSV instead of opening the window (useful for scripting and testing).
int RunCommandLine(int argc, char* argv[]) {
    RowSink sink = [](MediaInfo&& info) {
        std::printf("%s\t%s\t%s\t%s\t%s\t%s\t%s\n", info.fileName.c_str(),
                    info.type.c_str(), info.codec.c_str(), info.duration.c_str(),
                    info.resOrSample.c_str(), info.fpsOrCh.c_str(),
                    info.bitRate.c_str());
    };
    for (int i = 1; i < argc; ++i) {
        const std::string target = argv[i];
        if (IsDirectory(target)) {
            ScanDirectory(target, sink);
        } else {
            MediaInfo info;
            if (AnalyzeFile(target, BaseName(target), info)) sink(std::move(info));
        }
    }
    return 0;
}

}  // namespace

int main(int argc, char* argv[]) {
    if (argc > 1) return RunCommandLine(argc, argv);

    gtk_init(&argc, &argv);

    g_window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(GTK_WINDOW(g_window), kDefaultTitle);
    gtk_window_set_default_size(GTK_WINDOW(g_window), 850, 450);

    GtkWidget* tree = BuildTreeView();
    gtk_container_add(GTK_CONTAINER(g_window), tree);

    g_signal_connect(g_window, "destroy", G_CALLBACK(OnDestroy), nullptr);
    g_signal_connect(g_window, "delete-event", G_CALLBACK(OnDeleteEvent), nullptr);
    g_signal_connect(g_window, "realize", G_CALLBACK(OnWindowRealized), nullptr);
    g_signal_connect(g_window, "map", G_CALLBACK(OnWindowRealize), nullptr);

    ApplyStyle();
    gtk_widget_show_all(g_window);

    gtk_main();
    return 0;
}
