// Per-install identity stub (see identity.h).
#include "identity.h"

#include "ed25519.h"
#include "json.h"
#include "sha512.h"

#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <initializer_list>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <wincrypt.h>
#pragma comment(lib, "crypt32.lib")
#endif

namespace fs = std::filesystem;

namespace sui {
namespace {

[[maybe_unused]] const char* kEntropy = "sUIteDesigner install identity v1";

std::string DeriveInstallId(const Bytes& pub) {
    Sha512 h;
    const char* tag = "suite-install-id-v1";
    h.Update(reinterpret_cast<const uint8_t*>(tag), std::strlen(tag));
    h.Update(pub.data(), pub.size());
    uint8_t d[64];
    h.Final(d);
    return Hex(d, 16);
}

// Wraps / unwraps the seed. Windows: DPAPI for the current user. Elsewhere: unchanged (the file is 0600).
bool Protect(const Bytes& in, Bytes& out, std::string& scheme) {
#ifdef _WIN32
    DATA_BLOB plain{static_cast<DWORD>(in.size()), const_cast<BYTE*>(in.data())};
    DATA_BLOB entropy{static_cast<DWORD>(std::strlen(kEntropy)), reinterpret_cast<BYTE*>(const_cast<char*>(kEntropy))};
    DATA_BLOB blob{};
    if (!CryptProtectData(&plain, L"sUIte Designer install identity", &entropy, nullptr, nullptr,
                          CRYPTPROTECT_UI_FORBIDDEN, &blob)) {
        return false;
    }
    out.assign(blob.pbData, blob.pbData + blob.cbData);
    LocalFree(blob.pbData);
    scheme = "dpapi";
    return true;
#else
    out = in;
    scheme = "none";
    return true;
#endif
}

bool Unprotect(const Bytes& in, const std::string& scheme, Bytes& out) {
    if (scheme == "none") {
        out = in;
        return true;
    }
#ifdef _WIN32
    if (scheme != "dpapi") return false;
    DATA_BLOB blob{static_cast<DWORD>(in.size()), const_cast<BYTE*>(in.data())};
    DATA_BLOB entropy{static_cast<DWORD>(std::strlen(kEntropy)), reinterpret_cast<BYTE*>(const_cast<char*>(kEntropy))};
    DATA_BLOB plain{};
    if (!CryptUnprotectData(&blob, nullptr, &entropy, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &plain)) return false;
    out.assign(plain.pbData, plain.pbData + plain.cbData);
    SecureZeroMemory(plain.pbData, plain.cbData);
    LocalFree(plain.pbData);
    return true;
#else
    return false;
#endif
}

}  // namespace

std::string DefaultIdentityDir() {
#ifdef _WIN32
    wchar_t buf[32768];
    DWORD n = GetEnvironmentVariableW(L"APPDATA", buf, 32768);
    if (n == 0 || n >= 32768) return "";
    return (fs::path(buf) / L"sUIteDesigner" / L"identity").u8string();
#else
    const char* xdg = std::getenv("XDG_CONFIG_HOME");
    const char* home = std::getenv("HOME");
    std::string base = (xdg && *xdg) ? xdg : (home ? std::string(home) + "/.config" : std::string());
    return base.empty() ? "" : base + "/sUIteDesigner/identity";
#endif
}

bool LoadOrCreateIdentity(const std::string& dirIn, InstallIdentity& id, std::string& error) {
    std::string dir = dirIn.empty() ? DefaultIdentityDir() : dirIn;
    if (dir.empty()) {
        error = "no profile folder for the identity";
        return false;
    }
    id = InstallIdentity();
    id.file = dir + "/identity.json";
    std::error_code ec;
    if (fs::exists(fs::u8path(id.file), ec)) {
        Bytes raw;
        if (!ReadFileLimited(id.file, 1 << 16, raw, error)) return false;
        Json j;
        if (!ParseJson(std::string(raw.begin(), raw.end()), j, error)) return false;
        Bytes wrapped;
        if (j.Str("format") != "suite-install-identity-1" || !FromHex(j.Str("secret"), wrapped) ||
            !Unprotect(wrapped, j.Str("protection"), id.seed) || id.seed.size() != 32) {
            error = "the identity file can't be read (made for another Windows user, or damaged)";
            return false;
        }
        id.publicKey.assign(32, 0);
        Ed25519PublicKey(id.seed.data(), id.publicKey.data());
        if (Hex(id.publicKey) != j.Str("public_key")) {
            error = "the identity file's public key does not match its secret";
            return false;
        }
        id.installId = DeriveInstallId(id.publicKey);
        id.created = j.Str("created");
        return true;
    }
    fs::create_directories(fs::u8path(dir), ec);
    id.seed.assign(32, 0);
    if (!SecureRandom(id.seed.data(), 32)) {
        error = "the system random source failed";
        return false;
    }
    id.publicKey.assign(32, 0);
    Ed25519PublicKey(id.seed.data(), id.publicKey.data());
    id.installId = DeriveInstallId(id.publicKey);
    id.created = UtcNow();
    Bytes wrapped;
    std::string scheme;
    if (!Protect(id.seed, wrapped, scheme)) {
        error = "could not protect the identity key";
        return false;
    }
    std::string text = "{\n \"format\": \"suite-install-identity-1\",\n \"install_id\": \"" + id.installId +
                       "\",\n \"public_key\": \"" + Hex(id.publicKey) + "\",\n \"created\": \"" + id.created +
                       "\",\n \"protection\": \"" + scheme + "\",\n \"secret\": \"" + Hex(wrapped) + "\"\n}\n";
    if (!WriteFileAtomic(id.file, Bytes(text.begin(), text.end()), error)) return false;
#ifndef _WIN32
    fs::permissions(fs::u8path(id.file), fs::perms::owner_read | fs::perms::owner_write, fs::perm_options::replace, ec);
#endif
    return true;
}

std::string UploadRequestText(const std::string& installId, const UploadRequest& r) {
    return "suite-upload-request-v1\n" + installId + "\n" + r.account + "\n" + r.fileSha512 + "\n" +
           std::to_string(r.fileBytes) + "\n" + r.designerVersion + "\n" + r.nonce + "\n" + r.timestamp + "\n";
}

bool SignUploadRequest(const InstallIdentity& id, UploadRequest& req, std::string& json, std::string& error) {
    if (id.seed.size() != 32 || id.publicKey.size() != 32) {
        error = "no identity loaded";
        return false;
    }
    for (const std::string* f : {&req.account, &req.fileSha512, &req.designerVersion}) {
        if (f->find('\n') != std::string::npos || f->size() > 256 || !ValidUtf8(*f)) {
            error = "request fields must be single lines";
            return false;
        }
    }
    uint8_t nonce[16];
    if (!SecureRandom(nonce, 16)) {
        error = "the system random source failed";
        return false;
    }
    req.nonce = Hex(nonce, 16);
    req.timestamp = UtcNow();
    std::string text = UploadRequestText(id.installId, req);
    uint8_t sig[64];
    Ed25519Sign(id.seed.data(), id.publicKey.data(), reinterpret_cast<const uint8_t*>(text.data()), text.size(), sig);
    json = "{\"scheme\":\"suite-upload-request-v1\",\"install_id\":" + JsonString(id.installId) +
           ",\"public_key\":" + JsonString(Hex(id.publicKey)) + ",\"account\":" + JsonString(req.account) +
           ",\"file_sha512\":" + JsonString(req.fileSha512) + ",\"file_bytes\":" + std::to_string(req.fileBytes) +
           ",\"designer_version\":" + JsonString(req.designerVersion) + ",\"nonce\":" + JsonString(req.nonce) +
           ",\"timestamp\":" + JsonString(req.timestamp) + ",\"signature\":" + JsonString(Hex(sig, 64)) + "}";
    return true;
}

bool VerifyUploadRequest(const std::string& json, std::string& installId, std::string& error) {
    if (json.size() > 16384) {   // a request is a few hundred bytes; don't parse anything big
        error = "request too large";
        return false;
    }
    Json j;
    if (!ParseJson(json, j, error)) return false;
    Bytes pub, sig;
    if (j.Str("scheme") != "suite-upload-request-v1" || !FromHex(j.Str("public_key"), pub) || pub.size() != 32 ||
        !FromHex(j.Str("signature"), sig) || sig.size() != 64) {
        error = "not a sUIte upload request";
        return false;
    }
    installId = DeriveInstallId(pub);
    if (installId != j.Str("install_id")) {
        error = "install id does not match the key";
        return false;
    }
    UploadRequest r;
    r.account = j.Str("account");
    r.fileSha512 = j.Str("file_sha512");
    double bytes = j.Num("file_bytes", -1);
    if (bytes < 0 || bytes > 1e12) {
        error = "bad file size";
        return false;
    }
    r.fileBytes = static_cast<uint64_t>(bytes);
    r.designerVersion = j.Str("designer_version");
    r.nonce = j.Str("nonce");
    r.timestamp = j.Str("timestamp");
    // The signed text is one field per line, so no field may hold a line break (the signer refuses them too).
    for (const std::string* f : {&r.account, &r.fileSha512, &r.designerVersion, &r.nonce, &r.timestamp}) {
        if (f->empty() || f->find_first_of("\r\n") != std::string::npos || f->size() > 256) {
            error = "bad request field";
            return false;
        }
    }
    Bytes nonce;
    if (!FromHex(r.nonce, nonce) || nonce.size() != 16 || r.fileSha512.size() != 128) {
        error = "bad nonce or hash";
        return false;
    }
    std::string text = UploadRequestText(installId, r);
    if (!Ed25519Verify(pub.data(), reinterpret_cast<const uint8_t*>(text.data()), text.size(), sig.data())) {
        error = "bad signature";
        return false;
    }
    return true;
}

}  // namespace sui
