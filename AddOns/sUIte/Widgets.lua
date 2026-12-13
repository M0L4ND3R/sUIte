-- sUIte: layer kinds that show game data or move real Blizzard widgets into a design.
--   aura        a row of the unit's buffs (filter HELPFUL) or debuffs (HARMFUL)
--   questlist   a scrollable list of every quest in the quest log, by zone
--   chat        the box the real chat (ChatFrame1 and its docked tabs) is moved into
--   chatinput   the box the chat edit box is moved into
--   button      a clickable picture that opens a game window or a sUIte window
--   micromenu   sUIte's own micro menu buttons (kit slots, game icons) opening the game windows
--   bags        the real bag buttons, moved into the box (backpack last)
-- Kinds that move Blizzard frames do it while the layer is in use (lf.sUIteActivate) and
-- put everything back when the design is turned off.

local S = sUIte
local W = {}
S.Widgets = W

local FONT = "Fonts\\FRIZQT__.TTF"
local NUMBER_FONT = "Fonts\\ARIALN.TTF"

local function IsSecret(v) return S.Bindings and S.Bindings.IsSecret(v) end
local function Vector(lf, layout, l)
    local back = S.Render.MakeVector(lf, layout, l.svg, "BACKGROUND")
    if back then back:SetAllPoints(lf) end
    return back
end

-- "MinimapCluster.BorderTop" -> MinimapCluster.BorderTop
function W.Resolve(name)
    if type(name) ~= "string" or name == "" then return nil end
    local obj
    for part in name:gmatch("[^%.]+") do
        if obj == nil then obj = _G[part] elseif type(obj) == "table" then obj = obj[part] else return nil end
        if obj == nil then return nil end
    end
    if type(obj) ~= "table" then return nil end
    return obj
end

-- Remembers where a frame was, once, so it can be put back.
local homes = setmetatable({}, { __mode = "k" })
local function SaveHome(fr)
    if homes[fr] then return homes[fr] end
    local h = { points = {} }
    pcall(function()
        h.parent = fr:GetParent()
        h.scale = fr.GetScale and fr:GetScale() or 1
        h.strata = fr.GetFrameStrata and fr:GetFrameStrata() or nil
        h.level = fr.GetFrameLevel and fr:GetFrameLevel() or nil
        h.alpha = fr.GetAlpha and fr:GetAlpha() or 1
        for i = 1, (fr:GetNumPoints() or 0) do h.points[i] = { fr:GetPoint(i) } end
    end)
    homes[fr] = h
    return h
end
local function RestoreHome(fr, keepParent)
    local h = homes[fr]
    if not h then return end
    pcall(function()
        if not keepParent and h.parent then fr:SetParent(h.parent) end
        if h.scale and fr.SetScale then fr:SetScale(h.scale) end
        if h.strata and fr.SetFrameStrata then fr:SetFrameStrata(h.strata) end
        if h.level and fr.SetFrameLevel then fr:SetFrameLevel(h.level) end
        fr:ClearAllPoints()
        for _, p in ipairs(h.points) do fr:SetPoint(unpack(p)) end
    end)
    homes[fr] = nil
end
W.SaveHome, W.RestoreHome = SaveHome, RestoreHome

---------------------------------------------------------------------------
-- aura: icons in a row (box height = icon size), duration over the icon's
-- bottom, stack count, cooldown swipe, tooltip, debuff border by type.
-- Right-click cancels a player buff through a secure button ("cancelaura"),
-- which the game only allows out of combat; otherwise nothing happens.
---------------------------------------------------------------------------
local DEBUFF_COLORS = {
    Magic = { 0.2, 0.6, 1 }, Curse = { 0.6, 0, 1 }, Disease = { 0.6, 0.4, 0 }, Poison = { 0, 0.6, 0 },
    none = { 0.8, 0, 0 },
}

-- The aura filter of a layer. Exports from before 0.4.0 have none: a layer in a
-- "Debuff Bar" parent, or whose name says "debuff", shows debuffs.
function W.AuraFilter(l, parentType)
    local f = type(l.filter) == "string" and l.filter:upper() or nil
    if f == "HELPFUL" or f == "HARMFUL" then return f end
    local name = tostring(l.name or l.id or ""):lower()
    if tostring(parentType or ""):lower() == "debuff bar" or name:find("debuff", 1, true) then return "HARMFUL" end
    return "HELPFUL"
end

-- name, icon, count, dispelType, duration, expirationTime, auraInstanceID of aura i, or nil.
function W.AuraAt(unit, i, filter)
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local ok, d = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
        if ok then
            if type(d) ~= "table" then return nil end
            return d.name, d.icon, d.applications, d.dispelName, d.duration, d.expirationTime, d.auraInstanceID
        end
    end
    if UnitAura then
        local name, icon, count, dtype, duration, expires = UnitAura(unit, i, filter)
        return name, icon, count, dtype, duration, expires
    end
    local fn = filter == "HARMFUL" and UnitDebuff or UnitBuff
    if fn then
        local name, icon, count, dtype, duration, expires = fn(unit, i)
        return name, icon, count, dtype, duration, expires
    end
    return nil
end

function W.FormatTime(left)
    if left >= 3600 then return string.format("%dh", math.floor(left / 3600 + 0.5)) end
    if left >= 60 then return string.format("%dm", math.floor(left / 60 + 0.5)) end
    if left >= 10 then return string.format("%d", math.floor(left + 0.5)) end
    return string.format("%.1f", left)
end

-- Icons style (0.4.0): icons in a row inside `host` (a frame covering the layer).
local function BuildAuraIcons(lf, host, layout, l, unit, preview, ctx)
    local filter = W.AuraFilter(l, ctx and ctx.parentType)
    local w, h = lf:GetWidth(), lf:GetHeight()
    local gap = math.max(1, math.floor(h * 0.08 + 0.5))
    local fits = math.max(1, math.floor((w + gap) / (h + gap)))
    local n = math.floor(tonumber(l.count) or fits)
    if n > fits then n = fits end
    if n < 1 then n = 1 elseif n > 40 then n = 40 end
    lf.sUIteAuraFilter = filter
    local cancel = unit == "player" and filter == "HELPFUL"
    local icons = {}
    for i = 1, n do
        local b
        if cancel and not preview then
            local ok, made = pcall(CreateFrame, "Button", nil, host, "SecureActionButtonTemplate")
            if ok and made then
                b = made
                b:SetAttribute("type2", "cancelaura")
                b:SetAttribute("unit", "player")
                b:SetAttribute("index", i)
                b:SetAttribute("filter", "HELPFUL")
                -- acts once, on release, whatever ActionButtonUseKeyDown says (ActionBars.SetupClicks)
                if not (S.ActionBars and S.ActionBars.SetupClicks
                    and S.ActionBars.SetupClicks(b, "mouse", nil, { "RightButton" })) then
                    b:RegisterForClicks("RightButtonUp")
                end
                b.sUIteSecure = true
            end
        end
        b = b or CreateFrame("Button", nil, host)
        b:SetSize(h, h)
        b:SetPoint("TOPLEFT", host, "TOPLEFT", (i - 1) * (h + gap), 0)
        -- everything visible sits in a plain holder, so empty icons can be hidden in combat
        local holder = CreateFrame("Frame", nil, b)
        holder:SetAllPoints(b)
        local border = holder:CreateTexture(nil, "BACKGROUND")
        border:SetAllPoints(holder)
        border:SetColorTexture(0, 0, 0, 0.8)
        local inset = math.max(1, math.floor(h / 20 + 0.5))
        local tex = holder:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("TOPLEFT", holder, "TOPLEFT", inset, -inset)
        tex:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -inset, inset)
        if tex.SetTexCoord then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        local cd
        local okC, made = pcall(CreateFrame, "Cooldown", nil, holder, "CooldownFrameTemplate")
        if okC and made then
            cd = made
            cd:SetAllPoints(tex)
            if cd.SetReverse then cd:SetReverse(true) end
            if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
            if cd.SetDrawEdge then cd:SetDrawEdge(false) end
        end
        local over = CreateFrame("Frame", nil, holder)
        over:SetAllPoints(holder)
        over:SetFrameLevel(holder:GetFrameLevel() + 3)
        local fsize = math.max(7, math.floor(h * 0.32 + 0.5))
        local count = over:CreateFontString(nil, "OVERLAY")
        count:SetFont(NUMBER_FONT, fsize + 1, "OUTLINE")
        count:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -inset, -inset)
        local time = over:CreateFontString(nil, "OVERLAY")
        time:SetFont(NUMBER_FONT, fsize, "OUTLINE")
        time:SetPoint("BOTTOM", holder, "BOTTOM", 0, inset)
        if preview then
            tex:SetColorTexture(0.3, 0.3, 0.35, 0.8)
        else
            holder:Hide()
            if not b.sUIteSecure then b:Hide() end
        end
        icons[i] = { button = b, holder = holder, border = border, tex = tex, cd = cd, count = count, time = time, index = i }
        b:SetScript("OnEnter", function(self)
            local ic = icons[i]
            if not GameTooltip or not ic.has then return end
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
            local ok = pcall(GameTooltip.SetUnitAura, GameTooltip, ic.unit, i, filter)
            if not ok and ic.auraID and GameTooltip.SetUnitBuffByAuraInstanceID then
                ok = pcall(filter == "HARMFUL" and GameTooltip.SetUnitDebuffByAuraInstanceID or GameTooltip.SetUnitBuffByAuraInstanceID,
                    GameTooltip, ic.unit, ic.auraID)
            end
            if ok then GameTooltip:Show() else GameTooltip:Hide() end
        end)
        b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    lf.sUIteAuraIcons = icons
    if preview then return end

    local function setIcon(ic, u, name, icon, cnt, dtype, duration, expires, auraID)
        ic.unit, ic.auraID = u, auraID
        if type(name) == "nil" then
            ic.has = false
            ic.holder:Hide()
            -- (secure cancel buttons always stay shown: showing them again in combat is not allowed,
            -- and an empty one does nothing when clicked)
            if not ic.button.sUIteSecure then ic.button:Hide() end
            return
        end
        ic.has = true
        ic.tex:SetTexture(icon)
        if IsSecret(cnt) then
            local shown = false
            if auraID and C_UnitAuras and C_UnitAuras.GetAuraApplicationDisplayCount then
                local ok, s = pcall(C_UnitAuras.GetAuraApplicationDisplayCount, u, auraID, 2, 999)
                shown = ok and pcall(ic.count.SetText, ic.count, s)
            end
            if not shown then ic.count:SetText("") end
        else
            cnt = tonumber(cnt) or 0
            ic.count:SetText(cnt > 1 and tostring(cnt) or "")
        end
        if filter == "HARMFUL" then
            local c = DEBUFF_COLORS.none
            if not IsSecret(dtype) and type(dtype) == "string" and DEBUFF_COLORS[dtype] then c = DEBUFF_COLORS[dtype] end
            ic.border:SetColorTexture(c[1], c[2], c[3], 1)
        else
            ic.border:SetColorTexture(0, 0, 0, 0.8)
        end
        if not IsSecret(duration) and not IsSecret(expires) and tonumber(duration) and duration > 0 and tonumber(expires) then
            ic.expires = expires
            if ic.cd then pcall(ic.cd.SetCooldown, ic.cd, expires - duration, duration) end
        else
            ic.expires = nil
            if ic.cd then
                if ic.cd.Clear then pcall(ic.cd.Clear, ic.cd) else pcall(ic.cd.SetCooldown, ic.cd, 0, 0) end
            end
        end
        if ic.expires then
            local left = ic.expires - GetTime()
            ic.time:SetText(left > 0 and W.FormatTime(left) or "")
        else
            ic.time:SetText("")
        end
        ic.holder:Show()
        if not ic.button.sUIteSecure then ic.button:Show() end
    end

    S.Bindings.Register({ name = l.name, unit = unit, units = { [unit] = true }, frame = host, poll = "fast",
        events = { UNIT_AURA = true, PLAYER_ENTERING_WORLD = true },
        clear = function() for _, ic in ipairs(icons) do setIcon(ic, unit, nil) end end,
        update = function(wg)
            for k = 1, #icons do setIcon(icons[k], wg.unit, W.AuraAt(wg.unit, k, filter)) end
        end })
end

---------------------------------------------------------------------------
-- aura, bars style (Elkano's Buff Bars style, the default): one row per aura from top to
-- bottom: the icon on the left (square, row height, stacks on it), then the parent's
-- cloned `aura.time` template bar (or a kit `row` with an accent fill) filling with the time
-- left, the aura name on the left and the time on the right ON the bar. The background stays
-- transparent; each row shows the kit `row` faintly. Debuff rows are coloured by type.
-- Right-click cancels a player buff (secure "cancelaura" button over the row). Sorted by the
-- setting buffs.sort (time / name / added). The secure buttons can't change in combat: entering
-- combat sets them back to the game's order, and in combat each row shows the aura its button
-- cancels, so a right-click always cancels the buff under the mouse.
-- The setting buffs.style (once the player picks it) or the layer's `style` picks bars / icons.
---------------------------------------------------------------------------
local function Setting(key, default)
    if S.Render and S.Render.Setting then return S.Render.Setting(key, default) end
    return default
end

local AURA_SORTS = {
    -- permanent auras first, then the most time left (the next to run out at the bottom)
    time = function(a, b)
        local ra, rb = a.left or math.huge, b.left or math.huge
        if ra ~= rb then return ra > rb end
        return a.index < b.index
    end,
    name = function(a, b)
        if a.name ~= b.name then return tostring(a.name) < tostring(b.name) end
        return a.index < b.index
    end,
}

W.auraStates = {}   -- every aura layer: { lf, l, hosts = { bars = frame, icons = frame }, style, ... }

local function BuildAuraBars(lf, host, layout, l, unit, preview, ctx, st)
    local Rr = S.Render
    local filter = W.AuraFilter(l, ctx and ctx.parentType)
    local tl = Rr.FindTemplate(ctx and ctx.parentDef, "aura.time")
    local kit = Rr.Kit(layout)
    local w, h = lf:GetWidth(), lf:GetHeight()
    local rowH = math.floor(tonumber(tl and tl.h) or 20)
    if rowH < 8 then rowH = 8 end
    if rowH > h then rowH = math.max(1, math.floor(h)) end
    local gap = math.max(1, math.floor(rowH * 0.15 + 0.5))
    local fits = math.max(1, math.floor((h + gap) / (rowH + gap)))
    local n = math.floor(tonumber(l.count) or fits)
    if n > fits then n = fits end
    if n < 1 then n = 1 elseif n > 40 then n = 40 end
    local barX = rowH + gap
    local barW = math.max(1, w - barX)
    local cancel = unit == "player" and filter == "HELPFUL" and not preview
    local fsize = math.max(8, math.min(14, math.floor(rowH * 0.55 + 0.5)))
    local tr, tg, tb = Rr.KitTextColor(kit)
    local rows = {}
    for i = 1, n do
        local b
        if cancel then
            local ok, made = pcall(CreateFrame, "Button", nil, host, "SecureActionButtonTemplate")
            if ok and made then
                b = made
                b:SetAttribute("type2", "cancelaura")
                b:SetAttribute("unit", "player")
                b:SetAttribute("index", i)
                b:SetAttribute("filter", "HELPFUL")
                -- acts once, on release, whatever ActionButtonUseKeyDown says (ActionBars.SetupClicks)
                if not (S.ActionBars and S.ActionBars.SetupClicks
                    and S.ActionBars.SetupClicks(b, "mouse", nil, { "RightButton" })) then
                    b:RegisterForClicks("RightButtonUp")
                end
                b.sUIteSecure = true
            end
        end
        b = b or CreateFrame("Button", nil, host)
        b:SetSize(w, rowH)
        b:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -(i - 1) * (rowH + gap))
        local holder = CreateFrame("Frame", nil, b)
        holder:SetAllPoints(b)
        holder:SetSize(w, rowH)
        local faint = Rr.KitPart(holder, "row", kit)
        if faint and faint.SetAlpha then faint:SetAlpha(0.35) end
        local iconBox = CreateFrame("Frame", nil, holder)
        iconBox:SetSize(rowH, rowH)
        iconBox:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
        iconBox:SetFrameLevel(holder:GetFrameLevel() + 1)
        local border = iconBox:CreateTexture(nil, "BACKGROUND")
        border:SetAllPoints(iconBox)
        border:SetColorTexture(0, 0, 0, 0.8)
        local inset = math.max(1, math.floor(rowH / 20 + 0.5))
        local tex = iconBox:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("TOPLEFT", iconBox, "TOPLEFT", inset, -inset)
        tex:SetPoint("BOTTOMRIGHT", iconBox, "BOTTOMRIGHT", -inset, inset)
        if tex.SetTexCoord then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        local bar
        if tl then
            bar = Rr.CloneBar(holder, layout, tl, barW, rowH, holder:GetFrameLevel() + 1)
        else
            bar = Rr.KitBar(holder, layout, kit, barW, rowH, holder:GetFrameLevel() + 1, 0)
        end
        bar.frame:SetPoint("TOPLEFT", holder, "TOPLEFT", barX, 0)
        local over = CreateFrame("Frame", nil, holder)
        over:SetAllPoints(holder)
        over:SetFrameLevel(bar.frame:GetFrameLevel() + 12)
        local name = over:CreateFontString(nil, "OVERLAY")
        Rr.KitFont(name, layout, kit, fsize, "OUTLINE", FONT)
        name:SetPoint("LEFT", holder, "LEFT", barX + 4, 0)
        name:SetPoint("RIGHT", holder, "RIGHT", -(fsize * 3 + 6), 0)
        name:SetJustifyH("LEFT")
        name:SetTextColor(tr, tg, tb, 1)
        if name.SetWordWrap then name:SetWordWrap(false) end
        local time = over:CreateFontString(nil, "OVERLAY")
        Rr.KitFont(time, layout, kit, fsize, "OUTLINE", NUMBER_FONT)
        time:SetPoint("RIGHT", holder, "RIGHT", -4, 0)
        time:SetJustifyH("RIGHT")
        time:SetTextColor(tr, tg, tb, 1)
        local count = over:CreateFontString(nil, "OVERLAY")
        count:SetFont(NUMBER_FONT, math.max(7, fsize), "OUTLINE")
        count:SetPoint("BOTTOMRIGHT", iconBox, "BOTTOMRIGHT", -1, 1)
        local row = { button = b, holder = holder, border = border, tex = tex, bar = bar, name = name, time = time,
            count = count, secure = b.sUIteSecure == true, index = i }
        rows[i] = row
        if preview then
            tex:SetColorTexture(0.3, 0.3, 0.35, 0.8)
            name:SetText(i == 1 and "Arcane Intellect" or "Aura " .. i)
            time:SetText(i == 1 and "28m" or "")
            Rr.SetClone(bar, 1 - (i - 1) / math.max(1, n))
        else
            holder:Hide()
            if not row.secure then b:Hide() end
        end
        b:SetScript("OnEnter", function(self)
            local e = row.entry
            if not GameTooltip or not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
            local ok = pcall(GameTooltip.SetUnitAura, GameTooltip, row.unit, e.index, filter)
            if not ok and e.auraID and GameTooltip.SetUnitBuffByAuraInstanceID then
                ok = pcall(filter == "HARMFUL" and GameTooltip.SetUnitDebuffByAuraInstanceID or GameTooltip.SetUnitBuffByAuraInstanceID,
                    GameTooltip, row.unit, e.auraID)
            end
            if ok then GameTooltip:Show() else GameTooltip:Hide() end
        end)
        b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    lf.sUIteAuraBars = rows
    if preview then return end

    local function tick(row, now)
        local e = row.entry
        if not e then return end
        if e.expires then
            local left = e.expires - now
            if left < 0 then left = 0 end
            S.Render.SetClone(row.bar, left / e.duration)
            row.time:SetText(left > 0 and W.FormatTime(left) or "")
        else
            S.Render.SetClone(row.bar, 1)
            row.time:SetText("")
        end
    end

    local function setRow(row, u, e)
        row.unit = u
        row.entry = e
        if not e then
            row.holder:Hide()
            if not row.secure then row.button:Hide() end
            return
        end
        row.tex:SetTexture(e.icon)
        if not pcall(row.name.SetFormattedText, row.name, "%s", e.name) then row.name:SetText("") end
        local cnt = e.count
        if IsSecret(cnt) then
            local shown = false
            if e.auraID and C_UnitAuras and C_UnitAuras.GetAuraApplicationDisplayCount then
                local ok, s = pcall(C_UnitAuras.GetAuraApplicationDisplayCount, u, e.auraID, 2, 999)
                shown = ok and pcall(row.count.SetText, row.count, s)
            end
            if not shown then row.count:SetText("") end
        else
            cnt = tonumber(cnt) or 0
            row.count:SetText(cnt > 1 and tostring(cnt) or "")
        end
        if filter == "HARMFUL" then
            local c = DEBUFF_COLORS.none
            if not IsSecret(e.dtype) and type(e.dtype) == "string" and DEBUFF_COLORS[e.dtype] then c = DEBUFF_COLORS[e.dtype] end
            row.border:SetColorTexture(c[1], c[2], c[3], 1)
            S.Render.TintClone(row.bar, c[1], c[2], c[3], 0.85)
        end
        if row.secure and not InCombatLockdown() and row.button:GetAttribute("index") ~= e.index then
            row.button:SetAttribute("index", e.index)
        end
        tick(row, GetTime())
        row.holder:Show()
        if not row.secure then row.button:Show() end
    end

    local function collect(u)
        local list, now, sortable = {}, GetTime(), true
        for i = 1, 40 do
            local name, icon, cnt, dtype, duration, expires, auraID = W.AuraAt(u, i, filter)
            if type(name) == "nil" then break end
            local e = { index = i, name = name, icon = icon, count = cnt, dtype = dtype, auraID = auraID }
            if IsSecret(name) or IsSecret(duration) or IsSecret(expires) then
                sortable = false
            elseif tonumber(duration) and duration > 0 and tonumber(expires) then
                e.duration, e.expires, e.left = duration, expires, expires - now
            end
            list[#list + 1] = e
        end
        local how = Setting("buffs.sort", "time")
        if sortable and AURA_SORTS[how] then
            table.sort(list, AURA_SORTS[how])
        end
        return list
    end

    local acc = 0
    host:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + (elapsed or 0)
        if acc < 0.05 then return end
        acc = 0
        local now = GetTime()
        for _, row in ipairs(rows) do
            if row.entry and row.entry.expires then tick(row, now) end
        end
    end)

    -- entering combat: the secure buttons go back to the game's order (row k = aura k)
    st.enterCombat = function()
        if not cancel or InCombatLockdown() then return end
        for _, row in ipairs(rows) do
            if row.secure then row.button:SetAttribute("index", row.index) end
        end
    end
    st.barsWidget = S.Bindings.Register({ name = l.name, unit = unit, units = { [unit] = true }, frame = host, poll = "fast",
        events = { UNIT_AURA = true, PLAYER_ENTERING_WORLD = true },
        clear = function() for _, row in ipairs(rows) do setRow(row, unit, nil) end end,
        update = function(wg)
            local list = collect(wg.unit)
            if cancel and InCombatLockdown() then
                -- in combat the secure buttons can't change: each row shows the aura its button cancels
                local byIndex = {}
                for _, e in ipairs(list) do byIndex[e.index] = e end
                for k = 1, #rows do
                    local row = rows[k]
                    setRow(row, wg.unit, byIndex[row.secure and tonumber(row.button:GetAttribute("index")) or k])
                end
                return
            end
            for k = 1, #rows do setRow(rows[k], wg.unit, list[k]) end
        end })
end

-- bars or icons for a layer: the setting buffs.style once the player picked it, else the layer's
-- `style`; exports from before 0.5.0 (no style) keep icons unless the box holds 3 bar rows.
function W.AuraStyle(l, lf)
    if S.Render and S.Render.SettingChosen and S.Render.SettingChosen("buffs.style") then
        local s = Setting("buffs.style", "bars")
        if s == "bars" or s == "icons" then return s end
    end
    local s = type(l.style) == "string" and l.style:lower() or nil
    if s == "bars" or s == "icons" then return s end
    return (lf:GetHeight() or 0) >= 54 and "bars" or "icons"
end

-- Shows the layer's current style (built the first time it is needed; waits for the end of combat).
function W.ShowAuraStyle(st)
    local style = W.AuraStyle(st.l, st.lf)
    if st.style == style then return end
    if st.style and InCombatLockdown() then
        st.pending = true
        return
    end
    st.pending = nil
    local host = st.hosts[style]
    if not host then
        host = CreateFrame("Frame", nil, st.lf)
        host:SetPoint("TOPLEFT", st.lf, "TOPLEFT", 0, 0)
        host:SetSize(st.lf:GetWidth(), st.lf:GetHeight())
        host:SetFrameLevel(st.lf:GetFrameLevel())
        st.hosts[style] = host
        if style == "bars" then
            BuildAuraBars(st.lf, host, st.layout, st.l, st.unit, st.preview, st.ctx, st)
        else
            BuildAuraIcons(st.lf, host, st.layout, st.l, st.unit, st.preview, st.ctx)
        end
    end
    for s, other in pairs(st.hosts) do
        if s ~= style then other:Hide() end
    end
    host:Show()
    st.style = style
    st.lf.sUIteAuraStyle = style
end

function W.BuildAura(lf, layout, l, unit, preview, ctx)
    Vector(lf, layout, l)
    lf.sUIteAuraFilter = W.AuraFilter(l, ctx and ctx.parentType)
    local st = { lf = lf, layout = layout, l = l, unit = unit, preview = preview, ctx = ctx, hosts = {} }
    lf.sUIteAura = st
    if not preview then W.auraStates[#W.auraStates + 1] = st end
    W.ShowAuraStyle(st)
end

local auraEvents = CreateFrame("Frame")
auraEvents:RegisterEvent("PLAYER_REGEN_DISABLED")
auraEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
auraEvents:SetScript("OnEvent", function(_, event)
    for _, st in ipairs(W.auraStates) do
        st.combat = event == "PLAYER_REGEN_DISABLED"
        if st.combat then
            if st.enterCombat then pcall(st.enterCombat) end
        elseif st.pending then
            pcall(W.ShowAuraStyle, st)
        end
        if st.barsWidget then S.Bindings.Update(st.barsWidget) end
    end
end)

---------------------------------------------------------------------------
-- questlist: "[25] The Hermit" coloured by difficulty under its zone, then the
-- objectives ("0/10 Ghoul Fang", or "Quest Complete!" in green). Mouse wheel scrolls,
-- a thin scrollbar shows when it overflows. Left-click a title opens the quest log at
-- it, shift-click tracks / untracks it, a click on a zone folds it.
---------------------------------------------------------------------------
local function Objective(text, done, have, need)
    if type(text) ~= "string" then text = "" end
    -- "Ghoul Fang: 0/10" -> "0/10 Ghoul Fang"
    local what, a, b = text:match("^(.-):%s*(%d+)%s*/%s*(%d+)%s*$")
    if what and what ~= "" then return a .. "/" .. b .. " " .. what end
    if text == "" and have and need then return tostring(have) .. "/" .. tostring(need) end
    return text
end
W.Objective = Objective

-- One objective: text (as above), done, and for a progress bar name + have / need ("3/10 Ghoul
-- Fang", "Ghoul Fang: 3/10") or pct (progress bar objectives, 0-100).
function W.ObjectiveInfo(text, done, have, need, otype, questID)
    local o = { text = Objective(text, done, have, need), done = done == true }
    local raw = type(text) == "string" and text or ""
    local what, a, b = raw:match("^(.-):%s*(%d+)%s*/%s*(%d+)%s*$")
    if not (what and what ~= "") then a, b, what = raw:match("^%s*(%d+)%s*/%s*(%d+)%s+(.+)$") end
    if raw == "" and tonumber(have) and tonumber(need) then a, b, what = have, need, "" end
    if a and tonumber(b) and tonumber(b) > 0 then
        o.name, o.have, o.need = what, tonumber(a), tonumber(b)
    elseif otype == "progressbar" and questID and GetQuestProgressBarPercent then
        local ok, pct = pcall(GetQuestProgressBarPercent, questID)
        if ok and type(pct) == "number" and not IsSecret(pct) then o.name, o.pct = raw ~= "" and raw or "Progress", pct end
    end
    return o
end

-- Every quest in the log: { { zone = "Duskwood", quests = { {title, level, id, index, complete, objectives={...}} } } }
function W.ReadQuests()
    local zones, zone = {}, nil
    local function addZone(name)
        zone = { zone = name or "", quests = {} }
        zones[#zones + 1] = zone
    end
    local function addQuest(q)
        if not zone then addZone("") end
        zone.quests[#zone.quests + 1] = q
    end
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local n = C_QuestLog.GetNumQuestLogEntries() or 0
        for i = 1, n do
            local info = C_QuestLog.GetInfo(i)
            if type(info) == "table" then
                if info.isHeader then
                    addZone(info.title)
                elseif not info.isHidden and info.title then
                    local id = info.questID
                    local complete = info.isComplete
                    if complete == nil and id and C_QuestLog.IsComplete then complete = C_QuestLog.IsComplete(id) end
                    local objs = {}
                    local list = id and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
                    for _, o in ipairs(type(list) == "table" and list or {}) do
                        objs[#objs + 1] = W.ObjectiveInfo(o.text, o.finished == true, o.numFulfilled, o.numRequired, o.type, id)
                    end
                    addQuest({ title = info.title, level = info.difficultyLevel or info.level, id = id, index = i,
                        complete = complete == true or complete == 1, group = info.suggestedGroup, objectives = objs })
                end
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        local n = GetNumQuestLogEntries() or 0
        for i = 1, n do
            local title, level, group, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
            if isHeader then
                addZone(title)
            elseif title then
                local objs = {}
                local num = GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(i) or 0
                for j = 1, num do
                    local text, _, finished = GetQuestLogLeaderBoard(j, i)
                    objs[#objs + 1] = W.ObjectiveInfo(text, finished == true or finished == 1)
                end
                addQuest({ title = title, level = level, id = questID, index = i, complete = isComplete == 1 or isComplete == true,
                    group = group, objectives = objs })
            end
        end
    end
    -- drop empty zones (collapsed headers)
    local out = {}
    for _, z in ipairs(zones) do
        if #z.quests > 0 then out[#out + 1] = z end
    end
    return out
end

function W.QuestColor(level)
    level = tonumber(level)
    if level and GetQuestDifficultyColor then
        local ok, c = pcall(GetQuestDifficultyColor, level)
        if ok and type(c) == "table" and c.r then return c.r, c.g, c.b end
    end
    local me = UnitLevel and tonumber(UnitLevel("player")) or level or 1
    local d = (level or me) - me
    if d >= 5 then return 1, 0.1, 0.1 elseif d >= 3 then return 1, 0.5, 0.25
    elseif d >= -2 then return 1, 0.82, 0 elseif d >= -8 then return 0.25, 0.75, 0.25 end
    return 0.5, 0.5, 0.5
end

local function OpenQuest(q)
    if q.id and QuestMapFrame_OpenToQuestDetails then
        if pcall(QuestMapFrame_OpenToQuestDetails, q.id) then return end
    end
    pcall(function()
        if QuestLogFrame and not QuestLogFrame:IsShown() then
            if ShowUIPanel then ShowUIPanel(QuestLogFrame) elseif ToggleQuestLog then ToggleQuestLog() end
        elseif not QuestLogFrame and ToggleQuestLog then
            ToggleQuestLog()
        end
        if QuestLog_SetSelection then QuestLog_SetSelection(q.index)
        elseif SelectQuestLogEntry then SelectQuestLogEntry(q.index) end
        if QuestLog_Update then QuestLog_Update() end
    end)
end

local function ToggleTrack(q)
    pcall(function()
        if q.id and C_QuestLog and C_QuestLog.GetQuestWatchType and C_QuestLog.AddQuestWatch then
            if C_QuestLog.GetQuestWatchType(q.id) ~= nil then C_QuestLog.RemoveQuestWatch(q.id)
            else C_QuestLog.AddQuestWatch(q.id) end
        elseif IsQuestWatched and AddQuestWatch then
            if IsQuestWatched(q.index) then RemoveQuestWatch(q.index) else AddQuestWatch(q.index) end
            if QuestWatch_Update then QuestWatch_Update() end
        end
    end)
end

-- With quest.bars (setting, and the layer's `bars` unless false) an objective with numbers
-- ("3/10 Ghoul Fang") is drawn as its name with a progress bar under it: the parent's cloned
-- `quest.progress` template bar, or a kit `row` with an accent fill; "3/10" and "30%" sit ON the
-- bar. quest.zones off: no zone headings (quests in quest log order).
function W.BuildQuestList(lf, layout, l, preview, ctx)
    Vector(lf, layout, l)
    local Rr = S.Render
    local size = tonumber(l.size) or 12
    local r0, g0, b0 = Rr.ParseColor(l.color or "#E6EDF3", 0.9, 0.93, 0.95, 1)
    local w, h = lf:GetWidth(), lf:GetHeight()
    local lineH = math.max(8, math.floor(size * 1.3 + 0.5))
    local tl = Rr.FindTemplate(ctx and ctx.parentDef, "quest.progress")
    local kit = Rr.Kit(layout)
    local barH = math.floor(tonumber(tl and tl.h) or math.max(8, size * 1.1 + 0.5))
    if barH < 6 then barH = 6 elseif barH > size * 2.5 then barH = math.floor(size * 2.5) end
    local objIndent = math.floor(size * 1.6)
    local barW = math.max(1, w - 6 - objIndent - 4)
    local ar, ag, ab = Rr.KitAccent(kit)
    local track = lf:CreateTexture(nil, "OVERLAY")
    track:SetPoint("TOPRIGHT", lf, "TOPRIGHT", 0, 0)
    track:SetSize(3, h)
    track:SetColorTexture(1, 1, 1, 0.08)
    local thumb = lf:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(1, 1, 1, 0.45)
    thumb:SetWidth(3)

    local rows = {}
    local state = { offset = 0, lines = {}, folded = {}, rows = rows, visible = 0 }
    lf.sUIteQuestList = state
    local rebuild, render

    local function wheel(_, delta)
        state.offset = state.offset - (delta or 0) * 3
        render()
    end
    local function Row(i)
        local row = rows[i]
        if row then return row end
        row = CreateFrame("Button", nil, lf)
        row:SetSize(math.max(1, w - 6), lineH)
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        local fs = row:CreateFontString(nil, "OVERLAY")
        fs:SetFont(FONT, size, "OUTLINE")
        fs:SetJustifyH("LEFT")
        if fs.SetJustifyV then fs:SetJustifyV("MIDDLE") end
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        row.fs = fs
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", wheel)
        row:SetScript("OnClick", function(self)
            local line = self.line
            if not line or preview then return end
            if line.kind == "zone" then
                state.folded[line.zone] = not state.folded[line.zone] or nil
                rebuild()
            elseif line.quest then
                if IsShiftKeyDown and IsShiftKeyDown() then ToggleTrack(line.quest) else OpenQuest(line.quest) end
            end
        end)
        rows[i] = row
        return row
    end
    local function Bar(row)
        if row.bar then return row.bar end
        local bar
        if tl then
            bar = Rr.CloneBar(row, layout, tl, barW, barH, row:GetFrameLevel() + 1)
        else
            bar = Rr.KitBar(row, layout, kit, barW, barH, row:GetFrameLevel() + 1, 1)
        end
        bar.frame:SetPoint("TOPLEFT", row, "TOPLEFT", 2 + objIndent, -lineH)
        local over = CreateFrame("Frame", nil, bar.frame)
        over:SetAllPoints(bar.frame)
        over:SetFrameLevel(bar.frame:GetFrameLevel() + 12)
        local fsz = math.max(7, math.min(size, math.floor(barH * 0.85 + 0.5)))
        bar.nums = over:CreateFontString(nil, "OVERLAY")
        Rr.KitFont(bar.nums, layout, kit, fsz, "OUTLINE", NUMBER_FONT)
        bar.nums:SetPoint("LEFT", bar.frame, "LEFT", 4, 0)
        bar.pct = over:CreateFontString(nil, "OVERLAY")
        Rr.KitFont(bar.pct, layout, kit, fsz, "OUTLINE", NUMBER_FONT)
        bar.pct:SetPoint("RIGHT", bar.frame, "RIGHT", -4, 0)
        row.bar = bar
        return bar
    end

    local function Height(line) return line.kind == "objbar" and (lineH + barH + 2) or lineH end

    render = function()
        local lines = state.lines
        -- the furthest offset that still fills the box
        local acc, maxOff = 0, #lines
        for i = #lines, 1, -1 do
            acc = acc + Height(lines[i])
            if acc > h then break end
            maxOff = i - 1
        end
        if state.offset > maxOff then state.offset = maxOff end
        if state.offset < 0 then state.offset = 0 end
        local y, k = 0, 0
        for i = state.offset + 1, #lines do
            local line = lines[i]
            local lh = Height(line)
            if y + lh > h and k > 0 then break end
            k = k + 1
            local row = Row(k)
            row.line = line
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", lf, "TOPLEFT", 0, -y)
            row:SetSize(math.max(1, w - 6), lh)
            row.fs:ClearAllPoints()
            row.fs:SetPoint("TOPLEFT", row, "TOPLEFT", 2 + (line.indent or 0), 0)
            row.fs:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, 0)
            row.fs:SetHeight(lineH)
            row.fs:SetText(line.kind == "objbar" and line.name or line.text)
            row.fs:SetTextColor(line.r, line.g, line.b, 1)
            if line.kind == "objbar" then
                local bar = Bar(row)
                local frac = line.pct and line.pct / 100 or (line.have / line.need)
                Rr.SetClone(bar, frac)
                if line.done then Rr.TintClone(bar, 0.25, 0.75, 0.3, 0.8) else Rr.TintClone(bar, ar, ag, ab, 0.8) end
                bar.nums:SetText(line.need and (line.have .. "/" .. line.need) or "")
                bar.pct:SetText(string.format("%d%%", math.floor(math.min(1, math.max(0, frac)) * 100 + 0.5)))
                bar.frame:Show()
            elseif row.bar then
                row.bar.frame:Hide()
            end
            row:Show()
            y = y + lh
        end
        for i = k + 1, #rows do
            rows[i].line = nil
            rows[i].fs:SetText("")
            rows[i]:Hide()
        end
        state.visible = k
        if #lines > k and #lines > 0 then
            local th = math.max(8, h * k / #lines)
            thumb:SetHeight(th)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", lf, "TOPRIGHT", 0, -(h - th) * state.offset / math.max(1, maxOff))
            track:Show()
            thumb:Show()
        else
            track:Hide()
            thumb:Hide()
        end
    end
    state.render = render

    rebuild = function()
        local lines = {}
        local zones = preview and {
            { zone = "Duskwood", quests = { { title = "The Hermit", level = 25, complete = true, objectives = {} },
                { title = "The Totem of Infliction", level = 25, objectives = { W.ObjectiveInfo("Ghoul Fang: 3/10") } } } },
        } or W.ReadQuests()
        local zonesOn = Setting("quest.zones", true) ~= false
        local barsOn = Setting("quest.bars", true) ~= false and l.bars ~= false
        local total = 0
        for _, z in ipairs(zones) do
            if zonesOn then
                lines[#lines + 1] = { kind = "zone", text = z.zone ~= "" and z.zone or "Quests", zone = z.zone,
                    r = 0.95, g = 0.95, b = 0.95, indent = 0 }
            end
            total = total + #z.quests
            if not (zonesOn and state.folded[z.zone]) then
                for _, q in ipairs(z.quests) do
                    local lvl = tonumber(q.level)
                    local tag = (tonumber(q.group) and q.group > 1) and "+" or ""
                    local r, g, b = W.QuestColor(lvl)
                    lines[#lines + 1] = { kind = "quest", quest = q, indent = zonesOn and math.floor(size * 0.6) or 0,
                        text = (lvl and ("[" .. lvl .. tag .. "] ") or "") .. tostring(q.title), r = r, g = g, b = b }
                    if q.complete then
                        lines[#lines + 1] = { kind = "obj", quest = q, text = "Quest Complete!", indent = objIndent,
                            r = 0.25, g = 0.9, b = 0.3 }
                    else
                        for _, o in ipairs(q.objectives) do
                            local dim = o.done and 0.6 or 1
                            local line = { kind = "obj", quest = q, text = o.text, indent = objIndent,
                                r = r0 * dim, g = g0 * dim, b = b0 * dim, done = o.done }
                            if barsOn and (o.need or o.pct) then
                                line.kind, line.name, line.have, line.need, line.pct = "objbar", o.name or o.text, o.have, o.need, o.pct
                            end
                            lines[#lines + 1] = line
                        end
                    end
                end
            end
        end
        state.lines, state.total = lines, total
        render()
    end
    state.rebuild = rebuild

    lf:EnableMouseWheel(true)
    lf:SetScript("OnMouseWheel", wheel)
    if preview then rebuild() return end
    W.questLists = W.questLists or {}
    W.questLists[#W.questLists + 1] = state
    S.Bindings.Register({ name = l.name, frame = lf, poll = "slow",
        events = { QUEST_LOG_UPDATE = true, QUEST_WATCH_LIST_CHANGED = true, UNIT_QUEST_LOG_CHANGED = true,
                   PLAYER_LEVEL_UP = true, PLAYER_ENTERING_WORLD = true, QUEST_ACCEPTED = true, QUEST_REMOVED = true },
        update = function() rebuild() end })
end

---------------------------------------------------------------------------
-- chat / chatinput: the real chat is moved into the design.
---------------------------------------------------------------------------
local Chat = { active = nil }
W.Chat = Chat
local CHAT_TEXTURES = { "Background", "TopLeftTexture", "BottomLeftTexture", "TopRightTexture", "BottomRightTexture",
    "LeftTexture", "RightTexture", "BottomTexture", "TopTexture" }

local function ChatFrames()
    local list = {}
    local n = NUM_CHAT_WINDOWS or 10
    for i = 1, n do
        local cf = _G["ChatFrame" .. i]
        if cf and (i == 1 or cf.isDocked) then list[#list + 1] = cf end
    end
    if #list == 0 and DEFAULT_CHAT_FRAME then list[1] = DEFAULT_CHAT_FRAME end
    return list
end

local function EditBoxes()
    local list = {}
    for _, cf in ipairs(ChatFrames()) do
        local eb = cf.editBox or (cf.GetName and _G[cf:GetName() .. "EditBox"])
        if eb then list[#list + 1] = eb end
    end
    return list
end

local chatAlpha = setmetatable({}, { __mode = "k" })
local function Fade(obj, on)
    if type(obj) ~= "table" or not obj.SetAlpha then return end
    if on then
        if chatAlpha[obj] == nil then chatAlpha[obj] = obj.GetAlpha and obj:GetAlpha() or 1 end
        if not obj.sUIteFadeHooked and hooksecurefunc then
            obj.sUIteFadeHooked = true
            hooksecurefunc(obj, "SetAlpha", function(self, a)
                if chatAlpha[self] ~= nil and Chat.active and a ~= 0 then self:SetAlpha(0) end
            end)
        end
        obj:SetAlpha(0)
    elseif chatAlpha[obj] ~= nil then
        local a = chatAlpha[obj]
        chatAlpha[obj] = nil
        obj:SetAlpha(a)
    end
end

local guard = false
local function HookPoints(fr)
    if not fr or fr.sUIteChatHooked or not hooksecurefunc then return end
    fr.sUIteChatHooked = true
    hooksecurefunc(fr, "SetPoint", function()
        if guard or not Chat.active then return end
        Chat.Apply()
    end)
end

local function Pin(fr, a, rel, ra, x, y, b, rel2, rb, x2, y2)
    if not fr then return end
    fr:ClearAllPoints()
    fr:SetPoint(a, rel, ra, x, y)
    if b then fr:SetPoint(b, rel2, rb, x2, y2) end
end

-- sUIte 0.5.0: no Blizzard chat art at all while a design holds the chat. Tabs and the edit box
-- get the style kit (scope "chat", given back by Chat.Restore), the text stays 6 px inside the
-- box, Blizzard's drag / resize handles do nothing, settings chat.fade and chat.fontsize apply.
local CHAT_INSET = 6
local chatMouse = setmetatable({}, { __mode = "k" })   -- handle -> mouse was enabled
local chatFont = setmetatable({}, { __mode = "k" })    -- chat frame -> { file, size, flags }
local chatFading = setmetatable({}, { __mode = "k" })  -- chat frame -> fading before

local function St() return S.Style end
local function ChatSetting(key, default)
    if S.Render and S.Render.Setting then return S.Render.Setting(key, default) end
    return default
end

-- An invisible Blizzard handle (resize grip, scroll buttons): no art, no mouse.
local function Mute(obj)
    if type(obj) ~= "table" or not obj.SetAlpha then return end
    Fade(obj, true)
    if obj.EnableMouse and obj.IsMouseEnabled and chatMouse[obj] == nil then
        local ok, en = pcall(obj.IsMouseEnabled, obj)
        chatMouse[obj] = ok and en or false
        pcall(obj.EnableMouse, obj, false)
    end
end

local function SelectedChat()
    if FCFDock_GetSelectedWindow and GENERAL_CHAT_DOCK then
        local ok, f = pcall(FCFDock_GetSelectedWindow, GENERAL_CHAT_DOCK)
        if ok and type(f) == "table" then return f end
    end
    if type(SELECTED_CHAT_FRAME) == "table" then return SELECTED_CHAT_FRAME end
    return ChatFrame1 or DEFAULT_CHAT_FRAME
end

-- Tab strip: kit `tab` / `tab.selected`, the tab text in the kit font and colours.
function Chat.SkinTabs()
    local c = Chat.active
    local Y = St()
    if not c or not Y then return end
    local sel = SelectedChat()
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local t = _G["ChatFrame" .. i .. "Tab"]
        local cf = _G["ChatFrame" .. i]
        if type(t) == "table" and t.GetObjectType then
            Y.StripBlizzard(t, { widget = true, scope = "chat" })
            local isSel = cf == sel
            local a = Y.Apply(t, "tab", c.kit, { scope = "chat", inset = { 1, 2, 1, 0 }, hidden = isSel })
            local b = Y.Apply(t, "tab.selected", c.kit, { scope = "chat", inset = { 1, 0, 1, 0 }, hidden = not isSel })
            local fs = Y.TextOf(t)
            if fs then Y.StyleText(fs, c.kit, isSel and "text" or "muted") end
            if a and b then a:SetShown(not isSel); b:SetShown(isSel) end
        end
    end
end

-- The chat frames' fonts (chat.fontsize) and fading (chat.fade).
function Chat.ApplyText()
    if not Chat.active then return end
    local size = tonumber(ChatSetting("chat.fontsize", 13)) or 13
    local fade = ChatSetting("chat.fade", true) ~= false
    for _, f in ipairs(ChatFrames()) do
        if f.GetFont and f.SetFont then
            pcall(function()
                local file, cur, flags = f:GetFont()
                if chatFont[f] == nil then chatFont[f] = { file, cur, flags } end
                if file and cur ~= size then f:SetFont(file, size, flags or "") end
            end)
        end
        if f.SetFading then
            if chatFading[f] == nil and f.GetFading then
                local ok, v = pcall(f.GetFading, f)
                chatFading[f] = ok and v or true
            end
            pcall(f.SetFading, f, fade)
        end
    end
end

-- Small kit button in the box's lower right corner: shown while the chat is scrolled up.
local function BottomButton(lf)
    local c = Chat.active
    local b = lf.sUIteChatBottom
    if not b then
        b = CreateFrame("Button", nil, lf)
        b:SetSize(18, 18)
        b:RegisterForClicks("AnyUp")
        b:SetScript("OnClick", function()
            local f = SelectedChat()
            if f and f.ScrollToBottom then pcall(f.ScrollToBottom, f) end
            b:Hide()
        end)
        local wait = 0
        b.sUIteWatch = CreateFrame("Frame", nil, lf)
        b.sUIteWatch:SetScript("OnUpdate", function(_, dt)
            wait = wait + (dt or 0)
            if wait < 0.2 then return end
            wait = 0
            local f = Chat.active and Chat.active.lf == lf and SelectedChat()
            local up = false
            if f and f.AtBottom then
                local ok, at = pcall(f.AtBottom, f)
                up = ok and at == false
            end
            if up ~= b:IsShown() then b:SetShown(up) end
        end)
        lf.sUIteChatBottom = b
    end
    b:ClearAllPoints()
    b:SetPoint("BOTTOMRIGHT", lf, "BOTTOMRIGHT", -CHAT_INSET, CHAT_INSET)
    b:SetFrameStrata(lf:GetFrameStrata())
    b:SetFrameLevel(lf:GetFrameLevel() + 14)
    local Y = St()
    if Y then
        local art = Y.Apply(b, "button", c and c.kit, { levelOffset = 0 })
        if art and not b.sUIteGlyph then
            local r, g, bb = Y.Color(c and c.kit, "accent")
            b.sUIteGlyph = Y.Glyph(b, "down", r, g, bb, 1, 0.55)
        end
    end
    b.sUIteWatch:Show()
    b:Hide()
end

-- Places the chat, its tabs and its edit box in the active chat layer.
function Chat.Apply()
    local c = Chat.active
    if not c then return end
    guard = true
    pcall(function()
        local box, tab, input = c.lf, c.tab, c.input
        local strata = box:GetFrameStrata()
        local level = box:GetFrameLevel() + 6
        local dock = GeneralDockManager
        local tabH = (dock and dock.GetHeight and dock:GetHeight()) or 20
        if not tonumber(tabH) or tabH <= 0 then tabH = 20 end
        local cf = ChatFrame1 or DEFAULT_CHAT_FRAME
        local inset = CHAT_INSET
        if tab then
            Pin(cf, "TOPLEFT", box, "TOPLEFT", inset, -inset, "BOTTOMRIGHT", box, "BOTTOMRIGHT", -inset, inset)
        else
            Pin(cf, "TOPLEFT", box, "TOPLEFT", inset, -(tabH + inset), "BOTTOMRIGHT", box, "BOTTOMRIGHT", -inset, inset)
        end
        for _, f in ipairs(ChatFrames()) do
            if f.SetFrameStrata then f:SetFrameStrata(strata) end
            if f.SetFrameLevel then f:SetFrameLevel(level) end
            if f.SetUserPlaced then pcall(f.SetUserPlaced, f, false) end
            local name = f.GetName and f:GetName()
            for _, t in ipairs(type(CHAT_FRAME_TEXTURES) == "table" and CHAT_FRAME_TEXTURES or CHAT_TEXTURES) do
                if name then Fade(_G[name .. t], true) end
            end
            for _, t in ipairs(CHAT_TEXTURES) do
                if name then Fade(_G[name .. t], true) end
            end
            if f.Background then Fade(f.Background, true) end
            -- every texture drawn on the frame itself is art
            for _, r in ipairs({ f:GetRegions() }) do
                if r.GetObjectType and r:GetObjectType() == "Texture" and not (St() and St().IsIcon(r)) then Fade(r, true) end
            end
            -- Blizzard's handles: invisible and inert
            for _, k in ipairs({ "buttonFrame", "ButtonFrame", "ScrollBar", "ScrollToBottomButton", "ResizeButton",
                "resizeButton", "Selection" }) do
                if type(f[k]) == "table" then Mute(f[k]) end
            end
            if name then
                for _, s in ipairs({ "ButtonFrame", "ResizeButton", "ButtonFrameBottomButton", "ButtonFrameUpButton",
                    "ButtonFrameDownButton", "ButtonFrameMinimizeButton" }) do
                    if type(_G[name .. s]) == "table" then Mute(_G[name .. s]) end
                end
            end
        end
        if dock then
            if tab then
                Pin(dock, "BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0, "BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
            else
                Pin(dock, "BOTTOMLEFT", cf, "TOPLEFT", 0, 2, "BOTTOMRIGHT", cf, "TOPRIGHT", 0, 2)
            end
            if dock.SetFrameStrata then dock:SetFrameStrata(strata) end
            if dock.SetFrameLevel then dock:SetFrameLevel(level + 2) end
            -- the dock's overflow button keeps working, without Blizzard art
            if type(dock.overflowButton) == "table" and St() then
                St().StripBlizzard(dock.overflowButton, { widget = true, scope = "chat" })
            end
        end
        for i = 1, (NUM_CHAT_WINDOWS or 10) do
            local t = _G["ChatFrame" .. i .. "Tab"]
            if t and t.SetFrameStrata then t:SetFrameStrata(strata) end
        end
        for _, eb in ipairs(EditBoxes()) do
            if input then
                Pin(eb, "TOPLEFT", input, "TOPLEFT", 0, 0, "BOTTOMRIGHT", input, "BOTTOMRIGHT", 0, 0)
            else
                Pin(eb, "TOPLEFT", box, "BOTTOMLEFT", 0, -2, "TOPRIGHT", box, "BOTTOMRIGHT", 0, -2)
            end
            local n = eb.GetName and eb:GetName()
            if n then
                for _, t in ipairs({ "Left", "Mid", "Right", "FocusLeft", "FocusMid", "FocusRight" }) do Fade(_G[n .. t], true) end
            end
            for _, k in ipairs({ "Left", "Mid", "Middle", "Right", "focusLeft", "focusMid", "focusRight", "FocusLeft",
                "FocusMid", "FocusRight" }) do
                if type(eb[k]) == "table" then Fade(eb[k], true) end
            end
            for _, r in ipairs({ eb:GetRegions() }) do
                if r.GetObjectType and r:GetObjectType() == "Texture" and not (St() and St().IsIcon(r)) then Fade(r, true) end
            end
            if eb.SetFrameStrata then eb:SetFrameStrata(strata) end
            if eb.SetFrameLevel then eb:SetFrameLevel(level + 4) end
            -- kit editbox in the chatinput box (the design's own input picture stays when the kit has none)
            local Y = St()
            if Y and (not input or (c.kit and c.kit.parts and c.kit.parts.editbox)) then
                Y.Apply(eb, "editbox", c.kit, { scope = "chat" })
            end
        end
        Chat.SkinTabs()
        Chat.ApplyText()
        BottomButton(box)
    end)
    guard = false
end

-- Blizzard re-lays the chat out after many FCF_* calls and Edit Mode: put it back (once per frame).
local soon = false
function Chat.Soon()
    if not Chat.active or soon then return end
    soon = true
    S.After(0, function()
        soon = false
        if Chat.active then Chat.Apply() end
    end)
end

local fcfHooked = false
local function HookChatFunctions()
    if fcfHooked or not hooksecurefunc then return end
    fcfHooked = true
    for _, fn in ipairs({ "FCF_DockUpdate", "FCF_RestorePositionAndDimensions", "FCF_OpenNewWindow",
        "FCF_OpenTemporaryWindow", "FCF_Close", "FCF_DockFrame", "FCF_UnDockFrame", "FCF_SelectDockFrame",
        "FCF_Tab_OnClick", "FCF_StopDragging", "FCF_SetChatWindowFontSize", "FCF_UpdateButtonSide",
        "FCFDock_SelectWindow", "FCFDock_UpdateTabs", "FCF_SetLocked", "FCF_ToggleLock", "FCF_ResetChatWindows" }) do
        if type(_G[fn]) == "function" then pcall(hooksecurefunc, fn, function() Chat.Soon() end) end
    end
    -- dragging a docked tab would move the chat out of the design: stop at once
    if type(FCF_StartDragging) == "function" then
        pcall(hooksecurefunc, "FCF_StartDragging", function(f)
            local c = Chat.active
            if not c or type(f) ~= "table" then return end
            if c.saved[f] then
                pcall(f.StopMovingOrSizing, f)
                Chat.Soon()
            end
        end)
    end
    if type(EditModeManagerFrame) == "table" and EditModeManagerFrame.HookScript then
        EditModeManagerFrame:HookScript("OnHide", function() Chat.Soon() end)
        EditModeManagerFrame:HookScript("OnShow", function() Chat.Soon() end)
    end
end

local chatEvents = CreateFrame("Frame")
for _, e in ipairs({ "EDIT_MODE_LAYOUTS_UPDATED", "UPDATE_CHAT_WINDOWS", "UPDATE_FLOATING_CHAT_WINDOWS",
    "PLAYER_ENTERING_WORLD" }) do
    pcall(chatEvents.RegisterEvent, chatEvents, e)
end
chatEvents:SetScript("OnEvent", function() Chat.Soon() end)

function Chat.Place(lf)
    if lf.sUIteDisabled then return end
    local cf = ChatFrame1 or DEFAULT_CHAT_FRAME
    if not cf then return end
    local kit
    if St() then
        local f = lf:GetParent()
        kit = (f and f.sUIteLayout and St().Get(f.sUIteLayout)) or St().Active()
        St().Resume("chat")
    end
    if Chat.active and Chat.active.lf == lf then Chat.active.kit = kit; Chat.Apply() return end
    if Chat.active then Chat.Restore(Chat.active.lf) end
    if St() then St().Resume("chat") end
    local frames = { cf, GeneralDockManager }
    for _, f in ipairs(ChatFrames()) do frames[#frames + 1] = f end
    for _, eb in ipairs(EditBoxes()) do frames[#frames + 1] = eb end
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local t = _G["ChatFrame" .. i .. "Tab"]
        if t then frames[#frames + 1] = t end
    end
    local saved = {}
    for _, f in ipairs(frames) do
        if f and not saved[f] then saved[f] = true; SaveHome(f) end
    end
    Chat.active = { lf = lf, tab = lf.sUIteChatTab, input = lf.sUIteChatInput, saved = saved, kit = kit }
    for f in pairs(saved) do HookPoints(f) end
    HookChatFunctions()
    Chat.Apply()
end

function Chat.Restore(lf)
    local c = Chat.active
    if not c or (lf and c.lf ~= lf) then return end
    Chat.active = nil
    guard = true
    for f in pairs(c.saved) do RestoreHome(f, true) end
    for obj in pairs(chatAlpha) do Fade(obj, false) end
    for obj, en in pairs(chatMouse) do
        chatMouse[obj] = nil
        if en then pcall(obj.EnableMouse, obj, true) end
    end
    for f, ft in pairs(chatFont) do
        chatFont[f] = nil
        if ft[1] then pcall(f.SetFont, f, ft[1], ft[2], ft[3] or "") end
    end
    for f, v in pairs(chatFading) do
        chatFading[f] = nil
        pcall(f.SetFading, f, v)
    end
    if St() then St().Release("chat") end
    if c.lf.sUIteChatBottom then
        c.lf.sUIteChatBottom:Hide()
        c.lf.sUIteChatBottom.sUIteWatch:Hide()
    end
    guard = false
    if FCF_DockUpdate then pcall(FCF_DockUpdate) end
end

function W.BuildChat(lf, layout, l, preview)
    Vector(lf, layout, l)
    if preview then return end
    lf.sUIteChat = true
    lf.sUIteActivate = function(on)
        if on then
            -- the tab strip and input box of the same parent (found when the parent is complete)
            local f = lf:GetParent()
            lf.sUIteChatTab, lf.sUIteChatInput = nil, nil
            for _, other in ipairs(f and f.sUIteLayerFrames or {}) do
                local d = other.sUIteLayerDef
                if other ~= lf and d then
                    local k = tostring(d.kind or ""):lower()
                    if k == "chatinput" and not other.sUIteDisabled then lf.sUIteChatInput = other
                    elseif k ~= "chat" and tostring(d.name or d.id or ""):lower():find("tab", 1, true) then
                        lf.sUIteChatTab = lf.sUIteChatTab or other
                    end
                end
            end
            if not lf.sUIteChatInput and f and f.sUIteLayout then
                for _, pf in ipairs(f.sUIteLayout.frames or {}) do
                    for _, other in ipairs(pf.sUIteLayerFrames or {}) do
                        if other.sUIteLayerDef and tostring(other.sUIteLayerDef.kind or ""):lower() == "chatinput"
                            and not other.sUIteDisabled and pf.sUIteOn then
                            lf.sUIteChatInput = lf.sUIteChatInput or other
                        end
                    end
                end
            end
            Chat.Place(lf)
        else
            Chat.Restore(lf)
        end
    end
end

function W.BuildChatInput(lf, layout, l)
    Vector(lf, layout, l)
    lf.sUIteChatInputBox = true
end

---------------------------------------------------------------------------
-- micromenu / bags: real Blizzard buttons moved into the box.
---------------------------------------------------------------------------
local MICRO_NAMES = { "CharacterMicroButton", "ProfessionMicroButton", "PlayerSpellsMicroButton", "SpellbookMicroButton",
    "TalentMicroButton", "AchievementMicroButton", "QuestLogMicroButton", "HousingMicroButton", "GuildMicroButton",
    "SocialsMicroButton", "LFDMicroButton", "LFGMicroButton", "PVPMicroButton", "CollectionsMicroButton", "EJMicroButton",
    "WorldMapMicroButton", "StoreMicroButton", "MainMenuMicroButton", "HelpMicroButton" }
local BAG_NAMES = { "CharacterReagentBag0Slot", "CharacterBag3Slot", "CharacterBag2Slot", "CharacterBag1Slot",
    "CharacterBag0Slot", "MainMenuBarBackpackButton" }

local movers = {}   -- "micromenu" / "bags" -> { lf = owner, buttons = {...} }

local function MoverButtons(what)
    local list = {}
    local names = BAG_NAMES
    if what == "micromenu" then
        names = MICRO_NAMES
        if type(MICRO_BUTTONS) == "table" and #MICRO_BUTTONS > 0 then names = MICRO_BUTTONS end
    end
    for _, n in ipairs(names) do
        local b = type(n) == "string" and _G[n] or nil
        if type(b) == "table" and b.SetPoint then list[#list + 1] = b end
    end
    return list
end

local moving = false
local function LayoutMover(what)
    local m = movers[what]
    if not m or moving then return end
    moving = true
    pcall(function()
        local lf = m.lf
        local shown = {}
        for _, b in ipairs(m.buttons) do
            if b:IsShown() then shown[#shown + 1] = b end
        end
        local n = #shown
        if n == 0 then return end
        local w, h = lf:GetWidth(), lf:GetHeight()
        local vertical = h > w
        local cw, ch = vertical and w or (w / n), vertical and (h / n) or h
        for i, b in ipairs(shown) do
            local bw, bh = b:GetWidth(), b:GetHeight()
            if not bw or bw <= 0 then bw = cw end
            if not bh or bh <= 0 then bh = ch end
            local s = math.min(cw / bw, ch / bh)
            if s <= 0 then s = 1 end
            local cx = vertical and (w / 2) or ((i - 0.5) * cw)
            local cy = vertical and ((i - 0.5) * ch) or (h / 2)
            if b:GetParent() ~= lf then b:SetParent(lf) end
            b:SetScale(s)
            b:ClearAllPoints()
            b:SetPoint("CENTER", lf, "TOPLEFT", cx / s, -cy / s)
            if b.SetFrameLevel then b:SetFrameLevel(lf:GetFrameLevel() + 3) end
        end
    end)
    moving = false
end
W.LayoutMover = LayoutMover

local function HookMover(what, b)
    if b.sUIteMoverHooked or not hooksecurefunc then return end
    b.sUIteMoverHooked = true
    local function again()
        local m = movers[what]
        if m and not moving then LayoutMover(what) end
    end
    hooksecurefunc(b, "SetPoint", again)
    hooksecurefunc(b, "SetParent", again)
    hooksecurefunc(b, "Show", again)
    hooksecurefunc(b, "Hide", again)
    if b.HookScript then
        b:HookScript("OnShow", again)
        b:HookScript("OnHide", again)
    end
end

local globalHooks = false
local function HookBlizzardLayouts()
    if globalHooks or not hooksecurefunc then return end
    globalHooks = true
    local function again() for what in pairs(movers) do LayoutMover(what) end end
    for _, fn in ipairs({ "UpdateMicroButtons", "UpdateMicroButtonsParent", "MoveMicroButtons" }) do
        if type(_G[fn]) == "function" then hooksecurefunc(fn, again) end
    end
    for _, n in ipairs({ "MicroMenu", "MicroMenuContainer", "BagsBar" }) do
        local fr = _G[n]
        if type(fr) == "table" and type(fr.Layout) == "function" then hooksecurefunc(fr, "Layout", again) end
    end
end

function W.PlaceMover(what, lf)
    if lf.sUIteDisabled then return end
    local m = movers[what]
    if m and m.lf == lf then LayoutMover(what) return end
    if m then W.RestoreMover(what, m.lf) end
    local buttons = MoverButtons(what)
    for _, b in ipairs(buttons) do SaveHome(b); HookMover(what, b) end
    movers[what] = { lf = lf, buttons = buttons }
    if what == "bags" and BagBarExpandToggle and BagBarExpandToggle.Hide then
        SaveHome(BagBarExpandToggle)
        pcall(BagBarExpandToggle.Hide, BagBarExpandToggle)
    end
    HookBlizzardLayouts()
    LayoutMover(what)
end

function W.RestoreMover(what, lf)
    local m = movers[what]
    if not m or (lf and m.lf ~= lf) then return end
    movers[what] = nil
    moving = true
    for _, b in ipairs(m.buttons) do RestoreHome(b) end
    moving = false
    if what == "bags" and BagBarExpandToggle and BagBarExpandToggle.Show then pcall(BagBarExpandToggle.Show, BagBarExpandToggle) end
    pcall(function()
        if what == "micromenu" then
            if MicroMenu and MicroMenu.Layout then MicroMenu:Layout() end
            if UpdateMicroButtons then UpdateMicroButtons() end
        elseif BagsBar and BagsBar.Layout then
            BagsBar:Layout()
        end
    end)
end

function W.BuildMover(lf, layout, l, preview, what)
    if what == "micromenu" and W.BuildMicroMenu then return W.BuildMicroMenu(lf, layout, l, preview) end
    Vector(lf, layout, l)
    if preview then return end
    lf.sUIteActivate = function(on)
        if on then W.PlaceMover(what, lf) else W.RestoreMover(what, lf) end
    end
end

---------------------------------------------------------------------------
-- button: a clickable picture. Game windows open through a secure "/click
-- <MicroButton>" when the client has that micro button (no taint), else through
-- the game's Toggle function. settings / close / open:<id> are plain Lua.
---------------------------------------------------------------------------
local function Call(...)
    for i = 1, select("#", ...) do
        local fn = select(i, ...)
        if type(fn) == "function" then
            if pcall(fn) then return true end
        end
    end
    return false
end

local ACTIONS = {
    character = { micro = { "CharacterMicroButton" }, fn = function() Call(function() ToggleCharacter("PaperDollFrame") end) end },
    spellbook = { micro = { "SpellbookMicroButton", "PlayerSpellsMicroButton" }, fn = function()
        Call(PlayerSpellsUtil and PlayerSpellsUtil.ToggleSpellBookFrame, function() ToggleSpellBook(BOOKTYPE_SPELL or "spell") end)
    end },
    talents = { micro = { "TalentMicroButton", "PlayerSpellsMicroButton" }, fn = function()
        Call(PlayerSpellsUtil and PlayerSpellsUtil.ToggleClassTalentOrSpecFrame, ToggleTalentFrame)
    end },
    questlog = { micro = { "QuestLogMicroButton" }, fn = function() Call(ToggleQuestLog) end },
    worldmap = { micro = { "WorldMapMicroButton" }, fn = function() Call(ToggleWorldMap) end },
    social = { micro = { "SocialsMicroButton", "FriendsMicroButton" }, fn = function() Call(ToggleFriendsFrame) end },
    guild = { micro = { "GuildMicroButton" }, fn = function() Call(ToggleGuildFrame) end },
    lfg = { micro = { "LFDMicroButton", "LFGMicroButton" }, fn = function() Call(PVEFrame_ToggleFrame, ToggleLFDParentFrame, ToggleLFGParentFrame) end },
    pvp = { micro = { "PVPMicroButton" }, fn = function() Call(TogglePVPUI, TogglePVPFrame) end },
    collections = { micro = { "CollectionsMicroButton" }, fn = function() Call(ToggleCollectionsJournal) end },
    achievements = { micro = { "AchievementMicroButton" }, fn = function() Call(ToggleAchievementFrame) end },
    calendar = { micro = { "GameTimeFrame" }, fn = function() Call(ToggleCalendar, Calendar_Toggle) end },
    bags = { fn = function() Call(ToggleAllBags) end },
    macros = { fn = function() Call(ShowMacroFrame) end },
    keybinds = { fn = function()
        Call(function()
            if Settings and Settings.OpenToCategory and Settings.KEYBINDINGS_CATEGORY_ID then
                Settings.OpenToCategory(Settings.KEYBINDINGS_CATEGORY_ID)
            else
                error("no settings")
            end
        end, function()
            if KeyBindingFrame_LoadUI then KeyBindingFrame_LoadUI() end
            ShowUIPanel(KeyBindingFrame)
        end)
    end },
    help = { micro = { "HelpMicroButton" }, fn = function() Call(ToggleHelpFrame) end },
    professions = { micro = { "ProfessionMicroButton" }, fn = function() Call(ToggleProfessionsBook) end },
    shop = { micro = { "StoreMicroButton" }, fn = function() Call(ToggleStoreUI) end },
    menu = { micro = { "MainMenuMicroButton" }, fn = function() Call(ToggleGameMenu) end },
}
W.ACTIONS = ACTIONS

-- The micro button a game-window action clicks, or nil.
function W.MicroFor(action)
    local a = ACTIONS[action]
    for _, n in ipairs(a and a.micro or {}) do
        local b = _G[n]
        if type(b) == "table" and b.Click then return n end
    end
    return nil
end

-- Runs a plain-Lua action for the button in parent frame f.
function W.RunAction(action, f)
    action = tostring(action or "")
    local low = action:lower()
    if f and f.sUIteOwner then f = f.sUIteOwner end   -- (a button inside a scroll area, Controls.lua)
    if low == "settings" then
        if S.Settings and S.Settings.Toggle then pcall(S.Settings.Toggle) end
    elseif low == "close" then
        if not f then return end
        if f.sUIteSettings then
            f:Hide()
        elseif f.sUIteSkin and f.sUIteSkinTarget then
            local t = f.sUIteSkinTarget
            if not pcall(HideUIPanel, t) then pcall(t.Hide, t) end
        elseif f.sUIteDef and f.sUIteDef.offscreen then
            S.SetOpened(f.sUIteKey, false)
        elseif not (InCombatLockdown() and f.IsProtected and f:IsProtected()) then
            f:Hide()
        end
    elseif low:sub(1, 5) == "open:" then
        local id = action:sub(6)
        local layout = f and f.sUIteLayout
        if not layout then return end
        local key = layout.key .. "/" .. id
        S.SetOpened(key, not S.IsOpened(key))
    else
        -- reset / ok / cancel / profile:<name> (designed settings windows, Controls.lua)
        if S.Controls and S.Controls.RunAction and S.Controls.RunAction(action, f) then return end
        local a = ACTIONS[low]
        if a and a.fn then a.fn() end
    end
end

function W.BuildButton(lf, layout, l, preview)
    local art = Vector(lf, layout, l)
    if preview then return end
    local action = tostring(l.action or "")
    local low = action:lower()
    local micro = ACTIONS[low] and W.MicroFor(low) or nil
    local b
    if micro then
        local ok, made = pcall(CreateFrame, "Button", nil, lf, "SecureActionButtonTemplate")
        if ok and made then
            b = made
            b:SetAttribute("type", "macro")
            b:SetAttribute("macrotext", "/click " .. micro)
        end
    end
    if not b then
        b = CreateFrame("Button", nil, lf)
        b:SetScript("OnClick", function() W.RunAction(action, lf:GetParent()) end)
    end
    b:SetAllPoints(lf)
    b:SetFrameLevel(lf:GetFrameLevel() + 4)
    if micro and b.SetAttribute and S.ActionBars and S.ActionBars.SetupClicks then
        S.ActionBars.SetupClicks(b, "mouse")   -- secure: once, on release (see ActionBars.SetupClicks)
    elseif b.RegisterForClicks then
        b:RegisterForClicks("AnyUp")
    end
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(lf)
    hl:SetColorTexture(1, 1, 1, 0.14)
    if hl.SetBlendMode then pcall(hl.SetBlendMode, hl, "ADD") end
    local dark = b:CreateTexture(nil, "OVERLAY")
    dark:SetAllPoints(lf)
    dark:SetColorTexture(0, 0, 0, 0.3)
    dark:Hide()
    b:HookScript("OnMouseDown", function() dark:Show() end)
    b:HookScript("OnMouseUp", function() dark:Hide() end)
    b:HookScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tostring(l.name or l.id or action))
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() dark:Hide(); if GameTooltip then GameTooltip:Hide() end end)
    lf.sUIteButton, lf.sUIteButtonAction, lf.sUIteButtonMicro = b, action, micro
    return art
end

---------------------------------------------------------------------------
-- micromenu (sUIte 0.5.0): sUIte's own buttons (kit `slot` + `slot.border`, the game's icons),
-- packed side by side (rows when the box is taller than wide). Achievements (Forever's Legacy
-- window), Housing and the Adventure Guide are never shown; Shop only with micromenu.shop.
-- A window whose micro button exists opens through a secure "/click <MicroButton>" (no taint,
-- works in combat); otherwise through the game's Toggle function. Blizzard's micro bar and its
-- buttons stay hidden (they keep working for /click).
---------------------------------------------------------------------------
local MICRO = {
    { key = "character", label = "Character", portrait = true, micro = { "CharacterMicroButton" },
        avail = function() return ToggleCharacter end },
    { key = "spellbook", label = "Spellbook", icon = "Interface\\Icons\\INV_Misc_Book_09",
        micro = { "SpellbookMicroButton", "PlayerSpellsMicroButton" },
        avail = function() return (PlayerSpellsUtil and PlayerSpellsUtil.ToggleSpellBookFrame) or ToggleSpellBook end },
    { key = "talents", label = "Talents", icon = "Interface\\Icons\\Ability_Marksmanship", micro = { "TalentMicroButton" },
        avail = function() return (PlayerSpellsUtil and PlayerSpellsUtil.ToggleClassTalentOrSpecFrame) or ToggleTalentFrame end },
    { key = "professions", label = "Professions", icon = "Interface\\Icons\\Trade_BlackSmithing",
        micro = { "ProfessionMicroButton" }, avail = function() return ToggleProfessionsBook end },
    { key = "questlog", label = "Quest Log", icon = "Interface\\Icons\\INV_Misc_Book_08", micro = { "QuestLogMicroButton" },
        avail = function() return ToggleQuestLog end },
    { key = "social", label = "Social", icon = "Interface\\Icons\\INV_Misc_GroupNeedMore",
        micro = { "SocialsMicroButton", "FriendsMicroButton" }, avail = function() return ToggleFriendsFrame end },
    { key = "guild", label = "Guild", icon = "Interface\\Icons\\INV_Shirt_GuildTabard_01", micro = { "GuildMicroButton" },
        avail = function() return ToggleGuildFrame end },
    { key = "lfg", label = "Group Finder", icon = "Interface\\Icons\\INV_Misc_GroupLooking",
        micro = { "LFDMicroButton", "LFGMicroButton" },
        avail = function() return PVEFrame_ToggleFrame or ToggleLFDParentFrame or ToggleLFGParentFrame end },
    { key = "pvp", label = "Player vs. Player", faction = true, micro = { "PVPMicroButton" },
        avail = function() return TogglePVPUI or TogglePVPFrame end },
    { key = "collections", label = "Collections", icon = "Interface\\Icons\\Ability_Mount_RidingHorse",
        micro = { "CollectionsMicroButton" }, avail = function() return ToggleCollectionsJournal end },
    { key = "menu", label = "Game Menu", icon = "Interface\\Icons\\INV_Misc_Gear_01", micro = { "MainMenuMicroButton" },
        avail = function() return ToggleGameMenu end },
    { key = "help", label = "Help", icon = "Interface\\Icons\\INV_Misc_QuestionMark", micro = { "HelpMicroButton" },
        avail = function() return ToggleHelpFrame end },
    { key = "shop", label = "Shop", icon = "Interface\\Icons\\INV_Misc_Coin_01", micro = { "StoreMicroButton" },
        setting = "micromenu.shop", avail = function() return ToggleStoreUI end },
}
W.MICRO = MICRO
-- Blizzard micro buttons (hidden while sUIte's micro menu is in use)
local MICRO_HIDE = { "MicroMenuContainer", "MicroMenu", "CharacterMicroButton", "ProfessionMicroButton",
    "PlayerSpellsMicroButton", "SpellbookMicroButton", "TalentMicroButton", "AchievementMicroButton", "QuestLogMicroButton",
    "HousingMicroButton", "GuildMicroButton", "SocialsMicroButton", "LFDMicroButton", "LFGMicroButton", "PVPMicroButton",
    "CollectionsMicroButton", "EJMicroButton", "WorldMapMicroButton", "StoreMicroButton", "MainMenuMicroButton",
    "HelpMicroButton" }

W.microStates = {}

local function MicroButtonOf(e)
    for _, n in ipairs(e.micro or {}) do
        local b = _G[n]
        if type(b) == "table" and b.Click then return n, b end
    end
    return nil
end

local function MicroIcon(e)
    if e.faction then
        local f = UnitFactionGroup and UnitFactionGroup("player")
        return f == "Horde" and "Interface\\Icons\\INV_BannerPVP_01" or "Interface\\Icons\\INV_BannerPVP_02"
    end
    return e.icon
end

local function MicroShown(e)
    if e.setting then
        return S.Render and S.Render.Setting and S.Render.Setting(e.setting, false) == true or false
    end
    return true
end

-- Places the visible buttons side by side, no gaps for hidden ones (not in combat: secure buttons).
function W.LayoutMicroMenu(st)
    if InCombatLockdown() then st.pending = true return end
    st.pending = false
    local lf = st.lf
    local list = {}
    for _, it in ipairs(st.items) do
        if MicroShown(it.e) and st.on then list[#list + 1] = it else it.b:Hide() end
    end
    local n = #list
    if n == 0 then return end
    local w, h = lf:GetWidth() or 0, lf:GetHeight() or 0
    local vertical = h > w
    local long, short = vertical and h or w, vertical and w or h
    local gap = math.max(1, math.floor(short * 0.06 + 0.5))
    local size = math.min(short, (long - gap * (n - 1)) / n)
    size = math.max(4, math.floor(size))
    local total = n * size + (n - 1) * gap
    local start = (long - total) / 2
    for i, it in ipairs(list) do
        local b = it.b
        b:ClearAllPoints()
        b:SetSize(size, size)
        local along = start + (i - 1) * (size + gap)
        if vertical then
            b:SetPoint("TOPLEFT", lf, "TOPLEFT", (w - size) / 2, -along)
        else
            b:SetPoint("TOPLEFT", lf, "TOPLEFT", along, -(h - size) / 2)
        end
        local inset = math.max(1, math.floor(size * 0.12 + 0.5))
        it.icon:ClearAllPoints()
        it.icon:SetPoint("TOPLEFT", b, "TOPLEFT", inset, -inset)
        it.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -inset, inset)
        b:Show()
    end
end

-- Icons, portrait, kit art and the dimmed look of a disabled Blizzard micro button.
function W.RefreshMicroMenu(st)
    local Y = S.Style
    local kit = Y and (Y.Get(st.layout) or Y.Active()) or nil
    for _, it in ipairs(st.items) do
        if it.e.portrait and SetPortraitTexture then
            if not pcall(SetPortraitTexture, it.icon, "player") then it.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end
        else
            it.icon:SetTexture(MicroIcon(it.e))
        end
        if Y then
            Y.Apply(it.b, "slot", kit, { levelOffset = -1 })
            if kit and kit.parts and kit.parts["slot.border"] then
                Y.Apply(it.over, "slot.border", kit, { levelOffset = 0 })
            end
        end
        local _, mb = MicroButtonOf(it.e)
        local en = true
        if mb and mb.IsEnabled then
            local ok, v = pcall(mb.IsEnabled, mb)
            en = not ok or v ~= false
        end
        if it.icon.SetDesaturated then pcall(it.icon.SetDesaturated, it.icon, not en) end
        it.icon:SetAlpha(en and 1 or 0.5)
    end
end

function W.BuildMicroMenu(lf, layout, l, preview)
    Vector(lf, layout, l)
    local st = { lf = lf, layout = layout, items = {}, on = preview == true }
    for _, e in ipairs(MICRO) do
        local micro = MicroButtonOf(e)
        if micro or e.avail() then
            local b
            if micro and not preview then
                local ok, made = pcall(CreateFrame, "Button", nil, lf, "SecureActionButtonTemplate")
                if ok and made then
                    b = made
                    b:SetAttribute("type", "macro")
                    b:SetAttribute("macrotext", "/click " .. micro)
                    if not (S.ActionBars and S.ActionBars.SetupClicks and S.ActionBars.SetupClicks(b, "mouse")) then
                        b:RegisterForClicks("AnyUp")
                    end
                end
            end
            if not b then
                b = CreateFrame("Button", nil, lf)
                b:RegisterForClicks("AnyUp")
                local act = ACTIONS[e.key]
                b:SetScript("OnClick", function()
                    if preview then return end
                    if act and act.fn then act.fn() end
                end)
            end
            b:SetFrameLevel(lf:GetFrameLevel() + 4)
            b:SetSize(16, 16)
            local icon = b:CreateTexture(nil, "ARTWORK")
            if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
            local over = CreateFrame("Frame", nil, b)
            over:SetAllPoints(b)
            over:SetFrameLevel(b:GetFrameLevel() + 2)
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(b)
            hl:SetColorTexture(1, 1, 1, 0.15)
            local dark = b:CreateTexture(nil, "OVERLAY")
            dark:SetAllPoints(b)
            dark:SetColorTexture(0, 0, 0, 0.3)
            dark:Hide()
            b:HookScript("OnMouseDown", function() dark:Show() end)
            b:HookScript("OnMouseUp", function() dark:Hide() end)
            b:HookScript("OnEnter", function(self)
                if not GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(e.label)
                GameTooltip:Show()
            end)
            b:HookScript("OnLeave", function() dark:Hide(); if GameTooltip then GameTooltip:Hide() end end)
            b:Hide()
            st.items[#st.items + 1] = { e = e, b = b, icon = icon, over = over, micro = micro }
        end
    end
    lf.sUIteMicro = st
    W.microStates[#W.microStates + 1] = st
    W.RefreshMicroMenu(st)
    if preview then W.LayoutMicroMenu(st) return end
    lf.sUIteActivate = function(on)
        st.on = on and true or false
        if on then
            W.RefreshMicroMenu(st)
            if S.Render and S.Render.HideBlizzard then pcall(S.Render.HideBlizzard, MICRO_HIDE) end
        end
        W.LayoutMicroMenu(st)
    end
end

local microEvents = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "UNIT_PORTRAIT_UPDATE", "PLAYER_LEVEL_UP" }) do
    pcall(microEvents.RegisterEvent, microEvents, e)
end
microEvents:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_PORTRAIT_UPDATE" and unit ~= "player" then return end
    for _, st in ipairs(W.microStates) do
        if st.on then
            pcall(W.RefreshMicroMenu, st)
            if event == "PLAYER_REGEN_ENABLED" and st.pending then pcall(W.LayoutMicroMenu, st) end
        end
    end
end)
if hooksecurefunc and type(UpdateMicroButtons) == "function" then
    hooksecurefunc("UpdateMicroButtons", function()
        for _, st in ipairs(W.microStates) do if st.on then pcall(W.RefreshMicroMenu, st) end end
    end)
end

---------------------------------------------------------------------------
-- Settings this file owns (buffs, quest tracker)
---------------------------------------------------------------------------
if S.Render and S.Render.DefineSetting then
    local Rr = S.Render
    Rr.DefineSetting("buffs.style", { kind = "choice", default = "bars", label = "Style", section = "buffs",
        choices = { { value = "bars", label = "Bars" }, { value = "icons", label = "Icons" } } })
    Rr.DefineSetting("buffs.sort", { kind = "choice", default = "time", label = "Sort by", section = "buffs", combat = true,
        choices = { { value = "time", label = "Time left" }, { value = "name", label = "Name" },
            { value = "added", label = "Order added" } } })
    Rr.DefineSetting("quest.bars", { kind = "bool", default = true, label = "Progress bars", section = "quest", combat = true })
    Rr.DefineSetting("quest.zones", { kind = "bool", default = true, label = "Zone headings", section = "quest", combat = true })
    Rr.OnSetting("buffs.style", function()
        for _, st in ipairs(W.auraStates) do pcall(W.ShowAuraStyle, st) end
    end)
    Rr.OnSetting("buffs.sort", function()
        for _, st in ipairs(W.auraStates) do
            if st.barsWidget then S.Bindings.Update(st.barsWidget) end
        end
    end)
    local function Quests()
        for _, q in ipairs(W.questLists or {}) do pcall(q.rebuild) end
    end
    Rr.OnSetting("quest.bars", Quests)
    Rr.OnSetting("quest.zones", Quests)
    -- chat and micro menu (SKIN)
    Rr.DefineSetting("chat.fade", { kind = "bool", default = true, label = "Fade old messages", section = "chat", combat = true })
    Rr.DefineSetting("chat.fontsize", { kind = "number", default = 13, min = 10, max = 18, step = 1, label = "Font size",
        section = "chat", combat = true })
    Rr.DefineSetting("micromenu.shop", { kind = "bool", default = false, label = "Show the Shop button", section = "micromenu" })
    Rr.OnSetting("chat.fade", function() if Chat.active then pcall(Chat.ApplyText) end end)
    Rr.OnSetting("chat.fontsize", function() if Chat.active then pcall(Chat.ApplyText) end end)
    Rr.OnSetting("micromenu.shop", function()
        for _, st in ipairs(W.microStates) do pcall(W.LayoutMicroMenu, st) end
    end)
end
