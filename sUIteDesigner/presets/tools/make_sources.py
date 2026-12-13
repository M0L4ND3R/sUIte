# Writes the value catalogues the designer's dropdowns read (and the exporter and addon follow):
#   objects/data/text_sources.txt      "Shows" / "+ Add value" for texts
#   objects/data/bar_sources.txt       "Bar shows" for Action Layers (bars)
#   objects/data/settings_sections.txt "Settings for" for a Settings Window parent
# Run from this folder:  python make_sources.py
#
# Line format:  Menu/Path/Label|id|sample
#   Menu/Path/Label  nested menu, "/" between levels; the last part is the label ("[Label]" in edit mode)
#   id               what is stored in the .suiDoc and exported (see docs/props_v6.md)
#   sample           preview value (texts) or preview fill 0..1 (bars); settings lines have no sample
import os

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "..", "..", "objects", "data")

# unit id, menu label, sample name, guild, level, class, race, classification
UNITS = [
    ("player", "Player", "Aileena Falanaar", "<Moonsong>", "60", "Druid", "Night Elf", ""),
    ("target", "Target", "Gnarlpine Ursa", "", "61", "Warrior", "Furbolg", "Elite"),
    ("targettarget", "Target of Target", "Aileena Falanaar", "<Moonsong>", "60", "Druid", "Night Elf", ""),
    ("focus", "Focus", "Thaelis", "<Moonsong>", "59", "Priest", "Human", ""),
    ("focustarget", "Focus Target", "Webwood Lurker", "", "58", "Rogue", "Spider", "Rare"),
    ("pet", "Pet", "Nightpaw", "", "60", "Hunter", "Cat", ""),
] + [("party%d" % i, "Party/Party Member %d" % i, n, "<Moonsong>", "60", c, r, "") for i, n, c, r in
     [(1, "Thaelis", "Priest", "Human"), (2, "Brakka", "Warrior", "Orc"), (3, "Ilyra", "Mage", "Night Elf"), (4, "Durn", "Paladin", "Dwarf")]] \
  + [("raid", "Raid/Raid Member (each)", "Ilyra", "<Moonsong>", "60", "Mage", "Night Elf", "")] \
  + [("boss%d" % i, "Boss/Boss %d" % i, "Onyxia" if i == 1 else "Boss %d" % i, "", "??", "Warrior", "Dragon", "Boss") for i in range(1, 6)] \
  + [("arena%d" % i, "Arena/Arena Enemy %d" % i, "Enemy %d" % i, "", "60", "Rogue", "Undead", "") for i in range(1, 6)]

def unit_texts(uid, label, name, guild, level, cls, race, classif):
    p = "UF/" + label + "/"
    short = label.split("/")[-1]
    rows = [
        (short + " Name", "name", name), (short + " Guild", "guild", guild or "<No Guild>"), (short + " Level", "level", level),
        (short + " Class", "class", cls), (short + " Race", "race", race), (short + " Elite / Rare", "classification", classif or "Elite"),
        (short + " Health #", "health", "9000 / 10000"), (short + " Health Current", "health.current", "9000"),
        (short + " Health Max", "health.max", "10000"), (short + " Health %", "health.percent", "90%"),
        (short + " Health # & %", "health.full", "9000 / 10000 (90%)"), (short + " Health Missing", "health.deficit", "-1000"),
        (short + " Resource #", "power", "4200 / 6000"), (short + " Resource Current", "power.current", "4200"),
        (short + " Resource Max", "power.max", "6000"), (short + " Resource %", "power.percent", "70%"),
        (short + " Resource # & %", "power.full", "4200 / 6000 (70%)"),
        (short + " Incoming Heal", "heal", "+250"), (short + " Incoming Heal %", "heal.percent", "93%"),
        (short + " Shield", "absorb", "250"), (short + " Shield %", "absorb.percent", "95%"),
        (short + " Cast Name", "cast", "Healing Touch"), (short + " Cast Time", "cast.time", "1.4"),
        (short + " Threat %", "threat", "100%"),
    ]
    if uid == "player":
        rows += [("Player XP #", "xp", "27400 / 100000"), ("Player XP %", "xp.percent", "27.4%"), ("Player Rested XP", "xp.rested", "+15000"),
                 ("Player Gold", "money", "12g 34s 56c"), ("Player Combo Points", "combo", "3")]
    return [(p + t, "uf.%s.%s" % (uid, v), s) for t, v, s in rows]

def unit_bars(uid, label):
    p = "UF/" + label + "/"
    short = label.split("/")[-1]
    rows = [(short + " Health", "health", "0.9"), (short + " Resource", "power", "0.7"), (short + " Cast Bar", "cast", "0.55"), (short + " Threat", "threat", "0.8")]
    if uid == "player":
        rows += [("Player XP", "xp", "0.274"), ("Player Rested XP", "xp.rested", "0.424"), ("Player Reputation", "reputation", "0.6")]
    return [(p + t, "uf.%s.%s" % (uid, v), s) for t, v, s in rows]

OTHER_TEXTS = [
    ("Chat/Active Tab Name", "chat.tab", "General"), ("Chat/Channel Name", "chat.channel", "[1. General]"),
    ("Chat/Last Message", "chat.last", "[Thaelis]: lfg Deadmines"),
    ("Quest Log/Tracked Quest Title", "quest.title", "The Den"), ("Quest Log/Tracked Objective", "quest.objective", "Gnarlpine Ursa slain: 4/8"),
    ("Quest Log/Quest Count", "quest.count", "12/25"),
    ("Map/Zone", "map.zone", "Teldrassil"), ("Map/Subzone", "map.subzone", "Dolanaar"), ("Map/Coordinates", "map.coords", "55.6, 59.8"),
    ("Minimap/Zone Text", "minimap.zone", "Dolanaar"), ("Minimap/Clock", "clock.time", "21:37"),
    ("Damage Meter/My DPS", "meter.dps", "1234.5"), ("Damage Meter/Top Player", "meter.top", "Aileena 1234.5"),
    ("Damage Meter/Meter Title", "meter.title", "Damage - Current"),
    ("Threat Meter/My Threat %", "threat.percent", "87%"), ("Threat Meter/Tank Name", "threat.tank", "Brakka"),
    ("System/FPS", "system.fps", "60 fps"), ("System/Latency", "system.latency", "45 ms"), ("System/Time", "clock.time", "21:37"),
    ("System/Date", "clock.date", "11 Dec"), ("Bags/Free Slots", "bags.free", "14/80"),
]
OTHER_BARS = [
    ("Damage Meter/Row Value", "meter.row", "0.75"), ("Threat Meter/My Threat", "threat.percent", "0.87"),
    ("Mirror/Breath", "mirror.breath", "0.5"), ("Mirror/Fatigue", "mirror.fatigue", "0.5"),
]
# An item is a label (id: settings.<category>.<label>, as slugs) or (label, id) when the id differs.
SETTINGS = {
    "Unit Frames": ["Player Frame", "Target Frame", "Target of Target", "Focus Frame", "Focus Target", "Pet Frame", "Party Frames", "Raid Frames", "Boss Frames", "Arena Frames", "Portraits", "Elite Icons"],
    "Bars": ["Action Bars", "Pet Bar", "Stance Bar", "Cast Bar", "XP Bar", "Reputation Bar", "Buff Bars", "Debuff Bars", "Micro Menu", "Bag Bar"],
    "Maps": ["Mini Map", "Detached Mini Map", "Map", "Zone Text", "Coordinates", "Clock"],
    "Widgets": ["Chat", "Quest Tracker", "Damage Meter", "Healing Meter", "Threat Meter", "Bags", "Tooltip", "Custom Elements"],
    "Windows": [("Window Skins", "settings.windows.skins")],
    "General": ["Scale", "Fonts", "Colours", "Profiles", "Keybindings", "Designs"],
}

FRAME_TYPES = {
    "Unit Frames": ["Player Frame", "Target Frame", "Target of Target Frame", "Focus Frame", "Focus Target Frame", "Pet Frame", "Party Frames", "Raid Frames", "Boss Frames", "Arena Frames"],
    "Bars": ["Action Bars", "Pet Bar", "Stance Bar", "Cast Bar", "XP Bar", "Reputation Bar", "Buff Bar", "Debuff Bar", "Micro Menu", "Bag Bar"],
    "Widgets": ["Mini Map", "Detached Mini Map", "Map", "Quest Tracker", "Chat Widget", "Damage Meter", "Healing Meter", "Threat Meter", "Bags", "Clock", "Custom Element"],
    # Every window below "Custom Window" is a window skin (drawn outside the page; the exporter writes skin = {...}
    # with the type's default Blizzard frames, see objects/modules/sUIteExport/Build.cpp kSkinDefaults), except
    # Legacy Window, a plain hidden-until-opened window.
    "Windows": ["Settings Window", "Custom Window", "Legacy Window", "Game Menu", "Character Window", "Spellbook", "Talents",
                "Quest Log", "Social Window", "Guild Window", "Group Finder", "PvP Window", "Collections", "Achievements",
                "Calendar", "Bag Window", "Bank", "Mail", "Merchant", "Auction House", "Trade", "Gossip", "Quest Dialog",
                "Loot Window", "Professions", "Macros", "Game Settings", "Dungeon Journal", "Dressing Room", "Inspect", "Help",
                "Stable", "Trainer"],
}

def slug(s): return "".join(c.lower() if c.isalnum() else "." for c in s).strip(".").replace("..", ".")

def write(name, header, lines):
    os.makedirs(DATA, exist_ok=True)
    with open(os.path.join(DATA, name), "w", encoding="utf-8", newline="\n") as f:
        f.write(header)
        for line in lines: f.write("|".join(line) + "\n")
    print(name, len(lines), "lines")

if __name__ == "__main__":
    head = "# Written by presets/tools/make_sources.py. Line: Menu/Path/Label|id|sample. Edit the script, not this file.\n"
    texts = [("Normal Text Field", "text", "")]
    for u in UNITS: texts += unit_texts(*u)
    texts += OTHER_TEXTS
    write("text_sources.txt", head, texts)
    bars = []
    for u in UNITS: bars += unit_bars(u[0], u[1])
    bars += OTHER_BARS
    write("bar_sources.txt", head, bars)
    settings = [("%s/%s" % (cat, item[0]), item[1], "") if isinstance(item, tuple) else
                ("%s/%s" % (cat, item), "settings.%s.%s" % (slug(cat), slug(item)), "") for cat, items in SETTINGS.items() for item in items]
    write("settings_sections.txt", head.replace("|sample", ""), settings)
    frames = [("Custom", "Custom", "")] + [("%s/%s" % (cat, item), item, "") for cat, items in FRAME_TYPES.items() for item in items]
    write("frame_types.txt", head.replace("|sample", ""), frames)
