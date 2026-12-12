// sUIte Export module: finds the sUIte addon inside the WoW Forever folder.
//
// The person picks the folder WoW Forever is installed in (or any folder above
// or inside it). The search looks for Interface\AddOns\sUIte, breadth first so
// the shallowest match wins, case-insensitively (Windows paths are), at most 7
// folders deep, and skips folders that are big and can't hold addons. It also
// reports the Interface\AddOns folder it saw on the way, so Export can install
// the addon there when it is missing (Install.cpp).

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include "Model.h"

#include <cwctype>
#include <deque>
#include <set>

namespace sx {

namespace {

std::wstring Lower(std::wstring s) {
    for (wchar_t& c : s) c = static_cast<wchar_t>(std::towlower(c));
    return s;
}

std::wstring StripSlash(std::wstring p) {
    while (p.size() > 3 && (p.back() == L'\\' || p.back() == L'/')) p.pop_back();
    return p;
}

std::wstring LastPart(const std::wstring& p) {
    size_t s = p.find_last_of(L"\\/");
    return s == std::wstring::npos ? p : p.substr(s + 1);
}

std::wstring ParentOf(const std::wstring& p) {
    size_t s = p.find_last_of(L"\\/");
    return s == std::wstring::npos ? L"" : p.substr(0, s);
}

bool IsSkipped(const std::wstring& lowerName) {
    static const std::set<std::wstring> skip = {
        L"data", L"cache", L"logs", L"errors", L"screenshots", L"wtf", L"utils", L"fonts", L"$recycle.bin",
        L"windows", L"node_modules", L".git", L"programdata", L"appdata", L"system volume information",
        L"msocache", L"perflogs", L"recovery", L"temp", L"tmp", L"textures", L"sounds", L"movies",
    };
    return skip.count(lowerName) > 0;
}

// The real spelling of an existing folder (so messages show "AddOns", not "addons").
std::wstring RealCase(const std::wstring& path) {
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW(path.c_str(), &fd);
    if (h == INVALID_HANDLE_VALUE) return path;
    FindClose(h);
    return ParentOf(path) + L"\\" + fd.cFileName;
}

}  // namespace

bool FindSuiteAddon(const std::wstring& folderIn, std::wstring& addonPath, std::wstring& note,
                    std::wstring* addonsFolder) {
    addonPath.clear();
    note.clear();
    if (addonsFolder) addonsFolder->clear();
    std::wstring folder = folderIn;
    for (wchar_t& c : folder) {
        if (c == L'/') c = L'\\';
    }
    folder = StripSlash(folder);
    if (!FolderExists(folder)) {
        note = L"The folder \"" + folderIn + L"\" does not exist.";
        return false;
    }
    // The person may have picked the sUIte folder itself, or AddOns, or Interface.
    std::wstring last = Lower(LastPart(folder));
    if (last == L"suite" && Lower(LastPart(ParentOf(folder))) == L"addons") {
        addonPath = folder;
        if (addonsFolder) *addonsFolder = ParentOf(folder);
        return true;
    }
    if (last == L"addons") {
        if (addonsFolder) *addonsFolder = folder;
        if (FolderExists(folder + L"\\sUIte")) {
            addonPath = RealCase(folder + L"\\sUIte");
            return true;
        }
        note = L"The sUIte addon is not installed in " + folder + L".";
        return false;
    }
    if (last == L"interface" && FolderExists(folder + L"\\AddOns")) {
        std::wstring addons = RealCase(folder + L"\\AddOns");
        if (addonsFolder) *addonsFolder = addons;
        if (FolderExists(addons + L"\\sUIte")) {
            addonPath = RealCase(addons + L"\\sUIte");
            return true;
        }
        note = L"The sUIte addon is not installed in " + addons + L".";
        return false;
    }

    const int maxDepth = 7;
    const size_t maxFolders = 60000;
    size_t visited = 0;
    std::wstring addonsWithoutSuite;
    std::deque<std::pair<std::wstring, int>> queue;
    queue.push_back({folder, 0});
    while (!queue.empty()) {
        auto [dir, depth] = queue.front();
        queue.pop_front();
        if (++visited > maxFolders) {
            note = L"The folder is very big; the search stopped after " + std::to_wstring(maxFolders) +
                   L" folders. Choose the WoW Forever folder itself.";
            break;
        }
        std::wstring candidate = dir + L"\\Interface\\AddOns\\sUIte";
        if (FolderExists(candidate)) {
            std::wstring iface = RealCase(dir + L"\\Interface");
            std::wstring addons = RealCase(iface + L"\\AddOns");
            addonPath = RealCase(addons + L"\\sUIte");
            if (addonsFolder) *addonsFolder = addons;
            return true;
        }
        if (addonsWithoutSuite.empty() && FolderExists(dir + L"\\Interface\\AddOns")) {
            addonsWithoutSuite = RealCase(RealCase(dir + L"\\Interface") + L"\\AddOns");
        }
        if (depth >= maxDepth) continue;
        WIN32_FIND_DATAW fd;
        HANDLE h = FindFirstFileExW((dir + L"\\*").c_str(), FindExInfoBasic, &fd, FindExSearchLimitToDirectories,
                                    nullptr, FIND_FIRST_EX_LARGE_FETCH);
        if (h == INVALID_HANDLE_VALUE) continue;
        do {
            if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) continue;
            if (fd.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) continue;   // no junction loops
            std::wstring name = fd.cFileName;
            if (name == L"." || name == L"..") continue;
            std::wstring low = Lower(name);
            if (IsSkipped(low) || low == L"interface") continue;
            queue.push_back({dir + L"\\" + name, depth + 1});
        } while (FindNextFileW(h, &fd));
        FindClose(h);
    }
    if (!addonsWithoutSuite.empty()) {
        if (addonsFolder) *addonsFolder = addonsWithoutSuite;
        note = L"Found " + addonsWithoutSuite + L", but the sUIte addon is not installed there.";
    } else if (note.empty()) {
        note = L"Could not find Interface\\AddOns inside \"" + folder +
               L"\". Choose the folder WoW Forever is installed in (the one that holds the Interface folder).";
    }
    return false;
}

}  // namespace sx
