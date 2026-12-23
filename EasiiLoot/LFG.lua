-- EasiiLoot: Sim-Upgrade in Blizzards Gruppensuche (Prototyp für 1.1)
-- Zeigt an jeder Gruppe das beste Upgrade und den Schnitt pro Drop, im Tooltip die Items.
-- Es wird nur angezeigt: keine Sortierung, kein Filter, keine Felder auf Blizzards Frames
-- (sonst droht Taint beim Anmelden).
local ADDON_NAME, ns = ...
local EL = ns.EL
local L = ns.L

local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local MAX_ITEMS = 4 -- Items im Tooltip

local function isSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) or false
end

-- difficultyID der Aktivität -> Schwierigkeit im Raidbots-Report
local RAID_DIFF = { [14] = "normal", [15] = "heroic", [16] = "mythic", [17] = "lfr" }

------------------------------------------------------------------------
-- Aktivität -> importierte Instanz
------------------------------------------------------------------------

local function journalInstance(mapID)
    if not mapID or not (C_EncounterJournal and C_EncounterJournal.GetInstanceForGameMap) then return nil end
    local ok, id = pcall(C_EncounterJournal.GetInstanceForGameMap, mapID)
    return ok and id or nil
end

local function sameInstance(inst, journalId, activityName)
    if journalId and journalId == inst.instanceId then return true end
    -- Fallback über den Namen, z. B. "Ruby Life Pools (Mythic Keystone)"
    local want = EL.norm(activityName)
    if want == "" then return false end
    local names = { inst.name }
    if EJ_GetInstanceInfo then
        local ok, n = pcall(EJ_GetInstanceInfo, inst.instanceId)
        if ok then names[#names + 1] = n end
    end
    for _, n in pairs(names) do
        n = EL.norm(n)
        if n ~= "" and want:find(n, 1, true) then return true end
    end
    return false
end

-- Die Schlüsselstufe einer Gruppe ist für Addons nicht lesbar. M+-Gruppen bekommen daher
-- den Wert der gesimmten Stufe, die der Tooltip nennt.
local function sameDifficulty(inst, info)
    local diff = tostring(inst.difficulty or ""):lower()
    if inst.kind == "dungeon" then
        if not info.isMythicPlusActivity then return false end
        return diff == "" or diff:find("%d") ~= nil or diff:find("plus") ~= nil
    end
    local want = RAID_DIFF[info.difficultyID]
    return want ~= nil and diff:find(want, 1, true) ~= nil
end

local function isKilled(it, killed)
    if not killed then return false end
    if it.encounter and killed[EL.norm(it.encounter)] then return true end
    if it.encounterId and EJ_GetEncounterInfo then
        local ok, name = pcall(EJ_GetEncounterInfo, it.encounterId)
        if ok and name and killed[EL.norm(name)] then return true end
    end
    return false
end

-- Loot-Pool der noch lebenden Bosse; nil, wenn der Import keine Anzahl enthält
local function poolSize(inst, killed)
    if inst.kind == "dungeon" then return inst.itemCount end
    local counts = inst.encounterItemCounts
    if not counts then return nil end
    local n = 0
    for enc, c in pairs(counts) do
        if not isKilled({ encounterId = tonumber(enc) }, killed) then n = n + (tonumber(c) or 0) end
    end
    return n
end

-- info = GroupFinderActivityInfo, killed = Set normalisierter Bossnamen oder nil.
-- Liefert { best, avg|nil, items, inst } oder nil, wenn es für diese Aktivität keinen Sim gibt.
function EL:GetActivityUpgrade(info, killed)
    local profile = self:GetActiveProfile()
    if not profile or not info then return nil end
    local journalId = journalInstance(info.mapID)
    local result
    for _, inst in pairs(profile.instances or {}) do
        if (inst.kind == "dungeon" or inst.kind == "raid")
            and sameDifficulty(inst, info) and sameInstance(inst, journalId, info.fullName) then
            local items, sum = {}, 0
            for _, it in ipairs(inst.items or {}) do -- schon nach Gewinn sortiert
                if not self:IsCovered(it) and not isKilled(it, killed) then
                    items[#items + 1] = it
                    sum = sum + (it.pct or 0)
                end
            end
            local n = poolSize(inst, killed)
            local r = { inst = inst, items = items, best = items[1] and items[1].pct or 0,
                avg = n and n > 0 and sum / n or nil }
            -- Vault-Sims haben ein höheres Itemlevel als der Drop, daher nur als Notlösung
            r.vault = tostring(inst.difficulty):find("vault", 1, true) ~= nil
            if not result or (result.vault and not r.vault)
                or (r.vault == result.vault and r.best > result.best) then result = r end
        end
    end
    return result
end

-- Bestes Upgrade aller Instanzen desselben Typs, Maßstab für die Farbe
function EL:GetBestOfKind(kind, difficulty)
    local profile = self:GetActiveProfile()
    local best = 0
    for _, inst in pairs(profile and profile.instances or {}) do
        if inst.kind == kind and (kind == "dungeon" or inst.difficulty == difficulty) then
            for _, it in ipairs(inst.items or {}) do
                if (it.pct or 0) > best and not self:IsCovered(it) then best = it.pct end
            end
        end
    end
    return best
end

local function upgradeForResult(resultID)
    if not resultID or not C_LFGList.HasSearchResultInfo(resultID) then return nil end
    local res = C_LFGList.GetSearchResultInfo(resultID)
    -- Im Chat-Lockdown (Bosskampf, laufender Key, PvP) sind die Felder geheim
    if not res or isSecret(res) or isSecret(res.activityIDs) then return nil end
    local activityID = res.activityIDs and res.activityIDs[1]
    if not activityID or isSecret(activityID) then return nil end
    local info = C_LFGList.GetActivityInfoTable(activityID)
    if not info then return nil end
    local killed
    if RAID_DIFF[info.difficultyID] and C_LFGList.GetSearchResultEncounterInfo then
        local names = C_LFGList.GetSearchResultEncounterInfo(resultID)
        if names and not isSecret(names) then
            for _, n in ipairs(names) do
                if not isSecret(n) then killed = killed or {} killed[EL.norm(n)] = true end
            end
        end
    end
    return EL:GetActivityUpgrade(info, killed)
end

local function enabled()
    return EL.db and EL.db.ui.lfg ~= false
end

------------------------------------------------------------------------
-- Anzeige in der Liste
------------------------------------------------------------------------

local badges = setmetatable({}, { __mode = "k" }) -- Listenzeile -> FontString

local function badgeColor(up)
    if up.best <= 0 then return 0.5, 0.5, 0.53 end
    local ratio = up.best / math.max(EL:GetBestOfKind(up.inst.kind, up.inst.difficulty), 0.001)
    if ratio >= 0.7 then return 0.35, 0.9, 0.45 end
    if ratio >= 0.35 then return 0.95, 0.8, 0.3 end
    return 0.72, 0.72, 0.75
end

local function updateEntry(entry, y)
    local fs = badges[entry]
    local up
    if enabled() then
        local ok, r = pcall(upgradeForResult, entry.resultID)
        up = ok and r or nil
    end
    if not up then
        if fs then fs:Hide() end
        return
    end
    if not fs then
        fs = entry:CreateFontString(nil, "OVERLAY")
        fs:SetFont(FONT, 11, "")
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 0.8)
        fs:SetJustifyH("RIGHT")
        fs:SetPoint("BOTTOMRIGHT", entry, "BOTTOMRIGHT", -10, tonumber(y) or 3) -- freie Zeile unter den Rollen-Icons
        badges[entry] = fs
    end
    if up.best <= 0 then
        fs:SetText(L.NO_UPGRADE)
    elseif up.avg then
        fs:SetText(EL.FormatPct(up.best) .. "  |cff9a9aa0" .. L.LFG_AVG:format(EL.FormatPct(up.avg)) .. "|r")
    else
        fs:SetText(EL.FormatPct(up.best))
    end
    fs:SetTextColor(badgeColor(up))
    fs:Show()
end

-- EllesmereUI blendet Blizzards Liste aus (Alpha 0) und zeichnet eigene Zeilen, für die
-- LFGListSearchEntry_Update nie läuft. Sichtbare Zeilen mit resultID werden daher gesucht.
local foreignIDs = setmetatable({}, { __mode = "k" }) -- fremde Zeile -> zuletzt angezeigte resultID

local function scanRows(parent, skip, force, depth)
    for _, f in ipairs({ parent:GetChildren() }) do
        if f ~= skip and not (f.IsForbidden and f:IsForbidden()) and f:IsVisible() then
            local id = f.resultID
            if type(id) == "number" and not isSecret(id) then
                if force or foreignIDs[f] ~= id then
                    foreignIDs[f] = id
                    updateEntry(f, 1)
                end
            elseif depth > 1 then
                scanRows(f, skip, force, depth - 1)
            end
        end
    end
end

local function updateForeignRows(force)
    local panel = LFGListFrame and LFGListFrame.SearchPanel
    local box = panel and panel.ScrollBox
    if not box or not panel:IsVisible() or box:GetEffectiveAlpha() > 0.01 then return end
    scanRows(panel, box, force, 3)
end
EL.UpdateForeignLFGRows = updateForeignRows

function EL:RefreshLFG()
    for entry in pairs(badges) do
        if entry:IsVisible() then updateEntry(entry) end
    end
    -- Zeilen ohne Anzeige (z. B. nach dem ersten Import) mitnehmen
    local box = LFGListFrame and LFGListFrame.SearchPanel and LFGListFrame.SearchPanel.ScrollBox
    if box and box:IsVisible() and box.ForEachFrame then
        box:ForEachFrame(function(entry) if entry.resultID then updateEntry(entry) end end)
    end
    updateForeignRows(true)
end

------------------------------------------------------------------------
-- Tooltip
------------------------------------------------------------------------

-- Item-Art in der Sprache des Clients, wie der Itemname: "Trinket", "Feet", "Two-Hand" ...
local function slotLabel(itemId)
    if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
    local ok, _, _, _, equipLoc = pcall(C_Item.GetItemInfoInstant, itemId)
    local text = ok and type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc]
    return type(text) == "string" and text ~= "" and text or nil
end

local function itemLabel(it)
    local name, quality
    if C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(it.itemId) end
    if C_Item and C_Item.GetItemQualityByID then quality = C_Item.GetItemQualityByID(it.itemId) end
    name = name or it.name or ("Item " .. it.itemId)
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    local label = color and color.hex and (color.hex .. name .. "|r") or name
    local slot = slotLabel(it.itemId)
    return slot and (label .. " |cff9a9aa0(" .. slot .. ")|r") or label
end

local function addTooltip(tt, resultID)
    if not enabled() then return end
    local up = upgradeForResult(resultID)
    if not up then return end
    local a = ns.accent
    tt:AddLine(" ")
    local diff = EL.DifficultyLabel(up.inst.difficulty)
    tt:AddDoubleLine("|c" .. ns.accentHex .. "EasiiLoot|r  " .. L.LFG_SIM:format(diff),
        up.best > 0 and EL.FormatPct(up.best) or L.NO_UPGRADE, 1, 1, 1, a[1], a[2], a[3])
    for i = 1, math.min(MAX_ITEMS, #up.items) do
        local it = up.items[i]
        tt:AddDoubleLine(itemLabel(it), EL.FormatPct(it.pct), 1, 1, 1, 0.85, 0.85, 0.87)
    end
    if #up.items > MAX_ITEMS then
        tt:AddLine(L.LFG_MORE:format(#up.items - MAX_ITEMS), 0.6, 0.6, 0.63)
    end
    if up.avg and up.best > 0 then
        tt:AddDoubleLine(L.PLAN_EV, EL.FormatPct(up.avg), 0.6, 0.6, 0.63, 0.6, 0.6, 0.63)
    end
    local prof = EL:GetActiveProfile()
    local cur = EL.CurrentSpecName and EL.CurrentSpecName()
    if prof and prof.spec and cur and not EL.SpecMatches(prof.spec, cur) then
        tt:AddLine(L.TT_OTHER_SPEC:format(EL:GetProfileLabel(prof)), a[1], a[2], a[3])
    end
    tt:Show()
end

------------------------------------------------------------------------
-- Einhängen
------------------------------------------------------------------------

local hooked = false
local function install()
    if hooked or not hooksecurefunc or type(LFGListSearchEntry_Update) ~= "function" then return end
    hooked = true
    hooksecurefunc("LFGListSearchEntry_Update", function(entry) updateEntry(entry) end)
    if C_Timer and C_Timer.NewTicker then
        local n = 0
        C_Timer.NewTicker(0.25, function()
            n = (n + 1) % 8 -- alle 2 s ganz neu, z. B. nach einem Bosskill der Gruppe
            updateForeignRows(n == 0)
        end)
    end
    if type(LFGListUtil_SetSearchEntryTooltip) == "function" then
        hooksecurefunc("LFGListUtil_SetSearchEntryTooltip", function(tt, resultID) pcall(addTooltip, tt, resultID) end)
    end
end

if CreateFrame then
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_LOGIN")
    ev:RegisterEvent("ADDON_LOADED") -- falls Blizzard_GroupFinder erst später lädt
    ev:SetScript("OnEvent", install)
end
EL.InstallLFG = install
