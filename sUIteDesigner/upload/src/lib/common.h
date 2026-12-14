// sUIte upload foundation: shared types and helpers.
// Plain C++17, no dependencies. Builds with MSVC (cl /std:c++17) and with g++/clang++ on Linux.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace sui {

using Bytes = std::vector<uint8_t>;

constexpr const char* kToolVersion = "0.6.0";

// How a rejection should be treated by the account enforcement (docs/upload_security.md, "Enforcement").
//   format    : unsupported or broken input; most likely an accident (old designer, damaged download)
//   policy    : well-formed but outside the allowlist or the limits (unknown prop, too big); usually an accident
//   malicious : only a hand-made file looks like this (traversal, symlink, zip bomb, bytecode, sandbox escape
//               names, polyglot data, trailing payload). A strike for the account and the install.
enum class Severity { Format = 0, Policy = 1, Malicious = 2 };
const char* SeverityName(Severity s);

struct Finding {
    std::string code;     // machine-readable reason, e.g. "ZIP_PATH_TRAVERSAL"
    std::string detail;   // short human text; never contains raw bytes from the upload (see Quote)
    std::string where;    // e.g. "design.suiDoc: tree item 12 prop text.value"
    Severity severity = Severity::Policy;
};

class Report {
public:
    void Add(const std::string& code, Severity sev, const std::string& detail, const std::string& where = "");
    bool Ok() const { return findings_.empty(); }
    const std::vector<Finding>& Findings() const { return findings_; }
    Severity Worst() const;
    bool Has(const std::string& code) const;
    // Stops collecting after this many findings (one hostile file could otherwise produce millions).
    bool Full() const { return findings_.size() >= kMax; }
    // A prefix for "where" while a nested item (a zip entry) is checked.
    std::string context;

private:
    static constexpr size_t kMax = 64;
    std::vector<Finding> findings_;
};

// Hex of bytes, lower case.
std::string Hex(const uint8_t* p, size_t n);
inline std::string Hex(const Bytes& b) { return Hex(b.data(), b.size()); }
bool FromHex(const std::string& s, Bytes& out);

// Safe, short, printable rendering of untrusted text for reports and logs (ASCII only, max chars).
std::string Quote(const std::string& s, size_t max = 48);

// JSON string escaping (adds the quotes).
std::string JsonString(const std::string& s);

// UTF-8 helpers.
bool ValidUtf8(const std::string& s);
void AppendUtf8(std::string& out, uint32_t cp);

// Files. Paths are UTF-8.
bool ReadFileLimited(const std::string& path, uint64_t limit, Bytes& out, std::string& error, bool* tooBig = nullptr);
bool WriteFileAtomic(const std::string& path, const Bytes& data, std::string& error);
bool AppendLine(const std::string& path, const std::string& line, std::string& error);
std::string BaseName(const std::string& path);

// UTC time as 2026-12-14T05:30:00Z.
std::string UtcNow();

// Little-endian readers with bounds checks.
class ByteReader {
public:
    ByteReader(const uint8_t* p, size_t n) : p_(p), n_(n) {}
    bool U8(uint8_t& v);
    bool U16(uint16_t& v);
    bool U32(uint32_t& v);
    bool I32(int32_t& v);
    bool U64(uint64_t& v);
    bool F64(double& v);
    bool Skip(size_t k);
    bool Take(size_t k, const uint8_t*& at);
    size_t Pos() const { return o_; }
    size_t Left() const { return n_ - o_; }
    bool AtEnd() const { return o_ == n_; }

private:
    const uint8_t* p_;
    size_t n_;
    size_t o_ = 0;
};

void PutU16(Bytes& b, uint16_t v);
void PutU32(Bytes& b, uint32_t v);
void PutU64(Bytes& b, uint64_t v);
void PutF64(Bytes& b, double v);
void PutU32BE(Bytes& b, uint32_t v);

}  // namespace sui
