// sUIte upload foundation: test runner.
//
//   suitest --policy <suidoc_policy.json> --corpus <dir> --store <presets/store> --out <scratch dir> [--fuzz <n>]
//
//  1. crypto known-answer tests (SHA-512, Ed25519 RFC 8032)
//  2. corpus: every file named expect_reject__<CODE>__*.* must be rejected with reason <CODE>; every
//     expect_accept__*.* must be accepted, and its canonical output must re-validate to the same bytes.
//     A file "<case>.policy.json" next to a case is used as that case's policy.
//  3. the store UIs (<store>/<Name>/design.suiDoc) are accepted and idempotent, alone and as a pack zip
//     with their thumbnail.png and info.txt
//  4. release signing round trip (manifest, sign, verify, tamper, extra file) in <out>/release
//  5. install identity in <out>/identity (create, reload, sign and verify an upload request, tamper)
//  6. fuzzing: random mutations of the accepted inputs through the whole validator; no crash, no escaped
//     exception, and every accepted mutant must be idempotent too
// Writes <out>/audit.jsonl (one chained audit line per corpus case) and prints a summary. Exit 0 = all passed.
#include "../src/lib/cli.h"
#include "../src/lib/common.h"
#include "../src/lib/identity.h"
#include "../src/lib/manifest.h"
#include "../src/lib/policy.h"
#include "../src/lib/selftest.h"
#include "../src/lib/sha512.h"
#include "../src/lib/validate.h"
#include "../src/lib/zip.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <exception>
#include <filesystem>
#include <map>
#include <random>

namespace fs = std::filesystem;
using namespace sui;

namespace {

int g_fail = 0, g_pass = 0;

void Check(bool ok, const std::string& what) {
    if (ok) {
        ++g_pass;
    } else {
        ++g_fail;
        std::printf("FAIL %s\n", what.c_str());
    }
}

std::string Codes(const Report& r) {
    std::string s;
    for (const Finding& f : r.Findings()) s += (s.empty() ? "" : ",") + f.code;
    return s.empty() ? "-" : s;
}

bool ReadAll(const fs::path& p, Bytes& b) {
    std::string err;
    return ReadFileLimited(p.u8string(), 64ull << 20, b, err);
}

// Validates, and when accepted re-validates the canonical bytes: they must be accepted and unchanged.
bool Idempotent(const ValidationResult& v, const Policy& policy, std::string& why) {
    ValidationResult again = ValidateUpload(v.canonical, policy);
    if (!again.Accepted()) {
        why = "canonical output rejected: " + Codes(again.report);
        return false;
    }
    if (again.canonical != v.canonical) {
        why = "canonical output changes when validated again";
        return false;
    }
    return true;
}

void Corpus(const std::string& dir, const Policy& policy, const std::string& out) {
    std::vector<fs::path> files;
    std::error_code ec;
    for (const auto& e : fs::directory_iterator(fs::u8path(dir), ec)) {
        std::string name = e.path().filename().u8string();
        if (e.is_regular_file() && name.find(".policy.json") == std::string::npos &&
            (name.rfind("expect_reject__", 0) == 0 || name.rfind("expect_accept__", 0) == 0)) {
            files.push_back(e.path());
        }
    }
    std::sort(files.begin(), files.end());
    Check(!files.empty(), "corpus folder has cases: " + dir);
    std::string log = out + "/audit.jsonl";
    fs::remove(fs::u8path(log), ec);
    std::string prev;
    int rejected = 0, accepted = 0;
    for (const fs::path& f : files) {
        std::string name = f.filename().u8string();
        Policy local;
        const Policy* use = &policy;
        fs::path side = f;
        side += ".policy.json";
        if (fs::exists(side, ec)) {
            std::string err;
            if (!LoadPolicy(side.u8string(), local, err)) {
                Check(false, name + ": its policy file can't be loaded: " + err);
                continue;
            }
            use = &local;
        }
        Bytes data;
        bool tooBig = false;
        std::string err;
        ValidationResult v;
        auto t0 = std::chrono::steady_clock::now();
        if (!ReadFileLimited(f.u8string(), use->limits.maxUploadBytes, data, err, &tooBig)) {
            if (!tooBig) { Check(false, name + ": can't read"); continue; }
            v.detectedType = "unread";
            v.report.Add("INPUT_TOO_LARGE", Severity::Policy, err);
        } else {
            v = ValidateUpload(data, *use);
        }
        double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
        std::string line = AuditLine(v, *use, name, "suitest", ms, prev);
        AppendLine(log, line, err);
        prev = Sha512Hex(Bytes(line.begin(), line.end()));

        if (name.rfind("expect_accept__", 0) == 0) {
            std::string why;
            bool ok = v.Accepted() && Idempotent(v, *use, why);
            Check(ok, name + ": expected accept, got " + (v.Accepted() ? why : Codes(v.report)));
            accepted += ok;
        } else {
            size_t a = std::strlen("expect_reject__");
            size_t b = name.find("__", a);
            std::string code = name.substr(a, b == std::string::npos ? std::string::npos : b - a);
            bool ok = !v.Accepted() && v.report.Has(code);
            Check(ok, name + ": expected " + code + ", got " + (v.Accepted() ? "accept" : Codes(v.report)));
            rejected += ok;
        }
    }
    std::printf("corpus: %zu cases, %d rejected as expected, %d accepted as expected\n", files.size(), rejected, accepted);
}

std::vector<Bytes> Store(const std::string& store, const Policy& policy) {
    std::vector<Bytes> seeds;
    std::error_code ec;
    std::vector<fs::path> dirs;
    for (const auto& e : fs::directory_iterator(fs::u8path(store), ec)) {
        if (e.is_directory()) dirs.push_back(e.path());
    }
    std::sort(dirs.begin(), dirs.end());
    Check(!dirs.empty(), "store folder has UIs: " + store);
    for (const fs::path& d : dirs) {
        std::string name = d.filename().u8string();
        Bytes doc, thumb, info;
        if (!ReadAll(d / "design.suiDoc", doc)) { Check(false, name + ": no design.suiDoc"); continue; }
        auto t0 = std::chrono::steady_clock::now();
        ValidationResult v = ValidateUpload(doc, policy);
        double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
        std::string why;
        bool ok = v.Accepted() && Idempotent(v, policy, why);
        Check(ok, "store " + name + " design.suiDoc: " + (v.Accepted() ? why : Codes(v.report)));
        if (ok) {
            std::printf("store %-12s accepted in %.1f ms, canonical %s the original bytes\n", name.c_str(), ms,
                        v.canonical == doc ? "equals" : "differs from");
            seeds.push_back(doc);
        }
        // As a pack, the way Share lays it out.
        std::vector<std::pair<std::string, Bytes>> files = {{"design.suiDoc", doc}};
        if (ReadAll(d / "info.txt", info)) files.emplace_back("info.txt", info);
        if (ReadAll(d / "thumbnail.png", thumb)) files.emplace_back("thumbnail.png", thumb);
        Bytes pack = WriteStoredZip(files);
        ValidationResult pv = ValidateUpload(pack, policy);
        bool pok = pv.Accepted() && Idempotent(pv, policy, why);
        Check(pok, "store " + name + " as a pack: " + (pv.Accepted() ? why : Codes(pv.report)));
        if (pok) seeds.push_back(pack);
    }
    return seeds;
}

void Release(const std::string& out, const std::vector<Bytes>& files) {
    std::error_code ec;
    std::string dir = out + "/release";
    fs::remove_all(fs::u8path(dir), ec);
    fs::create_directories(fs::u8path(dir + "/designs"), ec);
    std::string err;
    for (size_t i = 0; i < files.size() && i < 3; ++i) {
        WriteFileAtomic(dir + "/designs/design" + std::to_string(i) + ".suiDoc", files[i], err);
    }
    SigningKey key, other;
    Check(GenerateSigningKey(key, err) && GenerateSigningKey(other, err), "generate signing keys");
    std::string json;
    SigningKey parsed;
    Check(ParseSigningKey(SigningKeyJson(key), parsed, err) && parsed.publicKey == key.publicKey,
          "signing key file round trip");
    Check(BuildManifest(dir, "test", json, err), "build manifest: " + err);
    WriteFileAtomic(dir + "/manifest.json", Bytes(json.begin(), json.end()), err);
    std::string sig = SignManifest(json, key);
    WriteFileAtomic(dir + "/manifest.sig", Bytes(sig.begin(), sig.end()), err);
    Report r1;
    Check(VerifyRelease(dir, key.publicKey, r1), "release verifies: " + Codes(r1));
    Report r2;
    Check(!VerifyRelease(dir, other.publicKey, r2) && r2.Has("RELEASE_SIGNATURE"), "release rejected with another key");
    if (!files.empty()) {
        Bytes changed = files[0];
        changed[changed.size() / 2] ^= 0x40;
        WriteFileAtomic(dir + "/designs/design0.suiDoc", changed, err);
        Report r3;
        Check(!VerifyRelease(dir, key.publicKey, r3) && r3.Has("RELEASE_FILE"), "release rejected after a file changed");
        WriteFileAtomic(dir + "/designs/design0.suiDoc", files[0], err);
    }
    WriteFileAtomic(dir + "/designs/extra.lua", Bytes{'x'}, err);
    Report r4;
    Check(!VerifyRelease(dir, key.publicKey, r4) && r4.Has("RELEASE_FILE"), "release rejected with an extra file");
    fs::remove(fs::u8path(dir + "/designs/extra.lua"), ec);
    std::string edited = json;
    edited.insert(edited.size() - 2, " ");
    WriteFileAtomic(dir + "/manifest.json", Bytes(edited.begin(), edited.end()), err);
    Report r5;
    Check(!VerifyRelease(dir, key.publicKey, r5) && r5.Has("RELEASE_SIGNATURE"), "release rejected after manifest edit");
}

void Identity(const std::string& out) {
    std::error_code ec;
    std::string dir = out + "/identity";
    fs::remove_all(fs::u8path(dir), ec);
    InstallIdentity a, b;
    std::string err;
    Check(LoadOrCreateIdentity(dir, a, err), "identity created: " + err);
    Check(LoadOrCreateIdentity(dir, b, err), "identity reloaded: " + err);
    Check(a.installId == b.installId && a.publicKey == b.publicKey && a.installId.size() == 32, "identity is stable");
    UploadRequest req;
    req.account = "tester";
    req.fileSha512 = std::string(128, 'a');
    req.fileBytes = 1234;
    req.designerVersion = "0.6.0";
    std::string json, who;
    Check(SignUploadRequest(b, req, json, err), "upload request signed: " + err);
    Check(VerifyUploadRequest(json, who, err) && who == a.installId, "upload request verifies: " + err);
    std::string tampered = json;
    size_t k = tampered.find("\"tester\"");
    if (k != std::string::npos) tampered.replace(k, 8, "\"tEster\"");
    Check(!VerifyUploadRequest(tampered, who, err), "tampered upload request rejected");
}

// Random mutations: bit flips, byte sets, interesting values, chunk delete/duplicate, truncation.
Bytes Mutate(const Bytes& in, std::mt19937_64& rng) {
    Bytes b = in;
    std::uniform_int_distribution<int> op(0, 7);
    int rounds = 1 + static_cast<int>(rng() % 4);
    for (int i = 0; i < rounds && !b.empty(); ++i) {
        size_t at = static_cast<size_t>(rng() % b.size());
        switch (op(rng)) {
            case 0: b[at] ^= static_cast<uint8_t>(1u << (rng() % 8)); break;
            case 1: b[at] = static_cast<uint8_t>(rng()); break;
            case 2: {
                static const uint32_t vals[] = {0, 1, 0x7f, 0x80, 0xff, 0xffff, 0x7fffffff, 0x80000000u, 0xffffffffu};
                uint32_t v = vals[rng() % 9];
                for (int k = 0; k < 4 && at + k < b.size(); ++k) b[at + k] = static_cast<uint8_t>(v >> (8 * k));
                break;
            }
            case 3: {
                size_t n = std::min<size_t>(b.size() - at, 1 + rng() % 64);
                b.erase(b.begin() + static_cast<std::ptrdiff_t>(at), b.begin() + static_cast<std::ptrdiff_t>(at + n));
                break;
            }
            case 4: {
                size_t n = std::min<size_t>(b.size() - at, 1 + rng() % 64);
                Bytes chunk(b.begin() + static_cast<std::ptrdiff_t>(at), b.begin() + static_cast<std::ptrdiff_t>(at + n));
                b.insert(b.begin() + static_cast<std::ptrdiff_t>(rng() % b.size()), chunk.begin(), chunk.end());
                break;
            }
            case 5: b.resize(at); break;
            case 6: b.push_back(static_cast<uint8_t>(rng())); break;
            default: {   // flip within the first 64 bytes, where headers live
                size_t h = static_cast<size_t>(rng() % std::min<size_t>(64, b.size()));
                b[h] = static_cast<uint8_t>(rng());
            }
        }
    }
    return b;
}

void Fuzz(const std::vector<Bytes>& seeds, const Policy& policy, long iterations) {
    if (seeds.empty() || iterations <= 0) return;
    std::mt19937_64 rng(0x5017e06ULL);
    long accepted = 0, rejected = 0, crashes = 0, notIdem = 0;
    std::map<std::string, long> codes;
    auto t0 = std::chrono::steady_clock::now();
    for (long i = 0; i < iterations; ++i) {
        const Bytes& seed = seeds[static_cast<size_t>(rng() % seeds.size())];
        Bytes m = Mutate(seed, rng);
        try {
            ValidationResult v = ValidateUpload(m, policy);
            if (v.Accepted()) {
                ++accepted;
                std::string why;
                if (!Idempotent(v, policy, why)) {
                    ++notIdem;
                    if (notIdem <= 3) std::printf("fuzz %ld: accepted mutant not idempotent: %s\n", i, why.c_str());
                }
            } else {
                ++rejected;
                if (!v.report.Findings().empty()) ++codes[v.report.Findings()[0].code];
            }
        } catch (const std::exception& e) {
            ++crashes;
            if (crashes <= 3) std::printf("fuzz %ld: exception escaped: %s\n", i, e.what());
        }
    }
    double s = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
    std::printf("fuzz: %ld mutants in %.1f s: %ld rejected, %ld accepted, %ld exceptions, %ld not idempotent\n",
                iterations, s, rejected, accepted, crashes, notIdem);
    std::printf("fuzz: first rejection reasons:");
    for (const auto& kv : codes) std::printf(" %s=%ld", kv.first.c_str(), kv.second);
    std::printf("\n");
    Check(crashes == 0, "fuzz: no exception escaped the validator");
    Check(notIdem == 0, "fuzz: every accepted mutant is idempotent");
}

}  // namespace

SUI_MAIN {
    std::string policyPath, corpus, store, out;
    long fuzz = 20000;
    for (size_t i = 1; i + 1 < args.size(); i += 2) {
        if (args[i] == "--policy") policyPath = args[i + 1];
        else if (args[i] == "--corpus") corpus = args[i + 1];
        else if (args[i] == "--store") store = args[i + 1];
        else if (args[i] == "--out") out = args[i + 1];
        else if (args[i] == "--fuzz") fuzz = std::atol(args[i + 1].c_str());
    }
    if (policyPath.empty() || corpus.empty() || store.empty() || out.empty()) {
        std::fprintf(stderr, "usage: suitest --policy <file> --corpus <dir> --store <dir> --out <dir> [--fuzz <n>]\n");
        return 2;
    }
    try {
        std::error_code ec;
        fs::create_directories(fs::u8path(out), ec);
        Policy policy;
        std::string err;
        if (!LoadPolicy(policyPath, policy, err)) {
            std::fprintf(stderr, "suitest: %s\n", err.c_str());
            return 2;
        }
        std::printf("policy %s\n", policy.version.c_str());
        int cf = RunCryptoSelfTest(false);
        Check(cf == 0, "crypto known-answer tests");
        std::printf("crypto: %s\n", cf == 0 ? "SHA-512 and RFC 8032 Ed25519 vectors pass" : "FAILED");
        Corpus(corpus, policy, out);
        std::vector<Bytes> seeds = Store(store, policy);
        // Accepted corpus inputs are fuzz seeds too (small packs exercise the zip, inflate and PNG paths).
        for (const auto& e : fs::directory_iterator(fs::u8path(corpus), ec)) {
            std::string name = e.path().filename().u8string();
            Bytes b;
            if (name.rfind("expect_accept__", 0) == 0 && name.find(".policy.json") == std::string::npos && ReadAll(e.path(), b)) {
                seeds.push_back(b);
            }
        }
        Release(out, seeds);
        Identity(out);
        Fuzz(seeds, policy, fuzz);
    } catch (const std::exception& e) {
        std::printf("FAIL exception: %s\n", e.what());
        ++g_fail;
    }
    std::printf("%s: %d passed, %d failed\n", g_fail ? "TESTS FAILED" : "ALL TESTS PASSED", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
