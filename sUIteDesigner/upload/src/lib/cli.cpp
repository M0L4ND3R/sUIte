// Command-line helpers.
#include "cli.h"

#include "common.h"

#include <filesystem>
#include <fstream>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

namespace sui {

#ifdef _WIN32
std::vector<std::string> WideArgs(int argc, wchar_t** argv) {
    std::vector<std::string> out;
    for (int i = 0; i < argc; ++i) {
        int n = WideCharToMultiByte(CP_UTF8, 0, argv[i], -1, nullptr, 0, nullptr, nullptr);
        std::string s(n > 0 ? static_cast<size_t>(n) : 0, '\0');
        if (n > 0) WideCharToMultiByte(CP_UTF8, 0, argv[i], -1, &s[0], n, nullptr, nullptr);
        if (!s.empty() && s.back() == '\0') s.pop_back();
        out.push_back(s);
    }
    return out;
}
#endif

std::string LastLine(const std::string& path) {
    std::ifstream f(std::filesystem::u8path(path), std::ios::binary);
    if (!f) return "";
    f.seekg(0, std::ios::end);
    std::streamoff size = f.tellg();
    if (size <= 0) return "";
    std::streamoff take = size < (1 << 20) ? size : (1 << 20);
    f.seekg(size - take);
    std::string tail(static_cast<size_t>(take), '\0');
    f.read(&tail[0], take);
    while (!tail.empty() && (tail.back() == '\n' || tail.back() == '\r')) tail.pop_back();
    size_t k = tail.find_last_of('\n');
    return k == std::string::npos ? tail : tail.substr(k + 1);
}

}  // namespace sui
