// sUIte Export module: remembers the answers from the last export, so the next
// export of the same design needs no new answers. Stored as plain
// key=value lines in sUIteExport.ini next to the module.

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

std::wstring ParentFolder(const std::wstring& path) {
    size_t slash = path.find_last_of(L"\\/");
    return slash == std::wstring::npos ? L"" : path.substr(0, slash);
}

const wchar_t* KindName(Kind k) {
    switch (k) {
        case Kind::Bar: return L"bar";
        case Kind::Text: return L"text";
        case Kind::Skip: return L"skip";
        default: return L"picture";
    }
}

Kind KindFrom(const std::wstring& s) {
    if (s == L"bar") return Kind::Bar;
    if (s == L"text") return Kind::Text;
    if (s == L"skip") return Kind::Skip;
    return Kind::Picture;
}

std::wstring Get(const std::map<std::wstring, std::wstring>& m, const std::wstring& key, const std::wstring& fallback) {
    auto it = m.find(key);
    return it == m.end() ? fallback : it->second;
}

// Values are single lines; line breaks are replaced so the file stays readable.
std::wstring OneLine(std::wstring v) {
    std::replace(v.begin(), v.end(), L'\r', L' ');
    std::replace(v.begin(), v.end(), L'\n', L' ');
    return v;
}

std::wstring FindWowAddOns() {
    const wchar_t* const candidates[] = {
        L"C:\\Program Files (x86)\\World of Warcraft\\_forever_\\Interface\\AddOns",
        L"C:\\Program Files\\World of Warcraft\\_forever_\\Interface\\AddOns",
        L"D:\\World of Warcraft\\_forever_\\Interface\\AddOns",
        L"D:\\Program Files (x86)\\World of Warcraft\\_forever_\\Interface\\AddOns",
    };
    for (const wchar_t* c : candidates) {
        if (FolderExists(c)) return c;
    }
    return L"";
}

}  // namespace

// Diagnostics are on while a file called sUIteExport.diag sits next to the module.
// They write what the designer reports about every object to logs/runtime.log.
bool DiagnosticsOn() {
    std::wstring folder = ModuleFolder();
    if (folder.empty()) folder = AppRoot() + L"\\objects\\modules\\sUIteExport";
    DWORD a = GetFileAttributesW((folder + L"\\sUIteExport.diag").c_str());
    return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}

void LoadSettings(ExportJob& job) {
    std::map<std::wstring, std::wstring> m;
    std::string bytes;
    if (ReadWholeFile(SettingsPath(), bytes, 4ull * 1024 * 1024)) {
        std::wstring text = FromUtf8(bytes);
        size_t pos = 0;
        while (pos <= text.size()) {
            size_t end = text.find(L'\n', pos);
            if (end == std::wstring::npos) end = text.size();
            std::wstring line = text.substr(pos, end - pos);
            if (!line.empty() && line.back() == L'\r') line.pop_back();
            size_t eq = line.find(L'=');
            if (eq != std::wstring::npos && !line.empty() && line[0] != L'#') {
                m[line.substr(0, eq)] = line.substr(eq + 1);
            }
            pos = end + 1;
        }
    }

    job.layoutName = Get(m, L"layout.name", L"My UI");
    job.projectFile = Get(m, L"project.file", L"");

    std::wstring projectDefault;
    std::wstring sibling = ParentFolder(AppRoot()) + L"\\AddOns";   // ...\WoW Forever - Addons\AddOns
    if (!AppRoot().empty() && FolderExists(sibling)) projectDefault = sibling;
    job.destProject = Get(m, L"dest.project", L"");
    if (job.destProject.empty()) job.destProject = projectDefault;
    job.destWow = Get(m, L"dest.wow", L"");
    if (job.destWow.empty()) job.destWow = FindWowAddOns();
    job.toProject = Get(m, L"dest.project.on", L"1") != L"0" && !job.destProject.empty();
    job.toWow = Get(m, L"dest.wow.on", L"1") != L"0" && !job.destWow.empty();

    for (LayerData& l : job.layers) {
        std::wstring k = L"layer." + std::to_wstring(l.layerId) + L".";
        auto name = m.find(k + L"name");
        if (name == m.end()) continue;
        LayerChoice& c = l.choice;
        c.name = name->second;
        c.parent = Get(m, k + L"parent", c.parent);
        c.kind = KindFrom(Get(m, k + L"kind", L"picture"));
        c.value = Get(m, k + L"value", L"");
        if (!FindValue(c.value)) c.value.clear();
        c.direction = Get(m, k + L"direction", L"RIGHT");
        c.justify = Get(m, k + L"justify", L"CENTER");
        c.darkBackground = Get(m, k + L"background", L"1") != L"0";
        c.barText = Get(m, k + L"bartext", L"");
        c.remembered = true;
    }

    for (int i = 1; i < 1000; ++i) {
        std::wstring k = L"parent." + std::to_wstring(i) + L".";
        auto name = m.find(k + L"name");
        if (name == m.end()) break;
        job.parentUnits[name->second] = Get(m, k + L"unit", L"");
        if (std::find(job.knownParents.begin(), job.knownParents.end(), name->second) == job.knownParents.end()) {
            job.knownParents.push_back(name->second);
        }
    }
}

void SaveSettings(const ExportJob& job) {
    std::wstring out = L"# sUIte Export: answers from the last export. Safe to delete.\n";
    out += L"layout.name=" + OneLine(job.layoutName) + L"\n";
    out += L"project.file=" + OneLine(job.projectFile) + L"\n";
    out += L"dest.project=" + OneLine(job.destProject) + L"\n";
    out += L"dest.project.on=" + std::wstring(job.toProject ? L"1" : L"0") + L"\n";
    out += L"dest.wow=" + OneLine(job.destWow) + L"\n";
    out += L"dest.wow.on=" + std::wstring(job.toWow ? L"1" : L"0") + L"\n";
    for (const LayerData& l : job.layers) {
        const LayerChoice& c = l.choice;
        std::wstring k = L"layer." + std::to_wstring(l.layerId) + L".";
        out += k + L"name=" + OneLine(c.name) + L"\n";
        out += k + L"parent=" + OneLine(c.parent) + L"\n";
        out += k + L"kind=" + KindName(c.kind) + L"\n";
        out += k + L"value=" + c.value + L"\n";
        out += k + L"direction=" + c.direction + L"\n";
        out += k + L"justify=" + c.justify + L"\n";
        out += k + L"background=" + std::wstring(c.darkBackground ? L"1" : L"0") + L"\n";
        out += k + L"bartext=" + c.barText + L"\n";
    }
    int i = 0;
    for (const auto& p : job.parentUnits) {
        // A parent name containing '=' would still load correctly: only the
        // key part (before the first '=') is parsed.
        std::wstring k = L"parent." + std::to_wstring(++i) + L".";
        out += k + L"name=" + OneLine(p.first) + L"\n";
        out += k + L"unit=" + p.second + L"\n";
    }
    if (!WriteWholeFile(SettingsPath(), ToUtf8(out))) {
        Log(2, L"Could not save the export answers to " + SettingsPath());
    }
}

}  // namespace sx
