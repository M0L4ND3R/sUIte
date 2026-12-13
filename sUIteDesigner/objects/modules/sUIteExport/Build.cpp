// sUIte Export module: turns the document (objects + Frames / Layers tree +
// properties) into the design the addon will run.
//
// Everything comes from the snapshot: parent names and types, layer kinds
// (Visual / Action), and the format 6 properties (role, text.value, bar.source,
// portrait.unit, code, settings.links, opacity, bar.lag, ...; see docs/props_v6.md).
// Format 7 adds the page size (screen.width / screen.height). Files saved by
// older designers (format 4 and 5) have no properties; for those, a layer's name
// still gives a hint ("Health Bar", "Name Text", ...), as before.

#include "Model.h"

#include <algorithm>
#include <cmath>
#include <cwctype>
#include <initializer_list>
#include <set>

namespace sx {

// ---------------------------------------------------------------- catalogue

namespace {

void LoadCatalogueFile(const std::wstring& path, std::map<std::wstring, CatalogueEntry>& out) {
    std::string bytes;
    if (!ReadWholeFile(path, bytes, 8ull * 1024 * 1024)) return;
    std::wstring text = FromUtf8(bytes);
    size_t pos = 0;
    while (pos < text.size()) {
        size_t end = text.find(L'\n', pos);
        if (end == std::wstring::npos) end = text.size();
        std::wstring line = text.substr(pos, end - pos);
        pos = end + 1;
        if (!line.empty() && line.back() == L'\r') line.pop_back();
        if (line.empty() || line[0] == L'#') continue;
        size_t a = line.find(L'|');
        if (a == std::wstring::npos) continue;
        size_t b = line.find(L'|', a + 1);
        std::wstring menu = line.substr(0, a);
        std::wstring id = line.substr(a + 1, b == std::wstring::npos ? std::wstring::npos : b - a - 1);
        std::wstring sample = b == std::wstring::npos ? L"" : line.substr(b + 1);
        size_t slash = menu.find_last_of(L'/');
        CatalogueEntry e{slash == std::wstring::npos ? menu : menu.substr(slash + 1), sample};
        if (!id.empty() && out.find(id) == out.end()) out[id] = e;
    }
}

}  // namespace

const Catalogue& Sources() {
    static Catalogue c;
    if (!c.loaded) {
        c.loaded = true;
        std::vector<std::wstring> roots = {AppRoot() + L"\\objects\\data"};
        std::wstring mod = ModuleFolder();   // ...\objects\modules\sUIteExport
        size_t s = mod.find_last_of(L"\\/");
        if (s != std::wstring::npos) {
            std::wstring modules = mod.substr(0, s);
            size_t s2 = modules.find_last_of(L"\\/");
            if (s2 != std::wstring::npos) roots.push_back(modules.substr(0, s2) + L"\\data");
        }
        for (const std::wstring& r : roots) {
            if (!c.texts.empty()) break;
            LoadCatalogueFile(r + L"\\text_sources.txt", c.texts);
            LoadCatalogueFile(r + L"\\bar_sources.txt", c.bars);
            LoadCatalogueFile(r + L"\\settings_sections.txt", c.sections);
        }
    }
    return c;
}

// ---------------------------------------------------------------- small helpers

namespace {

std::wstring Lower(std::wstring s) {
    for (wchar_t& c : s) c = static_cast<wchar_t>(std::towlower(c));
    return s;
}

std::wstring Trim(const std::wstring& s) {
    size_t a = s.find_first_not_of(L" \t\r\n");
    if (a == std::wstring::npos) return L"";
    size_t b = s.find_last_not_of(L" \t\r\n");
    return s.substr(a, b - a + 1);
}

std::vector<std::wstring> Split(const std::wstring& s, wchar_t sep) {
    std::vector<std::wstring> out;
    size_t pos = 0;
    while (pos <= s.size()) {
        size_t e = s.find(sep, pos);
        if (e == std::wstring::npos) e = s.size();
        std::wstring part = Trim(s.substr(pos, e - pos));
        if (!part.empty()) out.push_back(part);
        pos = e + 1;
    }
    return out;
}

double ToNumber(const std::wstring& s, double fallback) {
    if (s.empty()) return fallback;
    // Always '.' as the decimal point, whatever the system's locale says.
    double v = 0, frac = 0, scale = 1;
    bool neg = false, any = false, dot = false;
    for (size_t i = 0; i < s.size(); ++i) {
        wchar_t c = s[i];
        if (i == 0 && (c == L'-' || c == L'+')) { neg = c == L'-'; continue; }
        if (c == L'.' && !dot) { dot = true; continue; }
        if (c < L'0' || c > L'9') break;
        any = true;
        if (dot) { scale /= 10; frac += (c - L'0') * scale; }
        else v = v * 10 + (c - L'0');
    }
    if (!any) return fallback;
    v += frac;
    return neg ? -v : v;
}

bool IsColor(const std::wstring& s) {
    if (s.size() != 7 || s[0] != L'#') return false;
    for (size_t i = 1; i < 7; ++i) {
        if (!std::iswxdigit(s[i])) return false;
    }
    return true;
}

std::wstring IdFrom(const std::wstring& name, const wchar_t* fallback) {
    std::wstring id;
    for (wchar_t c : name) {
        if ((c >= L'a' && c <= L'z') || (c >= L'0' && c <= L'9')) id.push_back(c);
        else if (c >= L'A' && c <= L'Z') id.push_back(static_cast<wchar_t>(c - L'A' + L'a'));
        else if (!id.empty() && id.back() != L'_') id.push_back(L'_');
    }
    while (!id.empty() && id.back() == L'_') id.pop_back();
    if (id.size() > 40) id.resize(40);
    return id.empty() ? fallback : id;
}

std::wstring Unique(const std::wstring& base, std::set<std::wstring>& used) {
    std::wstring id = base;
    for (int n = 2; used.count(id); ++n) id = base + L"_" + std::to_wstring(n);
    used.insert(id);
    return id;
}

bool Has(const std::wstring& lowerText, std::initializer_list<const wchar_t*> parts) {
    for (const wchar_t* p : parts) {
        if (lowerText.find(p) != std::wstring::npos) return true;
    }
    return false;
}

// The unit a parent follows by default, from its frame type.
std::wstring UnitForType(const std::wstring& type, std::wstring& group) {
    std::wstring t = Lower(type);
    group.clear();
    // Bars and windows follow no unit ("Pet Bar" is the pet's action bar, not the Pet Frame).
    if (Has(t, {L" bar", L"window", L"meter", L"menu"})) return L"";
    if (Has(t, {L"party"})) { group = L"party"; return L"party1"; }
    if (Has(t, {L"raid"})) { group = L"raid"; return L"raid1"; }
    if (Has(t, {L"boss"})) { group = L"boss"; return L"boss1"; }
    if (Has(t, {L"arena"})) { group = L"arena"; return L"arena1"; }
    if (Has(t, {L"target of target", L"targettarget", L"target target"})) return L"targettarget";
    if (Has(t, {L"focus target", L"focustarget"})) return L"focustarget";
    if (Has(t, {L"player"})) return L"player";
    if (Has(t, {L"target"})) return L"target";
    if (Has(t, {L"focus"})) return L"focus";
    if (Has(t, {L"pet"})) return L"pet";
    return L"";
}

bool KnownUnit(const std::wstring& u) {
    static const std::set<std::wstring> fixed = {L"player", L"target", L"targettarget", L"focus", L"focustarget", L"pet"};
    if (fixed.count(u)) return true;
    auto numbered = [&](const wchar_t* prefix, int lo, int hi) {
        size_t n = std::wcslen(prefix);
        if (u.compare(0, n, prefix) != 0 || u.size() == n) return false;
        int v = static_cast<int>(ToNumber(u.substr(n), -1));
        return v >= lo && v <= hi && std::to_wstring(v) == u.substr(n);
    };
    return numbered(L"party", 1, 4) || numbered(L"raid", 1, 40) || numbered(L"boss", 1, 8) || numbered(L"arena", 1, 5);
}

// Old files (no properties): a layer's name often says what it is.
// Returns true and fills role + value: for a bar the stat, for a text the template.
bool GuessFromName(const std::wstring& name, const std::wstring& unit, bool actionLayer, Role& role,
                   std::wstring& value) {
    std::wstring n = Lower(name);
    std::vector<std::wstring> words(1);
    for (wchar_t ch : n) {
        if (ch == L' ' || ch == L'-' || ch == L'_' || ch == L'/' || ch == L'(' || ch == L')' || ch == L':' || ch == L'.') {
            if (!words.back().empty()) words.emplace_back();
        } else {
            words.back() += ch;
        }
    }
    auto word = [&](std::initializer_list<const wchar_t*> list) {
        for (const wchar_t* w : list) {
            if (std::find(words.begin(), words.end(), std::wstring(w)) != words.end()) return true;
        }
        return false;
    };
    const std::wstring u = unit.empty() ? L"player" : unit;
    const bool health = Has(n, {L"health", L"hälsa", L"halsa"}) || word({L"hp"});
    const bool power = Has(n, {L"mana", L"power", L"energy", L"rage", L"resource", L"kraft"});
    const bool xp = Has(n, {L"experience", L"erfarenhet"}) || word({L"xp", L"exp"});
    const bool cast = Has(n, {L"cast"});
    const bool percent = Has(n, {L"percent", L"procent", L"%"});
    const bool isText = !actionLayer && (percent || Has(n, {L"text", L"number", L"nummer", L"siffr"}));
    if (isText) {
        role = Role::Text;
        std::wstring fmt = percent ? L".percent" : L"";
        if (health) { value = L"{uf." + u + L".health" + fmt + L"}"; return true; }
        if (power) { value = L"{uf." + u + L".power" + fmt + L"}"; return true; }
        if (xp) { value = L"{uf.player.xp" + fmt + L"}"; return true; }
        if (word({L"name", L"namn"})) { value = L"{uf." + u + L".name}"; return true; }
        if (word({L"level", L"nivå", L"niva", L"lvl"})) { value = L"{uf." + u + L".level}"; return true; }
        return false;
    }
    if (actionLayer) {
        role = Role::Bar;
        if (power) value = L"uf." + u + L".power";
        else if (xp) value = L"uf.player.xp";
        else if (cast) value = L"uf." + u + L".cast";
        else value = L"uf." + u + L".health";
        return true;
    }
    if (n == L"name" || n == L"namn") { role = Role::Text; value = L"{uf." + u + L".name}"; return true; }
    if (n == L"level" || n == L"nivå" || n == L"niva") { role = Role::Text; value = L"{uf." + u + L".level}"; return true; }
    return false;
}

Role RoleFrom(const std::wstring& r) {
    std::wstring s = Lower(Trim(r));
    if (s == L"text") return Role::Text;
    if (s == L"portrait") return Role::Portrait;
    if (s == L"elite") return Role::Elite;
    if (s == L"map" || s == L"minimap") return Role::Map;
    if (s == L"actionbar") return Role::ActionBar;
    if (s == L"aura") return Role::Aura;
    if (s == L"meter") return Role::Meter;
    if (s == L"custom") return Role::Custom;
    if (s == L"bar") return Role::Bar;
    if (s == L"casticon") return Role::CastIcon;
    if (s == L"chat") return Role::Chat;
    if (s == L"chatinput") return Role::ChatInput;
    if (s == L"questlist") return Role::QuestList;
    if (s == L"button") return Role::Button;
    if (s == L"micromenu") return Role::MicroMenu;
    if (s == L"bags") return Role::Bags;
    return Role::Picture;
}

const wchar_t* RoleLabel(Role r) {
    switch (r) {
        case Role::Bar: return L"bar";
        case Role::Text: return L"text";
        case Role::Portrait: return L"portrait";
        case Role::Elite: return L"elite icon";
        case Role::Map: return L"minimap";
        case Role::ActionBar: return L"action bar";
        case Role::Aura: return L"auras";
        case Role::Meter: return L"meter";
        case Role::Custom: return L"custom code";
        case Role::CastIcon: return L"cast icon";
        case Role::Chat: return L"chat (the real chat moves here)";
        case Role::ChatInput: return L"chat input line";
        case Role::QuestList: return L"quest list";
        case Role::Button: return L"button";
        case Role::MicroMenu: return L"micro menu (the real micro buttons move here)";
        case Role::Bags: return L"bag buttons (the real bag buttons move here)";
        default: return L"picture";
    }
}

// ---- 2.2.0 (sUIte 0.4.0): window skins, replaced Blizzard frames, buttons

struct SkinDefault {
    const wchar_t* type;
    const wchar_t* frames;   // ';'-separated, the first that exists in game wins
};
const SkinDefault kSkinDefaults[] = {
    {L"Game Menu", L"GameMenuFrame"},
    {L"Character Window", L"CharacterFrame"},
    {L"Spellbook", L"PlayerSpellsFrame;SpellBookFrame"},
    {L"Talents", L"PlayerSpellsFrame;ClassTalentFrame;PlayerTalentFrame;TalentFrame"},
    {L"Quest Log", L"QuestLogFrame;QuestMapFrame;WorldMapFrame"},
    {L"Social Window", L"FriendsFrame"},
    {L"Guild Window", L"CommunitiesFrame;GuildFrame"},
    {L"Group Finder", L"PVEFrame;LFGParentFrame;LFDParentFrame"},
    {L"PvP Window", L"PVPUIFrame;PVPFrame;PVPParentFrame"},
    {L"Collections", L"CollectionsJournal"},
    {L"Achievements", L"AchievementFrame"},
    {L"Calendar", L"CalendarFrame"},
    {L"Bag Window", L"ContainerFrameCombinedBags;ContainerFrame1"},
    {L"Bank", L"BankFrame"},
    {L"Mail", L"MailFrame"},
    {L"Merchant", L"MerchantFrame"},
    {L"Auction House", L"AuctionHouseFrame;AuctionFrame"},
    {L"Trade", L"TradeFrame"},
    {L"Gossip", L"GossipFrame"},
    {L"Quest Dialog", L"QuestFrame"},
    {L"Loot Window", L"LootFrame"},
    {L"Professions", L"ProfessionsFrame;TradeSkillFrame"},
    {L"Macros", L"MacroFrame"},
    {L"Game Settings", L"SettingsPanel;InterfaceOptionsFrame"},
    {L"Dungeon Journal", L"EncounterJournal"},
    {L"Dressing Room", L"DressUpFrame"},
    {L"Inspect", L"InspectFrame"},
    {L"Help", L"HelpFrame"},
    {L"Stable", L"StableFrame;PetStableFrame"},
    {L"Trainer", L"ClassTrainerFrame"},
    {L"Map", L"WorldMapFrame"},
};

const std::set<std::wstring>& ButtonActions() {
    static const std::set<std::wstring> a = {
        L"settings", L"menu", L"character", L"spellbook", L"talents", L"questlog", L"worldmap", L"social", L"guild",
        L"lfg", L"pvp", L"collections", L"achievements", L"calendar", L"bags", L"macros", L"keybinds", L"help",
        L"shop", L"close",
    };
    return a;
}

// A button without button.action: a guess from its name ("Close", "Bag", "Map"...), else the sUIte settings.
std::wstring ButtonActionFromName(const std::wstring& name) {
    std::wstring n = Lower(name);
    struct Hint { const wchar_t* word; const wchar_t* action; };
    static const Hint hints[] = {
        {L"close", L"close"}, {L"settings", L"settings"}, {L"gear", L"settings"}, {L"option", L"settings"},
        {L"game menu", L"menu"}, {L"menu", L"menu"}, {L"character", L"character"}, {L"spellbook", L"spellbook"},
        {L"spell", L"spellbook"}, {L"talent", L"talents"}, {L"quest", L"questlog"}, {L"map", L"worldmap"},
        {L"social", L"social"}, {L"friend", L"social"}, {L"guild", L"guild"}, {L"group finder", L"lfg"},
        {L"lfg", L"lfg"}, {L"dungeon", L"lfg"}, {L"pvp", L"pvp"}, {L"collection", L"collections"},
        {L"mount", L"collections"}, {L"achievement", L"achievements"}, {L"calendar", L"calendar"}, {L"bag", L"bags"},
        {L"macro", L"macros"}, {L"keybind", L"keybinds"}, {L"binding", L"keybinds"}, {L"help", L"help"},
        {L"shop", L"shop"}, {L"store", L"shop"},
    };
    for (const Hint& h : hints) {
        if (n.find(h.word) != std::wstring::npos) return h.action;
    }
    return L"settings";
}

void AddUnique(std::vector<std::wstring>& list, std::initializer_list<const wchar_t*> names) {
    for (const wchar_t* n : names) {
        if (std::find(list.begin(), list.end(), std::wstring(n)) == list.end()) list.push_back(n);
    }
}

// The Blizzard frames a parent replaces (EXPORT_FORMAT.md, "replaces"; only written when hide.others is on).
// Every name is listed; the addon skips names that don't exist on the client.
std::vector<std::wstring> ReplacedFrames(const OutParent& p) {
    std::vector<std::wstring> out;
    if (p.settingsWindow || !p.skinFrames.empty()) return out;
    const std::wstring t = Lower(p.type);
    auto hasRole = [&](Role r) {
        for (const OutLayer& l : p.layers) {
            if (l.role == r) return true;
        }
        return false;
    };
    auto hasSource = [&](const wchar_t* source) {
        for (const OutLayer& l : p.layers) {
            if (l.role == Role::Bar && l.source == source) return true;
        }
        return false;
    };
    if (p.group == L"party") {
        AddUnique(out, {L"PartyFrame", L"PartyMemberFrame1", L"PartyMemberFrame2", L"PartyMemberFrame3",
                        L"PartyMemberFrame4", L"CompactPartyFrame"});
    } else if (p.group == L"raid") {
        AddUnique(out, {L"CompactRaidFrameContainer", L"CompactRaidFrameManager"});
    } else if (p.group == L"boss") {
        AddUnique(out, {L"BossTargetFrameContainer", L"Boss1TargetFrame", L"Boss2TargetFrame", L"Boss3TargetFrame",
                        L"Boss4TargetFrame", L"Boss5TargetFrame"});
    } else if (p.group == L"arena") {
        AddUnique(out, {L"ArenaEnemyFramesContainer", L"ArenaEnemyFrames"});
    } else if (p.unit == L"player") {
        AddUnique(out, {L"PlayerFrame"});
        if (hasSource(L"uf.player.cast")) AddUnique(out, {L"PlayerCastingBarFrame", L"CastingBarFrame"});
    } else if (p.unit == L"target") {
        AddUnique(out, {L"TargetFrame", L"ComboFrame"});
        if (hasSource(L"uf.target.cast")) AddUnique(out, {L"TargetFrameSpellBar"});
    } else if (p.unit == L"targettarget") {
        AddUnique(out, {L"TargetFrameToT"});
    } else if (p.unit == L"focus") {
        AddUnique(out, {L"FocusFrame"});
    } else if (p.unit == L"focustarget") {
        AddUnique(out, {L"FocusFrameToT"});
    } else if (p.unit == L"pet") {
        AddUnique(out, {L"PetFrame"});
    }
    const bool actionBars = t == L"action bars";
    if (actionBars) {
        AddUnique(out, {L"MainMenuBar", L"MainActionBar", L"MainMenuBarArtFrame", L"MultiBarBottomLeft",
                        L"MultiBarBottomRight", L"MultiBarRight", L"MultiBarLeft", L"MultiBar5", L"MultiBar6",
                        L"MultiBar7", L"StanceBar", L"StanceBarFrame", L"PetActionBar", L"PetActionBarFrame",
                        L"PossessBar", L"PossessBarFrame"});
    } else {
        // action bar layers in another parent: the Blizzard bars they take over
        for (const OutLayer& l : p.layers) {
            if (l.role != Role::ActionBar) continue;
            if (l.bar == L"1") AddUnique(out, {L"MainMenuBar", L"MainActionBar", L"MainMenuBarArtFrame"});
            else if (l.bar == L"2") AddUnique(out, {L"MultiBarBottomLeft"});
            else if (l.bar == L"3") AddUnique(out, {L"MultiBarBottomRight"});
            else if (l.bar == L"4") AddUnique(out, {L"MultiBarRight"});
            else if (l.bar == L"5") AddUnique(out, {L"MultiBarLeft"});
            else if (l.bar == L"6") AddUnique(out, {L"MultiBar5"});
            else if (l.bar == L"7") AddUnique(out, {L"MultiBar6"});
            else if (l.bar == L"8") AddUnique(out, {L"MultiBar7"});
            else if (l.bar == L"pet") AddUnique(out, {L"PetActionBar", L"PetActionBarFrame"});
            else if (l.bar == L"stance") AddUnique(out, {L"StanceBar", L"StanceBarFrame"});
        }
    }
    if (t == L"pet bar") AddUnique(out, {L"PetActionBar", L"PetActionBarFrame"});
    if (t == L"stance bar") AddUnique(out, {L"StanceBar", L"StanceBarFrame"});
    if (t == L"micro menu" || hasRole(Role::MicroMenu)) AddUnique(out, {L"MicroMenuContainer", L"MicroMenu", L"MicroButtonAndBagsBar"});
    if (hasRole(Role::Bags)) AddUnique(out, {L"BagsBar"});
    if (t == L"cast bar") AddUnique(out, {L"PlayerCastingBarFrame", L"CastingBarFrame"});
    if (t == L"xp bar") {
        AddUnique(out, {L"MainStatusTrackingBarContainer", L"SecondaryStatusTrackingBarContainer",
                        L"StatusTrackingBarManager", L"MainMenuExpBar", L"ReputationWatchBar", L"MainMenuBarMaxLevelBar"});
    }
    if (t == L"reputation bar") AddUnique(out, {L"ReputationWatchBar", L"SecondaryStatusTrackingBarContainer"});
    if (t == L"mini map") {
        AddUnique(out, {L"MinimapBorder", L"MinimapBorderTop", L"MinimapZoneTextButton", L"MinimapCluster.BorderTop",
                        L"MiniMapWorldMapButton", L"MinimapToggleButton", L"MinimapZoomIn", L"MinimapZoomOut",
                        L"GameTimeFrame"});
    }
    if (t == L"chat widget" || hasRole(Role::Chat)) {
        // the real chat is moved in; only its side buttons are hidden
        AddUnique(out, {L"ChatFrameMenuButton", L"ChatFrameChannelButton", L"QuickJoinToastButton", L"ChatFrame1ButtonFrame"});
    }
    if (t == L"quest tracker") AddUnique(out, {L"ObjectiveTrackerFrame", L"QuestWatchFrame", L"WatchFrame"});
    if (t == L"buff bar") AddUnique(out, {L"BuffFrame"});
    if (t == L"debuff bar") AddUnique(out, {L"DebuffFrame"});
    return out;
}

// Replaces {id} tokens with the catalogue's sample values; collects unknown ids.
std::wstring PreviewText(const std::wstring& tmpl, std::vector<std::wstring>& unknown) {
    const Catalogue& cat = Sources();
    std::wstring out;
    size_t pos = 0;
    while (pos < tmpl.size()) {
        size_t a = tmpl.find(L'{', pos);
        if (a == std::wstring::npos) { out += tmpl.substr(pos); break; }
        size_t b = tmpl.find(L'}', a + 1);
        if (b == std::wstring::npos) { out += tmpl.substr(pos); break; }
        out += tmpl.substr(pos, a - pos);
        std::wstring id = tmpl.substr(a + 1, b - a - 1);
        auto it = cat.texts.find(id);
        if (it != cat.texts.end()) out += it->second.sample;
        else if (cat.loaded && !cat.texts.empty()) unknown.push_back(id);
        pos = b + 1;
    }
    return out;
}

// "uf.player.health" -> "Player Health"
std::wstring SourceLabel(const std::wstring& id) {
    const Catalogue& cat = Sources();
    auto it = cat.bars.find(id);
    if (it != cat.bars.end()) return it->second.label;
    return id;
}

bool IsPathLine(const Shape& s, const TreeItem& layer) {
    return layer.kind == 4 && s.type == 2 && !s.closed;
}

bool EndsWith(const std::wstring& s, const std::wstring& tail) {
    return s.size() >= tail.size() && s.compare(s.size() - tail.size(), tail.size(), tail) == 0;
}

// "opacity" (0-100, default 100) as 0..1.
double Opacity(const TreeItem& it) {
    double v = ToNumber(Trim(it.Prop(L"opacity")), 100);
    return std::max(0.0, std::min(100.0, v)) / 100.0;
}

std::wstring Percent(double alpha) {
    return std::to_wstring(static_cast<int>(std::lround(alpha * 100))) + L"%";
}

}  // namespace

std::wstring SafeName(const std::wstring& name) {
    std::wstring safe;
    for (wchar_t c : name) {
        if ((c >= L'a' && c <= L'z') || (c >= L'A' && c <= L'Z') || (c >= L'0' && c <= L'9') || c == L'_' || c == L'-') {
            safe.push_back(c);
        } else if ((c == L' ' || c == L'.') && !safe.empty() && safe.back() != L'_') {
            safe.push_back(L'_');
        } else if (c == 0xE5 || c == 0xE4) {
            safe.push_back(L'a');   // å ä
        } else if (c == 0xF6) {
            safe.push_back(L'o');   // ö
        } else if (c == 0xC5 || c == 0xC4) {
            safe.push_back(L'A');
        } else if (c == 0xD6) {
            safe.push_back(L'O');
        }
    }
    while (!safe.empty() && (safe.back() == L'_' || safe.back() == L'-')) safe.pop_back();
    if (safe.size() > 48) safe.resize(48);
    if (safe.empty() || Lower(safe) == L"designs") safe = L"MyDesign";
    return safe;
}

// ---------------------------------------------------------------- custom code check

std::wstring CheckCustomCode(const std::wstring& code) {
    static const std::set<std::wstring> blocked = {
        L"loadstring", L"load", L"dofile", L"require", L"getfenv", L"setfenv", L"rawset", L"rawget", L"debug",
        L"io", L"os", L"_G", L"RunScript", L"SendAddonMessage", L"SendChatMessage", L"ChatThrottleLib",
        // keep in step with BLOCKED_NAMES in AddOns/sUIte/Sandbox.lua
        L"getmetatable", L"hooksecurefunc", L"securecall", L"issecure", L"CreateMacro", L"EditMacro",
        L"SetBinding", L"SetBindingClick", L"SetOverrideBinding", L"SetOverrideBindingClick", L"C_ChatInfo",
        L"BNSendWhisper", L"BNSendGameData", L"GuildRoster", L"InviteUnit",
    };
    static const wchar_t* const patterns[] = {L"://", L"www.", L".exe", L".dll", L"..\\", L"c:\\"};
    int line = 1;
    size_t i = 0, n = code.size();
    auto checkText = [&](const std::wstring& text, int atLine) -> std::wstring {
        std::wstring low = Lower(text);
        for (const wchar_t* p : patterns) {
            size_t f = low.find(p);
            if (f != std::wstring::npos) {
                int l = atLine;
                for (size_t k = 0; k < f; ++k) {
                    if (text[k] == L'\n') ++l;
                }
                return L"line " + std::to_wstring(l) + L" contains \"" + p +
                       L"\" (web addresses and file paths are blocked in custom code)";
            }
        }
        return L"";
    };
    auto longBracket = [&](size_t at, int& level) {   // at points to '['; returns true for [[ or [=[
        size_t k = at + 1;
        level = 0;
        while (k < n && code[k] == L'=') { ++level; ++k; }
        return k < n && code[k] == L'[';
    };
    auto skipLong = [&](size_t& k, int level, std::wstring* text) {   // k after the opening bracket
        std::wstring close = L"]" + std::wstring(static_cast<size_t>(level), L'=') + L"]";
        size_t e = code.find(close, k);
        if (e == std::wstring::npos) e = n;
        if (text) *text = code.substr(k, e - k);
        for (size_t q = k; q < e; ++q) {
            if (code[q] == L'\n') ++line;
        }
        k = std::min(n, e + close.size());
    };
    while (i < n) {
        wchar_t c = code[i];
        if (c == L'\n') { ++line; ++i; continue; }
        if (c == L'-' && i + 1 < n && code[i + 1] == L'-') {   // comment
            int level = 0;
            if (i + 2 < n && code[i + 2] == L'[' && longBracket(i + 2, level)) {
                size_t k = i + 4 + static_cast<size_t>(level);
                skipLong(k, level, nullptr);
                i = k;
            } else {
                while (i < n && code[i] != L'\n') ++i;
            }
            continue;
        }
        if (c == L'"' || c == L'\'') {   // short string
            int startLine = line;
            std::wstring text;
            size_t k = i + 1;
            while (k < n && code[k] != c && code[k] != L'\n') {
                if (code[k] == L'\\' && k + 1 < n) { text.push_back(code[k]); ++k; }
                text.push_back(code[k]);
                ++k;
            }
            i = k + 1;
            std::wstring why = checkText(text, startLine);
            if (!why.empty()) return why;
            continue;
        }
        int level = 0;
        if (c == L'[' && longBracket(i, level)) {   // long string
            int startLine = line;
            size_t k = i + 2 + static_cast<size_t>(level);
            std::wstring text;
            skipLong(k, level, &text);
            i = k;
            std::wstring why = checkText(text, startLine);
            if (!why.empty()) return why;
            continue;
        }
        if (std::iswalpha(c) || c == L'_') {
            size_t k = i;
            while (k < n && (std::iswalnum(code[k]) || code[k] == L'_')) ++k;
            std::wstring word = code.substr(i, k - i);
            std::wstring low = Lower(word);
            if (blocked.count(word) || low == L"http" || low == L"https") {
                return L"line " + std::to_wstring(line) + L" uses \"" + word + L"\", which is blocked in custom code";
            }
            i = k;
            continue;
        }
        // code outside strings: the path and address patterns are blocked there too
        if (c == L':' || c == L'.' || c == L'w' || c == L'W' || c == L'c' || c == L'C') {
            std::wstring why = checkText(code.substr(i, 4), line);
            if (!why.empty()) return why;
        }
        ++i;
    }
    return L"";
}

// ---------------------------------------------------------------- window skins and hidden elements

std::vector<std::wstring> DefaultSkinFrames(const std::wstring& type) {
    std::wstring t = Lower(Trim(type));
    for (const SkinDefault& s : kSkinDefaults) {
        if (Lower(s.type) == t) return Split(s.frames, L';');
    }
    return {};
}

std::vector<std::wstring> HiddenElements(const Doc& doc) {
    std::set<uint64_t> withShapes;
    for (const Shape& s : doc.objects) {
        if (s.visible && s.nodes.size() >= 2) withShapes.insert(s.layerId);
    }
    std::map<uint64_t, const TreeItem*> parents;
    for (const TreeItem& it : doc.tree) {
        if (it.kind == 1) parents[it.id] = &it;
    }
    // something of it would be exported: a shape, or custom code
    auto exportable = [&](const TreeItem& layer) {
        return withShapes.count(layer.id) > 0 || Lower(Trim(layer.Prop(L"role"))) == L"custom";
    };
    std::vector<std::wstring> names;
    for (const TreeItem& pt : doc.tree) {
        if (pt.kind != 1 || pt.visible) continue;
        bool any = false;
        for (const TreeItem& l : doc.tree) {
            if (l.kind != 1 && l.parent == pt.id && exportable(l)) any = true;
        }
        if (any) names.push_back(pt.name.empty() ? (pt.type.empty() ? L"Frame" : pt.type) : pt.name);
    }
    for (const TreeItem& l : doc.tree) {
        if (l.kind == 1 || l.visible || !exportable(l)) continue;
        auto p = parents.find(l.parent);
        if (p == parents.end() || !p->second->visible) continue;   // covered by its hidden parent
        names.push_back(l.name.empty() ? (l.kind == 4 ? L"Action Layer" : L"Visual Layer") : l.name);
    }
    return names;
}

std::wstring HiddenQuestion(const std::vector<std::wstring>& names) {
    if (names.empty()) return L"";
    std::vector<std::wstring> shown = names;
    std::wstring more;
    if (names.size() > 6) {
        shown.resize(5);
        more = std::to_wstring(names.size() - 5) + L" more";
    }
    std::wstring list;
    std::vector<std::wstring> parts = shown;
    if (!more.empty()) parts.push_back(more);
    for (size_t i = 0; i < parts.size(); ++i) {
        if (i > 0) list += i + 1 == parts.size() ? L" and " : L", ";
        list += parts[i];
    }
    if (names.size() == 1) return list + L" is hidden here. Do you want to deactivate it in-game too?";
    return list + L" are hidden here. Do you want to deactivate them in-game too?";
}

// ---------------------------------------------------------------- the design

Design BuildDesign(const Doc& doc, const std::wstring& name, bool disableHidden) {
    Design d;
    d.name = Trim(name).empty() ? L"My Design" : Trim(name);
    d.safe = SafeName(d.name);
    d.pageW = doc.pageW;
    d.pageH = doc.pageH;
    const Catalogue& cat = Sources();

    std::map<uint64_t, const TreeItem*> items;
    for (const TreeItem& it : doc.tree) items[it.id] = &it;
    std::map<uint64_t, std::vector<const Shape*>> byLayer;
    for (const Shape& s : doc.objects) {
        if (!s.visible || s.nodes.size() < 2) continue;
        byLayer[s.layerId].push_back(&s);
    }

    std::set<std::wstring> parentIds;
    std::map<uint64_t, size_t> parentIndexByTree;
    for (const TreeItem& pt : doc.tree) {
        if (pt.kind != 1) continue;
        std::wstring pname = pt.name.empty() ? (pt.type.empty() ? L"Frame" : pt.type) : pt.name;
        OutParent p;
        // Eye closed in the designer: exported switched off (disabled) or as normal, as the person chose.
        p.disabled = !pt.visible && disableHidden;
        p.item = &pt;
        p.name = pname;
        p.type = pt.type.empty() ? L"Custom" : pt.type;
        p.id = Unique(IdFrom(pname, L"frame"), parentIds);
        std::wstring group;
        std::wstring typeUnit = UnitForType(p.type, group);
        p.group = group;
        std::wstring unit = Lower(Trim(pt.Prop(L"unit")));
        if (!unit.empty() && !KnownUnit(unit)) {
            d.warnings.push_back(L"Frame '" + pname + L"' follows an unknown unit '" + unit + L"'; it was ignored.");
            unit.clear();
        }
        p.unit = unit.empty() ? typeUnit : unit;
        if (!p.group.empty()) {
            int def = p.group == L"party" ? 4 : p.group == L"raid" ? 20 : p.group == L"boss" ? 5 : 3;
            int hi = p.group == L"party" ? 4 : p.group == L"raid" ? 40 : p.group == L"boss" ? 8 : 5;
            p.groupCount = std::max(1, std::min(hi, static_cast<int>(ToNumber(pt.Prop(L"group.count"), def))));
        }
        std::wstring lt = Lower(p.type);
        p.settingsWindow = lt.find(L"settings") != std::wstring::npos && lt != L"game settings";   // Game Settings is a window skin
        if (p.settingsWindow) {
            p.unit.clear();
            p.links = Split(pt.Prop(L"settings.links"), L';');
            p.sections = Split(pt.Prop(L"settings.sections"), L';');
            for (const std::wstring& s : p.sections) {
                if (cat.loaded && !cat.sections.empty() && !cat.sections.count(s)) {
                    d.warnings.push_back(L"Settings Window '" + pname + L"' lists an unknown section '" + s + L"'.");
                }
            }
        }
        // actionbar.count on the parent is no longer used: every action bar layer is one Blizzard bar.
        p.actionbarButtons = std::max(1, std::min(12, static_cast<int>(ToNumber(pt.Prop(L"actionbar.buttons"), 12))));
        p.hideOthers = Trim(pt.Prop(L"hide.others", L"1")) != L"0";
        // Window skin: skin.frame, or the type's default frames.
        p.skinFrames = Split(pt.Prop(L"skin.frame"), L';');
        if (p.skinFrames.empty() && !p.settingsWindow) p.skinFrames = DefaultSkinFrames(p.type);
        for (std::wstring& f : p.skinFrames) {
            std::wstring clean;
            for (wchar_t c : f) {
                if (std::iswalnum(c) || c == L'_' || c == L'.') clean.push_back(c);
            }
            if (clean != f) d.warnings.push_back(L"Frame '" + pname + L"': the window name '" + f + L"' may only hold letters, digits, _ and '.'; it was read as '" + clean + L"'.");
            f = clean;
        }
        p.skinFrames.erase(std::remove(p.skinFrames.begin(), p.skinFrames.end(), std::wstring()), p.skinFrames.end());
        if (!p.skinFrames.empty()) {
            p.unit.clear();
            p.group.clear();
            p.skinStrip = Trim(pt.Prop(L"skin.strip", L"1")) != L"0";
        }
        if (p.group == L"raid") p.when = Lower(Trim(pt.Prop(L"group.when"))) == L"always" ? L"always" : L"raid";
        const double parentAlpha = Opacity(pt);

        // Layers in drawing order (the order their shapes appear in the document).
        std::vector<const TreeItem*> layerItems;
        for (const TreeItem& lt2 : doc.tree) {
            if (lt2.kind != 1 && lt2.parent == pt.id) layerItems.push_back(&lt2);
        }
        auto firstOrder = [&](const TreeItem* l) {
            auto it = byLayer.find(l->id);
            if (it == byLayer.end() || it->second.empty()) return static_cast<size_t>(-1);
            return it->second.front()->order;
        };
        std::stable_sort(layerItems.begin(), layerItems.end(),
                         [&](const TreeItem* a, const TreeItem* b) { return firstOrder(a) < firstOrder(b); });

        std::vector<std::wstring> lines;
        std::vector<std::pair<size_t, size_t>> barLines;   // action bar layer index -> its summary line
        std::set<std::wstring> layerIds;
        const std::wstring partUnit = p.unit.empty() ? L"player" : p.unit;
        for (const TreeItem* lt2 : layerItems) {
            const TreeItem& li = *lt2;
            std::wstring lname = li.name.empty() ? (li.kind == 4 ? L"Action Layer" : L"Visual Layer") : li.name;
            std::wstring label = L"'" + lname + L"' in '" + pname + L"'";
            OutLayer l;
            l.disabled = !li.visible && disableHidden;
            l.item = &li;
            l.name = lname;
            l.id = Unique(IdFrom(lname, L"layer"), layerIds);
            // Effective opacity: layer x parent, unless the layer has Limit Break (opacity.break = 1).
            l.alpha = li.Prop(L"opacity.break") == L"1" ? Opacity(li) : Opacity(li) * parentAlpha;
            const bool action = li.kind == 4 || li.type == L"Action Layer" || li.type == L"Active Layer" ||
                                li.type == L"Progress Bar";
            for (const Shape* s : byLayer[li.id]) {
                if (action && IsPathLine(*s, li)) {
                    if (!l.pathLine) l.pathLine = s;
                    continue;
                }
                l.shapes.push_back(s);
            }
            std::wstring roleProp = li.Prop(L"role");
            l.role = action ? Role::Bar : RoleFrom(roleProp);
            if (action && !Trim(roleProp).empty() && RoleFrom(roleProp) != Role::Picture) l.role = RoleFrom(roleProp);
            std::wstring guessed;
            bool hasProps = !li.props.empty();
            if (!hasProps) {
                Role r = l.role;
                if (GuessFromName(lname, partUnit, action, r, guessed)) l.role = r;
            }

            Box box;
            double pad = 1;
            for (const Shape* s : l.shapes) {
                box.Add(s->box);
                pad = std::max(pad, s->strokeWidth / 2 + 1);
                if (s->strokeWidth > 0) l.hasStroke = true;
            }
            if (box.empty) {
                if (l.role == Role::Custom) {
                    l.x0 = l.y0 = 0;
                    l.x1 = l.y1 = 1;   // placed on the parent's box later
                } else {
                    lines.push_back(L"  " + lname + L": has no visible shape, not exported");
                    continue;
                }
            } else {
                l.x0 = static_cast<int>(std::floor(box.x0 - pad));
                l.y0 = static_cast<int>(std::floor(box.y0 - pad));
                l.x1 = std::max(l.x0 + 1, static_cast<int>(std::ceil(box.x1 + pad)));
                l.y1 = std::max(l.y0 + 1, static_cast<int>(std::ceil(box.y1 + pad)));
            }

            std::wstring line = L"  " + lname + L": " + RoleLabel(l.role);
            switch (l.role) {
                case Role::Bar: {
                    l.source = Trim(li.Prop(L"bar.source"));
                    if (l.source.empty()) l.source = guessed.empty() ? L"uf." + partUnit + L".health" : guessed;
                    if (cat.loaded && !cat.bars.empty() && !cat.bars.count(l.source)) {
                        d.warnings.push_back(label + L" tracks '" + l.source + L"', which is not in bar_sources.txt.");
                    }
                    bool health = l.source.size() > 7 && l.source.compare(l.source.size() - 7, 7, L".health") == 0;
                    l.heal = li.Prop(L"bar.heal", health ? L"1" : L"0") == L"1";
                    l.absorb = li.Prop(L"bar.absorb", health ? L"1" : L"0") == L"1";
                    l.bg = li.Prop(L"bar.bg", L"1") != L"0";
                    std::wstring hc = li.Prop(L"bar.heal.color"), ac = li.Prop(L"bar.absorb.color");
                    if (IsColor(hc)) l.healColor = hc;
                    if (IsColor(ac)) l.absorbColor = ac;
                    // Cast bars: Lag Bar (latency zone) and spark. XP bars: rested XP after the fill.
                    const bool cast = EndsWith(l.source, L".cast");
                    const bool xp = l.source == L"uf.player.xp";
                    l.lag = li.Prop(L"bar.lag", cast ? L"1" : L"0") == L"1";
                    l.spark = li.Prop(L"bar.spark", cast ? L"1" : L"0") == L"1";
                    l.rested = li.Prop(L"bar.rested", xp ? L"1" : L"0") == L"1";
                    std::wstring lc = li.Prop(L"bar.lag.color"), rc = li.Prop(L"bar.rested.color");
                    if (IsColor(lc)) l.lagColor = lc;
                    if (IsColor(rc)) l.restedColor = rc;
                    if (l.lag && !cast) {
                        d.warnings.push_back(label + L" has a Lag Bar, but only cast bars have one; it was left out.");
                        l.lag = false;
                    }
                    if (l.rested && !xp) {
                        d.warnings.push_back(label + L" shows rested XP, but only the player's XP bar can; it was left out.");
                        l.rested = false;
                    }
                    double sample = 0.7;
                    auto bs = cat.bars.find(l.source);
                    if (bs != cat.bars.end()) sample = ToNumber(bs->second.sample, 0.7);
                    l.preview = std::max(0.0, std::min(1.0, ToNumber(li.Prop(L"bar.preview"), sample)));
                    std::vector<const Shape*> regions;
                    for (const Shape* s : l.shapes) {
                        if (s->closed) regions.push_back(s);
                    }
                    if (regions.empty()) {
                        d.warnings.push_back(label + L" is a bar without a closed region, so it was exported as a picture.");
                        l.role = Role::Picture;
                        line = L"  " + lname + L": picture (a bar needs a closed region)";
                        break;
                    }
                    l.shapes = regions;
                    line += L" " + SourceLabel(l.source) + L" (" + l.source + L")";
                    if (l.pathLine) {
                        std::wstring note;
                        if (SliceAlongPath(regions, *l.pathLine, l.slices, l.pathLength, note)) {
                            line += L", fills along its path in " + std::to_wstring(l.slices.size()) + L" slices";
                            if (!note.empty()) d.warnings.push_back(label + L": " + note + L".");
                        } else {
                            d.warnings.push_back(label + L" can't fill along its Pathing line (" + note +
                                                 L"), so it fills in a straight direction.");
                        }
                        const Node& a = l.pathLine->nodes.front();
                        const Node& b = l.pathLine->nodes.back();
                        double dx = b.x - a.x, dy = b.y - a.y;
                        if (std::fabs(dx) >= std::fabs(dy)) l.direction = dx >= 0 ? L"RIGHT" : L"LEFT";
                        else l.direction = dy >= 0 ? L"DOWN" : L"UP";
                    } else {
                        line += L", no Pathing line: fills to the right";
                        // A plain upright rectangle filling to the right needs no path; anything else gets a hint.
                        bool plainBox = regions.size() == 1 && regions[0]->nodes.size() == 4;
                        for (const Node& nd : regions.empty() ? std::vector<Node>() : regions[0]->nodes) {
                            bool corner = (nd.x == regions[0]->box.x0 || nd.x == regions[0]->box.x1) &&
                                          (nd.y == regions[0]->box.y0 || nd.y == regions[0]->box.y1);
                            if (!corner) plainBox = false;
                        }
                        if (!plainBox) d.warnings.push_back(label + L" has no Pathing line, so it fills from left to right. "
                                             L"Use the Pathing tool to draw where it should fill.");
                    }
                    if (l.heal) line += L" + heals";
                    if (l.absorb) line += L" + shields";
                    if (l.rested) line += L" + rested XP";
                    if (l.lag) line += L" + lag";
                    if (l.spark) line += L" + spark";
                    break;
                }
                case Role::Text: {
                    l.text = li.Prop(L"text.value");
                    if (l.text.empty() && li.HasProp(L"text.source") && li.Prop(L"text.source") != L"text") {
                        l.text = L"{" + li.Prop(L"text.source") + L"}";
                    }
                    if (l.text.empty()) l.text = guessed;
                    l.size = std::max(6.0, std::min(200.0, ToNumber(li.Prop(L"text.size"), 0)));
                    if (!li.HasProp(L"text.size")) {
                        l.size = hasProps ? 14 : std::max(8.0, std::min(64.0, std::round((l.y1 - l.y0) * 0.6)));
                    }
                    std::wstring al = li.Prop(L"text.align", L"CENTER");
                    for (wchar_t& c : al) c = static_cast<wchar_t>(std::towupper(c));
                    l.justify = (al == L"LEFT" || al == L"RIGHT") ? al : L"CENTER";
                    if (!hasProps && l.text.find(L".name}") != std::wstring::npos) l.justify = L"LEFT";
                    std::wstring col = li.Prop(L"text.color");
                    if (IsColor(col)) l.color = col;
                    std::wstring ol = li.Prop(L"text.outline", L"OUTLINE");
                    for (wchar_t& c : ol) c = static_cast<wchar_t>(std::towupper(c));
                    l.outline = (ol == L"NONE" || ol == L"THICKOUTLINE") ? ol : L"OUTLINE";
                    std::vector<std::wstring> unknown;
                    l.preview_text = PreviewText(l.text, unknown);
                    for (const std::wstring& u : unknown) {
                        d.warnings.push_back(label + L" shows {" + u + L"}, which is not in text_sources.txt; it stays empty in game.");
                    }
                    if (l.text.empty()) {
                        d.warnings.push_back(label + L" is a text with nothing to show, so it was left out.");
                        line += L" (empty, left out)";
                        lines.push_back(line);
                        continue;
                    }
                    line += L" \"" + l.text + L"\"";
                    break;
                }
                case Role::Portrait:
                    l.unit = Lower(Trim(li.Prop(L"portrait.unit")));
                    if (l.unit.empty() || !KnownUnit(l.unit)) l.unit = partUnit;
                    l.mapShape = Lower(li.Prop(L"shape.kind"));
                    l.mapShape = (l.mapShape == L"circle" || l.mapShape == L"oval") ? L"circle" : L"square";
                    line += L" of " + l.unit + L" (" + l.mapShape + L")";
                    break;
                case Role::CastIcon:
                    l.unit = Lower(Trim(li.Prop(L"casticon.unit")));
                    if (l.unit.empty() || !KnownUnit(l.unit)) l.unit = partUnit;
                    l.mapShape = Lower(li.Prop(L"shape.kind"));
                    l.mapShape = (l.mapShape == L"circle" || l.mapShape == L"oval") ? L"circle" : L"square";
                    line += L" of " + l.unit + L" (" + l.mapShape + L", only while casting)";
                    break;
                case Role::Elite:
                    l.unit = Lower(Trim(li.Prop(L"elite.unit")));
                    if (l.unit.empty() || !KnownUnit(l.unit)) l.unit = p.unit.empty() ? L"target" : p.unit;
                    line += L" of " + l.unit;
                    break;
                case Role::Map: {
                    std::wstring ms = Lower(Trim(li.Prop(L"map.shape")));
                    if (ms.empty()) {
                        std::wstring k = Lower(li.Prop(L"shape.kind"));
                        ms = (k == L"circle" || k == L"oval") ? L"circle" : L"square";
                    }
                    l.mapShape = (ms == L"circle") ? L"circle" : (ms == L"rounded" ? L"rounded" : L"square");
                    if (ms == L"custom") {
                        d.warnings.push_back(label + L": a custom map shape is shown as a square in game.");
                    }
                    line += L" (" + l.mapShape + L")";
                    break;
                }
                case Role::ActionBar: {
                    // bar: 1-8, pet or stance; an empty one gets its number after all layers are read
                    std::wstring bar = Lower(Trim(li.Prop(L"actionbar.bar")));
                    if (bar == L"pet" || bar == L"stance") {
                        l.bar = bar;
                    } else if (!bar.empty()) {
                        int n = static_cast<int>(ToNumber(bar, 0));
                        if (n >= 1 && n <= 8) l.bar = std::to_wstring(n);
                        else d.warnings.push_back(label + L" uses action bar '" + bar + L"', which does not exist (1-8, pet or stance); it gets the next free bar.");
                    }
                    l.buttons = std::max(1, std::min(12, static_cast<int>(ToNumber(li.Prop(L"actionbar.buttons"), p.actionbarButtons))));
                    l.rows = std::max(1, std::min(l.buttons, static_cast<int>(ToNumber(li.Prop(L"actionbar.rows"), 1))));
                    break;
                }
                case Role::Aura: {
                    std::wstring f = Lower(Trim(li.Prop(L"aura.filter")));
                    if (f == L"harmful" || f == L"debuffs" || f == L"debuff") l.filter = L"HARMFUL";
                    else if (f == L"helpful" || f == L"buffs" || f == L"buff") l.filter = L"HELPFUL";
                    else l.filter = (Lower(p.type) == L"debuff bar" || Lower(lname).find(L"debuff") != std::wstring::npos) ? L"HARMFUL" : L"HELPFUL";
                    l.unit = Lower(Trim(li.Prop(L"aura.unit")));
                    if (!l.unit.empty() && !KnownUnit(l.unit)) {
                        d.warnings.push_back(label + L" shows the auras of an unknown unit '" + l.unit + L"'; it shows the frame's unit instead.");
                        l.unit.clear();
                    }
                    if (l.unit.empty()) l.unit = p.unit.empty() ? L"player" : p.unit;
                    // aura.count, or as many square icons (box height) as fit in the box with a 2 px gap
                    const int w = l.x1 - l.x0, h = std::max(1, l.y1 - l.y0);
                    const int fits = std::max(1, std::min(40, (w + 2) / (h + 2)));
                    l.count = std::max(1, std::min(40, static_cast<int>(ToNumber(li.Prop(L"aura.count"), fits))));
                    line += std::wstring(l.filter == L"HARMFUL" ? L" (debuffs" : L" (buffs") + L" of " + l.unit + L", up to " +
                            std::to_wstring(l.count) + L")";
                    break;
                }
                case Role::Meter: {
                    std::wstring m = Lower(Trim(li.Prop(L"meter.mode")));
                    static const std::set<std::wstring> modes = {L"damage", L"healing", L"dps", L"hps", L"taken", L"threat"};
                    if (!m.empty() && !modes.count(m)) {
                        d.warnings.push_back(label + L" uses an unknown meter mode '" + m + L"'; it shows damage.");
                        m.clear();
                    }
                    if (m.empty()) {
                        std::wstring t = Lower(p.type);
                        m = t == L"healing meter" ? L"healing" : t == L"threat meter" ? L"threat" : L"damage";
                    }
                    l.mode = m;
                    l.meterRows = std::max(1, std::min(40, static_cast<int>(ToNumber(li.Prop(L"meter.rows"), 8))));
                    line += L" (" + l.mode + L", " + std::to_wstring(l.meterRows) + L" rows)";
                    break;
                }
                case Role::QuestList: {
                    l.size = std::max(6.0, std::min(72.0, ToNumber(li.Prop(L"text.size"), 12)));
                    std::wstring col = li.Prop(L"text.color");
                    l.color = IsColor(col) ? col : L"#E6EDF3";
                    line += L" (" + Num(l.size) + L" px)";
                    break;
                }
                case Role::Button: {
                    std::wstring a = Trim(li.Prop(L"button.action"));
                    std::wstring low = Lower(a);
                    if (low == L"open") {
                        a = L"open:" + Trim(li.Prop(L"button.open"));   // picked in the "Opens" dropdown
                        low = Lower(a);
                    }
                    if (low.compare(0, 5, L"open:") == 0) {
                        l.action = L"open:" + Trim(a.substr(5));   // the parent is looked up after every parent is read
                    } else if (low.empty()) {
                        l.action = ButtonActionFromName(lname);
                    } else if (ButtonActions().count(low)) {
                        l.action = low;
                    } else {
                        d.warnings.push_back(label + L" does '" + a + L"', which is not a known button action; it opens the sUIte settings instead.");
                        l.action = L"settings";
                    }
                    line += L" (" + l.action + L")";
                    break;
                }
                case Role::Chat:
                case Role::ChatInput:
                case Role::MicroMenu:
                case Role::Bags:
                    break;
                case Role::Custom: {
                    l.code = li.Prop(L"code");
                    std::wstring why = CheckCustomCode(l.code);
                    if (!why.empty()) {
                        d.errors.push_back(L"Custom code in " + label + L": " + why + L".");
                    }
                    int lines = l.code.empty() ? 0 : 1;
                    for (wchar_t c : l.code) lines += c == L'\n';
                    line += L" (" + std::to_wstring(lines) + L" lines)";
                    if (l.code.empty()) d.warnings.push_back(label + L" is a Custom Element without code.");
                    break;
                }
                default:
                    break;
            }
            if (l.alpha < 1) line += L", opacity " + Percent(l.alpha) + (l.alpha <= 0 ? L" (invisible)" : L"");
            if (!li.visible && pt.visible) line += l.disabled ? L", hidden: switched off in game" : L", hidden here but shown in game";
            lines.push_back(line);
            if (l.role == Role::ActionBar) barLines.push_back({p.layers.size(), lines.size() - 1});
            p.layers.push_back(std::move(l));
        }

        // Action bars: a layer without actionbar.bar gets the next free bar, by drawing order: 1 for the first,
        // 2 for the second... (pet or stance in a Pet Bar / Stance Bar parent).
        {
            const std::wstring t = Lower(p.type);
            std::set<std::wstring> used;
            for (const OutLayer& l : p.layers) {
                if (l.role != Role::ActionBar || l.bar.empty()) continue;
                if (used.count(l.bar)) d.warnings.push_back(L"Frame '" + pname + L"' has two action bar layers on bar " + l.bar + L"; they show the same buttons.");
                used.insert(l.bar);
            }
            int index = 0;
            for (OutLayer& l : p.layers) {
                if (l.role != Role::ActionBar) continue;
                ++index;
                if (!l.bar.empty()) continue;
                if (t == L"pet bar" && !used.count(L"pet")) l.bar = L"pet";
                else if (t == L"stance bar" && !used.count(L"stance")) l.bar = L"stance";
                else {
                    for (int n = index; n <= 8 && l.bar.empty(); ++n) {
                        if (!used.count(std::to_wstring(n))) l.bar = std::to_wstring(n);
                    }
                    for (int n = 1; n <= 8 && l.bar.empty(); ++n) {
                        if (!used.count(std::to_wstring(n))) l.bar = std::to_wstring(n);
                    }
                    if (l.bar.empty()) {
                        l.bar = L"8";
                        d.warnings.push_back(L"'" + l.name + L"' in '" + pname + L"': every action bar 1-8 is already used; it shows bar 8 again.");
                    }
                }
                used.insert(l.bar);
            }
            for (const auto& at : barLines) {   // the summary says which bar each layer became
                const OutLayer& l = p.layers[at.first];
                std::wstring& line = lines[at.second];
                const std::wstring head = L"  " + l.name + L": " + RoleLabel(Role::ActionBar);
                std::wstring what = L" (bar " + l.bar + L", " + std::to_wstring(l.buttons) + L" buttons";
                if (l.rows > 1) what += L" in " + std::to_wstring(l.rows) + L" rows";
                if (line.compare(0, head.size(), head) == 0) line.insert(head.size(), what + L")");
            }
        }

        for (OutLayer& l : p.layers) {
            if (l.role == Role::Custom && l.shapes.empty()) continue;
            if (!p.any) {
                p.x0 = l.x0; p.y0 = l.y0; p.x1 = l.x1; p.y1 = l.y1;
                p.any = true;
            } else {
                p.x0 = std::min(p.x0, l.x0); p.y0 = std::min(p.y0, l.y0);
                p.x1 = std::max(p.x1, l.x1); p.y1 = std::max(p.y1, l.y1);
            }
        }
        if (p.layers.empty() || !p.any) {
            if (!p.layers.empty()) {
                // only shapeless custom code: give it a small box of its own
                p.x0 = 0; p.y0 = 0; p.x1 = 64; p.y1 = 64;
                p.any = true;
            } else {
                d.summary.push_back(L"Frame '" + pname + L"' has nothing to export.");
                continue;
            }
        }
        for (OutLayer& l : p.layers) {
            if (l.role == Role::Custom && l.shapes.empty()) {
                l.x0 = p.x0; l.y0 = p.y0; l.x1 = p.x1; l.y1 = p.y1;
            }
        }
        // Hidden until opened: every shape lies outside the page (docs/props_v6.md).
        bool anyShape = false, onPage = false;
        for (const OutLayer& l : p.layers) {
            for (const Shape* s : l.shapes) {
                double pad = s->strokeWidth / 2;
                anyShape = true;
                if (s->box.x1 + pad > 0 && s->box.x0 - pad < d.pageW && s->box.y1 + pad > 0 && s->box.y0 - pad < d.pageH) {
                    onPage = true;
                }
            }
        }
        p.offscreen = anyShape && !onPage;

        // What this parent provides; two active designs that provide the same thing conflict in game.
        std::set<std::wstring> slots;
        if (p.settingsWindow) slots.insert(L"settings");
        else if (!p.group.empty()) slots.insert(L"group." + p.group);
        else if (!p.unit.empty()) slots.insert(L"frame." + p.unit);
        for (const OutLayer& l : p.layers) {
            if (l.role == Role::Bar) slots.insert(l.source);
            if (l.role == Role::ActionBar) slots.insert(l.bar == L"pet" || l.bar == L"stance" ? L"actionbar." + l.bar : L"actionbar");
            if (l.role == Role::Map) slots.insert(L"minimap");
            // the real Blizzard chat, micro buttons and bag buttons can only be in one place
            if (l.role == Role::Chat) slots.insert(L"chat");
            if (l.role == Role::MicroMenu) slots.insert(L"micromenu");
            if (l.role == Role::Bags) slots.insert(L"bags");
        }
        if (!p.skinFrames.empty()) slots.insert(L"skin." + p.skinFrames.front());
        p.slots.assign(slots.begin(), slots.end());
        if (p.hideOthers) p.replaces = ReplacedFrames(p);

        std::wstring head = L"Frame '" + pname + L"' (" + p.type;
        if (!p.unit.empty() && p.group.empty()) head += L", follows " + p.unit;
        if (!p.group.empty()) head += L", " + std::to_wstring(p.groupCount) + L" " + p.group + L" cells";
        if (!p.when.empty()) head += p.when == L"always" ? L", in party and raid" : L", only in a raid";
        if (!p.skinFrames.empty()) {
            head += L", skins " + p.skinFrames.front();
            for (size_t i = 1; i < p.skinFrames.size(); ++i) head += L" / " + p.skinFrames[i];
            head += p.skinStrip ? L" (its own art hidden)" : L" (keeps its own art)";
        } else if (p.offscreen) {
            head += L", outside the page: hidden until opened, then centred";
        }
        if (!p.hideOthers) head += L", Blizzard's own frames stay";
        else if (!p.replaces.empty()) head += L", hides " + std::to_wstring(p.replaces.size()) + (p.replaces.size() == 1 ? L" Blizzard frame" : L" Blizzard frames");
        if (!pt.visible) head += p.disabled ? L", hidden: switched off in game (can be turned on in the settings)" : L", hidden here but shown in game";
        head += L")";
        d.summary.push_back(head);
        d.summary.insert(d.summary.end(), lines.begin(), lines.end());
        parentIndexByTree[pt.id] = d.parents.size();
        d.parents.push_back(std::move(p));
    }

    // Settings links: the ids (or names) of the parents a Settings Window controls.
    for (OutParent& p : d.parents) {
        if (!p.settingsWindow) continue;
        std::vector<std::wstring> mapped;
        for (const std::wstring& link : p.links) {
            const OutParent* found = nullptr;
            uint64_t id = 0;
            bool numeric = !link.empty();
            for (wchar_t c : link) {
                if (c < L'0' || c > L'9') { numeric = false; break; }
                id = id * 10 + static_cast<uint64_t>(c - L'0');
            }
            if (numeric) {
                auto it = parentIndexByTree.find(id);
                if (it != parentIndexByTree.end()) found = &d.parents[it->second];
            }
            for (const OutParent& o : d.parents) {
                if (!found && (o.id == link || o.name == link)) found = &o;
            }
            if (found && found != &p) mapped.push_back(found->id);
            else d.warnings.push_back(L"Settings Window '" + p.name + L"' links to '" + link + L"', which is not exported.");
        }
        p.links = mapped;
    }
    // Buttons that open a parent: open:<tree id, id or name> becomes open:<exported parent id>.
    for (OutParent& p : d.parents) {
        for (OutLayer& l : p.layers) {
            if (l.role != Role::Button || l.action.compare(0, 5, L"open:") != 0) continue;
            const std::wstring target = l.action.substr(5);
            const OutParent* found = nullptr;
            uint64_t id = 0;
            bool numeric = !target.empty();
            for (wchar_t c : target) {
                if (c < L'0' || c > L'9') { numeric = false; break; }
                id = id * 10 + static_cast<uint64_t>(c - L'0');
            }
            if (numeric) {
                auto it = parentIndexByTree.find(id);
                if (it != parentIndexByTree.end()) found = &d.parents[it->second];
            }
            for (const OutParent& o : d.parents) {
                if (!found && (o.id == target || Lower(o.name) == Lower(target))) found = &o;
            }
            if (found) {
                // the summary line says which parent it opens
                const std::wstring before = L"  " + l.name + L": " + RoleLabel(Role::Button) + L" (" + l.action + L")";
                l.action = L"open:" + found->id;
                for (std::wstring& s : d.summary) {
                    if (s.compare(0, before.size(), before) == 0) {
                        s.replace(0, before.size(), L"  " + l.name + L": button (opens '" + found->name + L"')");
                        break;
                    }
                }
            } else {
                d.warnings.push_back(L"Button '" + l.name + L"' in '" + p.name + L"' opens '" + target +
                                     L"', which is not an exported parent; it does nothing in game.");
            }
        }
    }
    // A parent outside the page only appears when something opens it.
    for (const OutParent& p : d.parents) {
        if (!p.offscreen || p.settingsWindow || !p.skinFrames.empty()) continue;   // skins open with their Blizzard window
        bool linked = false;
        for (const OutParent& o : d.parents) {
            if (o.settingsWindow && std::find(o.links.begin(), o.links.end(), p.id) != o.links.end()) linked = true;
            for (const OutLayer& l : o.layers) {
                if (l.role == Role::Button && l.action == L"open:" + p.id) linked = true;
            }
        }
        if (!linked) {
            d.warnings.push_back(L"Frame '" + p.name + L"' lies outside the page, so it is hidden until opened, but no "
                                 L"Settings Window or button in this design opens it. Link it in a Settings Window "
                                 L"(settings.links), give a button the action open:<frame>, or move it onto the page.");
        }
    }
    if (d.parents.empty()) d.errors.push_back(L"There is nothing to export: no frame has a visible shape.");
    return d;
}

}  // namespace sx
