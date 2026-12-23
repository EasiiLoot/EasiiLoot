-- Tests for EasiiLoot/LFG.lua outside the game. Run from the repo root: lua5.1 tools/test_lfg.lua
local hooks, frames, secrets = {}, {}, {}
function CreateFrame() local f = { ev = {} } function f:RegisterEvent(e) f.ev[e] = true end
    function f:UnregisterEvent() end function f:SetScript(_, fn) f.fn = fn end frames[#frames + 1] = f return f end
function hooksecurefunc(name, fn) local o = _G[name] _G[name] = function(...) o(...) fn(...) end hooks[name] = true end
function issecretvalue(v) return secrets[v] == true end
StaticPopupDialogs, SlashCmdList = {}, {}
function GetLocale() return "enUS" end
function UnitName() return "Tester" end
function GetRealmName() return "Realm" end
function wipe(t) for k in pairs(t) do t[k] = nil end end
function LFGListSearchEntry_Update() end
function LFGListUtil_SetSearchEntryTooltip() end
C_EncounterJournal = { GetInstanceForGameMap = function(m) return ({ [2521] = 1202, [9000] = 1500 })[m] end }
function EJ_GetInstanceInfo(id) return ({ [1202] = "Ruby Life Pools", [1030] = "Temple of Sethraliss" })[id] end
function EJ_GetEncounterInfo(id) return ({ [1] = "Boss Eins", [2] = "Boss Zwei" })[id] end
INVTYPE_TRINKET = "Trinket"
C_Item = { GetItemNameByID = function(id) return "Item" .. id end,
    GetItemInfoInstant = function(id) return id, "Armor", "", id == 1 and "INVTYPE_TRINKET" or "" end }

local acts = {
    [10] = { fullName = "Ruby Life Pools (Mythic Keystone)", mapID = 2521, difficultyID = 8, isMythicPlusActivity = true },
    [11] = { fullName = "Temple of Sethraliss (Mythic Keystone)", difficultyID = 8, isMythicPlusActivity = true }, -- no mapID
    [12] = { fullName = "Ruby Life Pools (Heroic)", mapID = 2521, difficultyID = 2 },
    [13] = { fullName = "Raid (Heroic)", mapID = 9000, difficultyID = 15 },
    [14] = { fullName = "Raid (Mythic)", mapID = 9000, difficultyID = 16 },
    [15] = { fullName = "Other (Mythic Keystone)", mapID = 1, difficultyID = 8, isMythicPlusActivity = true },
}
local results, kills = {}, {}
C_LFGList = {
    HasSearchResultInfo = function(id) return results[id] ~= nil end,
    GetSearchResultInfo = function(id) return results[id] end,
    GetActivityInfoTable = function(id) return acts[id] end,
    GetSearchResultEncounterInfo = function(id) return kills[id] end,
}
for id in pairs(acts) do results[id] = { activityIDs = { id } } end

local ns = {}
for _, f in ipairs({ "Locale", "Core", "Features", "Group", "LFG" }) do
    assert(loadfile("EasiiLoot/" .. f .. ".lua"))("EasiiLoot", ns)
end
local EL = ns.EL
local function it(id, dps, enc) return { itemId = id, dps = dps, encounterId = enc, ilvl = 700 } end
local function inst(kind, id, diff, count, items, enc)
    return { kind = kind, instanceId = id, difficulty = diff, baseDps = 100, itemCount = count, encounterItemCounts = enc, items = items }
end
EasiiLootDB = { ui = { lang = "en" }, lastImported = "Tester-Realm", profiles = { ["Tester-Realm"] = { name = "Tester", realm = "Realm", instances = {
    a = inst("dungeon", 1202, "mythic-plus-10", 10, { it(1, 4), it(2, 1), it(3, 9) }),
    a2 = inst("dungeon", 1202, "mythic-plus-10-vault", 10, { it(1, 8) }),
    b = inst("dungeon", 1030, "mythic-plus-10", nil, { it(4, 1) }),
    r = inst("raid", 1500, "raid-heroic", nil, { it(5, 6, 1), it(6, 2, 2) }, { ["1"] = 5, ["2"] = 5 }),
} } } }
EL:InitDB()
EL.IsCovered = function(_, i) return i.itemId == 3 end -- item 3 is already owned
for _, f in ipairs(frames) do if f.ev.PLAYER_LOGIN and f.ev.ADDON_LOADED and f.fn == EL.InstallLFG then f.fn(f, "PLAYER_LOGIN") end end
EL.InstallLFG()
assert(hooks.LFGListSearchEntry_Update and hooks.LFGListUtil_SetSearchEntryTooltip, "hooks missing")

local function near(a, b) return a and math.abs(a - b) < 1e-6 end
local u = EL:GetActivityUpgrade(acts[10])
assert(near(u.best, 4) and near(u.avg, 0.5), "owned item and vault sim must not count")
u = EL:GetActivityUpgrade(acts[11]) assert(near(u.best, 1) and u.avg == nil, "name fallback")
assert(EL:GetActivityUpgrade(acts[12]) == nil, "heroic dungeon must not show the M+ sim")
u = EL:GetActivityUpgrade(acts[13]) assert(near(u.best, 6) and near(u.avg, 0.8))
u = EL:GetActivityUpgrade(acts[13], { bosseins = true }) assert(near(u.best, 2) and near(u.avg, 0.4), "killed boss")
u = EL:GetActivityUpgrade(acts[13], { bosseins = true, bosszwei = true }) assert(u.best == 0 and not u.avg)
assert(EL:GetActivityUpgrade(acts[14]) == nil and EL:GetActivityUpgrade(acts[15]) == nil)

-- List rows, including recycling a row for another group
local function row(id)
    local e = { resultID = id }
    function e:CreateFontString()
        local fs = {} e.fs = fs
        function fs:SetText(t) fs.text = t end function fs:Show() fs.shown = true end function fs:Hide() fs.shown = false end
        for _, m in ipairs({ "SetFont", "SetShadowOffset", "SetShadowColor", "SetJustifyH", "SetPoint", "SetTextColor" }) do fs[m] = function() end end
        return fs
    end
    function e:IsVisible() return true end
    return e
end
local e = row(10)
LFGListSearchEntry_Update(e) assert(e.fs.shown and e.fs.text:find("+4.00 %%") and e.fs.text:find("avg +0.50 %%", 1, true) == nil and e.fs.text:find("avg", 1, true), e.fs.text)
print("M+ row:   " .. e.fs.text)
e.resultID = 15 LFGListSearchEntry_Update(e) assert(e.fs.shown == false, "recycled row must hide")
e.resultID = 13 kills[13] = { "Boss Eins", "Boss Zwei" } LFGListSearchEntry_Update(e) assert(e.fs.shown and e.fs.text == "no upgrade")
kills[13] = nil
e.resultID = 10 secrets[results[10].activityIDs] = true LFGListSearchEntry_Update(e) assert(not e.fs.shown, "secret data must hide")
secrets = {}
results[99] = nil e.resultID = 99 LFGListSearchEntry_Update(e) assert(not e.fs.shown)
e.resultID = 10 EL:RefreshLFG() assert(not hooks.none)
SlashCmdList.EASIILOOT("lfg") LFGListSearchEntry_Update(e) assert(not e.fs.shown, "switched off")
SlashCmdList.EASIILOOT("lfg") LFGListSearchEntry_Update(e) assert(e.fs.shown, "switched on")

-- Replacement list (EllesmereUI): Blizzard's rows have alpha 0, own rows sit elsewhere in the panel
local alpha = 0
local function node(...) local kids = { ... } return { GetChildren = function() return unpack(kids) end, IsVisible = function() return true end } end
local own, stockRow = row(10), row(10)
local box = node(stockRow) box.GetEffectiveAlpha = function() return alpha end
LFGListFrame = { SearchPanel = node(box, node(node(own))) }
LFGListFrame.SearchPanel.ScrollBox = box
EL.UpdateForeignLFGRows() assert(own.fs and own.fs.shown and not stockRow.fs, "own rows get the badge")
own.resultID = 15 EL.UpdateForeignLFGRows() assert(not own.fs.shown, "recycled own row must hide")
alpha = 1 own.resultID = 10 EL.UpdateForeignLFGRows() assert(not own.fs.shown, "inactive while Blizzard's list shows")
LFGListFrame = nil

local lines = {}
local tt = { AddLine = function(_, t) lines[#lines + 1] = t end, AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " | " .. b end, Show = function(s) s.shown = true end }
LFGListUtil_SetSearchEntryTooltip(tt, 10)
assert(tt.shown and #lines == 5, #lines .. " tooltip lines")
assert(lines[3]:find("Item1 |cff9a9aa0(Trinket)|r", 1, true) and lines[4]:find("^Item2 | "), "item type")
print("Tooltip:" .. table.concat(lines, "\n  "))
print("LFG tests passed")
