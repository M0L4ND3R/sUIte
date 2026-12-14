// Static checks for the Lua in custom code layers (role=custom, prop "code").
//
// This is a gate in front of the addon's runtime sandbox (AddOns/sUIte/Sandbox.lua), not a replacement:
// static analysis of Lua can't see names built at run time ("load".."string"). What it does:
//   - real Lua 5.1/Luau lexing (long brackets, comments, every string escape decoded before checking, so
//     "\104ttp\58//" is seen as "http://")
//   - rejects bytecode (ESC, "\27Lua"), control characters, size/line/token/nesting limits
//   - rejects denied names anywhere (loadstring, getfenv, debug, _G ...), denied fields/methods (dump,
//     GetParent, anything with Secure/Attribute), strings that equal a denied name (x["loadstring"]),
//     web links, file paths and WoW hyperlink/texture escapes in strings
//   - every free (global) name must be in the sandbox's environment (Sandbox.lua SAFE_GLOBALS + env.*)
//   - optionally "while true do" / "until false" without any break (would freeze the game on its first run)
#pragma once

#include "common.h"
#include "policy.h"

namespace sui {

void ScanLuaCode(const std::string& code, const CodePolicy& policy, Report& report, const std::string& where);

}  // namespace sui
