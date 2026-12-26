-- EasiiLoot: Tooltip-Upgrade, Loot-Hinweis, Daten-Warnungen, Wochenplan
local ADDON_NAME, ns = ...
local EL = ns.EL
local L = ns.L

local ACCENT = ns.accent
local WHITE = "Interface\\Buttons\\WHITE8X8"
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

local function isSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) or false
end

local function fmtPct(p)
    local s = string.format("%.2f", p or 0)
    if ns.lang == "de" then s = s:gsub("%.", ",") end
    return "+" .. s .. " %"
end
EL.FormatPct = fmtPct

local function itemLevelOf(link)
    if not link or isSecret(link) then return nil end
    if C_Item and C_Item.GetDetailedItemLevelInfo then
        local ok, lvl = pcall(C_Item.GetDetailedItemLevelInfo, link)
        if ok then return lvl end
    end
end

local function sourceText(e)
    local inst = e.inst
    local where = EL:GetInstanceName(inst)
    if e.item.encounter and inst.kind ~= "dungeon" and inst.source ~= "dungeon" then
        where = e.item.encounter .. " · " .. where
    end
    local diff = EL.DifficultyLabel(inst.difficulty)
    if inst.kind == "bonus" then diff = L.NAV_BONUS .. (diff ~= "" and (" " .. diff) or "") end
    return diff ~= "" and (where .. " (" .. diff .. ")") or where
end
EL.UpgradeSourceText = sourceText

------------------------------------------------------------------------
-- Vorhandene Items (angelegt + Taschen)
------------------------------------------------------------------------

local owned
local ownedSources = {}     -- itemId -> { [Ausgangsitem, 0 = unbekannt] = Itemlevel }
function EL:InvalidateOwned() owned = nil end

function EL:GetOwnedItems()
    if owned then return owned end
    owned, ownedSources = {}, {}
    local function add(id, link)
        if not id or isSecret(id) then return end
        local lvl = itemLevelOf(link) or 0
        if not owned[id] or lvl > owned[id] then owned[id] = lvl end
        local source = not isSecret(link) and EL.LinkSource(link) or 0
        local by = ownedSources[id]
        if not by then by = {} ownedSources[id] = by end
        by[source] = math.max(by[source] or 0, lvl)
    end
    if GetInventoryItemID then
        for slot = 1, 19 do add(GetInventoryItemID("player", slot), GetInventoryItemLink("player", slot)) end
    end
    if C_Container and C_Container.GetContainerNumSlots then
        local last = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
        for bag = 0, last do
            local n = C_Container.GetContainerNumSlots(bag) or 0
            for slot = 1, n do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and info.itemID then add(info.itemID, info.hyperlink) end
            end
        end
    end
    return owned
end

-- Itemlevel des vorhandenen Items | nil. Setteile haben je Ausgangsitem (sourceId) andere Werte,
-- deshalb zählt nur ein Setteil vom selben Ausgangsitem oder eines, dessen Ausgangsitem unbekannt ist.
function EL:GetOwnedLevel(itemId, sourceId)
    local any = self:GetOwnedItems()[itemId]
    local by = sourceId and ownedSources[itemId]
    if not any or not by then return any end
    if by[sourceId] and by[0] then return math.max(by[sourceId], by[0]) end
    return by[sourceId] or by[0]
end

-- true, ownedIlvl wenn das Item in gleicher oder höherer Stufe vorhanden ist
function EL:IsCovered(it)
    if not it or not it.itemId then return false end
    local lvl = self:GetOwnedLevel(it.itemId, it.sourceId)
    if not lvl then return false end
    if lvl == 0 or not it.ilvl or lvl >= it.ilvl then return true, lvl end
    return false, lvl
end

------------------------------------------------------------------------
-- Tooltip
------------------------------------------------------------------------

local function addTooltipLines(tt, itemId, link)
    if EL.suppressTooltip or not EL.db or EL.db.ui.tooltip == false then return end
    if not itemId or isSecret(itemId) then return end
    local ilvl = itemLevelOf(link)
    local source = not isSecret(link) and EL.LinkSource(link) or nil
    local e, list = EL:FindUpgrade(itemId, ilvl, source)
    local bis, bisInfo = nil, nil
    if EL.GetBiSTooltip then bis, bisInfo = EL:GetBiSTooltip(itemId, e ~= nil, source) end
    if not e then
        if bis then
            tt:AddLine(" ")
            tt:AddLine("|c" .. ns.accentHex .. "EasiiLoot|r  " .. bis, 1, 0.82, 0)
            if bisInfo then tt:AddLine(bisInfo, 0.6, 0.6, 0.63) end
        end
        return
    end
    local a = ACCENT
    tt:AddLine(" ")
    tt:AddDoubleLine("|c" .. ns.accentHex .. "EasiiLoot|r  " .. L.TT_UPGRADE,
        string.format("%s  (+%s %s)", fmtPct(e.item.pct), EL.FormatNumber and EL.FormatNumber(e.item.dps) or math.floor(e.item.dps or 0), EL.MetricLabel(e.inst)),
        1, 1, 1, a[1], a[2], a[3])
    tt:AddLine(sourceText(e), 0.6, 0.6, 0.63)
    if bis then tt:AddLine(bis, 1, 0.82, 0) end
    local prof = EL:GetActiveProfile()
    local cur = EL.CurrentSpecName and EL.CurrentSpecName()
    if prof and prof.spec and cur and not EL.SpecMatches(prof.spec, cur) then
        tt:AddLine(L.TT_OTHER_SPEC:format(EL:GetProfileLabel(prof)), a[1], a[2], a[3])
    end
    local covered, have = EL:IsCovered(e.item)
    if covered then tt:AddLine(L.TT_OWNED:format(have or 0), 0.45, 0.85, 0.45) end
    if ilvl and e.item.ilvl and ilvl ~= e.item.ilvl then
        tt:AddLine(L.TT_SIM_ILVL:format(e.item.ilvl), 0.6, 0.6, 0.63)
    end
    if #list > 1 then
        tt:AddLine(L.TT_MORE_SOURCES:format(#list - 1), 0.6, 0.6, 0.63)
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
        if not tt or not tt.AddLine or (tt.IsForbidden and tt:IsForbidden()) then return end
        local id = data and data.id
        if isSecret(id) then return end
        local link
        if tt.GetItem then
            local ok, _, l = pcall(tt.GetItem, tt)
            if ok then link = l end
        end
        pcall(addTooltipLines, tt, id, link)
    end)
end

------------------------------------------------------------------------
-- Loot-Hinweis: ein Fenster, eine Zeile pro Drop (Item + Empfänger fest gekoppelt)
------------------------------------------------------------------------

local ROW_H, MAX_ROWS = 46, 8
local popup
local entries = {}        -- { link, itemId, player (voller Name), short, pct, self, t }

local function fs(parent, size, r, g, b)
    local t = parent:CreateFontString(nil, "OVERLAY")
    t:SetFont(FONT, size, "")
    t:SetTextColor(r, g, b)
    t:SetJustifyH("LEFT")
    t:SetWordWrap(false)
    return t
end

local function flatButton(parent, label, w)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, 20)
    local t = b:CreateTexture(nil, "BACKGROUND")
    t:SetAllPoints() t:SetTexture(WHITE) t:SetVertexColor(0.14, 0.14, 0.16)
    b.text = b:CreateFontString(nil, "OVERLAY")
    b.text:SetFont(FONT, 11, "")
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b:SetScript("OnEnter", function() t:SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.6) end)
    b:SetScript("OnLeave", function() t:SetVertexColor(0.14, 0.14, 0.16) end)
    return b
end

local RefreshPopup

local function CreatePopup()
    local f = CreateFrame("Frame", "EasiiLootLootPopup", UIParent)
    f:SetWidth(380)
    f:SetPoint("TOP", 0, -150)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    local edge = f:CreateTexture(nil, "BACKGROUND", nil, -1)
    edge:SetTexture(WHITE) edge:SetVertexColor(0.2, 0.2, 0.22)
    edge:SetPoint("TOPLEFT", -1, 1) edge:SetPoint("BOTTOMRIGHT", 1, -1)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints() bg:SetTexture(WHITE) bg:SetVertexColor(0.07, 0.07, 0.08, 0.96)
    local bar = f:CreateTexture(nil, "ARTWORK")
    bar:SetTexture(WHITE) bar:SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3])
    bar:SetPoint("TOPLEFT") bar:SetPoint("BOTTOMLEFT") bar:SetWidth(3)

    f.header = fs(f, 12, ACCENT[1], ACCENT[2], ACCENT[3])
    f.header:SetPoint("TOPLEFT", 14, -10)
    f.close = flatButton(f, "x", 20)
    f.close:SetPoint("TOPRIGHT", -6, -6)
    f.close:SetScript("OnClick", function() wipe(entries) f:Hide() end)

    f.rows = {}
    for i = 1, MAX_ROWS do
        local r = CreateFrame("Frame", nil, f)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", 6, -30 - (i - 1) * ROW_H)
        r:SetPoint("RIGHT", -6, 0)
        local rb = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        rb:SetAllPoints() rb:SetTexture(WHITE) rb:SetVertexColor(1, 1, 1, i % 2 == 0 and 0.03 or 0)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(36, 36)
        r.icon:SetPoint("LEFT", 6, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.item = fs(r, 12, 1, 1, 1)
        r.item:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -1)
        r.item:SetWidth(200)
        r.info = fs(r, 11, 0.75, 0.75, 0.78)
        r.info:SetPoint("TOPLEFT", r.item, "BOTTOMLEFT", 0, -4)
        r.info:SetWidth(200)
        r.whisper = flatButton(r, L.LOOT_WHISPER, 86)
        r.whisper:SetPoint("RIGHT", -28, 0)
        r.remove = flatButton(r, "x", 20)
        r.remove:SetPoint("RIGHT", -4, 0)
        -- Jede Zeile hält ihren eigenen Eintrag; Klicks lesen nur r.entry
        r.whisper:SetScript("OnClick", function()
            local e = r.entry
            if not e or e.self or not e.player then return end
            if ChatFrame_OpenChat then
                ChatFrame_OpenChat("/w " .. e.player .. " " .. L.LOOT_WHISPER_TEXT:format(e.link or ""))
            end
            e.asked = true
            RefreshPopup()
        end)
        r.remove:SetScript("OnClick", function()
            for k, e in ipairs(entries) do if e == r.entry then table.remove(entries, k) break end end
            RefreshPopup()
        end)
        local hover = CreateFrame("Frame", nil, r)
        hover:SetPoint("TOPLEFT", r.icon)
        hover:SetPoint("BOTTOMRIGHT", r.item, "BOTTOMRIGHT")
        hover:SetScript("OnEnter", function()
            if not (r.entry and r.entry.link) then return end
            GameTooltip:SetOwner(f, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(r.entry.link)
            GameTooltip:Show()
        end)
        hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.rows[i] = r
    end
    f:Hide()
    -- Einträge verfallen nach 3 Minuten, solange die Maus nicht darüber ist
    f:SetScript("OnUpdate", function(self, elapsed)
        self.acc = (self.acc or 0) + elapsed
        if self.acc < 1 then return end
        self.acc = 0
        if self:IsMouseOver() then return end
        local now, changed = GetTime(), false
        for k = #entries, 1, -1 do
            if now - entries[k].t > 180 then table.remove(entries, k) changed = true end
        end
        if changed then RefreshPopup() end
    end)
    return f
end

RefreshPopup = function()
    if #entries == 0 then if popup then popup:Hide() end return end
    popup = popup or CreatePopup()
    -- Beste Upgrades oben
    table.sort(entries, function(a, b) return a.pct > b.pct end)
    local n = math.min(#entries, MAX_ROWS)
    popup.header:SetText(L.LOOT_HEADER:format(#entries))
    for i, r in ipairs(popup.rows) do
        local e = entries[i]
        r.entry = e
        if e and i <= n then
            local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(e.itemId)
            r.icon:SetTexture(icon or 134400)
            r.item:SetText((EL:IsBiS(e.itemId) and (EL.BIS_STAR .. " ") or "") .. (e.link or ("item " .. e.itemId)))
            local who = e.self and ("|cff73d973" .. L.LOOT_SELF_SHORT .. "|r") or ("|cffffffff" .. e.short .. "|r")
            r.info:SetText(who .. "   ·   |c" .. ns.accentHex .. fmtPct(e.pct) .. "|r"
                .. (e.asked and ("   ·   " .. L.LOOT_ASKED) or ""))
            r.whisper:SetShown(not e.self)
            r:Show()
        else
            r:Hide()
        end
    end
    popup:SetHeight(30 + n * ROW_H + 8)
    popup:Show()
end

-- Bonuswürfe (immer seelengebunden) erkennen: Chatzeile "X erhält Bonusbeute: ..."
local bonusPatterns
local function buildPatterns(globals)
    local out = {}
    for _, g in ipairs(globals) do
        local s = _G[g]
        if type(s) == "string" then
            s = s:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1"):gsub("%%s", ".+"):gsub("%%d", "%%d+")
            out[#out + 1] = "^" .. s
        end
    end
    return out
end
local function buildBonusPatterns()
    bonusPatterns = buildPatterns({ "LOOT_ITEM_BONUS_ROLL", "LOOT_ITEM_BONUS_ROLL_MULTIPLE",
        "LOOT_ITEM_BONUS_ROLL_SELF", "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE" })
end
-- Nur echte Beute ("erhält Beute"), nicht "erhält Gegenstand" (Handel, Aufwertung,
-- Katalysator, Herstellung, Quest)
local dropPatterns
local function isDropMessage(msg)
    if not dropPatterns then
        dropPatterns = buildPatterns({ "LOOT_ITEM", "LOOT_ITEM_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE" })
    end
    for _, p in ipairs(dropPatterns) do if msg:find(p) then return true end end
    return false
end
local function isBonusMessage(msg)
    if not bonusPatterns then buildBonusPatterns() end
    for _, p in ipairs(bonusPatterns) do if msg:find(p) then return true end end
    return false
end

local bonusMarks = {}     -- "name:itemId" -> Zeit
local seen = {}           -- Duplikate (Chat + Encounter-Event) vermeiden

-- Gruppenbeute: Was über das Loot-Roll-Fenster ging, steht in der Loot-Historie des
-- Encounters. Gibt es dort Einträge, zählen nur diese Items (Bonuswürfe und andere
-- seelengebundene Extras tauchen dort nicht auf). Ohne Historie (persönliche Beute,
-- M+-Truhe) bleibt alles wie bisher.
local lastEncounter = { id = nil, t = 0 }
local function rollItemsFor(encounterID)
    if not encounterID or isSecret(encounterID) then return nil end
    if not (C_LootHistory and C_LootHistory.GetSortedDropsForEncounter) then return nil end
    local ok, drops = pcall(C_LootHistory.GetSortedDropsForEncounter, encounterID)
    if not ok or type(drops) ~= "table" or #drops == 0 then return nil end
    local set = {}
    for _, d in ipairs(drops) do
        local link = d.itemHyperlink
        local id = link and not isSecret(link) and tonumber(link:match("item:(%d+)"))
        if id then set[id] = true end
    end
    return next(set) and set or nil
end
EL.RollItemsFor = rollItemsFor

local function addEntry(link, itemId, player, encounterID)
    if not EL.db or EL.db.ui.lootPopup == false then return end
    -- Ohne Encounter-ID (Chatzeile): den zuletzt gelegten Boss der letzten 10 Minuten nehmen
    if not encounterID and lastEncounter.id and (GetTime and GetTime() or 0) - lastEncounter.t < 600 then
        encounterID = lastEncounter.id
    end
    local rolled = rollItemsFor(encounterID)
    if rolled and not rolled[itemId] then return end
    local short = player and Ambiguate and Ambiguate(player, "short") or player
    local me = UnitName and UnitName("player")
    local isSelf = (short == nil or short == me)
    local key = (short or "?") .. ":" .. itemId
    local now = GetTime and GetTime() or 0
    -- Bonuswurf eines anderen: nicht handelbar
    if not isSelf and bonusMarks[key] and now - bonusMarks[key] < 30 then return end
    if seen[key] and now - seen[key] < 15 then return end
    local e = EL:FindUpgrade(itemId, itemLevelOf(link))
    if not e or (e.item.pct or 0) < (EL.db.ui.lootMinPct or 0.1) then return end
    if not isSelf and EL:IsCovered(e.item) then return end
    seen[key] = now
    entries[#entries + 1] = { link = link, itemId = itemId, player = (not isSelf) and player or nil,
        short = short or "?", self = isSelf, pct = e.item.pct or 0, t = now }
    while #entries > 20 do table.remove(entries, 1) end
    RefreshPopup()
    if EL.db.ui.lootSound ~= false and PlaySound and SOUNDKIT and SOUNDKIT.UI_EPICLOOT_TOAST then pcall(PlaySound, SOUNDKIT.UI_EPICLOOT_TOAST) end
end

local function onLoot(link, itemId, player, isBonus, encounterID)
    if isSecret(link) or isSecret(itemId) or isSecret(player) then return end
    itemId = tonumber(itemId) or (link and tonumber(link:match("item:(%d+)")))
    if not itemId then return end
    local short = player and Ambiguate and Ambiguate(player, "short") or player
    local key = (short or "?") .. ":" .. itemId
    if isBonus then
        bonusMarks[key] = GetTime and GetTime() or 0
        return
    end
    -- Kurz warten: die Bonuswurf-Chatzeile kann nach dem Encounter-Event kommen
    if C_Timer then C_Timer.After(3, function() addEntry(link, itemId, player, encounterID) end)
    else addEntry(link, itemId, player, encounterID) end
end
EL.TestLootPopup = function(link, itemId, player) addEntry(link, tonumber(itemId), player) end
EL.IsBonusLootMessage = isBonusMessage
EL.IsDropLootMessage = function(m) return isDropMessage(m) end

------------------------------------------------------------------------
-- Daten-Warnungen (alt / Gear geändert)
------------------------------------------------------------------------

local SLOT_IDS = {
    head = 1, neck = 2, shoulders = 3, shoulder = 3, back = 15, chest = 5, wrists = 9, wrist = 9,
    hands = 10, waist = 6, legs = 7, feet = 8, finger1 = 11, finger2 = 12,
    trinket1 = 13, trinket2 = 14, main_hand = 16, off_hand = 17,
}
local PAIRS = { finger1 = "finger2", finger2 = "finger1", trinket1 = "trinket2", trinket2 = "trinket1" }

local function equippedNow(slotId)
    local id = GetInventoryItemID and GetInventoryItemID("player", slotId)
    local link = GetInventoryItemLink and GetInventoryItemLink("player", slotId)
    return id, itemLevelOf(link)
end

-- Rückgabe: { days = n|nil, stale = bool, changed = {slotNames} } oder nil
function EL:GetDataWarnings(profile)
    profile = profile or self:GetActiveProfile()
    if not profile then return nil end
    local w = { changed = {} }
    local ts = profile.simmedAt or profile.updated
    if ts and ts > 0 and time then
        w.days = math.floor((time() - ts) / 86400)
        w.stale = w.days >= (self.db.ui.staleDays or 7)
    end
    local pName = self:GetPlayerKey()
    local own = EL.norm(profile.name) == EL.norm(pName)
    -- Aktive Spec ohne passendes Sim: kein Gear-Vergleich (anderes Gear ist dann normal)
    local cur = EL.CurrentSpecName and EL.CurrentSpecName()
    if own and cur and profile.spec and not EL.SpecMatches(profile.spec, cur) then
        w.specMismatch = cur
        return w
    end
    if type(profile.equipped) == "table" and own and GetInventoryItemID then
        for slot, v in pairs(profile.equipped) do
            local sid = SLOT_IDS[slot]
            if sid and type(v) == "table" then
                local wantId, wantIlvl = tonumber(v[1]), tonumber(v[2])
                -- Raidbots kann das Gear im Sim hochstufen ("Upgrade Equipped"), dann ist
                -- die Sim-Stufe höher als ingame. Als geändert gilt daher nur ein anderes
                -- Item oder ein Item, das ingame inzwischen höher ist als im Sim.
                local function matches(id, ilvl)
                    return id == wantId and (not wantIlvl or not ilvl or wantIlvl == 0 or ilvl <= wantIlvl)
                end
                local id, ilvl = equippedNow(sid)
                local same = matches(id, ilvl)
                if not same and PAIRS[slot] then
                    same = matches(equippedNow(SLOT_IDS[PAIRS[slot]]))
                end
                if not same and id ~= nil then w.changed[#w.changed + 1] = slot end
            end
        end
        table.sort(w.changed)
    end
    return w
end

------------------------------------------------------------------------
-- Wochenplan
------------------------------------------------------------------------

-- Erwartungswert von max(k Ziehungen) aus einem Pool mit n Items,
-- davon die Upgrades in values (Rest = 0), Ziehen mit Zurücklegen.
local function expectedMax(values, n, k)
    if n <= 0 or #values == 0 then return 0 end
    table.sort(values)
    local zeros = n - #values
    local ev = 0
    for i, v in ipairs(values) do
        local hi = (zeros + i) / n
        local lo = (zeros + i - 1) / n
        ev = ev + v * (hi ^ k - lo ^ k)
    end
    return ev
end
EL.ExpectedMax = expectedMax

local function sumPct(items)
    local s = 0
    for _, it in ipairs(items) do s = s + (it.pct or 0) end
    return s
end

-- Items, die noch fehlen. Vorhandene zählen im Pool weiter als Zug ohne Gewinn.
local function openItems(items)
    local open = {}
    for _, it in ipairs(items) do if not EL:IsCovered(it) then open[#open + 1] = it end end
    return open
end

-- Liefert { dungeons = {...}, bosses = {...}, vault = {...}, bonus = entry|nil }
function EL:BuildWeeklyPlan()
    local profile = self:GetActiveProfile()
    local plan = { dungeons = {}, bosses = {}, vault = {} }
    if not profile then return plan end
    local dPool, dN, rPool, rN = {}, 0, {}, 0
    local exact = true
    for _, inst in pairs(profile.instances or {}) do
        if inst.kind == "dungeon" then
            local n = inst.itemCount or #inst.items
            if not inst.itemCount then exact = false end
            local open = openItems(inst.items)
            local ev = n > 0 and sumPct(open) / n or 0
            plan.dungeons[#plan.dungeons + 1] = { inst = inst, ev = ev, best = open[1] and open[1].pct or 0, n = #open }
            for _, it in ipairs(open) do dPool[#dPool + 1] = it.pct or 0 end
            dN = dN + n
        elseif inst.kind == "raid" then
            local byEnc = {}
            for _, it in ipairs(inst.items) do
                local id = it.encounterId or 0
                byEnc[id] = byEnc[id] or { items = {}, name = it.encounter }
                table.insert(byEnc[id].items, it)
            end
            local counts = inst.encounterItemCounts
            if counts then
                for _, c in pairs(counts) do rN = rN + (tonumber(c) or 0) end
            else
                exact = false
                rN = rN + #inst.items
            end
            for id, g in pairs(byEnc) do
                local n = counts and tonumber(counts[tostring(id)]) or #g.items
                local open = openItems(g.items)
                local ev = n > 0 and sumPct(open) / n or 0
                for _, it in ipairs(open) do rPool[#rPool + 1] = it.pct or 0 end
                -- 0 = Items ohne bekannten Boss (QE Live): nicht als Boss empfehlen
                if id ~= 0 and #open > 0 then
                    plan.bosses[#plan.bosses + 1] = { inst = inst, encounterId = id, name = g.name, ev = ev,
                        best = open[1].pct or 0, n = #open }
                end
            end
        elseif inst.kind == "bonus" then
            local it = openItems(inst.items)[1]
            if it and (it.pct or 0) > (plan.bonus and plan.bonus.best or 0) then
                plan.bonus = { inst = inst, best = it.pct, item = it }
            end
        end
    end
    local byEv = function(a, b) if a.ev ~= b.ev then return a.ev > b.ev end return a.best > b.best end
    table.sort(plan.dungeons, byEv)
    table.sort(plan.bosses, byEv)
    if dN > 0 then
        plan.vault[#plan.vault + 1] = { key = "dungeon", ev = { expectedMax(dPool, dN, 1), expectedMax(dPool, dN, 2), expectedMax(dPool, dN, 3) } }
    end
    if rN > 0 then
        plan.vault[#plan.vault + 1] = { key = "raid", ev = { expectedMax(rPool, rN, 1), expectedMax(rPool, rN, 2), expectedMax(rPool, rN, 3) } }
    end
    plan.exact = exact
    return plan
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------

if CreateFrame then
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("ENCOUNTER_LOOT_RECEIVED")
    ev:RegisterEvent("CHAT_MSG_LOOT")
    ev:RegisterEvent("ENCOUNTER_END")
    ev:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
    ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    pcall(ev.RegisterEvent, ev, "ACTIVE_PLAYER_SPECIALIZATION_CHANGED")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:RegisterEvent("BAG_UPDATE_DELAYED")
    local warned = false
    ev:SetScript("OnEvent", function(_, event, ...)
        if event == "ENCOUNTER_LOOT_RECEIVED" then
            local encounterID, itemId, link, _, player = ...
            if encounterID and not isSecret(encounterID) then
                lastEncounter.id, lastEncounter.t = encounterID, GetTime and GetTime() or 0
            end
            pcall(onLoot, link, itemId, player, false, encounterID)
        elseif event == "ENCOUNTER_END" then
            local encounterID, _, _, _, success = ...
            if success == 1 and encounterID and not isSecret(encounterID) then
                lastEncounter.id, lastEncounter.t = encounterID, GetTime and GetTime() or 0
            end
        elseif event == "CHAT_MSG_LOOT" then
            local msg, player = ...
            if isSecret(msg) or isSecret(player) or type(msg) ~= "string" then return end
            local link = msg:match("|c.-|Hitem:.-|h.-|h|r") or msg:match("|Hitem:.-|h.-|h")
            if not link then return end
            local bonus = isBonusMessage(msg)
            if not bonus then
                -- Beute nur in Instanzen und nur als echter Drop
                local inInstance = IsInInstance and IsInInstance()
                if not inInstance or not isDropMessage(msg) then return end
            end
            pcall(onLoot, link, nil, player, bonus)
        elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
            if ... ~= "player" then return end
            EL:InvalidateIndex()
            if EL.ShareWithGroup then EL:ShareWithGroup(3) end
            if EL.UI and EL.UI.frame and EL.UI.Refresh then EL.UI:Refresh() end
        elseif event == "BAG_UPDATE_DELAYED" then
            EL:InvalidateOwned()
            if EL.UI and EL.UI.frame and EL.UI.frame:IsShown() and EL.UI.Refresh then EL.UI:Refresh() end
        elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "ACTIVE_PLAYER_SPECIALIZATION_CHANGED" then
            EL:InvalidateOwned()
            if EL.UI and EL.UI.frame and EL.UI.UpdateChrome then EL.UI:UpdateChrome() end
        elseif event == "PLAYER_ENTERING_WORLD" and not warned then
            warned = true
            C_Timer.After(8, function()
                local w = EL.db and EL:GetDataWarnings()
                if not w then return end
                local prefix = "|c" .. ns.accentHex .. "EasiiLoot|r: "
                if w.specMismatch then print(prefix .. L.WARN_NO_SPEC:format(w.specMismatch)) end
                if w.stale then print(prefix .. L.WARN_STALE:format(w.days)) end
                if #w.changed > 0 then print(prefix .. L.WARN_GEAR:format(#w.changed)) end
            end)
        end
    end)
end
