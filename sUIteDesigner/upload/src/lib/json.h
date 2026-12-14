// Small strict JSON reader (RFC 8259) for the policy file and release manifests. Depth-limited; duplicate
// object keys are an error (a manifest with two "files" keys must not mean different things to two readers).
#pragma once

#include <string>
#include <utility>
#include <vector>

namespace sui {

struct Json {
    enum Type { Null, Bool, Number, String, Array, Object };
    Type type = Null;
    bool b = false;
    double num = 0;
    std::string str;
    std::vector<Json> arr;
    std::vector<std::pair<std::string, Json>> obj;

    const Json* Get(const std::string& key) const;
    double Num(const std::string& key, double fallback) const;
    std::string Str(const std::string& key, const std::string& fallback = "") const;
    bool Flag(const std::string& key, bool fallback) const;
    std::vector<std::string> StrList(const std::string& key) const;
};

bool ParseJson(const std::string& text, Json& out, std::string& error);

}  // namespace sui
