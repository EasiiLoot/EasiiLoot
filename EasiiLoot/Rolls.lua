-- EasiiLoot: Sim-Upgrade im Würfelfenster (Bedarf/Gier/Verzichten) und im Bonuswurf-Fenster,
-- Prototyp für 1.1
-- Es wird nur angezeigt: kein automatisches Würfeln, keine Felder und keine Script-Hooks auf
-- Blizzards Frames. Ein HookScript ließe Blizzards Fensterlogik unter unserem Taint weiterlaufen,
-- dann könnte der Klick auf den Bonuswurf blockiert werden (AcceptSpellConfirmationPrompt).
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
-- Wert für einen Bonuswurf
------------------------------------------------------------------------

local function matchesPlace(inst, instanceId, encounterId)
    if inst.instanceId ~= instanceId then return false end
    if inst.kind == "dungeon" or inst.source == "dungeon" then return true end
    -- Boss muss im Sim vorkommen, sonst wäre "kein Upgrade" geraten
    if not encounterId then return false end
    local counts = inst.encounterItemCounts
    if counts and counts[tostring(encounterId)] then return true end
    for _, it in ipairs(inst.items or {}) do
        if it.encounterId == encounterId then return true end
    end
    return false
end

-- Rückgabe: best, avg|nil, approx oder nil ohne passenden Sim. best = 0: kein Upgrade.
-- avg ist der Schnitt über alle Items, die der Wurf bringen kann.
function EL:GetBonusUpgrade(instanceId, encounterId, difficultyID, keyLevel)
    local profile = self:GetActiveProfile()
    if not profile or not instanceId or instanceId == 0 then return nil end
    local want = RAID_DIFF[difficultyID]
    local found, foundRank, foundApprox
    for _, inst in pairs(profile.instances or {}) do
        if matchesPlace(inst, instanceId, encounterId) then
            local diff = tostring(inst.difficulty or ""):lower()
            local sameDiff
            if inst.kind == "dungeon" or inst.source == "dungeon" then
                local simKey = tonumber(diff:match("(%d+)"))
                sameDiff = not (simKey and keyLevel and keyLevel < simKey)
            else
                sameDiff = want ~= nil and diff:find(want, 1, true) ~= nil
            end
            -- Der Bonuswurf bringt Vault-Stufe: Bonuswurf-Sim vor Vault-Sim vor Drop-Sim
            local isBonus = inst.kind == "bonus"
            local rank = (isBonus and 4 or 0) + (sameDiff and 2 or 0) + (diff:find("vault", 1, true) and 1 or 0)
            if not foundRank or rank > foundRank
                or (rank == foundRank and (inst.bestPct or 0) > (found.bestPct or 0)) then
                found, foundRank, foundApprox = inst, rank, not (isBonus and sameDiff)
            end
        end
    end
    if not found then return nil end
    local isDungeon = found.kind == "dungeon" or found.source == "dungeon"
    local best, sum = 0, 0
    for _, it in ipairs(found.items or {}) do
        if (isDungeon or it.encounterId == encounterId) and not self:IsCovered(it) then
            best = math.max(best, it.pct or 0)
            sum = sum + (it.pct or 0)
        end
    end
    local n
    if isDungeon then n = found.itemCount
    else n = found.encounterItemCounts and tonumber(found.encounterItemCounts[tostring(encounterId)]) end
    -- Der Wurf folgt der Beutespezialisierung; der Sim gilt für die gespielte Spec
    local lootSpec = GetLootSpecialization and GetLootSpecialization() or 0
    if lootSpec ~= 0 and GetSpecialization and GetSpecializationInfo
        and lootSpec ~= GetSpecializationInfo(GetSpecialization() or 0) then foundApprox = true end
    return best, n and n > 0 and sum / n or nil, foundApprox or otherSpec(profile)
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

-- Bonuswurf: über dem Fenster, innen ist neben Name, Kosten und Zeitbalken kein Platz.
-- Die Anzeige hängt am PromptFrame und verschwindet deshalb, sobald der Wurf läuft.
local bonusText

local function createBonusText(parent, anchor)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(1, 1)
    holder:SetPoint("BOTTOM", anchor, "TOP", 0, 3)
    local fs = holder:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, 13, "OUTLINE")
    fs:SetWordWrap(false)
    fs:SetPoint("BOTTOM")
    return fs
end

local function paintBonus(fs, best, avg, approx)
    if not best then
        fs:Hide()
        return
    end
    if best <= 0 then
        fs:SetText(L.NO_UPGRADE)
        fs:SetTextColor(0.65, 0.65, 0.68)
    else
        local mark = approx and "~" or ""
        local text = L.ROLL_MAX:format(mark .. EL.FormatPct(best))
        if avg then text = text .. "  ·  " .. L.ROLL_AVG:format(mark .. EL.FormatPct(avg)) end
        fs:SetText(text)
        if approx then fs:SetTextColor(0.95, 0.8, 0.3) else fs:SetTextColor(0.35, 0.9, 0.45) end
    end
    fs:Show()
end

local function bonusForPrompt(frame)
    local inst, enc, diff = frame.instanceID, frame.encounterID, frame.difficultyID
    if isSecret(inst) or isSecret(enc) or isSecret(diff) then return nil end
    if not diff or diff == 0 then diff = currentPlace().difficultyID end
    local keyLevel
    if diff == 8 and C_ChallengeMode and C_ChallengeMode.GetChallengeCompletionInfo then
        local info = C_ChallengeMode.GetChallengeCompletionInfo()
        keyLevel = type(info) == "table" and not isSecret(info.level) and info.level or nil
        if keyLevel == 0 then keyLevel = nil end
    end
    return EL:GetBonusUpgrade(inst, enc, diff, keyLevel)
end

local function updateBonus()
    local frame = BonusRollFrame
    if not (frame and frame.PromptFrame and frame:IsShown()) then return end
    local best, avg, approx
    if EL.db and EL.db.ui.rolls ~= false then
        local ok, a, b, c = pcall(bonusForPrompt, frame)
        if ok then best, avg, approx = a, b, c end
    end
    if not bonusText then
        if not best then return end
        bonusText = createBonusText(frame.PromptFrame, frame)
    end
    paintBonus(bonusText, best, avg, approx)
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
    updateBonus()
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
    f:SetPoint("CENTER", 0, 180 - (i - 1) * 80 - (i == 5 and 20 or 0))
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
    if not testFrames then
        testFrames = { createTestFrame(1), createTestFrame(2), createTestFrame(3), createTestFrame(4), createTestFrame(5) }
    end
    local states = { { "up", false }, { "up", true }, { "owned" }, { "none" } }
    for i = 1, 4 do
        local f = testFrames[i]
        local b = best[math.min(i, #best)]
        f.icon:SetTexture(C_Item.GetItemIconByID(b.id) or 134400)
        f.name:SetText(C_Item.GetItemNameByID(b.id) or ("Item " .. b.id))
        paint(f, placeBlizzard, states[i][1], b.pct, states[i][2])
        f:Show()
    end
    -- Fünftes Fenster: Bonuswurf mit dem besten Bonuswurf-Ziel aus dem Import
    local f, target = testFrames[5], nil
    for _, inst in pairs(self:GetActiveProfile().instances) do
        if inst.kind == "bonus" and inst.items[1] and (not target or inst.bestPct > target.bestPct) then target = inst end
    end
    f.icon:SetAtlas("BonusLoot-Chest")
    f.name:SetText(L.NAV_BONUS)
    f.bonus = f.bonus or createBonusText(f, f)
    local best2, avg2
    if target then best2, avg2 = self:GetBonusUpgrade(target.instanceId, target.items[1].encounterId) end
    paintBonus(f.bonus, best2, avg2, false)
    f:SetShown(best2 ~= nil)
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
        -- Läuft bei jedem neuen Fenster: Bonuswurf, nachrückende Würfe (mehr als vier) und nach /reload
        if hooksecurefunc and type(GroupLootContainer_AddFrame) == "function" then
            hooksecurefunc("GroupLootContainer_AddFrame", refreshSoon)
        end
    elseif event == "CANCEL_LOOT_ROLL" then
        if rollID and not isSecret(rollID) then places[rollID] = nil end
    else
        if event == "START_LOOT_ROLL" and not isSecret(rollID) then places[rollID] = currentPlace() end
        refreshSoon()
    end
end)
