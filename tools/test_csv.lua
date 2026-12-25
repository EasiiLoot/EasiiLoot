-- Tests for EasiiLoot/RaidbotsCSV.lua outside the game. Run from the repo root: lua5.1 tools/test_csv.lua
local journalShown, journalReady = false, true
local sel, diff, filter = nil, 1, { 7, 262 }
local loot = { -- [instance] = { [difficulty] = { {itemID, encounterID}, ... } }
    [1304] = { [23] = { { 2001, 11 }, { 2002, 12 } }, [8] = { { 2001, 11 } } },
    [1322] = { [23] = { { 3001, 21 } }, [8] = {} },
}
function CreateFrame() return { RegisterEvent = function() end, SetScript = function() end } end
StaticPopupDialogs, SlashCmdList = {}, {}
time = os.time
function wipe(t) for k in pairs(t) do t[k] = nil end end
function GetLocale() return "enUS" end
function UnitName() return "Testchar" end
function GetNormalizedRealmName() return "Testrealm" end
function UnitClass() return "Shaman", "SHAMAN", 7 end
function GetSpecialization() return 1 end
function GetSpecializationInfo() return 262, "Elemental" end
function GetInventoryItemID(_, s) return s == 1 and 999 or nil end
function GetInventoryItemLink(_, s) return s == 1 and "link" or nil end
C_Item = { GetDetailedItemLevelInfo = function() return 300 end }
C_ChallengeMode = { GetMapTable = function() return { 1, 2 } end,
    GetMapUIInfo = function(i) return "n", i, 0, 0, 0, 100 + i end }
C_EncounterJournal = {
    GetInstanceForGameMap = function(m) return ({ [101] = 1304, [102] = 1322 })[m] end,
    GetLootInfoByIndex = function(i) local e = loot[sel][diff][i] return { itemID = e[1], encounterID = e[2] } end,
    GetSlotFilter = function() return 15 end, SetSlotFilter = function() end, ResetSlotFilter = function() end,
}
EncounterJournal = { IsShown = function() return journalShown end }
function EJ_SelectInstance(i) sel = i end
function EJ_SetDifficulty(d) diff = d end
function EJ_GetDifficulty() return diff end
function EJ_GetNumLoot() return journalReady and #loot[sel][diff] or 0 end
function EJ_GetLootFilter() return filter[1], filter[2] end
function EJ_SetLootFilter(a, b) filter = { a, b } end
function EJ_GetEncounterInfo(id) return "Boss" .. id end

local ns = {}
for _, f in ipairs({ "Locale", "Core", "RaidbotsCSV", "BiSData", "BiS", "QELive" }) do
    assert(loadfile("EasiiLoot/" .. f .. ".lua"))("EasiiLoot", ns)
end
local EL = ns.EL
EL:InitDB()
local function eq(a, b, what) if a ~= b then error(("%s: got %s, want %s"):format(what, tostring(a), tostring(b)), 2) end end
local function own() local p = EL:GetActiveProfile() return p end
local HEAD = "name,dps_mean,dps_min,dps_max\n"

-- links
eq(EL.MatchReportLink("https://www.raidbots.com/simbot/report/AbC123"), "AbC123", "link")
eq(EL.MatchReportLink(" raidbots.com/simbot/report/AbC123/simc?x=1 "), "AbC123", "link suffix")
eq(EL.MatchReportLink("https://www.raidbots.com/reports/AbC123/data.csv"), "AbC123", "reports link")
eq(EL.MatchReportLink("https://example.com/simbot/report/AbC123"), nil, "foreign link")
eq(select(2, EL:Import("https://www.raidbots.com/simbot/report/AbC123")), ns.L.ERR_LINK, "link import")

-- raid: best ring slot wins, trash and losses drop out but losses count, catalyst rows keep the item
local ok, msg = EL:Import(HEAD .. "Testchar,1000,900,1100\r\n"
    .. "1296/2639/raid-heroic/1001/678/0/finger1///,1031.04,1,2\r\n"
    .. "1296/2639/raid-heroic/1001/678/0/finger2///,1029,1,2\r\n"
    .. "1296/2640/raid-heroic/1002/678/0/head////1009,1012,1,2\r\n"
    .. "1296/2640/raid-heroic/1003/678/0/feet///,990,1,2\r\n"
    .. "1296/-1/raid-heroic/1004/678/0/head///,1100,1,2\r\n")
assert(ok, msg)
local r = own().instances["raid:1296:raid-heroic"]
eq(own().spec, "Elemental Shaman", "spec") eq(own().equipped.head[1], 999, "gear")
eq(#r.items, 2, "raid items") eq(r.items[1].slot, "finger1", "slot") eq(r.items[1].pct, 3.104, "pct")
eq(r.items[1].encounter, "Boss2639", "boss name") eq(r.itemCount, 3, "pool") eq(r.encounterItemCounts["2640"], 2, "boss pool")

-- M+: journal open -> refused, journal not loaded -> "loading", then mapped; the journal state survives
local MPLUS = HEAD .. '"Testchar",1000,1,2\n-1/-1/mythic-plus-10/2002/684/0/head///,1050,1,2\n'
    .. "-1/-1/mythic-plus-10/8888/684/0/chest////3001,1020,1,2\n-1/-1/mythic-plus-10/7777/684/0/legs///,1010,1,2\n"
journalShown = true
eq(select(2, EL:Import(MPLUS)), ns.L.CSV_CLOSE_JOURNAL, "journal open")
journalShown, journalReady = false, false
eq(select(3, EL:DecodeImportString(MPLUS)), "loading", "loading")
journalReady = true
ok, msg = EL:Import(MPLUS)
assert(ok, msg)
assert(msg:find("Skipped 1", 1, true), msg)
eq(own().instances["dungeon:1304:mythic-plus-10"].items[1].encounterId, 12, "dungeon from item")
eq(own().instances["dungeon:1322:mythic-plus-10"].items[1].itemId, 8888, "dungeon from catalyst source")
assert(own().instances["raid:1296:raid-heroic"], "raid data must survive the M+ import")
eq(diff, 1, "difficulty restored") eq(filter[2], 262, "filter restored")

-- bonus rolls
assert(EL:Import(HEAD .. "Testchar,1000\n-1/1304/dungeon-mythic-weekly10/2001/318,1010\n1320/2883/raid-vault-mythic/5001/344,1005\n"))
eq(own().instances["bonus:1304:dungeon-mythic-weekly10"].source, "dungeon", "bonus dungeon")
eq(own().instances["bonus:1320:raid-vault-mythic"].source, "raid", "bonus raid")

-- set pieces from the Catalyst keep the source item, so each dungeon shows its own stats
assert(EL:Import(HEAD .. "Testchar,1000\n-1/1304/dungeon-mythic-weekly10/9001/318/8017/head////7001,1010\n"
    .. "-1/1304/dungeon-mythic-weekly10/9001/318/8017/head////7002,1020\n"
    .. "-1/1322/dungeon-mythic-weekly10/9001/318/8017/head////7003,1005\n"
    .. "1320/2887/raid-vault-mythic/9001/334/8017/head////,1030\n"))
local two = own().instances["bonus:1304:dungeon-mythic-weekly10"].items
eq(#two, 2, "one entry per source") eq(two[1].sourceId, 7002, "best source first") eq(two[2].sourceId, 7001, "second source")
eq(own().instances["bonus:1322:dungeon-mythic-weekly10"].items[1].sourceId, 7003, "source of the other dungeon")
eq(own().instances["bonus:1320:raid-vault-mythic"].items[1].sourceId, nil, "token has no source")
eq(EL:FindUpgrade(9001, 318, 7003).item.pct, 0.5, "value for this source")
eq(EL:FindUpgrade(9001, 318, 7999).item.pct, 3, "unknown source falls back to the token")
eq(EL.LinkSource("|cffa335ee|Hitem:9001::::::::80:262::16:2:4786:12849:2:28:3615:64:7003:::::|h[x]|h|r"), 7003, "source in a link")
eq(EL.LinkSource("item:9001::::::::::::2:4786:12849"), nil, "link without source") eq(EL.LinkSource(nil), nil, "no link")

-- errors
eq(select(2, EL:Import("Other,1000\n1296/1/raid-heroic/1/1,1001")), ns.L.CSV_OTHER_CHAR:format("Other", "Other"), "other char")
eq(select(2, EL:Import("1296/1/raid-heroic/1/1,1001")), ns.L.CSV_NO_BASE, "no baseline")
eq(EL.IsRaidbotsCSV("name,dps_mean\nTestchar,1000"), false, "header only")
-- spreadsheet round trip
assert(EL:Import("name\tdps_mean\nTestchar\t1000\n1296/2639/raid-mythic/1001/690/0/head///\t1010\n"))

-- item level -> bonus IDs
local savedItem, base, bad = C_Item, 219, nil
C_Item = { GetDetailedItemLevelInfo = function(link)
    local b = tonumber(link:match("::1:(%d+)$"))
    if not b then return base end
    if b == bad then return base end
    return ({ [13836] = 318 })[b] or (b >= 1372 and b <= 1672 and base + b - 1472) or base
end }
eq(EL.BonusForIlvl(1, 318)[2], 13836, "fixed bonus")
eq(EL.BonusForIlvl(1, 350)[2], 1472 + 131, "unknown level uses the offset")
bad = 13836 eq(EL.BonusForIlvl(1, 318)[2], 1472 + 99, "fixed bonus without effect") bad = nil
eq(EL.BonusForIlvl(1, 219), nil, "base level") eq(EL.BonusForIlvl(1, 700), nil, "out of range")
eq(EL.BonusForIlvl(1, nil), nil, "no level")
C_Item = { GetDetailedItemLevelInfo = function() end }
eq(EL.BonusForIlvl(1, 318)[2], 13836, "item not cached yet")
eq(EL.BonusForIlvl(1, 341)[2], 12856, "level of upgraded trinkets and weapons")
C_Item = savedItem
print("ok")
