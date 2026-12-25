-- EasiiLoot – Import direkt aus dem Raidbots-Export (data.csv), ohne Companion-App
--
-- Die Datei enthält pro Zeile "name,dps_mean,...": zuerst der Charakter selbst (Basiswert), dann
-- ein Eintrag je Item mit "instanceId/encounterId/difficulty/itemId/ilvl/enchantId/slot////quellItemId".
-- Bei M+ fehlt der Dungeon (instanceId <= 0). Er wird über das Abenteuerhandbuch bestimmt.
-- Spec, Klasse, Realm, Gear und Sim-Datum stehen nicht in der Datei: Sie kommen vom eingeloggten
-- Charakter, als Datum gilt der Import.
local ADDON_NAME, ns = ...
local EL = ns.EL
local L = ns.L

local MAX_TRIES = 10            -- so oft auf fehlende Journal-Daten warten, danach ohne sie importieren
local MYTHIC_KEYSTONE, MYTHIC = 8, 23

------------------------------------------------------------------------
-- Erkennung
------------------------------------------------------------------------

-- Report-ID aus einem Raidbots-Link; nil, wenn der Text kein Link ist
function EL.MatchReportLink(text)
    if type(text) ~= "string" or #text > 300 then return nil end
    return text:match("^%s*h?t?t?p?s?:?/?/?[%w%.]*raidbots%.com/simbot/report/(%w+)[^%s]*%s*$")
        or text:match("^%s*h?t?t?p?s?:?/?/?[%w%.]*raidbots%.com/reports/(%w+)[^%s]*%s*$")
end

function EL.CSVLink(reportId)
    return "https://www.raidbots.com/simbot/report/" .. reportId .. "/data.csv"
end

-- Komma ist das Original, Tab und Semikolon entstehen beim Umweg über Excel
local function parseLine(line)
    local name, mean = line:match('^%s*"?([^,;\t"]+)"?%s*[,;\t]%s*"?(%-?[%d%.]+)')
    return name, tonumber(mean)
end

local function isItemRow(name)
    return name:find("^%-?%d+/%-?%d*/[^/]*/%d+/%d+") ~= nil
end

function EL.IsRaidbotsCSV(text)
    if type(text) ~= "string" then return false end
    for line in text:gmatch("[^\r\n]+") do
        local name, mean = parseLine(line)
        if name and mean and isItemRow(name) then return true end
    end
    return false
end

------------------------------------------------------------------------
-- Item -> Dungeon über das Abenteuerhandbuch
------------------------------------------------------------------------

local lootMap                   -- itemId -> { instanceId, encounterId }, sobald vollständig
local tries = 0

-- Dungeons der laufenden Season (Encounter-Journal-Instance-IDs)
local function seasonDungeons()
    local ids, seen = {}, {}
    if C_ChallengeMode and C_ChallengeMode.GetMapTable and C_EncounterJournal
        and C_EncounterJournal.GetInstanceForGameMap then
        for _, cm in ipairs(C_ChallengeMode.GetMapTable() or {}) do
            local _, _, _, _, _, mapId = C_ChallengeMode.GetMapUIInfo(cm)
            local id = mapId and C_EncounterJournal.GetInstanceForGameMap(mapId)
            if id and not seen[id] then
                seen[id] = true
                ids[#ids + 1] = id
            end
        end
    end
    -- Rückfall: Liste der Dungeon-Teleports
    if #ids == 0 then
        for id in pairs(EL.PORTS or {}) do
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    return ids, seen
end

local function readLoot(map, instanceId, difficulty)
    EJ_SetDifficulty(difficulty)
    local n = 0
    for i = 1, EJ_GetNumLoot() or 0 do
        local info = C_EncounterJournal.GetLootInfoByIndex(i)
        if info and info.itemID then
            n = n + 1
            if not map[info.itemID] then
                map[info.itemID] = { instanceId = instanceId, encounterId = info.encounterID or 0 }
            end
        end
    end
    return n
end

-- difficulties: Standard Mythic+ und Mythisch 0 (Dungeons)
-- Rückgabe: map, vollständig | nil, Fehlertext
local function buildLootMap(ids, difficulties)
    difficulties = difficulties or { MYTHIC_KEYSTONE, MYTHIC }
    if not (EJ_SelectInstance and EJ_SetDifficulty and EJ_GetNumLoot and EJ_SetLootFilter
        and C_EncounterJournal and C_EncounterJournal.GetLootInfoByIndex) then
        return nil, L.CSV_NO_JOURNAL
    end
    -- Das Journal hat nur eine Auswahl für alle: nicht verstellen, während es offen ist
    if EncounterJournal and EncounterJournal:IsShown() then return nil, L.CSV_CLOSE_JOURNAL end

    local oldDiff = EJ_GetDifficulty and EJ_GetDifficulty()
    local oldClass, oldSpec
    if EJ_GetLootFilter then oldClass, oldSpec = EJ_GetLootFilter() end
    local oldSlot = C_EncounterJournal.GetSlotFilter and C_EncounterJournal.GetSlotFilter()

    local map, complete = {}, #ids > 0
    local ok, err = pcall(function()
        EJ_SetLootFilter(0, 0)
        if C_EncounterJournal.ResetSlotFilter then C_EncounterJournal.ResetSlotFilter() end
        for _, id in ipairs(ids) do
            EJ_SelectInstance(id)
            local n = 0
            for _, d in ipairs(difficulties) do n = n + readLoot(map, id, d) end
            if n == 0 then complete = false end
        end
    end)

    -- Zustand des Journals wiederherstellen
    pcall(function()
        EJ_SetLootFilter(oldClass or 0, oldSpec or 0)
        if oldSlot and C_EncounterJournal.SetSlotFilter then C_EncounterJournal.SetSlotFilter(oldSlot) end
        if EncounterJournal and EncounterJournal.instanceID then
            EJ_SelectInstance(EncounterJournal.instanceID)
            if EncounterJournal.encounterID and EJ_SelectEncounter then EJ_SelectEncounter(EncounterJournal.encounterID) end
        end
        if oldDiff and oldDiff > 0 then EJ_SetDifficulty(oldDiff) end
    end)
    if not ok then return nil, L.CSV_NO_JOURNAL .. " (" .. tostring(err) .. ")" end
    return map, complete
end
EL.BuildLootMap = buildLootMap
EL.SeasonDungeons = seasonDungeons

-- Loot der Season-Dungeons. Rückgabe: map, seasonSet | nil, Fehlertext, "loading"
function EL.DungeonLoot()
    local ids, seasonSet = seasonDungeons()
    if lootMap then return lootMap, seasonSet end
    local built, state = buildLootMap(ids)
    if not built then return nil, state end
    if state then
        lootMap = built
    elseif tries < MAX_TRIES then
        tries = tries + 1
        return nil, L.CSV_LOADING, "loading"
    end
    return built, seasonSet
end

------------------------------------------------------------------------
-- Umwandlung in das Payload-Format (docs/FORMAT.md)
------------------------------------------------------------------------

local EQUIP_SLOTS = {
    head = 1, neck = 2, shoulder = 3, back = 15, chest = 5, wrist = 9, hands = 10, waist = 6,
    legs = 7, feet = 8, finger1 = 11, finger2 = 12, trinket1 = 13, trinket2 = 14,
    main_hand = 16, off_hand = 17,
}

local function currentGear()
    if not (GetInventoryItemID and GetInventoryItemLink) then return nil end
    local gear = {}
    for slot, sid in pairs(EQUIP_SLOTS) do
        local id, link = GetInventoryItemID("player", sid), GetInventoryItemLink("player", sid)
        if id then
            local ilvl = link and C_Item and C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)
            gear[slot] = { id, ilvl or 0 }
        end
    end
    return next(gear) and gear or nil
end

local function round(v, digits)
    local p = 10 ^ digits
    return math.floor(v * p + 0.5) / p
end

local function split(name)
    local f = {}
    for part in (name .. "/"):gmatch("([^/]*)/") do f[#f + 1] = part end
    return f
end

-- Rückgabe: Payload | nil, Fehlertext, "loading" (Journal-Daten fehlen noch, gleich erneut versuchen)
function EL:DecodeRaidbotsCSV(text)
    local actor, base
    local rows, needMap = {}, false
    for line in text:gmatch("[^\r\n]+") do
        local name, mean = parseLine(line)
        if name and mean then
            if isItemRow(name) then
                local f = split(name)
                local r = {
                    mean = mean,
                    inst = tonumber(f[1]) or 0,
                    enc = tonumber(f[2]) or 0,
                    diff = f[3],
                    itemId = tonumber(f[4]),
                    ilvl = tonumber(f[5]),
                    slot = f[7] ~= "" and f[7] or nil,
                    source = #f > 7 and tonumber(f[#f]) or nil, -- Katalysator: Item, das wirklich droppt
                }
                if r.inst <= 0 then needMap = true end
                rows[#rows + 1] = r
            elseif not base and not name:find("/", 1, true) then
                actor, base = name:gsub("%s+$", ""), mean
            end
        end
    end
    if not base or base <= 0 then return nil, L.CSV_NO_BASE end

    -- Ohne diese Prüfung landete der Sim eines Twinks beim falschen Charakter
    local pName, pRealm = self:GetPlayerKey()
    if EL.norm(actor) ~= EL.norm(pName) then return nil, L.CSV_OTHER_CHAR:format(actor, actor) end

    local map, seasonSet = {}, {}
    if needMap then
        local loot, info, state = EL.DungeonLoot()
        if not loot then return nil, info, state end
        map, seasonSet = loot, info
    end

    -- Bonusroll-Reports nennen den Dungeon an zweiter Stelle ("-1/<dungeon>/dungeon-mythic-weekly10/...")
    local function isBonusDungeon(r)
        return r.inst <= 0 and r.enc > 0 and (r.diff:find("weekly", 1, true) ~= nil or seasonSet[r.enc] == true)
    end
    local isBonus = false
    for _, r in ipairs(rows) do
        if isBonusDungeon(r) then isBonus = true break end
    end

    local reports, byKey, skipped, skippedSeen = {}, {}, 0, {}
    for _, r in ipairs(rows) do
        local inst, enc, dungeon = r.inst, r.enc, false
        if isBonusDungeon(r) then
            inst, enc, dungeon = r.enc, 0, true
        elseif r.inst <= 0 then
            local src = map[r.source or r.itemId]
            inst, enc, dungeon = src and src.instanceId, src and src.encounterId, true
            if not src and not skippedSeen[r.itemId] then
                skippedSeen[r.itemId] = true
                skipped = skipped + 1
            end
        elseif r.enc < 0 then
            inst = nil -- Trash-Drops auslassen
        end
        if inst then
            local kind = (dungeon or r.diff:find("mythic%-plus") or r.diff:find("^dungeon")) and "dungeon" or "raid"
            local key = inst .. ":" .. r.diff
            local rep = byKey[key]
            if not rep then
                rep = {
                    kind = isBonus and "bonus" or kind,
                    source = isBonus and kind or nil,
                    instanceId = inst, difficulty = r.diff, baseDps = round(base, 1), metric = "dps",
                    simmedAt = time and time() or nil,
                    itemCount = 0, encounterItemCounts = {}, items = {}, seen = {},
                }
                byKey[key] = rep
                reports[#reports + 1] = rep
            end
            -- Anzahl gesimmter Items (auch ohne Upgrade) für die Erwartungswerte im Wochenplan
            local k = r.itemId .. ":" .. enc
            if not rep.seen[k] then
                rep.seen[k] = true
                rep.itemCount = rep.itemCount + 1
                if enc > 0 then
                    local e = tostring(enc)
                    rep.encounterItemCounts[e] = (rep.encounterItemCounts[e] or 0) + 1
                end
            end
            local gain = r.mean - base
            if gain > 0 then
                local encName
                if enc > 0 and EJ_GetEncounterInfo then encName = EJ_GetEncounterInfo(enc) end
                rep.items[#rep.items + 1] = {
                    itemId = r.itemId, sourceId = r.source, ilvl = r.ilvl, slot = r.slot,
                    encounterId = enc, encounter = encName,
                    dps = round(gain, 1), pct = round(gain / base * 100, 3),
                }
            end
        end
    end
    if #reports == 0 then return nil, L.ERR_NO_USABLE end
    for _, rep in ipairs(reports) do rep.seen = nil end

    -- Gleiche Schreibweise wie Raidbots ("Elemental Shaman"), damit Importe aus der App
    -- und aus der Datei auf einem englischen Client im selben Profil landen
    local spec = EL.CurrentSpecName()
    local className, classFile
    if UnitClass then className, classFile = UnitClass("player") end
    if spec and className then spec = spec .. " " .. className end
    return {
        v = 1,
        fromCSV = true,
        skipped = skipped,
        generatedAt = time and time() or nil,
        character = { name = pName, realm = pRealm, spec = spec, class = classFile, equipped = currentGear() },
        reports = reports,
    }
end

------------------------------------------------------------------------
-- Itemstufe -> Bonus-IDs
------------------------------------------------------------------------

-- Die Datei nennt keine Bonus-IDs, ohne sie zeigt der Tooltip die Grundversion des Items.
-- Diese Boni setzen die Itemstufe fest (Raidbots Static Data, bonuses.json, Stand 12/2026).
-- Wo es geht, Boni ohne Aufwertungspfad: Welchen Pfad das Item hat, steht nicht in der Datei.
local ILVL_BONUS = {
    [246] = 12781, [250] = 12782, [253] = 12783, [256] = 12784, [259] = 12789, [263] = 12790, [266] = 12791,
    [269] = 12792, [272] = 12797, [276] = 12798, [279] = 12799, [282] = 12800, [285] = 12805, [289] = 12806,
    [292] = 12807, [295] = 12808, [298] = 12831, [302] = 12832, [305] = 13835, [308] = 13704, [311] = 12839,
    [315] = 12840, [318] = 13836, [321] = 13706, [324] = 12847, [328] = 12852, [331] = 12853, [334] = 12854,
    [337] = 12855, [341] = 12856, [344] = 13848,
}
local EPIC = 4786                       -- setzt die Qualität
local DELTA, MIN_D, MAX_D = 1472, -100, 200 -- Bonus 1472 + n ändert die Itemstufe um n

local function levelOf(itemId, bonus)
    local fn = C_Item and C_Item.GetDetailedItemLevelInfo
    if not fn then return nil end
    local ok, lvl = pcall(fn, "item:" .. itemId .. (bonus and (string.rep(":", 12) .. "1:" .. bonus) or ""))
    return ok and lvl or nil
end

-- Bonus-IDs, mit denen der Client das Item auf der gesimmten Stufe zeigt; nil, wenn es nicht geht
function EL.BonusForIlvl(itemId, ilvl)
    ilvl = tonumber(ilvl)
    if not itemId or not ilvl then return nil end
    local bonus = ILVL_BONUS[ilvl]
    local level = bonus and levelOf(itemId, bonus)
    if bonus and (not level or level == ilvl) then return { EPIC, bonus } end
    -- Unbekannte Stufe, z. B. neue Season: vom Grundwert aus verschieben und nachprüfen
    local base = levelOf(itemId)
    local d = base and ilvl - base
    if d and d ~= 0 and d >= MIN_D and d <= MAX_D and levelOf(itemId, DELTA + d) == ilvl then
        return { EPIC, DELTA + d }
    end
    return nil
end
