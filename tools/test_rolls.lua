-- Tests for EasiiLoot/Rolls.lua outside the game. Run from the repo root: lua5.1 tools/test_rolls.lua
local frames, timers, secrets = {}, {}, {}
local function fontString()
    local fs = {}
    function fs:SetText(t) fs.text = t end function fs:Show() fs.shown = true end function fs:Hide() fs.shown = false end
    for _, m in ipairs({ "SetFont", "SetPoint", "SetTextColor", "SetWordWrap", "SetSize", "SetJustifyH" }) do fs[m] = function() end end
    return fs
end
function CreateFrame()
    local f = { ev = {}, shown = false, hooks = {} }
    function f:RegisterEvent(e) f.ev[e] = true end
    function f:UnregisterEvent() end
    function f:SetScript(_, fn) f.fn = fn end
    function f:HookScript(_, fn) f.hooks[#f.hooks + 1] = fn end
    function f:IsShown() return f.shown end
    function f:CreateFontString() f.fs = fontString() return f.fs end
    frames[#frames + 1] = f
    return f
end
function issecretvalue(v) return v ~= nil and secrets[v] == true end
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function tick() local t = timers timers = {} for _, fn in ipairs(t) do fn() end end
StaticPopupDialogs, SlashCmdList = {}, {}
local locale, spec, place = "enUS", "Frost", { 15, 2700 }
function GetLocale() return locale end
function UnitName() return "Tester" end
function GetRealmName() return "Realm" end
function GetSpecialization() return 1 end
function GetSpecializationInfo() return 64, spec end
function GetInstanceInfo() return "x", "raid", place[1], "", 0, 0, false, place[2] end
C_EncounterJournal = { GetInstanceForGameMap = function(m) return m == 2700 and 1320 or nil end }
local rolls, ilvls, gear = {}, {}, {}
function GetLootRollItemLink(id) return rolls[id] and rolls[id].link end
function GetLootRollItemInfo(id) return 1, "n", 1, 4, true, rolls[id].need end
C_Item = {
    GetDetailedItemLevelInfo = function(l) return ilvls[l] end,
    IsEquippableItem = function(l) return gear[l] ~= false end,
}

local blizz = {}
for i = 1, 4 do blizz[i] = CreateFrame() _G["GroupLootFrame" .. i] = blizz[i] end

local ns = {}
for _, f in ipairs({ "Locale", "Core", "Features", "Rolls" }) do
    assert(loadfile("EasiiLoot/" .. f .. ".lua"))("EasiiLoot", ns)
end
local EL = ns.EL
local rollFrame = frames[#frames]
assert(rollFrame.ev.START_LOOT_ROLL)
local function it(id, pct, ilvl) return { itemId = id, pct = pct, dps = pct, ilvl = ilvl } end
local function inst(kind, id, diff, items) return { kind = kind, instanceId = id, difficulty = diff, baseDps = 100, items = items } end
EasiiLootDB = { ui = { lang = "en" }, lastImported = "Tester-Realm", profiles = { ["Tester-Realm"] = {
    name = "Tester", realm = "Realm", spec = "Frost Mage", instances = {
        h = inst("raid", 1320, "raid-heroic", { it(1, 2, 334), it(271565, 3, 334), it(5, 1, 334) }),
        v = inst("raid", 1320, "raid-heroic-vault", { it(1, 9, 344) }),
        n = inst("raid", 1320, "raid-normal", { it(1, 1, 321) }),
        d = inst("dungeon", 1202, "mythic-plus-10", { it(7, 4, 330) }),
    } } } }
EL:InitDB()
local owned = {}
function EL:GetOwnedItems() return owned end

local H, N, M = { difficultyID = 15, journalId = 1320 }, { difficultyID = 14, journalId = 1320 }, { difficultyID = 16, journalId = 1320 }
local function check(want, wantPct, wantApprox, ...)
    local s, p, a = EL:GetRollUpgrade(...)
    assert(s == want and p == wantPct and (a or false) == (wantApprox or false),
        ("got %s %s %s, want %s %s %s"):format(tostring(s), tostring(p), tostring(a), tostring(want), tostring(wantPct), tostring(wantApprox)))
end
check("up", 2, false, 1, 318, H, true, true)          -- sim upgraded the drop, same difficulty: exact, never the vault value
check("up", 1, false, 1, 305, N, true, true)
check("up", 9, true, 1, 344 + 3, M, true, true)       -- mythic not simmed: closest item level, marked
check("up", 4, true, 7, 300, { difficultyID = 23 }, true, true)
check("up", 4, false, 7, 330, { difficultyID = 23 }, true, true)
check("up", 3, false, 270910, nil, H, true, true)     -- set token -> set piece
check("up", 3, false, 270909, nil, H, true, true)     -- curio -> best piece
check(nil, nil, nil, 270911, nil, { difficultyID = 23 }, true, true)
check("none", nil, nil, 99, 318, H, true, true)
check(nil, nil, nil, 99, 318, H, false, true)         -- cannot need: may be another spec's item
check(nil, nil, nil, 99, 318, H, true, false)         -- recipe, mount
check(nil, nil, nil, 99, 318, M, true, true)          -- difficulty not simmed
check(nil, nil, nil, 99, 318, { difficultyID = 15, journalId = 1 }, true, true)
owned = { [5] = 334 } check("owned", nil, nil, 5, 334, H, true, true)
check("up", 1, false, 5, 340, H, true, true)          -- higher than the owned one
owned = { [271565] = 334 } check("owned", nil, nil, 270910, 219, H, true, true)
owned = {}
spec = "Fire" check("up", 2, true, 1, 318, H, true, true) check(nil, nil, nil, 99, 318, H, true, true)
locale, spec = "deDE", "Feuer" check("up", 2, false, 1, 318, H, true, true)
locale, spec = "enUS", "Frost"

-- Windows: data arrives late, the window is reused, the raid is left before the roll ends
local fire = function(...) rollFrame.fn(rollFrame, ...) end
fire("PLAYER_LOGIN")
local A, B = "|Hitem:1::|h[a]|h", "|Hitem:99::|h[b]|h"
ilvls[B] = 318
rolls[11] = { link = A, need = true }
blizz[1].shown, blizz[1].rollID = true, 11
fire("START_LOOT_ROLL", 11, 60) tick()
assert(blizz[1].fs.shown and blizz[1].fs.text == "+2.00 %", blizz[1].fs.text)
place = { 0, 1 } ilvls[A] = 318 tick()
assert(blizz[1].fs.text == "+2.00 %", "place at roll start counts")
place = { 15, 2700 }
rolls[12] = { link = B, need = true }
blizz[1].rollID = 12 blizz[1].hooks[1]() tick()
assert(blizz[1].fs.text == "no upgrade")
rolls[13] = { link = B, need = false }
blizz[1].rollID = 13 blizz[1].hooks[1]() tick()
assert(blizz[1].fs.shown == false, "reused window must not keep the old value")
blizz[1].rollID = 11 EL:RefreshRolls() assert(blizz[1].fs.shown)
secrets[A] = true EL:RefreshRolls() assert(not blizz[1].fs.shown) secrets = {}
EL.db.ui.rolls = false EL:RefreshRolls() assert(not blizz[1].fs.shown) EL.db.ui.rolls = true
-- never stops retrying forever
rolls[14] = {} blizz[1].rollID = 14 fire("START_LOOT_ROLL", 14, 60)
local n = 0 while #timers > 0 do n = n + 1 assert(n < 20) tick() end
-- EllesmereUI list, including its sample rows without a roll
local row, sample = CreateFrame(), CreateFrame()
row.shown, row.data, sample.shown, sample.data = true, { rollID = 11 }, true, { link = A }
blizz[1].shown = false
EllesmereUILootRolls = { GetChildren = function() return row, sample end }
EL:RefreshRolls()
assert(row.fs.shown and row.fs.text == "+2.00 %" and not sample.fs)
print("ok")
