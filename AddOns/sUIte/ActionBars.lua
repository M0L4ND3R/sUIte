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
-- The buttons are drawn here (not with ActionButtonTemplate, whose art has a fixed size, so no
-- Blizzard button art exists at all): the design's style kit `slot` behind the icon and
-- `slot.border` over it (S.Style, a flat dark square without a kit), icon, cooldown swipe,
-- count / charges, hotkey (setting actionbars.hotkeys), macro name (actionbars.macronames),
-- range and usable tint, checked state, tooltip, drag and drop (out of combat), empty buttons
-- hidden unless actionbars.showgrid or something is being dragged. While the bar is in use,
-- the bar's keys press these buttons (override bindings, set out of combat only).
--
-- Firing (setting actionbars.activation = down | up | both), see A.SetupClicks:
--   Modern clients (SecureActionButtonMixin): the secure OnClick decides itself whether the down
--   or the up half of a click acts (attribute useOnKeyDown, else the CVar ActionButtonUseKeyDown),
--   so the buttons are registered for BOTH halves ("AnyUp", "AnyDown") and act exactly once:
--     down = useOnKeyDown true (+ CVar 1), up = useOnKeyDown false (+ CVar 0),
--     both = useOnKeyDown true + pressAndHoldAction true + typerelease = the button's type: the
--            press runs "type", the release runs "typerelease" (Blizzard's press-and-hold path),
--            so a key press acts on press AND on release. (Mouse clicks the game marks as mouse
--            clicks act once, on release, in every mode: that is Blizzard's rule.)
--   Classic code (no down/up logic: every registered click acts): registered for the halves that
--   should act only: down = "AnyDown", up = "AnyUp", both = both.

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

A.bars = {}   -- every action bar layer built (lf with sUIteActionButtons, sUIteBarWidget)
A.petHeaders = {}   -- pet bar headers (visibility driver, see A.PetDriver)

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
-- Firing: which half of a click (or key press) acts. See the top of this file.
---------------------------------------------------------------------------
-- Does this client's SecureActionButton decide down / up itself (ActionButtonUseKeyDown)?
function A.ModernClicks()
    return type(SecureActionButtonMixin) == "table" or type(SecureActionButton_ShouldUseOnKeyDown) == "function"
end

-- The setting actionbars.activation: "down", "up" or "both".
function A.Activation()
    local m
    if S.Config and S.Config.Get then
        local ok, v = pcall(S.Config.Get, "actionbars.activation")
        if ok then m = v end
    end
    if m ~= "up" and m ~= "both" then m = "down" end
    return m
end

-- Sets up how a secure button fires. kind = what its "type" does: "action", "pet", "spell" (key
-- bound buttons, follow `mode`, default the setting), or "mouse": a button only clicked with the
-- mouse, which acts once on release in every mode (`mouseButtons` = e.g. { "RightButton" }).
-- Out of combat only (attributes and click registration of secure buttons are protected).
function A.SetupClicks(b, kind, mode, mouseButtons)
    if not (b and b.RegisterForClicks) then return false end
    if InCombatLockdown() and b.IsProtected and b:IsProtected() then return false end
    local modern = A.ModernClicks()
    local set = b.SetAttribute and function(k, v) b:SetAttribute(k, v) end or function() end
    if kind == "mouse" then
        local list = {}
        for _, n in ipairs(mouseButtons or { "Any" }) do
            list[#list + 1] = n .. "Up"
            if modern then list[#list + 1] = n .. "Down" end
        end
        b:RegisterForClicks(unpack(list))
        if modern then set("useOnKeyDown", false) end
        return true
    end
    mode = mode or A.Activation()
    b.sUIteClickKind = kind
    if not modern then
        if mode == "up" then b:RegisterForClicks("AnyUp")
        elseif mode == "both" then b:RegisterForClicks("AnyUp", "AnyDown")
        else b:RegisterForClicks("AnyDown") end
        return true
    end
    b:RegisterForClicks("AnyUp", "AnyDown")
    set("useOnKeyDown", mode ~= "up")
    if mode == "both" then
        set("pressAndHoldAction", true)
        if kind == "pet" then
            -- (only the key's left button: right-click toggles autocast)
            set("typerelease", nil)
            set("typerelease1", "pet")
        else
            set("typerelease1", nil)
            set("typerelease", kind)
        end
    else
        set("pressAndHoldAction", nil)
        set("typerelease1", nil)
        -- as Blizzard's buttons: the release of a held key ends a press-and-hold (empowered) spell
        set("typerelease", kind == "action" and "actionrelease" or nil)
    end
    return true
end

-- The game's own action buttons follow the same choice (down = 1, up = 0, both = 1).
function A.ApplyCVar(mode)
    if not SetCVar then return end
    mode = mode or A.Activation()
    pcall(SetCVar, "ActionButtonUseKeyDown", mode == "up" and "0" or "1")
end

---------------------------------------------------------------------------
-- The style kit (S.Style, Style.lua) of a design, used defensively
---------------------------------------------------------------------------
local function KitFor(layout)
    if S.Render and S.Render.Kit then
        local ok, kit = pcall(S.Render.Kit, layout)
        if ok and type(kit) == "table" then return kit end
        return nil
    end
    local St = S.Style
    if type(St) ~= "table" then return nil end
    if St.Get and type(layout) == "table" then
        local ok, kit = pcall(St.Get, layout.key)
        if ok and type(kit) == "table" then return kit end
    end
    if St.Active then
        local ok, kit = pcall(St.Active)
        if ok and type(kit) == "table" then return kit end
    end
    return nil
end

local function KitPart(frame, part, kit)
    local St = S.Style
    if type(St) ~= "table" or not St.Apply then return nil end
    local ok, art = pcall(St.Apply, frame, part, kit)
    if ok and art then return art end
    return nil
end

local function SetFont(fs, layout, kit, size)
    if S.Render and S.Render.KitFont then
        if pcall(S.Render.KitFont, fs, layout, kit, size, "OUTLINE", FONT) then return end
    end
    if not fs:SetFont(FONT, size, "OUTLINE") then fs:SetFont("Fonts\\FRIZQT__.TTF", size, "OUTLINE") end
end

-- The flat square behind the icon: shown without a kit; with a kit only for special states
-- (equipped item, pet autocast) as a thin coloured ring.
local function Border(b, r, g, bl, a, special)
    if b.sUIteKitted and not special then
        b.sUIteBorder:SetColorTexture(0, 0, 0, 0)
    else
        b.sUIteBorder:SetColorTexture(r, g, bl, a)
    end
end

---------------------------------------------------------------------------
-- Slot icons (contract 0.6 §3): the icon fills the kit slot's `inner` rectangle (exported in part
-- coordinates on the `slot` part), cropped (SetTexCoord 0.08-0.92) and masked with the slot's
-- `mask` when there is one. S.Style.PlaceSlotIcon does it when the style kit has it; otherwise
-- the rectangle is worked out here. Returns true when the icon was placed. (Also used by Bags.lua.)
---------------------------------------------------------------------------
function A.IconInsets(kit, w, h)
    local Y = S.Style
    if type(Y) == "table" and Y.SlotIconRect then
        local ok, l, t, r, b, exported = pcall(Y.SlotIconRect, kit, w, h)
        if ok and tonumber(l) and tonumber(t) and tonumber(r) and tonumber(b) then return l, t, r, b, exported end
    end
    local p = type(kit) == "table" and type(kit.parts) == "table" and kit.parts.slot or nil
    local i = p and p.inner
    local pw, ph = p and tonumber(p.w), p and tonumber(p.h)
    if type(i) == "table" and pw and ph and pw > 0 and ph > 0 then
        local x, y, iw, ih = tonumber(i.x or i[1]), tonumber(i.y or i[2]), tonumber(i.w or i[3]), tonumber(i.h or i[4])
        if x and y and iw and ih and iw > 0 and ih > 0 then
            return math.max(0, x / pw) * w, math.max(0, y / ph) * h,
                math.max(0, (pw - x - iw) / pw) * w, math.max(0, (ph - y - ih) / ph) * h, true
        end
    end
    return nil
end

function A.PlaceIcon(icon, button, kit, size, inset)
    if not kit then return false end
    local Y = S.Style
    if type(Y) == "table" and Y.PlaceSlotIcon then
        local ok = pcall(Y.PlaceSlotIcon, icon, button, kit)
        if ok then return true end
    end
    local l, t, r, b = A.IconInsets(kit, size, size)
    if not l then return false end
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT", button, "TOPLEFT", l, -t)
    icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -r, b)
    local p = kit.parts and kit.parts.slot
    if p and type(p.mask) == "string" and button.CreateMaskTexture and icon.AddMaskTexture then
        pcall(function()
            local m = button:CreateMaskTexture()
            m:SetTexture(p.mask, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            m:SetAllPoints(button)
            icon:AddMaskTexture(m)
        end)
    end
    return true
end

---------------------------------------------------------------------------
-- One button
---------------------------------------------------------------------------
local count = 0

local function MakeButton(holder, size, secure, layout)
    count = count + 1
    local name = "sUIteActionButton" .. count
    local b
    if secure then
        local ok, made = pcall(CreateFrame, "CheckButton", name, holder, "SecureActionButtonTemplate")
        if ok and made then b = made end
    end
    if not b then b = CreateFrame("CheckButton", name, holder) end
    b:SetSize(size, size)
    if b.RegisterForClicks then b:RegisterForClicks("AnyUp") end   -- (A.SetupClicks sets the real choice)

    local kit = KitFor(layout)
    local inset = math.max(1, math.floor(size / 24 + 0.5))
    if kit then
        -- the kit's slot lies under the button's own textures (one frame level lower)
        local art = KitPart(b, "slot", kit)
        if art then
            b.sUIteKitted = true
            b.sUIteSlotArt = art
            if art.SetFrameLevel then
                pcall(art.SetFrameLevel, art, math.max(0, b:GetFrameLevel() - 1))
            elseif art.SetDrawLayer then
                pcall(art.SetDrawLayer, art, "BACKGROUND", -8)
            end
            inset = math.max(inset, math.floor(size * 0.08 + 0.5))
        end
    end
    local border = b:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    b.sUIteBorder = border
    Border(b, 0, 0, 0, 0.75)
    local icon = b:CreateTexture(nil, "ARTWORK")
    -- the icon is scaled into the kit slot's inner rectangle (no overlay faking a clipped icon)
    if not A.PlaceIcon(icon, b, kit, size, inset) then
        icon:SetPoint("TOPLEFT", b, "TOPLEFT", inset, -inset)
        icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -inset, inset)
    end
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

    -- the kit's outline over the icon and the cooldown swipe
    if kit and b.sUIteKitted then
        local edge = CreateFrame("Frame", nil, b)
        edge:SetAllPoints(b)
        edge:SetFrameLevel(b:GetFrameLevel() + 2)
        b.sUIteSlotBorder = KitPart(edge, "slot.border", kit)
    end

    -- texts sit above the cooldown swipe
    local over = CreateFrame("Frame", nil, b)
    over:SetAllPoints(b)
    over:SetFrameLevel(b:GetFrameLevel() + 3)
    local fsize = math.max(7, math.floor(size * 0.3 + 0.5))
    local hotkey = over:CreateFontString(nil, "OVERLAY")
    SetFont(hotkey, layout, kit, fsize)
    hotkey:SetPoint("TOPRIGHT", b, "TOPRIGHT", -inset, -inset)
    hotkey:SetJustifyH("RIGHT")
    hotkey:SetTextColor(0.85, 0.85, 0.85, 1)
    b.sUIteHotKey = hotkey
    local cnt = over:CreateFontString(nil, "OVERLAY")
    SetFont(cnt, layout, kit, fsize + 1)
    cnt:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -inset, inset)
    cnt:SetJustifyH("RIGHT")
    b.sUIteCount = cnt
    local macro = over:CreateFontString(nil, "OVERLAY")
    SetFont(macro, layout, kit, math.max(7, fsize - 1))
    macro:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", inset, inset)
    macro:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -inset, inset)
    macro:SetJustifyH("CENTER")
    if macro.SetWordWrap then macro:SetWordWrap(false) end
    b.sUIteMacro = macro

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

-- A boolean setting (S.Config), or `default` without one.
local function Setting(key, default)
    if S.Config and S.Config.Get then
        local ok, v = pcall(S.Config.Get, key)
        if ok and v ~= nil then return v end
    end
    return default
end

-- Is something being dragged that could go on a button (spell, item, macro...)?
local function Dragging()
    if not GetCursorInfo then return false end
    local ok, what = pcall(GetCursorInfo)
    return ok and type(what) ~= "nil"
end

local function UpdateActionButton(b, slot)
    b.sUIteSlotNow = slot
    local tex = GetActionTexture and GetActionTexture(slot)
    if type(tex) ~= "nil" then
        b.sUIteIcon:SetTexture(tex)
        b.sUIteIcon:Show()
        Border(b, 0, 0, 0, 0.8)
    else
        b.sUIteIcon:Hide()
        Border(b, 0, 0, 0, 0.45)
    end
    -- empty buttons: shown with actionbars.showgrid, or while something is dragged (alpha only:
    -- the buttons are secure and may not be hidden in combat)
    b:SetAlpha((type(tex) ~= "nil" or Setting("actionbars.showgrid", false) or Dragging()) and 1 or 0)
    local macroName = ""
    if type(tex) ~= "nil" and Setting("actionbars.macronames", false) and GetActionText then
        local ok, t = pcall(GetActionText, slot)
        if ok and type(t) == "string" then macroName = t end
    end
    if b.sUIteMacro and not pcall(b.sUIteMacro.SetText, b.sUIteMacro, macroName) then b.sUIteMacro:SetText("") end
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
        if IsEquippedAction and IsEquippedAction(slot) then Border(b, 0.1, 0.7, 0.2, 0.9, true) end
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
    Border(b, allowed and 0.55 or 0, allowed and 0.45 or 0, 0, name and 0.8 or 0.45, allowed and true or false)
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
    local show = Setting("actionbars.hotkeys", true)
    for i, b in ipairs(buttons) do
        local keys = show and KeysFor(def, i) or {}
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
    PLAYER_TARGET_CHANGED = true, ACTIONBAR_SHOWGRID = true, ACTIONBAR_HIDEGRID = true, UPDATE_MACROS = true,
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
        local b = MakeButton(hdr, size, true, layout)
        b:SetPoint("TOPLEFT", hdr, "TOPLEFT", cells[i].x, -cells[i].y)
        b.sUIteIndex = i
        if def.pet then
            b:SetAttribute("type", "pet")
            b:SetAttribute("action", i)
            A.SetupClicks(b, "pet")
        elseif def.stance then
            b:SetAttribute("type", "spell")
            A.SetupClicks(b, "spell")
        else
            A.SetupClicks(b, "action")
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
        -- shown only while there is a pet with an action bar (secure driver: works in combat)
        A.PetDriver(hdr, true)
        A.petHeaders[#A.petHeaders + 1] = hdr
        -- a parent that is only a pet bar takes no space at all without a pet
        local parent = lf:GetParent()
        if parent and A.OnlyKind(ctx and ctx.parentDef, "pet") then
            lf.sUIteActivate = function(on) A.PetDriver(parent, on) end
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
    A.bars[#A.bars + 1] = lf
    -- the bar's keys press these buttons while the layer is in use
    lf.sUIteBind = function(on) A.Bind(lf, on) end
end

-- Override bindings for the bar's keys (out of combat only). A bar another design provides
-- (the per-widget choice, S.BarChosen) takes no keys and is hidden (A.ApplyCollapse).
function A.Bind(lf, on)
    if not (SetOverrideBindingClick and ClearOverrideBindings) or InCombatLockdown() then return end
    local f = lf.GetParent and lf:GetParent()
    local layout = f and rawget(f, "sUIteLayout")
    if layout and lf.sUIteBar and S.BarChosen and not S.BarChosen(layout, lf.sUIteBar) then
        lf.sUIteUnchosen = true
        on = false
    else
        lf.sUIteUnchosen = nil
    end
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

---------------------------------------------------------------------------
-- Pet bar and stance bar visibility, layer `collapse` (contract 0.6 §5/§6)
---------------------------------------------------------------------------
local PET_DRIVER = "[@pet,exists] show; hide"
local petWanted = setmetatable({}, { __mode = "k" })   -- frame -> true while it follows the pet

-- Has the player a pet with an action bar? (PetHasActionBar when the client has it.)
function A.HasPetBar()
    if not (UnitExists and UnitExists("pet")) then return false end
    if PetHasActionBar then
        local ok, v = pcall(PetHasActionBar)
        if ok and not v then return false end
    end
    return true
end

-- A frame shown only while there is a pet with an action bar: a secure state driver (so it
-- also shows in combat when a pet is summoned); a pet without an action bar hides it out of
-- combat. on = false: the frame no longer follows the pet (its parent was turned off).
function A.PetDriver(frame, on)
    if not frame then return end
    petWanted[frame] = on and true or nil
    if InCombatLockdown() then A.petPending = true return end
    if not on then
        if UnregisterStateDriver then pcall(UnregisterStateDriver, frame, "visibility") end
        return
    end
    local noBar = UnitExists and UnitExists("pet") and not A.HasPetBar()
    if RegisterStateDriver and not noBar then
        pcall(RegisterStateDriver, frame, "visibility", PET_DRIVER)
    else
        if UnregisterStateDriver then pcall(UnregisterStateDriver, frame, "visibility") end
        frame:SetShown(A.HasPetBar())
    end
end

function A.RefreshPetDrivers()
    if InCombatLockdown() then A.petPending = true return end
    A.petPending = false
    for frame in pairs(petWanted) do A.PetDriver(frame, true) end
end

-- Is every functional layer of parent definition p an action bar of this kind ("pet"/"stance")?
function A.OnlyKind(p, kind)
    if type(p) ~= "table" or type(p.layers) ~= "table" then return false end
    local index, found = 0, false
    for _, l in ipairs(p.layers) do
        local k = tostring(l.kind or "shape"):lower()
        if k == "actionbar" then
            index = index + 1
            if A.ResolveBar(l, index) ~= kind then return false end
            found = true
        elseif k ~= "shape" and k ~= "text" then
            return false
        end
    end
    return found
end

local function NumForms()
    if not GetNumShapeshiftForms then return 0 end
    local ok, n = pcall(GetNumShapeshiftForms)
    return ok and tonumber(n) or 0
end

-- Does an action bar layer have nothing on it (setting `collapse = "empty"`)?
local function LayerEmpty(lf)
    local bar = lf.sUIteBar
    if bar == nil then return false end
    if bar == "pet" then return not A.HasPetBar() end
    if bar == "stance" then return NumForms() == 0 end
    if Setting("actionbars.showgrid", false) then return false end
    for i, _ in ipairs(lf.sUIteActionButtons or {}) do
        local slot = A.Slot(bar, lf.sUIteBarHeader, i)
        if GetActionTexture and type(GetActionTexture(slot)) ~= "nil" then return false end
    end
    return true
end

-- Is this layer removed right now (its `collapse` condition holds)?
function A.Collapsed(lf)
    local l = lf.sUIteLayerDef
    local c = type(l) == "table" and tostring(l.collapse or "none"):lower() or "none"
    if c == "none" or c == "" then return false end
    if lf.sUIteUnchosen then return true end   -- (a bar another design provides)
    if c == "nostance" then return NumForms() == 0 end
    if c == "nopet" then return not A.HasPetBar() end
    if c == "empty" then return LayerEmpty(lf) end
    return false
end

-- One parent: collapsed layers hidden; every layer whose top is at or below a collapsed layer's
-- bottom moves up by that layer's height plus the gap to the next layer below it; shapes that
-- span a collapsed layer (backgrounds) shrink by as much; the parent shrinks by the total.
-- Out of combat only (unit frames are secure).
function A.CollapseParent(f)
    local p = f.sUIteDef
    if type(p) ~= "table" or f.sUIteSkin or f.sUIteSettings then return end
    local lfs = f.sUIteLayerFrames or {}
    local any = false
    for _, lf in ipairs(lfs) do
        local l = lf.sUIteLayerDef
        if lf.sUIteUnchosen or lf.sUIteCollapsed or (type(l) == "table" and l.collapse and l.collapse ~= "none") then any = true end
    end
    -- a parent that is only a stance bar: shown only with forms / stances / stealth
    if A.OnlyKind(p, "stance") then
        if f.sUIteOn and not S.unlocked then f:SetShown(NumForms() > 0) end
    end
    if not any then return end
    local gone = {}
    for _, lf in ipairs(lfs) do
        if A.Collapsed(lf) then gone[#gone + 1] = lf end
    end
    -- how much each collapsed layer takes away
    local cuts = {}
    for _, c in ipairs(gone) do
        local l = c.sUIteLayerDef
        local top, bottom = tonumber(l.y) or 0, (tonumber(l.y) or 0) + (tonumber(l.h) or 0)
        local gap
        for _, lf in ipairs(lfs) do
            local o = lf.sUIteLayerDef
            local isGone = false
            for _, g in ipairs(gone) do if g == lf then isGone = true end end
            if not isGone and type(o) == "table" and (tonumber(o.y) or 0) >= bottom then
                local d = (tonumber(o.y) or 0) - bottom
                if not gap or d < gap then gap = d end
            end
        end
        cuts[#cuts + 1] = { top = top, bottom = bottom, amount = (bottom - top) + (gap or 0) }
    end
    local total = 0
    for _, c in ipairs(cuts) do total = total + c.amount end
    for _, lf in ipairs(lfs) do
        local l = lf.sUIteLayerDef
        if type(l) == "table" then
            local isGone = false
            for _, g in ipairs(gone) do if g == lf then isGone = true end end
            local y, h = tonumber(l.y) or 0, tonumber(l.h) or tonumber(p.h) or 0
            local shift, shrink = 0, 0
            for _, c in ipairs(cuts) do
                if y >= c.bottom then shift = shift + c.amount
                elseif y <= c.top and y + h >= c.bottom and not isGone then shrink = shrink + c.amount end
            end
            local kind = tostring(l.kind or "shape"):lower()
            if kind ~= "shape" then shrink = 0 end
            if isGone then
                if lf:IsShown() then lf:Hide() end
                lf.sUIteCollapsed = true
            else
                if lf.sUIteCollapsed or lf.sUIteUnchosenHidden then
                    lf.sUIteCollapsed = nil
                    if not (l.hidden or lf.sUIteDisabled or lf.sUIteUnchosen) then lf:Show() end
                end
                if shift ~= (lf.sUIteShift or 0) or shrink ~= (lf.sUIteShrink or 0) then
                    lf.sUIteShift, lf.sUIteShrink = shift, shrink
                    lf:ClearAllPoints()
                    lf:SetPoint("TOPLEFT", f, "TOPLEFT", tonumber(l.x) or 0, -(y - shift))
                    lf:SetSize(tonumber(l.w) or tonumber(p.w) or 1, math.max(1, h - shrink))
                end
            end
        end
    end
    f.sUIteCollapse = total
    f:SetHeight(math.max(1, (tonumber(p.h) or 100) - total))
    -- every layer collapsed (a pet bar without a pet): the parent takes no space
    local all = #gone > 0 and #gone == #lfs and not A.OnlyKind(p, "pet")
    if f.sUIteOn and not S.unlocked and all then
        if f:IsShown() then f:Hide(); f.sUIteHiddenByCollapse = true end
    elseif f.sUIteHiddenByCollapse then
        f.sUIteHiddenByCollapse = nil
        if f.sUIteOn and not f.sUIteWatched then f:Show() end
    end
end

-- Bars another design provides are hidden; then every parent in use collapses what it must.
function A.ApplyCollapse()
    if InCombatLockdown() then A.collapsePending = true return end
    A.collapsePending = false
    for _, layout in ipairs(S.layouts or {}) do
        for _, f in ipairs(layout.frames or {}) do
            if f.sUIteOn then
                for _, lf in ipairs(f.sUIteLayerFrames or {}) do
                    if lf.sUIteBar ~= nil and layout and S.BarChosen then
                        local chosen = S.BarChosen(layout, lf.sUIteBar)
                        lf.sUIteUnchosen = (not chosen) or nil
                        if not chosen and lf:IsShown() then
                            lf:Hide()
                            lf.sUIteUnchosenHidden = true
                        elseif chosen and lf.sUIteUnchosenHidden then
                            lf.sUIteUnchosenHidden = nil
                            local l = lf.sUIteLayerDef or {}
                            if not (l.hidden or lf.sUIteDisabled) then lf:Show() end
                        end
                    end
                end
                local ok, err = pcall(A.CollapseParent, f)
                if not ok then S.Debug("Collapse: " .. tostring(err)) end
            end
        end
    end
end

local collapseEvents = CreateFrame("Frame")
for _, e in ipairs({ "UPDATE_SHAPESHIFT_FORMS", "SPELLS_CHANGED", "PLAYER_LEVEL_UP", "UNIT_PET", "PET_BAR_UPDATE",
                     "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "ACTIONBAR_SLOT_CHANGED" }) do
    pcall(collapseEvents.RegisterEvent, collapseEvents, e)
end
local collapseQueued = false
collapseEvents:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_PET" and unit ~= "player" then return end
    if not S.built then return end
    if event == "PET_BAR_UPDATE" or event == "UNIT_PET" or (event == "PLAYER_REGEN_ENABLED" and A.petPending) then
        A.RefreshPetDrivers()
    end
    if InCombatLockdown() then A.collapsePending = true return end
    if event == "PLAYER_REGEN_ENABLED" and not A.collapsePending then return end
    -- several of these come at once: work once, a moment later
    if collapseQueued then return end
    collapseQueued = true
    S.After(0.1, function()
        collapseQueued = false
        pcall(A.ApplyCollapse)
    end)
end)

-- Settings: every bar built follows them.
local function RefreshBars()
    for _, lf in ipairs(A.bars) do
        if lf.sUIteBarWidget then S.Bindings.Update(lf.sUIteBarWidget) end
    end
end
A.RefreshBars = RefreshBars

-- actionbars.activation: every button fires again as chosen (out of combat: Config waits for that).
function A.ApplyActivation(mode)
    mode = mode or A.Activation()
    for _, lf in ipairs(A.bars) do
        for _, b in ipairs(lf.sUIteActionButtons or {}) do
            if b.sUIteClickKind then A.SetupClicks(b, b.sUIteClickKind, mode) end
        end
    end
    A.ApplyCVar(mode)
end

if S.Config and S.Config.OnChange then
    S.Config.OnChange("actionbars.activation", function(v) A.ApplyActivation(v) end)
    S.Config.OnChange("actionbars.showgrid", RefreshBars)
    S.Config.OnChange("actionbars.hotkeys", RefreshBars)
    S.Config.OnChange("actionbars.macronames", RefreshBars)
end

-- Key bindings changed: bars in use take the new keys.
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("UPDATE_BINDINGS")
watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        -- a choice the player made applies to the game's own buttons too (the CVar is per account)
        if S.Config and S.Config.IsSet and S.Config.IsSet("actionbars.activation") then A.ApplyCVar() end
        return
    end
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
