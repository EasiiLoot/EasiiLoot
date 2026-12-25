-- EasiiLoot – Kernlogik: SavedVariables, Import-String-Parsing, Datenzugriff
local ADDON_NAME, ns = ...
local L = ns.L

local EL = {}
ns.EL = EL
_G.EasiiLoot = EL -- für /dump und Debugging

EL.SCHEMA = 1                 -- Version des SavedVariables-Schemas
EL.PREFIX = "RBDT1:"          -- Präfix des Import-Strings (Formatversion 1)
EL.DISCORD_URL = "https://discord.gg/kCBU3ZPDMb"  -- dauerhafter Invite, läuft nie ab

------------------------------------------------------------------------
-- Farbthemen (Akzentfarbe + passendes Logo)
------------------------------------------------------------------------

EL.THEMES = {
    { key = "red",    hex = "e6384a", label = "THEME_RED" },
    { key = "blue",   hex = "3d8beb", label = "THEME_BLUE" },
    { key = "green",  hex = "3cc86e", label = "THEME_GREEN" },
    { key = "purple", hex = "a05ae6", label = "THEME_PURPLE" },
    { key = "gold",   hex = "ebaf32", label = "THEME_GOLD" },
    { key = "teal",   hex = "28c8be", label = "THEME_TEAL" },
    { key = "pink",   hex = "eb5aaa", label = "THEME_PINK" },
}
-- Geteilte Tabelle: UI/Features halten Referenzen darauf, Werte werden in-place gesetzt
ns.accent = { 0.90, 0.22, 0.27 }
ns.accentHex = "ffe6384a"
ns.logo = "Interface\\AddOns\\EasiiLoot\\media\\logo_red"

function EL:GetTheme(key)
    for _, t in ipairs(EL.THEMES) do if t.key == key then return t end end
    return EL.THEMES[1]
end

function EL:ApplyTheme(key)
    local t = self:GetTheme(key)
    ns.accent[1] = tonumber(t.hex:sub(1, 2), 16) / 255
    ns.accent[2] = tonumber(t.hex:sub(3, 4), 16) / 255
    ns.accent[3] = tonumber(t.hex:sub(5, 6), 16) / 255
    ns.accentHex = "ff" .. t.hex
    ns.logo = "Interface\\AddOns\\EasiiLoot\\media\\logo_" .. t.key
    ns.themeKey = t.key
end

-- "EasiiLoot: " in Akzentfarbe für Chatausgaben
function EL:Tag()
    return "|c" .. ns.accentHex .. "EasiiLoot|r: "
end

------------------------------------------------------------------------
-- Hilfsfunktionen
------------------------------------------------------------------------

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Für robusten Namens-/Realmvergleich: Kleinbuchstaben, ohne Leerzeichen/Bindestriche/Apostrophe
local function norm(s)
    if type(s) ~= "string" then return "" end
    return (s:lower():gsub("[%s%-'’]", ""))
end
EL.norm = norm

-- Reiner Lua-Base64-Decoder (Fallback, falls C_EncodingUtil fehlt). Akzeptiert auch URL-safe.
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64IDX = {}
for i = 1, 64 do B64IDX[B64:sub(i, i)] = i - 1 end
B64IDX["-"] = 62
B64IDX["_"] = 63

local function DecodeBase64Lua(s)
    local out, n = {}, 0
    local buf, bits = 0, 0
    for i = 1, #s do
        local c = s:sub(i, i)
        if c == "=" then break end
        local v = B64IDX[c]
        if v then
            buf = buf * 64 + v
            bits = bits + 6
            if bits >= 8 then
                bits = bits - 8
                local p = 2 ^ bits
                local byte = math.floor(buf / p)
                buf = buf - byte * p
                n = n + 1
                out[n] = string.char(byte)
            end
        end
    end
    return table.concat(out)
end
EL.DecodeBase64Lua = DecodeBase64Lua

local function DecodeBase64(s)
    -- Standard-Base64 erwarten; URL-safe-Zeichen umwandeln, Whitespace entfernen
    s = s:gsub("%s", ""):gsub("%-", "+"):gsub("_", "/")
    local pad = #s % 4
    if pad == 2 then s = s .. "==" elseif pad == 3 then s = s .. "=" end
    if C_EncodingUtil and C_EncodingUtil.DecodeBase64 then
        local ok, res = pcall(C_EncodingUtil.DecodeBase64, s)
        if ok and type(res) == "string" and res ~= "" then return res end
    end
    return DecodeBase64Lua(s)
end

local function Decompress(raw)
    local first = raw:sub(1, 1)
    if first == "{" or first == "[" then
        return raw -- unkomprimiertes JSON
    end
    if not (C_EncodingUtil and C_EncodingUtil.DecompressString) then
        return nil, L.ERR_NO_COMPRESS
    end
    -- Zlib (Standard), dann Deflate, dann Gzip probieren
    local methods = { 1, 0, 2 }
    if Enum and Enum.CompressionMethod then
        methods = {
            Enum.CompressionMethod.Zlib or 1,
            Enum.CompressionMethod.Deflate or 0,
            Enum.CompressionMethod.Gzip or 2,
        }
    end
    for _, m in ipairs(methods) do
        local ok, res = pcall(C_EncodingUtil.DecompressString, raw, m)
        if ok and type(res) == "string" and res ~= "" then return res end
    end
    return nil, L.ERR_DECOMPRESS
end

local function DeserializeJSON(text)
    if EL.JSONDecoder then -- für Tests außerhalb des Spiels
        return pcall(EL.JSONDecoder, text)
    end
    if not (C_EncodingUtil and C_EncodingUtil.DeserializeJSON) then
        return false, L.ERR_NO_JSON
    end
    return pcall(C_EncodingUtil.DeserializeJSON, text)
end

------------------------------------------------------------------------
-- Schwierigkeitsgrade
------------------------------------------------------------------------

local DIFF_LABELS = {
    ["lfr"] = "LFR", ["raid-lfr"] = "LFR",
    ["normal"] = "DIFF_NORMAL", ["raid-normal"] = "DIFF_NORMAL", ["dungeon-normal"] = "DIFF_NORMAL",
    ["heroic"] = "DIFF_HEROIC", ["raid-heroic"] = "DIFF_HEROIC", ["dungeon-heroic"] = "DIFF_HEROIC",
    ["mythic"] = "DIFF_MYTHIC", ["raid-mythic"] = "DIFF_MYTHIC", ["dungeon-mythic"] = "DIFF_MYTHIC0",
}

function EL.DifficultyLabel(diff)
    if diff == nil or diff == "" then return "" end
    diff = tostring(diff)
    local low = diff:lower():gsub("%-vault", ""):gsub("^bonus%-roll%-", "")
    local l = DIFF_LABELS[low]
    if l then return L[l] end
    local key = low:match("^mythic%-plus%-?(%d+)") or low:match("^dungeon%-mythic%-?(%d+)")
        or low:match("^dungeon%-mythic%-weekly%-?(%d+)")
        or diff:match("^m%+?(%d+)$")
    if key then return "M+" .. key end
    if diff:lower():find("mythic%-plus") then return "M+" end
    return diff
end

------------------------------------------------------------------------
-- SavedVariables
------------------------------------------------------------------------

function EL:InitDB()
    local db = _G.EasiiLootDB
    if type(db) ~= "table" then db = {} end
    db.schema = db.schema or EL.SCHEMA
    db.profiles = db.profiles or {}
    db.ui = db.ui or {}
    ns.SetLocale(db.ui.lang or ns.DefaultLocale())
    self:ApplyTheme(db.ui.theme)
    _G.EasiiLootDB = db
    self.db = db
    -- Einträge, die ein externes Tool (Companion-App) geschrieben hat, normalisieren
    for _, profile in pairs(db.profiles) do
        profile.instances = profile.instances or {}
        for _, inst in pairs(profile.instances) do
            self:FinalizeInstance(inst, inst.baseDps)
        end
    end
end

-- Einmalige Übernahme der Daten aus dem Vorgänger-Addon "RaidbotsDroptimizer"
-- (funktioniert, solange das alte Addon beim Login noch aktiv ist)
local function deepcopy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = deepcopy(x) end
    return t
end

function EL:MigrateLegacy()
    local old = _G.RaidbotsDroptimizerDB
    if not self.db or self.db.migrated or type(old) ~= "table" or type(old.profiles) ~= "table" then return end
    if next(self.db.profiles) == nil and next(old.profiles) ~= nil then
        self.db.profiles = deepcopy(old.profiles)
        self.db.lastImported = old.lastImported
        for _, profile in pairs(self.db.profiles) do
            for _, inst in pairs(profile.instances or {}) do self:FinalizeInstance(inst, inst.baseDps) end
        end
        print(EL:Tag() .. L.MIGRATED)
    end
    self.db.migrated = true
end

function EL:GetPlayerKey()
    local name = UnitName and UnitName("player") or "Unbekannt"
    local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
    return name, realm
end

-- Index itemId -> Upgrade-Einträge des aktiven Profils (Tooltip, Loot-Popup)
function EL:InvalidateIndex() self.upgradeIndex = nil end

function EL:GetUpgradeIndex()
    if self.upgradeIndex then return self.upgradeIndex end
    local idx = {}
    local profile = self:GetActiveProfile()
    if profile then
        for _, inst in pairs(profile.instances or {}) do
            for _, it in ipairs(inst.items or {}) do
                if it.itemId and (it.pct or 0) > 0 then
                    local list = idx[it.itemId]
                    if not list then list = {} idx[it.itemId] = list end
                    list[#list + 1] = { item = it, inst = inst }
                end
            end
        end
        for _, list in pairs(idx) do
            table.sort(list, function(a, b) return a.item.pct > b.item.pct end)
        end
    end
    self.upgradeIndex = idx
    return idx
end

-- Upgrade-Einträge eines Items, bestes zuerst. Set-Marken stehen im Sim nicht selbst,
-- sondern als die Setteile, die man für sie bekommt.
function EL:GetUpgradeList(itemId)
    local idx = itemId and self:GetUpgradeIndex()
    if not idx then return nil end
    if idx[itemId] then return idx[itemId] end
    local pieces = EL.TOKENS and EL.TOKENS[itemId]
    if not pieces then return nil end
    local list = {}
    for _, piece in ipairs(pieces) do
        for _, e in ipairs(idx[piece] or {}) do list[#list + 1] = e end
    end
    table.sort(list, function(a, b) return a.item.pct > b.item.pct end)
    return list[1] and list or nil
end

-- Link-Modifikator eines Katalysator-Items: ID des Ausgangsitems, von dem die Sekundärwerte stammen
EL.MOD_SOURCE = 64

function EL.LinkSource(link)
    local body = type(link) == "string" and link:match("item:([%-%d:]+)")
    if not body then return nil end
    local f = {}
    for part in (body .. ":"):gmatch("([^:]*):") do f[#f + 1] = tonumber(part) or 0 end
    local at = 14 + (f[13] or 0)        -- Feld 13: Anzahl Boni, danach die Boni, dann die Modifikatoren
    for i = 1, f[at] or 0 do
        if f[at + 2 * i - 1] == EL.MOD_SOURCE then return f[at + 2 * i] end
    end
    return nil
end

-- Nur Einträge mit den Werten dieses Ausgangsitems, sonst die ohne Angabe (Marken, ältere Importe)
local function withSource(list, sourceId)
    local exact, unknown = {}, {}
    for _, e in ipairs(list) do
        local s = e.item.sourceId
        if s == sourceId then exact[#exact + 1] = e elseif not s then unknown[#unknown + 1] = e end
    end
    return exact[1] and exact or unknown[1] and unknown or nil
end

-- Bester Eintrag für ein Item; bevorzugt gleiches Itemlevel. sourceId: Ausgangsitem eines Setteils
function EL:FindUpgrade(itemId, ilvl, sourceId)
    local list = self:GetUpgradeList(itemId)
    if list and sourceId then list = withSource(list, sourceId) end
    if not list then return nil end
    if ilvl then
        for _, e in ipairs(list) do
            if e.item.ilvl == ilvl and e.inst.kind ~= "bonus" then return e, list end
        end
        for _, e in ipairs(list) do
            if e.item.ilvl == ilvl then return e, list end
        end
    end
    for _, e in ipairs(list) do
        if e.inst.kind ~= "bonus" then return e, list end
    end
    return list[1], list
end

local function currentSpecName()
    if GetSpecialization and GetSpecializationInfo then
        local idx = GetSpecialization()
        if idx then
            local _, name = GetSpecializationInfo(idx)
            return name
        end
    end
end

local function specMatches(profileSpec, specName)
    if not profileSpec or not specName then return false end
    return norm(profileSpec):find(norm(specName), 1, true) ~= nil
end

-- Alle Profile, sortiert: eigener Charakter zuerst, dann Name/Spec
function EL:GetProfiles()
    local list = {}
    if not self.db then return list end
    local pName = self:GetPlayerKey()
    for key, profile in pairs(self.db.profiles) do
        list[#list + 1] = { key = key, profile = profile, own = norm(profile.name) == norm(pName) }
    end
    table.sort(list, function(a, b)
        if a.own ~= b.own then return a.own end
        local an, bn = norm(a.profile.name), norm(b.profile.name)
        if an ~= bn then return an < bn end
        return (a.profile.spec or "") < (b.profile.spec or "")
    end)
    return list
end

-- Spec-Icon zu "Elemental Shaman" (Raidbots-Schreibweise) suchen; Fallback: Klassen-Atlas
local specIconCache = {}
function EL:GetSpecIcon(profile)
    if not profile then return nil end
    local spec = profile.spec and norm(profile.spec)
    if spec and specIconCache[spec] ~= nil then return specIconCache[spec] or nil end
    local icon
    if spec and GetNumClasses and GetClassInfo and GetNumSpecializationsForClassID and GetSpecializationInfoForClassID then
        for c = 1, GetNumClasses() do
            local className, classFile, classID = GetClassInfo(c)
            if classID then
                for i = 1, GetNumSpecializationsForClassID(classID) do
                    local _, specName, _, specIcon = GetSpecializationInfoForClassID(classID, i)
                    if specName and className and (norm(specName .. " " .. className) == spec
                        or (profile.class and norm(profile.class) == norm(classFile) and spec:find(norm(specName), 1, true) == 1)) then
                        icon = specIcon
                        break
                    end
                end
            end
            if icon then break end
        end
        -- eigener Charakter: aktuelle Spec, falls der Name (andere Clientsprache) nicht passt
        if not icon and norm(profile.name) == norm(self:GetPlayerKey()) and GetSpecialization then
            local idx = GetSpecialization()
            local _, sName, _, sIcon = GetSpecializationInfo(idx or 0)
            if sName and spec:find(norm(sName), 1, true) then icon = sIcon end
        end
    end
    if spec then specIconCache[spec] = icon or false end
    if icon then return icon, false end
    if profile.class then return "classicon-" .. tostring(profile.class):lower(), true end
    return nil
end

-- Inline-Textur für Menüs/Texte
function EL:GetSpecIconMarkup(profile, size)
    local icon, isAtlas = self:GetSpecIcon(profile)
    size = size or 14
    if not icon then return "" end
    if isAtlas then return ("|A:%s:%d:%d|a "):format(icon, size, size) end
    return ("|T%s:%d:%d:0:0:64:64:5:59:5:59|t "):format(tostring(icon), size, size)
end

EL.CurrentSpecName = currentSpecName
EL.SpecMatches = specMatches

function EL:GetProfileLabel(profile)
    if not profile then return "" end
    local spec = profile.spec and profile.spec:gsub("%s+%S+$", "") or nil -- "Elemental Shaman" -> "Elemental"
    return (profile.name or "?") .. (spec and spec ~= "" and (" · " .. spec) or "")
end

function EL:SetActiveProfile(key)
    if not self.db then return end
    local pName, pRealm = self:GetPlayerKey()
    self.db.selected = self.db.selected or {}
    self.db.selected[pName .. "-" .. pRealm .. "|" .. (currentSpecName() or "")] = key
    self:InvalidateIndex()
    if self.UI and self.UI.Refresh and self.UI.frame then self.UI:Refresh() end
end

-- Bewusst gewähltes Profil, sonst das des eingeloggten Charakters. Ohne eigene Daten nil:
-- Werte anderer Charaktere erscheinen nur, wenn man sie im Menü auswählt.
function EL:GetActiveProfile()
    local db = self.db
    if not db then return nil end
    local pName, pRealm = self:GetPlayerKey()
    local sel = db.selected and db.selected[pName .. "-" .. pRealm .. "|" .. (currentSpecName() or "")]
    if sel and db.profiles[sel] then return db.profiles[sel], sel end
    -- eigener Charakter: passende Spezialisierung bevorzugen, sonst neuester Import
    local spec = currentSpecName()
    local best, bestKey, bestScore
    for key, profile in pairs(db.profiles) do
        if norm(profile.name) == norm(pName) then
            local score = 0
            if norm(profile.realm) == norm(pRealm) or profile.realm == nil or profile.realm == "" then score = score + 4 end
            if specMatches(profile.spec, spec) then score = score + 2 end
            local upd = profile.updated or 0
            if not bestScore or score > bestScore or (score == bestScore and upd > (best.updated or 0)) then
                best, bestKey, bestScore = profile, key, score
            end
        end
    end
    return best, bestKey
end

------------------------------------------------------------------------
-- Normalisierung
------------------------------------------------------------------------

-- Sortiert Items, entfernt Nicht-Upgrades und Duplikate, berechnet bestPct.
function EL:FinalizeInstance(inst, baseDps)
    local best = {}
    for _, it in ipairs(inst.items or {}) do
        local itemId = tonumber(it.itemId or it.id)
        local dps = tonumber(it.dps) or 0
        local pct = tonumber(it.pct)
        if (not pct) and baseDps and baseDps > 0 then pct = dps / baseDps * 100 end
        pct = pct or 0
        if itemId and dps > 0 then
            local enc = tonumber(it.encounterId) or 0
            -- Setteile behalten am Katalysator die Werte des Ausgangsitems: je Ausgangsitem ein Eintrag
            local source = tonumber(it.sourceId)
            local k = itemId .. ":" .. enc .. ":" .. (source or 0)
            if not best[k] or best[k].dps < dps then
                best[k] = {
                    itemId = itemId,
                    sourceId = source,
                    encounterId = enc,
                    encounter = it.encounter,
                    name = it.name,
                    ilvl = tonumber(it.ilvl),
                    slot = it.slot,
                    bonusIds = it.bonusIds,
                    dps = dps,
                    pct = pct,
                }
            end
        end
    end
    local list = {}
    for _, v in pairs(best) do list[#list + 1] = v end
    table.sort(list, function(a, b)
        if a.dps ~= b.dps then return a.dps > b.dps end
        return a.itemId < b.itemId
    end)
    inst.items = list
    inst.bestPct = list[1] and list[1].pct or 0
    inst.bestDps = list[1] and list[1].dps or 0
    return inst
end

local VALID_KIND = { raid = true, dungeon = true, bonus = true }

-- Bonusrolls gibt es evtl. nur in dieser Season. Auf false setzen, um den
-- Reiter komplett zu entfernen; ingame per /eloot bonus ein-/ausblendbar.
EL.FEATURES = EL.FEATURES or { bonusRolls = true }

function EL:IsBonusEnabled()
    if not EL.FEATURES.bonusRolls then return false end
    return not (self.db and self.db.ui and self.db.ui.hideBonus)
end

local function normalizeSource(src, difficulty)
    src = type(src) == "string" and src:lower() or ""
    if src == "raid" or src == "dungeon" then return src end
    if type(difficulty) == "string" and difficulty:find("^dungeon") then return "dungeon" end
    return "raid"
end

local function normalizeKind(k, difficulty)
    k = type(k) == "string" and k:lower() or ""
    if k == "mythicplus" or k == "mplus" or k == "m+" or k == "dungeons" then k = "dungeon" end
    if k == "bonusroll" or k == "bonus-roll" or k == "bonusrolls" then k = "bonus" end
    if VALID_KIND[k] then return k end
    if type(difficulty) == "string" and (difficulty:find("mythic%-plus") or difficulty:find("^dungeon")) then
        return "dungeon"
    end
    return "raid"
end

------------------------------------------------------------------------
-- Import
------------------------------------------------------------------------

-- Liefert das dekodierte Payload-Table oder nil, Fehlermeldung.
function EL:DecodeImportString(text)
    if type(text) ~= "string" then return nil, L.ERR_NO_TEXT end
    text = trim(text)
    if text == "" then return nil, L.ERR_EMPTY end
    local body
    if text:sub(1, #EL.PREFIX) == EL.PREFIX then
        body = text:sub(#EL.PREFIX + 1)
    elseif text:match("^RBDT%d+:") then
        return nil, L.ERR_VERSION:format(text:match("^(RBDT%d+):"))
    elseif EL.IsQELive(text) then
        local ok, report = DeserializeJSON(EL.UnwrapQELive(text))
        if not ok or type(report) ~= "table" then return nil, L.QE_BROKEN end
        return self:ConvertQELive(report)
    elseif text:sub(1, 1) == "{" then
        body = nil -- rohes JSON (Debug)
    elseif EL.IsRaidbotsCSV(text) then
        return self:DecodeRaidbotsCSV(text)
    elseif EL.MatchReportLink(text) then
        return nil, L.ERR_LINK
    elseif EL.MatchQELink(text) then
        return nil, L.QE_LINK_ONLY
    else
        return nil, L.ERR_PREFIX:format(EL.PREFIX)
    end

    local json
    if body then
        local raw = DecodeBase64(body)
        if not raw or raw == "" then return nil, L.ERR_BASE64 end
        local err
        json, err = Decompress(raw)
        if not json then return nil, err end
    else
        json = text
    end

    local ok, data = DeserializeJSON(json)
    if not ok or type(data) ~= "table" then
        return nil, L.ERR_JSON:format(tostring(data))
    end
    if data.simbot or data.sim then return nil, L.ERR_DATA_JSON end
    if tonumber(data.v) ~= 1 then
        return nil, L.ERR_PAYLOAD_VERSION:format(tostring(data.v))
    end
    if type(data.reports) ~= "table" then
        return nil, L.ERR_NO_REPORTS
    end
    return data
end

-- Importiert einen String. Rückgabe: true, Zusammenfassung | false, Fehler
function EL:Import(text)
    local data, err = self:DecodeImportString(text)
    if not data then return false, err end

    local char = type(data.character) == "table" and data.character or {}
    local pName, pRealm = self:GetPlayerKey()
    local name = (type(char.name) == "string" and char.name ~= "") and char.name or pName
    local realm = (type(char.realm) == "string" and char.realm ~= "") and char.realm or pRealm
    local spec = type(char.spec) == "string" and char.spec ~= "" and char.spec or nil
    local key = name .. "-" .. realm .. (spec and ("|" .. spec) or "")

    -- vorhandenes Profil (gleicher Name/Realm und gleiche Spec) wiederverwenden
    for k, p in pairs(self.db.profiles) do
        if norm(p.name) == norm(name) and norm(p.realm) == norm(realm)
            and (p.spec == nil or spec == nil or norm(p.spec) == norm(spec)) then
            key = k
            break
        end
    end

    local profile = self.db.profiles[key] or { instances = {} }
    profile.name = name
    profile.realm = realm
    profile.class = char.class or profile.class
    profile.spec = spec or profile.spec
    if type(char.equipped) == "table" then profile.equipped = char.equipped end
    profile.updated = tonumber(data.generatedAt) or (time and time()) or 0
    if data.replace == true then profile.instances = {} end

    local nInst, nItems = 0, 0
    for _, r in ipairs(data.reports) do
        local instanceId = tonumber(r.instanceId)
        if instanceId then
            local kind = normalizeKind(r.kind, r.difficulty)
            local diff = r.difficulty and tostring(r.difficulty) or ""
            local baseDps = tonumber(r.baseDps)
            local inst = {
                instanceId = instanceId,
                kind = kind,
                difficulty = diff,
                name = r.instanceName,
                reportId = r.reportId or r.id,
                baseDps = baseDps,
                metric = r.metric,
                content = r.content,
                simmedAt = tonumber(r.simmedAt),
                itemCount = tonumber(r.itemCount),
                encounterItemCounts = type(r.encounterItemCounts) == "table" and r.encounterItemCounts or nil,
                items = type(r.items) == "table" and r.items or {},
            }
            if kind == "bonus" then inst.source = normalizeSource(r.source, diff) end
            self:FinalizeInstance(inst, baseDps)
            local instKey = kind .. ":" .. instanceId .. ":" .. diff
            if EL.KeepOldQE(profile.instances[instKey], inst) then inst = profile.instances[instKey] end
            profile.instances[instKey] = inst
            nInst = nInst + 1
            nItems = nItems + #inst.items
        end
    end
    if nInst == 0 then return false, L.ERR_NO_USABLE end

    local newest = 0
    for _, inst in pairs(profile.instances) do
        if (inst.simmedAt or 0) > newest then newest = inst.simmedAt end
    end
    profile.simmedAt = newest > 0 and newest or profile.updated
    self.db.profiles[key] = profile
    self.db.lastImported = key
    -- Auswahl zurücksetzen: danach gewinnt automatisch das Profil der aktiven Spec
    self.db.selected = nil
    self:InvalidateIndex()
    if self.ShareWithGroup then self:ShareWithGroup(2) end
    local msg = L.IMPORT_OK:format(nInst, nItems, name)
    if (tonumber(data.skipped) or 0) > 0 then msg = msg .. " " .. L.CSV_SKIPPED:format(data.skipped) end
    return true, msg
end

function EL:WipeAll()
    if not self.db then return end
    wipe(self.db.profiles)
    self.db.lastImported = nil
    self.db.selected = nil
    self:InvalidateIndex()
end

------------------------------------------------------------------------
-- Datenzugriff für die UI
------------------------------------------------------------------------

function EL:GetInstanceName(inst)
    if inst.name and inst.name ~= "" then return inst.name end
    if EJ_GetInstanceInfo then
        local ok, name = pcall(EJ_GetInstanceInfo, inst.instanceId)
        if ok and name then return name end
    end
    return L.INSTANCE_N:format(tostring(inst.instanceId))
end

-- Einheit der Werte: Raidbots liefert DPS, QE Live (Heiler) HPS
function EL.MetricLabel(inst)
    return inst and inst.metric == "hps" and "HPS" or "DPS"
end

-- Instanzen eines Typs ("raid" | "dungeon"), sortiert nach bestem Upgrade (%)
function EL:GetInstances(kind)
    local profile = self:GetActiveProfile()
    local list = {}
    if not profile then return list, nil end
    for key, inst in pairs(profile.instances or {}) do
        if inst.kind == kind then
            inst._key = key
            list[#list + 1] = inst
        end
    end
    table.sort(list, function(a, b)
        if (a.bestPct or 0) ~= (b.bestPct or 0) then return (a.bestPct or 0) > (b.bestPct or 0) end
        return self:GetInstanceName(a) < self:GetInstanceName(b)
    end)
    return list, profile
end

------------------------------------------------------------------------
-- Events & Slash-Befehle
------------------------------------------------------------------------

if CreateFrame then
    local f = CreateFrame("Frame")
    f:RegisterEvent("ADDON_LOADED")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(self, event, name)
        if event == "ADDON_LOADED" and name == ADDON_NAME then
            EL:InitDB()
            self:UnregisterEvent("ADDON_LOADED")
        elseif event == "PLAYER_LOGIN" then
            EL:MigrateLegacy()
        end
    end)

    StaticPopupDialogs["EASIILOOT_DISCORD"] = {
        text = "%s",
        button1 = CLOSE or OKAY,
        hasEditBox = true,
        editBoxWidth = 260,
        OnShow = function(self)
            local eb = self.editBox or self.EditBox
            eb:SetText(EL.DISCORD_URL)
            eb:HighlightText()
            eb:SetFocus()
        end,
        EditBoxOnTextChanged = function(eb)
            if eb:GetText() ~= EL.DISCORD_URL then eb:SetText(EL.DISCORD_URL) eb:HighlightText() end
        end,
        EditBoxOnEscapePressed = function(eb) eb:GetParent():Hide() end,
        EditBoxOnEnterPressed = function(eb) eb:GetParent():Hide() end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }

    SLASH_EASIILOOT1 = "/easiiloot"
    SLASH_EASIILOOT2 = "/eloot"
    SlashCmdList["EASIILOOT"] = function(msg)
        msg = trim(msg or ""):lower()
        if msg == "raid" or msg == "raids" then
            EL:ShowUI("raid")
        elseif msg == "dungeon" or msg == "dungeons" or msg == "mplus" then
            EL:ShowUI("dungeon")
        elseif msg == "import" then
            EL:ShowUI("import")
        elseif msg == "bis" then
            EL:ShowUI("bis")
        elseif msg == "plan" then
            EL:ShowUI("plan")
        elseif msg == "tooltip" or msg == "loot" then
            local field = msg == "tooltip" and "tooltip" or "lootPopup"
            EL.db.ui[field] = EL.db.ui[field] == false
            local name = msg == "tooltip" and L.OPT_TOOLTIP or L.OPT_LOOT
            print(EL:Tag() .. (EL.db.ui[field] and L.TOGGLE_ON or L.TOGGLE_OFF):format(name))
        elseif msg == "lfg" then
            EL.db.ui.lfg = EL.db.ui.lfg == false
            EL:RefreshLFG()
            print(EL:Tag() .. (EL.db.ui.lfg and L.TOGGLE_ON or L.TOGGLE_OFF):format(L.OPT_LFG))
        elseif msg == "settings" or msg == "config" then
            EL:ShowUI("settings")
        elseif msg == "group" then
            EL:ShowUI("group")
        elseif msg == "grouptest" then
            EL:InjectGroupTest()
            EL:ShowUI("group")
        elseif msg == "owned" then
            EL.db.ui.hideOwned = not EL.db.ui.hideOwned
            print(EL:Tag() .. (EL.db.ui.hideOwned and L.TOGGLE_ON or L.TOGGLE_OFF):format(L.OPT_OWNED))
            if EL.UI and EL.UI.frame then EL.UI:Refresh() end
        elseif msg == "testloot" then
            -- drei Test-Drops mit unterschiedlichen Empfängern
            local n = 0
            for id in pairs(EL:GetUpgradeIndex()) do
                n = n + 1
                local _, link = C_Item.GetItemInfo(id)
                EL.TestLootPopup(link, id, n == 1 and UnitName("player") or ("Testspieler" .. n))
                if n >= 3 then break end
            end
        elseif msg == "roll" then
            EL.db.ui.rolls = EL.db.ui.rolls == false
            EL:RefreshRolls()
            print(EL:Tag() .. (EL.db.ui.rolls and L.TOGGLE_ON or L.TOGGLE_OFF):format(L.OPT_ROLLS))
        elseif msg == "testroll" then
            EL:ToggleRollTest()
        elseif msg == "bonus" then
            EL:ToggleBonusTab()
        elseif msg == "minimap" then
            EL:ToggleMinimapButton()
        elseif msg == "news" then
            EL:ShowNews()
        elseif msg == "discord" then
            EL:ShowDiscord()
        elseif msg == "de" or msg == "en" then
            EL:SetLanguage(msg)
        else
            EL:ToggleUI()
        end
    end
end

-- Discord-Link: WoW kann keine URLs öffnen, daher ein Feld zum Kopieren.
function EL:ShowDiscord()
    print(EL:Tag() .. "Discord: |cff58a6ff" .. EL.DISCORD_URL .. "|r")
    StaticPopup_Show("EASIILOOT_DISCORD", L.DISCORD_POPUP)
end

function EL:SetLanguage(lang)
    if not self.db then self:InitDB() end
    self.db.ui.lang = lang
    ns.SetLocale(lang)
    if self.UI and self.UI.ApplyLocale then self.UI:ApplyLocale() end
end

function EL:ToggleBonusTab()
    if not self.db then self:InitDB() end
    if not EL.FEATURES.bonusRolls then return end
    self.db.ui.hideBonus = not self.db.ui.hideBonus
    print(EL:Tag() .. (self.db.ui.hideBonus and L.BONUS_HIDDEN or L.BONUS_SHOWN))
    if self.UI and self.UI.UpdateChrome and self.UI.frame then
        if self.db.ui.hideBonus and self.UI.current == "bonus" then self.UI:SelectTab("dungeon") end
        self.UI:UpdateChrome()
    end
end

function EasiiLoot_OnCompartmentClick()
    EL:ToggleUI()
end
