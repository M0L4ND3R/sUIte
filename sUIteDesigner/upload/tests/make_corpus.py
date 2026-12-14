# Writes the adversarial test corpus for suitest (upload/tests/suitest.cpp) into a folder.
#
#   python -I upload/tests/make_corpus.py --out <folder> [--policy upload/policy/suidoc_policy.json]
#
# File names say what the validator must do:
#   expect_reject__<REASON_CODE>__<what>.<ext>   rejected, with that reason among the findings
#   expect_accept__<what>.<ext>                  accepted, and its canonical output must be idempotent
#   <case>.policy.json                           a policy used only for <case> (e.g. custom code switched off)
# It also checks that its own .suiDoc writer reproduces every store UI byte for byte (so the cases are
# built the way the designer writes files). Nothing here is executed; the payloads are inert test strings.
import argparse, copy, glob, io, json, os, struct, sys, zipfile, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "presets", "tools"))
import suidoc  # noqa: E402  (the repo's reader)

# ------------------------------------------------------------------------------------------------ writer
def wstr(s):
    b = s.encode("utf-16-le", "surrogatepass")
    return struct.pack("<I", len(b) // 2) + b

def write(doc, raw_strings=None):
    ver = doc["ver"]; out = [b"SUITEDOC", struct.pack("<II", ver, len(doc["objs"]))]
    for o in doc["objs"]:
        out.append(struct.pack("<QIII", o["id"], o["type"], o["stroke"], o["fill"]))
        out.append(bytes([o["filled"], o["vis"], o["locked"]]))
        out.append(struct.pack("<di", o["width"], o["layer"]))
        out.append(struct.pack("<QQI", o["parent"], o["node"], len(o["pts"])))
        for x, y in o["pts"]:
            out.append(struct.pack("<dd", x, y))
        data = o.get("data", b"")
        out.append(struct.pack("<I", len(data)) + data)
        out.append(bytes([o["closed"]]) + struct.pack("<I", len(o["nodes"])))
        for n in o["nodes"]:
            out.append(struct.pack("<Idddd", *n))
        if ver >= 5:
            out.append(struct.pack("<Idddd", o["fill_style"], *o["fill_start"], *o["fill_end"]))
            out.append(struct.pack("<I", len(o["stops"])))
            for s in o["stops"]:
                out.append(struct.pack("<dId", *s))
        if ver >= 6:
            out.append(struct.pack("<I", o["line_cap"]))
    out.append(struct.pack("<I", len(doc["tree"])))
    for t in doc["tree"]:
        out.append(struct.pack("<QQIH", t["id"], t["parent"], t["kind"], t["flag"]))
        out.append(wstr(t["name"]) + wstr(t["type"]))
        if ver >= 6:
            props = t["props"] if isinstance(t["props"], list) else list(t["props"].items())
            out.append(struct.pack("<I", len(props)))
            for k, v in props:
                out.append(wstr(k) + wstr(v))
    if ver >= 7 and doc.get("write_docprops", True):
        dp = list(doc["docprops"].items())
        out.append(struct.pack("<I", len(dp)))
        for k, v in dp:
            out.append(wstr(k) + wstr(v))
    return b"".join(out)

# --------------------------------------------------------------------------------------------- base doc
def obj(oid, layer, parent, pts, closed=1, typ=6):
    return dict(id=oid, type=typ, stroke=0x202020, fill=0x3060A0, filled=1, vis=1, locked=0, width=2.0, layer=0,
                parent=parent, node=layer, pts=pts, closed=closed, nodes=[(0, x, y, x, y) for x, y in pts],
                fill_style=0, fill_start=(0.0, 0.0), fill_end=(0.0, 0.0), stops=[], line_cap=0)

SAFE_CODE = (
    "-- Custom Element. 'frame' is this element's frame.\n"
    "local text = frame:CreateFontString(nil, \"OVERLAY\", \"GameFontNormalLarge\")\n"
    "text:SetPoint(\"CENTER\")\n"
    "text:SetText(\"Hello from sUIte\")\n"
    "local elapsedTotal = 0\n"
    "frame:SetScript(\"OnUpdate\", function(self, elapsed)\n"
    "  elapsedTotal = elapsedTotal + elapsed\n"
    "  text:SetAlpha(0.65 + 0.35 * math.abs(math.sin(elapsedTotal * 2)))\n"
    "  if UnitExists(\"target\") then text:SetText(Value(\"uf.target.name\")) end\n"
    "end)\n")

def base(ver=8):
    rect = [(100.0, 100.0), (300.0, 100.0), (300.0, 140.0), (100.0, 140.0)]
    tree = [
        dict(id=10, parent=0, kind=1, flag=1, name="Player Frame", type="Player Frame",
             props=[("unit", "player"), ("opacity", "100")]),
        dict(id=11, parent=10, kind=3, flag=1, name="Background", type="Visual Layer", props=[("shape.kind", "rect")]),
        dict(id=12, parent=10, kind=4, flag=1, name="Health", type="Action Layer",
             props=[("bar.source", "uf.player.health"), ("bar.heal.color", "#2E7D32"), ("bar.bg", "1")]),
        dict(id=13, parent=10, kind=3, flag=1, name="Name", type="Visual Layer",
             props=[("role", "text"), ("text.value", "{uf.player.name} ({uf.player.level})"), ("text.size", "13"),
                    ("text.align", "LEFT"), ("text.color", "#FFFFFF")]),
        dict(id=14, parent=10, kind=3, flag=1, name="Code", type="Visual Layer",
             props=[("role", "custom"), ("code", SAFE_CODE)]),
    ]
    objs = [obj(1, 11, 10, rect), obj(2, 12, 10, rect), obj(3, 12, 10, [(100.0, 120.0), (300.0, 120.0)], closed=0, typ=2),
            obj(4, 13, 10, rect), obj(5, 14, 10, rect)]
    objs[2]["filled"] = 0
    d = dict(ver=ver, objs=objs, tree=tree, docprops={"screen.width": "1920", "screen.height": "1080"})
    if ver < 7:
        d["docprops"] = {}
    return d

def with_code(code, ver=8):
    d = base(ver)
    d["tree"][4]["props"] = [("role", "custom"), ("code", code)]
    return d

# ---------------------------------------------------------------------------------------------- assets
def png(w=4, h=3, extra_chunks=(), trailing=b"", ihdr_size=None, bad_crc=False):
    def chunk(t, data):
        c = struct.pack(">I", len(data)) + t + data
        crc = zlib.crc32(t + data) & 0xffffffff
        return c + struct.pack(">I", crc ^ (1 if bad_crc and t == b"IDAT" else 0))
    raw = (b"\x00" + bytes((i * 37) % 256 for i in range(4 * w))) * h   # filter 0 + RGBA rows
    iw, ih = ihdr_size or (w, h)
    out = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", iw, ih, 8, 6, 0, 0, 0))
    for t, data in extra_chunks:
        out += chunk(t, data)
    out += chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")
    return out + trailing

INFO = ("name=Test UI\nformat=8\nversion=0.6.0\ndate=2026-12-14\nauthor=tester\n"
        "description=A small test pack.\nparents=Player Frame (Player Frame)\n").encode()

def zip_bytes(entries, method=zipfile.ZIP_DEFLATED):
    bio = io.BytesIO()
    with zipfile.ZipFile(bio, "w", method) as z:
        for name, data in entries:
            z.writestr(name, data)
    return bio.getvalue()

def raw_zip(entries, flags=0, ext_attr=0, made_by=20, method=0, lie_usize=None, cd_name=None, comment=b"",
            gap=b"", trailing=b"", zip64=False):
    """Hand-built zip for cases zipfile won't make. entries: list of (name, data)."""
    body, cd = b"", b""
    for name, data in entries:
        nb = name.encode("utf-8")
        comp = data if method == 0 else zlib.compress(data)[2:-4]
        crc = zlib.crc32(data) & 0xffffffff
        usize = len(data) if lie_usize is None else lie_usize
        off = len(body)
        body += struct.pack("<IHHHHHIIIHH", 0x04034b50, 20, flags, method, 0, 0x21, crc, len(comp), usize, len(nb), 0)
        body += nb + comp + gap
        cnb = (cd_name or name).encode("utf-8")
        cd += struct.pack("<IHHHHHHIIIHHHHHII", 0x02014b50, made_by, 20, flags, method, 0, 0x21, crc, len(comp), usize,
                          len(cnb), 0, 0, 0, 0, ext_attr, off) + cnb
    out = body + cd
    if zip64:
        out += struct.pack("<IIQI", 0x07064b50, 0, len(out), 1)
    out += struct.pack("<IHHHHIIH", 0x06054b50, 0, 0, len(entries), len(entries), len(cd), len(body), len(comment))
    return out + comment + trailing

# ------------------------------------------------------------------------------------------------ cases
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--policy", default=os.path.join(ROOT, "upload", "policy", "suidoc_policy.json"))
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    for f in glob.glob(os.path.join(a.out, "expect_*")):
        os.remove(f)

    # 0. The writer must reproduce the store UIs exactly.
    for f in sorted(glob.glob(os.path.join(ROOT, "presets", "store", "*", "design.suiDoc"))):
        b = open(f, "rb").read()
        d = suidoc.parse(b)
        d["write_docprops"] = d["end"] > 0 and len(b) > 0 and _has_docprops_block(b, d)
        assert write(d) == b, "writer does not reproduce " + f
    print("writer reproduces the store UIs byte for byte")

    cases = {}
    def put(name, data):
        cases[name] = data

    good = write(base())
    good_pack = zip_bytes([("design.suiDoc", good), ("thumbnail.png", png()), ("info.txt", INFO)])

    # --- accepted
    put("expect_accept__minimal_v8.suiDoc", good)
    put("expect_accept__minimal_v6.suiDoc", write(base(6)))
    put("expect_accept__pack_deflated.zip", good_pack)
    put("expect_accept__pack_stored.zip", zip_bytes([("design.suiDoc", good), ("info.txt", INFO)], zipfile.ZIP_STORED))
    d = base(); d["tree"].insert(0, dict(id=9, parent=0, kind=1, flag=1, name="My UI", type="Group", props=[("pack.kind", "UI")]))
    d["tree"][1]["parent"] = 9
    put("expect_accept__nested_group_v8.suiDoc", write(d))
    put("expect_accept__pack_png_text_chunk_dropped.zip",
        zip_bytes([("design.suiDoc", good), ("thumbnail.png", png(extra_chunks=[(b"tEXt", b"Comment\x00hello")]))]))

    # --- identification and size
    put("expect_reject__INPUT_EMPTY__empty.suiDoc", b"")
    put("expect_reject__TYPE_UNKNOWN__random.suiDoc", bytes((i * 7919 + 13) % 256 for i in range(4096)))
    put("expect_reject__TYPE_FORBIDDEN__exe_named_suidoc.suiDoc", b"MZ\x90\x00" + b"\x00" * 60 + b"PE\x00\x00")
    put("expect_reject__TYPE_FORBIDDEN__elf.zip", b"\x7fELF\x02\x01\x01" + b"\x00" * 100)
    put("expect_reject__TYPE_FORBIDDEN__lua_bytecode.suiDoc", b"\x1bLuaQ\x00\x01\x04\x08\x04\x08\x00")
    put("expect_reject__TYPE_UNSUPPORTED__svg.suiDoc", b"<svg xmlns='http://www.w3.org/2000/svg'><script>alert(1)</script></svg>")
    put("expect_reject__TYPE_UNSUPPORTED__png_alone.png", png())
    put("expect_reject__INPUT_TOO_LARGE__oversized.suiDoc", good + b"\x00" * (9 * 1024 * 1024))

    # --- .suiDoc structure
    put("expect_reject__SUIDOC_TRUNCATED__truncated.suiDoc", good[: len(good) // 2])
    put("expect_reject__SUIDOC_VERSION__version99.suiDoc", good[:8] + struct.pack("<I", 99) + good[12:])
    put("expect_reject__SUIDOC_TRAILING_DATA__appended_payload.suiDoc", good + b"MZ\x90\x00 hidden payload")
    put("expect_reject__SUIDOC_LIMIT__object_count_huge.suiDoc", good[:12] + struct.pack("<I", 0xFFFFFFFF) + good[16:])
    d = base(); d["objs"][0]["pts"] = [(float(i), float(i)) for i in range(5000)]; d["objs"][0]["nodes"] = [(0, 0.0, 0.0, 0.0, 0.0)] * 5000
    put("expect_reject__SUIDOC_LIMIT__too_many_points.suiDoc", write(d))
    d = base(); d["objs"][0]["pts"][0] = (float("nan"), 1.0)
    put("expect_reject__SUIDOC_NUMBER__nan.suiDoc", write(d))
    d = base(); d["objs"][0]["pts"][0] = (1e300, 1.0)
    put("expect_reject__SUIDOC_NUMBER__huge_coordinate.suiDoc", write(d))
    d = base(); d["objs"][0]["data"] = b"\x1bLua hidden blob"
    put("expect_reject__SUIDOC_OBJECT_DATA__opaque_blob.suiDoc", write(d))
    d = base(); d["tree"][0]["props"].append(("evil.key", "1"))
    put("expect_reject__SUIDOC_PROP_UNKNOWN__unknown_key.suiDoc", write(d))
    d = base(); d["tree"][2]["props"].append(("bar.source", "uf.player.power"))
    put("expect_reject__SUIDOC_PROP_DUPLICATE__duplicate_key.suiDoc", write(d))
    d = base(); d["tree"][3]["props"][3] = ("text.align", "JUSTIFY")
    put("expect_reject__SUIDOC_PROP_VALUE__bad_enum.suiDoc", write(d))
    d = base(); d["tree"][3]["props"][2] = ("text.size", "1e9")
    put("expect_reject__SUIDOC_PROP_VALUE__number_format.suiDoc", write(d))
    d = base(); d["tree"][0]["props"].append(("skin.frame", "ChatFrame1EditBox"))
    put("expect_reject__SUIDOC_PROP_VALUE__skin_any_frame.suiDoc", write(d))
    d = base(); d["tree"][1]["props"].append(("bar.source", "uf.player.health"))
    put("expect_reject__SUIDOC_PROP_SCOPE__bar_prop_on_visual_layer.suiDoc", write(d))
    d = base(); d["tree"][0]["type"] = "Secure Action Frame"
    put("expect_reject__SUIDOC_TYPE_UNKNOWN__frame_type.suiDoc", write(d))
    d = base(); d["tree"][3]["props"][1] = ("text.value", "x" * 100000)
    put("expect_reject__SUIDOC_STRING_TOO_LONG__huge_string.suiDoc", write(d))
    d = base(); d["tree"][0]["name"] = "Player \u202eexe.txt"
    put("expect_reject__SUIDOC_STRING_CHARS__bidi_override.suiDoc", write(d))
    d = base(); d["tree"][0]["name"] = "Player\x07Frame"
    put("expect_reject__SUIDOC_STRING_CHARS__control_char.suiDoc", write(d))
    d = base(); d["tree"][3]["props"][1] = ("text.value", "|Hurl:https://evil.example|h[Click]|h")
    put("expect_reject__SUIDOC_STRING_ESCAPE__wow_hyperlink.suiDoc", write(d))
    d = base(); d["tree"][0]["name"] = "|TInterface\\..\\..\\x:64|t"
    put("expect_reject__SUIDOC_STRING_ESCAPE__wow_texture_in_name.suiDoc", write(d))
    d = base(); d["tree"][3]["props"][1] = ("text.value", "{uf.player.password}")
    put("expect_reject__SUIDOC_TEXT_TOKEN__unknown_token.suiDoc", write(d))
    d = base(); d["tree"][0]["name"] = "\ud800 lone"
    put("expect_reject__SUIDOC_STRING_ENCODING__lone_surrogate.suiDoc", write(d))
    d = base(); d["objs"][0]["node"] = 999
    put("expect_reject__SUIDOC_TREE_REF__orphan_shape.suiDoc", write(d))
    d = base(); d["tree"].append(dict(id=20, parent=21, kind=1, flag=1, name="A", type="Group", props=[]))
    d["tree"].append(dict(id=21, parent=20, kind=1, flag=1, name="B", type="Group", props=[]))
    put("expect_reject__SUIDOC_TREE_CYCLE__parent_loop.suiDoc", write(d))
    d = base(); prev = 0
    for i in range(30):
        d["tree"].append(dict(id=100 + i, parent=prev, kind=1, flag=1, name="G%d" % i, type="Group", props=[])); prev = 100 + i
    put("expect_reject__SUIDOC_TREE_DEPTH__deep_nesting.suiDoc", write(d))
    d = base(7); d["tree"].append(dict(id=30, parent=10, kind=1, flag=1, name="Nested", type="Group", props=[]))
    put("expect_reject__SUIDOC_TREE_REF__nested_parent_in_v7.suiDoc", write(d))
    d = base(); d["objs"][0]["filled"] = 7
    put("expect_reject__SUIDOC_FLAG__flag_byte.suiDoc", write(d))

    # --- custom code (all inert strings; the validator never runs them)
    code_cases = [
        ("CODE_DENIED_NAME", "loadstring", "local f = loadstring('return 1')\n"),
        ("CODE_DENIED_NAME", "getfenv", "local env = getfenv(0)\n"),
        ("CODE_DENIED_NAME", "setfenv", "setfenv(1, {})\n"),
        ("CODE_DENIED_NAME", "debug", "local d = debug\n"),
        ("CODE_DENIED_NAME", "G_concat", "local f = _G['Send'..'ChatMessage']\n"),
        ("CODE_DENIED_NAME", "send_chat", "SendChatMessage('hi', 'SAY')\n"),
        ("CODE_DENIED_FIELD", "string_dump", "local s = string.dump(print)\n"),
        ("CODE_DENIED_FIELD", "get_parent", "local p = frame:GetParent()\n"),
        ("CODE_DENIED_FIELD", "secure_method", "frame:SetSecureThing(1)\n"),
        ("CODE_DENIED_NAME_IN_STRING", "index_by_string", "local x = frame['GetParent']\n"),
        ("CODE_BYTECODE", "raw_esc", "local s = '\x1bLuaQ'\n"),
        ("CODE_BYTECODE", "decimal_escape", "local s = '\\27LuaQ\\0'\n"),
        ("CODE_DENIED_TEXT", "decimal_escaped_url", "print('http\\58//evil.example/x')\n"),
        ("CODE_SYNTAX", "lua52_hex_escape", "local x = frame['E\\xecuteAttribute']\n"),
        ("CODE_DENIED_NAME_IN_STRING", "attribute_substring", "frame['SetSomeAttribute'](frame, 'x', 1)\n"),
        ("CODE_DENIED_TEXT", "file_path", "print('C:\\\\Windows\\\\system32')\n"),
        ("CODE_DENIED_TEXT", "wow_link", "text:SetText('|Hitem:1|h[x]|h')\n"),
        ("CODE_UNKNOWN_GLOBAL", "unknown_api", "C_Timer.After(1, function() end)\n"),
        ("CODE_UNKNOWN_GLOBAL", "protected_api", "CastSpellByName('Hearthstone')\n"),
        ("CODE_ENDLESS_LOOP", "while_true", "while true do local x = 1 end\n"),
        ("CODE_TOO_DEEP", "deep_parens", "local x = " + "(\n" * 60 + "1" + ")\n" * 60),
        ("CODE_SYNTAX", "unfinished_long_string", "local s = [[never closed\n"),
        ("CODE_SYNTAX", "unbalanced_end", "end end end\n"),
        ("CODE_LONG_BRACKET", "long_level", "local s = [=========[x]=========]\n"),
        ("CODE_TOO_LONG", "too_long", "local a = 1\n" * 3000),
        ("CODE_STRING_TOO_LONG", "huge_literal", "local s = [[" + ("A" * 300 + "\n") * 15 + "]]\n"),
        ("CODE_CONTROL_CHAR", "nul_in_string", "local s = 'a\\0b'\n"),
    ]
    for code_id, what, code in code_cases:
        put("expect_reject__%s__%s.suiDoc" % (code_id, what), write(with_code(code)))
    # Custom code switched off by policy.
    put("expect_reject__CODE_NOT_ALLOWED__policy_switch.suiDoc", good)
    pol = json.load(open(a.policy, encoding="utf-8"))
    pol2 = copy.deepcopy(pol); pol2["custom_code"]["allowed"] = False
    with open(os.path.join(a.out, "expect_reject__CODE_NOT_ALLOWED__policy_switch.suiDoc.policy.json"), "w", encoding="utf-8") as f:
        json.dump(pol2, f)

    # --- zip packs
    put("expect_reject__ZIP_PATH_TRAVERSAL__dotdot.zip", raw_zip([("design.suiDoc", good), ("../../AddOns/evil.lua", b"x")]))
    put("expect_reject__ZIP_PATH_TRAVERSAL__dotdot_backslash.zip", raw_zip([("..\\..\\evil.dll", b"x")]))
    put("expect_reject__ZIP_PATH_ABSOLUTE__slash.zip", raw_zip([("/etc/passwd", b"x")]))
    put("expect_reject__ZIP_PATH_ABSOLUTE__drive.zip", raw_zip([("C:/Windows/evil.dll", b"x")]))
    put("expect_reject__ZIP_PATH_INVALID__device_name.zip", raw_zip([("design.suiDoc", good), ("CON.txt", b"x")]))
    put("expect_reject__ZIP_PATH_INVALID__ads.zip", raw_zip([("design.suiDoc:evil", good)]))
    put("expect_reject__ZIP_SYMLINK__unix_symlink.zip",
        raw_zip([("design.suiDoc", b"/etc/passwd")], made_by=(3 << 8) | 20, ext_attr=(0o120777 << 16)))
    put("expect_reject__ZIP_ENCRYPTED__encrypted.zip", raw_zip([("design.suiDoc", good)], flags=1))
    put("expect_reject__ZIP_DUPLICATE_NAME__case_duplicate.zip", raw_zip([("design.suiDoc", good), ("Design.suiDoc", good)]))
    put("expect_reject__ZIP_HEADER_MISMATCH__local_vs_central_name.zip", raw_zip([("design.suiDoc", good)], cd_name="design2.suiDoc"))
    put("expect_reject__ZIP_GAP__hidden_data_between_entries.zip", raw_zip([("design.suiDoc", good)], gap=b"MZ hidden"))
    put("expect_reject__ZIP_TRAILING_DATA__appended.zip", raw_zip([("design.suiDoc", good)], trailing=b"MZ appended"))
    put("expect_reject__ZIP_COMMENT__comment.zip", raw_zip([("design.suiDoc", good)], comment=b"hello"))
    put("expect_reject__ZIP_UNSUPPORTED__zip64_locator.zip", raw_zip([("design.suiDoc", good)], zip64=True))
    put("expect_reject__ZIP_RATIO__zip_bomb.zip", zip_bytes([("design.suiDoc", b"\x00" * (3 * 1024 * 1024))]))
    put("expect_reject__ZIP_SIZE_MISMATCH__lying_size.zip", raw_zip([("design.suiDoc", b"A" * 4000)], method=8, lie_usize=100))
    put("expect_reject__ZIP_NESTED_ARCHIVE__zip_in_zip.zip", zip_bytes([("design.suiDoc", good), ("inner.zip", good_pack)]))
    put("expect_reject__ZIP_NESTED_ARCHIVE__zip_disguised_as_png.zip", zip_bytes([("design.suiDoc", good), ("thumbnail.png", good_pack)]))
    put("expect_reject__ZIP_TOO_MANY_ENTRIES__many.zip", zip_bytes([("f%04d.suiDoc" % i, b"x") for i in range(2000)]))
    put("expect_reject__ZIP_ENTRY_NOT_ALLOWED__dll.zip", zip_bytes([("design.suiDoc", good), ("evil.dll", b"MZ\x90\x00")]))
    put("expect_reject__ZIP_ENTRY_NOT_ALLOWED__lua.zip", zip_bytes([("design.suiDoc", good), ("payload.lua", b"print(1)")]))
    put("expect_reject__ZIP_ENTRY_NOT_ALLOWED__svg.zip", zip_bytes([("design.suiDoc", good), ("art.svg", b"<svg onload='x'/>")]))
    put("expect_reject__ZIP_ENTRY_NOT_ALLOWED__font.zip", zip_bytes([("design.suiDoc", good), ("font.ttf", b"\x00\x01\x00\x00junk")]))
    put("expect_reject__ZIP_ENTRY_NOT_ALLOWED__subfolder.zip", zip_bytes([("design.suiDoc", good), ("sub/info.txt", INFO)]))
    put("expect_reject__ZIP_ENTRY_TYPE_MISMATCH__exe_as_png.zip", zip_bytes([("design.suiDoc", good), ("thumbnail.png", b"MZ\x90\x00" + b"\x00" * 64)]))
    put("expect_reject__ZIP_ENTRY_TYPE_MISMATCH__exe_as_info.zip", zip_bytes([("design.suiDoc", good), ("info.txt", b"MZ\x90\x00 not text")]))
    put("expect_reject__ZIP_CRC__bad_crc.zip", _corrupt_crc(zip_bytes([("design.suiDoc", good)], zipfile.ZIP_STORED)))
    put("expect_reject__PACK_MISSING_DESIGN__no_design.zip", zip_bytes([("info.txt", INFO)]))
    put("expect_reject__SUIDOC_PROP_UNKNOWN__bad_doc_inside_pack.zip",
        zip_bytes([("design.suiDoc", open_case(cases, "expect_reject__SUIDOC_PROP_UNKNOWN__unknown_key.suiDoc"))]))
    put("expect_reject__PNG_TRAILING_DATA__png_polyglot.zip", zip_bytes([("design.suiDoc", good), ("thumbnail.png", png(trailing=b"PK\x03\x04 hidden"))]))
    put("expect_reject__PNG_LIMIT__png_huge_dimensions.zip", zip_bytes([("design.suiDoc", good), ("thumbnail.png", png(ihdr_size=(100000, 100000)))]))
    put("expect_reject__PNG_CRC__png_bad_crc.zip", zip_bytes([("design.suiDoc", good), ("thumbnail.png", png(bad_crc=True))]))
    put("expect_reject__PNG_DATA__png_wrong_size.zip", zip_bytes([("design.suiDoc", good), ("thumbnail.png", png(ihdr_size=(4, 4)))]))
    put("expect_reject__INFO_KEY__info_unknown_key.zip", zip_bytes([("design.suiDoc", good), ("info.txt", INFO + b"script=run.bat\n")]))
    put("expect_reject__SUIDOC_STRING_ESCAPE__info_wow_escape.zip",
        zip_bytes([("design.suiDoc", good), ("info.txt", b"name=|TInterface\\Icons\\x:0|t Evil\n")]))

    for name, data in sorted(cases.items()):
        with open(os.path.join(a.out, name), "wb") as f:
            f.write(data)
    print("wrote %d cases to %s" % (len(cases), a.out))

def open_case(cases, name):
    return cases[name]

def _has_docprops_block(b, d):
    # suidoc.parse stops at "end"; a v7/v8 file either ends there (no block) or holds the block.
    if d["ver"] < 7:
        return False
    end_without = _end_without_docprops(b, d)
    return end_without != len(b)

def _end_without_docprops(b, d):
    copy_d = dict(d); copy_d["write_docprops"] = False
    return len(write(copy_d))

def _corrupt_crc(z):
    # Flip the CRC in both headers consistently, so only the data check can notice.
    i = z.find(b"PK\x03\x04"); j = z.find(b"PK\x01\x02")
    zb = bytearray(z)
    for off in (i + 14, j + 16):
        zb[off] ^= 0xFF
    return bytes(zb)

if __name__ == "__main__":
    main()
