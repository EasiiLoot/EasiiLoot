# Reference output from the Python prototype (tools/raidbots_to_import.py), used by gen_test.go.
import sys, json, os
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import raidbots_to_import as r
files = {"RaidRep01":"testdata/raid.json","MplusRep1":"testdata/mplus.json","BonusRep1":"testdata/bonus.json"}
qe = {"qeraidreport":"testdata/qe_raid.json","qedungreport":"testdata/qe_dungeon.json"}
static = [json.load(open("testdata/static_items.json")), json.load(open("testdata/static_instances.json"))]
level = "max"
ids = sys.argv[1:]
if ids and ids[0].startswith("--level="):
    level = ids.pop(0).split("=")[1]
reps=[]; ch=None
for rid in ids:
    if rid in qe:
        c, rp = r.parse_qe_report(rid, r.decode_qe(open(qe[rid]).read()), static, level)
    else:
        c, rp = r.parse_report(rid, json.load(open(files[rid])))
    ch = ch or c; reps += rp
print(json.dumps({"v":1,"generatedAt":0,"character":ch,"reports":r.merge_qe(reps)}))
