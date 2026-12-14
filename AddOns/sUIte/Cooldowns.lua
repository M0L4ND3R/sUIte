-- sUIte: the cooldown tracker (layer kind = "cooldowns") and hiding Blizzard's Cooldown Manager.
--
-- While a design is in use, Blizzard's Cooldown Manager (EssentialCooldownViewer,
-- UtilityCooldownViewer, BuffIconCooldownViewer, BuffBarCooldownViewer and any other
-- *CooldownViewer frame) is hidden cosmetically: alpha 0 (kept at 0 when Blizzard changes it,
-- also in combat) and, out of combat, no mouse on the frames and their icons. When the client has
-- the CVar cooldownViewerEnabled it is set to 0 out of combat and given its old value back when no
-- design is in use any more (sUIteDB.cdViewerCVar remembers it).
--
-- sUIte's own tracker (setting cooldowns.enabled, OFF by default): icons of the player's spells
-- with a cooldown longer than 1.5 s (so not the global cooldown), soonest ready first, each in a
-- kit `slot` with a cooldown swipe and the time left. It fills every "cooldowns" layer of the
-- designs in use (a row along the longer side of the layer, square icons as thick as the
-- layer); a design without one gets a built-in floating bar (sUIteCooldownBar, kit slots,
-- movable with /suite unlock, position in sUIteDB.cooldownBar).
-- Spells tracked: spells on the action bars (macros through GetMacroSpell) and every spell the
-- player casts. Secret cooldown values (combat on some clients): a spell already shown keeps its
-- known times, a new one waits until the values can be read.

local S = sUIte
local Cd = {}
S.Cooldowns = Cd

local FONT = "Fonts\\ARIALN.TTF"
local MIN_DURATION = 1.5
local VIEWERS = { "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer" }
local CVAR = "cooldownViewerEnabled"

local function IsSecret(v) return S.Bindings ~= nil and S.Bindings.IsSecret(v) end
local function Setting(key, default)
    if S.Render and S.Render.Setting then return S.Render.Setting(key, default) end
    return default
end
local function Enabled() return Setting("cooldowns.enabled", false) == true end

Cd.layers = {}       -- every cooldowns layer built: { lf, layout, host, slots, size, gap, vertical, max, bg }
Cd.entries = {}      -- shown now: { id, icon, start, duration }, soonest ready first
Cd.spells = {}       -- spell id -> true (tracked)

---------------------------------------------------------------------------
-- Is a design in use?
---------------------------------------------------------------------------
function Cd.DesignInUse()
    if not S.built or type(S.layouts) ~= "table" or not S.IsActive then return false end
    for _, l in ipairs(S.layouts) do
        local ok, on = pcall(S.IsActive, l)
        if ok and on then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Blizzard's Cooldown Manager
---------------------------------------------------------------------------
local viewerNames, scanned = {}, false
local viewerState = {}   -- frame -> { alpha }
local settingAlpha = false
Cd.hiding = false

-- The viewer frames that exist now (other *CooldownViewer globals are found once per load).
local function Viewers()
    if not scanned then
        scanned = true
        local seen = {}
        for _, n in ipairs(VIEWERS) do viewerNames[#viewerNames + 1] = n; seen[n] = true end
        pcall(function()
            for k, v in pairs(_G) do
                if type(k) == "string" and not seen[k] and k:find("CooldownViewer$") and type(v) == "table"
                    and type(v.SetAlpha) == "function" and type(v.GetObjectType) == "function" then
                    seen[k] = true
                    viewerNames[#viewerNames + 1] = k
                end
            end
        end)
    end
    local out = {}
    for _, n in ipairs(viewerNames) do
        local f = _G[n]
        if type(f) == "table" and type(f.SetAlpha) == "function" then out[#out + 1] = f end
    end
    return out
end
-- (the Cooldown Manager is a load-on-demand Blizzard addon: look again when it loads)
function Cd.Rescan() scanned = false; viewerNames = {} end

local function CVarGet(name)
    if C_CVar and C_CVar.GetCVar then
        local ok, v = pcall(C_CVar.GetCVar, name)
        if ok then return v end
    elseif GetCVar then
        local ok, v = pcall(GetCVar, name)
        if ok then return v end
    end
    return nil
end
local function CVarSet(name, v)
    if C_CVar and C_CVar.SetCVar then return pcall(C_CVar.SetCVar, name, v) end
    if SetCVar then return pcall(SetCVar, name, v) end
    return false
end

local function MouseOff(f)
    if not f.EnableMouse then return end
    if f.IsMouseEnabled then
        local ok, on = pcall(f.IsMouseEnabled, f)
        if ok and on == false then return end
    end
    pcall(f.EnableMouse, f, false)
end

local function NoMouse(f)
    if InCombatLockdown() then return end
    MouseOff(f)
    if f.GetChildren then
        local ok, kids = pcall(function() return { f:GetChildren() } end)
        if ok then
            for _, c in ipairs(kids) do MouseOff(c) end
        end
    end
end

local function HideViewer(f)
    local st = viewerState[f]
    if not st then
        st = { alpha = f.GetAlpha and f:GetAlpha() or 1, mouse = f.IsMouseEnabled and f:IsMouseEnabled() }
        viewerState[f] = st
        -- Blizzard fades / shows it on its own (Edit Mode, its fade options): back to 0
        pcall(hooksecurefunc, f, "SetAlpha", function(self, a)
            if Cd.hiding and not settingAlpha and a ~= 0 then
                settingAlpha = true
                pcall(self.SetAlpha, self, 0)
                settingAlpha = false
            end
        end)
        if f.HookScript then
            pcall(f.HookScript, f, "OnShow", function(self)
                if Cd.hiding then
                    settingAlpha = true
                    pcall(self.SetAlpha, self, 0)
                    settingAlpha = false
                    NoMouse(self)
                end
            end)
        end
    end
    if not f.GetAlpha or f:GetAlpha() ~= 0 then
        settingAlpha = true
        pcall(f.SetAlpha, f, 0)
        settingAlpha = false
    end
    NoMouse(f)
end

local function RestoreViewer(f)
    local st = viewerState[f]
    if not st then return end
    settingAlpha = true
    pcall(f.SetAlpha, f, st.alpha or 1)
    settingAlpha = false
    if not InCombatLockdown() and st.mouse ~= nil and f.EnableMouse then pcall(f.EnableMouse, f, st.mouse) end
end

-- Hides (a design is in use) or gives back Blizzard's Cooldown Manager.
function Cd.ApplyViewers()
    local hide = Cd.DesignInUse()
    local was = Cd.hiding
    Cd.hiding = hide
    for _, f in ipairs(Viewers()) do
        if hide then HideViewer(f) elseif was then RestoreViewer(f) end
    end
    if InCombatLockdown() or type(sUIteDB) ~= "table" then return end
    local v = CVarGet(CVAR)
    if v == nil then return end
    if hide then
        if tostring(v) ~= "0" then
            sUIteDB.cdViewerCVar = tostring(v)
            CVarSet(CVAR, "0")
        end
    elseif sUIteDB.cdViewerCVar ~= nil then
        CVarSet(CVAR, sUIteDB.cdViewerCVar)
        sUIteDB.cdViewerCVar = nil
    end
end

---------------------------------------------------------------------------
-- Spells and their cooldowns
---------------------------------------------------------------------------
local function SpellCooldown(id)
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, id)
        if ok and type(info) == "table" then return info.startTime, info.duration, info.isEnabled end
        if ok then return nil end
    end
    if GetSpellCooldown then
        local ok, start, duration, enabled = pcall(GetSpellCooldown, id)
        if ok then return start, duration, enabled end
    end
    return nil
end

local function SpellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, t = pcall(C_Spell.GetSpellTexture, id)
        if ok and t then return t end
    end
    if GetSpellTexture then
        local ok, t = pcall(GetSpellTexture, id)
        if ok and t then return t end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function Track(id)
    id = not IsSecret(id) and tonumber(id) or nil
    if id and id > 0 then Cd.spells[id] = true end
end

-- The spells on the action bars (macros: the spell they cast).
function Cd.ScanActionBars()
    if not GetActionInfo then return end
    for slot = 1, 180 do
        local ok, kind, id = pcall(GetActionInfo, slot)
        if ok and not IsSecret(kind) then
            if kind == "spell" then
                Track(id)
            elseif kind == "macro" and GetMacroSpell then
                local okM, sid = pcall(GetMacroSpell, id)
                if okM then Track(sid) end
            end
        end
    end
end

local function Now() return GetTime and GetTime() or 0 end

-- Works out Cd.entries from the tracked spells.
function Cd.Collect()
    local now = Now()
    local old = {}
    for _, e in ipairs(Cd.entries) do old[e.id] = e end
    local list = {}
    for id in pairs(Cd.spells) do
        local start, duration, enabled = SpellCooldown(id)
        if IsSecret(start) or IsSecret(duration) or IsSecret(enabled) then
            local e = old[id]   -- keep what was known
            if e and e.start + e.duration > now then list[#list + 1] = e end
        else
            start, duration = tonumber(start) or 0, tonumber(duration) or 0
            if enabled ~= false and enabled ~= 0 and duration > MIN_DURATION and start > 0 and start + duration > now then
                local e = old[id] or { id = id, icon = SpellIcon(id) }
                e.start, e.duration = start, duration
                list[#list + 1] = e
            end
        end
    end
    table.sort(list, function(a, b)
        local ra, rb = a.start + a.duration, b.start + b.duration
        if ra ~= rb then return ra < rb end
        return a.id < b.id
    end)
    Cd.entries = list
    return list
end

function Cd.TimeText(left)
    if left >= 3600 then return string.format("%dh", math.ceil(left / 3600)) end
    if left >= 60 then return string.format("%dm", math.ceil(left / 60)) end
    if left >= 10 then return string.format("%d", math.floor(left + 0.5)) end
    return string.format("%.1f", left)
end

---------------------------------------------------------------------------
-- Drawing: a host holds a row of slots
---------------------------------------------------------------------------
local function KitOf(layout)
    if S.Render and S.Render.Kit then
        local ok, kit = pcall(S.Render.Kit, layout)
        if ok then return kit end
    end
    return nil
end

local function MakeSlot(host, size, layout, kit)
    local b = CreateFrame("Frame", nil, host.frame)
    b:SetSize(size, size)
    b:SetFrameLevel(host.frame:GetFrameLevel() + 1)
    local inset = math.max(1, math.floor(size / 24 + 0.5))
    local art = S.Render and S.Render.KitPart and S.Render.KitPart(b, "slot", kit) or nil
    if art then
        if art.SetFrameLevel then pcall(art.SetFrameLevel, art, math.max(0, b:GetFrameLevel() - 1)) end
        inset = math.max(inset, math.floor(size * 0.08 + 0.5))
    else
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(b)
        bg:SetColorTexture(0, 0, 0, 0.75)
    end
    b.slotArt = art
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", b, "TOPLEFT", inset, -inset)
    icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -inset, inset)
    if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    b.icon = icon
    local okC, cd = pcall(CreateFrame, "Cooldown", nil, b, "CooldownFrameTemplate")
    if not okC or not cd then okC, cd = pcall(CreateFrame, "Cooldown", nil, b) end
    if okC and cd then
        cd:SetPoint("TOPLEFT", icon, "TOPLEFT")
        cd:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT")
        if cd.SetHideCountdownNumbers then pcall(cd.SetHideCountdownNumbers, cd, true) end
        b.cd = cd
    end
    if kit and art then
        local edge = CreateFrame("Frame", nil, b)
        edge:SetAllPoints(b)
        edge:SetFrameLevel(b:GetFrameLevel() + 2)
        if S.Render and S.Render.KitPart then S.Render.KitPart(edge, "slot.border", kit) end
    end
    local over = CreateFrame("Frame", nil, b)
    over:SetAllPoints(b)
    over:SetFrameLevel(b:GetFrameLevel() + 3)
    local time = over:CreateFontString(nil, "OVERLAY")
    local fsz = math.max(8, math.floor(size * 0.36 + 0.5))
    if S.Render and S.Render.KitFont then
        pcall(S.Render.KitFont, time, layout, kit, fsz, "OUTLINE", FONT)
    else
        time:SetFont(FONT, fsz, "OUTLINE")
    end
    time:SetPoint("CENTER", b, "CENTER", 0, 0)
    if S.Render and S.Render.KitTextColor then time:SetTextColor(S.Render.KitTextColor(kit)) end
    b.time = time
    b:Hide()
    return b
end

-- Places the slots of a host and shows `entries` in them.
local function Draw(host, entries, now)
    local n = math.min(#entries, host.max)
    for i = 1, n do
        local s = host.slots[i]
        if not s then
            s = MakeSlot(host, host.size, host.layout, host.kit)
            host.slots[i] = s
        end
        local off = (i - 1) * (host.size + host.gap)
        s:ClearAllPoints()
        if host.vertical then
            s:SetPoint("TOPLEFT", host.frame, "TOPLEFT", host.x or 0, -((host.y or 0) + off))
        else
            s:SetPoint("TOPLEFT", host.frame, "TOPLEFT", (host.x or 0) + off, -(host.y or 0))
        end
        local e = entries[i]
        if s.id ~= e.id or s.start ~= e.start or s.duration ~= e.duration then
            s.id, s.start, s.duration = e.id, e.start, e.duration
            s.icon:SetTexture(e.icon)
            if s.cd then pcall(s.cd.SetCooldown, s.cd, e.start, e.duration) end
        end
        s.time:SetText(Cd.TimeText(math.max(0, e.start + e.duration - now)))
        s:Show()
    end
    for i = n + 1, #host.slots do
        local s = host.slots[i]
        s.id = nil
        s:Hide()
    end
    host.shown = n
end

---------------------------------------------------------------------------
-- The "cooldowns" layer
---------------------------------------------------------------------------
function Cd.Build(lf, layout, l, preview, ctx)
    local w, h = lf:GetWidth(), lf:GetHeight()
    local frame = CreateFrame("Frame", nil, lf)
    frame:SetAllPoints(lf)
    frame:SetFrameLevel(lf:GetFrameLevel() + 1)
    if l.svg and S.Render and S.Render.MakeVector then
        local art = S.Render.MakeVector(frame, layout, l.svg, "BACKGROUND")
        if art then art:SetAllPoints(frame) end
    end
    local vertical = h > w
    local size = math.max(8, math.floor(tonumber(l.size) or (vertical and w or h)))
    local gap = math.max(0, math.floor(tonumber(l.gap) or 4))
    local along = vertical and h or w
    local host = { frame = frame, lf = lf, layout = layout, kit = KitOf(layout), slots = {}, size = size, gap = gap,
        vertical = vertical, max = math.max(1, math.floor((along + gap) / (size + gap))), shown = 0 }
    lf.sUIteCooldowns = host
    if preview then
        local now = Now()
        local demo = {}
        for i = 1, math.min(3, host.max) do
            demo[i] = { id = -i, icon = "Interface\\Icons\\INV_Misc_QuestionMark", start = now - 5, duration = 10 * i + 5 }
        end
        Draw(host, demo, now)
        return host
    end
    Cd.layers[#Cd.layers + 1] = host
    frame:SetShown(Enabled())
    Cd.Start()
    Cd.Refresh()
    return host
end

-- Is this layer in use (its design active, the layer and its parent on)?
local function LayerInUse(host)
    local lf = host.lf
    if lf.sUIteDisabled or not (S.IsActive and S.IsActive(host.layout)) then return false end
    local f = lf:GetParent()
    while f do
        if f.sUIteDef then return f.sUIteOn ~= false end
        f = f:GetParent()
    end
    return true
end

---------------------------------------------------------------------------
-- The built-in floating bar (a design without a cooldowns layer)
---------------------------------------------------------------------------
local BAR_SIZE, BAR_GAP, BAR_MAX = 36, 4, 8

local function ActiveLayout()
    for _, l in ipairs(S.layouts or {}) do
        local ok, on = pcall(S.IsActive, l)
        if ok and on then return l end
    end
    return nil
end

function Cd.FloatingBar()
    local fb = Cd.floating
    local layout = ActiveLayout()
    local kit = KitOf(layout)
    if fb and fb.kit ~= kit then
        -- another design (another kit): new slots
        for _, s in ipairs(fb.slots) do s:Hide() end
        fb.slots, fb.kit, fb.layout = {}, kit, layout
    end
    if fb then return fb end
    local frame = CreateFrame("Frame", "sUIteCooldownBar", UIParent)
    frame:SetSize(BAR_MAX * BAR_SIZE + (BAR_MAX - 1) * BAR_GAP, BAR_SIZE)
    frame:SetFrameStrata("MEDIUM")
    if frame.SetMovable then frame:SetMovable(true) end
    if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
    local pos = type(sUIteDB) == "table" and type(sUIteDB.cooldownBar) == "table" and sUIteDB.cooldownBar or nil
    if pos and tonumber(pos.x) and tonumber(pos.y) then
        frame:SetPoint(pos.point or "CENTER", UIParent, pos.point or "CENTER", pos.x, pos.y)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, -160)
    end
    local label = frame:CreateFontString(nil, "OVERLAY")
    label:SetFont(FONT, 12, "OUTLINE")
    label:SetPoint("BOTTOM", frame, "TOP", 0, 2)
    label:SetText("Cooldowns")
    label:Hide()
    local mover = frame:CreateTexture(nil, "BACKGROUND")
    mover:SetAllPoints(frame)
    mover:SetColorTexture(0.2, 0.6, 1, 0.25)
    mover:Hide()
    frame:EnableMouse(false)
    if frame.RegisterForDrag then frame:RegisterForDrag("LeftButton") end
    frame:SetScript("OnDragStart", function(self) if S.unlocked and self.StartMoving then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self)
        if self.StopMovingOrSizing then self:StopMovingOrSizing() end
        local p, _, _, x, y = self:GetPoint(1)
        if type(sUIteDB) == "table" and x and y then sUIteDB.cooldownBar = { point = p or "CENTER", x = x, y = y } end
    end)
    fb = { frame = frame, layout = layout, kit = kit, slots = {}, size = BAR_SIZE, gap = BAR_GAP, max = BAR_MAX,
        shown = 0, label = label, mover = mover }
    Cd.floating = fb
    return fb
end

-- /suite unlock: the floating bar shows (empty too) and can be dragged.
function Cd.SetUnlocked(on)
    local fb = Cd.floating
    if not fb then return end
    fb.label:SetShown(on == true)
    fb.mover:SetShown(on == true)
    if not InCombatLockdown() then fb.frame:EnableMouse(on == true) end
    Cd.Refresh()
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------
function Cd.Refresh()
    local on = Enabled() and Cd.DesignInUse()
    local entries = on and Cd.Collect() or {}
    local now = Now()
    local layered = false
    for _, host in ipairs(Cd.layers) do
        local use = on and LayerInUse(host)
        if use then layered = true end
        host.frame:SetShown(use)
        Draw(host, use and entries or {}, now)
    end
    local wantBar = on and not layered
    if wantBar or Cd.floating then
        local fb = wantBar and Cd.FloatingBar() or Cd.floating
        Draw(fb, wantBar and entries or {}, now)
        fb.frame:SetShown(wantBar and (fb.shown > 0 or S.unlocked == true))
    end
    Cd.active = on
end

-- Only the time texts (and entries that ran out).
local function Tick()
    if not Cd.active then return end
    local now = Now()
    for _, e in ipairs(Cd.entries) do
        if e.start + e.duration <= now then Cd.Refresh() return end
    end
    local function texts(host)
        for i = 1, host.shown do
            local s, e = host.slots[i], nil
            for _, x in ipairs(Cd.entries) do if x.id == s.id then e = x break end end
            if e then s.time:SetText(Cd.TimeText(math.max(0, e.start + e.duration - now))) end
        end
    end
    for _, host in ipairs(Cd.layers) do if host.shown > 0 then texts(host) end end
    if Cd.floating and Cd.floating.shown > 0 then texts(Cd.floating) end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local driver
function Cd.Start()
    if driver then return end
    driver = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "SPELL_UPDATE_COOLDOWN", "ACTIONBAR_SLOT_CHANGED", "SPELLS_CHANGED",
        "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_REGEN_ENABLED", "ADDON_LOADED", "EDIT_MODE_LAYOUTS_UPDATED" }) do
        pcall(driver.RegisterEvent, driver, e)
    end
    local dirtyBars = true
    driver:SetScript("OnEvent", function(_, event, arg1, _, arg3)
        if event == "ADDON_LOADED" then
            if type(arg1) == "string" and arg1:find("CooldownViewer") then Cd.Rescan(); Cd.ApplyViewers() end
            return
        end
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            if arg1 ~= "player" then return end
            Track(arg3)
        elseif event == "ACTIONBAR_SLOT_CHANGED" or event == "SPELLS_CHANGED" then
            dirtyBars = true
            return   -- (scanned on the next tick)
        elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_REGEN_ENABLED"
            or event == "EDIT_MODE_LAYOUTS_UPDATED" then
            Cd.ApplyViewers()
        end
        if Enabled() then Cd.Refresh() end
    end)
    local tTick, tSlow = 0, 0
    driver:SetScript("OnUpdate", function(_, dt)
        tTick, tSlow = tTick + dt, tSlow + dt
        if tTick >= 0.1 then
            tTick = 0
            if dirtyBars and Enabled() then
                dirtyBars = false
                Cd.ScanActionBars()
                Cd.Refresh()
            end
            Tick()
        end
        if tSlow >= 1 then
            tSlow = 0
            Cd.ApplyViewers()
            if Enabled() ~= (Cd.active == true) or Cd.DesignInUse() ~= (Cd.active == true) then Cd.Refresh() end
        end
    end)
end

if S.Render and S.Render.DefineSetting then
    local Rr = S.Render
    Rr.DefineSetting("cooldowns.enabled", { kind = "bool", default = false, label = "Cooldown tracker",
        section = "cooldowns", combat = true })
    Rr.OnSetting("cooldowns.enabled", function()
        if Enabled() then Cd.ScanActionBars() end
        Cd.Refresh()
    end)
    if type(Rr.SetUnlocked) == "function" then
        hooksecurefunc(Rr, "SetUnlocked", function(on) pcall(Cd.SetUnlocked, on) end)
    end
end
Cd.Start()
