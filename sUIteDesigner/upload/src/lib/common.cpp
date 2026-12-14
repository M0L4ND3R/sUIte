// sUIte upload foundation: shared helpers.
#include "common.h"

#include <cstdio>
#include <cstring>
#include <ctime>
#include <filesystem>
#include <fstream>

namespace sui {

const char* SeverityName(Severity s) {
    switch (s) {
        case Severity::Format: return "format";
        case Severity::Policy: return "policy";
        case Severity::Malicious: return "malicious";
    }
    return "policy";
}

void Report::Add(const std::string& code, Severity sev, const std::string& detail, const std::string& where) {
    if (Full()) return;
    Finding f;
    f.code = code;
    f.severity = sev;
    f.detail = detail;
    f.where = context.empty() ? where : (where.empty() ? context : context + ": " + where);
    findings_.push_back(std::move(f));
}

Severity Report::Worst() const {
    Severity w = Severity::Format;
    for (const auto& f : findings_) {
        if (static_cast<int>(f.severity) > static_cast<int>(w)) w = f.severity;
    }
    return w;
}

bool Report::Has(const std::string& code) const {
    for (const auto& f : findings_) {
        if (f.code == code) return true;
    }
    return false;
}

std::string Hex(const uint8_t* p, size_t n) {
    static const char* d = "0123456789abcdef";
    std::string s;
    s.resize(n * 2);
    for (size_t i = 0; i < n; ++i) {
        s[2 * i] = d[p[i] >> 4];
        s[2 * i + 1] = d[p[i] & 15];
    }
    return s;
}

static int HexVal(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

bool FromHex(const std::string& s, Bytes& out) {
    out.clear();
    if (s.size() % 2) return false;
    out.reserve(s.size() / 2);
    for (size_t i = 0; i < s.size(); i += 2) {
        int a = HexVal(s[i]), b = HexVal(s[i + 1]);
        if (a < 0 || b < 0) return false;
        out.push_back(static_cast<uint8_t>(a * 16 + b));
    }
    return true;
}

std::string Quote(const std::string& s, size_t max) {
    std::string o;
    for (size_t i = 0; i < s.size() && o.size() < max; ++i) {
        unsigned char c = static_cast<unsigned char>(s[i]);
        if (c >= 0x20 && c < 0x7f && c != '\\' && c != '"') {
            o.push_back(static_cast<char>(c));
        } else {
            char buf[8];
            std::snprintf(buf, sizeof buf, "\\x%02x", c);
            o += buf;
        }
    }
    if (s.size() > o.size() && o.size() >= max) o += "...";
    return o;
}

std::string JsonString(const std::string& s) {
    std::string o = "\"";
    for (unsigned char c : s) {
        switch (c) {
            case '"': o += "\\\""; break;
            case '\\': o += "\\\\"; break;
            case '\n': o += "\\n"; break;
            case '\r': o += "\\r"; break;
            case '\t': o += "\\t"; break;
            default:
                if (c < 0x20 || c == 0x7f) {
                    char buf[8];
                    std::snprintf(buf, sizeof buf, "\\u%04x", c);
                    o += buf;
                } else {
                    o.push_back(static_cast<char>(c));
                }
        }
    }
    o += "\"";
    return o;
}

bool ValidUtf8(const std::string& s) {
    size_t i = 0, n = s.size();
    while (i < n) {
        unsigned char c = static_cast<unsigned char>(s[i]);
        if (c < 0x80) { ++i; continue; }
        size_t len;
        uint32_t cp;
        if ((c & 0xE0) == 0xC0) { len = 2; cp = c & 0x1F; }
        else if ((c & 0xF0) == 0xE0) { len = 3; cp = c & 0x0F; }
        else if ((c & 0xF8) == 0xF0) { len = 4; cp = c & 0x07; }
        else return false;
        if (i + len > n) return false;
        for (size_t k = 1; k < len; ++k) {
            unsigned char d = static_cast<unsigned char>(s[i + k]);
            if ((d & 0xC0) != 0x80) return false;
            cp = (cp << 6) | (d & 0x3F);
        }
        if ((len == 2 && cp < 0x80) || (len == 3 && cp < 0x800) || (len == 4 && cp < 0x10000)) return false;
        if (cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) return false;
        i += len;
    }
    return true;
}

void AppendUtf8(std::string& out, uint32_t cp) {
    if (cp < 0x80) {
        out.push_back(static_cast<char>(cp));
    } else if (cp < 0x800) {
        out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else if (cp < 0x10000) {
        out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else {
        out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    }
}

static std::filesystem::path P(const std::string& utf8) {
    return std::filesystem::u8path(utf8);
}

bool ReadFileLimited(const std::string& path, uint64_t limit, Bytes& out, std::string& error, bool* tooBig) {
    out.clear();
    if (tooBig) *tooBig = false;
    std::error_code ec;
    auto st = std::filesystem::symlink_status(P(path), ec);
    if (ec || !std::filesystem::is_regular_file(st)) {
        error = "not a regular file: " + path;
        return false;
    }
    std::ifstream f(P(path), std::ios::binary);
    if (!f) {
        error = "cannot open " + path;
        return false;
    }
    // Read at most limit + 1 bytes, so a file that grows while it is read can't get past the limit.
    const size_t chunk = 1 << 16;
    uint8_t buf[1 << 16];
    while (f) {
        f.read(reinterpret_cast<char*>(buf), chunk);
        std::streamsize got = f.gcount();
        if (got <= 0) break;
        if (out.size() + static_cast<uint64_t>(got) > limit) {
            if (tooBig) *tooBig = true;
            error = "file is larger than " + std::to_string(limit) + " bytes";
            out.clear();
            return false;
        }
        out.insert(out.end(), buf, buf + got);
    }
    return true;
}

bool WriteFileAtomic(const std::string& path, const Bytes& data, std::string& error) {
    std::string tmp = path + ".tmp";
    {
        std::ofstream f(P(tmp), std::ios::binary | std::ios::trunc);
        if (!f) {
            error = "cannot write " + tmp;
            return false;
        }
        if (!data.empty()) f.write(reinterpret_cast<const char*>(data.data()), static_cast<std::streamsize>(data.size()));
        if (!f) {
            error = "write failed: " + tmp;
            return false;
        }
    }
    std::error_code ec;
    std::filesystem::rename(P(tmp), P(path), ec);
    if (ec) {
        std::filesystem::remove(P(path), ec);
        std::filesystem::rename(P(tmp), P(path), ec);
        if (ec) {
            error = "cannot move " + tmp + " to " + path;
            return false;
        }
    }
    return true;
}

bool AppendLine(const std::string& path, const std::string& line, std::string& error) {
    std::ofstream f(P(path), std::ios::binary | std::ios::app);
    if (!f) {
        error = "cannot open log " + path;
        return false;
    }
    f << line << "\n";
    f.flush();
    if (!f) {
        error = "cannot write log " + path;
        return false;
    }
    return true;
}

std::string BaseName(const std::string& path) {
    size_t k = path.find_last_of("/\\");
    return k == std::string::npos ? path : path.substr(k + 1);
}

std::string UtcNow() {
    std::time_t t = std::time(nullptr);
    std::tm tm{};
#ifdef _WIN32
    gmtime_s(&tm, &t);
#else
    gmtime_r(&t, &tm);
#endif
    char buf[32];
    std::strftime(buf, sizeof buf, "%Y-%m-%dT%H:%M:%SZ", &tm);
    return buf;
}

bool ByteReader::Take(size_t k, const uint8_t*& at) {
    if (k > n_ - o_) return false;
    at = p_ + o_;
    o_ += k;
    return true;
}

bool ByteReader::Skip(size_t k) {
    if (k > n_ - o_) return false;
    o_ += k;
    return true;
}

bool ByteReader::U8(uint8_t& v) {
    const uint8_t* a;
    if (!Take(1, a)) return false;
    v = a[0];
    return true;
}

bool ByteReader::U16(uint16_t& v) {
    const uint8_t* a;
    if (!Take(2, a)) return false;
    v = static_cast<uint16_t>(a[0] | (a[1] << 8));
    return true;
}

bool ByteReader::U32(uint32_t& v) {
    const uint8_t* a;
    if (!Take(4, a)) return false;
    v = static_cast<uint32_t>(a[0]) | (static_cast<uint32_t>(a[1]) << 8) | (static_cast<uint32_t>(a[2]) << 16) |
        (static_cast<uint32_t>(a[3]) << 24);
    return true;
}

bool ByteReader::I32(int32_t& v) {
    uint32_t u;
    if (!U32(u)) return false;
    std::memcpy(&v, &u, 4);
    return true;
}

bool ByteReader::U64(uint64_t& v) {
    uint32_t lo, hi;
    if (!U32(lo) || !U32(hi)) return false;
    v = (static_cast<uint64_t>(hi) << 32) | lo;
    return true;
}

bool ByteReader::F64(double& v) {
    uint64_t u;
    if (!U64(u)) return false;
    std::memcpy(&v, &u, 8);
    return true;
}

void PutU16(Bytes& b, uint16_t v) {
    b.push_back(static_cast<uint8_t>(v));
    b.push_back(static_cast<uint8_t>(v >> 8));
}

void PutU32(Bytes& b, uint32_t v) {
    for (int i = 0; i < 4; ++i) b.push_back(static_cast<uint8_t>(v >> (8 * i)));
}

void PutU64(Bytes& b, uint64_t v) {
    for (int i = 0; i < 8; ++i) b.push_back(static_cast<uint8_t>(v >> (8 * i)));
}

void PutF64(Bytes& b, double v) {
    uint64_t u;
    std::memcpy(&u, &v, 8);
    PutU64(b, u);
}

void PutU32BE(Bytes& b, uint32_t v) {
    for (int i = 3; i >= 0; --i) b.push_back(static_cast<uint8_t>(v >> (8 * i)));
}

}  // namespace sui
