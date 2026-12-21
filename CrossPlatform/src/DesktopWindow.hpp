#pragma once

#include <atomic>
#include <cstdlib>
#include <iostream>
#include <string>
#include <thread>
#include <vector>

#if defined(_WIN32)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <shellapi.h>
#elif defined(__linux__)
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#if defined(OPENROOM_USE_WEBKITGTK)
#include <gtk/gtk.h>
#include <webkit2/webkit2.h>
#endif
#endif

namespace openroom::desktop {

// Launches the native desktop window hosting the Open Room UI URL.
// Returns true if a blocking native GUI loop ran (e.g., GTK+WebKitGTK) and exited cleanly,
// or false if the caller should wait on signal/console until shutdown.
inline bool runDesktopWindow(const std::string& url, std::atomic<bool>& shutdownFlag) {
#if defined(__linux__) && defined(OPENROOM_USE_WEBKITGTK)
    int argc = 0;
    char** argv = nullptr;
    if (gtk_init_check(&argc, &argv)) {
        GtkWidget* win = gtk_window_new(GTK_WINDOW_TOPLEVEL);
        gtk_window_set_title(GTK_WINDOW(win), "Open Room DAW");
        gtk_window_set_default_size(GTK_WINDOW(win), 1420, 860);

        GdkRGBA bg{0.145, 0.176, 0.204, 1.0};
        GtkWidget* webview = webkit_web_view_new();
        webkit_web_view_set_background_color(WEBKIT_WEB_VIEW(webview), &bg);
        webkit_web_view_load_uri(WEBKIT_WEB_VIEW(webview), url.c_str());

        gtk_container_add(GTK_CONTAINER(win), webview);
        g_signal_connect(win, "destroy", G_CALLBACK(gtk_main_quit), nullptr);
        gtk_widget_show_all(win);

        gtk_main();
        shutdownFlag.store(true, std::memory_order_release);
        return true;
    }
#endif

#if defined(_WIN32)
    // Try launching Microsoft Edge or Chrome in frameless --app desktop window mode first
    auto launchWinAppMode = [&](const wchar_t* exeName) -> bool {
        std::wstring wurl(url.begin(), url.end());
        std::wstring args = L"--app=\"" + wurl + L"\" --window-size=1420,860";
        HINSTANCE res = ShellExecuteW(nullptr, L"open", exeName, args.c_str(), nullptr, SW_SHOWNORMAL);
        return reinterpret_cast<intptr_t>(res) > 32;
    };
    if (!launchWinAppMode(L"msedge.exe") && !launchWinAppMode(L"chrome.exe")) {
        std::wstring wurl(url.begin(), url.end());
        ShellExecuteW(nullptr, L"open", wurl.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
    }
    (void)shutdownFlag;
    return false;
#elif defined(__linux__)
    // Try Chromium / Chrome / Edge in --app mode, then fall back to xdg-open
    auto tryExecDetached = [](const std::vector<std::string>& args) -> bool {
        const pid_t pid = fork();
        if (pid < 0) return false;
        if (pid == 0) {
            std::vector<char*> argv;
            argv.reserve(args.size() + 1);
            for (const auto& a : args) argv.push_back(const_cast<char*>(a.c_str()));
            argv.push_back(nullptr);
            execvp(argv[0], argv.data());
            _exit(127);
        }
        return true;
    };

    const std::string appFlag = "--app=" + url;
    const char* browsers[] = {"chromium", "chromium-browser", "google-chrome", "microsoft-edge"};
    bool launched = false;
    for (const char* b : browsers) {
        std::string cmd = std::string("command -v ") + b + " >/dev/null 2>&1";
        if (std::system(cmd.c_str()) == 0) {
            launched = tryExecDetached({b, appFlag, "--window-size=1420,860"});
            if (launched) break;
        }
    }
    if (!launched) {
        tryExecDetached({"xdg-open", url});
    }
    (void)shutdownFlag;
    return false;
#else
    (void)url;
    (void)shutdownFlag;
    return false;
#endif
}

} // namespace openroom::desktop
