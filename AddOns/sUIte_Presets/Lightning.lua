-- Preset "Lightning": health bars that step up like a lightning bolt  _____/-----/"""""
-- The player's bolt rises to the right; the target's is a mirror image.

sUIte.RegisterLayout((...), {
    format = 1,
    id = "lightning",
    name = "Lightning",
    design = { width = 1920, height = 1080 },

    parents = {
        {
            id = "player", name = "Player Frame", type = "Player Frame",
            unit = "player", replaces = { "PlayerFrame" },
            x = 410, y = 760, w = 430, h = 84,
            layers = {
                { id = "hp", kind = "bar", bind = "unit.health", direction = "RIGHT",
                  svg = "svg/lightning/player_hp.svg", bg = "svg/lightning/player_hp_bg.svg",
                  x = 20, y = 4, w = 384, h = 58 },
                { id = "power", kind = "bar", bind = "unit.power", direction = "RIGHT",
                  svg = "svg/lightning/player_power.svg", bg = "svg/lightning/player_power_bg.svg",
                  x = 20, y = 66, w = 280, h = 12 },
                -- Texts sit in the empty corners the steps leave behind.
                { id = "level", kind = "text", bind = "unit.level",
                  x = 22, y = 8, w = 60, h = 14, size = 11, color = "#F5BE55",
                  justifyH = "LEFT", justifyV = "TOP" },
                { id = "name", kind = "text", bind = "unit.name",
                  x = 22, y = 22, w = 118, h = 20, size = 13,
                  justifyH = "LEFT", justifyV = "BOTTOM" },
                { id = "hp_text", kind = "text", bind = "unit.health.percent",
                  x = 300, y = 26, w = 104, h = 20, size = 16,
                  justifyH = "RIGHT", justifyV = "TOP" },
            },
        },
        {
            id = "target", name = "Target Frame", type = "Target Frame",
            unit = "target", replaces = { "TargetFrame" },
            x = 1080, y = 760, w = 430, h = 84,
            layers = {
                { id = "hp", kind = "bar", bind = "unit.health", direction = "LEFT",
                  svg = "svg/lightning/target_hp.svg", bg = "svg/lightning/target_hp_bg.svg",
                  x = 26, y = 4, w = 384, h = 58 },
                { id = "power", kind = "bar", bind = "unit.power", direction = "LEFT",
                  svg = "svg/lightning/target_power.svg", bg = "svg/lightning/target_power_bg.svg",
                  x = 130, y = 66, w = 280, h = 12 },
                { id = "level", kind = "text", bind = "unit.level",
                  x = 348, y = 8, w = 60, h = 14, size = 11, color = "#F5BE55",
                  justifyH = "RIGHT", justifyV = "TOP" },
                { id = "name", kind = "text", bind = "unit.name",
                  x = 290, y = 22, w = 118, h = 20, size = 13,
                  justifyH = "RIGHT", justifyV = "BOTTOM" },
                { id = "hp_text", kind = "text", bind = "unit.health.percent",
                  x = 26, y = 26, w = 104, h = 20, size = 16,
                  justifyH = "LEFT", justifyV = "TOP" },
            },
        },
        {
            id = "xp", name = "XP Bar",
            x = 550, y = 1058, w = 820, h = 16,
            layers = {
                { id = "xp", kind = "bar", bind = "player.xp", direction = "RIGHT",
                  svg = "svg/lightning/xp.svg", bg = "svg/lightning/xp_bg.svg",
                  x = 0, y = 0, w = 820, h = 16 },
                { id = "xp_text", kind = "text", bind = "player.xp.percent",
                  x = 0, y = 0, w = 820, h = 16, size = 11 },
            },
        },
    },
})
