-- EasiiLoot – BiS-Listen
--
-- Die Listen stehen fertig im Addon (BiSData.lua) und kommen mit jedem Update neu:
-- DD- und Tank-Specs mit SimulationCraft gesimmt, Heiler aus öffentlichen Guides zusammengestellt.
-- Wie sie entstehen, steht in docs/BIS.md. Fundort und Slot kommen aus dem Spiel.
local ADDON_NAME, ns = ...
local EL = ns.EL
local L = ns.L

-- Die drei Listen je Spec
EL.BIS_VIEWS = {
    { key = "overall",    label = "BIS_VIEW_OVERALL" },
    { key = "mythicplus", label = "BIS_VIEW_MPLUS" },
    { key = "raid",       label = "BIS_VIEW_RAID" },
}
EL.BIS_STAR = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:13:13:0:0|t"

-- BIS = bestes Item, ALT = fast gleich gut bzw. von einem anderen Guide empfohlen,
-- CATALYST = wird erst am Katalysator zum BiS-Setteil
local TIER_ALT, TIER_BIS, TIER_CATALYST = 2, 3, 5
local MYTHIC_RAID, NORMAL_RAID = 16, 14
local MAX_TRIES = 10            -- so oft auf fehlende Journal-Daten warten

local CLASS_SPECS = {
    WARRIOR = { 71, 72, 73 }, PALADIN = { 65, 66, 70 }, HUNTER = { 253, 254, 255 },
    ROGUE = { 259, 260, 261 }, PRIEST = { 256, 257, 258 }, DEATHKNIGHT = { 250, 251, 252 },
    SHAMAN = { 262, 263, 264 }, MAGE = { 62, 63, 64 }, WARLOCK = { 265, 266, 267 },
    MONK = { 268, 269, 270 }, DRUID = { 102, 103, 104, 105 }, DEMONHUNTER = { 577, 581, 1480 },
    EVOKER = { 1467, 1468, 1473 },
}

-- INVTYPE -> Reihenfolge und Name (Globals des Clients, also schon übersetzt)
local SLOTS = {
    INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CLOAK = 4,
    INVTYPE_CHEST = 5, INVTYPE_ROBE = 5, INVTYPE_WRIST = 6, INVTYPE_HAND = 7, INVTYPE_WAIST = 8,
    INVTYPE_LEGS = 9, INVTYPE_FEET = 10, INVTYPE_FINGER = 11, INVTYPE_TRINKET = 12,
    INVTYPE_2HWEAPON = 13, INVTYPE_WEAPON = 13, INVTYPE_WEAPONMAINHAND = 13,
    INVTYPE_RANGED = 13, INVTYPE_RANGEDRIGHT = 13,
    INVTYPE_WEAPONOFFHAND = 14, INVTYPE_SHIELD = 14, INVTYPE_HOLDABLE = 14,
}

------------------------------------------------------------------------
-- Spec
------------------------------------------------------------------------

function EL:GetSpecLabel(specId)
    if GetSpecializationInfoByID then
        local _, name, _, icon, _, _, className = GetSpecializationInfoByID(specId)
        if name then return className and (name .. " " .. className) or name, icon end
    end
    return "Spec " .. tostring(specId)
end

function EL:GetCurrentSpecId()
    local idx = GetSpecialization and GetSpecialization()
    return idx and GetSpecializationInfo and (GetSpecializationInfo(idx)) or nil
end

-- Specs der eigenen Klasse, aktuelle Spec zuerst
function EL:GetBiSSpecs()
    local list, cur = {}, self:GetCurrentSpecId()
    local class = UnitClass and select(2, UnitClass("player"))
    for _, specId in ipairs(CLASS_SPECS[class or ""] or {}) do list[#list + 1] = specId end
    table.sort(list, function(a, b)
        if (a == cur) ~= (b == cur) then return a == cur end
        return a < b
    end)
    return list
end

------------------------------------------------------------------------
-- Listen je Ansicht
------------------------------------------------------------------------

function EL:GetBiSViewLabel(view)
    for _, v in ipairs(EL.BIS_VIEWS) do if v.key == view then return L[v.label] end end
    return ""
end

-- Einstellung: Diese Liste zählt für Markierungen und Tooltips
function EL:GetBiSPreference()
    return self.db and self.db.ui.bisView or "overall"
end

local OLD_AFTER = 30 * 86400    -- ab dann weist der Reiter auf ein Update hin
local builtin                   -- [specId][view] = { updated, kind, items }

-- Eintrag in BiSData.lua: { Item, Itemstufe, Ausgangsitem für den Katalysator, Abstand, Werte bei Hergestelltem }
local function builtinLists()
    if builtin then return builtin end
    builtin = {}
    local data = type(ns.BISDATA) == "table" and ns.BISDATA or {}
    for specId, views in pairs(data.specs or {}) do
        builtin[specId] = {}
        for view, raw in pairs(views) do
            local items = {}
            for _, e in ipairs(raw) do
                items[#items + 1] = {
                    itemId = e[1], ilvl = (e[2] or 0) > 0 and e[2] or nil,
                    from = (e[3] or 0) > 0 and e[3] or nil,
                    tier = e[4] and TIER_ALT or TIER_BIS,
                    gap = e[4] and e[4] >= 0 and e[4] or nil,
                    stats = e[5],
                }
            end
            builtin[specId][view] = { updated = data.generated or 0, kind = raw.kind, items = items }
        end
    end
    return builtin
end

function EL:HasBiSDatabase() return next(builtinLists()) ~= nil end

function EL:IsBiSListOld(list) return time() - (list.updated or 0) > OLD_AFTER end

function EL:GetBiSList(specId, view)
    local own = specId and builtinLists()[specId]
    return own and own[view] or nil
end

-- Bevorzugte Liste; fehlt sie, die erste vorhandene. Rückgabe: Liste, Ansicht
function EL:GetPreferredBiSList(specId)
    local view = self:GetBiSPreference()
    local list = self:GetBiSList(specId, view)
    if list then return list, view end
    for _, v in ipairs(EL.BIS_VIEWS) do
        list = self:GetBiSList(specId, v.key)
        if list then return list, v.key end
    end
end

------------------------------------------------------------------------
-- Woher kommt das Item? (Sim-Daten, sonst Abenteuerhandbuch)
------------------------------------------------------------------------

local sourceMap, sourceComplete, sourceTries = nil, false, 0

-- Raids der neuesten Journal-Stufe
local function currentRaids()
    local ids = {}
    if not (EJ_GetNumTiers and EJ_SelectTier and EJ_GetInstanceByIndex) then return ids end
    if EncounterJournal and EncounterJournal:IsShown() then return ids end
    local old = EJ_GetCurrentTier and EJ_GetCurrentTier()
    pcall(function()
        EJ_SelectTier(EJ_GetNumTiers())
        for i = 1, 20 do
            local id = EJ_GetInstanceByIndex(i, true)
            if not id then break end
            ids[#ids + 1] = id
        end
    end)
    if old then pcall(EJ_SelectTier, old) end
    return ids
end

-- Rückgabe: map (evtl. leer), Zustand:
-- nil = vollständig, "loading" = Journal-Daten fehlen noch, "partial" = nicht (ganz) lesbar
local function getSourceMap()
    if sourceMap then return sourceMap, not sourceComplete and "partial" or nil end
    local dungeons, dungeonsDone = EL.BuildLootMap((EL.SeasonDungeons()))
    if not dungeons then return {}, "partial" end -- Journal offen oder nicht verfügbar
    local raidIds = currentRaids()
    local raids, raidsDone = {}, true
    if #raidIds > 0 then raids, raidsDone = EL.BuildLootMap(raidIds, { MYTHIC_RAID, NORMAL_RAID }) end
    local map = {}
    for id, src in pairs(raids or {}) do src.raid = true map[id] = src end
    for id, src in pairs(dungeons) do map[id] = map[id] or src end
    sourceTries = sourceTries + 1
    if (dungeonsDone and raidsDone) or sourceTries >= MAX_TRIES then
        -- Weltboss-Einträge haben auf diesen Schwierigkeiten keinen Loot, daher zählt "irgendein Raid"
        sourceMap, sourceComplete = map, dungeonsDone and next(raids or {}) ~= nil
        return map, not sourceComplete and "partial" or nil
    end
    return map, "loading"
end

-- Fundorte im Hintergrund laden, damit Tooltips nicht selbst das Journal lesen
local preloading = false
function EL:PreloadBiSSources()
    if sourceMap or preloading or not C_Timer then return end
    preloading = true
    local tries = 0
    local function step()
        tries = tries + 1
        local ok, _, state = pcall(getSourceMap)
        if ok and state == "loading" and tries < MAX_TRIES then return C_Timer.After(0.5, step) end
        preloading = false
    end
    C_Timer.After(0, step)
end

function EL:FormatSource(src)
    if not src then return nil end
    local where = self:GetInstanceName({ instanceId = src.instanceId, name = src.name })
    if src.raid and (src.encounterId or 0) > 0 then
        local boss = src.encounter
        if not boss and EJ_GetEncounterInfo then
            local ok, name = pcall(EJ_GetEncounterInfo, src.encounterId)
            boss = ok and name or nil
        end
        if boss then return boss .. " · " .. where end
    end
    return where
end

------------------------------------------------------------------------
-- Aufbereitete Liste
------------------------------------------------------------------------

local function instantInfo(itemId)
    if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
    local _, _, _, equipLoc = C_Item.GetItemInfoInstant(itemId)
    return equipLoc
end

local STAT_NAMES = { ["32"] = "ITEM_MOD_CRIT_RATING_SHORT", ["36"] = "ITEM_MOD_HASTE_RATING_SHORT",
    ["49"] = "ITEM_MOD_MASTERY_RATING_SHORT", ["40"] = "ITEM_MOD_VERSATILITY" }

-- "32/36" -> "Hergestellt mit Kritischer Trefferwert + Tempo"
local function craftedText(stats)
    local names = {}
    for id in stats:gmatch("%d+") do names[#names + 1] = _G[STAT_NAMES[id] or ""] or id end
    return L.BIS_CRAFTED:format(table.concat(names, " + "))
end

local function isSetItem(itemId)
    if not (C_Item and C_Item.GetItemInfo) then return false end
    return (select(16, C_Item.GetItemInfo(itemId))) ~= nil
end

-- Rückgabe: rows, "loading" | "partial" | nil
-- row = { itemId, bonusIds, tier, gap, order, slot, source, owned (Itemlevel), upgrade (Sim-Eintrag) }
function EL:GetBiSRows(specId, view)
    local list = self:GetBiSList(specId, view)
    if not list then return {} end
    local map, state = getSourceMap()
    local ownSpec = specId == self:GetCurrentSpecId()
    local ownedItems = self:GetOwnedItems()
    local rows = {}
    for i, it in ipairs(list.items) do
        local equipLoc = instantInfo(it.itemId)
        -- Setteile gibt es mit den Werten verschiedener Ausgangsitems, Sim-Werte gehören zum Ausgangsitem
        local dropId = it.from or it.itemId
        -- Sim-Werte nur, wenn sie zur angezeigten Spec gehören
        local up = ownSpec and (self:FindUpgrade(dropId) or self:FindUpgrade(it.itemId)) or nil
        local src = map[dropId]
        if not src and up then
            local raid = up.inst.kind == "raid" or up.inst.source == "raid"
            src = { instanceId = up.inst.instanceId, name = up.inst.name, encounterId = up.item.encounterId,
                encounter = up.item.encounter, raid = raid }
        end
        local source = self:FormatSource(src)
        if it.from then
            local name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(it.from)
            source = L.BIS_CATALYST:format(name or ("Item " .. it.from)) .. (source and (" · " .. source) or "")
        elseif it.stats then
            source = craftedText(it.stats)
        elseif not source and not state then
            source = isSetItem(it.itemId) and L.BIS_SET or L.BIS_OTHER
        end
        rows[#rows + 1] = {
            index = i, itemId = it.itemId, tier = it.tier, gap = it.gap, order = SLOTS[equipLoc or ""] or 99,
            ilvl = it.ilvl, slot = equipLoc and _G[equipLoc] or "", upgrade = up,
            owned = ownedItems[it.itemId], source = source,
        }
    end
    table.sort(rows, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        if a.tier ~= b.tier then return a.tier > b.tier end
        return a.index < b.index
    end)
    return rows, state
end

-- Steht das Item auf der BiS-Liste der aktuellen Spec? Rückgabe: Tier, Ansicht | nil
function EL:GetBiSTier(itemId)
    if not itemId then return nil end
    local list, view = self:GetPreferredBiSList(self:GetCurrentSpecId())
    if not list then return nil end
    local best
    for _, it in ipairs(list.items) do
        local tier = it.itemId == itemId and it.tier or it.from == itemId and it.tier == TIER_BIS and TIER_CATALYST
        if tier == TIER_BIS then return tier, view end
        if tier then best = math.max(best or 0, tier) end
    end
    return best, best and view
end

-- Auch das Ausgangsitem zählt: Es ist der Drop, den man für das BiS-Setteil braucht
function EL:IsBiS(itemId)
    local tier = self:GetBiSTier(itemId)
    return tier == TIER_BIS or tier == TIER_CATALYST
end

-- Zeilen für Item-Tooltips: Hinweis, Zusatz. Der Zusatz erklärt, warum kein Upgrade-Wert dabeisteht.
function EL:GetBiSTooltip(itemId, hasUpgrade)
    local tier, view = self:GetBiSTier(itemId)
    if tier ~= TIER_BIS and tier ~= TIER_CATALYST then return nil end
    local spec = self:GetSpecLabel(self:GetCurrentSpecId())
    local text = (tier == TIER_BIS and L.BIS_TT or L.BIS_TT_CATALYST):format(spec, self:GetBiSViewLabel(view))
    text = EL.BIS_STAR .. " " .. text
    if hasUpgrade then return text end

    local have = self:GetOwnedItems()[itemId]
    if have then return text, L.TT_OWNED:format(have) end
    -- "Kein Upgrade" nur behaupten, wenn der Fundort wirklich mit dieser Spec gesimmt wurde
    if not sourceMap then self:PreloadBiSSources() end
    local src = sourceMap and sourceMap[itemId]
    local profile = self:GetActiveProfile()
    local cur = self.CurrentSpecName()
    if src and profile and cur and self.SpecMatches(profile.spec, cur) then
        for _, inst in pairs(profile.instances or {}) do
            if inst.kind ~= "bonus" and inst.instanceId == src.instanceId then return text, L.BIS_TT_NO_UPGRADE end
        end
    end
    return text, L.BIS_TT_NO_SIM
end
