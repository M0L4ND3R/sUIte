-- Preset "Minimal": small flat bars, no pictures at all.
-- Because it uses no SVG files it also works if SVG drawing ever fails.

sUIte.RegisterLayout((...), {
    format = 1,
    id = "minimal",
    name = "Minimal",
    design = { width = 1920, height = 1080 },

    parents = {
        {
            id = "player", name = "Player Frame", type = "Player Frame",
            unit = "player", replaces = { "PlayerFrame" },
            x = 640, y = 800, w = 260, h = 32,
            layers = {
                { id = "hp", kind = "bar", bind = "unit.health", direction = "RIGHT",
                  color = "#3CB96A", bgColor = "#000000B0",
                  x = 0, y = 0, w = 260, h = 22 },
                { id = "power", kind = "bar", bind = "unit.power", direction = "RIGHT",
                  color = "#3A7BD5", bgColor = "#000000B0",
                  x = 0, y = 24, w = 260, h = 8 },
                { id = "name", kind = "text", bind = "unit.name",
                  x = 6, y = 0, w = 180, h = 22, size = 12, justifyH = "LEFT" },
                { id = "hp_text", kind = "text", bind = "unit.health.percent",
                  x = 190, y = 0, w = 64, h = 22, size = 12, justifyH = "RIGHT" },
            },
        },
        {
            id = "target", name = "Target Frame", type = "Target Frame",
            unit = "target", replaces = { "TargetFrame" },
            x = 1020, y = 800, w = 260, h = 32,
            layers = {
                { id = "hp", kind = "bar", bind = "unit.health", direction = "LEFT",
                  color = "#3CB96A", bgColor = "#000000B0",
                  x = 0, y = 0, w = 260, h = 22 },
                { id = "power", kind = "bar", bind = "unit.power", direction = "LEFT",
                  color = "#3A7BD5", bgColor = "#000000B0",
                  x = 0, y = 24, w = 260, h = 8 },
                { id = "name", kind = "text", bind = "unit.name",
                  x = 74, y = 0, w = 180, h = 22, size = 12, justifyH = "RIGHT" },
                { id = "hp_text", kind = "text", bind = "unit.health.percent",
                  x = 6, y = 0, w = 64, h = 22, size = 12, justifyH = "LEFT" },
            },
        },
        {
            id = "xp", name = "XP Bar",
            x = 660, y = 1058, w = 600, h = 20,
            layers = {
                { id = "xp_text", kind = "text", bind = "player.xp.percent",
                  x = 0, y = 0, w = 600, h = 12, size = 10 },
                { id = "xp", kind = "bar", bind = "player.xp", direction = "RIGHT",
                  color = "#9B6FE0", bgColor = "#000000B0",
                  x = 0, y = 14, w = 600, h = 6 },
            },
        },
    },
})
