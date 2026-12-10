# Runtime extensions

The executable is the permanent native host. It discovers extension files under `objects/` at application startup. Changes to `.sui`, `.suf`, and `.suh` definitions are checked about once per second and reloaded while the application is open. Native modules are loaded at startup, so close and reopen the application after adding, replacing, or removing a DLL.

## Extension types

- `objects/ui/**/*.sui` defines the UI items, layout settings, toolbar controls, panels, and themes understood by the current UI renderer.
- `objects/features/**/*.suf` and `objects/handlers/**/*.suh` define interpreted events, control flow, state, math, strings, lists, and host-command calls. See `objects/features/README.md`.
- `objects/modules/**/*.suiplugin.dll` supplies new native behavior. A module can handle commands and events, paint through a borrowed HDC, receive idle callbacks and eligible Win32 messages, and use the host state, file, document, path, selection, undo, and redo APIs.

Plugins can also read and set solid, linear-gradient, and radial-gradient fills through the append-only `document_fill_get` and `document_fill_set` host APIs. Gradient stops support arbitrary counts, offsets, and opacity.

The module API is a stable C ABI. Its public header is `objects/modules/sdk/PluginAPI.h`; a small example is in `objects/modules/examples/`. The example is source only. The host loads only compatible Windows x64 DLLs with filenames ending in `.suiplugin.dll`.

## Add a native module

1. Implement `SuitePlugin_Entry` and return a `SuitePluginDescriptorV1` using the public header.
2. Produce a Windows x64 DLL using the plugin author's own native toolchain. This compiles the extension module only; it does not rebuild or replace `sUIteDesigner.exe`.
3. Put the finished DLL and any private dependencies under `objects/modules/`. Keep dependencies beside the module or in a subfolder; Windows module loading searches the module's directory and standard Windows locations.
4. Restart the application. Check `logs/runtime.log` if initialization fails.

The host calls `on_command` for host commands that built-in behavior does not handle. A module may define its own command names and behavior there, then invoke them from feature files with `call`. It can also use its own internal services, data, rendering and event logic without adding entries to the host executable.

For the example module, a feature block can invoke its command like this:

```text
event app.start
call example.hello
end
```

## Capability boundary

The extension model is intentionally open-ended: a module can implement arbitrary behavior expressible by native code and the host/operating-system interfaces available to it. The host cannot infer code or behavior that no extension supplies. A new native module must be provided as a compatible DLL; the host executable itself does not need to be rebuilt to load it.

Native modules execute inside the application process with the current user's permissions. A faulty or untrusted module can corrupt data, destabilize the application, or access resources available to the process. Install modules only from sources you trust.
