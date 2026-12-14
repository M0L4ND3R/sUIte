// SHA-512 (FIPS 180-4). Self-contained, public domain style.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace sui {

class Sha512 {
public:
    Sha512();
    void Update(const uint8_t* data, size_t n);
    void Final(uint8_t out[64]);   // the object must not be used after Final

private:
    void Block(const uint8_t* p);
    uint64_t h_[8];
    uint8_t buf_[128];
    size_t bufLen_ = 0;
    uint64_t total_ = 0;   // bytes; inputs here are far below 2^61 bytes
};

void Sha512Of(const uint8_t* data, size_t n, uint8_t out[64]);
std::string Sha512Hex(const std::vector<uint8_t>& data);

}  // namespace sui
