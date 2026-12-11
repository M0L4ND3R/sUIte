// sUIte Export module: remembers the WoW Forever folder and the design names
// between exports. Stored as plain key=value lines in sUIteExport.ini next to
// the module. Safe to delete.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include "Model.h"

#include <algorithm>

namespace sx {

namespace {

std::wstring SettingsPath() {
    std::wstring folder = ModuleFolder();
    if (folder.empty()) folder = AppRoot() + L"\\objects\\modules\\sUIteExport";
    return folder + L"\\sUIteExport.ini";
}

std::wstring OneLine(std::wstring v) {
    std::replace(v.begin(), v.end(), L'\r', L' ');
    std::replace(v.begin(), v.end(), L'\n', L' ');
    return v;
}

}  // namespace

// Diagnostics are on while a file called sUIteExport.diag sits next to the module.
bool DiagnosticsOn() {
    std::wstring folder = ModuleFolder();
    if (folder.empty()) folder = AppRoot() + L"\\objects\\modules\\sUIteExport";
    DWORD a = GetFileAttributesW((folder + L"\\sUIteExport.diag").c_str());
    return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}

Remembered LoadSettings() {
    Remembered r;
    std::string bytes;
    if (!ReadWholeFile(SettingsPath(), bytes, 4ull * 1024 * 1024)) return r;
    std::wstring text = FromUtf8(bytes);
    size_t pos = 0;
    while (pos < text.size()) {
        size_t end = text.find(L'\n', pos);
        if (end == std::wstring::npos) end = text.size();
        std::wstring line = text.substr(pos, end - pos);
        pos = end + 1;
        if (!line.empty() && line.back() == L'\r') line.pop_back();
        if (line.empty() || line[0] == L'#') continue;
        size_t eq = line.find(L'=');
        if (eq == std::wstring::npos) continue;
        std::wstring key = line.substr(0, eq), value = line.substr(eq + 1);
        if (key == L"wow.folder") r.wowFolder = value;
        else if (key == L"design.name") r.lastName = value;
        else if (key.compare(0, 9, L"name.for.") == 0) {
            // name.for.<n>=<document path>|<design name>
            size_t bar = value.rfind(L'|');
            if (bar != std::wstring::npos) r.namesByDocument[value.substr(0, bar)] = value.substr(bar + 1);
        }
    }
    // Answers from the old export window (format 1): keep the WoW folder if it was set.
    if (r.wowFolder.empty()) {
        size_t at = text.find(L"dest.wow=");
        if (at != std::wstring::npos) {
            size_t e = text.find_first_of(L"\r\n", at);
            std::wstring v = text.substr(at + 9, e == std::wstring::npos ? std::wstring::npos : e - at - 9);
            // ...\Interface\AddOns -> the folder above Interface
            size_t i = v.rfind(L"\\Interface");
            if (i != std::wstring::npos) r.wowFolder = v.substr(0, i);
        }
    }
    return r;
}

void SaveSettings(const Remembered& r) {
    std::wstring out = L"# sUIte Export: remembered between exports. Safe to delete.\n";
    out += L"wow.folder=" + OneLine(r.wowFolder) + L"\n";
    out += L"design.name=" + OneLine(r.lastName) + L"\n";
    int i = 0;
    for (const auto& kv : r.namesByDocument) {
        if (kv.first.empty()) continue;
        out += L"name.for." + std::to_wstring(++i) + L"=" + OneLine(kv.first) + L"|" + OneLine(kv.second) + L"\n";
        if (i >= 200) break;
    }
    if (!WriteWholeFile(SettingsPath(), ToUtf8(out))) Log(2, L"Could not save " + SettingsPath());
}

}  // namespace sx
