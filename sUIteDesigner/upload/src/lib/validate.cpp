// Upload validation pipeline (see validate.h).
#include "validate.h"

#include "assets.h"
#include "sha512.h"
#include "suidoc.h"
#include "zip.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <map>

namespace sui {
namespace {

bool Starts(const Bytes& b, const char* magic, size_t n) {
    return b.size() >= n && std::memcmp(b.data(), magic, n) == 0;
}

bool ValidateSuiDocBytes(const Bytes& in, const Policy& policy, Bytes& canonical, Report& r) {
    SdDoc doc;
    if (!ReadSuiDoc(in, policy, doc, r)) return false;
    CheckSuiDoc(doc, policy, r);
    if (!r.Ok()) return false;
    canonical = WriteSuiDoc(doc);
    return true;
}

bool ValidateZip(const Bytes& in, const Policy& policy, uint64_t depth, Bytes& canonical, Report& r);

// Checks one pack entry by its rule's type. canonical gets the re-written bytes.
bool ValidateEntry(const std::string& type, const Bytes& data, const Policy& policy, uint64_t depth, Bytes& canonical,
                   Report& r) {
    Severity sev;
    std::string real = IdentifyType(data, sev);
    bool textual = type == "info";
    if (!textual && real != type) {
        r.Add("ZIP_ENTRY_TYPE_MISMATCH", Severity::Malicious, "the entry is really " + real + ", not " + type);
        return false;
    }
    if (textual && (real == "suidoc" || real == "zip" || real == "png" || sev == Severity::Malicious)) {
        r.Add("ZIP_ENTRY_TYPE_MISMATCH", Severity::Malicious, "the text entry is really " + real);
        return false;
    }
    if (type == "suidoc") return ValidateSuiDocBytes(data, policy, canonical, r);
    if (type == "png") return CheckPng(data, policy.png, canonical, r);
    if (type == "info") return CheckInfo(data, policy, canonical, r);
    if (type == "zip") return ValidateZip(data, policy, depth + 1, canonical, r);
    r.Add("ZIP_ENTRY_NOT_ALLOWED", Severity::Policy, "entry type " + Quote(type) + " is not handled");
    return false;
}

bool ValidateZip(const Bytes& in, const Policy& policy, uint64_t depth, Bytes& canonical, Report& r) {
    const PackPolicy& pp = policy.pack;
    if (depth > pp.maxDepth) {
        r.Add("ZIP_NESTED_ARCHIVE", Severity::Policy, "archive nested deeper than " + std::to_string(pp.maxDepth));
        return false;
    }
    std::vector<ZipEntry> entries;
    if (!ReadZipDirectory(in, pp, entries, r)) return false;

    std::vector<std::pair<std::string, Bytes>> out;
    std::map<size_t, uint64_t> ruleCount;
    std::string savedContext = r.context;
    for (const ZipEntry& en : entries) {
        r.context = savedContext.empty() ? en.name : savedContext + "/" + en.name;
        Bytes data;
        if (!ExtractZipEntry(in, en, data, r)) {
            r.context = savedContext;
            return false;
        }
        // Archives inside the pack are caught by their content, whatever they are called.
        Severity sev;
        std::string real = IdentifyType(data, sev);
        if (real == "zip" && depth + 1 > pp.maxDepth) {
            r.Add("ZIP_NESTED_ARCHIVE", Severity::Policy, "an archive inside the pack");
            r.context = savedContext;
            return false;
        }
        size_t rule = pp.entries.size();
        for (size_t i = 0; i < pp.entries.size() && rule == pp.entries.size(); ++i) {
            if (pp.entries[i].name == en.name) rule = i;
        }
        for (size_t i = 0; i < pp.entries.size() && rule == pp.entries.size(); ++i) {
            const std::string& suf = pp.entries[i].suffix;
            if (!suf.empty() && en.name.size() > suf.size() &&
                en.name.compare(en.name.size() - suf.size(), suf.size(), suf) == 0) {
                rule = i;
            }
        }
        if (rule == pp.entries.size()) {
            r.Add("ZIP_ENTRY_NOT_ALLOWED", sev == Severity::Malicious ? Severity::Malicious : Severity::Policy,
                  "files like \"" + Quote(en.name) + "\" (" + real + ") are not allowed in a pack");
            r.context = savedContext;
            return false;
        }
        if (++ruleCount[rule] > pp.entries[rule].max) {
            r.Add("ZIP_TOO_MANY_ENTRIES", Severity::Policy, "too many entries like \"" + Quote(en.name) + "\"");
            r.context = savedContext;
            return false;
        }
        Bytes canon;
        if (!ValidateEntry(pp.entries[rule].type, data, policy, depth, canon, r)) {
            r.context = savedContext;
            return false;
        }
        out.emplace_back(en.name, std::move(canon));
    }
    r.context = savedContext;
    for (const std::string& req : pp.required) {
        bool found = false;
        for (const auto& f : out) found = found || f.first == req;
        if (!found) {
            r.Add("PACK_MISSING_DESIGN", Severity::Format, "the pack has no " + req);
            return false;
        }
    }
    std::sort(out.begin(), out.end(), [](const auto& a, const auto& b) { return a.first < b.first; });
    canonical = WriteStoredZip(out);
    return true;
}

}  // namespace

std::string IdentifyType(const Bytes& b, Severity& sev) {
    sev = Severity::Policy;
    if (b.empty()) { sev = Severity::Format; return "empty"; }
    if (Starts(b, "SUITEDOC", 8)) return "suidoc";
    if (Starts(b, "PK\x03\x04", 4) || Starts(b, "PK\x05\x06", 4)) return "zip";
    if (Starts(b, "\x89PNG\r\n\x1a\n", 8)) return "png";
    struct Magic { const char* bytes; size_t n; const char* name; bool executable; };
    static const Magic kMagic[] = {
        {"MZ", 2, "windows-executable", true},   {"\x7f" "ELF", 4, "elf-executable", true},
        {"\xCA\xFE\xBA\xBE", 4, "macho-executable", true}, {"\xCF\xFA\xED\xFE", 4, "macho-executable", true},
        {"\xCE\xFA\xED\xFE", 4, "macho-executable", true}, {"#!", 2, "script", true},
        {"\x1bLua", 4, "lua-bytecode", true},    {"\x1bLJ", 3, "luajit-bytecode", true},
        {"<?xml", 5, "xml", false},              {"<svg", 4, "svg", false},
        {"%PDF", 4, "pdf", false},               {"Rar!", 4, "rar", false},
        {"7z\xBC\xAF\x27\x1C", 6, "7z", false},  {"\x1f\x8b", 2, "gzip", false},
        {"OTTO", 4, "font", false},              {"\x00\x01\x00\x00", 4, "font", false},
        {"wOFF", 4, "font", false},              {"wOF2", 4, "font", false},
        {"GIF8", 4, "gif", false},               {"\xFF\xD8\xFF", 3, "jpeg", false},
        {"BM", 2, "bmp", false},                 {"PK\x07\x08", 4, "zip-spanned", false},
    };
    for (const Magic& m : kMagic) {
        if (Starts(b, m.bytes, m.n)) {
            if (m.executable) sev = Severity::Malicious;
            return m.name;
        }
    }
    sev = Severity::Format;
    return "unknown";
}

ValidationResult ValidateUpload(const Bytes& input, const Policy& policy) {
    ValidationResult v;
    v.inputSha512 = Sha512Hex(input);
    Severity sev;
    v.detectedType = IdentifyType(input, sev);
    if (input.size() > policy.limits.maxUploadBytes) {
        v.report.Add("INPUT_TOO_LARGE", Severity::Policy, std::to_string(input.size()) + " bytes (most " +
                                                              std::to_string(policy.limits.maxUploadBytes) + ")");
        return v;
    }
    Bytes canonical;
    bool ok = false;
    if (v.detectedType == "empty") {
        v.report.Add("INPUT_EMPTY", Severity::Format, "the upload is empty");
    } else if (v.detectedType == "suidoc") {
        ok = ValidateSuiDocBytes(input, policy, canonical, v.report);
    } else if (v.detectedType == "zip") {
        ok = ValidateZip(input, policy, 1, canonical, v.report);
    } else if (v.detectedType == "unknown") {
        v.report.Add("TYPE_UNKNOWN", Severity::Format, "not a sUIte document or pack");
    } else if (sev == Severity::Malicious) {
        v.report.Add("TYPE_FORBIDDEN", Severity::Malicious, "the upload is a " + v.detectedType);
    } else {
        v.report.Add("TYPE_UNSUPPORTED", Severity::Policy, v.detectedType + " files can't be uploaded on their own");
    }
    if (ok && v.report.Ok()) {
        v.canonical = std::move(canonical);
        v.canonicalSha512 = Sha512Hex(v.canonical);
    }
    return v;
}

std::string AuditLine(const ValidationResult& v, const Policy& policy, const std::string& inputName,
                      const std::string& uploader, double elapsedMs, const std::string& prevLineSha512) {
    std::string s = "{";
    s += "\"ts\":" + JsonString(UtcNow());
    s += ",\"tool\":\"suivalidate\",\"tool_version\":" + JsonString(kToolVersion);
    s += ",\"policy_version\":" + JsonString(policy.version);
    s += ",\"policy_sha512\":" + JsonString(policy.sha512);
    s += ",\"input\":" + JsonString(Quote(inputName, 120));
    if (!uploader.empty()) s += ",\"uploader\":" + JsonString(Quote(uploader, 120));
    s += ",\"input_sha512\":" + JsonString(v.inputSha512);
    s += ",\"detected_type\":" + JsonString(v.detectedType);
    s += ",\"decision\":" + std::string(v.Accepted() ? "\"accept\"" : "\"reject\"");
    if (!v.Accepted()) s += ",\"severity\":" + JsonString(SeverityName(v.report.Worst()));
    s += ",\"reasons\":[";
    bool first = true;
    for (const Finding& f : v.report.Findings()) {
        if (!first) s += ",";
        first = false;
        s += "{\"code\":" + JsonString(f.code) + ",\"severity\":" + JsonString(SeverityName(f.severity)) +
             ",\"detail\":" + JsonString(f.detail);
        if (!f.where.empty()) s += ",\"where\":" + JsonString(f.where);
        s += "}";
    }
    s += "]";
    if (v.Accepted()) {
        s += ",\"canonical_sha512\":" + JsonString(v.canonicalSha512);
        s += ",\"canonical_bytes\":" + std::to_string(v.canonical.size());
    }
    char ms[32];
    std::snprintf(ms, sizeof ms, "%.1f", elapsedMs);
    s += ",\"elapsed_ms\":" + std::string(ms);
    s += ",\"prev_sha512\":" + JsonString(prevLineSha512);
    s += "}";
    return s;
}

}  // namespace sui
