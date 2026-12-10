// sUIte Export module, option B: names and types from a saved project file.
//
// The plugin API does not expose the Frames/Layers tree, but a saved .suiDoc
// (document format 4 or 5) stores parent/layer names, their component types and
// which layer every shape is in. The reader first follows the file's structure
// (the same layout build/src/Document.cpp writes). That links each shape to its
// layer by id, so layers match exactly even when the design has several frames.
// If the file doesn't follow that layout, it falls back to finding the text
// stored in the file (UTF-16 or UTF-8), recognising the known type names
// ("Player Frame", "Action Layer", ...) and pairing each with the name next to
// it. The results are only suggestions. The export window always shows them so
// the person can fix them.

#include "Model.h"

#include <algorithm>
#include <cstring>
#include <cwchar>
#include <cwctype>
#include <initializer_list>

namespace sx {

namespace {

struct FoundText {
    size_t offset;
    std::wstring text;
    size_t unit = 1;   // bytes per character: 2 for UTF-16, about 1 for UTF-8
};

const wchar_t* const kParentTypes[] = {
    L"Player Frame", L"Target Frame", L"Focus Frame", L"Pet Frame", L"Party Frame", L"Raid Frame",
    L"Boss Frame", L"Arena Frame", L"Chat Widget", L"Settings Window", L"Custom",
};
const wchar_t* const kLayerTypes[] = {
    L"Visual Layer", L"Action Layer", L"Vis Layer", L"Active Layer", L"Progress Bar", L"Draw Layer", L"Element",   // the last ones are from older files
};

bool IsOneOf(const std::wstring& text, const wchar_t* const* list, size_t count) {
    for (size_t i = 0; i < count; ++i) {
        if (text == list[i]) return true;
    }
    return false;
}

bool IsParentType(const std::wstring& t) { return IsOneOf(t, kParentTypes, sizeof(kParentTypes) / sizeof(*kParentTypes)); }
bool IsLayerType(const std::wstring& t) { return IsOneOf(t, kLayerTypes, sizeof(kLayerTypes) / sizeof(*kLayerTypes)); }

// Latin letters only (this covers English and Swedish names). A wider range
// would make plain ASCII bytes read as UTF-16 look like text.
bool Printable(wchar_t c) {
    return (c >= 0x20 && c < 0x7F) || (c >= 0xA0 && c <= 0x24F);
}

// Looks like something a person typed as a name.
bool NameLike(const std::wstring& t) {
    if (t.empty() || t.size() > 64) return false;
    if (IsParentType(t) || IsLayerType(t)) return false;
    bool letter = false;
    for (wchar_t c : t) {
        if (!Printable(c)) return false;
        if (std::iswalpha(c)) letter = true;
    }
    return letter;
}

void FindUtf16(const std::string& bytes, std::vector<FoundText>& out) {
    for (size_t start = 0; start < 2; ++start) {           // both byte alignments
        std::wstring run;
        size_t runStart = 0;
        for (size_t i = start; i + 1 < bytes.size(); i += 2) {
            wchar_t c = static_cast<wchar_t>(static_cast<unsigned char>(bytes[i]) |
                                             (static_cast<unsigned char>(bytes[i + 1]) << 8));
            if (Printable(c)) {
                if (run.empty()) runStart = i;
                run.push_back(c);
                continue;
            }
            if (run.size() >= 2) out.push_back({runStart, run, 2});
            run.clear();
        }
        if (run.size() >= 2) out.push_back({runStart, run, 2});
    }
}

void FindUtf8(const std::string& bytes, std::vector<FoundText>& out) {
    std::string run;
    size_t runStart = 0;
    auto flush = [&]() {
        if (run.size() >= 3) {
            std::wstring w = FromUtf8(run);
            if (!w.empty()) out.push_back({runStart, w, 1});
        }
        run.clear();
    };
    for (size_t i = 0; i < bytes.size(); ++i) {
        unsigned char c = static_cast<unsigned char>(bytes[i]);
        if (c >= 0x20 && c != 0x7F) {
            if (run.empty()) runStart = i;
            run.push_back(static_cast<char>(c));
        } else {
            flush();
        }
    }
    flush();
}

// A stored type name can be glued to neighbouring bytes that happen to look
// like letters ("Player Framee"). Split such runs so the type stands alone.
void SplitOnTypes(std::vector<FoundText>& texts) {
    std::vector<const wchar_t*> types;
    for (const wchar_t* t : kParentTypes) types.push_back(t);
    for (const wchar_t* t : kLayerTypes) types.push_back(t);
    std::vector<FoundText> out;
    for (const FoundText& f : texts) {
        size_t bestPos = std::wstring::npos, bestLen = 0;
        for (const wchar_t* t : types) {
            size_t pos = f.text.find(t);
            size_t len = std::wcslen(t);
            if (pos != std::wstring::npos && (pos < bestPos || (pos == bestPos && len > bestLen))) {
                bestPos = pos;
                bestLen = len;
            }
        }
        // "Visual Layer 2" is a layer's name (type name + number), not a type.
        bool numberedName = bestPos == 0 && bestLen + 1 < f.text.size() && f.text[bestLen] == L' ';
        for (size_t i = bestLen + 1; numberedName && i < f.text.size(); ++i) {
            if (f.text[i] < L'0' || f.text[i] > L'9') numberedName = false;
        }
        if (bestPos == std::wstring::npos || (bestPos == 0 && bestLen == f.text.size()) || numberedName) {
            out.push_back(f);
            continue;
        }
        if (bestPos > 0) out.push_back({f.offset, f.text.substr(0, bestPos), f.unit});
        out.push_back({f.offset + bestPos * f.unit, f.text.substr(bestPos, bestLen), f.unit});
        size_t rest = bestPos + bestLen;
        if (rest < f.text.size()) {
            // The rest may hold another type name: check it again.
            std::vector<FoundText> tail{{f.offset + rest * f.unit, f.text.substr(rest), f.unit}};
            SplitOnTypes(tail);
            out.insert(out.end(), tail.begin(), tail.end());
        }
    }
    texts.swap(out);
}

// Reads the file's structure: objects, then the Frames / Layers tree.
class Reader {
public:
    explicit Reader(const std::string& bytes) : b_(bytes) {}
    template <class T> bool Get(T& value) {
        if (sizeof(T) > b_.size() - o_) return false;
        std::memcpy(&value, b_.data() + o_, sizeof(T));
        o_ += sizeof(T);
        return true;
    }
    bool Skip(uint64_t n) {
        if (n > b_.size() - o_) return false;
        o_ += static_cast<size_t>(n);
        return true;
    }
    bool Text(uint32_t chars, std::wstring& out) {   // UTF-16, little endian
        if (chars > 4096 || uint64_t(chars) * 2 > b_.size() - o_) return false;
        out.resize(chars);
        for (uint32_t i = 0; i < chars; ++i) {
            out[i] = static_cast<wchar_t>(static_cast<unsigned char>(b_[o_ + 2 * i]) |
                                          (static_cast<unsigned char>(b_[o_ + 2 * i + 1]) << 8));
        }
        o_ += size_t(chars) * 2;
        return true;
    }
    bool AtEnd() const { return o_ == b_.size(); }
private:
    const std::string& b_;
    size_t o_ = 0;
};

bool ReadStructure(const std::string& bytes, ProjectHints& hints) {
    if (bytes.size() < 16 || bytes.compare(0, 8, "SUITEDOC") != 0) return false;
    Reader r(bytes);
    uint32_t version = 0, count = 0;
    if (!r.Skip(8) || !r.Get(version) || version < 4 || version > 5 || !r.Get(count) || count > 1000000) return false;
    struct Obj { uint64_t id = 0, layerId = 0; uint32_t type = 0; bool closed = false; };
    std::vector<Obj> objs;
    for (uint32_t i = 0; i < count; ++i) {
        Obj o;
        uint32_t stroke = 0, fill = 0, points = 0, dataSize = 0, nodes = 0;
        uint8_t filled = 0, visible = 0, locked = 0, closed = 0;
        double width = 0;
        int32_t layer = 0;
        uint64_t parentId = 0;
        if (!r.Get(o.id) || !r.Get(o.type) || !r.Get(stroke) || !r.Get(fill) || !r.Get(filled) || !r.Get(visible) ||
            !r.Get(locked) || !r.Get(width) || !r.Get(layer) || !r.Get(parentId) || !r.Get(o.layerId) ||
            !r.Get(points) || points > 1000000 || !r.Skip(uint64_t(points) * 16) || !r.Get(dataSize) ||
            !r.Skip(dataSize) || !r.Get(closed) || !r.Get(nodes) || nodes != points || !r.Skip(uint64_t(nodes) * 36)) {
            return false;
        }
        if (version >= 5) {   // fill style, gradient line and stops
            uint32_t style = 0, stops = 0;
            if (!r.Get(style) || !r.Skip(32) || !r.Get(stops) || stops > 4096 || !r.Skip(uint64_t(stops) * 20)) return false;
        }
        o.closed = closed != 0;
        objs.push_back(o);
    }
    struct Item { uint64_t id = 0, parent = 0; uint32_t kind = 0; std::wstring name, type; };
    std::vector<Item> tree;
    uint32_t items = 0;
    if (!r.Get(items) || items > 1000000) return false;
    for (uint32_t i = 0; i < items; ++i) {
        Item it;
        uint8_t visible = 0, locked = 0;
        uint32_t length = 0, typeLength = 0;
        if (!r.Get(it.id) || !r.Get(it.parent) || !r.Get(it.kind) || it.kind < 1 || it.kind > 4 || !r.Get(visible) ||
            !r.Get(locked) || !r.Get(length) || !r.Text(length, it.name) || !r.Get(typeLength) ||
            !r.Text(typeLength, it.type)) {
            return false;
        }
        tree.push_back(it);
    }
    if (!r.AtEnd()) return false;

    std::map<uint64_t, int> parentIndex, layerIndex;
    std::map<uint64_t, bool> actionLayer;
    for (const Item& it : tree) {
        if (it.kind != 1) continue;
        parentIndex[it.id] = static_cast<int>(hints.parents.size());
        hints.parents.push_back({it.name.empty() ? it.type : it.name, it.type});
    }
    for (const Item& it : tree) {
        if (it.kind == 1) continue;
        // Tree kind 4 is an Action Layer (a bar); older files may only say so in the type.
        bool action = it.kind == 4 || it.type == L"Action Layer" || it.type == L"Active Layer" || it.type == L"Progress Bar";
        layerIndex[it.id] = static_cast<int>(hints.layers.size());
        hints.layers.push_back({it.name, action ? L"Action Layer" : L"Visual Layer"});
        auto p = parentIndex.find(it.parent);
        hints.layerParent.push_back(p == parentIndex.end() ? -1 : p->second);
        actionLayer[it.id] = action;
    }
    for (const Obj& o : objs) {
        auto l = layerIndex.find(o.layerId);
        if (l == layerIndex.end()) continue;
        ProjectHints::ObjectLink link;
        link.layer = l->second;
        link.pathLine = actionLayer[o.layerId] && o.type == 2 && !o.closed;   // an open Polyline in a bar is its Pathing line
        hints.objects[o.id] = link;
    }
    return true;
}

}  // namespace

std::wstring UnitForParentType(const std::wstring& type) {
    if (type == L"Player Frame") return L"player";
    if (type == L"Target Frame") return L"target";
    if (type == L"Focus Frame") return L"focus";
    if (type == L"Pet Frame") return L"pet";
    return L"";
}

ProjectHints ScanProjectFile(const std::wstring& path) {
    ProjectHints hints;
    std::string bytes;
    if (path.empty() || !ReadWholeFile(path, bytes, 64ull * 1024 * 1024)) return hints;
    hints.readOk = true;
    if (ReadStructure(bytes, hints)) return hints;
    hints = ProjectHints();   // not the known layout: find the names as text instead
    hints.readOk = true;

    std::vector<FoundText> texts;
    FindUtf16(bytes, texts);
    FindUtf8(bytes, texts);
    SplitOnTypes(texts);
    std::sort(texts.begin(), texts.end(), [](const FoundText& a, const FoundText& b) {
        if (a.offset != b.offset) return a.offset < b.offset;
        return a.text.size() > b.text.size();
    });
    // Two finds at the same place: keep the longer one.
    texts.erase(std::unique(texts.begin(), texts.end(), [](const FoundText& a, const FoundText& b) {
        return a.offset == b.offset;
    }), texts.end());

    std::vector<bool> used(texts.size(), false);
    // Pair a type with the name stored right before it (or right after it).
    auto nameNear = [&](size_t k) -> std::wstring {
        const size_t maxGap = 256;   // bytes
        if (k > 0 && !used[k - 1] && NameLike(texts[k - 1].text) &&
            texts[k].offset - texts[k - 1].offset <= maxGap) {
            used[k - 1] = true;
            return texts[k - 1].text;
        }
        if (k + 1 < texts.size() && !used[k + 1] && NameLike(texts[k + 1].text) &&
            texts[k + 1].offset - texts[k].offset <= maxGap) {
            used[k + 1] = true;
            return texts[k + 1].text;
        }
        return L"";
    };

    for (size_t k = 0; k < texts.size(); ++k) {
        const std::wstring& t = texts[k].text;
        if (IsParentType(t)) {
            used[k] = true;
            NamedType p{nameNear(k), t};
            if (p.name.empty()) p.name = t;
            hints.parents.push_back(p);
        } else if (IsLayerType(t)) {
            used[k] = true;
            NamedType l{nameNear(k), t};
            hints.layers.push_back(l);
            hints.layerParent.push_back(static_cast<int>(hints.parents.size()) - 1);
        }
    }
    return hints;
}

namespace {

// A layer's name often says what it shows ("Health Bar", "Mana", "XP", "Name Text",
// "Health Percent"...). Returns true and fills kind/value when the name is recognised.
// Words like Text, Number or Percent make it a text; otherwise Health/HP, Mana/Power/
// Energy/Rage/Resource and XP make it a bar.
bool GuessFromName(const std::wstring& name, Kind& kind, std::wstring& value) {
    std::wstring n;
    for (wchar_t ch : name) n += static_cast<wchar_t>(towlower(ch));
    std::vector<std::wstring> words(1);
    for (wchar_t ch : n) {
        if (ch == L' ' || ch == L'-' || ch == L'_' || ch == L'/' || ch == L'(' || ch == L')' || ch == L':' || ch == L'.') {
            if (!words.back().empty()) words.emplace_back();
        } else {
            words.back() += ch;
        }
    }
    auto has = [&](std::initializer_list<const wchar_t*> parts) {
        for (const wchar_t* w : parts) {
            if (n.find(w) != std::wstring::npos) return true;
        }
        return false;
    };
    auto word = [&](std::initializer_list<const wchar_t*> list) {
        for (const wchar_t* w : list) {
            if (std::find(words.begin(), words.end(), std::wstring(w)) != words.end()) return true;
        }
        return false;
    };
    const bool health = has({L"health", L"hälsa", L"halsa"}) || word({L"hp"});
    const bool power = has({L"mana", L"power", L"energy", L"rage", L"resource", L"focus bar", L"kraft"});
    const bool xp = has({L"experience", L"erfarenhet"}) || word({L"xp", L"exp"});
    const bool percent = has({L"percent", L"procent", L"%"});
    const bool isText = percent || has({L"text", L"number", L"nummer", L"siffr"});
    if (isText) {
        kind = Kind::Text;
        if (health) { value = percent ? L"health.percent" : L"health"; return true; }
        if (power) { value = percent ? L"power.percent" : L"power"; return true; }
        if (xp) { value = percent ? L"xp.percent" : L"xp"; return true; }
        if (word({L"name", L"namn"})) { value = L"name"; return true; }
        if (word({L"level", L"nivå", L"niva", L"lvl"})) { value = L"level"; return true; }
        // A text about something unknown (a title, a label): not guessed.
    }
    if (health) { kind = Kind::Bar; value = L"health"; return true; }
    if (power) { kind = Kind::Bar; value = L"power"; return true; }
    if (xp) { kind = Kind::Bar; value = L"xp.percent"; return true; }
    if (n == L"name" || n == L"namn") { kind = Kind::Text; value = L"name"; return true; }
    if (n == L"level" || n == L"nivå" || n == L"niva") { kind = Kind::Text; value = L"level"; return true; }
    return false;
}

}  // namespace

int ApplyHints(const ProjectHints& hints, ExportJob& job, bool force) {
    if (!hints.readOk) {
        job.hintStatus = L"Could not read the project file.";
        return 0;
    }
    for (const NamedType& p : hints.parents) {
        if (std::find(job.knownParents.begin(), job.knownParents.end(), p.name) == job.knownParents.end()) {
            job.knownParents.push_back(p.name);
        }
        std::wstring unit = UnitForParentType(p.type);
        if (!unit.empty() && (force || job.parentUnits.find(p.name) == job.parentUnits.end())) {
            job.parentUnits[p.name] = unit;
        }
    }

    if (hints.layers.empty()) {
        job.hintStatus = L"The project file has no layer names I could recognise. Please set the layers by hand.";
        return 0;
    }

    auto applyOne = [&](LayerChoice& c, size_t index, bool pathLine) {
        const NamedType& l = hints.layers[index];
        if (!l.name.empty()) c.name = l.name;
        int p = hints.layerParent[index];
        if (p >= 0 && p < static_cast<int>(hints.parents.size())) c.parent = hints.parents[p].name;
        if (pathLine) {   // a guide line for the bar, not a picture of its own
            c.name += L" (Pathing line)";
            c.kind = Kind::Skip;
            c.value.clear();
            return;
        }
        Kind guessedKind = Kind::Picture;
        std::wstring guessedValue;
        if (GuessFromName(c.name, guessedKind, guessedValue)) {
            c.kind = guessedKind;
            c.value = guessedValue;
            if (c.kind == Kind::Text && c.value == L"name" && c.justify == L"CENTER") c.justify = L"LEFT";   // names read from the left edge
        } else if (l.type == L"Action Layer" || l.type == L"Active Layer" || l.type == L"Progress Bar") {   // the last two in older files
            c.kind = Kind::Bar;
            if (c.value.empty()) c.value = L"health";   // the usual choice; shown in the window to change
        } else if (c.kind == Kind::Bar) {
            c.kind = Kind::Picture;
        }
    };

    // Exact: every shape knows its layer from the file's structure.
    if (!hints.objects.empty()) {
        int applied = 0, missing = 0;
        for (LayerData& data : job.layers) {
            if (data.shapes.empty()) continue;
            auto it = hints.objects.find(data.shapes.front().id);
            if (it == hints.objects.end() || it->second.layer < 0 ||
                it->second.layer >= static_cast<int>(hints.layers.size())) {
                ++missing;
                continue;
            }
            if (data.choice.remembered && !force) continue;
            applyOne(data.choice, static_cast<size_t>(it->second.layer), it->second.pathLine);
            ++applied;
        }
        job.hintStatus = L"Read " + std::to_wstring(hints.parents.size()) + L" frame(s) and " +
                         std::to_wstring(hints.layers.size()) + L" layer(s) from the project file. Please check them.";
        if (missing) {
            job.hintStatus += L" " + std::to_wstring(missing) +
                              L" shape(s) are not in the saved file yet: save the design, then press Read names.";
        }
        return applied;
    }
    if (hints.layers.size() != job.layers.size()) {
        job.hintStatus = L"The project file lists " + std::to_wstring(hints.layers.size()) +
                         L" layers but the design has " + std::to_wstring(job.layers.size()) +
                         L" with shapes in them. Please check the layers by hand.";
        return 0;
    }

    // Layers are matched in creation order: lowest layer id first.
    std::vector<size_t> order(job.layers.size());
    for (size_t i = 0; i < order.size(); ++i) order[i] = i;
    std::stable_sort(order.begin(), order.end(), [&](size_t a, size_t b) {
        return job.layers[a].layerId < job.layers[b].layerId;
    });

    int applied = 0;
    for (size_t i = 0; i < order.size(); ++i) {
        LayerChoice& c = job.layers[order[i]].choice;
        if (c.remembered && !force) continue;
        applyOne(c, i, false);
        ++applied;
    }
    job.hintStatus = L"Read " + std::to_wstring(hints.parents.size()) + L" frame(s) and " +
                     std::to_wstring(hints.layers.size()) + L" layer(s) from the project file. Please check them.";
    return applied;
}

}  // namespace sx
