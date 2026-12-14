// Strict JSON reader.
#include "json.h"

#include <set>

#include "common.h"

#include <cstdlib>

namespace sui {

const Json* Json::Get(const std::string& key) const {
    if (type != Object) return nullptr;
    for (const auto& kv : obj) {
        if (kv.first == key) return &kv.second;
    }
    return nullptr;
}

double Json::Num(const std::string& key, double fallback) const {
    const Json* j = Get(key);
    return (j && j->type == Number) ? j->num : fallback;
}

std::string Json::Str(const std::string& key, const std::string& fallback) const {
    const Json* j = Get(key);
    return (j && j->type == String) ? j->str : fallback;
}

bool Json::Flag(const std::string& key, bool fallback) const {
    const Json* j = Get(key);
    return (j && j->type == Bool) ? j->b : fallback;
}

std::vector<std::string> Json::StrList(const std::string& key) const {
    std::vector<std::string> v;
    const Json* j = Get(key);
    if (j && j->type == Array) {
        for (const Json& e : j->arr) {
            if (e.type == String) v.push_back(e.str);
        }
    }
    return v;
}

namespace {

class Parser {
public:
    explicit Parser(const std::string& s) : s_(s) {}

    bool Parse(Json& out, std::string& error) {
        Ws();
        if (!Value(out, 0)) {
            error = err_.empty() ? "invalid JSON" : err_;
            error += " at byte " + std::to_string(i_);
            return false;
        }
        Ws();
        if (i_ != s_.size()) {
            error = "extra text after JSON at byte " + std::to_string(i_);
            return false;
        }
        return true;
    }

private:
    void Ws() {
        while (i_ < s_.size() && (s_[i_] == ' ' || s_[i_] == '\t' || s_[i_] == '\n' || s_[i_] == '\r')) ++i_;
    }

    bool Fail(const char* what) {
        if (err_.empty()) err_ = what;
        return false;
    }

    bool Lit(const char* word) {
        size_t k = 0;
        while (word[k]) {
            if (i_ + k >= s_.size() || s_[i_ + k] != word[k]) return false;
            ++k;
        }
        i_ += k;
        return true;
    }

    bool Value(Json& v, int depth) {
        if (depth > 64) return Fail("JSON nested too deeply");
        if (i_ >= s_.size()) return Fail("unexpected end of JSON");
        char c = s_[i_];
        if (c == '{') return ObjectValue(v, depth);
        if (c == '[') return ArrayValue(v, depth);
        if (c == '"') {
            v.type = Json::String;
            return StringValue(v.str);
        }
        if (Lit("true")) { v.type = Json::Bool; v.b = true; return true; }
        if (Lit("false")) { v.type = Json::Bool; v.b = false; return true; }
        if (Lit("null")) { v.type = Json::Null; return true; }
        return NumberValue(v);
    }

    bool ObjectValue(Json& v, int depth) {
        v.type = Json::Object;
        ++i_;
        Ws();
        if (i_ < s_.size() && s_[i_] == '}') { ++i_; return true; }
        std::set<std::string> keys;
        for (;;) {
            Ws();
            if (i_ >= s_.size() || s_[i_] != '"') return Fail("expected a key");
            std::string key;
            if (!StringValue(key)) return false;
            if (!keys.insert(key).second) return Fail("duplicate key");
            Ws();
            if (i_ >= s_.size() || s_[i_] != ':') return Fail("expected ':'");
            ++i_;
            Ws();
            Json child;
            if (!Value(child, depth + 1)) return false;
            v.obj.emplace_back(std::move(key), std::move(child));
            Ws();
            if (i_ < s_.size() && s_[i_] == ',') { ++i_; continue; }
            if (i_ < s_.size() && s_[i_] == '}') { ++i_; return true; }
            return Fail("expected ',' or '}'");
        }
    }

    bool ArrayValue(Json& v, int depth) {
        v.type = Json::Array;
        ++i_;
        Ws();
        if (i_ < s_.size() && s_[i_] == ']') { ++i_; return true; }
        for (;;) {
            Ws();
            Json child;
            if (!Value(child, depth + 1)) return false;
            v.arr.push_back(std::move(child));
            Ws();
            if (i_ < s_.size() && s_[i_] == ',') { ++i_; continue; }
            if (i_ < s_.size() && s_[i_] == ']') { ++i_; return true; }
            return Fail("expected ',' or ']'");
        }
    }

    bool Hex4(uint32_t& v) {
        if (i_ + 4 > s_.size()) return Fail("short \\u escape");
        v = 0;
        for (int k = 0; k < 4; ++k) {
            char c = s_[i_ + k];
            int d = (c >= '0' && c <= '9') ? c - '0' : (c >= 'a' && c <= 'f') ? c - 'a' + 10
                    : (c >= 'A' && c <= 'F') ? c - 'A' + 10 : -1;
            if (d < 0) return Fail("bad \\u escape");
            v = v * 16 + static_cast<uint32_t>(d);
        }
        i_ += 4;
        return true;
    }

    bool StringValue(std::string& out) {
        ++i_;   // opening quote
        out.clear();
        while (i_ < s_.size()) {
            unsigned char c = static_cast<unsigned char>(s_[i_]);
            if (c == '"') {
                ++i_;
                if (!ValidUtf8(out)) return Fail("string is not UTF-8");
                return true;
            }
            if (c < 0x20) return Fail("control character in string");
            if (c != '\\') {
                out.push_back(static_cast<char>(c));
                ++i_;
                continue;
            }
            if (++i_ >= s_.size()) break;
            char e = s_[i_++];
            switch (e) {
                case '"': out += '"'; break;
                case '\\': out += '\\'; break;
                case '/': out += '/'; break;
                case 'b': out += '\b'; break;
                case 'f': out += '\f'; break;
                case 'n': out += '\n'; break;
                case 'r': out += '\r'; break;
                case 't': out += '\t'; break;
                case 'u': {
                    uint32_t cp;
                    if (!Hex4(cp)) return false;
                    if (cp >= 0xD800 && cp <= 0xDBFF) {
                        uint32_t lo;
                        if (i_ + 2 > s_.size() || s_[i_] != '\\' || s_[i_ + 1] != 'u') return Fail("lone surrogate");
                        i_ += 2;
                        if (!Hex4(lo) || lo < 0xDC00 || lo > 0xDFFF) return Fail("lone surrogate");
                        cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                    } else if (cp >= 0xDC00 && cp <= 0xDFFF) {
                        return Fail("lone surrogate");
                    }
                    AppendUtf8(out, cp);
                    break;
                }
                default: return Fail("bad escape");
            }
        }
        return Fail("unterminated string");
    }

    bool NumberValue(Json& v) {
        size_t start = i_;
        if (i_ < s_.size() && s_[i_] == '-') ++i_;
        if (i_ >= s_.size()) return Fail("bad number");
        if (s_[i_] == '0') {
            ++i_;
        } else if (s_[i_] >= '1' && s_[i_] <= '9') {
            while (i_ < s_.size() && s_[i_] >= '0' && s_[i_] <= '9') ++i_;
        } else {
            return Fail("unexpected character");
        }
        if (i_ < s_.size() && s_[i_] == '.') {
            ++i_;
            if (i_ >= s_.size() || s_[i_] < '0' || s_[i_] > '9') return Fail("bad number");
            while (i_ < s_.size() && s_[i_] >= '0' && s_[i_] <= '9') ++i_;
        }
        if (i_ < s_.size() && (s_[i_] == 'e' || s_[i_] == 'E')) {
            ++i_;
            if (i_ < s_.size() && (s_[i_] == '+' || s_[i_] == '-')) ++i_;
            if (i_ >= s_.size() || s_[i_] < '0' || s_[i_] > '9') return Fail("bad number");
            while (i_ < s_.size() && s_[i_] >= '0' && s_[i_] <= '9') ++i_;
        }
        if (i_ - start > 64) return Fail("number too long");
        v.type = Json::Number;
        v.num = std::strtod(s_.substr(start, i_ - start).c_str(), nullptr);
        return true;
    }

    const std::string& s_;
    size_t i_ = 0;
    std::string err_;
};

}  // namespace

bool ParseJson(const std::string& text, Json& out, std::string& error) {
    out = Json();
    Parser p(text);
    return p.Parse(out, error);
}

}  // namespace sui
