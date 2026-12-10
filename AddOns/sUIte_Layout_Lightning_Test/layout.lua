-- Exported by sUIte Designer. Re-exporting replaces this folder, so edit the design, not this file.
-- Format: AddOns/sUIte/EXPORT_FORMAT.md (format 1).

sUIte.RegisterLayout((...), {
    format = 1,
    name = "Lightning Test",
    design = { width = 1920, height = 1080 },
    parents = {
        {
            id = "player", name = "Player",
            unit = "player", replaces = { "PlayerFrame" },
            x = 57, y = 17, w = 376, h = 126,
            layers = {
                { id = "layer1", name = "Health", kind = "bar", bind = "unit.health", direction = "RIGHT",
                  svg = "svg/player_1.svg", bg = "svg/player_1_bg.svg",
                  x = 0, y = 0, w = 336, h = 96 },
                { id = "layer2", name = "Mana", kind = "bar", bind = "unit.power", direction = "RIGHT",
                  svg = "svg/player_2.svg", bg = "svg/player_2_bg.svg",
                  x = 40, y = 40, w = 336, h = 86 },
            },
        },
    },
})
