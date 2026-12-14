// Ed25519 (RFC 8032). Field elements are 16 limbs of 16 bits in int64 (TweetNaCl's representation).
// The constants below were computed from the curve definition, not typed by hand.
#include "ed25519.h"

#include "sha512.h"

#include <cstring>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <bcrypt.h>
#pragma comment(lib, "bcrypt.lib")
#else
#include <cstdio>
#endif

namespace sui {
namespace {

typedef int64_t gf[16];

const gf gf0 = {0};
const gf gf1 = {1};
const gf D = {0x78a3, 0x1359, 0x4dca, 0x75eb, 0xd8ab, 0x4141, 0x0a4d, 0x0070,
              0xe898, 0x7779, 0x4079, 0x8cc7, 0xfe73, 0x2b6f, 0x6cee, 0x5203};
const gf D2 = {0xf159, 0x26b2, 0x9b94, 0xebd6, 0xb156, 0x8283, 0x149a, 0x00e0,
               0xd130, 0xeef3, 0x80f2, 0x198e, 0xfce7, 0x56df, 0xd9dc, 0x2406};
const gf X = {0xd51a, 0x8f25, 0x2d60, 0xc956, 0xa7b2, 0x9525, 0xc760, 0x692c,
              0xdc5c, 0xfdd6, 0xe231, 0xc0a4, 0x53fe, 0xcd6e, 0x36d3, 0x2169};
const gf Y = {0x6658, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666,
              0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666};
const gf I = {0xa0b0, 0x4a0e, 0x1b27, 0xc4ee, 0xe478, 0xad2f, 0x1806, 0x2f43,
              0xd7a7, 0x3dfb, 0x0099, 0x2b4d, 0xdf0b, 0x4fc1, 0x2480, 0x2b83};

// The group order L = 2^252 + 27742317777372353535851937790883648493, little endian.
const int64_t L[32] = {0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14,
                       0,    0,    0,    0,    0,    0,    0,    0,    0,    0,    0,    0,    0,    0,    0,    0x10};

void Set(gf r, const gf a) {
    for (int i = 0; i < 16; ++i) r[i] = a[i];
}

void Carry(gf o) {
    for (int i = 0; i < 16; ++i) {
        o[i] += static_cast<int64_t>(1) << 16;
        int64_t c = o[i] >> 16;   // arithmetic shift (all supported compilers; defined from C++20)
        if (i < 15) {
            o[i + 1] += c - 1;
        } else {
            o[0] += 38 * (c - 1);
        }
        o[i] -= c * 65536;
    }
}

// Swaps p and q when b is 1, branch-free.
void Select(gf p, gf q, int b) {
    int64_t c = ~(static_cast<int64_t>(b) - 1);
    for (int i = 0; i < 16; ++i) {
        int64_t t = c & (p[i] ^ q[i]);
        p[i] ^= t;
        q[i] ^= t;
    }
}

void Pack25519(uint8_t* o, const gf n) {
    gf m, t;
    Set(t, n);
    Carry(t);
    Carry(t);
    Carry(t);
    for (int j = 0; j < 2; ++j) {
        m[0] = t[0] - 0xffed;
        for (int i = 1; i < 15; ++i) {
            m[i] = t[i] - 0xffff - ((m[i - 1] >> 16) & 1);
            m[i - 1] &= 0xffff;
        }
        m[15] = t[15] - 0x7fff - ((m[14] >> 16) & 1);
        int b = static_cast<int>((m[15] >> 16) & 1);
        m[14] &= 0xffff;
        Select(t, m, 1 - b);
    }
    for (int i = 0; i < 16; ++i) {
        o[2 * i] = static_cast<uint8_t>(t[i] & 0xff);
        o[2 * i + 1] = static_cast<uint8_t>((t[i] >> 8) & 0xff);
    }
}

int Verify32(const uint8_t* x, const uint8_t* y) {
    unsigned d = 0;
    for (int i = 0; i < 32; ++i) d |= static_cast<unsigned>(x[i] ^ y[i]);
    return (1 & ((d - 1) >> 8)) - 1;   // 0 if equal, -1 if not
}

int Neq25519(const gf a, const gf b) {
    uint8_t c[32], d[32];
    Pack25519(c, a);
    Pack25519(d, b);
    return Verify32(c, d);
}

uint8_t Par25519(const gf a) {
    uint8_t d[32];
    Pack25519(d, a);
    return d[0] & 1;
}

void Unpack25519(gf o, const uint8_t* n) {
    for (int i = 0; i < 16; ++i) o[i] = n[2 * i] + (static_cast<int64_t>(n[2 * i + 1]) << 8);
    o[15] &= 0x7fff;
}

void Add(gf o, const gf a, const gf b) {
    for (int i = 0; i < 16; ++i) o[i] = a[i] + b[i];
}

void Sub(gf o, const gf a, const gf b) {
    for (int i = 0; i < 16; ++i) o[i] = a[i] - b[i];
}

void Mul(gf o, const gf a, const gf b) {
    int64_t t[31];
    for (int i = 0; i < 31; ++i) t[i] = 0;
    for (int i = 0; i < 16; ++i) {
        for (int j = 0; j < 16; ++j) t[i + j] += a[i] * b[j];
    }
    for (int i = 0; i < 15; ++i) t[i] += 38 * t[i + 16];
    for (int i = 0; i < 16; ++i) o[i] = t[i];
    Carry(o);
    Carry(o);
}

void Sq(gf o, const gf a) { Mul(o, a, a); }

void Inv25519(gf o, const gf in) {
    gf c;
    Set(c, in);
    for (int a = 253; a >= 0; --a) {
        Sq(c, c);
        if (a != 2 && a != 4) Mul(c, c, in);
    }
    Set(o, c);
}

void Pow2523(gf o, const gf in) {
    gf c;
    Set(c, in);
    for (int a = 250; a >= 0; --a) {
        Sq(c, c);
        if (a != 1) Mul(c, c, in);
    }
    Set(o, c);
}

// Points in extended coordinates (X, Y, Z, T).
void PointAdd(gf p[4], gf q[4]) {
    gf a, b, c, d, t, e, f, g, h;
    Sub(a, p[1], p[0]);
    Sub(t, q[1], q[0]);
    Mul(a, a, t);
    Add(b, p[0], p[1]);
    Add(t, q[0], q[1]);
    Mul(b, b, t);
    Mul(c, p[3], q[3]);
    Mul(c, c, D2);
    Mul(d, p[2], q[2]);
    Add(d, d, d);
    Sub(e, b, a);
    Sub(f, d, c);
    Add(g, d, c);
    Add(h, b, a);
    Mul(p[0], e, f);
    Mul(p[1], h, g);
    Mul(p[2], g, f);
    Mul(p[3], e, h);
}

void CSwap(gf p[4], gf q[4], uint8_t b) {
    for (int i = 0; i < 4; ++i) Select(p[i], q[i], b);
}

void PackPoint(uint8_t* r, gf p[4]) {
    gf tx, ty, zi;
    Inv25519(zi, p[2]);
    Mul(tx, p[0], zi);
    Mul(ty, p[1], zi);
    Pack25519(r, ty);
    r[31] ^= static_cast<uint8_t>(Par25519(tx) << 7);
}

void ScalarMult(gf p[4], gf q[4], const uint8_t* s) {
    Set(p[0], gf0);
    Set(p[1], gf1);
    Set(p[2], gf1);
    Set(p[3], gf0);
    for (int i = 255; i >= 0; --i) {
        uint8_t b = static_cast<uint8_t>((s[i / 8] >> (i & 7)) & 1);
        CSwap(p, q, b);
        PointAdd(q, p);
        PointAdd(p, p);
        CSwap(p, q, b);
    }
}

void ScalarBase(gf p[4], const uint8_t* s) {
    gf q[4];
    Set(q[0], X);
    Set(q[1], Y);
    Set(q[2], gf1);
    Mul(q[3], X, Y);
    ScalarMult(p, q, s);
}

void ModL(uint8_t* r, int64_t x[64]) {
    int64_t carry;
    int i, j;
    for (i = 63; i >= 32; --i) {
        carry = 0;
        for (j = i - 32; j < i - 12; ++j) {
            x[j] += carry - 16 * x[i] * L[j - (i - 32)];
            carry = (x[j] + 128) >> 8;
            x[j] -= carry * 256;
        }
        x[j] += carry;
        x[i] = 0;
    }
    carry = 0;
    for (j = 0; j < 32; ++j) {
        x[j] += carry - (x[31] >> 4) * L[j];
        carry = x[j] >> 8;
        x[j] &= 255;
    }
    for (j = 0; j < 32; ++j) x[j] -= carry * L[j];
    for (i = 0; i < 32; ++i) {
        x[i + 1] += x[i] >> 8;
        r[i] = static_cast<uint8_t>(x[i] & 255);
    }
}

// r (64 bytes) := r mod L, in its first 32 bytes.
void Reduce(uint8_t* r) {
    int64_t x[64];
    for (int i = 0; i < 64; ++i) x[i] = static_cast<int64_t>(r[i]);
    for (int i = 0; i < 64; ++i) r[i] = 0;
    ModL(r, x);
}

// Decodes a public key into -A. Returns false if it is not a point on the curve.
bool UnpackNeg(gf r[4], const uint8_t p[32]) {
    gf t, chk, num, den, den2, den4, den6;
    Set(r[2], gf1);
    Unpack25519(r[1], p);
    Sq(num, r[1]);
    Mul(den, num, D);
    Sub(num, num, r[2]);
    Add(den, r[2], den);

    Sq(den2, den);
    Sq(den4, den2);
    Mul(den6, den4, den2);
    Mul(t, den6, num);
    Mul(t, t, den);

    Pow2523(t, t);
    Mul(t, t, num);
    Mul(t, t, den);
    Mul(t, t, den);
    Mul(r[0], t, den);

    Sq(chk, r[0]);
    Mul(chk, chk, den);
    if (Neq25519(chk, num)) Mul(r[0], r[0], I);

    Sq(chk, r[0]);
    Mul(chk, chk, den);
    if (Neq25519(chk, num)) return false;

    if (Par25519(r[0]) == (p[31] >> 7)) Sub(r[0], gf0, r[0]);
    Mul(r[3], r[0], r[1]);
    return true;
}

// True if the 32-byte little-endian scalar s is below L.
bool ScalarBelowL(const uint8_t s[32]) {
    for (int i = 31; i >= 0; --i) {
        if (s[i] < L[i]) return true;
        if (s[i] > L[i]) return false;
    }
    return false;   // equal
}

void Hash3(uint8_t out[64], const uint8_t* a, size_t an, const uint8_t* b, size_t bn, const uint8_t* c, size_t cn) {
    Sha512 h;
    h.Update(a, an);
    if (bn) h.Update(b, bn);
    if (cn) h.Update(c, cn);
    h.Final(out);
}

}  // namespace

void Ed25519PublicKey(const uint8_t seed[32], uint8_t publicKey[32]) {
    uint8_t d[64];
    gf p[4];
    Sha512Of(seed, 32, d);
    d[0] &= 248;
    d[31] &= 127;
    d[31] |= 64;
    ScalarBase(p, d);
    PackPoint(publicKey, p);
    std::memset(d, 0, sizeof d);
}

void Ed25519Sign(const uint8_t seed[32], const uint8_t publicKey[32], const uint8_t* msg, size_t len,
                 uint8_t signature[64]) {
    uint8_t d[64], h[64], r[64];
    int64_t x[64];
    gf p[4];

    Sha512Of(seed, 32, d);
    d[0] &= 248;
    d[31] &= 127;
    d[31] |= 64;

    Hash3(r, d + 32, 32, msg, len, nullptr, 0);   // r = H(prefix || M)
    Reduce(r);
    ScalarBase(p, r);
    PackPoint(signature, p);                       // R

    uint8_t ownPublic[32];
    Ed25519PublicKey(seed, ownPublic);   // never trust the caller's A: a wrong A with the same r leaks a
    (void)publicKey;                     // the secret scalar
    Hash3(h, signature, 32, ownPublic, 32, msg, len);   // k = H(R || A || M)
    Reduce(h);

    for (int i = 0; i < 64; ++i) x[i] = 0;
    for (int i = 0; i < 32; ++i) x[i] = static_cast<int64_t>(r[i]);
    for (int i = 0; i < 32; ++i) {
        for (int j = 0; j < 32; ++j) x[i + j] += static_cast<int64_t>(h[i]) * static_cast<int64_t>(d[j]);
    }
    ModL(signature + 32, x);                       // S = r + k * a mod L
    std::memset(d, 0, sizeof d);
    std::memset(r, 0, sizeof r);
}

bool Ed25519Verify(const uint8_t publicKey[32], const uint8_t* msg, size_t len, const uint8_t signature[64]) {
    if (!ScalarBelowL(signature + 32)) return false;
    gf p[4], q[4];
    if (!UnpackNeg(q, publicKey)) return false;
    uint8_t h[64], t[32];
    Hash3(h, signature, 32, publicKey, 32, msg, len);
    Reduce(h);
    ScalarMult(p, q, h);        // p = k * (-A)
    ScalarBase(q, signature + 32);   // q = S * B
    PointAdd(p, q);             // p = S*B - k*A, which must equal R
    PackPoint(t, p);
    return Verify32(signature, t) == 0;
}

bool SecureRandom(uint8_t* buf, size_t n) {
#ifdef _WIN32
    return BCryptGenRandom(nullptr, buf, static_cast<ULONG>(n), BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0;
#else
    FILE* f = std::fopen("/dev/urandom", "rb");
    if (!f) return false;
    size_t got = std::fread(buf, 1, n, f);
    std::fclose(f);
    return got == n;
#endif
}

}  // namespace sui
