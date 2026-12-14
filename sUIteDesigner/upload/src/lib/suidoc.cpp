// .suiDoc reader, checks and canonical writer (see suidoc.h).
#include "suidoc.h"

#include "assets.h"
#include "luascan.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdlib>
#include <map>
#include <set>

namespace sui {
namespace {

// ---------------------------------------------------------------------------------------------------
// Reading
// ---------------------------------------------------------------------------------------------------

class DocReader {
public:
    DocReader(const Bytes& b, const Policy& p, Report& r) : rd_(b.data(), b.size()), p_(p), r_(r) {}

    bool Read(SdDoc& doc) {
        const Limits& L = p_.limits;
        const uint8_t* magic;
        if (!rd_.Take(8, magic) || std::string(reinterpret_cast<const char*>(magic), 8) != "SUITEDOC") {
            r_.Add("SUIDOC_MAGIC", Severity::Format, "not a sUIte Designer document");
            return false;
        }
        uint32_t count = 0;
        if (!rd_.U32(doc.version) || !rd_.U32(count)) return Truncated("header");
        if (!p_.versions.count(doc.version)) {
            r_.Add("SUIDOC_VERSION", Severity::Format, "format " + std::to_string(doc.version) + " is not accepted");
            return false;
        }
        if (count > L.maxObjects) return Limit("objects", count, L.maxObjects);
        if (static_cast<uint64_t>(count) * 64 > rd_.Left()) return Truncated("objects");   // 64 = smallest object
        doc.objects.resize(count);
        uint64_t totalPoints = 0;
        for (uint32_t i = 0; i < count; ++i) {
            SdObject& o = doc.objects[i];
            where_ = "object " + std::to_string(i);
            uint32_t n = 0;
            if (!rd_.U64(o.id) || !rd_.U32(o.type) || !rd_.U32(o.stroke) || !rd_.U32(o.fill) || !rd_.U8(o.filled) ||
                !rd_.U8(o.visible) || !rd_.U8(o.locked) || !Num(o.strokeWidth, false) || !rd_.I32(o.layer) ||
                !rd_.U64(o.parentId) || !rd_.U64(o.layerId) || !rd_.U32(n)) {
                return Truncated("object header");
            }
            if (n > L.maxPointsPerObject) return Limit("points in one object", n, L.maxPointsPerObject);
            totalPoints += n;
            if (totalPoints > L.maxTotalPoints) return Limit("points", totalPoints, L.maxTotalPoints);
            if (static_cast<uint64_t>(n) * 16 > rd_.Left()) return Truncated("points");
            o.points.resize(n);
            for (auto& pt : o.points) {
                if (!Num(pt.first, true) || !Num(pt.second, true)) return Truncated("points");
            }
            uint32_t dataSize = 0;
            if (!rd_.U32(dataSize)) return Truncated("object data");
            if (dataSize > L.maxObjectDataBytes) {
                r_.Add("SUIDOC_OBJECT_DATA", Severity::Policy,
                       "object carries " + std::to_string(dataSize) + " bytes of opaque data", where_);
                return false;
            }
            const uint8_t* data;
            if (!rd_.Take(dataSize, data)) return Truncated("object data");
            o.data.assign(data, data + dataSize);
            uint32_t nodes = 0;
            if (!rd_.U8(o.closed) || !rd_.U32(nodes)) return Truncated("path");
            if (nodes != n) {
                r_.Add("SUIDOC_STRUCTURE", Severity::Format, "node count differs from point count", where_);
                return false;
            }
            if (static_cast<uint64_t>(nodes) * 36 > rd_.Left()) return Truncated("nodes");
            o.nodes.resize(nodes);
            for (SdNode& nd : o.nodes) {
                if (!rd_.U32(nd.type) || !Num(nd.inX, true) || !Num(nd.inY, true) || !Num(nd.outX, true) ||
                    !Num(nd.outY, true)) {
                    return Truncated("nodes");
                }
            }
            if (doc.version >= 5) {
                uint32_t stops = 0;
                if (!rd_.U32(o.fillStyle) || !Num(o.fx1, true) || !Num(o.fy1, true) || !Num(o.fx2, true) ||
                    !Num(o.fy2, true) || !rd_.U32(stops)) {
                    return Truncated("fill");
                }
                if (stops > L.maxGradientStops) return Limit("gradient stops", stops, L.maxGradientStops);
                o.stops.resize(stops);
                for (SdStop& s : o.stops) {
                    if (!Num(s.offset, false) || !rd_.U32(s.color) || !Num(s.opacity, false)) return Truncated("gradient");
                }
            }
            if (doc.version >= 6 && !rd_.U32(o.lineCap)) return Truncated("line end");
        }
        uint32_t items = 0;
        where_ = "tree";
        if (!rd_.U32(items)) return Truncated("tree");
        if (items > L.maxTreeItems) return Limit("tree items", items, L.maxTreeItems);
        if (static_cast<uint64_t>(items) * 30 > rd_.Left()) return Truncated("tree");
        doc.tree.resize(items);
        for (uint32_t i = 0; i < items; ++i) {
            SdItem& it = doc.tree[i];
            where_ = "tree item " + std::to_string(i);
            if (!rd_.U64(it.id) || !rd_.U64(it.parent) || !rd_.U32(it.kind) || !rd_.U8(it.visible) ||
                !rd_.U8(it.locked)) {
                return Truncated("tree item");
            }
            if (!Text(it.name, L.maxNameChars) || !Text(it.type, L.maxNameChars)) return false;
            if (doc.version >= 6 && !Props(it.props, L.maxPropsPerItem)) return false;
        }
        if (doc.version >= 7 && !rd_.AtEnd()) {
            where_ = "document properties";
            if (!Props(doc.docProps, L.maxDocProps)) return false;
        }
        if (!rd_.AtEnd()) {
            r_.Add("SUIDOC_TRAILING_DATA", Severity::Malicious,
                   std::to_string(rd_.Left()) + " bytes after the end of the document");
            return false;
        }
        if (totalChars_ > L.maxTotalStringChars) {
            r_.Add("SUIDOC_LIMIT", Severity::Policy, "too much text in the document");
            return false;
        }
        return true;
    }

private:
    bool Truncated(const char* what) {
        r_.Add("SUIDOC_TRUNCATED", Severity::Format, std::string("the file ends inside the ") + what, where_);
        return false;
    }

    bool Limit(const char* what, uint64_t got, uint64_t max) {
        r_.Add("SUIDOC_LIMIT", Severity::Policy,
               std::to_string(got) + " " + what + " (most allowed " + std::to_string(max) + ")", where_);
        return false;
    }

    // A double; coordinates must be finite and within max_coordinate. -0 becomes 0 (canonical).
    bool Num(double& v, bool coordinate) {
        if (!rd_.F64(v)) return false;
        if (!std::isfinite(v) || (coordinate && std::fabs(v) > p_.limits.maxCoordinate) ||
            (!coordinate && std::fabs(v) > 1e9)) {
            if (!numberReported_) {
                r_.Add("SUIDOC_NUMBER", Severity::Policy, "a number is not finite or out of range", where_);
                numberReported_ = true;
            }
            v = 0;
        }
        if (v == 0) v = 0;   // turns -0.0 into +0.0
        return true;
    }

    // uint32 length + UTF-16LE, decoded to UTF-8.
    bool Text(std::string& out, uint64_t maxChars) {
        uint32_t len = 0;
        if (!rd_.U32(len)) return Truncated("text");
        if (len > maxChars) {
            r_.Add("SUIDOC_STRING_TOO_LONG", Severity::Policy,
                   "a text of " + std::to_string(len) + " UTF-16 units (most " + std::to_string(maxChars) + ")", where_);
            return false;
        }
        const uint8_t* p;
        if (!rd_.Take(static_cast<size_t>(len) * 2, p)) return Truncated("text");
        totalChars_ += len;
        out.clear();
        for (uint32_t i = 0; i < len; ++i) {
            uint32_t u = p[2 * i] | (p[2 * i + 1] << 8);
            if (u >= 0xD800 && u <= 0xDBFF && i + 1 < len) {
                uint32_t lo = p[2 * i + 2] | (p[2 * i + 3] << 8);
                if (lo >= 0xDC00 && lo <= 0xDFFF) {
                    AppendUtf8(out, 0x10000 + ((u - 0xD800) << 10) + (lo - 0xDC00));
                    ++i;
                    continue;
                }
            }
            if (u >= 0xD800 && u <= 0xDFFF) {
                r_.Add("SUIDOC_STRING_ENCODING", Severity::Policy, "a text holds a lone UTF-16 surrogate", where_);
                return false;
            }
            AppendUtf8(out, u);
        }
        return true;
    }

    bool Props(SdProps& props, uint64_t maxCount) {
        uint32_t n = 0;
        if (!rd_.U32(n)) return Truncated("properties");
        if (n > maxCount) return Limit("properties", n, maxCount);
        if (static_cast<uint64_t>(n) * 8 > rd_.Left()) return Truncated("properties");
        props.resize(n);
        for (auto& kv : props) {
            // A generous structural cap; the per-property limits are checked later with a precise reason.
            uint64_t valueMax = std::max<uint64_t>(p_.limits.maxValueChars, 1u << 20);
            if (!Text(kv.first, p_.limits.maxKeyChars) || !Text(kv.second, valueMax)) return false;
        }
        return true;
    }

    ByteReader rd_;
    const Policy& p_;
    Report& r_;
    std::string where_;
    uint64_t totalChars_ = 0;
    bool numberReported_ = false;
};

// ---------------------------------------------------------------------------------------------------
// Checks
// ---------------------------------------------------------------------------------------------------

bool AllDigits(const std::string& s, size_t maxLen) {
    if (s.empty() || s.size() > maxLen) return false;
    for (char c : s) {
        if (c < '0' || c > '9') return false;
    }
    return true;
}

std::vector<std::string> Split(const std::string& s, char sep) {
    std::vector<std::string> out;
    size_t b = 0;
    for (;;) {
        size_t e = s.find(sep, b);
        out.push_back(s.substr(b, e == std::string::npos ? std::string::npos : e - b));
        if (e == std::string::npos) break;
        b = e + 1;
    }
    return out;
}

// Decodes UTF-8 (already valid) into code points.
std::vector<uint32_t> CodePoints(const std::string& s) {
    std::vector<uint32_t> cps;
    for (size_t i = 0; i < s.size();) {
        unsigned char c = static_cast<unsigned char>(s[i]);
        uint32_t cp;
        size_t len;
        if (c < 0x80) { cp = c; len = 1; }
        else if ((c & 0xE0) == 0xC0) { cp = c & 0x1F; len = 2; }
        else if ((c & 0xF0) == 0xE0) { cp = c & 0x0F; len = 3; }
        else { cp = c & 0x07; len = 4; }
        for (size_t k = 1; k < len && i + k < s.size(); ++k) cp = (cp << 6) | (static_cast<unsigned char>(s[i + k]) & 0x3F);
        cps.push_back(cp);
        i += len;
    }
    return cps;
}

class Checker {
public:
    Checker(const SdDoc& d, const Policy& p, Report& r) : d_(d), p_(p), r_(r) {}

    void Run() {
        Objects();
        Tree();
        for (size_t i = 0; i < d_.tree.size() && !r_.Full(); ++i) ItemProps(i);
        for (const auto& kv : d_.docProps) {
            if (r_.Full()) break;
            auto it = p_.docProps.find(kv.first);
            std::string where = "document property " + Quote(kv.first);
            if (it == p_.docProps.end()) {
                r_.Add("SUIDOC_PROP_UNKNOWN", Severity::Policy, "unknown document property", where);
                continue;
            }
            Value(it->second, kv.first, kv.second, where);
        }
        if (codeLayers_ > p_.code.maxLayersWithCode) {
            r_.Add("CODE_TOO_LONG", Severity::Policy, std::to_string(codeLayers_) + " layers with custom code (most " +
                                                          std::to_string(p_.code.maxLayersWithCode) + ")");
        }
        if (codeBytes_ > p_.code.maxTotalBytes) {
            r_.Add("CODE_TOO_LONG", Severity::Policy, std::to_string(codeBytes_) + " bytes of custom code in total");
        }
    }

private:
    void Objects() {
        std::set<uint64_t> ids;
        const Limits& L = p_.limits;
        for (size_t i = 0; i < d_.objects.size() && !r_.Full(); ++i) {
            const SdObject& o = d_.objects[i];
            std::string where = "object " + std::to_string(i);
            if (o.id == 0 || !ids.insert(o.id).second) {
                r_.Add("SUIDOC_ID", Severity::Format, "object id is 0 or used twice", where);
            }
            if (!p_.objectTypes.count(o.type)) r_.Add("SUIDOC_VALUE", Severity::Policy, "unknown object type", where);
            if (o.filled > 1 || o.visible > 1 || o.locked > 1 || o.closed > 1) {
                r_.Add("SUIDOC_FLAG", Severity::Policy, "a yes/no byte is not 0 or 1", where);
            }
            if (!(o.strokeWidth >= 0 && o.strokeWidth <= L.maxStrokeWidth)) {
                r_.Add("SUIDOC_NUMBER", Severity::Policy, "line width out of range", where);
            }
            size_t minPts = (o.type >= 2 && o.type <= 5) ? 2 : 1;
            if (o.points.size() < minPts) r_.Add("SUIDOC_STRUCTURE", Severity::Format, "too few points", where);
            for (const SdNode& n : o.nodes) {
                if (!p_.pointTypes.count(n.type)) {
                    r_.Add("SUIDOC_VALUE", Severity::Policy, "unknown point type", where);
                    break;
                }
            }
            if (d_.version >= 5) {
                if (!p_.fillStyles.count(o.fillStyle)) r_.Add("SUIDOC_VALUE", Severity::Policy, "unknown fill style", where);
                for (const SdStop& s : o.stops) {
                    if (!(s.offset >= 0 && s.offset <= 1 && s.opacity >= 0 && s.opacity <= 1)) {
                        r_.Add("SUIDOC_NUMBER", Severity::Policy, "gradient stop out of range", where);
                        break;
                    }
                }
            }
            if (d_.version >= 6 && !p_.lineCaps.count(o.lineCap)) {
                r_.Add("SUIDOC_VALUE", Severity::Policy, "unknown line end", where);
            }
        }
    }

    void Tree() {
        const Limits& L = p_.limits;
        std::map<uint64_t, size_t> byId;
        for (size_t i = 0; i < d_.tree.size(); ++i) {
            const SdItem& it = d_.tree[i];
            if (it.id == 0 || !byId.emplace(it.id, i).second) {
                r_.Add("SUIDOC_ID", Severity::Format, "tree id is 0 or used twice", "tree item " + std::to_string(i));
            }
        }
        auto isParent = [&](uint64_t id) {
            auto f = byId.find(id);
            return f != byId.end() && p_.parentKinds.count(d_.tree[f->second].kind) > 0;
        };
        for (size_t i = 0; i < d_.tree.size() && !r_.Full(); ++i) {
            const SdItem& it = d_.tree[i];
            std::string where = "tree item " + std::to_string(i);
            bool parentKind = p_.parentKinds.count(it.kind) > 0;
            bool layerKind = p_.layerKinds.count(it.kind) > 0;
            if (!parentKind && !layerKind) {
                r_.Add("SUIDOC_TREE_KIND", Severity::Policy, "unknown tree item kind " + std::to_string(it.kind), where);
                continue;
            }
            if (it.visible > 1 || it.locked > 1) r_.Add("SUIDOC_FLAG", Severity::Policy, "a yes/no byte is not 0 or 1", where);
            const auto& types = parentKind ? p_.parentTypes : p_.layerTypes;
            if (!types.count(it.type)) {
                r_.Add("SUIDOC_TYPE_UNKNOWN", Severity::Policy, "unknown frame or layer type \"" + Quote(it.type) + "\"", where);
            }
            Text(it.name, L.maxNameChars, where + " name");
            if (layerKind) {
                if (!isParent(it.parent)) r_.Add("SUIDOC_TREE_REF", Severity::Format, "a layer must be inside a parent", where);
                continue;
            }
            if (it.parent == 0) continue;
            if (d_.version < p_.nestedParentsMinVersion || !isParent(it.parent)) {
                r_.Add("SUIDOC_TREE_REF", Severity::Format, "a parent inside something that can't hold it", where);
                continue;
            }
            // Walk up: depth limit and cycles.
            uint64_t cur = it.parent;
            uint64_t depth = 1;
            std::set<uint64_t> seen = {it.id};
            while (cur != 0) {
                if (!seen.insert(cur).second) {
                    r_.Add("SUIDOC_TREE_CYCLE", Severity::Malicious, "parents form a loop", where);
                    break;
                }
                if (++depth > L.maxParentDepth) {
                    r_.Add("SUIDOC_TREE_DEPTH", Severity::Policy,
                           "parents nested deeper than " + std::to_string(L.maxParentDepth), where);
                    break;
                }
                auto f = byId.find(cur);
                if (f == byId.end()) break;
                cur = d_.tree[f->second].parent;
            }
        }
        for (size_t i = 0; i < d_.objects.size() && !r_.Full(); ++i) {
            const SdObject& o = d_.objects[i];
            auto f = byId.find(o.layerId);
            if (f == byId.end() || !p_.layerKinds.count(d_.tree[f->second].kind) ||
                d_.tree[f->second].parent != o.parentId) {
                r_.Add("SUIDOC_TREE_REF", Severity::Format, "shape is not in a layer of its parent",
                       "object " + std::to_string(i));
            }
        }
    }

    unsigned ScopeOf(uint32_t kind) const {
        if (p_.parentKinds.count(kind)) return kScopeParent;
        auto f = p_.layerKinds.find(kind);
        return f == p_.layerKinds.end() ? 0 : f->second;
    }

    void ItemProps(size_t index) {
        const SdItem& it = d_.tree[index];
        std::set<std::string> keys;
        unsigned scope = ScopeOf(it.kind);
        for (const auto& kv : it.props) {
            std::string where = "tree item " + std::to_string(index) + " prop " + Quote(kv.first);
            if (!keys.insert(kv.first).second) {
                r_.Add("SUIDOC_PROP_DUPLICATE", Severity::Malicious, "the same property twice", where);
                continue;
            }
            auto spec = p_.props.find(kv.first);
            if (spec == p_.props.end()) {
                if (p_.rejectUnknownProps) r_.Add("SUIDOC_PROP_UNKNOWN", Severity::Policy, "unknown property", where);
                continue;
            }
            if (spec->second.scopes && !(spec->second.scopes & scope)) {
                r_.Add("SUIDOC_PROP_SCOPE", Severity::Policy, "property not allowed on this kind of item", where);
                continue;
            }
            Value(spec->second, kv.first, kv.second, where);
        }
    }

    bool Text(const std::string& s, uint64_t maxChars, const std::string& where) {
        return CheckTextRules(s, maxChars, p_, r_, where);
    }

    void Bad(const std::string& key, const std::string& value, const std::string& where, const std::string& why) {
        r_.Add("SUIDOC_PROP_VALUE", Severity::Policy, why + " (" + key + " = \"" + Quote(value) + "\")", where);
    }

    void Value(const PropSpec& s, const std::string& key, const std::string& v, const std::string& where) {
        if (s.type == "code") {
            if (v.empty()) return;
            ++codeLayers_;
            codeBytes_ += v.size();
            ScanLuaCode(v, p_.code, r_, where);
            return;
        }
        uint64_t max = s.type == "template" || s.type == "options" || s.type == "string" ? s.maxChars
                                                                                        : p_.limits.maxValueChars;
        if (s.type == "options") {
            // "value=Label|value=Label": '|' is the separator here, so the text rules apply to each part.
            if (v.size() > max) {
                r_.Add("SUIDOC_STRING_TOO_LONG", Severity::Policy, "choices list too long", where);
                return;
            }
            for (const std::string& part : Split(v, '|')) {
                if (!Text(part, max, where)) return;
            }
        } else if (!Text(v, max, where)) {
            return;
        }
        if (v.empty()) return;   // an empty value means "default" for every property
        const std::string& t = s.type;
        if (t == "enum") {
            if (!s.values.count(v)) Bad(key, v, where, "not one of the allowed values");
        } else if (t == "enum_prefixed") {
            if (s.values.count(v)) return;
            for (const std::string& pre : s.prefixes) {
                if (v.size() > pre.size() && v.compare(0, pre.size(), pre) == 0 && v.size() - pre.size() <= 64) return;
            }
            Bad(key, v, where, "not one of the allowed values");
        } else if (t == "number" || t == "integer") {
            size_t i = 0;
            bool neg = v[0] == '-' && t == "number";
            if (neg) ++i;
            size_t digits = 0, frac = 0;
            while (i < v.size() && v[i] >= '0' && v[i] <= '9') { ++i; ++digits; }
            if (t == "number" && i < v.size() && v[i] == '.') {
                ++i;
                while (i < v.size() && v[i] >= '0' && v[i] <= '9') { ++i; ++frac; }
                if (frac == 0) digits = 0;
            }
            if (i != v.size() || digits == 0 || digits > 9 || frac > 9) {
                Bad(key, v, where, t == "integer" ? "not a whole number" : "not a plain decimal number");
                return;
            }
            double d = std::strtod(v.c_str(), nullptr);
            if ((s.hasMin && d < s.min) || (s.hasMax && d > s.max)) Bad(key, v, where, "out of range");
        } else if (t == "bool") {
            if (v != "0" && v != "1") Bad(key, v, where, "not 0 or 1");
        } else if (t == "color") {
            bool ok = v.size() == 7 && v[0] == '#';
            for (size_t i = 1; ok && i < 7; ++i) ok = std::isxdigit(static_cast<unsigned char>(v[i])) != 0;
            if (!ok) Bad(key, v, where, "not a #RRGGBB colour");
        } else if (t == "string") {
            if (s.charset == "name") {
                for (char c : v) {
                    bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
                              c == '.' || c == '_' || c == '-' || c == ':' || c == ' ' ||
                              // page names (tab/page binds) are shown to people: "Buffs & Debuffs", "Micro Menu, Bags"
                              c == '&' || c == ',' || c == '/' || c == '(' || c == ')' || c == '+' || c == '\'';
                    if (!ok) { Bad(key, v, where, "has characters a key or name can't have"); return; }
                }
            }
        } else if (t == "token") {
            if (!p_.textTokens.count(v) && p_.rejectUnknownTokens) {
                r_.Add("SUIDOC_TEXT_TOKEN", Severity::Policy, "unknown text source \"" + Quote(v) + "\"", where);
            }
        } else if (t == "template") {
            uint64_t tokens = 0;
            for (size_t i = 0; i < v.size(); ++i) {
                if (v[i] != '{') continue;
                size_t e = v.find('}', i + 1);
                size_t nested = v.find('{', i + 1);
                if (e == std::string::npos || (nested != std::string::npos && nested < e)) {
                    Bad(key, v, where, "unbalanced { }");
                    return;
                }
                std::string tok = v.substr(i + 1, e - i - 1);
                if (++tokens > p_.limits.maxTextTokens) { Bad(key, v, where, "too many {tokens}"); return; }
                if (p_.rejectUnknownTokens && !p_.textTokens.count(tok)) {
                    r_.Add("SUIDOC_TEXT_TOKEN", Severity::Policy, "unknown text source {" + Quote(tok) + "}", where);
                    return;
                }
                i = e;
            }
        } else if (t == "idlist") {
            std::vector<std::string> parts = Split(v, ';');
            if (parts.size() > s.maxItems + 1) { Bad(key, v, where, "too many ids"); return; }
            for (size_t i = 0; i < parts.size(); ++i) {
                bool lastEmpty = parts[i].empty() && i + 1 == parts.size();
                if (!lastEmpty && !AllDigits(parts[i], 20)) { Bad(key, v, where, "not a ;-separated list of ids"); return; }
            }
        } else if (t == "idref") {
            if (!AllDigits(v, 20)) Bad(key, v, where, "not an id");
        } else if (t == "catalog_list" || t == "framelist") {
            std::vector<std::string> parts = Split(v, ';');
            if (parts.size() > 256) { Bad(key, v, where, "too many entries"); return; }
            for (size_t i = 0; i < parts.size(); ++i) {
                if (parts[i].empty() && i + 1 == parts.size()) continue;
                if (!s.values.count(parts[i])) { Bad(key, v, where, "\"" + Quote(parts[i]) + "\" is not allowed"); return; }
            }
        } else if (t == "options") {
            for (const std::string& part : Split(v, '|')) {
                size_t eq = part.find('=');
                if (eq == std::string::npos || eq == 0) { Bad(key, v, where, "choices must be value=Label|value=Label"); return; }
                for (size_t i = 0; i < eq; ++i) {
                    char c = part[i];
                    bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' ||
                              c == '_' || c == '-';
                    if (!ok) { Bad(key, v, where, "a choice value has odd characters"); return; }
                }
            }
        } else if (t == "margin") {
            std::vector<std::string> parts = Split(v, ',');
            if (parts.size() != 1 && parts.size() != 4) { Bad(key, v, where, "not N or L,T,R,B"); return; }
            for (const std::string& part : parts) {
                if (!AllDigits(part, 4)) { Bad(key, v, where, "not N or L,T,R,B"); return; }
            }
        } else if (t == "aspect") {
            size_t c = v.find(':');
            if (c == std::string::npos || !AllDigits(v.substr(0, c), 3) || !AllDigits(v.substr(c + 1), 3)) {
                Bad(key, v, where, "not W:H");
            }
        } else {
            Bad(key, v, where, "property type not handled");
        }
    }

    const SdDoc& d_;
    const Policy& p_;
    Report& r_;
    uint64_t codeLayers_ = 0, codeBytes_ = 0;
};

// ---------------------------------------------------------------------------------------------------
// Writing
// ---------------------------------------------------------------------------------------------------

void PutText(Bytes& b, const std::string& utf8) {
    std::vector<uint16_t> units;
    for (uint32_t cp : CodePoints(utf8)) {
        if (cp >= 0x10000) {
            cp -= 0x10000;
            units.push_back(static_cast<uint16_t>(0xD800 + (cp >> 10)));
            units.push_back(static_cast<uint16_t>(0xDC00 + (cp & 0x3FF)));
        } else {
            units.push_back(static_cast<uint16_t>(cp));
        }
    }
    PutU32(b, static_cast<uint32_t>(units.size()));
    for (uint16_t u : units) PutU16(b, u);
}

void PutProps(Bytes& b, const SdProps& props) {
    PutU32(b, static_cast<uint32_t>(props.size()));
    for (const auto& kv : props) {
        PutText(b, kv.first);
        PutText(b, kv.second);
    }
}

}  // namespace

// The text rules every user string follows (see assets.h).
bool CheckTextRules(const std::string& s, uint64_t maxChars, const Policy& p_, Report& r_,
                const std::string& where) {
    std::vector<uint32_t> cps = CodePoints(s);
    if (cps.size() > maxChars) {
        r_.Add("SUIDOC_STRING_TOO_LONG", Severity::Policy, std::to_string(cps.size()) + " characters (most " +
                                                                std::to_string(maxChars) + ")", where);
        return false;
    }
    for (size_t i = 0; i < cps.size(); ++i) {
        uint32_t c = cps[i];
        bool bad = c < 0x20 || (c >= 0x7F && c <= 0x9F) || c == 0xFFFE || c == 0xFFFF;
        bool bidi = c == 0x061C || c == 0x200E || c == 0x200F || (c >= 0x202A && c <= 0x202E) ||
                    (c >= 0x2066 && c <= 0x2069) || c == 0xFEFF || (c >= 0xFFF9 && c <= 0xFFFB) ||
                    (c >= 0xE0000 && c <= 0xE007F);
        if (bad || (bidi && p_.forbidBidi)) {
            r_.Add("SUIDOC_STRING_CHARS", Severity::Policy, "a control or direction-changing character", where);
            return false;
        }
        if (c == '|' && i + 1 < cps.size()) {
            uint32_t n = cps[i + 1];
            if (n == '|') { ++i; continue; }
            if (n < 0x80 && p_.wowEscapes.find(static_cast<char>(n)) != std::string::npos) {
                r_.Add("SUIDOC_STRING_ESCAPE", Severity::Malicious,
                       "a WoW escape sequence (|" + std::string(1, static_cast<char>(n)) + ") in a text", where);
                return false;
            }
        }
    }
    return true;
}

bool ReadSuiDoc(const Bytes& bytes, const Policy& policy, SdDoc& doc, Report& report) {
    doc = SdDoc();
    if (bytes.size() > policy.limits.maxSuidocBytes) {
        report.Add("SUIDOC_TOO_LARGE", Severity::Policy, std::to_string(bytes.size()) + " bytes (most " +
                                                             std::to_string(policy.limits.maxSuidocBytes) + ")");
        return false;
    }
    DocReader r(bytes, policy, report);
    return r.Read(doc);
}

void CheckSuiDoc(const SdDoc& doc, const Policy& policy, Report& report) {
    Checker c(doc, policy, report);
    c.Run();
}

Bytes WriteSuiDoc(const SdDoc& d) {
    Bytes b;
    const char* magic = "SUITEDOC";
    b.insert(b.end(), magic, magic + 8);
    PutU32(b, d.version);
    PutU32(b, static_cast<uint32_t>(d.objects.size()));
    for (const SdObject& o : d.objects) {
        PutU64(b, o.id);
        PutU32(b, o.type);
        PutU32(b, o.stroke);
        PutU32(b, o.fill);
        b.push_back(o.filled);
        b.push_back(o.visible);
        b.push_back(o.locked);
        PutF64(b, o.strokeWidth);
        PutU32(b, static_cast<uint32_t>(o.layer));
        PutU64(b, o.parentId);
        PutU64(b, o.layerId);
        PutU32(b, static_cast<uint32_t>(o.points.size()));
        for (const auto& p : o.points) {
            PutF64(b, p.first);
            PutF64(b, p.second);
        }
        PutU32(b, static_cast<uint32_t>(o.data.size()));
        b.insert(b.end(), o.data.begin(), o.data.end());
        b.push_back(o.closed);
        PutU32(b, static_cast<uint32_t>(o.nodes.size()));
        for (const SdNode& n : o.nodes) {
            PutU32(b, n.type);
            PutF64(b, n.inX);
            PutF64(b, n.inY);
            PutF64(b, n.outX);
            PutF64(b, n.outY);
        }
        if (d.version >= 5) {
            PutU32(b, o.fillStyle);
            PutF64(b, o.fx1);
            PutF64(b, o.fy1);
            PutF64(b, o.fx2);
            PutF64(b, o.fy2);
            PutU32(b, static_cast<uint32_t>(o.stops.size()));
            for (const SdStop& s : o.stops) {
                PutF64(b, s.offset);
                PutU32(b, s.color);
                PutF64(b, s.opacity);
            }
        }
        if (d.version >= 6) PutU32(b, o.lineCap);
    }
    PutU32(b, static_cast<uint32_t>(d.tree.size()));
    for (const SdItem& it : d.tree) {
        PutU64(b, it.id);
        PutU64(b, it.parent);
        PutU32(b, it.kind);
        b.push_back(it.visible);
        b.push_back(it.locked);
        PutText(b, it.name);
        PutText(b, it.type);
        if (d.version >= 6) PutProps(b, it.props);
    }
    if (d.version >= 7) PutProps(b, d.docProps);
    return b;
}

}  // namespace sui
