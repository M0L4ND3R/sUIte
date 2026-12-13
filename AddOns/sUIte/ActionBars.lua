-- sUIte: action bar layers (kind = "actionbar").
--
-- One layer is one Blizzard bar (`bar`):
--   1        action slots 1-12, keys ACTIONBUTTON1-12. Pages with stances, forms, stealth,
--            vehicles and Shift+number through a secure state driver on "actionpage".
--   2 .. 8   MultiBarBottomLeft (61-72), MultiBarBottomRight (49-60), MultiBarRight (25-36),
--            MultiBarLeft (37-48), MultiBar5/6/7 (145-156, 157-168, 169-180),
--            keys MULTIACTIONBAR1..7BUTTONn
--   "pet"    the pet bar (PETACTIONBUTTONn, or BONUSACTIONBUTTONn on clients that call it that)
--   "stance" the stance / form bar (SHAPESHIFTBUTTONn)
-- `buttons` (1-12) are laid out in `rows` rows inside the layer's box: square, centred,
-- with a small gap. Exports from before sUIte 0.4.0 have no `bar`: the action bar layers
-- of a parent are then bars 1, 2, 3... in order, and the old `count` (the parent's row
-- count, copied into every layer) is ignored.
--
-- The buttons are drawn here (not with ActionButtonTemplate, whose art has a fixed size):
-- icon, cooldown swipe, count / charges, hotkey, range and usable tint, checked state,
-- tooltip, drag and drop (out of combat). While the bar is in use, the bar's keys press
-- these buttons (override bindings, set out of combat only).

local S = sUIte
local A = {}
S.ActionBars = A

local FONT = "Fonts\\ARIALN.TTF"
local NUM_PET = 10
local NUM_STANCE = 10

local BARS = {
    [1] = { first = 1, commands = { "ACTIONBUTTON" }, paged = true },
    [2] = { first = 61, commands = { "MULTIACTIONBAR1BUTTON" } },
    [3] = { first = 49, commands = { "MULTIACTIONBAR2BUTTON" } },
    [4] = { first = 25, commands = { "MULTIACTIONBAR3BUTTON" } },
    [5] = { first = 37, commands = { "MULTIACTIONBAR4BUTTON" } },
    [6] = { first = 145, commands = { "MULTIACTIONBAR5BUTTON" } },
    [7] = { first = 157, commands = { "MULTIACTIONBAR6BUTTON" } },
    [8] = { first = 169, commands = { "MULTIACTIONBAR7BUTTON" } },
    pet = { commands = { "PETACTIONBUTTON", "BONUSACTIONBUTTON" }, pet = true, max = NUM_PET },
    stance = { commands = { "SHAPESHIFTBUTTON" }, stance = true, max = NUM_STANCE },
}
A.BARS = BARS

local function IsSecret(v) return S.Bindings and S.Bindings.IsSecret(v) end

-- Which bar a layer is. `index` = its place among the parent's action bar layers (1, 2...),
-- used for exports that have no `bar`.
function A.ResolveBar(l, index)
    local b = l.bar
    if type(b) == "string" then
        local low = b:lower()
        if low == "pet" or low == "stance" then return low end
        b = tonumber(b)
    end
    b = tonumber(b)
    if b then
        b = math.floor(b)
        if BARS[b] then return b end
        return 1
    end
    index = tonumber(index) or 1
    if index >= 1 and index <= 8 then return math.floor(index) end
    return 1
end

-- Number of buttons and rows for a layer (old exports: `count` is ignored).
function A.Shape(l, bar)
    local max = (BARS[bar] and BARS[bar].max) or 12
    local n = math.floor(tonumber(l.buttons) or max)
    if n < 1 then n = 1 elseif n > max then n = max end
    local rows = math.floor(tonumber(l.rows) or 1)
    if rows < 1 then rows = 1 elseif rows > n then rows = n end
    return n, rows
end

-- Square cells for n buttons in `rows` rows of ceil(n / rows), centred in w x h.
function A.Grid(w, h, n, rows)
    local cols = math.ceil(n / rows)
    local rough = math.min(w / cols, h / rows)
    local gap = math.max(1, math.floor(rough * 0.07 + 0.5))
    local size = math.floor(math.min((w - gap * (cols - 1)) / cols, (h - gap * (rows - 1)) / rows))
    if size < 6 then size = 6 end
    local gw, gh = cols * size + (cols - 1) * gap, rows * size + (rows - 1) * gap
    local ox, oy = (w - gw) / 2, (h - gh) / 2
    local cells = {}
    for i = 1, n do
        local r, c = math.floor((i - 1) / cols), (i - 1) % cols
        cells[i] = { x = ox + c * (size + gap), y = oy + r * (size + gap), size = size }
    end
    return cells, size
end

-- "SHIFT-BUTTON4" -> "sM4", "CTRL-NUMPAD1" -> "cN1"
function A.ShortKey(key)
    if type(key) ~= "string" or key == "" then return "" end
    local k = key:upper()
    k = k:gsub("ALT%-", "a"):gsub("CTRL%-", "c"):gsub("SHIFT%-", "s"):gsub("META%-", "m")
    k = k:gsub("MOUSEWHEELUP", "MwU"):gsub("MOUSEWHEELDOWN", "MwD"):gsub("MIDDLEMOUSE", "M3")
    k = k:gsub("BUTTON", "M"):gsub("NUMPADPLUS", "N+"):gsub("NUMPADMINUS", "N-")
    k = k:gsub("NUMPADMULTIPLY", "N*"):gsub("NUMPADDIVIDE", "N/"):gsub("NUMPADDECIMAL", "N."):gsub("NUMPAD", "N")
    k = k:gsub("SPACEBAR", "Spc"):gsub("SPACE", "Spc"):gsub("PAGEUP", "PU"):gsub("PAGEDOWN", "PD")
    k = k:gsub("INSERT", "Ins"):gsub("DELETE", "Del"):gsub("HOME", "Hm"):gsub("END", "End")
    k = k:gsub("BACKSPACE", "BS"):gsub("CAPSLOCK", "Caps"):gsub("ESCAPE", "Esc"):gsub("ENTER", "Ent")
    return k
end

-- Every key bound to command..i (first command name that has a key wins).
local function KeysFor(def, i)
    if not GetBindingKey then return {} end
    for _, cmd in ipairs(def.commands) do
        local keys = { GetBindingKey(cmd .. i) }
        if #keys > 0 then return keys end
    end
    return {}
end

---------------------------------------------------------------------------
-- One button
---------------------------------------------------------------------------
local count = 0

local function MakeButton(holder, size, secure)
    count = count + 1
    local name = "sUIteActionButton" .. count
    local b
    if secure then
        local ok, made = pcall(CreateFrame, "CheckButton", name, holder, "SecureActionButtonTemplate")
        if ok and made then b = made end
    end
    if not b then b = CreateFrame("CheckButton", name, holder) end
    b:SetSize(size, size)
    if b.RegisterForClicks then b:RegisterForClicks("AnyUp") end

    local border = b:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0, 0, 0, 0.75)
    b.sUIteBorder = border
    local inset = math.max(1, math.floor(size / 24 + 0.5))
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", b, "TOPLEFT", inset, -inset)
    icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -inset, inset)
    if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    icon:Hide()
    b.sUIteIcon = icon

    local okC, cd = pcall(CreateFrame, "Cooldown", name .. "Cooldown", b, "CooldownFrameTemplate")
    if not okC or not cd then okC, cd = pcall(CreateFrame, "Cooldown", name .. "Cooldown", b) end
    if okC and cd then
        cd:SetPoint("TOPLEFT", icon, "TOPLEFT")
        cd:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT")
        b.sUIteCooldown = cd
    end

    -- texts sit above the cooldown swipe
    local over = CreateFrame("Frame", nil, b)
    over:SetAllPoints(b)
    over:SetFrameLevel(b:GetFrameLevel() + 3)
    local fsize = math.max(7, math.floor(size * 0.3 + 0.5))
    local hotkey = over:CreateFontString(nil, "OVERLAY")
    hotkey:SetFont(FONT, fsize, "OUTLINE")
    hotkey:SetPoint("TOPRIGHT", b, "TOPRIGHT", -inset, -inset)
    hotkey:SetJustifyH("RIGHT")
    hotkey:SetTextColor(0.85, 0.85, 0.85, 1)
    b.sUIteHotKey = hotkey
    local cnt = over:CreateFontString(nil, "OVERLAY")
    cnt:SetFont(FONT, fsize + 1, "OUTLINE")
    cnt:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -inset, inset)
    cnt:SetJustifyH("RIGHT")
    b.sUIteCount = cnt

    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(icon)
    hl:SetColorTexture(1, 1, 1, 0.18)
    local pushed = b:CreateTexture(nil, "OVERLAY")
    pushed:SetAllPoints(icon)
    pushed:SetColorTexture(0, 0, 0, 0.35)
    pushed:Hide()
    if b.SetPushedTexture then pcall(b.SetPushedTexture, b, pushed) end
    local checked = b:CreateTexture(nil, "OVERLAY")
    checked:SetAllPoints(icon)
    checked:SetColorTexture(1, 0.85, 0.3, 0.3)
    checked:Hide()
    if b.SetCheckedTexture then pcall(b.SetCheckedTexture, b, checked) end
    b.sUIteCheckedTex = checked
    return b
end

local function SetCooldown(b, start, duration, enable)
    local cd = b.sUIteCooldown
    if not cd then return end
    if IsSecret(start) or IsSecret(duration) then
        pcall(cd.SetCooldown, cd, start, duration)
        return
    end
    start, duration = tonumber(start) or 0, tonumber(duration) or 0
    if enable == 0 or enable == false or duration <= 1.5 then
        if cd.Clear then pcall(cd.Clear, cd) else pcall(cd.SetCooldown, cd, 0, 0) end
        return
    end
    pcall(cd.SetCooldown, cd, start, duration)
end

local function ActionCooldown(slot)
    if C_ActionBar and C_ActionBar.GetActionCooldown then
        local ok, info = pcall(C_ActionBar.GetActionCooldown, slot)
        if ok and type(info) == "table" then return info.startTime, info.duration, info.isEnabled end
    end
    if GetActionCooldown then return GetActionCooldown(slot) end
    return 0, 0, 0
end

-- icon tint: out of range red, no mana blue, unusable grey
local function Tint(icon, usable, noMana, outOfRange)
    if outOfRange then icon:SetVertexColor(0.85, 0.2, 0.2)
    elseif usable then icon:SetVertexColor(1, 1, 1)
    elseif noMana then icon:SetVertexColor(0.45, 0.5, 1)
    else icon:SetVertexColor(0.4, 0.4, 0.4) end
end

local function Locked()
    if LOCK_ACTIONBAR == "1" then return true end
    if GetCVar then
        local ok, v = pcall(GetCVar, "lockActionBars")
        if ok and v == "1" then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- The bar
---------------------------------------------------------------------------
local function PageDriver()
    local s = ""
    if GetOverrideBarIndex then s = s .. "[overridebar] " .. GetOverrideBarIndex() .. "; " end
    if GetVehicleBarIndex then
        s = s .. "[vehicleui] " .. GetVehicleBarIndex() .. "; [possessbar] " .. GetVehicleBarIndex() .. "; "
    end
    if GetTempShapeshiftBarIndex then s = s .. "[shapeshift] " .. GetTempShapeshiftBarIndex() .. "; " end
    return s .. "[bar:2] 2; [bar:3] 3; [bar:4] 4; [bar:5] 5; [bar:6] 6; "
        .. "[bonusbar:1] 7; [bonusbar:2] 8; [bonusbar:3] 9; [bonusbar:4] 10; [bonusbar:5] 11; 1"
end
A.PageDriver = PageDriver

local function CurrentPage(hdr)
    local p = tonumber(hdr:GetAttribute("actionpage"))
    if not p and GetActionBarPage then p = GetActionBarPage() end
    return p or 1
end

-- Slot of button i on a numbered bar right now.
function A.Slot(bar, hdr, i)
    local def = BARS[bar]
    if def.paged then return (CurrentPage(hdr) - 1) * 12 + i end
    return def.first + i - 1
end

local function UpdateActionButton(b, slot)
    b.sUIteSlotNow = slot
    local tex = GetActionTexture and GetActionTexture(slot)
    if type(tex) ~= "nil" then
        b.sUIteIcon:SetTexture(tex)
        b.sUIteIcon:Show()
        b.sUIteBorder:SetColorTexture(0, 0, 0, 0.8)
    else
        b.sUIteIcon:Hide()
        b.sUIteBorder:SetColorTexture(0, 0, 0, 0.45)
    end
    SetCooldown(b, ActionCooldown(slot))
    local text = ""
    if type(tex) ~= "nil" then
        local stack = (IsConsumableAction and IsConsumableAction(slot)) or (IsStackableAction and IsStackableAction(slot))
        if stack and GetActionCount then
            local n = GetActionCount(slot)
            if IsSecret(n) then text = n elseif tonumber(n) then text = n > 9999 and "*" or tostring(n) end
        elseif GetActionCharges then
            local ok, charges, maxCharges = pcall(GetActionCharges, slot)
            if ok and not IsSecret(maxCharges) and tonumber(maxCharges) and maxCharges > 1 then text = charges end
        end
    end
    if not pcall(b.sUIteCount.SetText, b.sUIteCount, text) then b.sUIteCount:SetText("") end
    if b.SetChecked then
        local on = (IsCurrentAction and IsCurrentAction(slot)) or (IsAutoRepeatAction and IsAutoRepeatAction(slot))
        b:SetChecked(on and true or false)
    end
    if type(tex) ~= "nil" then
        local usable, noMana = true, false
        if IsUsableAction then usable, noMana = IsUsableAction(slot) end
        local range = IsActionInRange and IsActionInRange(slot)
        if IsSecret(range) then range = nil end
        if IsSecret(usable) then usable = true end
        if IsSecret(noMana) then noMana = false end
        Tint(b.sUIteIcon, usable, noMana, range == false or range == 0)
        if IsEquippedAction and IsEquippedAction(slot) then b.sUIteBorder:SetColorTexture(0.1, 0.7, 0.2, 0.9) end
    end
end

-- GetPetActionInfo: modern = name, texture, isToken, isActive, autoCastAllowed, autoCastEnabled;
-- older clients = name, subtext, texture, isToken, isActive, autoCastAllowed, autoCastEnabled.
function A.PetInfo(i)
    if not GetPetActionInfo then return nil end
    local a, b, c, d, e, f, g = GetPetActionInfo(i)
    if type(a) == "nil" then return nil end
    local name, tex, token, active, allowed, enabled
    if type(c) == "string" or type(c) == "number" then
        name, tex, token, active, allowed, enabled = a, c, d, e, f, g
    else
        name, tex, token, active, allowed, enabled = a, b, c, d, e, f
    end
    if token and type(tex) == "string" and type(_G[tex]) == "string" then tex = _G[tex] end
    return name, tex, active, allowed, enabled
end

-- GetShapeshiftFormInfo: modern = icon, active, castable, spellID; older = icon, name, active, castable.
function A.StanceInfo(i)
    if not GetShapeshiftFormInfo then return nil end
    local a, b, c, d, e = GetShapeshiftFormInfo(i)
    if type(a) == "nil" then return nil end
    if type(b) == "string" then return a, b, c, d, e end
    local name
    if d then
        if C_Spell and C_Spell.GetSpellName then name = C_Spell.GetSpellName(d)
        elseif GetSpellInfo then name = GetSpellInfo(d) end
    end
    return a, name, b, c, d
end

local function UpdatePetButton(b, i)
    local name, tex, active, allowed, enabled = A.PetInfo(i)
    if name then
        b.sUIteIcon:SetTexture(tex)
        b.sUIteIcon:Show()
        local usable = not GetPetActionSlotUsable or GetPetActionSlotUsable(i)
        Tint(b.sUIteIcon, usable, false, false)
        if GetPetActionCooldown then SetCooldown(b, GetPetActionCooldown(i)) end
    else
        b.sUIteIcon:Hide()
        SetCooldown(b, 0, 0, 0)
    end
    if b.SetChecked then b:SetChecked(active and true or false) end
    b.sUIteCount:SetText(enabled and "auto" or "")
    b.sUIteBorder:SetColorTexture(allowed and 0.55 or 0, allowed and 0.45 or 0, 0, name and 0.8 or 0.45)
    -- right-click toggles autocast (attributes can only change out of combat)
    if b.SetAttribute and not InCombatLockdown() then
        if name and allowed then
            b:SetAttribute("type2", "macro")
            b:SetAttribute("macrotext2", "/petautocasttoggle " .. tostring(name))
        else
            b:SetAttribute("type2", nil)
        end
    end
end

local function UpdateStanceButton(b, i, numForms)
    if i > numForms then
        b.sUIteIcon:Hide()
        if not InCombatLockdown() then b:Hide() end
        return
    end
    local icon, name, active, castable, spellID = A.StanceInfo(i)
    if not InCombatLockdown() then
        b:Show()
        if b.SetAttribute then
            b:SetAttribute("type", "spell")
            b:SetAttribute("spell", name or spellID)
        end
    end
    b.sUIteIcon:SetTexture(icon)
    b.sUIteIcon:SetShown(type(icon) ~= "nil")
    Tint(b.sUIteIcon, castable ~= false, false, false)
    if b.SetChecked then b:SetChecked(active and true or false) end
    if GetShapeshiftFormCooldown then SetCooldown(b, GetShapeshiftFormCooldown(i)) end
end

local function HotKeys(bar, buttons)
    local def = BARS[bar]
    for i, b in ipairs(buttons) do
        local keys = KeysFor(def, i)
        b.sUIteHotKey:SetText(A.ShortKey(keys[1]))
    end
end

local EVENTS = {
    ACTIONBAR_SLOT_CHANGED = true, ACTIONBAR_UPDATE_COOLDOWN = true, ACTIONBAR_UPDATE_STATE = true,
    ACTIONBAR_UPDATE_USABLE = true, UPDATE_BINDINGS = true, SPELL_UPDATE_CHARGES = true,
    SPELL_UPDATE_COOLDOWN = true, SPELL_UPDATE_USABLE = true, ACTIONBAR_PAGE_CHANGED = true,
    UPDATE_BONUS_ACTIONBAR = true, UPDATE_SHAPESHIFT_FORM = true, UPDATE_SHAPESHIFT_FORMS = true,
    PLAYER_ENTERING_WORLD = true, BAG_UPDATE = true, UNIT_INVENTORY_CHANGED = true,
    START_AUTOREPEAT_SPELL = true, STOP_AUTOREPEAT_SPELL = true, PLAYER_ENTER_COMBAT = true,
    PLAYER_LEAVE_COMBAT = true, UPDATE_VEHICLE_ACTIONBAR = true, UPDATE_OVERRIDE_ACTIONBAR = true,
    PLAYER_TARGET_CHANGED = true,
}
local PET_EVENTS = {
    PET_BAR_UPDATE = true, PET_BAR_UPDATE_COOLDOWN = true, UNIT_PET = true, PET_UI_UPDATE = true,
    PLAYER_CONTROL_LOST = true, PLAYER_CONTROL_GAINED = true, UPDATE_BINDINGS = true,
    PLAYER_ENTERING_WORLD = true, PET_BAR_UPDATE_USABLE = true, UNIT_FLAGS = true,
}
local STANCE_EVENTS = {
    UPDATE_SHAPESHIFT_FORMS = true, UPDATE_SHAPESHIFT_FORM = true, UPDATE_SHAPESHIFT_COOLDOWN = true,
    UPDATE_SHAPESHIFT_USABLE = true, UPDATE_BINDINGS = true, PLAYER_ENTERING_WORLD = true,
    SPELL_UPDATE_COOLDOWN = true, LEARNED_SPELL_IN_TAB = true, SPELLS_CHANGED = true,
}

-- Builds the bar in lf. ctx.barIndex = place among the parent's action bar layers.
function A.Build(lf, layout, l, preview, ctx)
    local back = S.Render.MakeVector(lf, layout, l.svg, "BACKGROUND")
    if back then back:SetAllPoints(lf) end
    local bar = A.ResolveBar(l, ctx and ctx.barIndex)
    local n, rows = A.Shape(l, bar)
    local cells, size = A.Grid(lf:GetWidth(), lf:GetHeight(), n, rows)
    lf.sUIteBar = bar
    if preview then
        for i = 1, n do
            local t = lf:CreateTexture(nil, "ARTWORK")
            t:SetSize(size, size)
            t:SetPoint("TOPLEFT", lf, "TOPLEFT", cells[i].x, -cells[i].y)
            t:SetColorTexture(0.1, 0.12, 0.15, 0.9)
        end
        return
    end
    local def = BARS[bar]
    -- the secure header holds the buttons; bar 1 pages through it, the pet bar hides through it
    local okH, hdr = pcall(CreateFrame, "Frame", nil, lf, "SecureHandlerStateTemplate")
    if not okH or not hdr then hdr = CreateFrame("Frame", nil, lf) end
    hdr:SetAllPoints(lf)
    lf.sUIteBarHeader = hdr
    local buttons = {}
    for i = 1, n do
        local b = MakeButton(hdr, size, true)
        b:SetPoint("TOPLEFT", hdr, "TOPLEFT", cells[i].x, -cells[i].y)
        b.sUIteIndex = i
        if def.pet then
            b:SetAttribute("type", "pet")
            b:SetAttribute("action", i)
        elseif def.stance then
            b:SetAttribute("type", "spell")
        else
            b:SetAttribute("type", "action")
            if def.paged then
                b:SetID(i)
                b:SetAttribute("useparent-actionpage", true)
                b:SetAttribute("actionpage", 1)
                if hdr.SetFrameRef then hdr:SetFrameRef("b" .. i, b) end
            else
                b:SetAttribute("action", def.first + i - 1)
            end
        end
        buttons[i] = b
    end
    lf.sUIteActionButtons = buttons

    local w = { name = l.name or l.id, frame = lf, poll = "fast" }
    local function refreshNumbered()
        for i, b in ipairs(buttons) do UpdateActionButton(b, A.Slot(bar, hdr, i)) end
    end
    if def.pet then
        w.events = PET_EVENTS
        w.update = function()
            for i, b in ipairs(buttons) do UpdatePetButton(b, i) end
            HotKeys(bar, buttons)
        end
        w.poll = nil
        if RegisterStateDriver then
            pcall(RegisterStateDriver, hdr, "visibility", "[@pet,exists] show; hide")
        end
    elseif def.stance then
        w.events = STANCE_EVENTS
        w.update = function()
            local numForms = GetNumShapeshiftForms and GetNumShapeshiftForms() or 0
            if not InCombatLockdown() then hdr:SetShown(numForms > 0) end
            for i, b in ipairs(buttons) do UpdateStanceButton(b, i, numForms) end
            HotKeys(bar, buttons)
        end
        w.poll = nil
    else
        w.events = EVENTS
        w.update = function()
            refreshNumbered()
            HotKeys(bar, buttons)
        end
        if def.paged and RegisterStateDriver then
            if hdr.SetAttribute then
                hdr:SetAttribute("_onstate-page", [[
                    local page = tonumber(newstate) or 1
                    self:SetAttribute("actionpage", page)
                    for i = 1, 12 do
                        local b = self:GetFrameRef("b" .. i)
                        if b then b:SetAttribute("actionpage", page) end
                    end
                ]])
            end
            pcall(RegisterStateDriver, hdr, "page", PageDriver())
            hdr:HookScript("OnAttributeChanged", function(_, name)
                if name == "actionpage" then refreshNumbered() end
            end)
        end
    end

    -- tooltips and drag and drop
    for i, b in ipairs(buttons) do
        b:SetScript("OnEnter", function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local ok
            if def.pet then ok = pcall(GameTooltip.SetPetAction, GameTooltip, i)
            elseif def.stance then ok = pcall(GameTooltip.SetShapeshift, GameTooltip, i)
            else ok = pcall(GameTooltip.SetAction, GameTooltip, self.sUIteSlotNow or A.Slot(bar, hdr, i)) end
            if ok then GameTooltip:Show() else GameTooltip:Hide() end
        end)
        b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        if b.RegisterForDrag then b:RegisterForDrag("LeftButton", "RightButton") end
        if not def.stance then
            b:SetScript("OnDragStart", function(self)
                if InCombatLockdown() then return end
                if Locked() and not (IsModifiedClick and IsModifiedClick("PICKUPACTION")) then return end
                if def.pet then
                    if PickupPetAction then PickupPetAction(i) end
                elseif PickupAction then
                    PickupAction(self.sUIteSlotNow or A.Slot(bar, hdr, i))
                end
                S.Bindings.Update(w)
            end)
            b:SetScript("OnReceiveDrag", function(self)
                if InCombatLockdown() then return end
                if def.pet then
                    if PickupPetAction then PickupPetAction(i) end
                elseif PlaceAction then
                    PlaceAction(self.sUIteSlotNow or A.Slot(bar, hdr, i))
                end
                S.Bindings.Update(w)
            end)
        end
        b:HookScript("PostClick", function() S.Bindings.Update(w) end)
    end

    S.Bindings.Register(w)
    lf.sUIteBarWidget = w
    -- the bar's keys press these buttons while the layer is in use
    lf.sUIteBind = function(on) A.Bind(lf, on) end
end

-- Override bindings for the bar's keys (out of combat only).
function A.Bind(lf, on)
    if not (SetOverrideBindingClick and ClearOverrideBindings) or InCombatLockdown() then return end
    ClearOverrideBindings(lf)
    lf.sUIteBound = false
    if not on or not lf.sUIteBar then return end
    local def = BARS[lf.sUIteBar]
    for i, b in ipairs(lf.sUIteActionButtons or {}) do
        local name = b.GetName and b:GetName()
        if name then
            for _, key in ipairs(KeysFor(def, i)) do
                SetOverrideBindingClick(lf, false, key, name, "LeftButton")
                lf.sUIteBound = true
            end
        end
    end
end

-- Key bindings changed: bars in use take the new keys.
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("UPDATE_BINDINGS")
watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
watcher:SetScript("OnEvent", function()
    if not S.built or InCombatLockdown() then return end
    for _, layout in ipairs(S.layouts) do
        for _, f in ipairs(layout.frames or {}) do
            if f.sUIteOn then
                for _, lf in ipairs(f.sUIteLayerFrames or {}) do
                    if lf.sUIteBind and lf.sUIteBound ~= nil and not lf.sUIteDisabled then lf.sUIteBind(true) end
                end
            end
        end
    end
end)
