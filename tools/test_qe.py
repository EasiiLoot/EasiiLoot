"""Tests for EasiiLoot/QELive.lua outside the game. Needs `pip install lupa`. Run from the repo root.

Compares the addon with tools/raidbots_to_import.py on the same synthetic report.
"""
import json
import os
import sys

from lupa.lua51 import LuaRuntime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(ROOT, "tools"))
import raidbots_to_import as ref  # noqa: E402


def read(*p):
    with open(os.path.join(ROOT, *p), encoding="utf-8") as fh:
        return fh.read()


def boot(raid_loot, dungeon_loot):
    """raid_loot/dungeon_loot: {instanceId: [(itemId, encounterId)]} as shown by the Adventure Guide"""
    lua = LuaRuntime(unpack_returned_tuples=True)
    g = lua.globals()

    def conv(v):
        if isinstance(v, dict):
            return lua.table_from({k: conv(x) for k, x in v.items()})
        if isinstance(v, (list, tuple)):
            return lua.table_from([conv(x) for x in v])
        return v
    g.RAIDS, g.LOOT = conv(list(raid_loot)), conv({**raid_loot, **dungeon_loot})
    g.DUNGEONS = conv(list(dungeon_loot))
    lua.execute("""
    ns = {}; time = os.time; ready = true; tier = 3
    wipe = function(t) for k in pairs(t) do t[k] = nil end end
    UnitName = function() return "Testheiler" end
    GetNormalizedRealmName = function() return "Testrealm" end
    C_ChallengeMode = { GetMapTable = function() return DUNGEONS end, GetMapUIInfo = function(i) return "n", i, 0, 0, 0, i end }
    C_EncounterJournal = { GetInstanceForGameMap = function(m) return m end,
        GetLootInfoByIndex = function(i) local e = LOOT[sel][i] return { itemID = e[1], encounterID = e[2] } end }
    EJ_SelectInstance = function(i) sel = i end
    EJ_SetDifficulty = function() end; EJ_SetLootFilter = function() end
    EJ_GetNumLoot = function() return ready and LOOT[sel] and #LOOT[sel] or 0 end
    EJ_GetNumTiers = function() return 11 end; EJ_GetCurrentTier = function() return tier end
    EJ_SelectTier = function(t) tier = t end
    EJ_GetInstanceByIndex = function(i, raid) return raid and tier == 11 and RAIDS[i] or nil end
    EJ_GetEncounterInfo = function(id) return "Boss" .. id end
    """)
    load = lua.eval("function(s, n) return assert(loadstring(s, n)) end")
    for f in ("Locale", "Core", "RaidbotsCSV", "BiSData", "BiS", "QELive"):
        load(read("EasiiLoot", f + ".lua"), f)("EasiiLoot", g.ns)
    EL = g.ns.EL
    EL.JSONDecoder = lambda s: conv(json.loads(s))
    EL.InitDB(EL)
    return g, EL


def summary(profile_instances):
    return {k: sorted((it["itemId"], it["encounterId"], round(it["dps"], 1), round(it["pct"], 3)) for it in v.values())
            for k, v in profile_instances.items()}


def main():
    raids = {1320: [(1002, 2888), (1003, 2874), (1007, 2888), (1001, 2874)], 1317: [(1006, 2849)]}
    dungeons = {1322: [(1004, 1)], 1304: [(1005, 2)]}
    g, EL = boot(raids, dungeons)
    L = g.ns.L
    raid, dung = read("companion/testdata/qe_raid.json"), read("companion/testdata/qe_dungeon.json")
    static = [json.loads(read("companion/testdata/static_items.json")), json.loads(read("companion/testdata/static_instances.json"))]

    # link
    url = "https://questionablyepic.com/live/upgradereport/qeraidreport"
    assert EL.MatchQELink(url + " ") == "qeraidreport" and EL.MatchQELink("https://www.raidbots.com/simbot/report/Ab1") is None
    assert EL.Import(EL, url) == (False, L.QE_LINK_ONLY)
    assert EL.MatchReportLink(url) is None

    # journal not loaded yet
    g.ready = False
    assert EL.DecodeImportString(EL, raid)[2] == "loading"
    g.ready = True
    # item 1008 is in no loot list: the addon retries, then files it under "boss unknown"
    for _ in range(30):
        res = EL.DecodeImportString(EL, raid)
        if not isinstance(res, tuple):
            break
        assert res[2] == "loading", res

    # same result as the Python reference
    ok, msg = EL.Import(EL, raid)
    assert ok, msg
    assert g.tier == 3, "journal tier restored"
    profile = EL.db.profiles["Testheiler-Testrealm|Restoration Shaman"]
    _, reps = ref.parse_qe_report("x", ref.decode_qe(raid), static)
    want = {"%s:%d:%s" % (r["kind"], r["instanceId"], r["difficulty"]):
            sorted((i["itemId"], i["encounterId"], i["dps"], i["pct"]) for i in r["items"]) for r in reps}
    got = summary({k: v["items"] for k, v in profile.instances.items()})
    assert got == want, (got, want)
    for r in reps:
        inst = profile.instances["%s:%d:%s" % (r["kind"], r["instanceId"], r["difficulty"])]
        assert (inst.baseDps, inst.metric, inst.simmedAt, inst.itemCount) == (r["baseDps"], "hps", r["simmedAt"], r["itemCount"])
        assert dict((inst.encounterItemCounts or {}).items()) == r.get("encounterItemCounts", {})
    ch, _ = ref.parse_qe_report("x", ref.decode_qe(raid), static)
    assert {k: list(v.values()) for k, v in profile.equipped.items()} == ch["equipped"]

    # raid + dungeon report: each tab keeps the matching one, in both orders
    def best():
        i = profile.instances
        return i["raid:1320:raid-heroic"].content, i["dungeon:1322:mythic-plus-10"].content
    assert EL.Import(EL, dung)[0] and best() == ("Raid", "Dungeon"), best()
    assert EL.Import(EL, raid)[0] and best() == ("Raid", "Dungeon"), best()

    # errors
    assert EL.DecodeImportString(EL, raid[:900])[1] == L.QE_BROKEN
    assert EL.DecodeImportString(EL, '{"status":"Report not found"}')[1] == L.QE_NOT_FOUND
    print("ok")


if __name__ == "__main__":
    main()
