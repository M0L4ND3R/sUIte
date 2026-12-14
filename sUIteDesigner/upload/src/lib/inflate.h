// Minimal, bounded DEFLATE decoder (RFC 1951), zlib wrapper (RFC 1950), CRC-32 and Adler-32.
// Modelled on Mark Adler's "puff" (zlib license, a reference decoder written for clarity and safety).
// Every decode has a hard output cap, so a decompression bomb stops at the cap instead of filling memory.
#pragma once

#include "common.h"

namespace sui {

enum class InflateStatus { Ok, TooLarge, Corrupt, Truncated };
const char* InflateStatusName(InflateStatus s);

// Raw DEFLATE. Decodes in[0..n) into out (cleared first); fails with TooLarge as soon as the output would
// exceed maxOut. consumed is set to the number of input bytes used (a partly used last byte counts).
InflateStatus Inflate(const uint8_t* in, size_t n, size_t maxOut, Bytes& out, size_t& consumed);

// zlib stream (2-byte header, DEFLATE, Adler-32). Fails if the header, the checksum or the length is wrong,
// or if bytes follow the stream.
InflateStatus ZlibInflate(const uint8_t* in, size_t n, size_t maxOut, Bytes& out);

uint32_t Crc32(const uint8_t* p, size_t n, uint32_t crc = 0);
uint32_t Adler32(const uint8_t* p, size_t n);

}  // namespace sui
