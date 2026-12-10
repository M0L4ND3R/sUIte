-- Preset "Classic": slanted panels with straight bars.

sUIte.RegisterLayout((...), {
    format = 1,
    id = "classic",
    name = "Classic",
    design = { width = 1920, height = 1080 },

    parents = {
        {
            id = "player", name = "Player Frame", type = "Player Frame",
            unit = "player", replaces = { "PlayerFrame" },
            x = 420, y = 760, w = 420, h = 110,
            layers = {
                { id = "bg", kind = "shape", svg = "svg/classic/player_bg.svg",
                  x = 0, y = 0, w = 420, h = 110 },
                { id = "hp", kind = "bar", bind = "unit.health", direction = "RIGHT",
                  svg = "svg/classic/player_hp.svg", bg = "svg/classic/player_hp_bg.svg",
                  x = 20, y = 18, w = 380, h = 34 },
                { id = "power", kind = "bar", bind = "unit.power", direction = "RIGHT",
                  svg = "svg/classic/player_power.svg", bg = "svg/classic/player_power_bg.svg",
                  x = 20, y = 62, w = 340, h = 18 },
                { id = "name", kind = "text", bind = "unit.name",
                  x = 32, y = 18, w = 220, h = 34, size = 14, justifyH = "LEFT" },
                { id = "hp_text", kind = "text", bind = "unit.health.percent",
                  x = 250, y = 18, w = 140, h = 34, size = 14, justifyH = "RIGHT" },
                { id = "level", kind = "text", bind = "unit.level",
                  x = 364, y = 60, w = 40, h = 22, size = 12, color = "#F5BE55" },
            },
        },
        {
            id = "target", name = "Target Frame", type = "Target Frame",
            unit = "target", replaces = { "TargetFrame" },
            x = 1080, y = 760, w = 420, h = 110,
            layers = {
                { id = "bg", kind = "shape", svg = "svg/classic/target_bg.svg",
                  x = 0, y = 0, w = 420, h = 110 },
                { id = "hp", kind = "bar", bind = "unit.health", direction = "LEFT",
                  svg = "svg/classic/target_hp.svg", bg = "svg/classic/target_hp_bg.svg",
                  x = 20, y = 18, w = 380, h = 34 },
                { id = "power", kind = "bar", bind = "unit.power", direction = "LEFT",
                  svg = "svg/classic/target_power.svg", bg = "svg/classic/target_power_bg.svg",
                  x = 60, y = 62, w = 340, h = 18 },
                { id = "name", kind = "text", bind = "unit.name",
                  x = 168, y = 18, w = 220, h = 34, size = 14, justifyH = "RIGHT" },
                { id = "hp_text", kind = "text", bind = "unit.health.percent",
                  x = 30, y = 18, w = 140, h = 34, size = 14, justifyH = "LEFT" },
                { id = "level", kind = "text", bind = "unit.level",
                  x = 16, y = 60, w = 40, h = 22, size = 12, color = "#F5BE55" },
            },
        },
        {
            id = "xp", name = "XP Bar",
            x = 560, y = 1058, w = 800, h = 16,
            layers = {
                { id = "xp", kind = "bar", bind = "player.xp", direction = "RIGHT",
                  svg = "svg/classic/xp.svg", bg = "svg/classic/xp_bg.svg",
                  x = 0, y = 0, w = 800, h = 16 },
                { id = "xp_text", kind = "text", bind = "player.xp.percent",
                  x = 0, y = 0, w = 800, h = 16, size = 11 },
            },
        },
    },
})
