-- EasiiLoot: Upgrades mit Gruppenmitgliedern teilen (Addon-Channel)
local ADDON_NAME, ns = ...
local EL = ns.EL
local L = ns.L

local PREFIX = "EasiiLoot"
local PROTO = "1"
EL.group = EL.group or {}      -- [name] = { spec, class, d = {[instanceId]=pct}, r = {[encounterId]=pct}, t }
local pending = {}             -- im Empfang befindliche Daten

local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

local function groupChannel()
    if IsInGroup and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
end

local function shortName(n)
    if not n then return nil end
    return Ambiguate and Ambiguate(n, "short") or n
end

-- Eigener Mythic+-Schlüssel: mapID (Challenge-Map), Stufe
function EL:GetOwnKeystone()
    if not (C_MythicPlus and C_MythicPlus.GetOwnedKeystoneChallengeMapID) then return nil end
    local map = C_MythicPlus.GetOwnedKeystoneChallengeMapID()
    local lvl = C_MythicPlus.GetOwnedKeystoneLevel and C_MythicPlus.GetOwnedKeystoneLevel()
    if map and map > 0 and lvl and lvl > 0 then return map, lvl end
end

-- Challenge-Map -> EJ-Instanz-ID (über den Namen) und Anzeigename
local mapCache = {}
function EL:ResolveKeystoneMap(mapId)
    if not mapId then return nil end
    if mapCache[mapId] then return mapCache[mapId].instanceId, mapCache[mapId].name end
    local name = C_ChallengeMode and C_ChallengeMode.GetMapUIInfo and C_ChallengeMode.GetMapUIInfo(mapId)
    local instanceId
    if name and EJ_GetInstanceInfo then
        local want = EL.norm(name)
        for id in pairs(EL.PORTS or {}) do
            local ok, ejName = pcall(EJ_GetInstanceInfo, id)
            if ok and ejName and EL.norm(ejName) == want then instanceId = id break end
        end
        if not instanceId then
            local profile = self:GetActiveProfile()
            for _, inst in pairs(profile and profile.instances or {}) do
                if inst.kind == "dungeon" and EL.norm(self:GetInstanceName(inst)) == want then instanceId = inst.instanceId break end
            end
        end
    end
    mapCache[mapId] = { instanceId = instanceId, name = name }
    return instanceId, name
end

-- Zusammenfassung des eigenen aktiven Profils: bestes Upgrade pro Dungeon und pro Raidboss
function EL:GetShareSummary()
    local profile = self:GetActiveProfile()
    if not profile then return nil end
    local d, r = {}, {}
    for _, inst in pairs(profile.instances or {}) do
        if inst.kind == "dungeon" then
            local best = 0
            for _, it in ipairs(inst.items) do
                if not self:IsCovered(it) then best = math.max(best, it.pct or 0) end
            end
            d[inst.instanceId] = math.max(d[inst.instanceId] or 0, best)
        elseif inst.kind == "raid" then
            for _, it in ipairs(inst.items) do
                local enc = it.encounterId
                if enc and enc > 0 and not self:IsCovered(it) then r[enc] = math.max(r[enc] or 0, it.pct or 0) end
            end
            for enc in pairs(inst.encounterItemCounts or {}) do
                enc = tonumber(enc)
                if enc and enc > 0 then r[enc] = r[enc] or 0 end
            end
        end
    end
    local keyMap, keyLevel = self:GetOwnKeystone()
    return { spec = profile.spec, class = profile.class, d = d, r = r, t = profile.simmedAt or profile.updated,
        keyMap = keyMap, keyLevel = keyLevel }
end

local function encodeMap(m)
    local parts = {}
    for id, pct in pairs(m) do parts[#parts + 1] = id .. ":" .. math.floor((pct or 0) * 100 + 0.5) end
    table.sort(parts)
    return parts
end

local function canSend()
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return false end
    if C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and locked then return false end
    end
    return true
end

-- Nachrichten: H|proto|spec|class|time  D|id:pct,...  R|id:pct,...  E  sowie Q (Anfrage)
local sendTimer
function EL:ShareWithGroup(delay)
    if not C_Timer or not groupChannel() then return end
    if EL.db and EL.db.ui.shareGroup == false then return end
    if sendTimer then sendTimer:Cancel() end
    sendTimer = C_Timer.NewTimer(delay or 2, function()
        sendTimer = nil
        local chan = groupChannel()
        if not chan or not canSend() then return end
        local s = EL:GetShareSummary()
        if not s then return end
        local msgs = { table.concat({ "H", PROTO, s.spec or "", s.class or "", tostring(s.t or 0),
            tostring(s.keyMap or ""), tostring(s.keyLevel or "") }, "|") }
        for _, kind in ipairs({ "D", "R" }) do
            local line = kind .. "|"
            for _, p in ipairs(encodeMap(kind == "D" and s.d or s.r)) do
                if #line + #p + 1 > 240 then msgs[#msgs + 1] = line line = kind .. "|" end
                line = line .. p .. ","
            end
            if line ~= kind .. "|" then msgs[#msgs + 1] = line end
        end
        msgs[#msgs + 1] = "E"
        for i, m in ipairs(msgs) do
            C_Timer.After((i - 1) * 0.25, function()
                if canSend() then pcall(C_ChatInfo.SendAddonMessage, PREFIX, m, chan) end
            end)
        end
    end)
end

local function requestFromGroup()
    local chan = groupChannel()
    if chan and canSend() then pcall(C_ChatInfo.SendAddonMessage, PREFIX, "Q", chan) end
end
EL.RequestGroupData = requestFromGroup

------------------------------------------------------------------------
-- Versions-Check: "V|1.0.4" an Gruppe und Gilde. Hat jemand eine neuere
-- Version, kommt einmal pro Sitzung ein Hinweis im Chat.
------------------------------------------------------------------------
local function myVersion()
    return C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME or "EasiiLoot", "Version")
end
local function parseVersion(v)
    if type(v) ~= "string" then return nil end
    local a, b, c = v:match("^(%d+)%.(%d+)%.?(%d*)")
    if not a then return nil end
    return tonumber(a) * 1000000 + tonumber(b) * 1000 + (tonumber(c) or 0)
end
EL.ParseVersion = parseVersion
local outdatedWarned = false
local lastVersionSend = {}
local function sendVersion(chan)
    local v = myVersion()
    if not v or not chan or not canSend() then return end
    local now = GetTime and GetTime() or 0
    if lastVersionSend[chan] and now - lastVersionSend[chan] < 60 then return end
    lastVersionSend[chan] = now
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, "V|" .. v, chan)
end
EL.SendVersion = sendVersion
local function onVersion(theirs, chan)
    local mine = parseVersion(myVersion())
    local other = parseVersion(theirs)
    if not mine or not other then return end
    if other > mine and not outdatedWarned then
        outdatedWarned = true
        local L = ns.L
        print("|c" .. (ns.accentHex or "ffe6384a") .. "EasiiLoot|r: " .. L.OUTDATED:format(myVersion(), theirs))
    elseif other < mine and chan then
        -- Der andere ist veraltet: ihm unsere Version schicken, damit er den Hinweis bekommt
        if C_Timer then C_Timer.After(1 + math.random() * 3, function() sendVersion(chan) end) end
    end
end
EL.OnVersionMessage = onVersion

local function parseMap(body, into)
    for id, v in body:gmatch("(%d+):(%d+)") do into[tonumber(id)] = tonumber(v) / 100 end
end

local function onAddonMessage(prefix, msg, chan, sender)
    if prefix ~= PREFIX or isSecret(msg) or isSecret(sender) then return end
    local name = shortName(sender)
    if not name or name == (UnitName and UnitName("player")) then return end
    local kind, body = msg:match("^(%a)|?(.*)$")
    if kind == "V" then
        local c = (chan == "GUILD" or chan == "PARTY" or chan == "RAID" or chan == "INSTANCE_CHAT") and chan or nil
        onVersion(body, c)
    elseif kind == "Q" then
        EL:ShareWithGroup(1 + math.random())
    elseif kind == "H" then
        local proto, spec, class, t, keyMap, keyLevel = strsplit("|", body)
        if proto ~= PROTO then return end
        pending[name] = { spec = spec ~= "" and spec or nil, class = class ~= "" and class or nil,
            t = tonumber(t), d = {}, r = {}, keyMap = tonumber(keyMap), keyLevel = tonumber(keyLevel) }
    elseif (kind == "D" or kind == "R") and pending[name] then
        parseMap(body, kind == "D" and pending[name].d or pending[name].r)
    elseif kind == "E" and pending[name] then
        pending[name].received = time and time() or 0
        EL.group[name] = pending[name]
        pending[name] = nil
        if EL.UI and EL.UI.frame and EL.UI.frame:IsShown() then EL.UI:Refresh() end
    end
end

-- Gruppenmitglieder (ohne mich), mit Info ob Daten vorliegen
function EL:GetGroupMembers()
    local list = {}
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if n == 0 then
        for name, data in pairs(EL.group) do if data.test then list[#list + 1] = name end end
        return list
    end
    local raid = IsInRaid and IsInRaid()
    for i = 1, n do
        local unit = raid and ("raid" .. i) or ("party" .. i)
        if not raid and i == n then break end -- party1..party(n-1)
        local name = UnitName(unit)
        if name and not isSecret(name) and name ~= UnitName("player") then list[#list + 1] = name end
    end
    for name, data in pairs(EL.group) do
        if data.test then list[#list + 1] = name end
    end
    return list
end

-- Testdaten, um die Ansicht ohne Gruppe zu prüfen (/eloot grouptest)
function EL:InjectGroupTest()
    local mine = self:GetShareSummary() or { d = {}, r = {} }
    local function jitter(m, f)
        local out = {}
        for id, pct in pairs(m) do out[id] = math.max(0, pct * f + ((id % 7) / 10)) end
        return out
    end
    -- Test-Keys: zwei echte Challenge-Maps aus der aktuellen Rotation, falls verfügbar
    local maps = C_ChallengeMode and C_ChallengeMode.GetMapTable and C_ChallengeMode.GetMapTable() or {}
    EL.group["Testheiler"] = { spec = "Restoration Druid", d = jitter(mine.d, 0.5), r = jitter(mine.r, 0.8), test = true, received = time(),
        keyMap = maps[1], keyLevel = maps[1] and 12 }
    EL.group["Testtank"] = { spec = "Protection Warrior", d = jitter(mine.d, 1.4), r = jitter(mine.r, 0.3), test = true, received = time(),
        keyMap = maps[2], keyLevel = maps[2] and 10 }
end

if CreateFrame then
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("CHAT_MSG_ADDON")
    ev:RegisterEvent("GROUP_ROSTER_UPDATE")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:RegisterEvent("BAG_UPDATE_DELAYED")
    ev:RegisterEvent("CHALLENGE_MODE_COMPLETED")
    local wasGrouped, lastKey = false, nil
    ev:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_ADDON" then
            pcall(onAddonMessage, ...)
        elseif event == "BAG_UPDATE_DELAYED" or event == "CHALLENGE_MODE_COMPLETED" then
            -- Key geändert (neu, hoch-/runtergestuft): Gruppe informieren
            local m, l = EL:GetOwnKeystone()
            local k = tostring(m) .. ":" .. tostring(l)
            if lastKey and k ~= lastKey then EL:ShareWithGroup(3) end
            lastKey = k
        else
            local grouped = groupChannel() ~= nil
            if event == "PLAYER_ENTERING_WORLD" and C_Timer then
                C_Timer.After(15, function()
                    if IsInGuild and IsInGuild() then sendVersion("GUILD") end
                end)
            end
            if grouped and C_Timer then C_Timer.After(5, function() sendVersion(groupChannel()) end) end
            if grouped then
                -- Daten von Leuten, die nicht mehr in der Gruppe sind, entfernen
                local present = {}
                for _, n in ipairs(EL:GetGroupMembers()) do present[n] = true end
                for n, data in pairs(EL.group) do if not present[n] and not data.test then EL.group[n] = nil end end
                EL:ShareWithGroup(3)
                if not wasGrouped then C_Timer.After(4, requestFromGroup) end
            else
                for n, data in pairs(EL.group) do if not data.test then EL.group[n] = nil end end
            end
            wasGrouped = grouped
        end
    end)
end
