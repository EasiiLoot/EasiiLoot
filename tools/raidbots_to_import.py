#!/usr/bin/env python3
"""
Raidbots Droptimizer -> Import-String für das WoW-Addon "EasiiLoot".

Vorläufer der Companion-App: lädt einen oder mehrere Droptimizer-Reports
(Report-URL, Report-ID oder lokale data.json) und erzeugt einen Import-String
"RBDT1:<base64(zlib(JSON))>", den man ingame in den Reiter "Import" einfügt.

Beispiele:
  python raidbots_to_import.py https://www.raidbots.com/simbot/report/AbCdEf123
  python raidbots_to_import.py AbCdEf123 XyZ987abc      # Raid- und M+-Report zusammen
  python raidbots_to_import.py data.json --json         # nur Payload-JSON ausgeben

Nur Python-Standardbibliothek, Python 3.8+.
"""
import argparse
import base64
import json
import re
import sys
import time
import urllib.request
import zlib

PREFIX = "RBDT1:"
REPORT_URL = "https://www.raidbots.com/simbot/report/{id}/data.json"


def load_report(src):
    """src: URL, Report-ID oder Pfad zu data.json. Gibt (report_id, dict) zurück."""
    m = re.search(r"simbot/report/([A-Za-z0-9]+)", src)
    if m or re.fullmatch(r"[A-Za-z0-9]{6,}", src):
        rid = m.group(1) if m else src
        req = urllib.request.Request(REPORT_URL.format(id=rid), headers={"User-Agent": "droptimizer-import-tool"})
        with urllib.request.urlopen(req, timeout=60) as r:
            return rid, json.loads(r.read().decode("utf-8"))
    with open(src, "r", encoding="utf-8") as fh:
        return src, json.load(fh)


def _num(v, default=None):
    try:
        return float(v)
    except (TypeError, ValueError):
        return default


def _int(v, default=None):
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return default


def parse_report(report_id, data):
    simbot = data.get("simbot") or {}
    sim_type = simbot.get("simType")
    if sim_type and sim_type != "droptimizer":
        raise ValueError(f"Report {report_id} ist kein Droptimizer-Report (simType={sim_type}).")
    meta = simbot.get("meta") or {}
    sim = data["sim"]
    player = sim["players"][0]
    profilesets = sim.get("profilesets") or {}
    metric = (profilesets.get("metric") or "dps").lower()
    collected = player.get("collected_data") or {}
    base = _num(((collected.get(metric) or collected.get("dps") or {}).get("mean")), 0.0)

    form = (meta.get("rawFormData") or {})
    drop_form = form.get("droptimizer") or {}
    report_difficulty = str(drop_form.get("difficulty") or "")
    # Bonusroll-Droptimizer: Instanz -101 bzw. Schwierigkeit "bonus-roll-..."
    is_bonus = _int(drop_form.get("instance")) == -101 or report_difficulty.startswith("bonus-roll")

    # Bibliotheken für Namen/Quellen
    item_lib, bonus_lib = {}, {}
    for it in meta.get("itemLibrary") or []:
        iid = _int(it.get("id"))
        if iid is not None:
            item_lib.setdefault(iid, it)
            b = str(it.get("bonus_id") or "")
            if b:
                k = (iid, _int(it.get("instanceId")), _int(it.get("encounterId")), str(it.get("difficulty") or ""))
                bonus_lib.setdefault(k, []).append((_int(it.get("itemLevel")), b))

    def bonus_ids(item_id, raw_inst, raw_enc, diff, ilvl):
        cands = bonus_lib.get((item_id, raw_inst, raw_enc, diff)) or []
        if not cands:
            return None
        best = next((b for lv, b in cands if lv == ilvl), cands[0][1])
        ids = [int(x) for x in best.split("/") if x.isdigit()]
        return ids or None
    inst_names, enc_names, inst_types, dungeon_encs = {}, {}, {}, set()
    for inst in meta.get("instanceLibrary") or []:
        iid = _int(inst.get("id", inst.get("instanceId")))
        if iid is None:
            continue
        inst_names[iid] = inst.get("name")
        t = str(inst.get("type") or inst.get("instanceType") or "").lower()
        if t:
            inst_types[iid] = t
        for enc in inst.get("encounters") or []:
            eid = _int(enc.get("id", enc.get("encounterId")))
            if eid is not None:
                enc_names[eid] = enc.get("name")
                if str(enc.get("encounterType") or "").lower() == "dungeon":
                    dungeon_encs.add(eid)

    def resolve_source(item_id):
        it = item_lib.get(item_id) or {}
        for s in it.get("sources") or []:
            iid = _int(s.get("instanceId"))
            if iid is not None and iid > 0:
                return iid, _int(s.get("encounterId"), 0)
        return None, None

    groups = {}
    for row in profilesets.get("results") or []:
        parts = str(row.get("name", "")).split("/")
        if len(parts) < 5:
            continue
        inst_id, enc_id = _int(parts[0]), _int(parts[1])
        raw_inst, raw_enc = inst_id, enc_id
        diff = parts[2] or report_difficulty
        item_id, ilvl = _int(parts[3]), _int(parts[4])
        slot = parts[6] if len(parts) > 6 else None
        catalyst_src = _int(parts[-1]) if len(parts) > 7 and parts[-1] else None
        mean = _num(row.get("mean"))
        if item_id is None or mean is None:
            continue

        # Bonusroll: Dungeon-Zeilen kommen als "-1/<dungeonInstanceId>/..."
        if is_bonus and (inst_id is None or inst_id <= 0) and enc_id is not None and (
                enc_id in dungeon_encs or "dungeon" in inst_types.get(enc_id, "")):
            inst_id, enc_id = enc_id, 0
        # M+ / instanzübergreifende Reports: Instanz über die Item-Quelle bestimmen
        elif inst_id is None or inst_id <= 0:
            inst_id, enc_id = resolve_source(catalyst_src or item_id)
            if inst_id is None:
                continue
        elif enc_id is not None and enc_id < 0:
            continue  # Trash-Drops auslassen

        gain = mean - base
        lib = item_lib.get(item_id) or {}
        key = (inst_id, diff)
        g = groups.setdefault(key, [])
        g.append({
            "itemId": item_id,
            "ilvl": ilvl,
            "slot": slot,
            "encounterId": enc_id or 0,
            "encounter": enc_names.get(enc_id),
            "name": lib.get("name"),
            "bonusIds": bonus_ids(item_id, raw_inst, raw_enc, diff, ilvl),
            "dps": round(gain, 1),
            "pct": round(gain / base * 100, 3) if base else 0,
        })

    sim_date = _num(simbot.get("date"))
    simmed_at = int(sim_date / 1000) if sim_date else None
    reports = []
    for (inst_id, diff), items in groups.items():
        t = inst_types.get(inst_id, "")
        is_dungeon = (
            "dungeon" in t or "party" in t
            or "mythic-plus" in diff or "mythic-plus" in report_difficulty
            or diff.startswith("dungeon")
        )
        for i in items:
            for k in [k for k, v in i.items() if v is None]:
                del i[k]
        kind = "dungeon" if is_dungeon else "raid"
        # Anzahl gesimmter Items (auch ohne Upgrade) für Erwartungswerte im Wochenplan
        uniq = {(i["itemId"], i["encounterId"]) for i in items}
        per_enc = {}
        for _iid, eid in uniq:
            per_enc[eid] = per_enc.get(eid, 0) + 1
        item_count = len(uniq)
        items = [i for i in items if i["dps"] > 0]
        rep = {
            "reportId": report_id,
            "itemCount": item_count,
            "kind": "bonus" if is_bonus else kind,
            "instanceId": inst_id,
            "difficulty": diff,
            "baseDps": round(base, 1),
            "metric": metric,
            "items": items,
        }
        if simmed_at:
            rep["simmedAt"] = simmed_at
        if any(e for e in per_enc):
            rep["encounterItemCounts"] = {str(e): n for e, n in sorted(per_enc.items()) if e}
        if is_bonus:
            rep["source"] = kind
        if inst_names.get(inst_id):
            rep["instanceName"] = inst_names[inst_id]
        reports.append(rep)

    character = {"name": player.get("name")}
    spec = player.get("specialization")
    if spec:
        character["spec"] = spec
    if simbot.get("charClass"):
        character["class"] = simbot["charClass"]
    # Ausgerüstetes Gear zum Sim-Zeitpunkt (für "Gear geändert"-Hinweis)
    equipped = {}
    for slot, g in (player.get("gear") or {}).items():
        if not isinstance(g, dict):
            continue
        m = re.search(r"(?:^|,)id=(\d+)", str(g.get("encoded_item") or ""))
        if m:
            equipped[slot] = [int(m.group(1)), _int(g.get("ilevel"), 0)]
    if equipped:
        character["equipped"] = equipped
    for src in (form.get("character") or {}, simbot.get("character") or {}):
        if isinstance(src, dict) and src.get("realm"):
            character["realm"] = src["realm"]
            break
    return character, reports


def build_payload(sources, replace=False):
    character, reports = None, []
    for src in sources:
        rid, data = load_report(src)
        ch, reps = parse_report(rid, data)
        character = character or ch
        reports.extend(reps)
    payload = {"v": 1, "generatedAt": int(time.time()), "character": character or {}, "reports": reports}
    if replace:
        payload["replace"] = True
    return payload


def encode(payload, compress=True):
    raw = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    if compress:
        raw = zlib.compress(raw, 9)
    return PREFIX + base64.b64encode(raw).decode("ascii")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("sources", nargs="+", help="Report-URL, Report-ID oder Pfad zu data.json")
    ap.add_argument("--replace", action="store_true", help="ingame alle alten Daten dieses Charakters ersetzen")
    ap.add_argument("--no-compress", action="store_true", help="JSON nur base64-kodieren (größer, zum Debuggen)")
    ap.add_argument("--json", action="store_true", help="Payload als lesbares JSON ausgeben statt Import-String")
    args = ap.parse_args()

    payload = build_payload(args.sources, args.replace)
    if args.json:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        print(encode(payload, compress=not args.no_compress))
    n = sum(len(r["items"]) for r in payload["reports"])
    print(f"# {len(payload['reports'])} Instanz(en), {n} Upgrade(s)", file=sys.stderr)


if __name__ == "__main__":
    main()
