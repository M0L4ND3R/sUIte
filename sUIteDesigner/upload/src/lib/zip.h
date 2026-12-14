// Strict zip reader for upload packs, and a deterministic stored-zip writer for canonical output.
//
// The central directory is the index, and every local header must agree with it (name, method, flags, CRC,
// sizes): a zip that two unzip tools would read differently is rejected. Entries must tile the file from
// byte 0 to the central directory with no gaps or overlaps (no prepended data, no hidden data, no
// overlapping-entry bombs), and nothing may follow the end record. ZIP64, encryption, multi-disk, symlinks,
// methods other than stored/deflate, and unsafe names (traversal, absolute, drive letters, backslashes,
// device names, alternate data streams, sub-folders) are refused. Sizes and the compression ratio are
// checked from the directory before anything is inflated, and inflating stops at the declared size.
#pragma once

#include "common.h"
#include "policy.h"

namespace sui {

struct ZipEntry {
    std::string name;
    uint16_t madeBy = 0, flags = 0, method = 0;
    uint32_t crc = 0, csize = 0, usize = 0, extAttr = 0, localOffset = 0;
    size_t dataStart = 0;
};

// Reads and checks the directory. False if the zip can't be used (findings in the report).
bool ReadZipDirectory(const Bytes& zip, const PackPolicy& policy, std::vector<ZipEntry>& entries, Report& report);

// Decompresses one entry (bounded by its declared size) and checks size and CRC.
bool ExtractZipEntry(const Bytes& zip, const ZipEntry& entry, Bytes& out, Report& report);

// A zip with every file stored (no compression), fixed timestamps and no extra fields, in the given order.
Bytes WriteStoredZip(const std::vector<std::pair<std::string, Bytes>>& files);

}  // namespace sui
