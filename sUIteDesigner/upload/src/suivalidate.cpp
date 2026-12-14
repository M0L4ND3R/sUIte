// suivalidate: checks one upload (.suiDoc or pack .zip) against the policy and writes its canonical form.
//
//   suivalidate <input> --policy <suidoc_policy.json> [--out <canonical file>] [--log <audit.jsonl>]
//               [--uploader <account or install id>]
//
// Prints the audit line (JSON) to stdout. Exit code: 0 accepted (and --out written), 1 rejected,
// 2 usage or internal error (bad policy, unreadable input, unwritable output). Never executes or opens
// anything from the upload; reads it once into memory with a size cap.
#include "lib/cli.h"
#include "lib/common.h"
#include "lib/policy.h"
#include "lib/sha512.h"
#include "lib/validate.h"

#include <chrono>
#include <cstdio>
#include <exception>

using namespace sui;

SUI_MAIN {
    std::string input, policyPath, outPath, logPath, uploader;
    for (size_t i = 1; i < args.size(); ++i) {
        const std::string& a = args[i];
        auto next = [&](std::string& dst) {
            if (i + 1 >= args.size()) return false;
            dst = args[++i];
            return true;
        };
        bool ok = true;
        if (a == "--policy") ok = next(policyPath);
        else if (a == "--out") ok = next(outPath);
        else if (a == "--log") ok = next(logPath);
        else if (a == "--uploader") ok = next(uploader);
        else if (!a.empty() && a[0] == '-') ok = false;
        else if (input.empty()) input = a;
        else ok = false;
        if (!ok) {
            std::fprintf(stderr, "usage: suivalidate <input> --policy <file> [--out <canonical>] [--log <audit.jsonl>] [--uploader <id>]\n");
            return 2;
        }
    }
    if (input.empty() || policyPath.empty()) {
        std::fprintf(stderr, "usage: suivalidate <input> --policy <file> [--out <canonical>] [--log <audit.jsonl>] [--uploader <id>]\n");
        return 2;
    }
    try {
        Policy policy;
        std::string err;
        if (!LoadPolicy(policyPath, policy, err)) {
            std::fprintf(stderr, "suivalidate: %s\n", err.c_str());
            return 2;
        }
        auto t0 = std::chrono::steady_clock::now();
        Bytes data;
        bool tooBig = false;
        ValidationResult v;
        if (!ReadFileLimited(input, policy.limits.maxUploadBytes, data, err, &tooBig)) {
            if (!tooBig) {
                std::fprintf(stderr, "suivalidate: %s\n", err.c_str());
                return 2;
            }
            v.detectedType = "unread";
            v.report.Add("INPUT_TOO_LARGE", Severity::Policy, err);
        } else {
            v = ValidateUpload(data, policy);
        }
        double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();

        std::string prev;
        if (!logPath.empty()) {
            std::string last = LastLine(logPath);
            prev = last.empty() ? "" : Sha512Hex(Bytes(last.begin(), last.end()));
        }
        std::string line = AuditLine(v, policy, BaseName(input), uploader, ms, prev);
        if (!logPath.empty() && !AppendLine(logPath, line, err)) {
            std::fprintf(stderr, "suivalidate: %s\n", err.c_str());
            return 2;
        }
        std::printf("%s\n", line.c_str());
        if (!v.Accepted()) return 1;
        if (!outPath.empty() && !WriteFileAtomic(outPath, v.canonical, err)) {
            std::fprintf(stderr, "suivalidate: %s\n", err.c_str());
            return 2;
        }
        return 0;
    } catch (const std::exception& e) {
        std::fprintf(stderr, "suivalidate: internal error: %s\n", e.what());
        return 2;
    }
}
