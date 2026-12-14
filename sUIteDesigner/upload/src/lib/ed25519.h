// Ed25519 signatures (RFC 8032, pure Ed25519, no context). Self-contained; the field and group arithmetic
// follows TweetNaCl (public domain, Bernstein et al.). Not constant-time hardened beyond what TweetNaCl does
// (it is branch-free on secrets); good for signing release manifests and upload requests.
#pragma once

#include <cstddef>
#include <cstdint>

namespace sui {

constexpr size_t kEdSeedBytes = 32;
constexpr size_t kEdPublicBytes = 32;
constexpr size_t kEdSignatureBytes = 64;

// The public key for a 32-byte secret seed.
void Ed25519PublicKey(const uint8_t seed[32], uint8_t publicKey[32]);

// Signs msg. publicKey must be the one Ed25519PublicKey gives for seed.
void Ed25519Sign(const uint8_t seed[32], const uint8_t publicKey[32], const uint8_t* msg, size_t len,
                 uint8_t signature[64]);

// True if signature is a valid signature of msg by publicKey. Rejects S >= L (malleable signatures) and
// public keys that are not points on the curve.
bool Ed25519Verify(const uint8_t publicKey[32], const uint8_t* msg, size_t len, const uint8_t signature[64]);

// Fills buf with n bytes from the operating system's secure random source. False if that failed.
bool SecureRandom(uint8_t* buf, size_t n);

}  // namespace sui
