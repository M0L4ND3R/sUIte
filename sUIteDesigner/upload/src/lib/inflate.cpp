// Bounded DEFLATE decoder after Mark Adler's puff.c. Errors are reported with a small exception type that
// never leaves this file.
#include "inflate.h"

namespace sui {
namespace {

constexpr int kMaxBits = 15;
constexpr int kMaxLCodes = 286;
constexpr int kMaxDCodes = 30;
constexpr int kFixLCodes = 288;

struct Stop {
    InflateStatus status;
};

struct Huffman {
    short count[kMaxBits + 1];
    short symbol[kFixLCodes];
};

class Decoder {
public:
    Decoder(const uint8_t* in, size_t n, size_t maxOut, Bytes& out) : in_(in), n_(n), max_(maxOut), out_(out) {}

    void Run() {
        int last;
        do {
            last = Bits(1);
            int type = Bits(2);
            if (type == 0) Stored();
            else if (type == 1) Fixed();
            else if (type == 2) Dynamic();
            else throw Stop{InflateStatus::Corrupt};
        } while (!last);
    }

    size_t Consumed() const { return pos_; }

private:
    int Bits(int need) {
        uint32_t val = bitbuf_;
        while (bitcnt_ < need) {
            if (pos_ >= n_) throw Stop{InflateStatus::Truncated};
            val |= static_cast<uint32_t>(in_[pos_++]) << bitcnt_;
            bitcnt_ += 8;
        }
        bitbuf_ = val >> need;
        bitcnt_ -= need;
        return static_cast<int>(val & ((1u << need) - 1));
    }

    void Put(uint8_t b) {
        if (out_.size() >= max_) throw Stop{InflateStatus::TooLarge};
        out_.push_back(b);
    }

    void Stored() {
        bitbuf_ = 0;
        bitcnt_ = 0;
        if (pos_ + 4 > n_) throw Stop{InflateStatus::Truncated};
        unsigned len = in_[pos_] | (in_[pos_ + 1] << 8);
        unsigned nlen = in_[pos_ + 2] | (in_[pos_ + 3] << 8);
        pos_ += 4;
        if (len != (~nlen & 0xffffu)) throw Stop{InflateStatus::Corrupt};
        if (len > n_ - pos_) throw Stop{InflateStatus::Truncated};
        if (len > max_ - out_.size()) throw Stop{InflateStatus::TooLarge};
        out_.insert(out_.end(), in_ + pos_, in_ + pos_ + len);
        pos_ += len;
    }

    int Decode(const Huffman& h) {
        int code = 0, first = 0, index = 0;
        for (int len = 1; len <= kMaxBits; ++len) {
            code |= Bits(1);
            int count = h.count[len];
            if (code - count < first) return h.symbol[index + (code - first)];
            index += count;
            first += count;
            first <<= 1;
            code <<= 1;
        }
        throw Stop{InflateStatus::Corrupt};   // ran out of codes
    }

    // Builds a canonical Huffman table. Returns 0 if complete, > 0 if incomplete, < 0 if over-subscribed.
    static int Construct(Huffman& h, const short* length, int n) {
        for (int len = 0; len <= kMaxBits; ++len) h.count[len] = 0;
        for (int s = 0; s < n; ++s) h.count[length[s]]++;
        if (h.count[0] == n) return 0;
        int left = 1;
        for (int len = 1; len <= kMaxBits; ++len) {
            left <<= 1;
            left -= h.count[len];
            if (left < 0) return left;
        }
        short offs[kMaxBits + 1];
        offs[1] = 0;
        for (int len = 1; len < kMaxBits; ++len) offs[len + 1] = static_cast<short>(offs[len] + h.count[len]);
        for (int s = 0; s < n; ++s) {
            if (length[s] != 0) h.symbol[offs[length[s]]++] = static_cast<short>(s);
        }
        return left;
    }

    void Codes(const Huffman& lencode, const Huffman& distcode) {
        static const short lbase[29] = {3,  4,  5,  6,  7,  8,  9,  10, 11,  13,  15,  17,  19,  23, 27,
                                        31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258};
        static const short lext[29] = {0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2,
                                       2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0};
        static const short dbase[30] = {1,   2,   3,   4,   5,   7,    9,    13,   17,   25,   33,   49,   65,    97,    129,
                                        193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577};
        static const short dext[30] = {0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6,
                                       6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13};
        int symbol;
        do {
            symbol = Decode(lencode);
            if (symbol < 0) throw Stop{InflateStatus::Corrupt};
            if (symbol < 256) {
                Put(static_cast<uint8_t>(symbol));
            } else if (symbol > 256) {
                symbol -= 257;
                if (symbol >= 29) throw Stop{InflateStatus::Corrupt};
                int len = lbase[symbol] + Bits(lext[symbol]);
                symbol = Decode(distcode);
                if (symbol < 0 || symbol >= 30) throw Stop{InflateStatus::Corrupt};
                size_t dist = static_cast<size_t>(dbase[symbol]) + static_cast<size_t>(Bits(dext[symbol]));
                if (dist > out_.size()) throw Stop{InflateStatus::Corrupt};   // before the start
                if (static_cast<size_t>(len) > max_ - out_.size()) throw Stop{InflateStatus::TooLarge};
                size_t from = out_.size() - dist;
                for (int k = 0; k < len; ++k) out_.push_back(out_[from + static_cast<size_t>(k)]);
            }
        } while (symbol != 256);
    }

    struct FixedTables {
        Huffman lencode, distcode;
        FixedTables() {
            short lengths[kFixLCodes];
            int s = 0;
            for (; s < 144; ++s) lengths[s] = 8;
            for (; s < 256; ++s) lengths[s] = 9;
            for (; s < 280; ++s) lengths[s] = 7;
            for (; s < kFixLCodes; ++s) lengths[s] = 8;
            Construct(lencode, lengths, kFixLCodes);
            for (s = 0; s < kMaxDCodes; ++s) lengths[s] = 5;
            Construct(distcode, lengths, kMaxDCodes);
        }
    };

    void Fixed() {
        // Built once: a hostile stream of millions of tiny fixed blocks must not rebuild them each time.
        static const FixedTables tables;
        Codes(tables.lencode, tables.distcode);
    }

    void Dynamic() {
        static const short order[19] = {16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15};
        short lengths[kMaxLCodes + kMaxDCodes];
        Huffman lencode, distcode;
        int nlen = Bits(5) + 257;
        int ndist = Bits(5) + 1;
        int ncode = Bits(4) + 4;
        if (nlen > kMaxLCodes || ndist > kMaxDCodes) throw Stop{InflateStatus::Corrupt};
        int index;
        for (index = 0; index < ncode; ++index) lengths[order[index]] = static_cast<short>(Bits(3));
        for (; index < 19; ++index) lengths[order[index]] = 0;
        if (Construct(lencode, lengths, 19) != 0) throw Stop{InflateStatus::Corrupt};
        index = 0;
        while (index < nlen + ndist) {
            int symbol = Decode(lencode);
            if (symbol < 0) throw Stop{InflateStatus::Corrupt};
            if (symbol < 16) {
                lengths[index++] = static_cast<short>(symbol);
            } else {
                short len = 0;
                if (symbol == 16) {
                    if (index == 0) throw Stop{InflateStatus::Corrupt};
                    len = lengths[index - 1];
                    symbol = 3 + Bits(2);
                } else if (symbol == 17) {
                    symbol = 3 + Bits(3);
                } else {
                    symbol = 11 + Bits(7);
                }
                if (index + symbol > nlen + ndist) throw Stop{InflateStatus::Corrupt};
                while (symbol--) lengths[index++] = len;
            }
        }
        if (lengths[256] == 0) throw Stop{InflateStatus::Corrupt};
        int err = Construct(lencode, lengths, nlen);
        if (err < 0 || (err > 0 && nlen != lencode.count[0] + lencode.count[1])) throw Stop{InflateStatus::Corrupt};
        err = Construct(distcode, lengths + nlen, ndist);
        if (err < 0 || (err > 0 && ndist != distcode.count[0] + distcode.count[1])) throw Stop{InflateStatus::Corrupt};
        Codes(lencode, distcode);
    }

    const uint8_t* in_;
    size_t n_;
    size_t pos_ = 0;
    uint32_t bitbuf_ = 0;
    int bitcnt_ = 0;
    size_t max_;
    Bytes& out_;
};

}  // namespace

const char* InflateStatusName(InflateStatus s) {
    switch (s) {
        case InflateStatus::Ok: return "ok";
        case InflateStatus::TooLarge: return "too large";
        case InflateStatus::Corrupt: return "corrupt";
        case InflateStatus::Truncated: return "truncated";
    }
    return "corrupt";
}

InflateStatus Inflate(const uint8_t* in, size_t n, size_t maxOut, Bytes& out, size_t& consumed) {
    out.clear();
    consumed = 0;
    Decoder d(in, n, maxOut, out);
    try {
        d.Run();
    } catch (const Stop& s) {
        consumed = d.Consumed();
        return s.status;
    }
    consumed = d.Consumed();
    return InflateStatus::Ok;
}

InflateStatus ZlibInflate(const uint8_t* in, size_t n, size_t maxOut, Bytes& out) {
    out.clear();
    if (n < 6) return InflateStatus::Truncated;
    unsigned cmf = in[0], flg = in[1];
    if ((cmf & 0x0f) != 8 || (cmf >> 4) > 7 || ((cmf << 8) | flg) % 31 != 0 || (flg & 0x20)) {
        return InflateStatus::Corrupt;   // not deflate, window too big, bad check bits, or a preset dictionary
    }
    size_t used = 0;
    InflateStatus st = Inflate(in + 2, n - 2, maxOut, out, used);
    if (st != InflateStatus::Ok) return st;
    size_t at = 2 + used;
    if (n - at != 4) return n - at < 4 ? InflateStatus::Truncated : InflateStatus::Corrupt;
    uint32_t want = (static_cast<uint32_t>(in[at]) << 24) | (static_cast<uint32_t>(in[at + 1]) << 16) |
                    (static_cast<uint32_t>(in[at + 2]) << 8) | in[at + 3];
    if (Adler32(out.data(), out.size()) != want) return InflateStatus::Corrupt;
    return InflateStatus::Ok;
}

uint32_t Crc32(const uint8_t* p, size_t n, uint32_t crc) {
    struct Table {
        uint32_t t[256];
        Table() {
            for (uint32_t i = 0; i < 256; ++i) {
                uint32_t c = i;
                for (int k = 0; k < 8; ++k) c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
                t[i] = c;
            }
        }
    };
    static const Table table;   // thread-safe one-time initialisation
    crc = ~crc;
    for (size_t i = 0; i < n; ++i) crc = table.t[(crc ^ p[i]) & 0xff] ^ (crc >> 8);
    return ~crc;
}

uint32_t Adler32(const uint8_t* p, size_t n) {
    uint32_t a = 1, b = 0;
    for (size_t i = 0; i < n; ++i) {
        a = (a + p[i]) % 65521u;
        b = (b + a) % 65521u;
    }
    return (b << 16) | a;
}

}  // namespace sui
