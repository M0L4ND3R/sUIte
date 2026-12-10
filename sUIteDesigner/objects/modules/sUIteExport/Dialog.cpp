// sUIte Export module, option C: the export window.
//
// The plugin API gives the shapes and their layer numbers, but not the
// Frames/Layers tree. This window lists every layer that has shapes and lets
// the person say what it is: which frame (parent) it belongs to, which unit
// that frame follows, and whether the layer is a picture, a bar or a text and
// what it shows. Answers are prefilled from the last export and from the
// saved project file (option B), so usually only new layers need answers.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <commdlg.h>
#include <shlobj.h>

#include "Model.h"

#include <algorithm>

namespace sx {

namespace {

enum : int {
    ID_NAME = 100, ID_FOLDER_LABEL, ID_PROJECT, ID_PROJECT_BROWSE, ID_PROJECT_READ, ID_STATUS,
    ID_LIST, ID_LNAME, ID_PARENT, ID_UNIT, ID_KIND, ID_VALUE, ID_DIR, ID_JUSTIFY, ID_BG,
    ID_TO_PROJECT, ID_DEST_PROJECT, ID_DEST_PROJECT_BROWSE, ID_TO_WOW, ID_DEST_WOW, ID_DEST_WOW_BROWSE,
    ID_BARTEXT,
};

const wchar_t* const kClassName = L"sUIteExportWindow";

const wchar_t* const kKindLabels[] = {L"Picture", L"Bar (fills and empties)", L"Text", L"Don't export"};
const wchar_t* const kKindShort[] = {L"Picture", L"Bar", L"Text", L"Not exported"};
const wchar_t* const kDirKeys[] = {L"RIGHT", L"LEFT", L"UP", L"DOWN"};
const wchar_t* const kDirLabels[] = {L"Right", L"Left", L"Up", L"Down"};
const wchar_t* const kJustifyKeys[] = {L"LEFT", L"CENTER", L"RIGHT"};
const wchar_t* const kJustifyLabels[] = {L"Left", L"Center", L"Right"};
const wchar_t* const kBarTextKeys[] = {L"", L"value", L"percent", L"full", L"current"};
const wchar_t* const kBarTextLabels[] = {L"No numbers", L"Number (3450 / 5000)", L"Percent (69%)",
                                        L"Number and percent", L"Current number only (3450)"};
const wchar_t* const kBarTextShort[] = {L"", L" + numbers", L" + %", L" + numbers and %", L" + number"};

struct State {
    ExportJob* job = nullptr;
    HWND hwnd = nullptr;
    HFONT font = nullptr;
    HWND name = nullptr, folderLabel = nullptr, project = nullptr, status = nullptr, list = nullptr;
    HWND lname = nullptr, parent = nullptr, unit = nullptr, kind = nullptr, value = nullptr;
    HWND dir = nullptr, justify = nullptr, bg = nullptr, barText = nullptr;
    HWND toProject = nullptr, destProject = nullptr, toWow = nullptr, destWow = nullptr;
    int sel = -1;
    bool loading = false;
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

HWND Label(State& s, const wchar_t* text, int x, int y, int w, int h = 20) {
    return Make(s, L"STATIC", text, SS_LEFT, x, y + 3, w, h, -1);
}

HWND Combo(State& s, int id, int x, int y, int w, bool editable) {
    DWORD style = WS_TABSTOP | WS_VSCROLL | (editable ? CBS_DROPDOWN | CBS_AUTOHSCROLL : CBS_DROPDOWNLIST);
    return Make(s, L"COMBOBOX", L"", style, x, y, w, 300, id);
}

void AddItem(HWND combo, const wchar_t* text) {
    SendMessageW(combo, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(text));
}

void Select(HWND combo, int index) {
    SendMessageW(combo, CB_SETCURSEL, static_cast<WPARAM>(index), 0);
}

int Selected(HWND combo) {
    return static_cast<int>(SendMessageW(combo, CB_GETCURSEL, 0, 0));
}

int IndexOf(const wchar_t* const* keys, size_t count, const std::wstring& key, int fallback) {
    for (size_t i = 0; i < count; ++i) {
        if (key == keys[i]) return static_cast<int>(i);
    }
    return fallback;
}

LayerChoice* Current(State& s) {
    if (s.sel < 0 || s.sel >= static_cast<int>(s.job->layers.size())) return nullptr;
    return &s.job->layers[static_cast<size_t>(s.sel)].choice;
}

std::wstring ListText(const LayerData& l) {
    const LayerChoice& c = l.choice;
    std::wstring t = c.name + L"   ·   ";
    if (c.kind == Kind::Skip) {
        t += L"not exported";
    } else {
        t += kKindShort[static_cast<int>(c.kind)];
        const ValueInfo* v = FindValue(c.value);
        if (v && v->key[0] && c.kind != Kind::Picture) t += std::wstring(L": ") + v->label;
        if (c.kind == Kind::Bar) t += kBarTextShort[IndexOf(kBarTextKeys, 5, c.barText, 0)];
        t += L"   ·   " + c.parent;
    }
    t += L"   (" + std::to_wstring(l.shapes.size()) + (l.shapes.size() == 1 ? L" shape)" : L" shapes)");
    return t;
}

void RefreshListItem(State& s, int i) {
    if (i < 0 || i >= static_cast<int>(s.job->layers.size())) return;
    std::wstring t = ListText(s.job->layers[static_cast<size_t>(i)]);
    SendMessageW(s.list, LB_DELETESTRING, static_cast<WPARAM>(i), 0);
    SendMessageW(s.list, LB_INSERTSTRING, static_cast<WPARAM>(i), reinterpret_cast<LPARAM>(t.c_str()));
    if (i == s.sel) SendMessageW(s.list, LB_SETCURSEL, static_cast<WPARAM>(i), 0);
}

void RefreshList(State& s) {
    SendMessageW(s.list, LB_RESETCONTENT, 0, 0);
    for (const LayerData& l : s.job->layers) {
        std::wstring t = ListText(l);
        SendMessageW(s.list, LB_ADDSTRING, 0, reinterpret_cast<LPARAM>(t.c_str()));
    }
    if (s.sel >= 0) SendMessageW(s.list, LB_SETCURSEL, static_cast<WPARAM>(s.sel), 0);
}

// Every parent name in use or known, for the editable Frame box.
void FillParents(State& s) {
    std::vector<std::wstring> names = s.job->knownParents;
    for (const LayerData& l : s.job->layers) {
        if (!l.choice.parent.empty() && std::find(names.begin(), names.end(), l.choice.parent) == names.end()) {
            names.push_back(l.choice.parent);
        }
    }
    std::wstring keep = TextOf(s.parent);
    SendMessageW(s.parent, CB_RESETCONTENT, 0, 0);
    for (const std::wstring& n : names) AddItem(s.parent, n.c_str());
    SetWindowTextW(s.parent, keep.c_str());
}

void ShowUnit(State& s, const std::wstring& parentName) {
    auto it = s.job->parentUnits.find(parentName);
    std::wstring unit = it == s.job->parentUnits.end() ? L"" : it->second;
    const auto& units = Units();
    int index = 0;
    for (size_t i = 0; i < units.size(); ++i) {
        if (unit == units[i]) index = static_cast<int>(i);
    }
    Select(s.unit, index);
}

void UpdateEnabled(State& s) {
    LayerChoice* c = Current(s);
    bool any = c != nullptr;
    Kind k = any ? c->kind : Kind::Skip;
    for (HWND w : {s.lname, s.parent, s.unit, s.kind}) EnableWindow(w, any);
    EnableWindow(s.value, any && (k == Kind::Bar || k == Kind::Text));
    EnableWindow(s.dir, any && k == Kind::Bar);
    EnableWindow(s.bg, any && k == Kind::Bar);
    EnableWindow(s.barText, any && k == Kind::Bar);
    EnableWindow(s.justify, any && k == Kind::Text);
}

// Shows the selected layer's answers in the controls on the right.
void LoadLayer(State& s) {
    s.loading = true;
    LayerChoice* c = Current(s);
    if (c) {
        SetWindowTextW(s.lname, c->name.c_str());
        FillParents(s);
        SetWindowTextW(s.parent, c->parent.c_str());
        ShowUnit(s, c->parent);
        Select(s.kind, static_cast<int>(c->kind));
        int v = 0;
        const auto& values = Values();
        for (size_t i = 0; i < values.size(); ++i) {
            if (c->value == values[i].key) v = static_cast<int>(i);
        }
        Select(s.value, v);
        Select(s.dir, IndexOf(kDirKeys, 4, c->direction, 0));
        Select(s.justify, IndexOf(kJustifyKeys, 3, c->justify, 1));
        SendMessageW(s.bg, BM_SETCHECK, c->darkBackground ? BST_CHECKED : BST_UNCHECKED, 0);
        Select(s.barText, IndexOf(kBarTextKeys, 5, c->barText, 0));
    }
    UpdateEnabled(s);
    s.loading = false;
}

void SetFolderLabel(State& s) {
    std::wstring t = L"Folder: " + FolderNameFor(Trim(TextOf(s.name)));
    SetWindowTextW(s.folderLabel, t.c_str());
}

void ReadProjectFile(State& s) {
    s.job->projectFile = Trim(TextOf(s.project));
    if (s.job->projectFile.empty()) {
        SetWindowTextW(s.status, L"Choose your saved project file (.suiDoc) to read the frame and layer names from it.");
        return;
    }
    ApplyHints(ScanProjectFile(s.job->projectFile), *s.job, true);
    SetWindowTextW(s.status, s.job->hintStatus.c_str());
    RefreshList(s);
    LoadLayer(s);
}

void BrowseProject(State& s) {
    wchar_t file[MAX_PATH * 4] = L"";
    std::wstring start = Trim(TextOf(s.project));
    if (start.size() < MAX_PATH * 4) std::copy(start.begin(), start.end(), file);
    OPENFILENAMEW ofn{};
    ofn.lStructSize = sizeof(ofn);
    ofn.hwndOwner = s.hwnd;
    ofn.lpstrFilter = L"sUIte projects (*.suiDoc)\0*.suiDoc\0All files (*.*)\0*.*\0";
    ofn.lpstrFile = file;
    ofn.nMaxFile = MAX_PATH * 4;
    ofn.lpstrTitle = L"Choose your saved sUIte project";
    ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_HIDEREADONLY | OFN_NOCHANGEDIR;
    if (!GetOpenFileNameW(&ofn)) return;
    SetWindowTextW(s.project, file);
    ReadProjectFile(s);
}

void BrowseFolder(State& s, HWND edit, const wchar_t* title) {
    HRESULT com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    BROWSEINFOW bi{};
    bi.hwndOwner = s.hwnd;
    bi.lpszTitle = title;
    bi.ulFlags = BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE;
    PIDLIST_ABSOLUTE pidl = SHBrowseForFolderW(&bi);
    if (pidl) {
        wchar_t path[MAX_PATH] = L"";
        if (SHGetPathFromIDListW(pidl, path)) SetWindowTextW(edit, path);
        CoTaskMemFree(pidl);
    }
    if (SUCCEEDED(com)) CoUninitialize();
}

bool Finish(State& s) {
    ExportJob& job = *s.job;
    job.layoutName = Trim(TextOf(s.name));
    job.projectFile = Trim(TextOf(s.project));
    job.destProject = Trim(TextOf(s.destProject));
    job.destWow = Trim(TextOf(s.destWow));
    job.toProject = SendMessageW(s.toProject, BM_GETCHECK, 0, 0) == BST_CHECKED;
    job.toWow = SendMessageW(s.toWow, BM_GETCHECK, 0, 0) == BST_CHECKED;

    if (job.layoutName.empty()) {
        MessageBoxW(s.hwnd, L"Please give your layout a name. It is the name you pick in the game.", L"Export",
                    MB_OK | MB_ICONINFORMATION);
        SetFocus(s.name);
        return false;
    }
    if ((!job.toProject || job.destProject.empty()) && (!job.toWow || job.destWow.empty())) {
        MessageBoxW(s.hwnd, L"Tick at least one place to save the export to.", L"Export", MB_OK | MB_ICONINFORMATION);
        return false;
    }
    bool anything = std::any_of(job.layers.begin(), job.layers.end(),
                                [](const LayerData& l) { return l.choice.kind != Kind::Skip; });
    if (!anything) {
        MessageBoxW(s.hwnd, L"Every layer is set to \"Don't export\". Choose at least one layer to export.", L"Export",
                    MB_OK | MB_ICONINFORMATION);
        return false;
    }
    for (std::pair<bool, std::wstring> d : {std::make_pair(job.toProject, job.destProject),
                                            std::make_pair(job.toWow, job.destWow)}) {
        if (d.first && !FolderExists(d.second)) {
            std::wstring msg = L"This folder does not exist:\n" + d.second + L"\n\nPlease choose another one.";
            MessageBoxW(s.hwnd, msg.c_str(), L"Export", MB_OK | MB_ICONINFORMATION);
            return false;
        }
    }
    return true;
}

void OnCreate(State& s) {
    NONCLIENTMETRICSW ncm{};
    ncm.cbSize = sizeof(ncm);
    if (SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof(ncm), &ncm, 0)) s.font = CreateFontIndirectW(&ncm.lfMessageFont);
    if (!s.font) s.font = static_cast<HFONT>(GetStockObject(DEFAULT_GUI_FONT));

    ExportJob& job = *s.job;
    const DWORD edit = WS_TABSTOP | ES_AUTOHSCROLL;

    Label(s, L"Layout name:", 12, 12, 110);
    s.name = Make(s, L"EDIT", job.layoutName.c_str(), edit, 126, 12, 250, 24, ID_NAME, WS_EX_CLIENTEDGE);
    s.folderLabel = Label(s, L"", 390, 12, 318);

    Label(s, L"Project file:", 12, 44, 110);
    s.project = Make(s, L"EDIT", job.projectFile.c_str(), edit, 126, 44, 420, 24, ID_PROJECT, WS_EX_CLIENTEDGE);
    Make(s, L"BUTTON", L"Browse...", WS_TABSTOP | BS_PUSHBUTTON, 552, 43, 74, 26, ID_PROJECT_BROWSE);
    Make(s, L"BUTTON", L"Read names", WS_TABSTOP | BS_PUSHBUTTON, 632, 43, 76, 26, ID_PROJECT_READ);
    std::wstring status = job.hintStatus.empty()
        ? L"Tip: choose your saved project (.suiDoc) and the names of your frames and layers are filled in for you."
        : job.hintStatus;
    s.status = Make(s, L"STATIC", status.c_str(), SS_LEFT, 12, 76, 696, 32, ID_STATUS);

    Label(s, L"Layers in your design (click one to set it up):", 12, 110, 300);
    s.list = Make(s, L"LISTBOX", L"", WS_TABSTOP | WS_VSCROLL | WS_HSCROLL | LBS_NOTIFY | LBS_NOINTEGRALHEIGHT,
                  12, 134, 306, 280, ID_LIST, WS_EX_CLIENTEDGE);
    SendMessageW(s.list, LB_SETHORIZONTALEXTENT, 900, 0);

    const int lx = 332, cx = 446, cw = 262;
    Label(s, L"Layer name:", lx, 134, 110);
    s.lname = Make(s, L"EDIT", L"", edit, cx, 134, cw, 24, ID_LNAME, WS_EX_CLIENTEDGE);
    Label(s, L"Frame:", lx, 166, 110);
    s.parent = Combo(s, ID_PARENT, cx, 166, cw, true);
    Label(s, L"Frame follows:", lx, 198, 110);
    s.unit = Combo(s, ID_UNIT, cx, 198, cw, false);
    for (const wchar_t* u : Units()) AddItem(s.unit, u[0] ? u : L"(nothing, it's just a picture)");
    Label(s, L"Use layer as:", lx, 230, 110);
    s.kind = Combo(s, ID_KIND, cx, 230, cw, false);
    for (const wchar_t* k : kKindLabels) AddItem(s.kind, k);
    Label(s, L"Shows:", lx, 262, 110);
    s.value = Combo(s, ID_VALUE, cx, 262, cw, false);
    for (const ValueInfo& v : Values()) AddItem(s.value, v.label);
    Label(s, L"Bar fills toward:", lx, 294, 110);
    s.dir = Combo(s, ID_DIR, cx, 294, cw, false);
    for (const wchar_t* d : kDirLabels) AddItem(s.dir, d);
    Label(s, L"Text align:", lx, 326, 110);
    s.justify = Combo(s, ID_JUSTIFY, cx, 326, cw, false);
    for (const wchar_t* j : kJustifyLabels) AddItem(s.justify, j);
    Label(s, L"Numbers on bar:", lx, 358, 110);
    s.barText = Combo(s, ID_BARTEXT, cx, 358, cw, false);
    for (const wchar_t* t : kBarTextLabels) AddItem(s.barText, t);
    s.bg = Make(s, L"BUTTON", L"Dark background where the bar is empty", WS_TABSTOP | BS_AUTOCHECKBOX, cx, 390, cw, 22,
                ID_BG);

    s.toProject = Make(s, L"BUTTON", L"Save to project folder:", WS_TABSTOP | BS_AUTOCHECKBOX, 12, 430, 170, 22,
                       ID_TO_PROJECT);
    s.destProject = Make(s, L"EDIT", job.destProject.c_str(), edit, 186, 429, 440, 24, ID_DEST_PROJECT, WS_EX_CLIENTEDGE);
    Make(s, L"BUTTON", L"Browse...", WS_TABSTOP | BS_PUSHBUTTON, 632, 428, 76, 26, ID_DEST_PROJECT_BROWSE);
    s.toWow = Make(s, L"BUTTON", L"Save to WoW AddOns:", WS_TABSTOP | BS_AUTOCHECKBOX, 12, 462, 170, 22, ID_TO_WOW);
    s.destWow = Make(s, L"EDIT", job.destWow.c_str(), edit, 186, 461, 440, 24, ID_DEST_WOW, WS_EX_CLIENTEDGE);
    Make(s, L"BUTTON", L"Browse...", WS_TABSTOP | BS_PUSHBUTTON, 632, 460, 76, 26, ID_DEST_WOW_BROWSE);
    SendMessageW(s.toProject, BM_SETCHECK, job.toProject ? BST_CHECKED : BST_UNCHECKED, 0);
    SendMessageW(s.toWow, BM_SETCHECK, job.toWow ? BST_CHECKED : BST_UNCHECKED, 0);

    Make(s, L"STATIC", L"Your answers are remembered for the next export.", SS_LEFT, 12, 506, 400, 20, -1);
    Make(s, L"BUTTON", L"Export", WS_TABSTOP | BS_DEFPUSHBUTTON, 544, 500, 80, 28, IDOK);
    Make(s, L"BUTTON", L"Cancel", WS_TABSTOP | BS_PUSHBUTTON, 630, 500, 78, 28, IDCANCEL);

    s.sel = job.layers.empty() ? -1 : 0;
    RefreshList(s);
    LoadLayer(s);
    SetFolderLabel(s);
}

void OnCommand(State& s, int id, int code, HWND ctl) {
    if (id == IDOK) {
        if (Finish(s)) {
            s.ok = true;
            s.done = true;
        }
        return;
    }
    if (id == IDCANCEL) {
        s.done = true;
        return;
    }
    if (id == ID_PROJECT_BROWSE) { BrowseProject(s); return; }
    if (id == ID_PROJECT_READ) { ReadProjectFile(s); return; }
    if (id == ID_DEST_PROJECT_BROWSE) { BrowseFolder(s, s.destProject, L"Where should the export go in your project?"); return; }
    if (id == ID_DEST_WOW_BROWSE) { BrowseFolder(s, s.destWow, L"Choose WoW's Interface\\AddOns folder"); return; }
    if (id == ID_NAME && code == EN_CHANGE) { SetFolderLabel(s); return; }
    if (id == ID_LIST && code == LBN_SELCHANGE) {
        s.sel = static_cast<int>(SendMessageW(s.list, LB_GETCURSEL, 0, 0));
        LoadLayer(s);
        return;
    }
    if (s.loading) return;
    LayerChoice* c = Current(s);
    if (!c) return;

    if (id == ID_LNAME && code == EN_CHANGE) {
        c->name = TextOf(ctl);
    } else if (id == ID_PARENT && (code == CBN_EDITCHANGE || code == CBN_SELCHANGE)) {
        std::wstring text;
        if (code == CBN_SELCHANGE) {
            int i = Selected(ctl);
            LRESULT len = i >= 0 ? SendMessageW(ctl, CB_GETLBTEXTLEN, static_cast<WPARAM>(i), 0) : CB_ERR;
            if (len != CB_ERR) {
                text.assign(static_cast<size_t>(len) + 1, L'\0');
                SendMessageW(ctl, CB_GETLBTEXT, static_cast<WPARAM>(i), reinterpret_cast<LPARAM>(&text[0]));
                text.resize(static_cast<size_t>(len));
            }
        } else {
            text = TextOf(ctl);
        }
        c->parent = Trim(text);
        s.loading = true;
        ShowUnit(s, c->parent);
        s.loading = false;
    } else if (id == ID_PARENT && code == CBN_KILLFOCUS) {
        FillParents(s);
        return;
    } else if (id == ID_UNIT && code == CBN_SELCHANGE) {
        int i = Selected(ctl);
        const auto& units = Units();
        if (i >= 0 && i < static_cast<int>(units.size()) && !c->parent.empty()) {
            s.job->parentUnits[c->parent] = units[static_cast<size_t>(i)];
        }
    } else if (id == ID_KIND && code == CBN_SELCHANGE) {
        int i = Selected(ctl);
        if (i >= 0 && i <= 3) c->kind = static_cast<Kind>(i);
        if ((c->kind == Kind::Bar || c->kind == Kind::Text) && c->value.empty()) {
            c->value = L"health";   // a sensible start; the person can change it right below
            s.loading = true;
            Select(s.value, 1);
            s.loading = false;
        }
        UpdateEnabled(s);
    } else if (id == ID_VALUE && code == CBN_SELCHANGE) {
        int i = Selected(ctl);
        const auto& values = Values();
        if (i >= 0 && i < static_cast<int>(values.size())) c->value = values[static_cast<size_t>(i)].key;
    } else if (id == ID_DIR && code == CBN_SELCHANGE) {
        int i = Selected(ctl);
        if (i >= 0 && i < 4) c->direction = kDirKeys[i];
    } else if (id == ID_JUSTIFY && code == CBN_SELCHANGE) {
        int i = Selected(ctl);
        if (i >= 0 && i < 3) c->justify = kJustifyKeys[i];
    } else if (id == ID_BARTEXT && code == CBN_SELCHANGE) {
        int i = Selected(ctl);
        if (i >= 0 && i < 5) c->barText = kBarTextKeys[i];
    } else if (id == ID_BG && code == BN_CLICKED) {
        c->darkBackground = SendMessageW(ctl, BM_GETCHECK, 0, 0) == BST_CHECKED;
    } else {
        return;
    }
    c->remembered = true;   // answered by hand: hints must not change it
    RefreshListItem(s, s.sel);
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
            case WM_COMMAND:
                OnCommand(*s, LOWORD(wp), HIWORD(wp), reinterpret_cast<HWND>(lp));
                return 0;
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

bool RunExportDialog(void* ownerPtr, ExportJob& job) {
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

    const int clientW = 720, clientH = 540;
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
    HWND dlg = CreateWindowExW(exStyle, kClassName, L"Export to WoW Forever", style, x, y, w, h, owner, nullptr, inst, &s);
    if (!dlg) {
        UnregisterClassW(kClassName, inst);
        return false;
    }
    if (owner) EnableWindow(owner, FALSE);
    ShowWindow(dlg, SW_SHOW);
    SetFocus(s.name);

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
