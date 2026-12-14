// Signed release manifests.
//
// A release folder holds the published (canonical) files plus:
//   manifest.json  {"format":"suite-manifest-1","created":..., "policy_version":..., "files":[{"path","bytes","sha512"}]}
//   manifest.sig   {"format":"suite-manifest-sig-1","alg":"ed25519","key_id":...,"signature":hex}
// The signature covers the exact bytes of manifest.json. The designer verifies the signature with the
// release public key it ships with, then every file's size and SHA-512, and that no other file is present,
// before it opens anything it downloaded.
#pragma once

#include "common.h"

namespace sui {

struct SigningKey {
    Bytes seed;     // 32 bytes, secret
    Bytes publicKey;
};

bool GenerateSigningKey(SigningKey& key, std::string& error);
std::string SigningKeyJson(const SigningKey& key);   // secret file contents
bool ParseSigningKey(const std::string& text, SigningKey& key, std::string& error);
bool ParsePublicKey(const std::string& text, Bytes& publicKey, std::string& error);   // hex, one line
std::string KeyId(const Bytes& publicKey);

// Lists every regular file under dir (except manifest.json / manifest.sig), sorted, as manifest JSON.
bool BuildManifest(const std::string& dir, const std::string& policyVersion, std::string& manifestJson, std::string& error);

std::string SignManifest(const std::string& manifestJson, const SigningKey& key);   // manifest.sig contents

// Verifies manifest.sig against publicKey, then every listed file, and that nothing else is in dir.
bool VerifyRelease(const std::string& dir, const Bytes& publicKey, Report& report);

}  // namespace sui
