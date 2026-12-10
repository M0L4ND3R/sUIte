// sUIte Export module: entry point and the "suite.export" command.
//
// Export flow:
//   1. Read every shape from the open design (plugin document API).
//   2. Load the answers from the last export (Settings.cpp).
//   3. Option B: read names and types from the saved .suiDoc (ProjectScan.cpp).
//   4. Option C: show the export window so the person can check or set
//      everything the plugin API does not expose (Dialog.cpp).
//   5. Write the addon folder to the project and/or WoW AddOns folder (Writer.cpp).

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include "Model.h"

#include <cwchar>

// Windows libraries this module uses (other compilers take them on the command line).
#ifdef _MSC_VER
#pragma comment(lib, "user32.lib")
#pragma comment(lib, "comdlg32.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "gdi32.lib")
#endif

namespace sx {

namespace {
const SuiteHostApiV1* g_host = nullptr;
SuitePluginDescriptorV1 g_descriptor{};
}

const SuiteHostApiV1* Host() { return g_host; }

void Log(uint32_t level, const std::wstring& message) {
    if (g_host && SUITE_HOST_HAS_FIELD(g_host, log) && g_host->log) {
        std::wstring line = L"[sUIte Export] " + message;
        g_host->log(g_host->context, level, line.c_str());
    }
}

std::wstring ModuleFolder() {
    HMODULE self = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(&ModuleFolder), &self)) {
        return L"";
    }
    std::wstring path(MAX_PATH, L'\0');
    for (;;) {
        DWORD got = GetModuleFileNameW(self, &path[0], static_cast<DWORD>(path.size()));
        if (got == 0) return L"";
        if (got < path.size()) { path.resize(got); break; }
        path.resize(path.size() * 2);
    }
    size_t slash = path.find_last_of(L"\\/");
    return slash == std::wstring::npos ? L"" : path.substr(0, slash);
}

std::wstring AppRoot() {
    std::wstring root;
    if (g_host && SUITE_HOST_HAS_FIELD(g_host, get_app_root) && g_host->get_app_root) {
        const wchar_t* r = g_host->get_app_root(g_host->context);
        if (r) root = r;
    }
    while (!root.empty() && (root.back() == L'\\' || root.back() == L'/')) root.pop_back();
    return root;
}

void* HostWindow() {
    if (g_host && SUITE_HOST_HAS_FIELD(g_host, get_native_window) && g_host->get_native_window) {
        return g_host->get_native_window(g_host->context);
    }
    return nullptr;
}

void Box::Add(double x, double y) {
    if (empty) {
        x0 = x1 = x;
        y0 = y1 = y;
        empty = false;
        return;
    }
    if (x < x0) x0 = x;
    if (x > x1) x1 = x;
    if (y < y0) y0 = y;
    if (y > y1) y1 = y;
}

void Box::Add(const Box& other) {
    if (other.empty) return;
    Add(other.x0, other.y0);
    Add(other.x1, other.y1);
}

const std::vector<ValueInfo>& Values() {
    // key, label, stat, text format, can be a bar, player only
    static const std::vector<ValueInfo> values = {
        {L"",               L"(nothing)",                 L"",       nullptr,    false, false},
        {L"health",         L"Health (current / max)",    L"health", nullptr,    true,  false},
        {L"health.percent", L"Health %",                  L"health", L"percent", true,  false},
        {L"health.current", L"Health (current)",          L"health", L"current", true,  false},
        {L"power",          L"Power (current / max)",     L"power",  nullptr,    true,  false},
        {L"power.percent",  L"Power %",                   L"power",  L"percent", true,  false},
        {L"xp",             L"XP (current / max)",        L"xp",     nullptr,    true,  true},
        {L"xp.percent",     L"XP %",                      L"xp",     L"percent", true,  true},
        {L"xp.full",        L"XP (current / max and %)",  L"xp",     L"full",    true,  true},
        {L"name",           L"Name",                      L"name",   nullptr,    false, false},
        {L"level",          L"Level",                     L"level",  nullptr,    false, false},
    };
    return values;
}

const ValueInfo* FindValue(const std::wstring& key) {
    for (const ValueInfo& v : Values()) {
        if (key == v.key) return &v;
    }
    return nullptr;
}

const std::vector<const wchar_t*>& Units() {
    static const std::vector<const wchar_t*> units = {
        L"", L"player", L"target", L"focus", L"pet", L"targettarget", L"focustarget",
        L"party1", L"party2", L"party3", L"party4",
        L"boss1", L"boss2", L"boss3", L"boss4", L"boss5",
        L"arena1", L"arena2", L"arena3",
    };
    return units;
}

namespace {

void ShowMessage(const std::wstring& text, const wchar_t* title, UINT icon) {
    MessageBoxW(static_cast<HWND>(HostWindow()), text.c_str(), title, MB_OK | icon);
}

void RunExport() {
    ExportJob job;
    std::wstring error;
    if (!CollectLayers(job.layers, error)) {
        ShowMessage(error, L"Export", MB_ICONWARNING);
        return;
    }
    if (job.layers.empty()) {
        ShowMessage(L"There is nothing to export yet.\n\nDraw something on the canvas first.", L"Export",
                    MB_ICONINFORMATION);
        return;
    }

    LoadSettings(job);
    if (!job.projectFile.empty()) {
        ApplyHints(ScanProjectFile(job.projectFile), job, false);
    }

    if (!RunExportDialog(HostWindow(), job)) {
        Log(1, L"Export cancelled.");
        return;
    }
    SaveSettings(job);

    std::wstring report;
    bool ok = WriteExport(job, report);
    Log(ok ? 1 : 2, report);
    ShowMessage(report, ok ? L"Export finished" : L"Export problem", ok ? MB_ICONINFORMATION : MB_ICONWARNING);
}

int32_t SUITE_PLUGIN_CALL Initialize(const SuiteHostApiV1* host) {
    g_host = host;
    Log(1, L"Loaded. The Export button runs suite.export.");
    return 1;
}

void SUITE_PLUGIN_CALL Shutdown() {
    g_host = nullptr;
}

int32_t SUITE_PLUGIN_CALL OnCommand(const wchar_t* command, const wchar_t* const*, uint32_t) {
    if (!command || std::wcscmp(command, L"suite.export") != 0) return 0;
    if (!g_host) return 1;
    try {
        RunExport();
    } catch (...) {
        // Never let an exception cross the C ABI into the host.
        ShowMessage(L"Export stopped because of an unexpected error. Nothing else was changed.", L"Export problem",
                    MB_ICONERROR);
    }
    return 1;
}

}  // namespace
}  // namespace sx

extern "C" SUITE_PLUGIN_EXPORT const SuitePluginDescriptorV1* SUITE_PLUGIN_CALL
SuitePlugin_Entry(uint32_t requestedAbi, const SuiteHostApiV1*) {
    if (requestedAbi != SUITE_PLUGIN_ABI_VERSION) return nullptr;
    SuitePluginDescriptorV1& d = sx::g_descriptor;
    d.struct_size = static_cast<uint32_t>(sizeof(d));
    d.abi_version = SUITE_PLUGIN_ABI_VERSION;
    d.id = L"suite.export";
    d.name = L"sUIte Export";
    d.version = L"1.0.0";
    d.initialize = &sx::Initialize;
    d.shutdown = &sx::Shutdown;
    d.on_command = &sx::OnCommand;
    return &d;
}
