// Small helpers shared by the command-line tools: UTF-8 arguments on Windows, last line of a log.
#pragma once

#include <string>
#include <vector>

#ifdef _WIN32
#define SUI_MAIN                                                       \
    int SuiMain(const std::vector<std::string>& args);                  \
    int wmain(int argc, wchar_t** argv) {                               \
        return SuiMain(sui::WideArgs(argc, argv));                      \
    }                                                                   \
    int SuiMain(const std::vector<std::string>& args)
#else
#define SUI_MAIN                                                       \
    int SuiMain(const std::vector<std::string>& args);                  \
    int main(int argc, char** argv) {                                   \
        return SuiMain(std::vector<std::string>(argv, argv + argc));    \
    }                                                                   \
    int SuiMain(const std::vector<std::string>& args)
#endif

namespace sui {

#ifdef _WIN32
std::vector<std::string> WideArgs(int argc, wchar_t** argv);
#endif

// The last non-empty line of a text file ("" if none), read from its last 1 MiB.
std::string LastLine(const std::string& path);

}  // namespace sui
