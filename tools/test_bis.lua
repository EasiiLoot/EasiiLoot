-- Tests for EasiiLoot/BiS.lua and the BiS tab outside the game. Run from the repo root: lua5.1 tools/test_bis.lua
-- All item IDs are made up.
local mt = {}
local function widget()
    return setmetatable({ _shown = true, _text = "" }, mt)
end
local methods = {
    SetText = function(s, t) s._text = t or "" end, GetText = function(s) return s._text end,
    Show = function(s) s._shown = true end, Hide = function(s) s._shown = false end,
    SetShown = function(s, v) s._shown = v and true or false end,
    IsShown = function(s) return s._shown end, IsVisible = function(s) return s._shown end,
    GetWidth = function() return 600 end, GetHeight = function() return 400 end,
    GetStringWidth = function() return 50 end, GetStringHeight = function() return 12 end,
    GetVerticalScroll = function() return 0 end, GetVerticalScrollRange = function() return 0 end,
    CreateTexture = widget, CreateFontString = widget,
    SetScript = function(s, k, f) s["on" .. k] = f end, HookScript = function() end,
}
mt.__index = function(_, k)
    return methods[k] or (type(k) == "string" and k:match("^[A-Z]") and function() end) or nil
end
function CreateFrame() return widget() end
UIParent, GameTooltip = widget(), widget()
StaticPopupDialogs, SlashCmdList, UISpecialFrames = {}, {}, {}
tinsert, time, date = table.insert, os.time, os.date
function wipe(t) for k in pairs(t) do t[k] = nil end end
function UnitClass() return "Shaman", "SHAMAN", 7 end
function tContains(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
function GetLocale() return "enUS" end
function UnitName() return "Testchar" end
function GetNormalizedRealmName() return "Testrealm" end
local spec = 262
function GetSpecialization() return 1 end
function GetSpecializationInfo() return spec, spec == 262 and "Elemental" or "Restoration" end
function GetSpecializationInfoByID(id) return id, id == 262 and "Elemental" or "Restoration", "", 1, "", "SHAMAN", "Shaman" end
C_Timer = { After = function() end }
INVTYPE_HEAD, INVTYPE_FINGER, INVTYPE_CHEST = "Head", "Finger", "Chest"
local equip = { [101] = "INVTYPE_FINGER", [102] = "INVTYPE_HEAD", [103] = "INVTYPE_CHEST", [104] = "INVTYPE_CHEST", [105] = "INVTYPE_FINGER" }
C_Item = {
    GetItemInfoInstant = function(id) return id, "", "", equip[id] end,
    GetItemInfo = function(id) return "Item" .. tostring(id), "link", 4 end,
    GetDetailedItemLevelInfo = function() return 320 end,
}
local chest -- link of the equipped set piece 103
function GetInventoryItemID(_, s) return s == 1 and 102 or s == 5 and chest and 103 or nil end
function GetInventoryItemLink(_, s) return s == 1 and "link" or s == 5 and chest or nil end

-- journal: dungeon 1304 drops 101, raid 1400 drops 104 (catalyst source)
local open, ready, sel, tier = false, true, nil, 1
local loot = { [1304] = { { 101, 11 } }, [1400] = { { 104, 21 } } }
EncounterJournal = { IsShown = function() return open end }
C_ChallengeMode = { GetMapTable = function() return { 1 } end, GetMapUIInfo = function() return "n", 1, 0, 0, 0, 100 end }
C_EncounterJournal = {
    GetInstanceForGameMap = function() return 1304 end,
    GetLootInfoByIndex = function(i) local e = loot[sel][i] return { itemID = e[1], encounterID = e[2] } end,
}
function EJ_SelectInstance(i) sel = i end
function EJ_SetDifficulty() end
function EJ_GetNumLoot() return ready and #loot[sel] or 0 end
function EJ_SetLootFilter() end
function EJ_GetNumTiers() return 9 end
function EJ_GetCurrentTier() return tier end
function EJ_SelectTier(t) tier = t end
function EJ_GetInstanceByIndex(i) return i == 1 and 1400 or nil end
function EJ_GetInstanceInfo(id) return "Instance" .. id end
function EJ_GetEncounterInfo(id) return "Boss" .. id end

local ns = {}
for _, f in ipairs({ "Locale", "Core", "RaidbotsCSV", "BiSData", "BiS", "QELive", "Features", "Group", "UI" }) do
    assert(loadfile("EasiiLoot/" .. f .. ".lua"))("EasiiLoot", ns)
end
local EL, L = ns.EL, ns.L
EL:InitDB()
local function eq(a, b, what) if a ~= b then error(("%s: got %s, want %s"):format(what, tostring(a), tostring(b)), 2) end end

-- all three views have their own list; entry = { item, level, catalyst source, alternative }
local now = os.time()
ns.BISDATA = { generated = now, specs = { [262] = {
    overall = { { 101, 334, 0 }, { 102, 334, 0 }, { 103, 344, 104 }, { 105, 331, 0, true }, { 103, 334, 106, true } },
    raid = { { 105, 334, 0 } },
}, [264] = { overall = { { 102, 334, 0 }, { 101, 334, 0, true } } } } }

-- journal open / still loading: no wrong claim about the source
open = true
local rows, state = EL:GetBiSRows(262, "overall")
eq(state, "partial", "journal open") eq(rows[1].source, nil, "no source claim")
open, ready = false, false
rows, state = EL:GetBiSRows(262, "overall")
eq(state, "loading", "loading") eq(tier, 1, "tier restored")
ready = true
rows, state = EL:GetBiSRows(262, "overall")
eq(state, nil, "loaded") eq(#rows, 5, "rows")
eq(rows[1].itemId, 102, "head first") eq(rows[1].owned, 320, "owned")
eq(rows[2].itemId, 103, "chest") eq(rows[2].ilvl, 344, "level") eq(rows[2].source, "Catalyst from Item104 · Boss21 · Instance1400", "catalyst")
eq(rows[3].tier, 2, "alternative")
eq(rows[4].itemId, 101, "BiS ring before the alternative") eq(rows[4].source, "Instance1304", "dungeon")
eq(rows[5].tier, 2, "alternative") eq(rows[5].source, L.BIS_OTHER, "crafted")

-- markers follow the active spec
local star = EL.BIS_STAR .. " "
local text, info = EL:GetBiSTooltip(101)
eq(text, star .. "BiS for Elemental Shaman (Overall)", "tooltip") eq(info, L.BIS_TT_NO_SIM, "never simmed")
eq(select(2, EL:GetBiSTooltip(102)), L.TT_OWNED:format(320), "owned beats sim note")
EL.db.profiles.x = { name = "Testchar", realm = "Testrealm", spec = "Elemental Shaman",
    instances = { a = { kind = "dungeon", instanceId = 1304, items = {} } } }
eq(select(2, EL:GetBiSTooltip(101)), L.BIS_TT_NO_UPGRADE, "simmed, no upgrade")
eq(select(2, EL:GetBiSTooltip(101, true)), nil, "no note next to an upgrade value")
EL.db.profiles.x.spec = "Restoration Shaman"
eq(select(2, EL:GetBiSTooltip(101)), L.BIS_TT_NO_SIM, "sim of another spec")
EL.db.profiles.x.spec = "Elemental Shaman"

-- three lists: stored side by side, the preference decides, a missing list falls back
eq(#EL:GetBiSRows(262, "raid"), 1, "raid list") eq(EL:GetBiSList(262, "mythicplus"), nil, "no M+ list")
eq(EL:IsBiS(105), false, "overall preferred")
EL.db.ui.bisView = "raid"
eq(EL:IsBiS(105), true, "raid preferred") eq(EL:IsBiS(101), false, "raid preferred, overall item")
EL.db.ui.bisView = "mythicplus"
eq(select(2, EL:GetBiSTier(101)), "overall", "fallback names its list")
EL.db.ui.bisView = nil
eq(EL:GetBiSTooltip(103) ~= nil, true, "second BiS item")
eq(EL:GetBiSTooltip(105), nil, "no BiS claim for alternatives")
eq(EL:GetBiSTooltip(104), star .. "Catalyst item for your BiS: Elemental Shaman (Overall)", "catalyst source") eq(EL:IsBiS(104), true, "drop to look for")
eq(EL:GetBiSTooltip(106), nil, "catalyst source of an alternative")
eq(EL:IsBiS(103, 104), true, "set piece with the BiS stats") eq(EL:IsBiS(103, 999), false, "set piece from another item")
eq(EL:GetBiSTooltip(103, true, 999), nil, "no BiS claim for other stats")
eq(EL:GetBiSRows(262, "overall")[2].sourceId, 104, "tooltip gets the source")
eq(EL.BuildItemString({ itemId = 103, sourceId = 104, bonusIds = { 4786, 12849 } }),
    "item:103" .. (":"):rep(12) .. "2:4786:12849:1:64:104", "link with source")
eq(EL.LinkSource(EL.BuildItemString({ itemId = 103, sourceId = 104, bonusIds = { 4786 } })), 104, "round trip")
eq(EL.LinkSource("item:103" .. (":"):rep(12) .. ":1:64:104"), 104, "source without bonus IDs")
eq(EL.BuildItemString({ itemId = 101, bonusIds = { 4786 } }), "item:101" .. (":"):rep(12) .. "1:4786", "link without source")
-- same set piece from two items: only the version you have counts as owned
local function wear(link)
    chest = link
    EL:InvalidateOwned()
    local r = EL:GetBiSRows(262, "overall")
    return r[2].owned, r[3].owned
end
local function piece(source) return EL.BuildItemString({ itemId = 103, sourceId = source, bonusIds = { 4786 } }) end
local bisOwned, altOwned = wear(piece(106))
eq(bisOwned, nil, "BiS piece missing") eq(altOwned, 320, "alternative owned")
eq(EL:IsCovered({ itemId = 103, sourceId = 104, ilvl = 320 }), false, "other stats are still an upgrade")
eq(EL:IsCovered({ itemId = 103, sourceId = 106, ilvl = 320 }), true, "same stats")
bisOwned, altOwned = wear(piece(104))
eq(bisOwned, 320, "BiS piece owned") eq(altOwned, nil, "alternative missing")
eq(select(2, EL:GetBiSTooltip(103, false, 104)), L.TT_OWNED:format(320), "tooltip of the owned piece")
bisOwned, altOwned = wear(piece(nil))
eq(bisOwned, 320, "unknown source counts") eq(altOwned, 320, "unknown source counts for both")
wear(nil)
spec = 264
eq(EL:GetBiSTooltip(101), nil, "other spec")
spec = 262

-- every tab still draws, with a BiS upgrade in an open dungeon
EL.db.profiles.x.instances.a = EL:FinalizeInstance({ kind = "dungeon", instanceId = 1304, difficulty = "", items = { { itemId = 101, dps = 10, pct = 1 } } }, 1000)
EL:InvalidateIndex()
EL:ShowUI("dungeon")
local dp = EL.UI.frame.panels.dungeon
dp.headerPool[1].onOnClick(dp.headerPool[1])
eq(dp.itemPool[1].bis:IsShown(), true, "BiS row highlighted")
assert(dp.headerPool[1].diff:GetText():find("1 BiS", 1, true), "BiS count in header")
for _, t in ipairs({ "bis", "import", "dungeon", "raid", "bonus", "plan", "group", "settings" }) do EL:ShowUI(t) end

-- all specs of the class, an old list only gets a note, no data at all
eq(#EL:GetBiSSpecs(), 3, "all shaman specs") eq(EL:GetBiSSpecs()[1], 262, "current spec first")
for _, v in ipairs({ "overall", "mythicplus", "raid" }) do EL.UI.bisView = v EL:ShowUI("bis") end
eq(EL:IsBiSListOld(EL:GetBiSList(262, "raid")), false, "fresh")
eq(EL:IsBiSListOld({ updated = now - 31 * 86400 }), true, "old")
spec = 263
eq(EL:GetBiSTooltip(101), nil, "spec without a list")
EL:ShowUI("bis")
print("ok")
