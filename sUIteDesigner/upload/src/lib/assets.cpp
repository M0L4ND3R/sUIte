// thumbnail.png and info.txt checks (see assets.h).
#include "assets.h"

#include "inflate.h"

#include <algorithm>
#include <map>
#include <set>

namespace sui {

static const uint64_t kMaxDecodedPngBytes = 17u * 1024u * 1024u;

namespace {

uint32_t BE32(const uint8_t* p) {
    return (static_cast<uint32_t>(p[0]) << 24) | (static_cast<uint32_t>(p[1]) << 16) | (static_cast<uint32_t>(p[2]) << 8) | p[3];
}

void PutChunk(Bytes& out, const char* type, const uint8_t* data, size_t n) {
    PutU32BE(out, static_cast<uint32_t>(n));
    size_t start = out.size();
    out.insert(out.end(), type, type + 4);
    if (n) out.insert(out.end(), data, data + n);
    PutU32BE(out, Crc32(out.data() + start, n + 4));
}

const uint8_t kPngSig[8] = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};

}  // namespace

bool CheckPng(const Bytes& b, const PngPolicy& p, Bytes& canonical, Report& r) {
    canonical.clear();
    if (b.size() < 8 + 25 + 12 || !std::equal(kPngSig, kPngSig + 8, b.begin())) {
        r.Add("PNG_STRUCTURE", Severity::Format, "not a PNG file");
        return false;
    }
    size_t o = 8;
    uint64_t chunks = 0;
    bool seenIHDR = false, seenIEND = false, idatDone = false, inIdat = false;
    uint32_t width = 0, height = 0;
    uint8_t depth = 0, color = 0;
    Bytes ihdr, plte, trns, idat;
    while (o < b.size()) {
        if (seenIEND) {
            r.Add("PNG_TRAILING_DATA", Severity::Malicious, "data after the end of the image");
            return false;
        }
        if (++chunks > p.maxChunks) {
            r.Add("PNG_LIMIT", Severity::Policy, "too many chunks");
            return false;
        }
        if (b.size() - o < 12) {
            r.Add("PNG_STRUCTURE", Severity::Format, "truncated chunk");
            return false;
        }
        uint32_t len = BE32(&b[o]);
        if (len > 0x7FFFFFFFu || len > b.size() - o - 12) {
            r.Add("PNG_STRUCTURE", Severity::Format, "chunk runs past the end of the file");
            return false;
        }
        std::string type(reinterpret_cast<const char*>(&b[o + 4]), 4);
        for (char c : type) {
            if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))) {
                r.Add("PNG_STRUCTURE", Severity::Format, "bad chunk type");
                return false;
            }
        }
        const uint8_t* data = &b[o + 8];
        if (Crc32(&b[o + 4], len + 4) != BE32(&b[o + 8 + len])) {
            r.Add("PNG_CRC", Severity::Format, "chunk " + type + " fails its CRC check");
            return false;
        }
        o += 12 + static_cast<size_t>(len);
        if (!seenIHDR && type != "IHDR") {
            r.Add("PNG_STRUCTURE", Severity::Format, "the first chunk is not IHDR");
            return false;
        }
        if (inIdat && type != "IDAT") {
            inIdat = false;
            idatDone = true;
        }
        if (type == "IHDR") {
            if (seenIHDR || len != 13) {
                r.Add("PNG_STRUCTURE", Severity::Format, "bad or repeated IHDR");
                return false;
            }
            seenIHDR = true;
            ihdr.assign(data, data + 13);
            width = BE32(data);
            height = BE32(data + 4);
            depth = data[8];
            color = data[9];
            if (width == 0 || height == 0 || width > p.maxWidth || height > p.maxHeight) {
                r.Add("PNG_LIMIT", Severity::Policy, "image is " + std::to_string(width) + " x " + std::to_string(height) +
                                                         " (most " + std::to_string(p.maxWidth) + " x " +
                                                         std::to_string(p.maxHeight) + ")");
                return false;
            }
            bool ok = (color == 0 && (depth == 1 || depth == 2 || depth == 4 || depth == 8 || depth == 16)) ||
                      (color == 2 && (depth == 8 || depth == 16)) ||
                      (color == 3 && (depth == 1 || depth == 2 || depth == 4 || depth == 8)) ||
                      (color == 4 && (depth == 8 || depth == 16)) || (color == 6 && (depth == 8 || depth == 16));
            if (!ok || data[10] != 0 || data[11] != 0 || data[12] != 0) {
                r.Add("PNG_UNSUPPORTED", Severity::Policy, "unsupported PNG kind (interlaced or invalid header)");
                return false;
            }
        } else if (type == "PLTE") {
            if (!plte.empty() || !idat.empty() || len % 3 != 0 || len == 0 || len > 768) {
                r.Add("PNG_STRUCTURE", Severity::Format, "bad palette");
                return false;
            }
            plte.assign(data, data + len);
        } else if (type == "IDAT") {
            if (idatDone) {
                r.Add("PNG_STRUCTURE", Severity::Format, "image data is split by other chunks");
                return false;
            }
            inIdat = true;
            idat.insert(idat.end(), data, data + len);
        } else if (type == "IEND") {
            if (len != 0) {
                r.Add("PNG_STRUCTURE", Severity::Format, "bad IEND");
                return false;
            }
            seenIEND = true;
        } else if (type[0] >= 'A' && type[0] <= 'Z') {
            r.Add("PNG_UNSUPPORTED", Severity::Policy, "unknown critical chunk " + Quote(type));
            return false;
        } else if (type == "tRNS" && p.keepChunks.count("tRNS")) {
            if (!idat.empty() || len > 256) {
                r.Add("PNG_STRUCTURE", Severity::Format, "bad tRNS");
                return false;
            }
            trns.assign(data, data + len);
        }
        // Any other ancillary chunk (text, time, colour profile, private data) is dropped.
    }
    if (!seenIEND || idat.empty()) {
        r.Add("PNG_STRUCTURE", Severity::Format, "no image data or no end chunk");
        return false;
    }
    if (color == 3 && plte.empty()) {
        r.Add("PNG_STRUCTURE", Severity::Format, "palette image without a palette");
        return false;
    }
    static const int channels[7] = {1, 0, 3, 1, 2, 0, 4};
    uint64_t rowBits = static_cast<uint64_t>(width) * channels[color] * depth;
    uint64_t rowBytes = (rowBits + 7) / 8;
    uint64_t expected = static_cast<uint64_t>(height) * (rowBytes + 1);
    if (expected > kMaxDecodedPngBytes) {   // 2048 x 2048 RGBA at 8 bits is about 16.8 MB; 16-bit is refused
        r.Add("PNG_LIMIT", Severity::Policy, "the image would decode to " + std::to_string(expected) + " bytes");
        return false;
    }
    Bytes raw;
    InflateStatus st = ZlibInflate(idat.data(), idat.size(), static_cast<size_t>(expected), raw);
    if (st == InflateStatus::TooLarge) {
        r.Add("PNG_TRAILING_DATA", Severity::Malicious, "image data unpacks to more than the image needs");
        return false;
    }
    if (st != InflateStatus::Ok || raw.size() != expected) {
        r.Add("PNG_DATA", Severity::Format, "image data is damaged");
        return false;
    }
    for (uint64_t row = 0; row < height; ++row) {
        if (raw[static_cast<size_t>(row * (rowBytes + 1))] > 4) {
            r.Add("PNG_DATA", Severity::Format, "bad filter type in the image data");
            return false;
        }
    }
    canonical.assign(kPngSig, kPngSig + 8);
    PutChunk(canonical, "IHDR", ihdr.data(), ihdr.size());
    if (!plte.empty()) PutChunk(canonical, "PLTE", plte.data(), plte.size());
    if (!trns.empty()) PutChunk(canonical, "tRNS", trns.data(), trns.size());
    PutChunk(canonical, "IDAT", idat.data(), idat.size());
    PutChunk(canonical, "IEND", nullptr, 0);
    return true;
}

bool CheckInfo(const Bytes& b, const Policy& policy, Bytes& canonical, Report& r) {
    canonical.clear();
    const InfoPolicy& p = policy.info;
    if (b.size() > p.maxBytes) {
        r.Add("INFO_TOO_LARGE", Severity::Policy, "info.txt is " + std::to_string(b.size()) + " bytes");
        return false;
    }
    std::string s(b.begin(), b.end());
    if (s.size() >= 3 && s.compare(0, 3, "\xEF\xBB\xBF") == 0) s.erase(0, 3);
    if (!ValidUtf8(s)) {
        r.Add("INFO_ENCODING", Severity::Format, "info.txt is not UTF-8");
        return false;
    }
    std::map<std::string, std::string> values;
    size_t start = 0;
    int lineNo = 0;
    while (start <= s.size()) {
        size_t e = s.find('\n', start);
        std::string line = s.substr(start, e == std::string::npos ? std::string::npos : e - start);
        start = e == std::string::npos ? s.size() + 1 : e + 1;
        ++lineNo;
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line.empty()) continue;
        std::string where = "info.txt line " + std::to_string(lineNo);
        size_t eq = line.find('=');
        std::string key = eq == std::string::npos ? line : line.substr(0, eq);
        bool known = false;
        for (const std::string& k : p.keys) known = known || k == key;
        if (eq == std::string::npos || !known) {
            r.Add("INFO_KEY", Severity::Policy, "unknown line \"" + Quote(key) + "\"", where);
            return false;
        }
        if (values.count(key)) {
            r.Add("INFO_KEY", Severity::Policy, "\"" + key + "\" appears twice", where);
            return false;
        }
        std::string value = line.substr(eq + 1);
        if (!CheckTextRules(value, p.maxValueChars, policy, r, where)) return false;
        values[key] = value;
    }
    std::string out;
    for (const std::string& k : p.keys) {
        auto f = values.find(k);
        if (f != values.end()) out += k + "=" + f->second + "\n";
    }
    canonical.assign(out.begin(), out.end());
    return true;
}

}  // namespace sui
