// The upload pipeline's validation step: identify -> integrity -> structure -> policy -> canonical output.
// In-process and side-effect free (no files, no network): suivalidate, the tests and the fuzz loop call it.
#pragma once

#include "common.h"
#include "policy.h"

namespace sui {

struct ValidationResult {
    std::string detectedType;   // suidoc, zip, png, empty, unknown, or the forbidden type's name
    Report report;
    Bytes canonical;            // only set when accepted
    std::string inputSha512, canonicalSha512;
    bool Accepted() const { return report.Ok() && !canonical.empty(); }
};

// What the bytes really are, from their first bytes (never from a file name).
std::string IdentifyType(const Bytes& data, Severity& severityIfRejected);

ValidationResult ValidateUpload(const Bytes& input, const Policy& policy);

// One JSON line for the audit log. prevLineSha512 chains the log: each line carries the SHA-512 of the line
// before it, so deleting or editing a line breaks the chain (tamper evidence; see docs).
std::string AuditLine(const ValidationResult& v, const Policy& policy, const std::string& inputName,
                      const std::string& uploader, double elapsedMs, const std::string& prevLineSha512);

}  // namespace sui
