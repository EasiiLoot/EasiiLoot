-- EasiiLoot – BiS-Listen
--
-- Hauptquelle ist die eigene Datenbank (BiSData.lua): was Topspieler jeder Spec tragen, berechnet
-- von tools/bis/collect.py aus der Battle.net-API. Blizzard verlangt, dass solche Daten höchstens
-- 30 Tage alt sind, danach zeigt das Addon sie nicht mehr an.
--
-- Rückfall ohne Datenbank: Der Spieler kopiert die Liste seiner Spec auf
-- keystoneloot.io ("Import-String kopieren") und fügt sie im Import-Feld ein. Das Format ist
-- dort für andere Addons dokumentiert (keystoneloot.io/en/developers):
--   KeystoneLoot:v3,<Base64( zlib( JSON ) )>   JSON = { "<specId>": [ { itemId, tier, bonusIds, ... } ] }
-- Quelle (Dungeon/Boss) und Slot stehen nicht im String, sie kommen aus dem Spiel.
local ADDON_NAME, ns = ...
local EL = ns.EL
local L = ns.L

-- Die drei Listen je Spec; page = Zusatz in der Adresse auf keystoneloot.io
EL.BIS_VIEWS = {
    { key = "overall",    label = "BIS_VIEW_OVERALL", page = "" },
    { key = "mythicplus", label = "BIS_VIEW_MPLUS",   page = "/mythic-plus" },
    { key = "raid",       label = "BIS_VIEW_RAID",    page = "/raid" },
}
EL.BIS_STAR = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:13:13:0:0|t"

local TIER_BIS, TIER_TRANSMOG, TIER_CATALYST = 3, 4, 5
local MYTHIC_RAID, NORMAL_RAID = 16, 14
local MAX_TRIES = 10            -- so oft auf fehlende Journal-Daten warten

-- Spec-ID -> Adresse der Liste auf keystoneloot.io
local PAGES = {
    [71] = "warrior/arms", [72] = "warrior/fury", [73] = "warrior/protection",
    [65] = "paladin/holy", [66] = "paladin/protection", [70] = "paladin/retribution",
    [253] = "hunter/beastmastery", [254] = "hunter/marksmanship", [255] = "hunter/survival",
    [259] = "rogue/assassination", [260] = "rogue/outlaw", [261] = "rogue/subtlety",
    [256] = "priest/discipline", [257] = "priest/holy", [258] = "priest/shadow",
    [250] = "deathknight/blood", [251] = "deathknight/frost", [252] = "deathknight/unholy",
    [262] = "shaman/elemental", [263] = "shaman/enhancement", [264] = "shaman/restoration",
    [62] = "mage/arcane", [63] = "mage/fire", [64] = "mage/frost",
    [265] = "warlock/affliction", [266] = "warlock/demonology", [267] = "warlock/destruction",
    [268] = "monk/brewmaster", [269] = "monk/windwalker", [270] = "monk/mistweaver",
    [102] = "druid/balance", [103] = "druid/feral", [104] = "druid/guardian", [105] = "druid/restoration",
    [577] = "demonhunter/havoc", [581] = "demonhunter/vengeance", [1480] = "demonhunter/devourer",
    [1467] = "evoker/devastation", [1468] = "evoker/preservation", [1473] = "evoker/augmentation",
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
-- Import
------------------------------------------------------------------------

function EL.IsBiSString(text)
    return type(text) == "string" and text:find("^%s*KeystoneLoot:v%d+,") ~= nil
end

local function cleanEntry(e)
    if type(e) ~= "table" then return nil end
    local id = tonumber(e.itemId)
    if not id or id <= 0 then return nil end
    local bonus
    if type(e.bonusIds) == "table" then
        for _, b in ipairs(e.bonusIds) do
            b = tonumber(b)
            if b then bonus = bonus or {} bonus[#bonus + 1] = b end
        end
    end
    local tier = tonumber(e.tier) or 2
    if tier < 1 or tier > 5 then tier = 2 end
    return { itemId = id, tier = tier, bonusIds = bonus }
end

-- Rückgabe wie DecodeImportString: { reports = {}, bis = { [specId] = items } } | nil, Fehlertext
function EL:DecodeBiS(text)
    local version, body = text:match("^%s*KeystoneLoot:v(%d+),(.*)$")
    if version ~= "3" then return nil, L.BIS_ERR_VERSION end
    local raw, err = self.UnpackString(body)
    if not raw then return nil, err end
    local ok, data = self.DeserializeJSON(raw)
    if not ok or type(data) ~= "table" then return nil, L.ERR_JSON:format(tostring(data)) end

    local bis, any = {}, false
    for spec, entries in pairs(data) do
        local specId = tonumber(spec)
        if specId and type(entries) == "table" then
            local items = {}
            for _, e in ipairs(entries) do
                local it = cleanEntry(e)
                if it and it.tier ~= TIER_TRANSMOG then items[#items + 1] = it end
            end
            if #items > 0 then bis[specId] = items any = true end
        end
    end
    if not any then return nil, L.BIS_ERR_EMPTY end
    return { reports = {}, bis = bis }
end

-- Welche der drei Listen es ist, steht nicht im String: view kommt vom Spieler
function EL:ImportBiS(bis, view)
    view = view or self:GetBiSPreference()
    self.db.bis = self.db.bis or {}
    local names, n = {}, 0
    for specId, items in pairs(bis) do
        self.db.bis[specId] = self.db.bis[specId] or {}
        self.db.bis[specId][view] = { updated = time and time() or 0, items = items }
        names[#names + 1] = self:GetSpecLabel(specId)
        n = n + #items
    end
    table.sort(names)
    return true, L.BIS_IMPORT_OK:format(self:GetBiSViewLabel(view), n, table.concat(names, ", "))
end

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

-- Specs mit importierter Liste, aktuelle Spec zuerst
function EL:GetBiSSpecs()
    local list, cur = {}, self:GetCurrentSpecId()
    if self:HasBiSDatabase() then
        -- alle Specs der eigenen Klasse
        local class = UnitClass and select(2, UnitClass("player"))
        for specId, page in pairs(PAGES) do
            if class and page:match("^(%a+)/") == class:lower() then list[#list + 1] = specId end
        end
    else
        for specId in pairs(self.db and self.db.bis or {}) do list[#list + 1] = specId end
    end
    table.sort(list, function(a, b)
        if (a == cur) ~= (b == cur) then return a == cur end
        return a < b
    end)
    return list
end

function EL:GetBiSURL(specId, view)
    local suffix = ""
    for _, v in ipairs(EL.BIS_VIEWS) do if v.key == view then suffix = v.page end end
    local page = specId and PAGES[specId]
    return "https://keystoneloot.io/" .. (ns.lang == "de" and "de" or "en") .. "/classes" .. (page and ("/" .. page .. suffix) or "")
end

------------------------------------------------------------------------
-- Listen je Ansicht
------------------------------------------------------------------------

-- Erster Stand des Prototyps kannte nur eine Liste je Spec
function EL:MigrateBiS()
    for specId, lists in pairs(self.db.bis or {}) do
        if lists.items then self.db.bis[specId] = { overall = lists } end
    end
end

function EL:GetBiSViewLabel(view)
    for _, v in ipairs(EL.BIS_VIEWS) do if v.key == view then return L[v.label] end end
    return ""
end

-- Einstellung: Diese Liste zählt für Markierungen und Tooltips
function EL:GetBiSPreference()
    return self.db and self.db.ui.bisView or "overall"
end

local MAX_AGE = 30 * 86400
local builtin                   -- [specId][view] = { updated, items, players }

local function builtinLists()
    local data = ns.BISDATA
    if type(data) ~= "table" or (time() - (data.generated or 0)) > MAX_AGE then return {} end
    if builtin then return builtin end
    builtin = {}
    for specId, views in pairs(data.specs or {}) do
        builtin[specId] = {}
        for view, raw in pairs(views) do
            local items = {}
            for _, e in ipairs(raw) do
                items[#items + 1] = { itemId = e[1], share = e[2], ilvl = (e[3] or 0) > 0 and e[3] or nil, tier = TIER_BIS }
            end
            builtin[specId][view] = { updated = data.generated, items = items, players = raw.players }
        end
    end
    return builtin
end

function EL:HasBiSDatabase() return next(builtinLists()) ~= nil end

-- Datenbank im Addon, aber zu alt: Der Spieler braucht ein Update
function EL:IsBiSDatabaseExpired() return ns.BISDATA ~= nil and not self:HasBiSDatabase() end

function EL:GetBiSList(specId, view)
    local own = specId and builtinLists()[specId]
    if own then return own[view] end
    local lists = specId and self.db and self.db.bis and self.db.bis[specId]
    return lists and lists[view] or nil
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

local function isSetItem(itemId)
    if not (C_Item and C_Item.GetItemInfo) then return false end
    return (select(16, C_Item.GetItemInfo(itemId))) ~= nil
end

-- Importierte Listen nennen keine Itemstufe, ihre Bonus-IDs sind bei Drops nur Etiketten. Damit der
-- Tooltip nicht die Grundstufe zeigt, gilt dann die höchste Stufe aus den eigenen Sims.
local function shownLevel(it)
    local fn = C_Item and C_Item.GetDetailedItemLevelInfo
    if not fn then return math.huge end
    local b = it.bonusIds or {}
    local ok, lvl = pcall(fn, "item:" .. it.itemId .. string.rep(":", 12) .. #b .. ":" .. table.concat(b, ":"))
    return ok and lvl or math.huge
end

local function bestSimLevel()
    local best
    local profile = EL:GetActiveProfile()
    for _, inst in pairs(profile and profile.instances or {}) do
        -- Bonuswürfe und Great Vault liegen über dem, was der Boss selbst fallen lässt
        local special = inst.kind == "bonus" or tostring(inst.difficulty):find("vault", 1, true)
        for _, it in ipairs(special and {} or inst.items or {}) do
            if it.ilvl and it.ilvl > (best or 0) then best = it.ilvl end
        end
    end
    return best
end

-- Rückgabe: rows, "loading" | "partial" | nil
-- row = { itemId, bonusIds, tier, order, slot, source, owned (Itemlevel), upgrade (Sim-Eintrag) }
function EL:GetBiSRows(specId, view)
    local list = self:GetBiSList(specId, view)
    if not list then return {} end
    local map, state = getSourceMap()
    local ownSpec = specId == self:GetCurrentSpecId()
    local ownedItems = self:GetOwnedItems()
    local rows, catalyst = {}, {}
    local simLevel = bestSimLevel()
    for i, it in ipairs(list.items) do
        local equipLoc = instantInfo(it.itemId)
        local order = SLOTS[equipLoc or ""] or 99
        if it.tier == TIER_CATALYST then
            catalyst[order] = it
        else
            -- Sim-Werte nur, wenn sie zur angezeigten Spec gehören
            local up = ownSpec and self:FindUpgrade(it.itemId) or nil
            local src = map[it.itemId]
            if not src and up then
                local raid = up.inst.kind == "raid" or up.inst.source == "raid"
                src = { instanceId = up.inst.instanceId, name = up.inst.name, encounterId = up.item.encounterId,
                    encounter = up.item.encounter, raid = raid }
            end
            local bonus, ilvl = it.bonusIds, it.ilvl
            if up then
                bonus, ilvl = up.item.bonusIds, up.item.ilvl
            elseif not ilvl and simLevel and shownLevel(it) < simLevel - 60 then
                bonus, ilvl = nil, simLevel
            end
            rows[#rows + 1] = {
                index = i, itemId = it.itemId, tier = it.tier, order = order, share = it.share,
                bonusIds = bonus, ilvl = ilvl,
                slot = equipLoc and _G[equipLoc] or "", upgrade = up, owned = ownedItems[it.itemId],
                source = self:FormatSource(src),
            }
        end
    end
    for _, r in ipairs(rows) do
        local cat = r.tier == TIER_BIS and catalyst[r.order]
        if not r.source and cat then
            local name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(cat.itemId)
            local src = self:FormatSource(map[cat.itemId])
            r.source = L.BIS_CATALYST:format(name or ("Item " .. cat.itemId)) .. (src and (" · " .. src) or "")
        elseif not r.source and not state then
            r.source = isSetItem(r.itemId) and L.BIS_SET or L.BIS_OTHER
        end
    end
    table.sort(rows, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        if a.tier ~= b.tier then return (a.tier == TIER_BIS and 9 or a.tier) > (b.tier == TIER_BIS and 9 or b.tier) end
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
        if it.itemId == itemId then
            if it.tier == TIER_BIS then return TIER_BIS, view end
            best = best or it.tier
        end
    end
    return best, best and view
end

function EL:IsBiS(itemId) return self:GetBiSTier(itemId) == TIER_BIS end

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
