#pragma once

/*
  sUIte Designer stable native extension ABI.
  This header is intentionally C-compatible. Keep exported structures append-only.
  A plugin is a Windows DLL exporting SuitePlugin_Entry.
*/
#include <stdint.h>
#include <stddef.h>
#include <wchar.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SUITE_PLUGIN_ABI_VERSION 1u
#define SUITE_PLUGIN_ENTRY_NAME "SuitePlugin_Entry"
#define SUITE_DOCUMENT_TYPE_CUSTOM_BASE 0x00010000u
#define SUITE_HOST_HAS_FIELD(host, field) ((host) && (host)->struct_size >= (uint32_t)(offsetof(SuiteHostApiV1, field) + sizeof((host)->field)))

#if defined(_WIN32)
  #define SUITE_PLUGIN_EXPORT __declspec(dllexport)
  #define SUITE_PLUGIN_CALL __cdecl
#else
  #define SUITE_PLUGIN_EXPORT
  #define SUITE_PLUGIN_CALL
#endif

typedef struct SuiteDocumentPointV1 { double x; double y; } SuiteDocumentPointV1;
typedef struct SuitePathNodeV1 {
    uint32_t struct_size;
    uint32_t point_type; /* 0 straight, 1 incoming/previous, 2 outgoing/next, 3 exclusive, 4 non-exclusive */
    double incoming_x;
    double incoming_y;
    double outgoing_x;
    double outgoing_y;
} SuitePathNodeV1;

typedef struct SuiteDocumentObjectV1 {
    uint32_t struct_size;
    uint64_t id;
    uint32_t type;       /* Built-ins 1-6; extension-owned IDs start at SUITE_DOCUMENT_TYPE_CUSTOM_BASE. */
    uint32_t flags;      /* bit 0 filled, bit 1 visible, bit 2 locked */
    uint32_t stroke_color; /* Windows COLORREF layout */
    uint32_t fill_color;
    double stroke_width;
    int32_t layer;
    uint32_t point_count;
    uint32_t custom_data_size;
} SuiteDocumentObjectV1;

typedef struct SuiteGradientStopV1 {
    uint32_t struct_size;
    double offset;
    uint32_t color; /* Windows COLORREF layout */
    double opacity;
} SuiteGradientStopV1;

typedef struct SuiteFillStyleV1 {
    uint32_t struct_size;
    uint32_t style; /* 0 solid, 1 linear, 2 radial */
    double start_x;
    double start_y;
    double end_x;
    double end_y;
    uint32_t stop_count;
} SuiteFillStyleV1;

typedef struct SuiteHostApiV1 {
    uint32_t struct_size;
    uint32_t abi_version;
    void* context;

    void (SUITE_PLUGIN_CALL *state_set)(void* context, const wchar_t* key, const wchar_t* value);
    uint32_t (SUITE_PLUGIN_CALL *state_get)(void* context, const wchar_t* key, wchar_t* output, uint32_t output_chars);
    int32_t (SUITE_PLUGIN_CALL *invoke_host)(void* context, const wchar_t* command, const wchar_t* const* args, uint32_t arg_count);
    void (SUITE_PLUGIN_CALL *request_redraw)(void* context);
    void* (SUITE_PLUGIN_CALL *get_native_window)(void* context);
    const wchar_t* (SUITE_PLUGIN_CALL *get_app_root)(void* context);
    void (SUITE_PLUGIN_CALL *log)(void* context, uint32_t level, const wchar_t* message);

    /* Relative to the application root. read_file supports a size-query call. */
    int32_t (SUITE_PLUGIN_CALL *read_file)(void* context, const wchar_t* relative_path, void* buffer, uint64_t* inout_size);
    int32_t (SUITE_PLUGIN_CALL *write_file)(void* context, const wchar_t* relative_path, const void* buffer, uint64_t size);

    /* Full access to the host document model. Points are copied across the ABI. */
    uint64_t (SUITE_PLUGIN_CALL *document_count)(void* context);
    int32_t (SUITE_PLUGIN_CALL *document_get)(void* context, uint64_t index, SuiteDocumentObjectV1* object, SuiteDocumentPointV1* points, uint32_t point_capacity, uint32_t* points_required, void* custom_data, uint32_t custom_data_capacity, uint32_t* custom_data_required);
    uint64_t (SUITE_PLUGIN_CALL *document_add)(void* context, const SuiteDocumentObjectV1* object, const SuiteDocumentPointV1* points, uint32_t point_count, const void* custom_data, uint32_t custom_data_size);
    int32_t (SUITE_PLUGIN_CALL *document_update)(void* context, uint64_t id, const SuiteDocumentObjectV1* object, const SuiteDocumentPointV1* points, uint32_t point_count, const void* custom_data, uint32_t custom_data_size);
    int32_t (SUITE_PLUGIN_CALL *document_remove)(void* context, uint64_t id);
    int32_t (SUITE_PLUGIN_CALL *document_select)(void* context, uint64_t id, int32_t additive);
    void (SUITE_PLUGIN_CALL *document_clear_selection)(void* context);
    uint32_t (SUITE_PLUGIN_CALL *document_selection_get)(void* context, uint64_t* ids, uint32_t capacity);
    int32_t (SUITE_PLUGIN_CALL *document_undo)(void* context);
    int32_t (SUITE_PLUGIN_CALL *document_redo)(void* context);

    /* Reserved slots. Future ABI fields are appended after this array. */
    void* reserved[24];

    /* Optional path editing API. Check struct_size before calling these fields. */
    int32_t (SUITE_PLUGIN_CALL *document_path_get)(void* context, uint64_t id, SuitePathNodeV1* nodes, uint32_t capacity, uint32_t* required, int32_t* closed);
    int32_t (SUITE_PLUGIN_CALL *document_path_set)(void* context, uint64_t id, const SuitePathNodeV1* nodes, uint32_t count, int32_t closed);

    /* Optional fill and arbitrary-stop gradient editing API. */
    int32_t (SUITE_PLUGIN_CALL *document_fill_get)(void* context, uint64_t id, SuiteFillStyleV1* style, SuiteGradientStopV1* stops, uint32_t capacity, uint32_t* required);
    int32_t (SUITE_PLUGIN_CALL *document_fill_set)(void* context, uint64_t id, const SuiteFillStyleV1* style, const SuiteGradientStopV1* stops, uint32_t count);
} SuiteHostApiV1;

typedef struct SuitePaintContextV1 {
    uint32_t struct_size;
    void* device_context; /* HDC on Windows; borrowed for the callback duration. */
    void* native_window;  /* HWND on Windows; borrowed, never destroy the host window. */
    int32_t left;
    int32_t top;
    int32_t right;
    int32_t bottom;
    uint32_t dpi_x;
    uint32_t dpi_y;
    double zoom;
    double pan_x;
    double pan_y;
    void* reserved[8];
} SuitePaintContextV1;

typedef struct SuitePluginDescriptorV1 {
    uint32_t struct_size;
    uint32_t abi_version;
    const wchar_t* id;
    const wchar_t* name;
    const wchar_t* version;
    uint64_t capability_flags;

    /* on_event nonzero stops propagation to later modules; on_command nonzero handles the command. */
    int32_t (SUITE_PLUGIN_CALL *initialize)(const SuiteHostApiV1* host);
    void (SUITE_PLUGIN_CALL *shutdown)(void);
    int32_t (SUITE_PLUGIN_CALL *on_event)(const wchar_t* event_name, const wchar_t* payload);
    int32_t (SUITE_PLUGIN_CALL *on_command)(const wchar_t* command, const wchar_t* const* args, uint32_t arg_count);
    void (SUITE_PLUGIN_CALL *on_paint)(const SuitePaintContextV1* context);
    void (SUITE_PLUGIN_CALL *on_idle)(double delta_seconds);
    void (SUITE_PLUGIN_CALL *on_device_lost)(void);
    void (SUITE_PLUGIN_CALL *on_device_restored)(void);
    int32_t (SUITE_PLUGIN_CALL *on_native_message)(void* native_window, uint32_t message, uintptr_t wparam, intptr_t lparam, intptr_t* result);
    void* reserved[24];
} SuitePluginDescriptorV1;

typedef const SuitePluginDescriptorV1* (SUITE_PLUGIN_CALL *SuitePluginEntryFn)(uint32_t requested_abi, const SuiteHostApiV1* host);

#ifdef __cplusplus
}
#endif
