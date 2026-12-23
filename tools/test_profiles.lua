-- Tests which profile is shown per character. Run from the repo root: lua5.1 tools/test_profiles.lua
local player, spec, tooltipHook = "Alpha", "Elemental", nil
StaticPopupDialogs, SlashCmdList = {}, {}
function GetLocale() return "enUS" end
function UnitName() return player end
function GetRealmName() return "Realm" end
function GetSpecialization() return 1 end
function GetSpecializationInfo() return 1, spec end
function wipe(t) for k in pairs(t) do t[k] = nil end end
Enum = { TooltipDataType = { Item = 1 } }
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) tooltipHook = fn end }

local ns = {}
for _, f in ipairs({ "Locale", "Core", "Features", "Group" }) do
    assert(loadfile("EasiiLoot/" .. f .. ".lua"))("EasiiLoot", ns)
end
local EL = ns.EL

local function profile(name, sp)
    return { name = name, realm = "Realm", spec = sp, updated = 1, instances = { a = {
        kind = "dungeon", instanceId = 1, difficulty = "mythic-plus-10", baseDps = 100,
        items = { { itemId = 42, dps = 5, ilvl = 700 } } } } }
end
EasiiLootDB = { ui = { lang = "en" }, lastImported = "Alpha-Realm",
    profiles = { ["Alpha-Realm"] = profile("Alpha", "Elemental Shaman") } }
EL:InitDB()

local function login(name) player = name EL:InvalidateIndex() end
local function tooltipLines()
    local n = 0
    local tt = { AddLine = function() n = n + 1 end, AddDoubleLine = function() n = n + 1 end }
    tooltipHook(tt, { id = 42 })
    return n
end

-- own data
assert(select(2, EL:GetActiveProfile()) == "Alpha-Realm")
assert(tooltipLines() > 0)
-- own data of another spec still shows (with a note)
spec = "Enhancement" EL:InvalidateIndex()
assert(select(2, EL:GetActiveProfile()) == "Alpha-Realm" and tooltipLines() > 0)

-- character without data: nothing anywhere, nothing shared with the group
login("Beta")
assert(EL:GetActiveProfile() == nil)
assert(tooltipLines() == 0)
assert(next(EL:GetUpgradeIndex()) == nil and #EL:GetInstances("dungeon") == 0)
assert(EL:GetShareSummary() == nil and EL:GetDataWarnings() == nil)
assert(#EL:BuildWeeklyPlan().dungeons == 0)

-- picking another character on purpose still works, and can be undone
EL:SetActiveProfile("Alpha-Realm")
assert(select(2, EL:GetActiveProfile()) == "Alpha-Realm" and tooltipLines() > 0)
EL:SetActiveProfile(nil)
assert(EL:GetActiveProfile() == nil and tooltipLines() == 0)

-- once the character has its own data, it is used
EL.db.profiles["Beta-Realm"] = profile("Beta", "Enhancement Shaman")
EL:InitDB() -- normalizes the new profile
EL:InvalidateIndex()
assert(select(2, EL:GetActiveProfile()) == "Beta-Realm" and tooltipLines() > 0)
print("ok")
