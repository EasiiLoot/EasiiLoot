-- EasiiLoot: Sim-Upgrade im Würfelfenster (Bedarf/Gier/Verzichten), Prototyp für 1.1
-- Es wird nur angezeigt: kein automatisches Würfeln, keine Felder auf Blizzards Frames.
local ADDON_NAME, ns = ...
local EL = ns.EL
local L = ns.L

local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local NUM_BLIZZARD_FRAMES = 4
local MAX_RETRIES = 6            -- so oft auf noch nicht geladene Itemdaten warten (alle 0,5 s)

-- Set-Marken -> Setteile (Season 2: The Venomous Abyss), aus Raidbots Static Data
-- (encounter-items.json, Feld "contains"). Jede Season erneuern.
EL.TOKENS = {
    [270910] = { 271556, 271565, 271547 },         -- Hände
    [270911] = { 271511, 271520, 271529, 271538 },
    [270912] = { 271493, 271484, 271502 },
    [270913] = { 271457, 271466, 271475 },
    [270914] = { 271555, 271564, 271546 },         -- Kopf
    [270915] = { 271510, 271519, 271528, 271537 },
    [270916] = { 271492, 271483, 271501 },
    [270917] = { 271456, 271465, 271474 },
    [270918] = { 271554, 271563, 271545 },         -- Beine
    [270919] = { 271509, 271518, 271527, 271536 },
    [270920] = { 271491, 271482, 271500 },
    [270921] = { 271455, 271464, 271473 },
    [270922] = { 271553, 271562, 271544 },         -- Schultern
    [270923] = { 271508, 271517, 271526, 271535 },
    [270924] = { 271490, 271481, 271499 },
    [270925] = { 271454, 271463, 271472 },
    [270926] = { 271558, 271567, 271549 },         -- Brust
    [270927] = { 271513, 271522, 271531, 271540 },
    [270928] = { 271495, 271486, 271504 },
    [270929] = { 271459, 271468, 271477 },
}
do -- Slumbering Coil Curio: jedes Setteil nach Wahl
    local all = {}
    for _, pieces in pairs(EL.TOKENS) do
        for _, id in ipairs(pieces) do all[#all + 1] = id end
    end
    EL.TOKENS[270909] = all
end

-- difficultyID der Instanz -> Schwierigkeit im Raidbots-Report
local RAID_DIFF = { [14] = "normal", [15] = "heroic", [16] = "mythic", [17] = "lfr" }

local function isSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) or false
end

------------------------------------------------------------------------
-- Wert für einen Wurf
------------------------------------------------------------------------

local function isRaidSim(inst, want)
    local diff = tostring(inst.difficulty or ""):lower()
    -- Vault-Sims haben ein höheres Itemlevel als der Drop
    return inst.kind == "raid" and want ~= nil and diff:find(want, 1, true) ~= nil
        and not diff:find("vault", 1, true)
end

-- Passender Eintrag und ob er nur ungefähr gilt (andere Schwierigkeit und Itemstufe)
local function pick(list, ilvl, want)
    for _, e in ipairs(list) do
        if isRaidSim(e.inst, want) then return e, false end
    end
    local best, bestGap
    for _, e in ipairs(list) do
        local gap = ilvl and e.item.ilvl and math.abs(e.item.ilvl - ilvl) or 1000
        if e.inst.kind == "bonus" then gap = gap + 0.5 end
        if not bestGap or gap < bestGap then best, bestGap = e, gap end
    end
    return best, bestGap >= 1
end

-- Der Sim gilt für eine andere Spec. Raidbots nennt die Spec auf Englisch, daher ist der
-- Vergleich nur in englischen Clients sicher.
local function otherSpec(profile)
    if not GetLocale or not GetLocale():find("^en") then return false end
    local cur = EL.CurrentSpecName and EL.CurrentSpecName()
    return profile.spec ~= nil and cur ~= nil and not EL.SpecMatches(profile.spec, cur)
end

-- where = { difficultyID, journalId }. Rückgabe: state, pct, approx
--   "up"    Upgrade um pct Prozent; approx = Sim passt nicht genau zum Drop
--   "owned" in gleicher oder höherer Stufe schon vorhanden
--   "none"  dieser Raid ist auf dieser Stufe gesimmt, das Item ist aber kein Upgrade
--   nil     keine Aussage möglich
function EL:GetRollUpgrade(itemId, ilvl, where, canNeed, isGear)
    local profile = self:GetActiveProfile()
    if not profile or not itemId then return nil end
    local want = where and RAID_DIFF[where.difficultyID]
    local list = self:GetUpgradeList(itemId)
    if list then
        local open = {}
        for _, e in ipairs(list) do
            local covered, have = self:IsCovered(e.item)
            -- Eine höhere Stufe als die eigene bleibt ein Upgrade (Marken haben keine verlässliche Stufe)
            if covered and ilvl and have and have > 0 and have < ilvl and not self.TOKENS[itemId] then covered = false end
            if not covered then open[#open + 1] = e end
        end
        if #open == 0 then return "owned" end
        local e, approx = pick(open, ilvl, want)
        return "up", e.item.pct, approx or otherSpec(profile)
    end
    -- Importe enthalten nur Upgrades. "Kein Upgrade" gilt daher nur, wenn genau dieser Raid
    -- gesimmt ist und das Item zur Spec gehört (Bedarf möglich).
    if not (want and canNeed and isGear and where.journalId) or otherSpec(profile) then return nil end
    for _, inst in pairs(profile.instances or {}) do
        if inst.instanceId == where.journalId and isRaidSim(inst, want) then return "none" end
    end
    return nil
end

local function currentPlace()
    local _, difficultyID, mapID
    if GetInstanceInfo then _, _, difficultyID, _, _, _, _, mapID = GetInstanceInfo() end
    local journalId
    if mapID and C_EncounterJournal and C_EncounterJournal.GetInstanceForGameMap then
        local ok, id = pcall(C_EncounterJournal.GetInstanceForGameMap, mapID)
        journalId = ok and id or nil
    end
    return { difficultyID = difficultyID, journalId = journalId }
end

local places = {}                -- rollID -> Ort beim Start des Wurfs (man kann den Raid vorher verlassen)

-- Rückgabe wie GetRollUpgrade, dazu als vierter Wert: Itemdaten fehlen noch
local function upgradeForRoll(rollID)
    local link = GetLootRollItemLink(rollID)
    if isSecret(link) then return nil end
    if not link then return nil, nil, nil, true end
    local itemId = tonumber(link:match("item:(%d+)"))
    if not itemId then return nil end
    local ilvl = C_Item.GetDetailedItemLevelInfo(link)
    if isSecret(ilvl) then ilvl = nil end
    local _, _, _, _, _, canNeed = GetLootRollItemInfo(rollID)
    if isSecret(canNeed) then canNeed = nil end
    places[rollID] = places[rollID] or currentPlace()
    local isGear = EL.TOKENS[itemId] ~= nil or C_Item.IsEquippableItem(link)
    local state, pct, approx = EL:GetRollUpgrade(itemId, ilvl, places[rollID], canNeed, isGear)
    return state, pct, approx, ilvl == nil
end

------------------------------------------------------------------------
-- Anzeige
------------------------------------------------------------------------

local badges = setmetatable({}, { __mode = "k" }) -- Würfelzeile -> FontString

local function paint(frame, place, state, pct, approx)
    local fs = badges[frame]
    if not state then
        if fs then fs:Hide() end
        return
    end
    if not fs then
        fs = frame:CreateFontString(nil, "OVERLAY")
        fs:SetFont(FONT, 12, "OUTLINE")
        fs:SetWordWrap(false)
        place(fs, frame)
        badges[frame] = fs
    end
    if state == "up" then
        fs:SetText((approx and "~" or "") .. EL.FormatPct(pct))
        if approx then fs:SetTextColor(0.95, 0.8, 0.3) else fs:SetTextColor(0.35, 0.9, 0.45) end
    else
        fs:SetText(state == "owned" and L.ROLL_OWNED or L.NO_UPGRADE)
        fs:SetTextColor(0.65, 0.65, 0.68)
    end
    fs:Show()
end

-- Blizzard: freie Zeile zwischen Itemname und Zeitbalken
local function placeBlizzard(fs, frame)
    fs:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 60, 11)
end

-- EllesmereUI: links neben der Zeile, weil Größe und Inhalt der Zeile einstellbar sind
local function placeOutside(fs, frame)
    fs:SetPoint("RIGHT", frame, "LEFT", -6, 0)
end

local retries, retryPending = 0, false

local function updateFrame(frame, rollID, place)
    if type(rollID) ~= "number" or isSecret(rollID) or not (EL.db and EL.db.ui.rolls ~= false) then
        paint(frame)
        return false
    end
    local ok, state, pct, approx, loading = pcall(upgradeForRoll, rollID)
    if not ok then state, loading = nil, false end
    paint(frame, place, state, pct, approx)
    return loading
end

function EL:RefreshRolls()
    local loading = false
    for i = 1, NUM_BLIZZARD_FRAMES do
        local f = _G["GroupLootFrame" .. i]
        if f and f:IsShown() then loading = updateFrame(f, f.rollID, placeBlizzard) or loading end
    end
    -- EllesmereUI ersetzt das Fenster auf Wunsch durch eine eigene Liste
    local list = EllesmereUILootRolls
    if list and list.GetChildren then
        for _, row in ipairs({ list:GetChildren() }) do
            local data = row.data
            if row:IsShown() and type(data) == "table" then
                loading = updateFrame(row, data.rollID, placeOutside) or loading
            end
        end
    end
    if loading and not retryPending and retries < MAX_RETRIES then
        retries, retryPending = retries + 1, true
        C_Timer.After(0.5, function() retryPending = false EL:RefreshRolls() end)
    end
end

local function refreshSoon()
    retries = 0
    C_Timer.After(0, function() EL:RefreshRolls() end) -- erst nach den Fenstern der anderen
end

------------------------------------------------------------------------
-- Test ohne Raid: /eloot testroll zeigt nachgebaute Fenster (Knöpfe ohne Funktion)
------------------------------------------------------------------------

local testFrames

local function createTestFrame(i)
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(277, 67)
    f:SetPoint("CENTER", 0, 160 - (i - 1) * 80)
    f:SetFrameStrata("DIALOG")
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture("Interface\\LootFrame\\LootToast")
    bg:SetTexCoord(0.28222656, 0.55273438, 0.30859375, 0.57031250)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(34, 34)
    f.icon:SetPoint("TOPLEFT", 10, -11)
    f.name = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    f.name:SetSize(125, 30)
    f.name:SetPoint("TOPLEFT", 60, -15)
    f.name:SetJustifyH("LEFT")
    local bar = f:CreateTexture(nil, "ARTWORK")
    bar:SetColorTexture(1, 1, 0)
    bar:SetSize(190, 8)
    bar:SetPoint("BOTTOMLEFT", 3, 2)
    for n, name in ipairs({ "need", "pass", "greed" }) do
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetAtlas("lootroll-toast-icon-" .. name .. "-up")
        t:SetSize(32, 32)
        t:SetPoint("TOPLEFT", n == 2 and 240 or 202, n == 3 and -34 or -7)
    end
    return f
end

function EL:ToggleRollTest()
    if testFrames and testFrames[1]:IsShown() then
        for _, f in ipairs(testFrames) do f:Hide() end
        return
    end
    local best = {}
    for id, list in pairs(self:GetUpgradeIndex()) do best[#best + 1] = { id = id, pct = list[1].item.pct } end
    if #best == 0 then print(self:Tag() .. L.ROLL_TEST_EMPTY) return end
    table.sort(best, function(a, b) return a.pct > b.pct end)
    testFrames = testFrames or { createTestFrame(1), createTestFrame(2), createTestFrame(3), createTestFrame(4) }
    local states = { { "up", false }, { "up", true }, { "owned" }, { "none" } }
    for i, f in ipairs(testFrames) do
        local b = best[math.min(i, #best)]
        f.icon:SetTexture(C_Item.GetItemIconByID(b.id) or 134400)
        f.name:SetText(C_Item.GetItemNameByID(b.id) or ("Item " .. b.id))
        paint(f, placeBlizzard, states[i][1], b.pct, states[i][2])
        f:Show()
    end
end

------------------------------------------------------------------------
-- Einhängen
------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("START_LOOT_ROLL")
ev:RegisterEvent("CANCEL_LOOT_ROLL")
ev:SetScript("OnEvent", function(_, event, rollID)
    if event == "PLAYER_LOGIN" then
        -- Bei mehr als vier Würfen rücken wartende erst später in ein Fenster nach
        for i = 1, NUM_BLIZZARD_FRAMES do
            local f = _G["GroupLootFrame" .. i]
            if f then f:HookScript("OnShow", refreshSoon) end
        end
    elseif event == "CANCEL_LOOT_ROLL" then
        if rollID and not isSecret(rollID) then places[rollID] = nil end
    else
        if event == "START_LOOT_ROLL" and not isSecret(rollID) then places[rollID] = currentPlace() end
        refreshSoon()
    end
end)
