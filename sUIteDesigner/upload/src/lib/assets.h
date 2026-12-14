// The other files a pack may hold: thumbnail.png and info.txt. Both are checked and re-written.
#pragma once

#include "common.h"
#include "policy.h"

namespace sui {

// PNG: signature, chunk CRCs, IHDR sanity and size limits, no interlace, only critical chunks plus the kept
// ancillary ones, nothing after IEND; the image data must inflate to exactly the size the header implies
// with valid filter bytes. Canonical output: IHDR, PLTE, tRNS, one IDAT (the same zlib stream), IEND. Text,
// metadata and unknown ancillary chunks (places to hide data) are dropped.
bool CheckPng(const Bytes& png, const PngPolicy& policy, Bytes& canonical, Report& report);

// info.txt: UTF-8 "key=value" lines, keys from the policy, each once, plain text values.
// Canonical output: the keys in policy order, "\n" line ends, no BOM.
bool CheckInfo(const Bytes& text, const Policy& policy, Bytes& canonical, Report& report);

// The text rules every user string follows (length, control and direction characters, WoW escapes).
bool CheckTextRules(const std::string& s, uint64_t maxChars, const Policy& policy, Report& report,
                    const std::string& where);

}  // namespace sui
