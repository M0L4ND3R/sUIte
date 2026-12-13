-- sUIte: "flags" for the one-bag: the built-in rules that put every item in a logical
-- section (New items, Junk, Equipment, Food & Drink, Cloth, Herbs, Keys...), the sort
-- orders, the search filter and virtual stacks (all stacks of one item on one slot).
-- Pure functions over the item tables made by BagsData.lua (no frames here).

local S = sUIte
local B = S.Bags or {}
S.Bags = B
local F = {}
B.Flags = F

-- Display order (the default of bags.sectionorder) and labels.
F.LIST = {
    { key = "new", label = "New items" },
    { key = "junk", label = "Junk" },
    { key = "equipment", label = "Equipment" },
    { key = "sets", label = "Equipment sets" },
    { key = "food", label = "Food & Drink" },
    { key = "potions", label = "Potions, Elixirs & Flasks" },
    { key = "bandages", label = "Bandages" },
    { key = "scrolls", label = "Scrolls" },
    { key = "buffs", label = "Buff items" },
    { key = "quest", label = "Quest items" },
    { key = "cloth", label = "Cloth" },
    { key = "leather", label = "Leather" },
    { key = "metal", label = "Metal & Stone" },
    { key = "herbs", label = "Herbs" },
    { key = "enchanting", label = "Enchanting" },
    { key = "gems", label = "Gems" },
    { key = "engineering", label = "Engineering parts" },
    { key = "cooking", label = "Cooking" },
    { key = "elemental", label = "Elemental" },
    { key = "reagents", label = "Reagents" },
    { key = "recipes", label = "Recipes" },
    { key = "ammo", label = "Ammo" },
    { key = "classreagents", label = "Soul shards & class reagents" },
    { key = "keys", label = "Keys" },
    { key = "hearth", label = "Hearthstone & toys" },
    { key = "mounts", label = "Mounts & pets" },
    { key = "containers", label = "Containers" },
    { key = "currency", label = "Currency tokens" },
    { key = "misc", label = "Miscellaneous" },
}
F.LABEL = {}
for _, f in ipairs(F.LIST) do F.LABEL[f.key] = f.label end
F.LABEL.empty = "Empty slots"
F.LABEL.all = "Items"

-- item class ids (Enum.ItemClass)
local CONSUMABLE, CONTAINER, WEAPON, GEM, ARMOR, REAGENT, PROJECTILE, TRADEGOODS, ITEMENH, RECIPE, MONEY, QUIVER,
    QUEST, KEY, MISC, BATTLEPET = 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 15, 17

local HEARTH_IDS = {}
for _, id in ipairs({ 6948, 64488, 54452, 93672, 110560, 140192, 142542, 162973, 163045, 165669, 165670, 165802, 166746,
    166747, 168907, 172179, 180290, 182773, 183716, 184353, 184871, 188952, 190196, 190237, 193588, 200630, 206195,
    208704, 209035, 212337, 228940, 18984, 18986, 37863, 44315, 44314, 52251, 46874, 63206, 63207, 63352, 63353,
    65360, 65274, 128353, 141605 }) do HEARTH_IDS[id] = true end
F.HEARTH_IDS = HEARTH_IDS

local CLASS_REAGENT_IDS = {}
for _, id in ipairs({ 6265, 17020, 17026, 17028, 17029, 17030, 17031, 17032, 17033, 17034, 17035, 17036, 17037, 17038,
    17056, 17057, 17058, 21177, 5565, 16583, 5175, 5176, 5177, 5178, 5140, 5530, 2928, 8924, 2930, 8923, 5173, 3371,
    8925, 18256, 22147, 22148, 44605, 44614, 44615, 37201, 21991, 23768 }) do CLASS_REAGENT_IDS[id] = true end
F.CLASS_REAGENT_IDS = CLASS_REAGENT_IDS

local band = function(a, b) return B.Data and B.Data.band(a, b) or 0 end

local function IsEquipment(it)
    if it.classID == WEAPON or it.classID == ARMOR then
        local loc = it.equipLoc
        if loc == nil or loc == "" or loc == "INVTYPE_NON_EQUIP" or loc == "INVTYPE_NON_EQUIP_IGNORE" then
            return it.classID == WEAPON
        end
        return true
    end
    return false
end
F.IsEquipment = IsEquipment

local function IsToy(id)
    local T = _G.C_ToyBox
    if id and T and T.GetToyInfo then
        local ok, toyID = pcall(T.GetToyInfo, id)
        if ok and toyID then return true end
    end
    return false
end

-- Every flag this item matches, in precedence order (the first one that is on wins).
function F.Candidates(it, ctx)
    ctx = ctx or {}
    local list = {}
    local function add(k) list[#list + 1] = k end
    local class, sub, fam = it.classID, it.subClassID, tonumber(it.family) or 0
    if it.isNew then add("new") end
    if it.quality == 0 then add("junk") end
    if ctx.setIDs and it.id and ctx.setIDs[it.id] then add("sets") end
    if class == QUEST or it.quest then add("quest") end
    if it.id and (HEARTH_IDS[it.id] or IsToy(it.id)) then add("hearth") end
    if class == KEY or band(fam, 256) ~= 0 then add("keys") end
    if class == PROJECTILE then add("ammo") end
    if (it.id and CLASS_REAGENT_IDS[it.id]) or class == REAGENT or (class == MISC and sub == 1) or band(fam, 4) ~= 0 then
        add("classreagents")
    end
    if class == CONTAINER or class == QUIVER then add("containers") end
    if class == RECIPE then add("recipes") end
    if class == MONEY or band(fam, 8192) ~= 0 then add("currency") end
    if (class == MISC and (sub == 2 or sub == 5)) or class == BATTLEPET then add("mounts") end
    if IsEquipment(it) then add("equipment") end
    if class == CONSUMABLE then
        if sub == 5 then add("food")
        elseif sub == 1 or sub == 2 or sub == 3 then add("potions")
        elseif sub == 7 then add("bandages")
        elseif sub == 4 then add("scrolls")
        else add("buffs") end
    elseif class == ITEMENH then
        add("buffs")
    end
    if class == GEM then add("gems") end
    if class == TRADEGOODS then
        if sub == 5 then add("cloth")
        elseif sub == 6 then add("leather")
        elseif sub == 7 then add("metal")
        elseif sub == 8 then add("cooking")
        elseif sub == 9 then add("herbs")
        elseif sub == 10 then add("elemental")
        elseif sub == 12 then add("enchanting")
        elseif sub == 4 then add("gems")
        elseif sub == 1 or sub == 2 or sub == 3 then add("engineering")
        end
        add("reagents")
    end
    -- bag families as a last hint (items whose class says nothing more)
    if band(fam, 32) ~= 0 then add("herbs") end
    if band(fam, 64) ~= 0 then add("enchanting") end
    if band(fam, 1024) ~= 0 then add("metal") end
    if band(fam, 512) ~= 0 then add("gems") end
    if band(fam, 128) ~= 0 then add("engineering") end
    if band(fam, 8) ~= 0 then add("leather") end
    if band(fam, 65536) ~= 0 or band(fam, 32768) ~= 0 then add("cooking") end
    if it.reagent then add("reagents") end
    add("misc")
    return list
end

-- The flag (section) of an item. ctx.off = set of flags turned off.
function F.Classify(it, ctx)
    local off = ctx and ctx.off or {}
    for _, k in ipairs(F.Candidates(it, ctx)) do
        if not off[k] then return k end
    end
    return "misc"
end

-- "new,junk,-sets,equipment" -> order (every flag, user order first), off set
function F.ParseOrder(str)
    local order, off, seen = {}, {}, {}
    if type(str) == "string" then
        for token in str:gmatch("[^,]+") do
            token = token:gsub("^%s+", ""):gsub("%s+$", "")
            local disabled = token:sub(1, 1) == "-"
            if disabled then token = token:sub(2) end
            token = token:lower()
            if F.LABEL[token] and token ~= "empty" and token ~= "all" and not seen[token] then
                seen[token] = true
                order[#order + 1] = token
                if disabled then off[token] = true end
            end
        end
    end
    for _, f in ipairs(F.LIST) do
        if not seen[f.key] then order[#order + 1] = f.key end
    end
    return order, off
end

function F.FormatOrder(order, off)
    local parts = {}
    for _, k in ipairs(order) do parts[#parts + 1] = (off and off[k]) and ("-" .. k) or k end
    return table.concat(parts, ",")
end

---------------------------------------------------------------------------
-- Sorting (bags.sort). Entries are { item = primary item, count = total, ... }.
---------------------------------------------------------------------------
F.SORTS = {
    { value = "az", label = "A-Z" }, { value = "za", label = "Z-A" },
    { value = "most", label = "Most items" }, { value = "least", label = "Least items" },
    { value = "quality", label = "Quality" }, { value = "ilvl", label = "Item level" },
    { value = "type", label = "Type" }, { value = "recent", label = "Newest first" },
}

local function Base(a, b)
    local an, bn = a.item.name or "", b.item.name or ""
    if an ~= bn then return an < bn end
    local ai, bi = a.item.id or 0, b.item.id or 0
    if ai ~= bi then return ai < bi end
    if (a.item.bag or 0) ~= (b.item.bag or 0) then return (a.item.bag or 0) < (b.item.bag or 0) end
    return (a.item.slot or 0) < (b.item.slot or 0)
end

local function Num(v) return tonumber(v) or 0 end

local COMPARE = {
    az = Base,
    za = function(a, b)
        local an, bn = a.item.name or "", b.item.name or ""
        if an ~= bn then return an > bn end
        return Base(a, b)
    end,
    most = function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return Base(a, b)
    end,
    least = function(a, b)
        if a.count ~= b.count then return a.count < b.count end
        return Base(a, b)
    end,
    quality = function(a, b)
        local aq, bq = Num(a.item.quality), Num(b.item.quality)
        if aq ~= bq then return aq > bq end
        return Base(a, b)
    end,
    ilvl = function(a, b)
        local al = IsEquipment(a.item) and Num(a.item.ilvl) or 0
        local bl = IsEquipment(b.item) and Num(b.item.ilvl) or 0
        if al ~= bl then return al > bl end
        local aq, bq = Num(a.item.quality), Num(b.item.quality)
        if aq ~= bq then return aq > bq end
        return Base(a, b)
    end,
    type = function(a, b)
        local ac, bc = Num(a.item.classID), Num(b.item.classID)
        if ac ~= bc then return ac < bc end
        local as, bs = Num(a.item.subClassID), Num(b.item.subClassID)
        if as ~= bs then return as < bs end
        local al, bl = tostring(a.item.equipLoc or ""), tostring(b.item.equipLoc or "")
        if al ~= bl then return al < bl end
        local aq, bq = Num(a.item.quality), Num(b.item.quality)
        if aq ~= bq then return aq > bq end
        return Base(a, b)
    end,
    recent = function(a, b)
        local an, bn = a.isNew and 1 or 0, b.isNew and 1 or 0
        if an ~= bn then return an > bn end
        local at, bt = Num(a.seenAt), Num(b.seenAt)
        if at ~= bt then return at > bt end
        return Base(a, b)
    end,
}

function F.Sort(entries, mode)
    table.sort(entries, COMPARE[mode] or COMPARE.type)
    return entries
end

---------------------------------------------------------------------------
-- Search: name, item type / subtype, equip slot, flag label ("cloth", "junk", "new")
---------------------------------------------------------------------------
function F.Matches(it, query, flag)
    if type(query) ~= "string" or query == "" then return true end
    local q = query:lower()
    local function has(s) return type(s) == "string" and s ~= "" and s:lower():find(q, 1, true) ~= nil end
    if has(it.name) or has(it.itemType) or has(it.itemSubType) then return true end
    if it.equipLoc and it.equipLoc ~= "" and has(_G[it.equipLoc]) then return true end
    local f = flag or it.flag
    if f and (has(F.LABEL[f]) or has(f)) then return true end
    return false
end

---------------------------------------------------------------------------
-- Virtual stacks: all stacks of one stackable item become one entry whose primary
-- (the slot that is shown and acted on) is the largest stack.
---------------------------------------------------------------------------
function F.Group(items, virtual)
    local entries, byKey = {}, {}
    for _, it in ipairs(items) do
        local stackable = virtual and it.id and (tonumber(it.maxStack) or 0) > 1
        local key = stackable and ((it.readonly and "r" or "l") .. it.id) or nil
        local e = key and byKey[key]
        if e then
            e.members[#e.members + 1] = it
            e.count = e.count + (it.count or 1)
            local p = e.item
            if (it.count or 1) > (p.count or 1) then e.item = it end
            if it.isNew then e.isNew = true end
            if Num(it.seenAt) > Num(e.seenAt) then e.seenAt = it.seenAt end
        else
            e = { item = it, members = { it }, count = it.count or 1, isNew = it.isNew, seenAt = it.seenAt }
            entries[#entries + 1] = e
            if key then byKey[key] = e end
        end
    end
    for _, e in ipairs(entries) do
        e.flag = e.item.flag
        if e.isNew then
            for _, m in ipairs(e.members) do if m.flag == "new" then e.flag = "new" end end
        end
    end
    return entries
end

---------------------------------------------------------------------------
-- Everything a view shows: sections (in order) of entries, empty slots last.
-- containers: list of container tables (BagsData). o: {
--   virtual, sections, sort, query, order, off, setIDs, filter = fn(item) -> bool, bagFilter = bag or nil }
-- Returns sections = { { key, label, entries }, ... }, stats = { total, free, used, shown }
---------------------------------------------------------------------------
function F.Build(containers, o)
    o = o or {}
    local items, empties, emptyList = {}, {}, {}
    local stats = { total = 0, free = 0, used = 0, shown = 0 }
    local ctx = { off = o.off or {}, setIDs = o.setIDs }
    for ci, c in ipairs(containers) do
        local counts = not o.bagFilter or o.bagFilter == c.bag
        if counts then stats.total = stats.total + (c.size or 0) end
        for slot = 1, (c.size or 0) do
            local it = c.slots[slot]
            if counts then
                if it then
                    it.bag, it.slot, it.ctype, it.order = c.bag, slot, c.type, ci * 1000 + slot
                    if c.readonly then it.readonly = true end
                    it.flag = F.Classify(it, ctx)
                    if (not o.filter or o.filter(it)) and F.Matches(it, o.query) then items[#items + 1] = it end
                else
                    stats.free = stats.free + 1
                    local e = empties[c.type]
                    if not e then
                        e = { empty = true, ctype = c.type, count = 0, item = { bag = c.bag, slot = slot, name = "",
                            readonly = c.readonly, ctype = c.type }, members = {} }
                        empties[c.type] = e
                        emptyList[#emptyList + 1] = e
                    end
                    e.count = e.count + 1
                end
            end
        end
    end
    stats.used = stats.total - stats.free
    local entries = F.Group(items, o.virtual)
    stats.shown = #entries
    local sections = {}
    if o.sections then
        local byFlag = {}
        for _, e in ipairs(entries) do
            local f = e.flag or "misc"
            byFlag[f] = byFlag[f] or {}
            table.insert(byFlag[f], e)
        end
        local order = o.order or F.ParseOrder("")
        for _, k in ipairs(order) do
            if byFlag[k] and #byFlag[k] > 0 then
                sections[#sections + 1] = { key = k, label = F.LABEL[k] or k, entries = F.Sort(byFlag[k], o.sort) }
                byFlag[k] = nil
            end
        end
        for k, list in pairs(byFlag) do   -- (flags missing from the order)
            sections[#sections + 1] = { key = k, label = F.LABEL[k] or k, entries = F.Sort(list, o.sort) }
        end
    elseif #entries > 0 then
        sections[1] = { key = "all", label = F.LABEL.all, entries = F.Sort(entries, o.sort) }
    end
    -- empty slots: one per bag type, with the free count (not while searching)
    if #emptyList > 0 and (o.query == nil or o.query == "") and not o.noEmpty then
        local rank = {}
        for i, t in ipairs(B.Data and B.Data.TYPE_ORDER or {}) do rank[t] = i end
        table.sort(emptyList, function(a, b)
            local ra, rb = rank[a.ctype] or 99, rank[b.ctype] or 99
            if ra ~= rb then return ra < rb end
            return tostring(a.ctype) < tostring(b.ctype)
        end)
        if o.sections then
            sections[#sections + 1] = { key = "empty", label = F.LABEL.empty, entries = emptyList }
        elseif sections[1] then
            for _, e in ipairs(emptyList) do table.insert(sections[1].entries, e) end
        else
            sections[1] = { key = "all", label = F.LABEL.all, entries = emptyList }
        end
    end
    return sections, stats
end
