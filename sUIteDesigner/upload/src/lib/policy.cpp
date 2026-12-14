// Loads the upload policy (fail closed: anything missing is an error).
#include "policy.h"

#include "common.h"
#include "json.h"
#include "sha512.h"

#include <cmath>
#include <cstdlib>

namespace sui {
namespace {

struct Loader {
    std::string error;

    const Json* Need(const Json& j, const std::string& key, Json::Type type, const std::string& where) {
        const Json* v = j.Get(key);
        if (!v || v->type != type) {
            if (error.empty()) error = "policy: missing or wrong type: " + where + "." + key;
            return nullptr;
        }
        return v;
    }

    uint64_t U(const Json& j, const std::string& key, const std::string& where) {
        const Json* v = Need(j, key, Json::Number, where);
        if (!v) return 0;
        if (v->num < 0 || v->num > 1e15 || std::floor(v->num) != v->num) {
            if (error.empty()) error = "policy: not a whole number: " + where + "." + key;
            return 0;
        }
        return static_cast<uint64_t>(v->num);
    }

    double D(const Json& j, const std::string& key, const std::string& where) {
        const Json* v = Need(j, key, Json::Number, where);
        return v ? v->num : 0;
    }

    bool B(const Json& j, const std::string& key, const std::string& where) {
        const Json* v = Need(j, key, Json::Bool, where);
        return v ? v->b : false;
    }

    std::string S(const Json& j, const std::string& key, const std::string& where) {
        const Json* v = Need(j, key, Json::String, where);
        return v ? v->str : std::string();
    }

    std::set<std::string> StrSet(const Json& j, const std::string& key, const std::string& where) {
        std::set<std::string> out;
        const Json* v = Need(j, key, Json::Array, where);
        if (!v) return out;
        for (const Json& e : v->arr) {
            if (e.type != Json::String) {
                if (error.empty()) error = "policy: non-string in " + where + "." + key;
                continue;
            }
            out.insert(e.str);
        }
        return out;
    }

    std::set<uint32_t> NumSet(const Json& j, const std::string& key, const std::string& where) {
        std::set<uint32_t> out;
        const Json* v = Need(j, key, Json::Array, where);
        if (!v) return out;
        for (const Json& e : v->arr) {
            if (e.type != Json::Number || e.num < 0 || e.num > 4294967295.0) {
                if (error.empty()) error = "policy: bad number in " + where + "." + key;
                continue;
            }
            out.insert(static_cast<uint32_t>(e.num));
        }
        return out;
    }

    unsigned Scopes(const Json& spec) {
        unsigned bits = 0;
        const Json* v = spec.Get("scopes");
        if (!v || v->type != Json::Array) return 0;
        for (const Json& e : v->arr) {
            if (e.str == "parent") bits |= kScopeParent;
            else if (e.str == "visual") bits |= kScopeVisual;
            else if (e.str == "action") bits |= kScopeAction;
        }
        return bits;
    }

    void Props(const Json& j, std::map<std::string, PropSpec>& out, const std::string& where) {
        if (j.type != Json::Object) {
            if (error.empty()) error = "policy: " + where + " is not an object";
            return;
        }
        static const std::set<std::string> known = {
            "enum", "enum_prefixed", "number", "integer", "bool", "color", "string", "token", "template", "code",
            "idlist", "idref", "catalog_list", "options", "margin", "framelist", "aspect"};
        for (const auto& kv : j.obj) {
            const Json& s = kv.second;
            PropSpec p;
            p.type = S(s, "type", where + "." + kv.first);
            if (!known.count(p.type)) {
                if (error.empty()) error = "policy: unknown prop type '" + p.type + "' for " + kv.first;
                continue;
            }
            for (const std::string& v : s.StrList("values")) p.values.insert(v);
            p.prefixes = s.StrList("prefixes");
            if (const Json* m = s.Get("min")) { p.hasMin = m->type == Json::Number; p.min = m->num; }
            if (const Json* m = s.Get("max")) { p.hasMax = m->type == Json::Number; p.max = m->num; }
            p.maxChars = static_cast<size_t>(s.Num("max_chars", 256));
            p.maxItems = static_cast<size_t>(s.Num("max_items", 512));
            p.charset = s.Str("charset", "");
            p.scopes = Scopes(s);
            out[kv.first] = std::move(p);
        }
    }
};

}  // namespace

bool ParsePolicy(const std::string& text, Policy& p, std::string& error) {
    p = Policy();
    Json j;
    if (!ParseJson(text, j, error)) {
        error = "policy: " + error;
        return false;
    }
    Loader L;
    if (L.U(j, "schema", "") != 1 && L.error.empty()) L.error = "policy: unsupported schema (this tool reads 1)";
    p.version = L.S(j, "policy_version", "");

    if (const Json* f = L.Need(j, "format", Json::Object, "")) {
        if (L.S(*f, "magic", "format") != "SUITEDOC" && L.error.empty()) L.error = "policy: format.magic";
        p.versions = L.NumSet(*f, "versions", "format");
        p.objectTypes = L.NumSet(*f, "object_types", "format");
        p.pointTypes = L.NumSet(*f, "point_types", "format");
        p.lineCaps = L.NumSet(*f, "line_caps", "format");
        p.fillStyles = L.NumSet(*f, "fill_styles", "format");
        p.parentKinds = L.NumSet(*f, "parent_kinds", "format");
        p.nestedParentsMinVersion = static_cast<uint32_t>(L.U(*f, "nested_parents_min_version", "format"));
        if (const Json* lk = L.Need(*f, "layer_kinds", Json::Object, "format")) {
            for (const auto& kv : lk->obj) {
                unsigned bit = kv.second.str == "visual" ? kScopeVisual : kv.second.str == "action" ? kScopeAction : 0;
                bool digits = !kv.first.empty() && kv.first.size() < 6 &&
                              kv.first.find_first_not_of("0123456789") == std::string::npos;
                if (!bit || !digits) { if (L.error.empty()) L.error = "policy: format.layer_kinds"; continue; }
                p.layerKinds[static_cast<uint32_t>(std::strtoul(kv.first.c_str(), nullptr, 10))] = bit;
            }
        }
    }
    if (const Json* l = L.Need(j, "limits", Json::Object, "")) {
        Limits& m = p.limits;
        m.maxUploadBytes = L.U(*l, "max_upload_bytes", "limits");
        m.maxSuidocBytes = L.U(*l, "max_suidoc_bytes", "limits");
        m.maxObjects = L.U(*l, "max_objects", "limits");
        m.maxPointsPerObject = L.U(*l, "max_points_per_object", "limits");
        m.maxTotalPoints = L.U(*l, "max_total_points", "limits");
        m.maxGradientStops = L.U(*l, "max_gradient_stops", "limits");
        m.maxObjectDataBytes = L.U(*l, "max_object_data_bytes", "limits");
        m.maxCoordinate = L.D(*l, "max_coordinate", "limits");
        m.maxStrokeWidth = L.D(*l, "max_stroke_width", "limits");
        m.maxTreeItems = L.U(*l, "max_tree_items", "limits");
        m.maxParentDepth = L.U(*l, "max_parent_depth", "limits");
        m.maxPropsPerItem = L.U(*l, "max_props_per_item", "limits");
        m.maxDocProps = L.U(*l, "max_doc_props", "limits");
        m.maxNameChars = L.U(*l, "max_name_chars", "limits");
        m.maxKeyChars = L.U(*l, "max_key_chars", "limits");
        m.maxValueChars = L.U(*l, "max_value_chars", "limits");
        m.maxTotalStringChars = L.U(*l, "max_total_string_chars", "limits");
        m.maxTextTokens = L.U(*l, "max_text_tokens", "limits");
    }
    if (const Json* c = L.Need(j, "component_types", Json::Object, "")) {
        p.parentTypes = L.StrSet(*c, "parent", "component_types");
        p.layerTypes = L.StrSet(*c, "layer", "component_types");
    }
    p.rejectUnknownProps = L.S(j, "unknown_props", "") != "allow";
    if (const Json* pr = L.Need(j, "props", Json::Object, "")) L.Props(*pr, p.props, "props");
    if (const Json* dp = L.Need(j, "doc_props", Json::Object, "")) L.Props(*dp, p.docProps, "doc_props");
    p.textTokens = L.StrSet(j, "text_tokens", "");
    p.rejectUnknownTokens = L.S(j, "unknown_text_tokens", "") != "allow";
    if (const Json* s = L.Need(j, "strings", Json::Object, "")) {
        p.wowEscapes = L.S(*s, "forbid_wow_escapes", "strings");
        p.forbidBidi = L.B(*s, "forbid_bidi_controls", "strings");
    }
    if (const Json* c = L.Need(j, "custom_code", Json::Object, "")) {
        CodePolicy& k = p.code;
        k.allowed = L.B(*c, "allowed", "custom_code");
        k.maxBytes = L.U(*c, "max_bytes", "custom_code");
        k.maxTotalBytes = L.U(*c, "max_total_bytes", "custom_code");
        k.maxLayersWithCode = L.U(*c, "max_layers_with_code", "custom_code");
        k.maxLines = L.U(*c, "max_lines", "custom_code");
        k.maxLineChars = L.U(*c, "max_line_chars", "custom_code");
        k.maxStringLiteralBytes = L.U(*c, "max_string_literal_bytes", "custom_code");
        k.maxLongBracketLevel = L.U(*c, "max_long_bracket_level", "custom_code");
        k.maxNesting = L.U(*c, "max_nesting", "custom_code");
        k.maxTokens = L.U(*c, "max_tokens", "custom_code");
        k.rejectEndlessLoops = L.B(*c, "reject_endless_loops", "custom_code");
        k.sandboxGlobals = L.StrSet(*c, "sandbox_globals", "custom_code");
        k.deniedNames = L.StrSet(*c, "denied_names", "custom_code");
        k.deniedFields = L.StrSet(*c, "denied_fields", "custom_code");
        for (const auto& s : L.StrSet(*c, "denied_field_substrings", "custom_code")) k.deniedFieldSubstrings.push_back(s);
        for (const auto& s : L.StrSet(*c, "denied_text", "custom_code")) k.deniedText.push_back(s);
        k.deniedStringEscapes = L.S(*c, "denied_string_escapes", "custom_code");
    }
    if (const Json* k = L.Need(j, "pack", Json::Object, "")) {
        PackPolicy& m = p.pack;
        m.maxDepth = L.U(*k, "max_depth", "pack");
        m.maxEntries = L.U(*k, "max_entries", "pack");
        m.maxEntryBytes = L.U(*k, "max_entry_bytes", "pack");
        m.maxTotalBytes = L.U(*k, "max_total_bytes", "pack");
        m.maxRatio = L.U(*k, "max_ratio", "pack");
        m.maxNameChars = L.U(*k, "max_name_chars", "pack");
        m.maxCommentBytes = L.U(*k, "max_comment_bytes", "pack");
        m.required = k->StrList("required");
        if (const Json* e = L.Need(*k, "entries", Json::Array, "pack")) {
            for (const Json& r : e->arr) {
                PackEntryRule rule;
                rule.name = r.Str("name");
                rule.suffix = r.Str("suffix");
                rule.type = L.S(r, "type", "pack.entries");
                rule.max = static_cast<uint64_t>(r.Num("max", 1));
                if (rule.name.empty() == rule.suffix.empty() && L.error.empty()) {
                    L.error = "policy: pack.entries needs exactly one of name and suffix";
                }
                m.entries.push_back(rule);
            }
        }
    }
    if (const Json* g = L.Need(j, "png", Json::Object, "")) {
        p.png.maxWidth = L.U(*g, "max_width", "png");
        p.png.maxHeight = L.U(*g, "max_height", "png");
        p.png.maxChunks = L.U(*g, "max_chunks", "png");
        p.png.keepChunks = L.StrSet(*g, "keep_chunks", "png");
    }
    if (const Json* i = L.Need(j, "info", Json::Object, "")) {
        p.info.keys = i->StrList("keys");
        p.info.maxBytes = L.U(*i, "max_bytes", "info");
        p.info.maxValueChars = L.U(*i, "max_value_chars", "info");
    }
    if (!L.error.empty()) {
        error = L.error;
        return false;
    }
    if (p.versions.empty() || p.props.empty() || p.limits.maxUploadBytes == 0) {
        error = "policy: empty allowlists or limits";
        return false;
    }
    std::vector<uint8_t> bytes(text.begin(), text.end());
    p.sha512 = Sha512Hex(bytes);
    return true;
}

bool LoadPolicy(const std::string& path, Policy& policy, std::string& error) {
    Bytes b;
    if (!ReadFileLimited(path, 16u << 20, b, error)) return false;
    return ParsePolicy(std::string(b.begin(), b.end()), policy, error);
}

}  // namespace sui
