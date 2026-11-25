// GUI integration test for the GTK3 MediaInfoViewer.
//
// The application lives in a single translation unit, so the test includes it
// directly (with `main` renamed) and drives the *real* code paths:
// gtk_tree_view / GtkListStore population, multi-selection, CopySelection(),
// the clipboard transfer and the "copied" title feedback.
//
// Build & run:
//   make -C linux/tests
//   DISPLAY=:0 ./linux/tests/gui_selftest /tmp/mivtest
//
// Exit code 0 = all checks passed.

#define main mediainfoviewer_main
#include "../MediaInfoViewerLinux.cpp"
#undef main

#include <cstdio>

namespace {

int g_failures = 0;

void Check(bool condition, const char* what) {
    std::printf("[%s] %s\n", condition ? " OK " : "FAIL", what);
    if (!condition) ++g_failures;
}

void DrainEvents(int iterations = 2000) {
    for (int i = 0; i < iterations && gtk_events_pending(); ++i)
        gtk_main_iteration_do(FALSE);
}

}  // namespace

int main(int argc, char** argv) {
    gtk_init(&argc, &argv);

    const std::string dir = (argc > 1) ? argv[1] : ".";

    g_window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    GtkWidget* tree = BuildTreeView();
    gtk_container_add(GTK_CONTAINER(g_window), tree);
    gtk_widget_show_all(g_window);
    DrainEvents();

    // --- scan a directory through the GUI code path -------------------------
    ScanDirectory(dir, PostToGui);
    DrainEvents();

    GtkTreeModel* model = gtk_tree_view_get_model(GTK_TREE_VIEW(g_tree_view));
    const gint rows = gtk_tree_model_iter_n_children(model, nullptr);
    std::printf("rows found: %d\n", rows);
    Check(rows == 2, "two media files are listed (mp3 + mp4)");

    // The .ts segment must have been skipped because a .m3u8 is present, and
    // the .txt file must have been ignored (no audio/video stream).
    bool sawTs = false, sawTxt = false;
    GtkTreeIter iter;
    gboolean valid = gtk_tree_model_get_iter_first(model, &iter);
    while (valid) {
        gchar* name = nullptr;
        gtk_tree_model_get(model, &iter, 0, &name, -1);
        if (name) {
            if (g_str_has_suffix(name, ".ts")) sawTs = true;
            if (g_str_has_suffix(name, ".txt")) sawTxt = true;
            g_free(name);
        }
        valid = gtk_tree_model_iter_next(model, &iter);
    }
    Check(!sawTs, ".ts segment skipped (m3u8 playlist present)");
    Check(!sawTxt, "non media file ignored");

    // --- multi selection ----------------------------------------------------
    GtkTreeSelection* selection =
        gtk_tree_view_get_selection(GTK_TREE_VIEW(g_tree_view));
    Check(gtk_tree_selection_count_selected_rows(selection) == 0,
          "nothing selected initially");
    gtk_tree_selection_select_all(selection);
    DrainEvents();
    Check(gtk_tree_selection_count_selected_rows(selection) == 2,
          "Ctrl+A style multi-select picks both rows");

    // --- copy ---------------------------------------------------------------
    CopySelection();
    DrainEvents();

    gchar* clip = gtk_clipboard_wait_for_text(
        gtk_clipboard_get(GDK_SELECTION_CLIPBOARD));
    const std::string clipText = clip ? clip : "";
    g_free(clip);

    std::printf("clipboard:\n%s", clipText.c_str());
    std::printf("clipboard bytes:");
    for (unsigned char ch : clipText)
        std::printf("\\x%02x", ch);
    std::printf("\n");
    Check(clipText.find("My Movie.mp4\tVideo\th264\t") != std::string::npos,
          "video row present");
    Check(clipText.find("audio track.mp3\tAudio\tmp3\t") != std::string::npos,
          "audio row is the audio file");
    Check(clipText.find("\t1920 x 1080\t30.00 fps\t300 kbps") != std::string::npos,
          "video columns parsed (resolution / fps / bitrate)");
    Check(clipText.find("\t44100 Hz\t1 ch\t64 kbps") != std::string::npos,
          "audio columns parsed (sample rate / channels / bitrate)");
    Check(clipText.find("\n") != std::string::npos,
          "rows are separated by line breaks (paste ready for Excel)");
    Check(clipText.find("\t") != std::string::npos,
          "columns are separated by tabs (TSV)");

    const gchar* title = gtk_window_get_title(GTK_WINDOW(g_window));
    std::printf("window title: %s\n", title ? title : "");
    Check(title && g_str_has_prefix(title, "\xE2\x9C\x85"),
          "title shows the copy confirmation");

    // --- drop handler (directory import) ------------------------------------
    // ProcessDroppedPaths() is what the drag & drop handler calls once the
    // URIs have been resolved; it runs in a worker thread, so give it time.
    gtk_list_store_clear(g_store);
    ProcessDroppedPaths({dir});
    for (int i = 0; i < 200 && gtk_tree_model_iter_n_children(model, nullptr) < 2;
         ++i) {
        g_usleep(50000);
        while (gtk_events_pending()) gtk_main_iteration_do(FALSE);
    }
    const gint droppedRows = gtk_tree_model_iter_n_children(model, nullptr);
    std::printf("rows after drop: %d\n", droppedRows);
    Check(droppedRows == 2,
          "dropping a directory imports the same two media files");

    std::printf(g_failures == 0 ? "\nALL CHECKS PASSED\n" : "\n%d CHECK(S) FAILED\n",
                g_failures);
    return g_failures == 0 ? 0 : 1;
}
