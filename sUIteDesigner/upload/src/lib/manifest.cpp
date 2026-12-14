// Signed release manifests (see manifest.h).
#include "manifest.h"

#include "ed25519.h"
#include "json.h"
#include "sha512.h"

#include <algorithm>
#include <filesystem>
#include <set>

namespace fs = std::filesystem;

namespace sui {
namespace {

std::string Trim(std::string s) {
    while (!s.empty() && (s.back() == '\n' || s.back() == '\r' || s.back() == ' ')) s.pop_back();
    size_t b = 0;
    while (b < s.size() && s[b] == ' ') ++b;
    return s.substr(b);
}

// Relative path with '/' separators, or "" if the file is outside dir.
std::string RelPath(const fs::path& base, const fs::path& p) {
    std::string s = fs::relative(p, base).generic_u8string();
    return s;
}

bool SafeRelPath(const std::string& p) {
    if (p.empty() || p[0] == '/' || p.find('\\') != std::string::npos || p.find(':') != std::string::npos) return false;
    size_t b = 0;
    for (size_t i = 0; i <= p.size(); ++i) {
        if (i == p.size() || p[i] == '/') {
            std::string part = p.substr(b, i - b);
            if (part.empty() || part == "." || part == "..") return false;
            b = i + 1;
        }
    }
    for (unsigned char c : p) {
        if (c < 0x20) return false;
    }
    return true;
}

bool ListFiles(const std::string& dir, std::vector<std::string>& files, std::string& error) {
    std::error_code ec;
    fs::path base = fs::u8path(dir);
    if (!fs::is_directory(base, ec)) {
        error = "not a folder: " + dir;
        return false;
    }
    for (auto it = fs::recursive_directory_iterator(base, ec); !ec && it != fs::recursive_directory_iterator();
         it.increment(ec)) {
        auto st = it->symlink_status(ec);
        if (fs::is_symlink(st)) {
            error = "symbolic link in the release: " + it->path().u8string();
            return false;
        }
        if (fs::is_directory(st)) continue;
        if (!fs::is_regular_file(st)) {
            error = "not a regular file: " + it->path().u8string();
            return false;
        }
        std::string rel = RelPath(base, it->path());
        if (rel == "manifest.json" || rel == "manifest.sig") continue;
        files.push_back(rel);
    }
    if (ec) {
        error = "cannot list " + dir;
        return false;
    }
    std::sort(files.begin(), files.end());
    return true;
}

}  // namespace

bool GenerateSigningKey(SigningKey& key, std::string& error) {
    key.seed.assign(32, 0);
    key.publicKey.assign(32, 0);
    if (!SecureRandom(key.seed.data(), 32)) {
        error = "the system random source failed";
        return false;
    }
    Ed25519PublicKey(key.seed.data(), key.publicKey.data());
    return true;
}

std::string SigningKeyJson(const SigningKey& key) {
    return "{\"format\":\"suite-ed25519-secret-1\",\"seed\":\"" + Hex(key.seed) + "\",\"public\":\"" +
           Hex(key.publicKey) + "\"}\n";
}

bool ParseSigningKey(const std::string& text, SigningKey& key, std::string& error) {
    Json j;
    if (!ParseJson(text, j, error)) return false;
    if (j.Str("format") != "suite-ed25519-secret-1" || !FromHex(j.Str("seed"), key.seed) || key.seed.size() != 32 ||
        !FromHex(j.Str("public"), key.publicKey) || key.publicKey.size() != 32) {
        error = "not a sUIte signing key";
        return false;
    }
    uint8_t check[32];
    Ed25519PublicKey(key.seed.data(), check);
    if (!std::equal(check, check + 32, key.publicKey.begin())) {
        error = "the key file's public key does not match its seed";
        return false;
    }
    return true;
}

bool ParsePublicKey(const std::string& text, Bytes& publicKey, std::string& error) {
    if (!FromHex(Trim(text), publicKey) || publicKey.size() != 32) {
        error = "a public key is 64 hex digits";
        return false;
    }
    return true;
}

std::string KeyId(const Bytes& publicKey) {
    return Sha512Hex(publicKey).substr(0, 16);
}

bool BuildManifest(const std::string& dir, const std::string& policyVersion, std::string& out, std::string& error) {
    std::vector<std::string> files;
    if (!ListFiles(dir, files, error)) return false;
    out = "{\n \"format\": \"suite-manifest-1\",\n \"created\": " + JsonString(UtcNow()) +
          ",\n \"policy_version\": " + JsonString(policyVersion) + ",\n \"files\": [";
    bool first = true;
    for (const std::string& rel : files) {
        if (!SafeRelPath(rel)) {
            error = "unsafe file name in the release: " + Quote(rel);
            return false;
        }
        Bytes data;
        if (!ReadFileLimited(dir + "/" + rel, 1ull << 32, data, error)) return false;
        out += first ? "\n" : ",\n";
        first = false;
        out += "  {\"path\": " + JsonString(rel) + ", \"bytes\": " + std::to_string(data.size()) +
               ", \"sha512\": \"" + Sha512Hex(data) + "\"}";
    }
    out += "\n ]\n}\n";
    return true;
}

std::string SignManifest(const std::string& manifest, const SigningKey& key) {
    uint8_t sig[64];
    Ed25519Sign(key.seed.data(), key.publicKey.data(), reinterpret_cast<const uint8_t*>(manifest.data()),
                manifest.size(), sig);
    return "{\"format\":\"suite-manifest-sig-1\",\"alg\":\"ed25519\",\"key_id\":\"" + KeyId(key.publicKey) +
           "\",\"signature\":\"" + Hex(sig, 64) + "\"}\n";
}

bool VerifyRelease(const std::string& dir, const Bytes& publicKey, Report& r) {
    std::string err;
    Bytes manifest, sigFile;
    if (!ReadFileLimited(dir + "/manifest.json", 16u << 20, manifest, err) ||
        !ReadFileLimited(dir + "/manifest.sig", 1u << 16, sigFile, err)) {
        r.Add("RELEASE_MISSING", Severity::Format, err);
        return false;
    }
    Json sj;
    Bytes sig;
    if (!ParseJson(std::string(sigFile.begin(), sigFile.end()), sj, err) || sj.Str("alg") != "ed25519" ||
        !FromHex(sj.Str("signature"), sig) || sig.size() != 64) {
        r.Add("RELEASE_SIGNATURE", Severity::Malicious, "manifest.sig is not a sUIte signature");
        return false;
    }
    if (publicKey.size() != 32 || !Ed25519Verify(publicKey.data(), manifest.data(), manifest.size(), sig.data())) {
        r.Add("RELEASE_SIGNATURE", Severity::Malicious, "the manifest signature is not valid for this key");
        return false;
    }
    Json mj;
    if (!ParseJson(std::string(manifest.begin(), manifest.end()), mj, err) || mj.Str("format") != "suite-manifest-1") {
        r.Add("RELEASE_MANIFEST", Severity::Format, "manifest.json can't be read: " + err);
        return false;
    }
    const Json* files = mj.Get("files");
    if (!files || files->type != Json::Array) {
        r.Add("RELEASE_MANIFEST", Severity::Format, "manifest.json has no file list");
        return false;
    }
    std::set<std::string> listed;
    for (const Json& f : files->arr) {
        std::string path = f.Str("path");
        if (!SafeRelPath(path) || !listed.insert(path).second) {
            r.Add("RELEASE_MANIFEST", Severity::Malicious, "unsafe or repeated path " + Quote(path));
            return false;
        }
        Bytes data;
        double listedBytes = f.Num("bytes", -1);
        if (listedBytes < 0 || listedBytes > 4294967296.0) {
            r.Add("RELEASE_MANIFEST", Severity::Malicious, "bad size for " + Quote(path));
            return false;
        }
        uint64_t want = static_cast<uint64_t>(listedBytes);
        if (!ReadFileLimited(dir + "/" + path, want, data, err)) {
            r.Add("RELEASE_FILE", Severity::Malicious, "missing or larger than listed: " + Quote(path));
            return false;
        }
        if (data.size() != want || Sha512Hex(data) != f.Str("sha512")) {
            r.Add("RELEASE_FILE", Severity::Malicious, "changed after signing: " + Quote(path));
            return false;
        }
    }
    std::vector<std::string> present;
    if (!ListFiles(dir, present, err)) {
        r.Add("RELEASE_FILE", Severity::Malicious, err);
        return false;
    }
    for (const std::string& p : present) {
        if (!listed.count(p)) {
            r.Add("RELEASE_FILE", Severity::Malicious, "file not in the manifest: " + Quote(p));
            return false;
        }
    }
    return true;
}

}  // namespace sui
