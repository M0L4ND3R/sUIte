#include "../sdk/PluginAPI.h"
#include <cwchar>

namespace {
const SuiteHostApiV1* g_host = nullptr;

int32_t SUITE_PLUGIN_CALL Initialize(const SuiteHostApiV1* host) {
    g_host = host;
    if (g_host && SUITE_HOST_HAS_FIELD(g_host, log) && g_host->log) {
        g_host->log(g_host->context, 1, L"Basic example module initialized.");
    }
    return 1;
}

int32_t SUITE_PLUGIN_CALL OnCommand(const wchar_t* command, const wchar_t* const*, uint32_t) {
    if (!command || !g_host || !SUITE_HOST_HAS_FIELD(g_host, log) || !g_host->log) return 0;
    if (std::wcscmp(command, L"example.hello") != 0) return 0;
    g_host->log(g_host->context, 1, L"Hello from an independently loaded native module.");
    return 1;
}

void SUITE_PLUGIN_CALL Shutdown() {
    g_host = nullptr;
}

SuitePluginDescriptorV1 g_descriptor{};
}

extern "C" SUITE_PLUGIN_EXPORT const SuitePluginDescriptorV1* SUITE_PLUGIN_CALL
SuitePlugin_Entry(uint32_t requestedAbi, const SuiteHostApiV1*) {
    if (requestedAbi != SUITE_PLUGIN_ABI_VERSION) return nullptr;
    g_descriptor.struct_size = sizeof(g_descriptor);
    g_descriptor.abi_version = SUITE_PLUGIN_ABI_VERSION;
    g_descriptor.id = L"example.basic";
    g_descriptor.name = L"Basic example";
    g_descriptor.version = L"1.0.0";
    g_descriptor.initialize = &Initialize;
    g_descriptor.shutdown = &Shutdown;
    g_descriptor.on_command = &OnCommand;
    return &g_descriptor;
}
