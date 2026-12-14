# sUIte upload policy generator.
#
# Writes upload/policy/suidoc_policy.json: the allowlists the upload validator (suivalidate) checks a
# .suiDoc or a pack zip against. Everything that can come from the designer's own data does:
#   - property keys, value types, ranges and choices: objects/ui/panels/options/*.sui (the option rows)
#   - catalogues: objects/data/*.txt (frame types, bar and text sources, setting keys, settings sections)
#   - the custom-code allowlist and denylist: AddOns/sUIte/Sandbox.lua (SAFE_GLOBALS, env.X = ...,
#     BLOCKED_NAMES, BLOCKED_METHODS, BLOCKED_TEXT)
#   - "learned" keys and values: every .suiDoc under presets/ (trusted, made in this repo). Anything learned
#     that the rows don't describe is listed on stdout so a person can look at it.
# The small HAND table below holds what no data file says (keys without an option row, scaled sliders,
# value shapes like "L,T,R,B"). New props with an option row need no change here: run the script again.
#
# Run:  python -I upload/policy/make_policy.py            (from the sUIteDesigner folder, or pass --root)
#       python -I upload/policy/make_policy.py --check    (exit 1 if the policy file is out of date)
# The output is deterministic; policy_version is a hash of the content, so any change gives a new version.
import argparse, glob, hashlib, json, os, re, struct, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SCHEMA = 1

# ---------------------------------------------------------------------------------------------------------
# Hand-maintained facts (keep short; prefer data files).
# ---------------------------------------------------------------------------------------------------------
UNITS = ["player", "target", "targettarget", "focus", "focustarget", "pet", "party1", "party2", "party3",
         "party4", "raid", "boss1", "boss2", "boss3", "boss4", "boss5", "arena1", "arena2", "arena3", "arena4",
         "arena5", "mouseover", "vehicle"]
PACK_KINDS = ["UI", "UF Pack", "Action Bar Pack", "Widget Pack", "Window Pack", "Map Pack", "Chat Pack",
              "Bag Pack", "Other"]
HAND = {
    # keys without an option row (docs/props_v6.md)
    "element.insert": {"type": "enum", "values": ["parent", "layers"], "scopes": ["parent"]},
    "unit": {"type": "enum", "values": UNITS, "scopes": ["parent"]},
    "group.count": {"type": "integer", "min": 1, "max": 40, "scopes": ["parent"]},
    "actionbar.count": {"type": "integer", "min": 0, "max": 12, "scopes": ["parent"]},
    "map.shape": {"type": "enum", "values": ["square", "circle", "rounded", "custom"], "scopes": ["visual", "action"]},
    "shape.style": {"type": "enum", "values": [], "scopes": ["visual", "action"]},   # learned from presets
    "text.source": {"type": "token", "scopes": ["visual"]},
    "text.value": {"type": "template", "max_chars": 1024, "scopes": ["visual"]},
    "code": {"type": "code", "scopes": ["visual", "action"]},
    # sUIte 0.6 (contract §5): group parents and their pack kind; bar colour mode; layer collapse
    "pack.kind": {"type": "enum", "values": PACK_KINDS, "scopes": ["parent"]},
    "bar.color": {"type": "enum", "values": ["auto", "static"], "scopes": ["action"]},
    "collapse": {"type": "enum", "values": ["none", "nostance", "nopet", "empty"], "scopes": ["visual", "action"]},
    # value shapes the option rows can't express
    "style.margin": {"type": "margin"},
    "stack.level": {"type": "integer", "min": 1, "max": 1000},
    "settings.links": {"type": "idlist", "max_items": 512},
    "settings.sections": {"type": "catalog_list", "catalog": "settings_sections"},
    "button.open": {"type": "idref"},
    "button.action": {"type": "enum_prefixed", "prefixes": ["open:", "profile:"]},
    "button.profile": {"type": "string", "max_chars": 64},
    "control.options": {"type": "options", "max_chars": 4096},
    "control.bind": {"type": "string", "max_chars": 128, "charset": "name"},
    "control.page": {"type": "string", "max_chars": 64},
    "skin.frame": {"type": "framelist"},   # only Blizzard frames the dropdown offers (see docs)
    "text.size": {"type": "number", "min": 6, "max": 200},
    "meter.mode": {"extra_values": ["threat"]},
}
# Shapes catalogue (property_shape_kind.sui uses catalog=shapes, which is built into the designer).
SHAPES = ["rect", "square", "oval", "circle", "rounded", "squircle", "recle", "star", "circlesquare.dr",
          "circlesquare.dl", "circlesquare.ul", "circlesquare.ur"]
DOC_PROPS = {
    "screen.res": {"type": "enum", "values": ["480", "720", "1080", "1440", "2160", "4320", "8640"]},
    "screen.aspect": {"type": "aspect"},
    "screen.width": {"type": "integer", "min": 16, "max": 65536},
    "screen.height": {"type": "integer", "min": 16, "max": 65536},
}
EXTRA_DENIED_NAMES = ["collectgarbage", "newproxy", "gcinfo", "coroutine", "module", "package", "loadfile",
                      "getmetatable", "rawequal", "rawlen", "setfenv", "getfenv"]
EXTRA_DENIED_FIELDS = ["dump", "loadstring", "RunScript", "SetBinding", "Click"]
LIMITS = {
    "max_upload_bytes": 8 * 1024 * 1024,
    "max_suidoc_bytes": 4 * 1024 * 1024,
    "max_objects": 20000,
    "max_points_per_object": 4096,
    "max_total_points": 400000,
    "max_gradient_stops": 64,
    "max_object_data_bytes": 0,
    "max_coordinate": 1000000,
    "max_stroke_width": 1000,
    "max_tree_items": 5000,
    "max_parent_depth": 8,
    "max_props_per_item": 64,
    "max_doc_props": 32,
    "max_name_chars": 128,
    "max_key_chars": 64,
    "max_value_chars": 1024,
    "max_total_string_chars": 4000000,
    "max_text_tokens": 32,
}
CUSTOM_CODE = {
    "allowed": True,
    "max_bytes": 16384,
    "max_total_bytes": 65536,
    "max_layers_with_code": 16,
    "max_lines": 600,
    "max_line_chars": 400,
    "max_string_literal_bytes": 4096,
    "max_long_bracket_level": 4,
    "max_nesting": 48,
    "max_tokens": 12000,
    "reject_endless_loops": True,
}
PACK = {
    "max_depth": 1,                 # 1 = no archive inside the pack
    "max_entries": 16,
    "max_entry_bytes": 4 * 1024 * 1024,   # = max_suidoc_bytes
    "max_total_bytes": 7 * 1024 * 1024,   # below max_upload_bytes, so a canonical (stored) pack re-validates
    "max_ratio": 100,               # uncompressed / compressed, per entry
    "max_name_chars": 64,
    "max_comment_bytes": 0,
    "required": ["design.suiDoc"],
    "entries": [
        {"name": "design.suiDoc", "type": "suidoc"},
        {"name": "thumbnail.png", "type": "png"},
        {"name": "info.txt", "type": "info"},
        {"suffix": ".suiDoc", "type": "suidoc", "max": 8},
    ],
}
PNG = {"max_width": 2048, "max_height": 2048, "keep_chunks": ["IHDR", "PLTE", "tRNS", "IDAT", "IEND"],
       "max_chunks": 4096}
INFO = {"keys": ["name", "format", "version", "date", "author", "description", "parents", "packs"],
        "max_bytes": 16384, "max_value_chars": 4096}

# ---------------------------------------------------------------------------------------------------------
def read_text(path):
    with open(path, "r", encoding="utf-8-sig") as f:
        return f.read()

def read_rows(root):
    rows = []
    for path in sorted(glob.glob(os.path.join(root, "objects", "ui", "panels", "options", "*.sui"))):
        row = {}
        for line in read_text(path).splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                row[k.strip()] = v
        row["_file"] = os.path.basename(path)
        rows.append(row)
    return rows

def read_catalog(root, name):
    ids = []
    path = os.path.join(root, "objects", "data", name + ".txt")
    if not os.path.exists(path):
        return ids
    for line in read_text(path).splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        parts = line.split("|")
        if len(parts) >= 2 and parts[1].strip():
            ids.append(parts[1].strip())
    return sorted(set(ids))

def lua_list(src, name):
    m = re.search(r"local\s+" + name + r"\s*=\s*\{(.*?)\n\}", src, re.S)
    return m.group(1) if m else ""

def read_sandbox(root):
    path = os.path.join(root, "..", "AddOns", "sUIte", "Sandbox.lua")
    src = read_text(path)
    safe = re.findall(r'"([A-Za-z_][A-Za-z0-9_]*)"', lua_list(src, "SAFE_GLOBALS"))
    env = re.findall(r"\benv\.([A-Za-z_][A-Za-z0-9_]*)\s*(?:,|=)", src)
    env += re.findall(r"\benv\.[A-Za-z_]+\s*,\s*env\.([A-Za-z_][A-Za-z0-9_]*)\s*=", src)
    env = [e for e in env if e != "_ENV"]
    blocked = re.findall(r"([A-Za-z_][A-Za-z0-9_]*)\s*=\s*true", lua_list(src, "BLOCKED_NAMES"))
    methods = re.findall(r"([A-Za-z_][A-Za-z0-9_]*)\s*=\s*true", lua_list(src, "BLOCKED_METHODS"))
    text_raw = re.findall(r'"((?:[^"\\]|\\.)*)"', re.search(r"BLOCKED_TEXT\s*=\s*\{([^}]*)\}", src).group(1))
    texts = []
    for t in text_raw:   # Lua patterns -> plain lower-case text
        t = t.replace("\\\\", "\\").replace("%.", ".").replace("[cC]", "c")
        texts.append(t.lower())
    return sorted(set(safe + env)), sorted(set(blocked)), sorted(set(methods)), texts

def read_suidoc(path):
    b = open(path, "rb").read()
    u = lambda fmt, o: struct.unpack_from(fmt, b, o)
    def rstr(o):
        n = u("<I", o)[0]
        return b[o + 4:o + 4 + 2 * n].decode("utf-16-le"), o + 4 + 2 * n
    if b[:8] != b"SUITEDOC":
        return None
    ver, n = u("<II", 8); o = 16
    for _ in range(n):
        pc = u("<I", o + 51)[0]; p = o + 55 + 16 * pc
        extra = u("<I", p)[0]; p += 4 + extra
        nc = u("<I", p + 1)[0]; p += 5 + 36 * nc
        if ver >= 5:
            p += 36; sc = u("<I", p)[0]; p += 4 + 20 * sc
        if ver >= 6:
            p += 4
        o = p
    tc = u("<I", o)[0]; o += 4; items = []
    for _ in range(tc):
        nid, par, kind = u("<QQI", o); o += 22
        name, o = rstr(o); typ, o = rstr(o); props = []
        if ver >= 6:
            pcount = u("<I", o)[0]; o += 4
            for _ in range(pcount):
                k, o = rstr(o); v, o = rstr(o); props.append((k, v))
        items.append((kind, typ, props))
    return ver, items

SCOPE_OF_KIND = {1: "parent", 2: "visual", 3: "visual", 4: "action"}

def build(root):
    rows = read_rows(root)
    catalogs = {c: read_catalog(root, c) for c in
                ["frame_types", "bar_sources", "text_sources", "setting_keys", "settings_sections"]}
    catalogs["shapes"] = SHAPES
    safe, blocked, methods, texts = read_sandbox(root)

    props = {}
    def spec(key):
        return props.setdefault(key, {"scopes": set(), "kinds": set(), "values": set(), "min": None,
                                      "max": None, "catalogs": set(), "rows": []})
    for row in rows:
        key = row.get("prop", "")
        if not key or key.startswith("obj.") or key == "workspace.type":
            continue   # obj.* are shape fields, workspace.type is the tree item's component type
        s = spec(key)
        s["rows"].append(row["_file"])
        for sc in row.get("scope", "").split(","):
            if sc.strip() in ("parent", "visual", "action"):
                s["scopes"].add(sc.strip())
        kind = row.get("kind", "")
        s["kinds"].add(kind)
        if kind == "dropdown":
            if "catalog" in row:
                s["catalogs"].add(row["catalog"])
            for opt in row.get("options", "").split(";"):
                if "=" in opt:
                    s["values"].add(opt.rsplit("=", 1)[1])
        if kind == "slider":
            scale = float(row.get("scale", "1") or "1")
            lo, hi = float(row.get("min", "0")) * scale, float(row.get("max", "0")) * scale
            s["min"] = lo if s["min"] is None else min(s["min"], lo)
            s["max"] = hi if s["max"] is None else max(s["max"], hi)

    out_props = {}
    for key, s in sorted(props.items()):
        kinds = s["kinds"]
        if "textarea" in kinds:
            p = {"type": "code"}
        elif "textfield" in kinds:
            p = {"type": "string", "max_chars": 256}
        elif "slider" in kinds:
            p = {"type": "number", "min": round(s["min"], 6), "max": round(s["max"], 6)}
        elif "checkbox" in kinds:
            p = {"type": "bool"}
        elif "color" in kinds:
            p = {"type": "color"}
        elif s["catalogs"]:
            cat = sorted(s["catalogs"])[0]
            if cat == "parents":
                p = {"type": "idref"}
            elif cat == "text_sources":
                p = {"type": "token"}
            else:
                p = {"type": "enum", "values": sorted(set(catalogs.get(cat, [])) | s["values"])}
        else:
            p = {"type": "enum", "values": sorted(s["values"])}
        if "textfield" in kinds and s["values"]:
            p["values"] = sorted(s["values"])      # string with suggested values: kept for reference
        p["scopes"] = sorted(s["scopes"])
        out_props[key] = p

    skin_frames = sorted(v for v in props.get("skin.frame", {"values": set()})["values"] if v)
    for key, h in HAND.items():
        p = out_props.get(key, {})
        extra = h.get("extra_values")
        h = {k: v for k, v in h.items() if k != "extra_values"}
        if extra:
            p["values"] = sorted(set(p.get("values", [])) | set(extra))
        if "type" in h and h["type"] != p.get("type"):
            for k in ("min", "max", "max_chars"):
                p.pop(k, None)
        old_scopes = p.get("scopes", [])
        p.update(h)
        if "scopes" not in h:
            p["scopes"] = old_scopes
        if p["type"] == "enum_prefixed":
            p["values"] = sorted(set(p.get("values", [])) | props.get(key, {"values": set()})["values"])
        if p["type"] == "framelist":
            p["values"] = skin_frames
        out_props[key] = p

    # Learn from the trusted presets: scopes and enum values seen there.
    learned = []
    for path in sorted(glob.glob(os.path.join(root, "presets", "**", "*.suiDoc"), recursive=True)):
        r = read_suidoc(path)
        if not r:
            continue
        for kind, typ, plist in r[1]:
            scope = SCOPE_OF_KIND.get(kind)
            for k, v in plist:
                p = out_props.get(k)
                if p is None:
                    learned.append("key %s (not in rows or HAND), from %s" % (k, os.path.relpath(path, root)))
                    p = out_props[k] = {"type": "string", "max_chars": 256, "scopes": []}
                if scope and scope not in p["scopes"]:
                    p["scopes"] = sorted(set(p["scopes"]) | {scope})
                    learned.append("scope %s for %s" % (scope, k))
                if p["type"] == "enum" and v != "" and v not in p["values"]:
                    p["values"] = sorted(set(p["values"]) | {v})
                    learned.append("value %r for %s" % (v, k))

    layer_types = ["Visual Layer", "Action Layer"]
    policy = {
        "schema": SCHEMA,
        "policy_version": "",
        "comment": "Generated by upload/policy/make_policy.py from the option rows, objects/data catalogues, "
                   "AddOns/sUIte/Sandbox.lua and presets/. Do not edit by hand: change the script or the data.",
        "format": {"magic": "SUITEDOC", "versions": [4, 5, 6, 7, 8], "nested_parents_min_version": 8,
                   "object_types": [1, 2, 3, 4, 5, 6],
                   "point_types": [0, 1, 2, 3, 4], "line_caps": [0, 1, 2, 3], "fill_styles": [0, 1, 2],
                   "parent_kinds": [1], "layer_kinds": {"3": "visual", "4": "action"}},
        "limits": LIMITS,
        "component_types": {"parent": catalogs["frame_types"], "layer": layer_types},
        "unknown_props": "reject",
        "props": out_props,
        "doc_props": DOC_PROPS,
        "text_tokens": catalogs["text_sources"],
        "unknown_text_tokens": "reject",
        "strings": {"forbid_wow_escapes": "cCrRtTHhKkAagGnN1234", "forbid_bidi_controls": True},
        "custom_code": dict(CUSTOM_CODE, **{
            "sandbox_globals": safe,
            "denied_names": sorted(set(blocked) | set(n for n in EXTRA_DENIED_NAMES if "." not in n)),
            "denied_fields": sorted(set(methods) | set(EXTRA_DENIED_FIELDS)),
            "denied_field_substrings": ["Secure", "Attribute"],
            "denied_text": sorted(set(texts) | {"\\\\", "file:", "javascript:"}),
            "denied_string_escapes": "HhTtKkAa",
        }),
        "pack": PACK,
        "png": PNG,
        "info": INFO,
    }
    body = json.dumps(policy, indent=1, sort_keys=True, ensure_ascii=True)
    policy["policy_version"] = "p%d-%s" % (SCHEMA, hashlib.sha512(body.encode()).hexdigest()[:16])
    return json.dumps(policy, indent=1, sort_keys=True, ensure_ascii=True) + "\n", learned

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=os.path.normpath(os.path.join(HERE, "..", "..")))
    ap.add_argument("--out", default=os.path.join(HERE, "suidoc_policy.json"))
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    text, learned = build(a.root)
    for line in learned:
        print("learned:", line)
    if a.check:
        old = open(a.out, encoding="utf-8").read() if os.path.exists(a.out) else ""
        if old != text:
            print("policy is out of date: run make_policy.py"); sys.exit(1)
        print("policy is up to date"); return
    with open(a.out, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("wrote", a.out, json.loads(text)["policy_version"])

if __name__ == "__main__":
    main()
