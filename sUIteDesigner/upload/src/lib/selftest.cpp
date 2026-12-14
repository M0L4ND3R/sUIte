// Known-answer tests for the crypto: FIPS 180-2 SHA-512 examples and RFC 8032 section 7.1 Ed25519 vectors.
#include "selftest.h"

#include "common.h"
#include "ed25519.h"
#include "sha512.h"

#include <algorithm>
#include <cstdio>
#include <string>

namespace sui {

namespace {

struct Vector {
    const char* seed;
    const char* pub;
    const char* msg;
    const char* sig;
};

// RFC 8032 section 7.1, tests 1, 2, 3 and "SHA(abc)".
const Vector kVectors[] = {
    {"9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",
     "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a", "",
     "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"},
    {"4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb",
     "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c", "72",
     "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00"},
    {"c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7",
     "fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025", "af82",
     "6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a"},
    {"833fe62409237b9d62ec77587520911e9a759cec1d19755b7da901b96dca3d42",
     "ec172b93ad5e563bf4932c70e1245034c35467ef2efd4d64ebf819683467e2bf",
     "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f",
     "dc2a4459e7369633a52b1bf277839a00201009a3efbf3ecb69bea2186c26b58909351fc9ac90b3ecfdfbc7c66431e0303dca179c138ac17ad9bef1177331a704"},
};

}  // namespace

int RunCryptoSelfTest(bool verbose) {
    int fails = 0;
    auto check = [&](bool ok, const std::string& what) {
        if (!ok) ++fails;
        if (verbose || !ok) std::printf("%s %s\n", ok ? "ok  " : "FAIL", what.c_str());
    };
    // SHA-512 (FIPS 180-2 examples).
    struct { std::string in; const char* hex; } sh[] = {
        {"", "cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e"},
        {"abc", "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f"},
        {"abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu",
         "8e959b75dae313da8cf4f72814fc143f8f7779c6eb9f7fa17299aeadb6889018501d289e4900f7e4331b99dec4b5433ac7d329eeb6dd26545e96e55b874be909"},
        {std::string(1000000, 'a'), "e718483d0ce769644e2e42c7bc15b4638e1f98b13b2044285632a803afa973ebde0ff244877ea60a4cb0432ce577c31beb009c5c2c49aa2e4eadb217ad8cc09b"},
    };
    for (const auto& t : sh) {
        check(Sha512Hex(Bytes(t.in.begin(), t.in.end())) == t.hex, "sha512 (" + std::to_string(t.in.size()) + " bytes)");
    }
    // Streaming in odd pieces must give the same digest.
    {
        std::string m(1000, 'x');
        Sha512 s;
        for (size_t i = 0; i < m.size();) {
            size_t k = std::min<size_t>(m.size() - i, 1 + (i % 131));
            s.Update(reinterpret_cast<const uint8_t*>(m.data() + i), k);
            i += k;
        }
        uint8_t d[64];
        s.Final(d);
        check(Hex(d, 64) == Sha512Hex(Bytes(m.begin(), m.end())), "sha512 streaming");
    }
    for (size_t i = 0; i < sizeof kVectors / sizeof kVectors[0]; ++i) {
        const Vector& v = kVectors[i];
        Bytes seed, pub, msg, sig;
        FromHex(v.seed, seed);
        FromHex(v.pub, pub);
        FromHex(v.msg, msg);
        FromHex(v.sig, sig);
        uint8_t gotPub[32], gotSig[64];
        Ed25519PublicKey(seed.data(), gotPub);
        check(Hex(gotPub, 32) == v.pub, "ed25519 vector " + std::to_string(i + 1) + " public key");
        Ed25519Sign(seed.data(), pub.data(), msg.data(), msg.size(), gotSig);
        check(Hex(gotSig, 64) == v.sig, "ed25519 vector " + std::to_string(i + 1) + " signature");
        check(Ed25519Verify(pub.data(), msg.data(), msg.size(), sig.data()), "ed25519 vector " + std::to_string(i + 1) + " verifies");
        Bytes bad = sig;
        bad[10] ^= 1;
        check(!Ed25519Verify(pub.data(), msg.data(), msg.size(), bad.data()), "ed25519 vector " + std::to_string(i + 1) + " rejects a changed R");
        bad = sig;
        bad[40] ^= 1;
        check(!Ed25519Verify(pub.data(), msg.data(), msg.size(), bad.data()), "ed25519 vector " + std::to_string(i + 1) + " rejects a changed S");
        Bytes msg2 = msg;
        msg2.push_back(0);
        check(!Ed25519Verify(pub.data(), msg2.data(), msg2.size(), sig.data()), "ed25519 vector " + std::to_string(i + 1) + " rejects a changed message");
        // S + L (same point, non-canonical scalar) must be refused.
        static const uint8_t L[32] = {0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7,
                                      0xa2, 0xde, 0xf9, 0xde, 0x14, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10};
        bad = sig;
        unsigned carry = 0;
        for (int k = 0; k < 32; ++k) {
            unsigned s = bad[32 + k] + L[k] + carry;
            bad[32 + k] = static_cast<uint8_t>(s);
            carry = s >> 8;
        }
        check(!Ed25519Verify(pub.data(), msg.data(), msg.size(), bad.data()), "ed25519 vector " + std::to_string(i + 1) + " rejects S + L");
    }
    return fails;
}

}  // namespace sui
