// Per-install identity (client stub; not wired into the designer UI yet).
//
// Each sUIte Designer install makes one Ed25519 keypair the first time it is needed and keeps it in
// %APPDATA%\sUIteDesigner\identity\identity.json (Linux: $XDG_CONFIG_HOME or ~/.config). On Windows the
// secret seed is wrapped with DPAPI (CryptProtectData, bound to the Windows user), elsewhere the file is
// made owner-only. The install id is derived from the public key.
//
// What it is for (docs/upload_security.md, "Install identity"): attribution and friction. The server
// registers the public key with the account at login, every upload request is signed with it, and the
// server keeps reputation, rate limits and bans per account AND per install key. It is not a security
// boundary on its own: the user controls the machine and can delete or copy the file. Bans are enforced by
// the server refusing the key/account, never by the client locking itself.
#pragma once

#include "common.h"

namespace sui {

struct InstallIdentity {
    Bytes seed;        // 32 bytes, secret (kept in memory only while needed)
    Bytes publicKey;   // 32 bytes
    std::string installId;
    std::string created;
    std::string file;
};

std::string DefaultIdentityDir();

// Loads the identity from dir (empty: the default folder), creating it on first use.
bool LoadOrCreateIdentity(const std::string& dir, InstallIdentity& id, std::string& error);

struct UploadRequest {
    std::string account;           // the account name the server knows
    std::string fileSha512;        // SHA-512 of the upload as sent
    uint64_t fileBytes = 0;
    std::string designerVersion;
    std::string nonce;             // filled by SignUploadRequest (32 hex digits, random)
    std::string timestamp;         // filled by SignUploadRequest (UTC)
};

// The exact text that is signed: one field per line, fixed order, prefixed with the scheme name.
std::string UploadRequestText(const std::string& installId, const UploadRequest& req);

// Signs the request; returns the JSON body the designer would send with the upload.
bool SignUploadRequest(const InstallIdentity& id, UploadRequest& req, std::string& json, std::string& error);

// Server side: checks the JSON body's signature (and that install_id matches the key). It does NOT check
// freshness, nonce reuse or the key's registration and ban state: those need the server's database.
bool VerifyUploadRequest(const std::string& json, std::string& installId, std::string& error);

}  // namespace sui
