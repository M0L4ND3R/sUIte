// suisign: release signing and verification, plus self-tests and the install-identity stub.
//
//   suisign selftest                          RFC 8032 Ed25519 and FIPS 180 SHA-512 test vectors
//   suisign keygen <key file> <public file>   new release signing key (refuses to overwrite)
//   suisign manifest <release dir> [--policy-version <v>]   writes <dir>/manifest.json (SHA-512 per file)
//   suisign sign <release dir> --key <key file>             writes <dir>/manifest.sig
//   suisign verify <release dir> --pub <public file>        exit 0 only if signature, hashes and file set match
//   suisign identity [--dir <folder>]          creates or loads this install's identity, prints id and key
//   suisign request <file> --account <name> [--dir <folder>]   prints a signed upload request for <file>
//
// The release key belongs offline / in the CI secret store, never in the designer. The designer ships only
// the public key.
#include "lib/cli.h"
#include "lib/common.h"
#include "lib/ed25519.h"
#include "lib/identity.h"
#include "lib/manifest.h"
#include "lib/selftest.h"
#include "lib/sha512.h"

#include <cstdio>
#include <cstring>
#include <exception>
#include <filesystem>

using namespace sui;

namespace {

int Usage() {
    std::fprintf(stderr,
                 "usage:\n  suisign selftest\n  suisign keygen <key file> <public file>\n"
                 "  suisign manifest <dir> [--policy-version <v>]\n  suisign sign <dir> --key <key file>\n"
                 "  suisign verify <dir> --pub <public file>\n  suisign identity [--dir <folder>]\n"
                 "  suisign request <file> --account <name> [--dir <folder>]\n");
    return 2;
}

std::string Opt(const std::vector<std::string>& a, const char* name) {
    for (size_t i = 2; i + 1 < a.size(); ++i) {
        if (a[i] == name) return a[i + 1];
    }
    return "";
}

bool ReadText(const std::string& path, std::string& out, std::string& err) {
    Bytes b;
    if (!ReadFileLimited(path, 1 << 20, b, err)) return false;
    out.assign(b.begin(), b.end());
    return true;
}

}  // namespace

SUI_MAIN {
    if (args.size() < 2) return Usage();
    const std::string cmd = args[1];
    std::string err;
    try {
        if (cmd == "selftest") {
            int fails = RunCryptoSelfTest(true);
            std::printf("%s (%d failures)\n", fails ? "SELFTEST FAILED" : "selftest passed", fails);
            return fails ? 1 : 0;
        }
        if (cmd == "keygen" && args.size() == 4) {
            std::error_code ec;
            if (std::filesystem::exists(std::filesystem::u8path(args[2]), ec) ||
                std::filesystem::exists(std::filesystem::u8path(args[3]), ec)) {
                std::fprintf(stderr, "suisign: refusing to overwrite an existing key file\n");
                return 2;
            }
            SigningKey key;
            if (!GenerateSigningKey(key, err)) { std::fprintf(stderr, "suisign: %s\n", err.c_str()); return 2; }
            std::string secret = SigningKeyJson(key), pub = Hex(key.publicKey) + "\n";
            if (!WriteFileAtomic(args[2], Bytes(secret.begin(), secret.end()), err) ||
                !WriteFileAtomic(args[3], Bytes(pub.begin(), pub.end()), err)) {
                std::fprintf(stderr, "suisign: %s\n", err.c_str());
                return 2;
            }
            std::printf("key id %s\n", KeyId(key.publicKey).c_str());
            return 0;
        }
        if (cmd == "manifest" && args.size() >= 3) {
            std::string json;
            if (!BuildManifest(args[2], Opt(args, "--policy-version"), json, err) ||
                !WriteFileAtomic(args[2] + "/manifest.json", Bytes(json.begin(), json.end()), err)) {
                std::fprintf(stderr, "suisign: %s\n", err.c_str());
                return 2;
            }
            std::printf("wrote %s/manifest.json\n", args[2].c_str());
            return 0;
        }
        if (cmd == "sign" && args.size() >= 3 && !Opt(args, "--key").empty()) {
            std::string keyText, manifest;
            SigningKey key;
            if (!ReadText(Opt(args, "--key"), keyText, err) || !ParseSigningKey(keyText, key, err) ||
                !ReadText(args[2] + "/manifest.json", manifest, err)) {
                std::fprintf(stderr, "suisign: %s\n", err.c_str());
                return 2;
            }
            std::string sig = SignManifest(manifest, key);
            if (!WriteFileAtomic(args[2] + "/manifest.sig", Bytes(sig.begin(), sig.end()), err)) {
                std::fprintf(stderr, "suisign: %s\n", err.c_str());
                return 2;
            }
            std::printf("signed with key id %s\n", KeyId(key.publicKey).c_str());
            return 0;
        }
        if (cmd == "verify" && args.size() >= 3 && !Opt(args, "--pub").empty()) {
            std::string pubText;
            Bytes pub;
            if (!ReadText(Opt(args, "--pub"), pubText, err) || !ParsePublicKey(pubText, pub, err)) {
                std::fprintf(stderr, "suisign: %s\n", err.c_str());
                return 2;
            }
            Report r;
            bool ok = VerifyRelease(args[2], pub, r);
            for (const Finding& f : r.Findings()) std::printf("%s: %s\n", f.code.c_str(), f.detail.c_str());
            std::printf("%s\n", ok ? "release verified" : "RELEASE REJECTED");
            return ok ? 0 : 1;
        }
        if (cmd == "identity") {
            InstallIdentity id;
            if (!LoadOrCreateIdentity(Opt(args, "--dir"), id, err)) {
                std::fprintf(stderr, "suisign: %s\n", err.c_str());
                return 2;
            }
            std::printf("{\"install_id\":\"%s\",\"public_key\":\"%s\",\"created\":\"%s\"}\n", id.installId.c_str(),
                        Hex(id.publicKey).c_str(), id.created.c_str());
            return 0;
        }
        if (cmd == "request" && args.size() >= 3 && !Opt(args, "--account").empty()) {
            InstallIdentity id;
            Bytes data;
            if (!LoadOrCreateIdentity(Opt(args, "--dir"), id, err) || !ReadFileLimited(args[2], 64u << 20, data, err)) {
                std::fprintf(stderr, "suisign: %s\n", err.c_str());
                return 2;
            }
            UploadRequest req;
            req.account = Opt(args, "--account");
            req.fileSha512 = Sha512Hex(data);
            req.fileBytes = data.size();
            req.designerVersion = kToolVersion;
            std::string json;
            if (!SignUploadRequest(id, req, json, err)) {
                std::fprintf(stderr, "suisign: %s\n", err.c_str());
                return 2;
            }
            std::printf("%s\n", json.c_str());
            return 0;
        }
    } catch (const std::exception& e) {
        std::fprintf(stderr, "suisign: internal error: %s\n", e.what());
        return 2;
    }
    return Usage();
}
