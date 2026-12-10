// sUIte Templates: pressing "Player frame" on an empty design starts from
// ready-made bars instead of an empty grid.
//
// The designer has no command that creates named layers, but it can open a
// project file. So when a frame type with a template is chosen and the design
// is still empty, this module copies the template from presets/ into
// "My designs/" (so the template itself is never overwritten by Save) and
// opens the copy. The Open window that the designer shows is filled in and
// confirmed automatically.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include "../sdk/PluginAPI.h"

#include <atomic>
#include <cwchar>
#include <cwctype>
#include <string>

namespace {

const SuiteHostApiV1* g_host = nullptr;
std::wstring g_pendingTemplate;   // template file name waiting to be opened
std::wstring g_pendingCopy;       // full path of the copy to open
int g_idleTicks = 0;

std::atomic<bool> g_watching{false};
std::wstring g_watchPath;

void Log(const std::wstring& s) {
    if (g_host && SUITE_HOST_HAS_FIELD(g_host, log) && g_host->log) {
        g_host->log(g_host->context, 1, (L"[sUIte Templates] " + s).c_str());
    }
}

std::wstring AppRoot() {
    if (g_host && SUITE_HOST_HAS_FIELD(g_host, get_app_root) && g_host->get_app_root) {
        const wchar_t* r = g_host->get_app_root(g_host->context);
        if (r && *r) {
            std::wstring s = r;
            if (s.back() != L'\\' && s.back() != L'/') s += L'\\';
            return s;
        }
    }
    return L"";
}

// A frame-type button "parent_type_<key>" uses presets/frames/<key>.suiDoc
// when that file exists. No file (as for Custom frame) means an empty start.
const wchar_t kButtonPrefix[] = L"ui.click.parent_type_";

std::wstring TemplateKeyFor(const std::wstring& eventName) {
    const size_t n = std::wcslen(kButtonPrefix);
    if (eventName.size() <= n || eventName.compare(0, n, kButtonPrefix) != 0) return L"";
    return eventName.substr(n);
}

std::wstring BaseNameFor(const std::wstring& key) {
    if (key == L"settings") return L"Settings window";
    if (key == L"chat") return L"Chat widget";
    std::wstring name = key;
    if (!name.empty()) name[0] = static_cast<wchar_t>(towupper(name[0]));
    return name + L" frame";
}

bool FileExists(const std::wstring& p) {
    DWORD a = GetFileAttributesW(p.c_str());
    return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}

// --- Filling in the designer's Open window --------------------------------

struct FindDialog {
    DWORD pid;
    HWND found;
};

BOOL CALLBACK FindDialogProc(HWND w, LPARAM lp) {
    auto* f = reinterpret_cast<FindDialog*>(lp);
    DWORD pid = 0;
    GetWindowThreadProcessId(w, &pid);
    if (pid != f->pid || !IsWindowVisible(w)) return TRUE;
    wchar_t cls[64] = {};
    GetClassNameW(w, cls, 64);
    if (std::wcscmp(cls, L"#32770") != 0) return TRUE;
    f->found = w;
    return FALSE;
}

BOOL CALLBACK FindEditProc(HWND w, LPARAM lp) {
    wchar_t cls[64] = {};
    GetClassNameW(w, cls, 64);
    if (std::wcscmp(cls, L"Edit") == 0) {
        *reinterpret_cast<HWND*>(lp) = w;
        return FALSE;
    }
    return TRUE;
}

DWORD WINAPI WatchThread(LPVOID) {
    const std::wstring path = g_watchPath;
    for (int i = 0; i < 100 && g_watching; ++i) {   // up to 10 seconds
        Sleep(100);
        FindDialog f{GetCurrentProcessId(), nullptr};
        EnumWindows(&FindDialogProc, reinterpret_cast<LPARAM>(&f));
        if (!f.found) continue;
        Sleep(150);   // let the window finish setting itself up
        HWND edit = nullptr;
        EnumChildWindows(f.found, &FindEditProc, reinterpret_cast<LPARAM>(&edit));
        if (!edit) continue;
        SendMessageW(edit, WM_SETTEXT, 0, reinterpret_cast<LPARAM>(path.c_str()));
        PostMessageW(f.found, WM_COMMAND, IDOK, 0);
        break;
    }
    g_watching = false;
    return 0;
}

// --- Starting from a template ---------------------------------------------

// The designer keeps calling on_idle while its Open window is showing, so
// the job is taken off the queue first and guarded against starting twice.
bool g_busy = false;

void OpenTemplateCopy(const std::wstring& key) {
    const std::wstring root = AppRoot();
    if (root.empty()) return;
    const std::wstring source = root + L"presets\\frames\\" + key + L".suiDoc";
    if (!FileExists(source)) return;   // no template for this frame type: start empty
    const std::wstring folder = root + L"My designs\\";
    CreateDirectoryW(folder.c_str(), nullptr);
    std::wstring copy;
    for (int n = 1; n < 1000; ++n) {
        copy = folder + BaseNameFor(key) + L" " + std::to_wstring(n) + L".suiDoc";
        if (!FileExists(copy)) break;
    }
    if (!CopyFileW(source.c_str(), copy.c_str(), TRUE)) {
        Log(L"Could not copy the template to " + copy);
        return;
    }
    if (!SUITE_HOST_HAS_FIELD(g_host, invoke_host) || !g_host->invoke_host) return;

    g_watchPath = copy;
    g_watching = true;
    HANDLE t = CreateThread(nullptr, 0, &WatchThread, nullptr, 0, nullptr);
    if (t) CloseHandle(t);
    Log(L"Starting from template " + key + L" as " + copy);
    g_host->invoke_host(g_host->context, L"document.open", nullptr, 0);
    g_watching = false;
}

// --- Module callbacks -----------------------------------------------------

int32_t SUITE_PLUGIN_CALL Initialize(const SuiteHostApiV1* host) {
    g_host = host;
    return 1;
}

void SUITE_PLUGIN_CALL Shutdown() {
    g_watching = false;
    g_host = nullptr;
}

int32_t SUITE_PLUGIN_CALL OnEvent(const wchar_t* name, const wchar_t*) {
    if (!name || !g_host || g_busy) return 0;
    const std::wstring key = TemplateKeyFor(name);
    if (key.empty()) return 0;
    // Only an empty design gets the template; existing work is never replaced.
    if (!SUITE_HOST_HAS_FIELD(g_host, document_count) || !g_host->document_count) return 0;
    if (g_host->document_count(g_host->context) != 0) return 0;
    g_pendingTemplate = key;
    g_idleTicks = 0;
    return 0;   // let the designer finish its own handling of the click first
}

void SUITE_PLUGIN_CALL OnIdle(double) {
    if (g_pendingTemplate.empty() || g_busy) return;
    if (++g_idleTicks < 2) return;   // run after the click has been fully handled
    const std::wstring key = g_pendingTemplate;
    g_pendingTemplate.clear();
    g_busy = true;
    OpenTemplateCopy(key);
    g_busy = false;
}

SuitePluginDescriptorV1 g_descriptor{};

}  // namespace

extern "C" SUITE_PLUGIN_EXPORT const SuitePluginDescriptorV1* SUITE_PLUGIN_CALL
SuitePlugin_Entry(uint32_t requestedAbi, const SuiteHostApiV1*) {
    if (requestedAbi != SUITE_PLUGIN_ABI_VERSION) return nullptr;
    g_descriptor.struct_size = sizeof(g_descriptor);
    g_descriptor.abi_version = SUITE_PLUGIN_ABI_VERSION;
    g_descriptor.id = L"suite.templates";
    g_descriptor.name = L"sUIte Templates";
    g_descriptor.version = L"1.0.0";
    g_descriptor.initialize = &Initialize;
    g_descriptor.shutdown = &Shutdown;
    g_descriptor.on_event = &OnEvent;
    g_descriptor.on_idle = &OnIdle;
    return &g_descriptor;
}
