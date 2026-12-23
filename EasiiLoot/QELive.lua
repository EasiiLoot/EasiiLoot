-- EasiiLoot – Import direkt aus QE Live (Heiler), ohne Companion-App
--
-- QE Live zeigt einen Report unter getUpgradeReport.php?reportID=<id> als reinen Text an: ein
-- JSON-String, in dem noch einmal JSON steckt. Er nennt je Item nur die ID. Boss und Dungeon kommen
-- aus dem Abenteuerhandbuch, bei Set-Teilen aus der Tabelle TIER. Umrechnung: docs/FORMAT.md.
local ADDON_NAME, ns = ...
local EL = ns.EL
local L = ns.L

local MAX_TRIES = 10
local RAID_DIFFS = { 16, 15, 14 }                               -- Journal: mythisch, heroisch, normal
local RAID_NAMES = { [0] = "lfr", "normal", "heroic", "mythic" } -- Index = dropDifficulty
local KEYS = { [0] = 0, 2, 4, 5, 6, 7, 8, 10 }                   -- Index -> kleinste Schlüsselstufe (0 = M0)
local SLOTS = {
    Head = { "head" }, Neck = { "neck" }, Shoulder = { "shoulder" }, Back = { "back" }, Chest = { "chest" },
    Wrist = { "wrist" }, Hands = { "hands" }, Waist = { "waist" }, Legs = { "legs" }, Feet = { "feet" },
    Finger = { "finger1", "finger2" }, Trinket = { "trinket1", "trinket2" },
    ["1H Weapon"] = { "main_hand" }, ["2H Weapon"] = { "main_hand" },
    Offhand = { "off_hand" }, Holdable = { "off_hand" }, Shield = { "off_hand" },
}

-- Set-Teile droppen als Token, das Journal kennt die Teile selbst nicht. Boss -> Set-Teile
-- (Raidbots Static Data, encounter-items.json, Feld "contains", Stand 12/2026). Jede Season erneuern.
local TIER = {
    instanceId = 1320,
    [2874] = { 271457, 271466, 271475, 271484, 271493, 271502, 271511, 271520, 271529, 271538, 271547, 271556, 271565 },
    [2887] = { 271456, 271465, 271474, 271483, 271492, 271501, 271510, 271519, 271528, 271537, 271546, 271555, 271564 },
    [2871] = { 271455, 271464, 271473, 271482, 271491, 271500, 271509, 271518, 271527, 271536, 271545, 271554, 271563 },
    [2894] = { 271454, 271463, 271472, 271481, 271490, 271499, 271508, 271517, 271526, 271535, 271544, 271553, 271562 },
    [2882] = { 271459, 271468, 271477, 271486, 271495, 271504, 271513, 271522, 271531, 271540, 271549, 271558, 271567 },
}
local tierSource = {}
for enc, items in pairs(TIER) do
    if type(items) == "table" then
        for _, id in ipairs(items) do tierSource[id] = { instanceId = TIER.instanceId, encounterId = enc } end
    end
end

------------------------------------------------------------------------
-- Erkennung
------------------------------------------------------------------------

function EL.MatchQELink(text)
    if type(text) ~= "string" or #text > 300 then return nil end
    return text:match("^%s*h?t?t?p?s?:?/?/?[%w%.]*questionablyepic%.com/%S*upgradereport/(%w+)[^%s]*%s*$")
end

function EL.QELink(reportId)
    return "https://questionablyepic.com/api/getUpgradeReport.php?reportID=" .. reportId
end

function EL.IsQELive(text)
    if type(text) ~= "string" or not text:find('^%s*"?{') then return false end
    return (text:find("dropLoc", 1, true) and text:find("rawDiff", 1, true)) ~= nil
        or text:find("Report not found", 1, true) ~= nil
end

-- Äußeren JSON-String auspacken; \u-Zeichen löst danach der JSON-Parser auf
local UNESCAPE = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", n = "\n", r = "\r", t = "\t" }
function EL.UnwrapQELive(text)
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if text:sub(1, 1) ~= '"' then return text end
    return (text:sub(2, text:sub(-1) == '"' and -2 or -1):gsub("\\(.)", function(c) return UNESCAPE[c] or ("\\" .. c) end))
end

------------------------------------------------------------------------
-- Item -> Raidboss über das Abenteuerhandbuch
------------------------------------------------------------------------

-- Raids der letzten beiden Journal-Stufen ("Aktuelle Season" und Erweiterung)
local function recentRaids()
    local ids, seen = {}, {}
    if not (EJ_GetNumTiers and EJ_SelectTier and EJ_GetInstanceByIndex) then return ids end
    if EncounterJournal and EncounterJournal:IsShown() then return ids end
    local old = EJ_GetCurrentTier and EJ_GetCurrentTier()
    local last = EJ_GetNumTiers() or 0
    pcall(function()
        for tier = last, math.max(last - 1, 1), -1 do
            EJ_SelectTier(tier)
            for i = 1, 50 do
                local id = EJ_GetInstanceByIndex(i, true)
                if not id then break end
                if not seen[id] then
                    seen[id] = true
                    ids[#ids + 1] = id
                end
            end
        end
    end)
    if old and old > 0 then pcall(EJ_SelectTier, old) end
    return ids
end

local raidMap                   -- itemId -> { instanceId, encounterId }, sobald alle Items gefunden sind
local tries = 0

-- Rückgabe: map | nil, Fehlertext, "loading"
local function raidLoot(needed)
    local function complete(map)
        for id in pairs(needed) do if not map[id] then return false end end
        return true
    end
    if raidMap and complete(raidMap) then return raidMap end
    local map, err = EL.BuildLootMap(recentRaids(), RAID_DIFFS)
    if not map then return nil, err end
    if complete(map) then
        raidMap = map
    elseif tries < MAX_TRIES then
        tries = tries + 1
        return nil, L.CSV_LOADING, "loading"
    end
    return map
end

------------------------------------------------------------------------
-- Umwandlung in das Payload-Format (docs/FORMAT.md)
------------------------------------------------------------------------

local function round(v, digits)
    local p = 10 ^ digits
    return math.floor(v * p + 0.5) / p
end

local MONTHS = { Jan = 1, Feb = 2, Mar = 3, Apr = 4, May = 5, Jun = 6, Jul = 7, Aug = 8, Sep = 9, Oct = 10, Nov = 11, Dec = 12 }
-- "Wed, 23 Dec 2026 16:47:32 GMT" -> Unix-Zeit
local function parseDate(s)
    local d, mon, y, h, mi, sec = tostring(s or ""):match("(%d+) (%a+) (%d+) (%d+):(%d+):(%d+)")
    local m = MONTHS[mon]
    if not m then return nil end
    d, y = tonumber(d), tonumber(y)
    -- Tage seit 1970 (gregorianisch, Jahr beginnt im März)
    if m <= 2 then y, m = y - 1, m + 12 end
    local days = 365 * y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400)
        + math.floor((153 * (m - 3) + 2) / 5) + d - 719469
    return days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(sec)
end

local function difficulty(raid, idx, bonus)
    if raid then return (bonus and "raid-vault-" or "raid-") .. (RAID_NAMES[idx] or "unknown") end
    local key = KEYS[idx]
    if not key then return "mythic-plus" end
    if key == 0 then return "dungeon-mythic" end
    return (bonus and "dungeon-mythic-weekly" or "mythic-plus-") .. key
end

-- data = dekodierter Report. Rückgabe wie bei DecodeRaidbotsCSV.
function EL:ConvertQELive(data)
    if type(data.results) ~= "table" then return nil, L.QE_NOT_FOUND end
    if data.gameType and data.gameType ~= "Retail" then return nil, L.QE_NOT_RETAIL end

    local rows, needRaid, needDungeon, hasMax = {}, {}, false, {}
    for _, r in ipairs(data.results) do
        local id, raw, pct = tonumber(r.item), tonumber(r.rawDiff), tonumber(r.percDiff)
        -- Handwerk und Tiefen haben im Addon keinen Reiter
        if id and raw and pct and (r.dropLoc == "Raid" or r.dropLoc == "Dungeon") then
            local raid = r.dropLoc == "Raid"
            rows[#rows + 1] = { id = id, raw = raw, pct = pct, raid = raid, type = r.dropType,
                diff = tonumber(r.dropDifficulty), ilvl = tonumber(r.level) }
            if r.dropType == "max" then hasMax[raid] = true end
            if not raid then needDungeon = true elseif not tierSource[id] then needRaid[id] = true end
        end
    end
    if #rows == 0 then return nil, L.ERR_NO_USABLE end

    local dungeons, raids = {}, {}
    if needDungeon then
        local map, err, state = EL.DungeonLoot()
        if not map then return nil, err, state end
        dungeons = map
    end
    if next(needRaid) then
        local map, err, state = raidLoot(needRaid)
        if not map then return nil, err, state end
        raids = map
    end

    local function source(r)
        if r.raid then return tierSource[r.id] or raids[r.id] end
        return dungeons[r.id]
    end

    -- Raid-Items ohne bekannten Boss kommen zum Raid mit den meisten Items (Boss 0)
    local count, mainRaid = {}, nil
    -- HPS der angelegten Ausrüstung aus der Zeile mit dem größten Unterschied (geringster Rundungsfehler)
    local base, biggest = 0, 0
    for _, r in ipairs(rows) do
        local src = r.raid and source(r)
        if src then
            local id = src.instanceId
            count[id] = (count[id] or 0) + 1
            if not mainRaid or count[id] > count[mainRaid] then mainRaid = id end
        end
        if r.pct ~= 0 and r.raw / r.pct > 0 and math.abs(r.raw) > biggest then
            biggest, base = math.abs(r.raw), round(r.raw / r.pct * 100, 0)
        end
    end

    local simmedAt = parseDate(data.timeCreated)
    local reports, byKey, skipped, skippedSeen = {}, {}, 0, {}
    for _, r in ipairs(rows) do
        local src = source(r) or (r.raid and mainRaid and { instanceId = mainRaid, encounterId = 0 })
        if not src then
            if not skippedSeen[r.id] then
                skippedSeen[r.id] = true
                skipped = skipped + 1
            end
        else
            -- Voll aufgewertet. Ist Dungeon-Loot schon auf dem Vault-Pfad, gibt es keine
            -- "max"-Zeilen, "bonus" ist dort dasselbe.
            local want = hasMax[r.raid] and "max" or "bonus"
            local enc = r.raid and src.encounterId or 0
            for _, bonus in ipairs({ false, true }) do
                if r.type == (bonus and "bonus" or want) then
                    local diff = difficulty(r.raid, r.diff, bonus)
                    local key = (bonus and "b:" or "") .. src.instanceId .. ":" .. diff
                    local rep = byKey[key]
                    if not rep then
                        local kind = r.raid and "raid" or "dungeon"
                        rep = {
                            kind = bonus and "bonus" or kind, source = bonus and kind or nil,
                            instanceId = src.instanceId, difficulty = diff, reportId = data.id,
                            baseDps = base, metric = "hps", simmedAt = simmedAt, content = data.contentType,
                            itemCount = 0, encounterItemCounts = r.raid and {} or nil, items = {},
                        }
                        byKey[key] = rep
                        reports[#reports + 1] = rep
                    end
                    rep.itemCount = rep.itemCount + 1
                    if r.raid then
                        local e = tostring(enc)
                        rep.encounterItemCounts[e] = (rep.encounterItemCounts[e] or 0) + 1
                    end
                    if r.raw > 0 then
                        rep.items[#rep.items + 1] = {
                            itemId = r.id, ilvl = r.ilvl, encounterId = enc,
                            encounter = enc > 0 and EJ_GetEncounterInfo and EJ_GetEncounterInfo(enc) or nil,
                            dps = round(r.raw, 1), pct = round(r.pct, 3),
                        }
                    end
                end
            end
        end
    end
    if #reports == 0 then return nil, L.ERR_NO_USABLE end

    local equipped = {}
    for _, it in ipairs(type(data.equippedItems) == "table" and data.equippedItems or {}) do
        for _, slot in ipairs(SLOTS[it.slot] or {}) do
            if not equipped[slot] and tonumber(it.id) then
                equipped[slot] = { tonumber(it.id), tonumber(it.level) or 0 }
                break
            end
        end
    end
    local spec = type(data.spec) == "string" and data.spec ~= "" and data.spec or nil
    return {
        v = 1,
        fromQE = true,
        skipped = skipped,
        generatedAt = time and time() or nil,
        character = {
            name = data.playername, realm = data.realm, spec = spec,
            class = spec and spec:match("(%S+)$"):lower() or nil,
            equipped = next(equipped) and equipped or nil,
        },
        reports = reports,
    }
end

-- Ein Report enthält Raid- und Dungeon-Items, bewertet sie aber für nur eine Heilart. Gibt es für
-- dieselbe Instanz schon einen etwa gleich alten Report mit der passenden Heilart, bleibt der stehen.
function EL.KeepOldQE(old, new)
    if not (old and new.content) then return false end
    local want = (new.kind == "raid" or new.source == "raid") and "Raid" or "Dungeon"
    return new.content ~= want and old.content == want and (old.simmedAt or 0) > (new.simmedAt or 0) - 86400
end
