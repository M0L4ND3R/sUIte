# Writes the value catalogues the designer's dropdowns read (and the exporter and addon follow):
#   objects/data/text_sources.txt      "Shows" / "+ Add value" for texts
#   objects/data/bar_sources.txt       "Bar shows" for Action Layers (bars)
#   objects/data/settings_sections.txt "Settings for" for a Settings Window parent
#   objects/data/setting_keys.txt      "Setting" (control.bind) for designed controls, sUIte 0.5.0
#   objects/data/frame_types.txt       "Frame type" for parents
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
                 # sUIte 0.6: rested %, and numbers + % + rested number + rested % in one text (the XP bar's default text)
                 ("Player Rested XP %", "xp.rested.percent", "15%"), ("Player XP # % and Rested # %", "xp.full", "27.4K / 100K (27.4%)  Rested 15K (15%)"),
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
    # sUIte 0.5.0
    ("Bags/Money", "bags.money", "12g 34s 56c"),
    ("Controls/Slider Value", "value", "1"), ("Controls/List Row Label", "row.label", "Player Frame"),
]
OTHER_BARS = [
    ("Damage Meter/Row Value", "meter.row", "0.75"), ("Threat Meter/My Threat", "threat.percent", "0.87"),
    ("Mirror/Breath", "mirror.breath", "0.5"), ("Mirror/Fatigue", "mirror.fatigue", "0.5"),
    # sUIte 0.5.0: template bars. They are not drawn themselves; the quest list / aura row in the same parent
    # clones them per row (EXPORT_FORMAT.md, "Template bars").
    ("Quest Log/Quest Objective Progress (template)", "quest.progress", "0.3"),
    ("Buffs and Debuffs/Aura Time Left (template)", "aura.time", "0.6"),
]

# sUIte 0.5.0 settings registry (contract §2b and §6): what a designed control can bind to (control.bind) and what
# {setting:<key>} shows. Written to setting_keys.txt as  Section/Label|key|spec  where spec is
#   bool;<default>                       true / false
#   number;<default>;<min>;<max>;<step>
#   choice;<default>;<value>=<Label>,<value>=<Label>,...
#   string;<default>
# and to text_sources.txt as  Settings/Section/Label|setting:<key>|<label of the default>.
def ch(*pairs): return ",".join("%s=%s" % p for p in pairs)
SETTING_KEYS = [
    ("General", [
        ("Scale", "general.scale", "number;1;0.5;1.5;0.05"),
        ("Opacity", "general.opacity", "number;1;0.2;1;0.05"),
    ]),
    ("Raid Frames", [("Raid frames shown", "raid.when", "choice;raid;" + ch(("raid", "Only in a raid"), ("always", "In a party and in a raid")))]),
    ("Action Bars", [
        ("Activation", "actionbars.activation", "choice;down;" + ch(("down", "Activate on down-press"), ("up", "Activate on release"), ("both", "Activate on both"))),
        ("Show empty buttons", "actionbars.showgrid", "bool;false"),
        ("Show key bindings", "actionbars.hotkeys", "bool;true"),
        ("Show macro names", "actionbars.macronames", "bool;false"),
    ]),
    ("Micro Menu", [("Shop button", "micromenu.shop", "bool;false")]),
    ("Chat", [
        ("Fade old messages", "chat.fade", "bool;true"),
        ("Font size", "chat.fontsize", "number;13;10;18;1"),
        ("Timestamps", "chat.timestamps", "bool;false"),
    ]),
    ("Names", [("Names shown as", "names.format", "choice;full;" + ch(("full", "Full name"), ("first", "First name"), ("last", "Last name")))]),
    ("Unit Frames", [
        ("Incoming heals", "unitframes.incomingheal", "bool;true"),
        ("Shields", "unitframes.shield", "bool;true"),
        ("Empty part shown behind", "unitframes.emptybehind", "bool;true"),
        ("Class colours", "unitframes.classcolors", "bool;true"),
        ("Portraits", "unitframes.portraits", "bool;true"),
        ("Elite and rare icons", "unitframes.elite", "bool;true"),
        ("Guild names", "unitframes.guild", "bool;true"),
        ("Resource bars in power colours", "unitframes.powercolor", "bool;true"),
        ("Health bars green to yellow to red", "unitframes.healthgradient", "bool;true"),
    ]),
    ("Cooldowns", [("sUIte cooldown tracker", "cooldowns.enabled", "bool;false")]),
    ("Cast Bars", [
        ("Lag bar", "castbar.lag", "bool;true"),
        ("Spark", "castbar.spark", "bool;true"),
        ("Spell icon", "castbar.icon", "bool;true"),
    ]),
    ("XP Bar", [
        ("Rested XP", "xp.rested", "bool;true"),
        ("XP text", "xp.text", "bool;true"),
        ("Segments (0 = off)", "xp.segments", "number;10;0;20;1"),
    ]),
    ("Threat", [("Threat shown", "threat.show", "choice;target;" + ch(("always", "Always Visible"), ("target", "Target Visible")))]),
    ("Meter", [
        ("Meter shows", "meter.mode", "choice;damage;" + ch(("damage", "Current Damage"), ("dps", "Current DPS"), ("taken", "Current Damage Taken"),
                                                           ("healing", "Current Healing"), ("hps", "Current HPS"), ("mitigation", "Current Mitigation"),
                                                           ("utility", "Current Utility"), ("impaired", "Time Spent Movement Impaired"))),
        ("Fight", "meter.segment", "choice;current;" + ch(("current", "Current fight"), ("overall", "Overall"))),
        ("Rows", "meter.rows", "number;8;3;20;1"),
    ]),
    ("Quest Tracker", [
        ("Progress bars", "quest.bars", "bool;true"),
        ("Zone headings", "quest.zones", "bool;true"),
    ]),
    ("Buffs and Debuffs", [
        ("Style", "buffs.style", "choice;bars;" + ch(("bars", "Bars"), ("icons", "Icons"))),
        ("Sort by", "buffs.sort", "choice;time;" + ch(("time", "Time left"), ("name", "Name"), ("added", "Order added"))),
    ]),
    ("Bags", [
        ("All bags in one window", "bags.onebag", "bool;true"),
        ("Separate windows for", "bags.separate", "choice;none;" + ch(("none", "Nothing (everything in one)"), ("reagent", "Reagent bag"), ("keys", "Keyring"), ("both", "Reagent bag and keyring"))),
        ("Sort by", "bags.sort", "choice;type;" + ch(("az", "A-Z"), ("za", "Z-A"), ("most", "Most items"), ("least", "Least items"), ("quality", "Quality"),
                                                     ("ilvl", "Item level"), ("type", "Type"), ("recent", "Newest first"))),
        ("Sections", "bags.sections", "bool;true"),
        ("Section order", "bags.sectionorder", "string;"),
        ("Stack the same items in one slot", "bags.virtualstack", "bool;true"),
        ("Fill special bags first", "bags.autofill", "bool;true"),
        ("Colour special slots", "bags.slotcolors", "bool;true"),
        ("Glow on new items", "bags.newglow", "bool;true"),
        ("Sell junk button", "bags.junkbutton", "bool;true"),
        ("Item level", "bags.itemlevel", "bool;true"),
        ("Quality borders", "bags.quality", "bool;true"),
        ("Columns", "bags.columns", "number;12;6;24;1"),
        ("Slot size", "bags.slotsize", "number;36;28;48;1"),
        ("Character", "bags.character", "string;"),
        ("Show", "bags.location", "choice;bags;" + ch(("bags", "Bags"), ("bank", "Bank"), ("reagentbank", "Reagent bank"), ("keys", "Keys"), ("all", "Everything"))),
    ]),
    # Toggles and sliders inside a list row template (control.kind=list): the row's own frame
    ("List Rows", [
        ("Show (this row)", "row.show", "bool;true"),
        ("Scale (this row)", "row.scale", "number;1;0.5;1.5;0.05"),
    ]),
]

def setting_sample(spec):
    """What {setting:<key>} shows in the designer preview: the default's label, On/Off, or the number."""
    parts = spec.split(";")
    kind, default = parts[0], parts[1] if len(parts) > 1 else ""
    if kind == "bool": return "On" if default == "true" else "Off"
    if kind == "choice":
        for pair in parts[2].split(","):
            v, _, label = pair.partition("=")
            if v == default: return label
    return default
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
    # Legacy Window, a plain hidden-until-opened window, and (sUIte 0.5.0) Bag Window, sUIte's own one-bag window
    # (layers with the roles bagitems, bagsearch, bagmoney, bagcurrency, bagbar, bagtools; not a skin).
    # sUIte 0.6.0: a group parent holds other parents (a pack; its pack.kind says which). It needs no layers of its own.
    "Groups": ["Group"],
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
    texts += [("Settings/%s/%s" % (sec, label), "setting:" + key, setting_sample(spec)) for sec, keys in SETTING_KEYS for label, key, spec in keys]
    write("text_sources.txt", head, texts)
    write("setting_keys.txt", head.replace("|sample", "|spec") +
          "# spec: bool;<default> | number;<default>;<min>;<max>;<step> | choice;<default>;<value>=<Label>,... | string;<default>\n",
          [("%s/%s" % (sec, label), key, spec) for sec, keys in SETTING_KEYS for label, key, spec in keys])
    bars = []
    for u in UNITS: bars += unit_bars(u[0], u[1])
    bars += OTHER_BARS
    write("bar_sources.txt", head, bars)
    settings = [("%s/%s" % (cat, item[0]), item[1], "") if isinstance(item, tuple) else
                ("%s/%s" % (cat, item), "settings.%s.%s" % (slug(cat), slug(item)), "") for cat, items in SETTINGS.items() for item in items]
    write("settings_sections.txt", head.replace("|sample", ""), settings)
    frames = [("Custom", "Custom", "")] + [("%s/%s" % (cat, item), item, "") for cat, items in FRAME_TYPES.items() for item in items]
    write("frame_types.txt", head.replace("|sample", ""), frames)
