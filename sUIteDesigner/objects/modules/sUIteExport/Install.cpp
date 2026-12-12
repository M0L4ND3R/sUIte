// sUIte Export module: installs or updates the sUIte addon before a design is written.
//
// The designer ships the addon next to itself: <designer root>\..\AddOns\sUIte
// (the designer root is the folder holding sUIteDesigner.exe). Before an export:
//   - not installed in the chosen WoW folder: it is copied into the Interface\AddOns
//     folder found there (same search as for the addon itself, WowFind.cpp);
//   - installed, but the "## Version:" in its sUIte.toc is lower than the bundled one:
//     the bundled files are copied over it;
//   - the same version (or a newer one): nothing is copied.
// Nothing is ever deleted. Inside the installed Designs\ folder nothing is
// overwritten either: only a missing Designs.xml is copied (the exporter rebuilds
// it anyway), so exported designs always survive an update. sUIte.toc is copied
// last, so an update that stops half-way still says the old version and is
// retried by the next export.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include "Model.h"

#include <algorithm>
#include <cwctype>

namespace sx {

namespace {

std::wstring Lower(std::wstring s) {
    for (wchar_t& c : s) c = static_cast<wchar_t>(std::towlower(c));
    return s;
}

std::wstring Trim(const std::wstring& s) {
    size_t a = s.find_first_not_of(L" \t\r\n");
    if (a == std::wstring::npos) return L"";
    size_t b = s.find_last_not_of(L" \t\r\n");
    return s.substr(a, b - a + 1);
}

std::wstring ParentOf(const std::wstring& p) {
    size_t s = p.find_last_of(L"\\/");
    return s == std::wstring::npos ? L"" : p.substr(0, s);
}

// "C:\a\b\..\c" -> "C:\a\c"
std::wstring FullPath(const std::wstring& p) {
    if (p.empty()) return p;
    DWORD n = GetFullPathNameW(p.c_str(), 0, nullptr, nullptr);
    if (n == 0) return p;
    std::wstring out(n, L'\0');
    DWORD got = GetFullPathNameW(p.c_str(), n, &out[0], nullptr);
    if (got == 0 || got >= n) return p;
    out.resize(got);
    while (out.size() > 3 && (out.back() == L'\\' || out.back() == L'/')) out.pop_back();
    return out;
}

// "0.3.0" -> {0, 3, 0}; anything after the numbers ("0.3.0-beta") is ignored.
std::vector<int> VersionParts(const std::wstring& v) {
    std::vector<int> parts;
    int cur = 0;
    bool digit = false;
    for (wchar_t c : v) {
        if (c >= L'0' && c <= L'9') {
            cur = cur * 10 + (c - L'0');
            digit = true;
            if (cur > 1000000) cur = 1000000;
        } else if (c == L'.' && digit) {
            parts.push_back(cur);
            cur = 0;
            digit = false;
        } else {
            break;
        }
    }
    if (digit) parts.push_back(cur);
    return parts;
}

// < 0 when a is older than b, 0 when equal, > 0 when newer. A missing version is the oldest.
int CompareVersions(const std::wstring& a, const std::wstring& b) {
    std::vector<int> x = VersionParts(a), y = VersionParts(b);
    size_t n = std::max(x.size(), y.size());
    for (size_t i = 0; i < n; ++i) {
        int p = i < x.size() ? x[i] : 0, q = i < y.size() ? y[i] : 0;
        if (p != q) return p < q ? -1 : 1;
    }
    if (x.empty() != y.empty()) return x.empty() ? -1 : 1;
    return 0;
}

std::wstring Shown(const std::wstring& version) { return version.empty() ? L"(no version)" : version; }

struct CopyResult {
    size_t copied = 0, kept = 0;
    std::wstring failed;   // the first file that could not be copied
};

bool CopyOne(const std::wstring& from, const std::wstring& to, CopyResult& r) {
    DWORD a = GetFileAttributesW(to.c_str());
    if (a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_READONLY)) {
        SetFileAttributesW(to.c_str(), a & ~static_cast<DWORD>(FILE_ATTRIBUTE_READONLY));
    }
    if (!CopyFileW(from.c_str(), to.c_str(), FALSE)) {
        if (r.failed.empty()) r.failed = to;
        return false;
    }
    ++r.copied;
    return true;
}

// Copies the folder `from` into `to`. rel is the path below the addon folder ("" at the top).
void CopyTree(const std::wstring& from, const std::wstring& to, const std::wstring& rel, CopyResult& r,
              std::vector<std::pair<std::wstring, std::wstring>>& last) {
    if (!MakeFolder(to)) {
        if (r.failed.empty()) r.failed = to;
        return;
    }
    const bool inDesigns = Lower(rel) == L"designs";
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW((from + L"\\*").c_str(), &fd);
    if (h == INVALID_HANDLE_VALUE) return;
    do {
        std::wstring name = fd.cFileName;
        if (name == L"." || name == L".." || name.empty() || name[0] == L'.') continue;
        if (fd.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_HIDDEN | FILE_ATTRIBUTE_SYSTEM)) continue;
        std::wstring src = from + L"\\" + name, dst = to + L"\\" + name;
        std::wstring sub = rel.empty() ? name : rel + L"\\" + name;
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
            // The installed Designs folder belongs to the person: no design folders are copied into it.
            if (inDesigns) continue;
            CopyTree(src, dst, sub, r, last);
            continue;
        }
        if (inDesigns) {
            // Only a missing file (Designs.xml) is added; nothing in Designs is overwritten.
            if (FileExists(dst)) { ++r.kept; continue; }
            CopyOne(src, dst, r);
            continue;
        }
        if (rel.empty() && Lower(name) == L"suite.toc") {
            last.push_back({src, dst});   // the version line goes in last
            continue;
        }
        CopyOne(src, dst, r);
    } while (FindNextFileW(h, &fd));
    FindClose(h);
}

}  // namespace

std::wstring BundledAddonFolder() {
    std::vector<std::wstring> roots;
    std::wstring app = AppRoot();
    if (!app.empty()) roots.push_back(app);
    // Fallback: the module sits in <designer root>\objects\modules\sUIteExport.
    std::wstring mod = ModuleFolder();
    if (!mod.empty()) roots.push_back(ParentOf(ParentOf(ParentOf(mod))));
    for (const std::wstring& root : roots) {
        if (root.empty()) continue;
        std::wstring candidate = FullPath(root + L"\\..\\AddOns\\sUIte");
        if (FileExists(candidate + L"\\sUIte.toc")) return candidate;
    }
    return L"";
}

std::wstring TocVersion(const std::wstring& addonPath) {
    std::string bytes;
    if (!ReadWholeFile(addonPath + L"\\sUIte.toc", bytes, 1024 * 1024)) return L"";
    std::wstring text = FromUtf8(bytes);
    size_t pos = 0;
    while (pos < text.size()) {
        size_t e = text.find(L'\n', pos);
        if (e == std::wstring::npos) e = text.size();
        std::wstring line = Trim(text.substr(pos, e - pos));
        pos = e + 1;
        if (line.compare(0, 2, L"##") != 0) continue;
        std::wstring rest = Trim(line.substr(2));
        size_t colon = rest.find(L':');
        if (colon == std::wstring::npos) continue;
        if (Lower(Trim(rest.substr(0, colon))) == L"version") return Trim(rest.substr(colon + 1));
    }
    return L"";
}

AddonPlan PlanAddon(const std::wstring& wowFolder) {
    AddonPlan plan;
    plan.bundledPath = BundledAddonFolder();
    if (!plan.bundledPath.empty()) plan.bundledVersion = TocVersion(plan.bundledPath);
    if (wowFolder.empty()) {
        plan.note = L"Choose the folder WoW Forever is installed in.";
        return plan;
    }
    std::wstring note;
    if (FindSuiteAddon(wowFolder, plan.addonPath, note, &plan.addonsFolder)) {
        plan.installedVersion = TocVersion(plan.addonPath);
        if (plan.bundledPath.empty()) {
            plan.action = AddonPlan::Keep;
            plan.note = L"The designer's own copy of the addon (AddOns\\sUIte next to the sUIteDesigner folder) "
                        L"was not found, so the installed addon can't be updated.";
            return plan;
        }
        if (FullPath(plan.bundledPath) == FullPath(plan.addonPath)) {
            plan.action = AddonPlan::UpToDate;   // exporting into the designer's own copy
            return plan;
        }
        int c = CompareVersions(plan.installedVersion, plan.bundledVersion);
        plan.action = c < 0 ? AddonPlan::Update : (c == 0 ? AddonPlan::UpToDate : AddonPlan::Newer);
        return plan;
    }
    if (!plan.addonsFolder.empty()) {
        if (plan.bundledPath.empty()) {
            plan.note = note + L" The designer's own copy of the addon (AddOns\\sUIte next to the sUIteDesigner "
                               L"folder) was not found, so it can't be installed. Copy the sUIte folder into "
                               L"Interface\\AddOns by hand, then export again.";
            return plan;
        }
        plan.action = AddonPlan::Install;
        plan.addonPath = plan.addonsFolder + L"\\sUIte";
        return plan;
    }
    plan.note = note;
    return plan;
}

std::wstring PlanStatus(const AddonPlan& plan) {
    const std::wstring bundled = Shown(plan.bundledVersion), installed = Shown(plan.installedVersion);
    switch (plan.action) {
        case AddonPlan::Install:
            return L"sUIte is not installed in " + plan.addonsFolder + L". Export will install sUIte " + bundled + L" there.";
        case AddonPlan::Update:
            return L"Found sUIte " + installed + L": " + plan.addonPath + L". Export will update it to " + bundled +
                   L" (your designs are kept).";
        case AddonPlan::UpToDate:
            return L"Found the sUIte addon: " + plan.addonPath + L" (sUIte " + installed + L" is up to date).";
        case AddonPlan::Newer:
            return L"Found sUIte " + installed + L": " + plan.addonPath + L" (newer than this designer's " + bundled +
                   L"; it is left as it is).";
        case AddonPlan::Keep:
            return L"Found the sUIte addon: " + plan.addonPath + L". " + plan.note;
        default:
            return plan.note;
    }
}

bool ApplyAddonPlan(const AddonPlan& plan, std::wstring& message) {
    const std::wstring bundled = Shown(plan.bundledVersion), installed = Shown(plan.installedVersion);
    switch (plan.action) {
        case AddonPlan::UpToDate:
            message = L"sUIte " + installed + L" is up to date.";
            return true;
        case AddonPlan::Newer:
            message = L"sUIte " + installed + L" is installed, newer than this designer's " + bundled + L"; it was left as it is.";
            return true;
        case AddonPlan::Keep:
            message = L"sUIte " + installed + L" is installed. " + plan.note;
            return true;
        case AddonPlan::Install:
        case AddonPlan::Update:
            break;
        default:
            message = plan.note.empty() ? L"The sUIte addon could not be found or installed." : plan.note;
            return false;
    }
    CopyResult r;
    std::vector<std::pair<std::wstring, std::wstring>> last;
    CopyTree(plan.bundledPath, plan.addonPath, L"", r, last);
    if (r.failed.empty()) {
        for (const auto& f : last) CopyOne(f.first, f.second, r);
    }
    const bool install = plan.action == AddonPlan::Install;
    if (!r.failed.empty()) {
        message = std::wstring(install ? L"Could not install" : L"Could not update") + L" the sUIte addon: " + r.failed +
                  L" could not be written. Is the game folder write-protected? (Under C:\\Program Files the "
                  L"designer may need to run as administrator.)";
        Log(2, message);
        return false;
    }
    message = install ? L"Installed sUIte " + bundled
                      : L"Updated sUIte " + installed + L" \u2192 " + bundled;
    auto files = [](size_t n) { return std::to_wstring(n) + (n == 1 ? L" file" : L" files"); };
    Log(1, message + L" (" + files(r.copied) + L" copied to " + plan.addonPath + L", " + files(r.kept) +
               L" in Designs kept).");
    return true;
}

}  // namespace sx
