-- Tests for EasiiLoot/BiS.lua and the BiS tab outside the game. Run from the repo root: lua5.1 tools/test_bis.lua
-- All item IDs are made up; the addon ships no BiS data.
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
function GetInventoryItemID(_, s) return s == 1 and 102 or nil end
function GetInventoryItemLink(_, s) return s == 1 and "link" or nil end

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
for _, f in ipairs({ "Locale", "Core", "RaidbotsCSV", "BiS", "Features", "Group", "UI" }) do
    assert(loadfile("EasiiLoot/" .. f .. ".lua"))("EasiiLoot", ns)
end
local EL, L = ns.EL, ns.L
EL:InitDB()
local function eq(a, b, what) if a ~= b then error(("%s: got %s, want %s"):format(what, tostring(a), tostring(b)), 2) end end

-- plain JSON behind the prefix: compression itself is the client's job
local payload
EL.JSONDecoder = function() return payload end
local STR = "KeystoneLoot:v3,e30=" -- "{}"
payload = { ["262"] = { { itemId = 101, tier = 3, bonusIds = { 1, 2 } }, { itemId = 102, tier = 3 }, { itemId = 103, tier = 3 },
    { itemId = 104, tier = 5 }, { itemId = 105 }, { itemId = 106, tier = 4 }, { itemId = "x" } } }

-- empty tab works and points to the right page
EL:ShowUI("bis")
eq(EL:GetBiSURL(262), "https://keystoneloot.io/en/classes/shaman/elemental", "url")
eq(EL:GetBiSURL(nil), "https://keystoneloot.io/en/classes", "url without spec")

local ok, msg = EL:Import(STR)
assert(ok, msg)
eq(msg, L.BIS_IMPORT_OK:format(5, "Elemental Shaman"), "message")
eq(next(EL.db.profiles), nil, "sim profiles untouched")

-- journal open / still loading: no wrong claim about the source
open = true
local rows, state = EL:GetBiSRows(262)
eq(state, "partial", "journal open") eq(rows[1].source, nil, "no source claim")
open, ready = false, false
rows, state = EL:GetBiSRows(262)
eq(state, "loading", "loading") eq(tier, 1, "tier restored")
ready = true
rows, state = EL:GetBiSRows(262)
eq(state, nil, "loaded") eq(#rows, 4, "rows without transmog and catalyst sources")
eq(rows[1].itemId, 102, "head first") eq(rows[1].owned, 320, "owned")
eq(rows[2].itemId, 103, "chest") eq(rows[2].source, "Catalyst from Item104 · Boss21 · Instance1400", "catalyst")
eq(rows[3].itemId, 101, "BiS ring before must-have ring") eq(rows[3].source, "Instance1304", "dungeon")
eq(rows[4].tier, 2, "default tier")

-- markers follow the active spec
eq(EL:GetBiSTooltip(101), "BiS for Elemental Shaman", "tooltip")
eq(EL:GetBiSTooltip(105), nil, "no BiS claim for lower tiers")
spec = 264
eq(EL:GetBiSTooltip(101), nil, "other spec")
spec = 262

-- every tab still draws
for _, t in ipairs({ "bis", "import", "dungeon", "raid", "bonus", "plan", "group", "settings" }) do EL:ShowUI(t) end

-- errors, wipe
eq(select(2, EL:Import("KeystoneLoot:v2,abc")), L.BIS_ERR_VERSION, "old version")
payload = {}
eq(select(2, EL:Import(STR)), L.BIS_ERR_EMPTY, "empty")
EL:WipeAll()
eq(EL.db.bis, nil, "wiped")
print("ok")
