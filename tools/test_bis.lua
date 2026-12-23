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
for _, f in ipairs({ "Locale", "Core", "RaidbotsCSV", "BiSData", "BiS", "Features", "Group", "UI" }) do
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
eq(EL:GetBiSURL(262, "mythicplus"), "https://keystoneloot.io/en/classes/shaman/elemental/mythic-plus", "M+ url")
eq(EL:GetBiSURL(nil), "https://keystoneloot.io/en/classes", "url without spec")

-- prototype data with a single list per spec moves to "overall"
EL.db.bis = { [262] = { updated = 1, items = {} } }
EL:MigrateBiS()
eq(EL.db.bis[262].overall.updated, 1, "migrated")

local ok, msg = EL:Import(STR)
assert(ok, msg)
eq(msg, L.BIS_IMPORT_OK:format("Overall", 5, "Elemental Shaman"), "message")
eq(next(EL.db.profiles), nil, "sim profiles untouched")

-- journal open / still loading: no wrong claim about the source
open = true
local rows, state = EL:GetBiSRows(262, "overall")
eq(state, "partial", "journal open") eq(rows[1].source, nil, "no source claim")
open, ready = false, false
rows, state = EL:GetBiSRows(262, "overall")
eq(state, "loading", "loading") eq(tier, 1, "tier restored")
ready = true
rows, state = EL:GetBiSRows(262, "overall")
eq(state, nil, "loaded") eq(#rows, 4, "rows without transmog and catalyst sources")
eq(rows[1].itemId, 102, "head first") eq(rows[1].owned, 320, "owned")
eq(rows[2].itemId, 103, "chest") eq(rows[2].source, "Catalyst from Item104 · Boss21 · Instance1400", "catalyst")
eq(rows[3].itemId, 101, "BiS ring before must-have ring") eq(rows[3].source, "Instance1304", "dungeon")
eq(rows[4].tier, 2, "default tier")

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
payload = { ["262"] = { { itemId = 105, tier = 3 } } }
assert(EL:Import(STR, "raid"))
eq(#EL:GetBiSRows(262, "raid"), 1, "raid list") eq(#EL:GetBiSRows(262, "overall"), 4, "overall list kept")
eq(EL:IsBiS(105), false, "overall preferred")
EL.db.ui.bisView = "raid"
eq(EL:IsBiS(105), true, "raid preferred") eq(EL:IsBiS(101), false, "raid preferred, overall item")
EL.db.ui.bisView = "mythicplus"
eq(select(2, EL:GetBiSTier(101)), "overall", "fallback names its list")
EL.db.ui.bisView = nil
eq(EL:GetBiSTooltip(103) ~= nil, true, "second BiS item")
eq(EL:GetBiSTooltip(105), nil, "no BiS claim for lower tiers")
spec = 264
eq(EL:GetBiSTooltip(101), nil, "other spec")
spec = 262

-- every tab still draws, with a BiS upgrade in an open dungeon and a BiS string in the import preview
EL.db.profiles.x.instances.a = EL:FinalizeInstance({ kind = "dungeon", instanceId = 1304, difficulty = "", items = { { itemId = 101, dps = 10, pct = 1 } } }, 1000)
EL:InvalidateIndex()
EL:ShowUI("dungeon")
local dp = EL.UI.frame.panels.dungeon
dp.headerPool[1].onOnClick(dp.headerPool[1])
eq(dp.itemPool[1].bis:IsShown(), true, "BiS row highlighted")
assert(dp.headerPool[1].diff:GetText():find("1 BiS", 1, true), "BiS count in header")
local after
C_Timer.After = function(_, f) after = f end
local ip = EL.UI.frame.panels.import
ip.edit:SetText(STR .. (" "):rep(200))
ip.edit.onOnTextChanged(ip.edit, true)
after()
assert(ip.pending, "preview")
C_Timer.After = function() end
for _, t in ipairs({ "bis", "import", "dungeon", "raid", "bonus", "plan", "group", "settings" }) do EL:ShowUI(t) end

-- imported lists have no item level: use the best normal sim, not bonus rolls or the vault
local realLevel = C_Item.GetDetailedItemLevelInfo
C_Item.GetDetailedItemLevelInfo = function() return 219 end
local function inst(kind, diff, lvl) return { kind = kind, instanceId = 1400, difficulty = diff, items = { { itemId = 900, pct = 1, dps = 1, ilvl = lvl } } } end
local prof = EL.db.profiles.x.instances
prof.r, prof.b, prof.v = inst("raid", "raid-mythic", 334), inst("bonus", "raid-vault-mythic", 344), inst("raid", "raid-mythic-vault", 350)
EL:InvalidateIndex()
for _, r in ipairs(EL:GetBiSRows(262, "overall")) do if r.itemId == 103 then eq(r.ilvl, 334, "level from normal sims") end end
C_Item.GetDetailedItemLevelInfo = realLevel
prof.r, prof.b, prof.v = nil, nil, nil
EL:InvalidateIndex()

-- built-in database: wins over imports, knows all specs of the class, expires after 30 days
ns.BISDATA = { generated = os.time() - 86400, specs = { [262] = { mythicplus = { players = 50, { 103, 80, 334 }, { 105, 40, 0 } } } } }
rows = EL:GetBiSRows(262, "mythicplus")
eq(rows[1].itemId, 103, "database item") eq(rows[1].share, 80, "share") eq(rows[1].ilvl, 334, "level") eq(rows[2].ilvl, nil, "no level")
eq(EL:GetBiSList(262, "raid"), nil, "imports hidden once there is a database")
eq(select(2, EL:GetBiSTier(103)), "mythicplus", "fallback to an existing view")
eq(#EL:GetBiSSpecs(), 3, "all shaman specs") eq(EL:GetBiSSpecs()[1], 262, "current spec first")
for _, v in ipairs({ "mythicplus", "raid" }) do EL.UI.bisView = v EL:ShowUI("bis") end
ns.BISDATA.generated = os.time() - 31 * 86400
eq(EL:HasBiSDatabase(), false, "expired") eq(EL:IsBiSDatabaseExpired(), true, "expired note")
EL:ShowUI("bis")
ns.BISDATA = nil

-- errors, wipe
eq(select(2, EL:Import("KeystoneLoot:v2,abc")), L.BIS_ERR_VERSION, "old version")
payload = {}
eq(select(2, EL:Import(STR)), L.BIS_ERR_EMPTY, "empty")
EL:WipeAll()
eq(EL.db.bis, nil, "wiped")
print("ok")
