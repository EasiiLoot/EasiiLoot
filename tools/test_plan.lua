-- Tests that the weekly plan ignores items the character already has. Run from the repo root: lua5.1 tools/test_plan.lua
local equipped = {} -- slot -> { itemId, ilvl }
StaticPopupDialogs, SlashCmdList = {}, {}
function GetLocale() return "enUS" end
function UnitName() return "Alpha" end
function GetRealmName() return "Realm" end
function wipe(t) for k in pairs(t) do t[k] = nil end end
function GetInventoryItemID(_, slot) return equipped[slot] and equipped[slot][1] end
function GetInventoryItemLink(_, slot) return equipped[slot] and tostring(equipped[slot][2]) end
C_Item = { GetDetailedItemLevelInfo = function(link) return tonumber(link) end }

local ns = {}
for _, f in ipairs({ "Locale", "Core", "Features" }) do
    assert(loadfile("EasiiLoot/" .. f .. ".lua"))("EasiiLoot", ns)
end
local EL = ns.EL

local function item(id, dps, encounterId) return { itemId = id, dps = dps, pct = dps, ilvl = 700, encounterId = encounterId } end
EasiiLootDB = { ui = { lang = "en" }, profiles = { ["Alpha-Realm"] = {
    name = "Alpha", realm = "Realm", updated = 1, instances = {
        d1 = { kind = "dungeon", instanceId = 1, difficulty = "mythic-plus-10", itemCount = 10, items = { item(1, 5), item(2, 3) } },
        d2 = { kind = "dungeon", instanceId = 2, difficulty = "mythic-plus-10", itemCount = 10, items = { item(3, 4) } },
        r1 = { kind = "raid", instanceId = 3, difficulty = "raid-mythic", encounterItemCounts = { ["11"] = 5, ["12"] = 5 },
            items = { item(4, 8, 11), item(5, 2, 12) } },
        b1 = { kind = "bonus", instanceId = 3, difficulty = "raid-mythic", source = "raid", items = { item(6, 9, 11), item(7, 6, 12) } },
    } } } }
EL:InitDB()

local function near(a, b) return math.abs(a - b) < 1e-9 end
local function plan(eq) equipped = eq EL:InvalidateOwned() return EL:BuildWeeklyPlan() end

-- nothing owned
local p = plan({})
assert(p.dungeons[1].inst.instanceId == 1 and p.dungeons[1].best == 5 and p.dungeons[1].n == 2 and near(p.dungeons[1].ev, 0.8))
assert(#p.bosses == 2 and p.bosses[1].encounterId == 11 and p.bonus.item.itemId == 6)
assert(near(p.vault[1].ev[1], 12 / 20) and near(p.vault[2].ev[1], 10 / 10))

-- owned at the simmed item level: not counted, the pool keeps its size
p = plan({ [1] = { 1, 700 }, [2] = { 4, 710 }, [3] = { 6, 700 } })
assert(p.dungeons[1].inst.instanceId == 2 and p.dungeons[2].best == 3 and p.dungeons[2].n == 1 and near(p.dungeons[2].ev, 0.3))
assert(#p.bosses == 1 and p.bosses[1].encounterId == 12)
assert(p.bonus.item.itemId == 7 and p.bonus.best == 6)
assert(near(p.vault[1].ev[1], 7 / 20) and near(p.vault[2].ev[1], 2 / 10))

-- owned at a lower item level: still an upgrade
p = plan({ [1] = { 1, 690 } })
assert(p.dungeons[1].best == 5 and p.dungeons[1].n == 2)

-- everything in a dungeon owned: no upgrade left there
p = plan({ [1] = { 3, 700 } })
assert(p.dungeons[2].inst.instanceId == 2 and p.dungeons[2].best == 0 and p.dungeons[2].n == 0)
print("ok")
