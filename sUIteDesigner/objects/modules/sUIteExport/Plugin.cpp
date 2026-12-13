// sUIte Export module: entry point and the "suite.export" command.
//
// The host calls suite.export with:
//   args[0]  the path of a fresh snapshot of the whole open design (.suiDoc format 4 to 7),
//            written by the host just before the call (objects/cache/export_snapshot.suiDoc)
//   args[1]  the design's own saved path, or empty
// and optionally, for automated tests (no window at all, messages go to the host log):
//   --silent  --wow=<WoW Forever folder>  --name=<design name>
//   --disable-hidden   answer "Yes" to the hidden-elements question (silent mode answers "No" without it)
//
// Export flow:
//   1. Read the snapshot (SuiDoc.cpp). Old hosts without a snapshot: read the shapes
//      through the plugin API instead (Collect.cpp).
//   2. Turn it into a design: frames, layers, roles, bindings (Build.cpp).
//   2b. If any parent or layer has its eye closed, ask whether to switch them off in game
//       too (Yes: disabled = true; No: exported as normal). Silent mode: no question, No.
//   3. Ask for the WoW Forever folder and the design's name, show what will be
//      exported (Dialog.cpp).
//   4. Find Interface\AddOns\sUIte in that folder (WowFind.cpp). Install the addon
//      there if it is missing, or update it if the designer's copy is newer (Install.cpp).
//   5. Write the design into its Designs folder (Writer.cpp, Svg.cpp, Geometry.cpp).

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include "Model.h"

#include <cwchar>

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

namespace {

void ShowMessage(const ExportJob& job, const std::wstring& text, const wchar_t* title, UINT icon) {
    Log(icon == MB_ICONINFORMATION ? 1 : 2, text);
    if (!job.silent) MessageBoxW(static_cast<HWND>(HostWindow()), text.c_str(), title, MB_OK | icon);
}

bool IsAbsolute(const std::wstring& p) {
    return (p.size() > 2 && p[1] == L':') || (p.size() > 1 && (p[0] == L'\\' || p[0] == L'/'));
}

std::wstring Stem(const std::wstring& path) {
    size_t slash = path.find_last_of(L"\\/");
    std::wstring file = slash == std::wstring::npos ? path : path.substr(slash + 1);
    size_t dot = file.find_last_of(L'.');
    return dot == std::wstring::npos || dot == 0 ? file : file.substr(0, dot);
}

void RunExport(const wchar_t* const* args, uint32_t argCount) {
    ExportJob job;
    std::vector<std::wstring> positional;
    std::wstring wowArg, nameArg;
    for (uint32_t i = 0; i < argCount; ++i) {
        std::wstring a = args && args[i] ? args[i] : L"";
        if (a == L"--silent") job.silent = true;
        else if (a == L"--disable-hidden") job.disableHidden = true;
        else if (a.compare(0, 6, L"--wow=") == 0) wowArg = a.substr(6);
        else if (a.compare(0, 7, L"--name=") == 0) nameArg = a.substr(7);
        else positional.push_back(a);
    }
    if (positional.size() > 0) job.snapshotPath = positional[0];
    if (positional.size() > 1) job.documentPath = positional[1];
    if (!job.snapshotPath.empty() && !IsAbsolute(job.snapshotPath)) job.snapshotPath = AppRoot() + L"\\" + job.snapshotPath;

    std::wstring error;
    if (!job.snapshotPath.empty()) {
        if (!ReadSuiDoc(job.snapshotPath, job.doc, error)) {
            ShowMessage(job, L"Could not read the design to export.\n\n" + error, L"Export", MB_ICONWARNING);
            return;
        }
        job.docSource = job.snapshotPath;
    } else {
        if (!CollectFromHost(job.doc, error)) {
            ShowMessage(job, error, L"Export", MB_ICONWARNING);
            return;
        }
        job.docSource = L"(plugin API)";
        Log(1, L"No snapshot was passed to suite.export, so every shape is exported as a picture in one frame. "
               L"Update sUIte Designer to export frames, bars and texts.");
    }

    if (DiagnosticsOn()) {
        // sUIteExport.diag next to the module: write what was read to the log
        Log(1, L"[diag] " + job.docSource + L": .suiDoc v" + std::to_wstring(job.doc.version) + L", " +
                   std::to_wstring(job.doc.objects.size()) + L" objects, " + std::to_wstring(job.doc.tree.size()) +
                   L" tree items, page " + std::to_wstring(job.doc.pageW) + L" x " + std::to_wstring(job.doc.pageH));
        if (!job.doc.docProps.empty()) {
            std::wstring line = L"[diag] document";
            for (const auto& kv : job.doc.docProps) line += L" " + kv.first + L"=" + kv.second;
            Log(1, line);
        }
        for (const TreeItem& t : job.doc.tree) {
            std::wstring line = L"[diag] item " + std::to_wstring(t.id) + L" parent " + std::to_wstring(t.parent) +
                                L" kind " + std::to_wstring(t.kind) + (t.visible ? L"" : L" hidden") + L" '" + t.name +
                                L"' type '" + t.type + L"'";
            for (const auto& kv : t.props) line += L" " + kv.first + L"=" + kv.second;
            Log(1, line);
        }
        for (const Shape& o : job.doc.objects) {
            Log(1, L"[diag] object " + std::to_wstring(o.id) + L" type " + std::to_wstring(o.type) + L" layer " +
                       std::to_wstring(o.layerId) + L" parent " + std::to_wstring(o.parentId) + L" nodes " +
                       std::to_wstring(o.nodes.size()) + (o.closed ? L" closed" : L" open") + L" lineCap " +
                       std::to_wstring(o.lineCap));
        }
    }

    Remembered mem = LoadSettings();
    job.wowFolder = !wowArg.empty() ? wowArg : mem.wowFolder;
    if (!nameArg.empty()) job.designName = nameArg;
    else if (!job.documentPath.empty() && mem.namesByDocument.count(job.documentPath)) job.designName = mem.namesByDocument[job.documentPath];
    else if (!job.documentPath.empty()) job.designName = Stem(job.documentPath);
    else if (!mem.lastName.empty()) job.designName = mem.lastName;
    else job.designName = L"My Design";

    // Hidden in the designer (eye closed): switch them off in game too? (EXPORT_FORMAT.md, "disabled")
    std::vector<std::wstring> hidden = HiddenElements(job.doc);
    if (!hidden.empty()) {
        std::wstring question = HiddenQuestion(hidden);
        if (job.silent) {
            Log(1, L"Hidden elements: " + question + (job.disableHidden ? L" -> Yes (--disable-hidden)" : L" -> No (silent mode)"));
        } else {
            int answer = MessageBoxW(static_cast<HWND>(HostWindow()), question.c_str(), L"Export",
                                     MB_YESNO | MB_ICONQUESTION | MB_DEFBUTTON2);
            job.disableHidden = answer == IDYES;
            Log(1, L"Hidden elements: " + question + (job.disableHidden ? L" -> Yes" : L" -> No"));
        }
    }

    Design preview = BuildDesign(job.doc, job.designName, job.disableHidden);
    if (job.silent) {
        if (!preview.errors.empty()) {
            std::wstring t = L"Export refused:";
            for (const std::wstring& e : preview.errors) t += L"\n  " + e;
            Log(2, t);
            return;
        }
        job.plan = PlanAddon(job.wowFolder);
        if (job.plan.action == AddonPlan::Fail) {
            Log(2, L"Export stopped: " + PlanStatus(job.plan));
            return;
        }
        Log(1, PlanStatus(job.plan));
        job.addonPath = job.plan.addonPath;
    } else if (!RunExportDialog(HostWindow(), job, preview)) {
        Log(1, L"Export cancelled.");
        return;
    }

    Design design = BuildDesign(job.doc, job.designName, job.disableHidden);
    if (!design.errors.empty()) {
        std::wstring t = L"The design can't be exported:\n";
        for (const std::wstring& e : design.errors) t += L"\n  - " + e;
        ShowMessage(job, t, L"Export", MB_ICONWARNING);
        return;
    }
    for (const std::wstring& l : design.summary) Log(1, l);

    if (!job.silent) {   // automated tests don't change what the person last chose
        mem.wowFolder = job.wowFolder;
        mem.lastName = job.designName;
        if (!job.documentPath.empty()) mem.namesByDocument[job.documentPath] = job.designName;
        SaveSettings(mem);
    }

    // Install the addon, or update it, before the design goes into it.
    std::wstring addonMessage;
    if (!ApplyAddonPlan(job.plan, addonMessage)) {
        ShowMessage(job, addonMessage + L"\n\nNothing was exported.", L"Export problem", MB_ICONWARNING);
        return;
    }
    job.addonPath = job.plan.addonPath;
    const bool freshAddon = job.plan.action == AddonPlan::Install || job.plan.action == AddonPlan::Update;

    std::wstring report;
    bool ok = WriteDesign(design, job.addonPath, report);
    std::wstring head = addonMessage;
    if (!head.empty() && head.back() != L'.') head += L".";
    if (job.plan.action == AddonPlan::Install) head += L" It was copied to " + job.addonPath + L".";
    if (freshAddon) head += L" Restart the game fully so it loads the new addon files.";
    report = head + L"\n\n" + report;
    if (!design.warnings.empty()) {
        report += L"\n\nPlease check:";
        for (const std::wstring& w : design.warnings) report += L"\n  - " + w;
    }
    ShowMessage(job, report, ok ? L"Export finished" : L"Export problem", ok ? MB_ICONINFORMATION : MB_ICONWARNING);
}

int32_t SUITE_PLUGIN_CALL Initialize(const SuiteHostApiV1* host) {
    g_host = host;
    Log(1, L"Loaded. The Export button runs suite.export.");
    return 1;
}

void SUITE_PLUGIN_CALL Shutdown() { g_host = nullptr; }

int32_t SUITE_PLUGIN_CALL OnCommand(const wchar_t* command, const wchar_t* const* args, uint32_t argCount) {
    if (!command || std::wcscmp(command, L"suite.export") != 0) return 0;
    if (!g_host) return 1;
    try {
        RunExport(args, argCount);
    } catch (...) {
        // Never let an exception cross the C ABI into the host.
        Log(3, L"Export stopped because of an unexpected error. Nothing else was changed.");
        bool silent = false;
        for (uint32_t i = 0; args && i < argCount; ++i) {
            if (args[i] && std::wcscmp(args[i], L"--silent") == 0) silent = true;
        }
        if (!silent) {
            MessageBoxW(static_cast<HWND>(HostWindow()), L"Export stopped because of an unexpected error. Nothing else was changed.",
                        L"Export problem", MB_OK | MB_ICONERROR);
        }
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
    d.version = L"2.2.0";
    d.initialize = &sx::Initialize;
    d.shutdown = &sx::Shutdown;
    d.on_command = &sx::OnCommand;
    return &d;
}
