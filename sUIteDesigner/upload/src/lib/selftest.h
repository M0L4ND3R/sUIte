// Crypto known-answer tests (SHA-512, Ed25519 RFC 8032). Used by "suisign selftest" and the test runner.
#pragma once

namespace sui {

// Runs every vector; prints failures (and passes when verbose). Returns the number of failures.
int RunCryptoSelfTest(bool verbose);

}  // namespace sui
