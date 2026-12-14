// Strict zip reader and stored-zip writer (see zip.h).
#include "zip.h"

#include "inflate.h"

#include <algorithm>
#include <set>

namespace sui {
namespace {

constexpr uint32_t kLocalSig = 0x04034b50;
constexpr uint32_t kCentralSig = 0x02014b50;
constexpr uint32_t kEndSig = 0x06054b50;
constexpr uint32_t kZip64LocatorSig = 0x07064b50;
constexpr uint32_t kDescriptorSig = 0x08074b50;

uint32_t U32At(const Bytes& b, size_t o) {
    return static_cast<uint32_t>(b[o]) | (static_cast<uint32_t>(b[o + 1]) << 8) | (static_cast<uint32_t>(b[o + 2]) << 16) |
           (static_cast<uint32_t>(b[o + 3]) << 24);
}

std::string Lower(std::string s) {
    for (char& c : s) {
        if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
    }
    return s;
}

// Name rules. Reports and returns false for an unsafe or unsupported name.
bool CheckName(const std::string& name, const PackPolicy& p, Report& r) {
    const std::string q = "\"" + Quote(name) + "\"";
    if (name.empty()) {
        r.Add("ZIP_PATH_INVALID", Severity::Malicious, "an entry has no name");
        return false;
    }
    for (unsigned char c : name) {
        if (c < 0x20 || c == 0x7f) {
            r.Add("ZIP_PATH_INVALID", Severity::Malicious, "control character in entry name " + q);
            return false;
        }
    }
    if (name[0] == '/' || name[0] == '\\' ||
        (name.size() >= 2 && name[1] == ':' && ((name[0] >= 'a' && name[0] <= 'z') || (name[0] >= 'A' && name[0] <= 'Z')))) {
        r.Add("ZIP_PATH_ABSOLUTE", Severity::Malicious, "absolute path " + q);
        return false;
    }
    // ".." as any path component, with either separator.
    size_t b = 0;
    for (size_t i = 0; i <= name.size(); ++i) {
        if (i == name.size() || name[i] == '/' || name[i] == '\\') {
            std::string part = name.substr(b, i - b);
            if (part == "..") {
                r.Add("ZIP_PATH_TRAVERSAL", Severity::Malicious, "path traversal in " + q);
                return false;
            }
            b = i + 1;
        }
    }
    if (name.find('\\') != std::string::npos || name.find(':') != std::string::npos) {
        r.Add("ZIP_PATH_INVALID", Severity::Malicious, "backslash or colon in entry name " + q);
        return false;
    }
    if (name.back() == '.' || name.back() == ' ') {
        r.Add("ZIP_PATH_INVALID", Severity::Malicious, "entry name ends in a dot or space " + q);
        return false;
    }
    std::string stem = Lower(name.substr(0, name.find('.')));
    while (!stem.empty() && (stem.back() == ' ' || stem.back() == '.')) stem.pop_back();   // "con .x"
    static const std::set<std::string> devices = {"con",  "prn",  "aux",  "nul",  "com1", "com2", "com3", "com4",
                                                  "com5", "com6", "com7", "com8", "com9", "lpt1", "lpt2", "lpt3",
                                                  "lpt4", "lpt5", "lpt6", "lpt7", "lpt8", "lpt9", "conin$", "conout$"};
    if (devices.count(stem)) {
        r.Add("ZIP_PATH_INVALID", Severity::Malicious, "Windows device name " + q);
        return false;
    }
    if (name.find('/') != std::string::npos) {
        r.Add("ZIP_ENTRY_NOT_ALLOWED", Severity::Policy, "folders are not allowed in a pack: " + q);
        return false;
    }
    if (name.size() > p.maxNameChars) {
        r.Add("ZIP_PATH_INVALID", Severity::Policy, "entry name too long " + q);
        return false;
    }
    for (unsigned char c : name) {
        bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == ' ' ||
                  c == '.' || c == '_' || c == '-' || c == '(' || c == ')';
        if (!ok) {
            r.Add("ZIP_PATH_INVALID", Severity::Policy, "entry names may use A-Z a-z 0-9 space . _ - ( ) only: " + q);
            return false;
        }
    }
    return true;
}

}  // namespace

bool ReadZipDirectory(const Bytes& z, const PackPolicy& p, std::vector<ZipEntry>& entries, Report& r) {
    entries.clear();
    if (z.size() < 22) {
        r.Add("ZIP_STRUCTURE", Severity::Format, "too short for a zip");
        return false;
    }
    // The end record: the last signature within the last 64 KiB + 22 bytes.
    size_t eocd = std::string::npos;
    size_t lowest = z.size() > 22 + 65535 ? z.size() - 22 - 65535 : 0;
    for (size_t o = z.size() - 22 + 1; o-- > lowest;) {
        if (U32At(z, o) == kEndSig) { eocd = o; break; }
    }
    if (eocd == std::string::npos) {
        r.Add("ZIP_STRUCTURE", Severity::Format, "no end-of-directory record");
        return false;
    }
    ByteReader e(z.data() + eocd, z.size() - eocd);
    uint32_t sig, cdSize, cdOffset;
    uint16_t disk, cdDisk, onDisk, total, commentLen;
    e.U32(sig); e.U16(disk); e.U16(cdDisk); e.U16(onDisk); e.U16(total); e.U32(cdSize); e.U32(cdOffset); e.U16(commentLen);
    if (eocd + 22 + commentLen != z.size()) {
        r.Add("ZIP_TRAILING_DATA", Severity::Malicious, "data after the end of the zip");
        return false;
    }
    if (commentLen > p.maxCommentBytes) {
        r.Add("ZIP_COMMENT", Severity::Policy, "the zip has a comment of " + std::to_string(commentLen) + " bytes");
        return false;
    }
    if (eocd >= 20 && U32At(z, eocd - 20) == kZip64LocatorSig) {
        r.Add("ZIP_UNSUPPORTED", Severity::Policy, "ZIP64 is not accepted");
        return false;
    }
    if (total == 0xFFFF || cdSize == 0xFFFFFFFFu || cdOffset == 0xFFFFFFFFu) {
        r.Add("ZIP_UNSUPPORTED", Severity::Policy, "ZIP64 is not accepted");
        return false;
    }
    if (disk != 0 || cdDisk != 0 || onDisk != total) {
        r.Add("ZIP_UNSUPPORTED", Severity::Policy, "multi-part zips are not accepted");
        return false;
    }
    if (total > p.maxEntries) {
        r.Add("ZIP_TOO_MANY_ENTRIES", Severity::Policy,
              std::to_string(total) + " entries (most " + std::to_string(p.maxEntries) + ")");
        return false;
    }
    if (static_cast<uint64_t>(cdOffset) + cdSize != eocd) {
        r.Add("ZIP_GAP", Severity::Malicious, "the central directory is not where the end record says");
        return false;
    }

    ByteReader cd(z.data() + cdOffset, cdSize);
    std::set<std::string> lowerNames;
    uint64_t totalBytes = 0;
    for (uint16_t i = 0; i < total; ++i) {
        ZipEntry en;
        uint16_t needed, time, date, nameLen, extraLen, commentLen2, diskStart, intAttr;
        if (!cd.U32(sig) || sig != kCentralSig || !cd.U16(en.madeBy) || !cd.U16(needed) || !cd.U16(en.flags) ||
            !cd.U16(en.method) || !cd.U16(time) || !cd.U16(date) || !cd.U32(en.crc) || !cd.U32(en.csize) ||
            !cd.U32(en.usize) || !cd.U16(nameLen) || !cd.U16(extraLen) || !cd.U16(commentLen2) || !cd.U16(diskStart) ||
            !cd.U16(intAttr) || !cd.U32(en.extAttr) || !cd.U32(en.localOffset)) {
            r.Add("ZIP_STRUCTURE", Severity::Format, "damaged central directory");
            return false;
        }
        const uint8_t* np;
        if (!cd.Take(nameLen, np) || !cd.Skip(extraLen) || !cd.Skip(commentLen2)) {
            r.Add("ZIP_STRUCTURE", Severity::Format, "damaged central directory");
            return false;
        }
        en.name.assign(reinterpret_cast<const char*>(np), nameLen);
        if (diskStart != 0) {
            r.Add("ZIP_UNSUPPORTED", Severity::Policy, "multi-part zips are not accepted");
            return false;
        }
        if (en.flags & 0x0041) {
            r.Add("ZIP_ENCRYPTED", Severity::Policy, "encrypted entries are not accepted");
            return false;
        }
        unsigned host = en.madeBy >> 8;
        unsigned mode = en.extAttr >> 16;
        if (((host == 3 || host == 19) && (mode & 0xF000) == 0xA000) || ((host == 0 || host == 10) && (en.extAttr & 0x400))) {
            r.Add("ZIP_SYMLINK", Severity::Malicious, "symbolic link or reparse point \"" + Quote(en.name) + "\"");
            return false;
        }
        if (!ValidUtf8(en.name)) {
            r.Add("ZIP_PATH_INVALID", Severity::Malicious, "entry name is not UTF-8");
            return false;
        }
        if (!CheckName(en.name, p, r)) return false;
        if (!lowerNames.insert(Lower(en.name)).second) {
            r.Add("ZIP_DUPLICATE_NAME", Severity::Malicious, "two entries named \"" + Quote(en.name) + "\"");
            return false;
        }
        if (en.method != 0 && en.method != 8) {
            r.Add("ZIP_UNSUPPORTED", Severity::Policy, "compression method " + std::to_string(en.method));
            return false;
        }
        if (en.method == 0 && en.csize != en.usize) {
            r.Add("ZIP_HEADER_MISMATCH", Severity::Malicious, "stored entry with two different sizes");
            return false;
        }
        if (en.usize > p.maxEntryBytes) {
            r.Add("ZIP_ENTRY_TOO_LARGE", Severity::Policy, "\"" + Quote(en.name) + "\" unpacks to " +
                                                                std::to_string(en.usize) + " bytes");
            return false;
        }
        totalBytes += en.usize;
        if (totalBytes > p.maxTotalBytes) {
            r.Add("ZIP_TOO_LARGE", Severity::Policy, "the pack unpacks to more than " + std::to_string(p.maxTotalBytes) + " bytes");
            return false;
        }
        if (en.method == 8 && (en.csize == 0 ? en.usize > 0 : en.usize / en.csize >= p.maxRatio)) {
            r.Add("ZIP_RATIO", Severity::Malicious, "\"" + Quote(en.name) + "\" compresses " +
                                                       (en.csize ? std::to_string(en.usize / en.csize) : std::string("infinitely")) +
                                                       ":1 (a zip bomb pattern)");
            return false;
        }
        entries.push_back(en);
    }
    if (!cd.AtEnd()) {
        r.Add("ZIP_GAP", Severity::Malicious, "extra bytes inside the central directory");
        return false;
    }

    // Local headers: must match the directory and tile [0, cdOffset).
    std::vector<std::pair<size_t, size_t>> regions;
    for (ZipEntry& en : entries) {
        size_t lo = en.localOffset;
        if (lo > cdOffset || cdOffset - lo < 30) {
            r.Add("ZIP_STRUCTURE", Severity::Format, "local header outside the file");
            return false;
        }
        ByteReader lh(z.data() + lo, cdOffset - lo);
        uint16_t needed, flags, method, time, date, nameLen, extraLen;
        uint32_t crc, csize, usize;
        lh.U32(sig); lh.U16(needed); lh.U16(flags); lh.U16(method); lh.U16(time); lh.U16(date);
        lh.U32(crc); lh.U32(csize); lh.U32(usize); lh.U16(nameLen); lh.U16(extraLen);
        const uint8_t* np;
        if (sig != kLocalSig || !lh.Take(nameLen, np) || !lh.Skip(extraLen)) {
            r.Add("ZIP_STRUCTURE", Severity::Format, "damaged local header");
            return false;
        }
        if (std::string(reinterpret_cast<const char*>(np), nameLen) != en.name || flags != en.flags || method != en.method) {
            r.Add("ZIP_HEADER_MISMATCH", Severity::Malicious, "local header and directory disagree for \"" + Quote(en.name) + "\"");
            return false;
        }
        bool descriptor = (flags & 0x0008) != 0;
        if (!descriptor && (crc != en.crc || csize != en.csize || usize != en.usize)) {
            r.Add("ZIP_HEADER_MISMATCH", Severity::Malicious, "local header and directory disagree for \"" + Quote(en.name) + "\"");
            return false;
        }
        en.dataStart = lo + 30 + nameLen + extraLen;
        if (en.dataStart > cdOffset || en.csize > cdOffset - en.dataStart) {
            r.Add("ZIP_STRUCTURE", Severity::Format, "entry data runs past the directory");
            return false;
        }
        size_t end = en.dataStart + en.csize;
        if (descriptor) {
            size_t k = end;
            if (cdOffset - k >= 4 && U32At(z, k) == kDescriptorSig) k += 4;
            if (cdOffset - k < 12 || U32At(z, k) != en.crc || U32At(z, k + 4) != en.csize || U32At(z, k + 8) != en.usize) {
                r.Add("ZIP_HEADER_MISMATCH", Severity::Malicious, "data descriptor disagrees for \"" + Quote(en.name) + "\"");
                return false;
            }
            end = k + 12;
        }
        regions.emplace_back(lo, end);
    }
    std::sort(regions.begin(), regions.end());
    size_t expect = 0;
    for (const auto& reg : regions) {
        if (reg.first < expect) {
            r.Add("ZIP_OVERLAP", Severity::Malicious, "entries overlap (an overlapping-file zip bomb pattern)");
            return false;
        }
        if (reg.first > expect) {
            r.Add("ZIP_GAP", Severity::Malicious, "unlisted bytes between entries (hidden or prepended data)");
            return false;
        }
        expect = reg.second;
    }
    if (expect != cdOffset) {
        r.Add("ZIP_GAP", Severity::Malicious, "unlisted bytes before the central directory");
        return false;
    }
    return true;
}

bool ExtractZipEntry(const Bytes& z, const ZipEntry& en, Bytes& out, Report& r) {
    out.clear();
    const uint8_t* data = z.data() + en.dataStart;
    if (en.method == 0) {
        out.assign(data, data + en.csize);
    } else {
        size_t used = 0;
        InflateStatus st = Inflate(data, en.csize, en.usize, out, used);
        if (st == InflateStatus::TooLarge) {
            r.Add("ZIP_SIZE_MISMATCH", Severity::Malicious, "\"" + Quote(en.name) + "\" unpacks to more than it declares");
            return false;
        }
        if (st != InflateStatus::Ok) {
            r.Add("ZIP_CORRUPT", Severity::Format, "\"" + Quote(en.name) + "\" can't be unpacked (" + InflateStatusName(st) + ")");
            return false;
        }
        if (used != en.csize) {
            r.Add("ZIP_SIZE_MISMATCH", Severity::Malicious, "\"" + Quote(en.name) + "\" has bytes after its compressed data");
            return false;
        }
    }
    if (out.size() != en.usize) {
        r.Add("ZIP_SIZE_MISMATCH", Severity::Malicious, "\"" + Quote(en.name) + "\" is not the size it declares");
        return false;
    }
    if (Crc32(out.data(), out.size()) != en.crc) {
        r.Add("ZIP_CRC", Severity::Format, "\"" + Quote(en.name) + "\" fails its CRC check");
        return false;
    }
    return true;
}

Bytes WriteStoredZip(const std::vector<std::pair<std::string, Bytes>>& files) {
    Bytes z, cd;
    const uint16_t kTime = 0, kDate = 0x0021;   // 1980-01-01 00:00
    for (const auto& f : files) {
        uint32_t crc = Crc32(f.second.data(), f.second.size());
        uint32_t size = static_cast<uint32_t>(f.second.size());
        uint32_t offset = static_cast<uint32_t>(z.size());
        PutU32(z, kLocalSig);
        PutU16(z, 20); PutU16(z, 0); PutU16(z, 0); PutU16(z, kTime); PutU16(z, kDate);
        PutU32(z, crc); PutU32(z, size); PutU32(z, size);
        PutU16(z, static_cast<uint16_t>(f.first.size())); PutU16(z, 0);
        z.insert(z.end(), f.first.begin(), f.first.end());
        z.insert(z.end(), f.second.begin(), f.second.end());

        PutU32(cd, kCentralSig);
        PutU16(cd, 20); PutU16(cd, 20); PutU16(cd, 0); PutU16(cd, 0); PutU16(cd, kTime); PutU16(cd, kDate);
        PutU32(cd, crc); PutU32(cd, size); PutU32(cd, size);
        PutU16(cd, static_cast<uint16_t>(f.first.size())); PutU16(cd, 0); PutU16(cd, 0); PutU16(cd, 0); PutU16(cd, 0);
        PutU32(cd, 0); PutU32(cd, offset);
        cd.insert(cd.end(), f.first.begin(), f.first.end());
    }
    uint32_t cdOffset = static_cast<uint32_t>(z.size());
    z.insert(z.end(), cd.begin(), cd.end());
    PutU32(z, kEndSig);
    PutU16(z, 0); PutU16(z, 0);
    PutU16(z, static_cast<uint16_t>(files.size())); PutU16(z, static_cast<uint16_t>(files.size()));
    PutU32(z, static_cast<uint32_t>(cd.size())); PutU32(z, cdOffset);
    PutU16(z, 0);
    return z;
}

}  // namespace sui
