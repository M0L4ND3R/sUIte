// sUIte Export module: the export window.
//
// Everything about the design (frames, layers, what each layer is) now comes
// from the designer's snapshot, so this window only asks two things and shows
// what will be exported:
//   - the folder WoW Forever is installed in (remembered; Browse... to change); the
//     line under it says whether the sUIte addon is there and whether Export will
//     install or update it (Install.cpp),
//   - the design's name (the .svg file name; defaults to the document's name),
// followed by a read-only list of frames and layers, and any warnings.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <shlobj.h>

#include "Model.h"

#include <algorithm>

namespace sx {

namespace {

enum : int { ID_WOW = 100, ID_BROWSE, ID_FOUND, ID_NAME, ID_FILE, ID_LIST, ID_EXPORT, ID_CANCEL };

const wchar_t* const kClassName = L"sUIteExportWindow2";

struct State {
    ExportJob* job = nullptr;
    const Design* design = nullptr;
    HWND hwnd = nullptr;
    HFONT font = nullptr;
    HWND wow = nullptr, found = nullptr, name = nullptr, file = nullptr, list = nullptr, exportBtn = nullptr;
    bool done = false;
    bool ok = false;
};

HINSTANCE ThisModule() {
    HMODULE m = nullptr;
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCWSTR>(&ThisModule), &m);
    return m;
}

std::wstring TextOf(HWND w) {
    int n = GetWindowTextLengthW(w);
    std::wstring s(static_cast<size_t>(n) + 1, L'\0');
    GetWindowTextW(w, &s[0], n + 1);
    s.resize(static_cast<size_t>(n));
    return s;
}

std::wstring Trim(const std::wstring& s) {
    size_t a = s.find_first_not_of(L" \t");
    if (a == std::wstring::npos) return L"";
    size_t b = s.find_last_not_of(L" \t");
    return s.substr(a, b - a + 1);
}

HWND Make(State& s, const wchar_t* cls, const wchar_t* text, DWORD style, int x, int y, int w, int h, int id,
          DWORD exStyle = 0) {
    HWND c = CreateWindowExW(exStyle, cls, text, WS_CHILD | WS_VISIBLE | style, x, y, w, h, s.hwnd,
                             reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)), ThisModule(), nullptr);
    if (c && s.font) SendMessageW(c, WM_SETFONT, reinterpret_cast<WPARAM>(s.font), TRUE);
    return c;
}

void UpdateFound(State& s) {
    std::wstring folder = Trim(TextOf(s.wow));
    if (folder.empty()) {
        SetWindowTextW(s.found, L"Choose the folder WoW Forever is installed in.");
        return;
    }
    s.job->plan = PlanAddon(folder);
    SetWindowTextW(s.found, PlanStatus(s.job->plan).c_str());
    s.job->addonPath = s.job->plan.action == AddonPlan::Fail ? L"" : s.job->plan.addonPath;
}

void UpdateFile(State& s) {
    std::wstring n = Trim(TextOf(s.name));
    std::wstring safe = SafeName(n.empty() ? L"My Design" : n);
    SetWindowTextW(s.file, (L"Saved as Interface\\AddOns\\sUIte\\Designs\\" + safe + L".svg  (and the folder Designs\\" +
                            safe + L"\\)").c_str());
}

void FillList(State& s) {
    const Design& d = *s.design;
    HDC dc = GetDC(s.list);
    HGDIOBJ old = SelectObject(dc, s.font);
    int widest = 0;
    auto add = [&](const std::wstring& line) {
        SendMessageW(s.list, LB_ADDSTRING, 0, reinterpret_cast<LPARAM>(line.c_str()));
        SIZE sz{};
        GetTextExtentPoint32W(dc, line.c_str(), static_cast<int>(line.size()), &sz);
        widest = std::max(widest, static_cast<int>(sz.cx));
    };
    for (const std::wstring& e : d.errors) add(L"CAN'T EXPORT: " + e);
    if (!d.errors.empty()) add(L"");
    for (const std::wstring& l : d.summary) add(l);
    if (!d.warnings.empty()) {
        add(L"");
        add(L"Please check:");
        for (const std::wstring& w : d.warnings) add(L"  - " + w);
    }
    SelectObject(dc, old);
    ReleaseDC(s.list, dc);
    SendMessageW(s.list, LB_SETHORIZONTALEXTENT, static_cast<WPARAM>(widest + 16), 0);
}

void OnCreate(State& s) {
    NONCLIENTMETRICSW ncm{};
    ncm.cbSize = sizeof(ncm);
    if (SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof(ncm), &ncm, 0)) s.font = CreateFontIndirectW(&ncm.lfMessageFont);
    if (!s.font) s.font = static_cast<HFONT>(GetStockObject(DEFAULT_GUI_FONT));

    const int L = 16, W = 688;
    int y = 14;
    Make(s, L"STATIC", L"WoW Forever folder (the one the game is installed in):", SS_LEFT, L, y, W, 18, -1);
    y += 22;
    s.wow = Make(s, L"EDIT", s.job->wowFolder.c_str(), WS_TABSTOP | ES_AUTOHSCROLL, L, y, W - 110, 24, ID_WOW, WS_EX_CLIENTEDGE);
    Make(s, L"BUTTON", L"Browse...", WS_TABSTOP | BS_PUSHBUTTON, L + W - 100, y, 100, 24, ID_BROWSE);
    y += 28;
    s.found = Make(s, L"STATIC", L"", SS_LEFT | SS_PATHELLIPSIS, L, y, W, 34, ID_FOUND);
    y += 40;
    Make(s, L"STATIC", L"Design name (the .svg file's name):", SS_LEFT, L, y, W, 18, -1);
    y += 22;
    s.name = Make(s, L"EDIT", s.job->designName.c_str(), WS_TABSTOP | ES_AUTOHSCROLL, L, y, 320, 24, ID_NAME, WS_EX_CLIENTEDGE);
    y += 28;
    s.file = Make(s, L"STATIC", L"", SS_LEFT, L, y, W, 18, ID_FILE);
    y += 26;
    Make(s, L"STATIC", L"What will be exported (read from the design):", SS_LEFT, L, y, W, 18, -1);
    y += 22;
    s.list = Make(s, L"LISTBOX", L"", WS_TABSTOP | WS_VSCROLL | WS_HSCROLL | LBS_NOINTEGRALHEIGHT | LBS_NOSEL, L, y, W,
                  300, ID_LIST, WS_EX_CLIENTEDGE);
    y += 310;
    s.exportBtn = Make(s, L"BUTTON", L"Export", WS_TABSTOP | BS_DEFPUSHBUTTON, L + W - 220, y, 104, 30, ID_EXPORT);
    Make(s, L"BUTTON", L"Cancel", WS_TABSTOP | BS_PUSHBUTTON, L + W - 104, y, 104, 30, ID_CANCEL);
    if (!s.design->errors.empty()) EnableWindow(s.exportBtn, FALSE);
    FillList(s);
    UpdateFile(s);
    UpdateFound(s);
}

void Browse(State& s) {
    HRESULT com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    BROWSEINFOW bi{};
    bi.hwndOwner = s.hwnd;
    bi.lpszTitle = L"Choose the folder WoW Forever is installed in (it holds the Interface folder).";
    bi.ulFlags = BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE;
    PIDLIST_ABSOLUTE pidl = SHBrowseForFolderW(&bi);
    if (pidl) {
        wchar_t path[MAX_PATH] = L"";
        if (SHGetPathFromIDListW(pidl, path)) {
            SetWindowTextW(s.wow, path);
            HCURSOR old = SetCursor(LoadCursorW(nullptr, IDC_WAIT));
            UpdateFound(s);
            SetCursor(old);
        }
        CoTaskMemFree(pidl);
    }
    if (SUCCEEDED(com)) CoUninitialize();
}

void TryExport(State& s) {
    if (!s.design->errors.empty()) return;
    std::wstring name = Trim(TextOf(s.name));
    if (name.empty()) {
        MessageBoxW(s.hwnd, L"Please give the design a name.", L"Export", MB_OK | MB_ICONINFORMATION);
        SetFocus(s.name);
        return;
    }
    std::wstring folder = Trim(TextOf(s.wow));
    HCURSOR old = SetCursor(LoadCursorW(nullptr, IDC_WAIT));
    AddonPlan plan = PlanAddon(folder);
    SetCursor(old);
    SetWindowTextW(s.found, PlanStatus(plan).c_str());
    if (plan.action == AddonPlan::Fail) {
        std::wstring note = folder.empty() ? L"Choose the folder WoW Forever is installed in first." : plan.note;
        MessageBoxW(s.hwnd, note.c_str(), L"Export", MB_OK | MB_ICONWARNING);
        return;
    }
    s.job->wowFolder = folder;
    s.job->plan = plan;
    s.job->addonPath = plan.addonPath;
    s.job->designName = name;
    s.ok = true;
    s.done = true;
}

LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_NCCREATE) {
        auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
        auto* st = static_cast<State*>(cs->lpCreateParams);
        st->hwnd = hwnd;
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(st));
    }
    auto* s = reinterpret_cast<State*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (s) {
        switch (msg) {
            case WM_CREATE:
                OnCreate(*s);
                return 0;
            case WM_COMMAND: {
                int id = LOWORD(wp), code = HIWORD(wp);
                if (id == ID_BROWSE) Browse(*s);
                else if (id == ID_EXPORT || id == IDOK) TryExport(*s);
                else if (id == ID_CANCEL || id == IDCANCEL) s->done = true;
                else if (id == ID_NAME && code == EN_CHANGE) UpdateFile(*s);
                else if (id == ID_WOW && code == EN_KILLFOCUS) UpdateFound(*s);
                return 0;
            }
            case WM_CLOSE:
                s->done = true;
                return 0;
            default:
                break;
        }
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

}  // namespace

bool RunExportDialog(void* ownerPtr, ExportJob& job, const Design& preview) {
    HWND owner = static_cast<HWND>(ownerPtr);
    HINSTANCE inst = ThisModule();
    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = &WndProc;
    wc.hInstance = inst;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_BTNFACE + 1);
    wc.lpszClassName = kClassName;
    if (!RegisterClassExW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) return false;

    const int clientW = 720, clientH = 590;
    DWORD style = WS_POPUP | WS_CAPTION | WS_SYSMENU;
    DWORD exStyle = WS_EX_DLGMODALFRAME;
    RECT r{0, 0, clientW, clientH};
    AdjustWindowRectEx(&r, style, FALSE, exStyle);
    int w = r.right - r.left, h = r.bottom - r.top;
    RECT area{};
    if (!owner || !GetWindowRect(owner, &area)) SystemParametersInfoW(SPI_GETWORKAREA, 0, &area, 0);
    int x = area.left + ((area.right - area.left) - w) / 2;
    int y = area.top + ((area.bottom - area.top) - h) / 2;

    State s;
    s.job = &job;
    s.design = &preview;
    HWND dlg = CreateWindowExW(exStyle, kClassName, L"Export to WoW Forever", style, x, y, w, h, owner, nullptr, inst, &s);
    if (!dlg) {
        UnregisterClassW(kClassName, inst);
        return false;
    }
    if (owner) EnableWindow(owner, FALSE);
    ShowWindow(dlg, SW_SHOW);
    SetFocus(s.name);
    SendMessageW(s.name, EM_SETSEL, 0, -1);

    MSG msg{};
    bool quit = false;
    while (!s.done) {
        BOOL got = GetMessageW(&msg, nullptr, 0, 0);
        if (got == 0) { quit = true; break; }
        if (got == -1) break;
        if (!IsDialogMessageW(dlg, &msg)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    if (owner) {
        EnableWindow(owner, TRUE);
        SetActiveWindow(owner);
    }
    DestroyWindow(dlg);
    if (s.font && s.font != GetStockObject(DEFAULT_GUI_FONT)) DeleteObject(s.font);
    UnregisterClassW(kClassName, inst);
    if (quit) PostQuitMessage(static_cast<int>(msg.wParam));
    return s.ok && !quit;
}

}  // namespace sx
