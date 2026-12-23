#!/usr/bin/env python3
"""
Raidbots Droptimizer -> Import-String für das WoW-Addon "EasiiLoot".

Vorläufer der Companion-App: lädt einen oder mehrere Droptimizer-Reports
(Report-URL, Report-ID oder lokale data.json) und erzeugt einen Import-String
"RBDT1:<base64(zlib(JSON))>", den man ingame in den Reiter "Import" einfügt.

Heiler: Links von QE Live (questionablyepic.com, "Upgrade Finder") gehen genauso.

Beispiele:
  python raidbots_to_import.py https://www.raidbots.com/simbot/report/AbCdEf123
  python raidbots_to_import.py AbCdEf123 XyZ987abc      # Raid- und M+-Report zusammen
  python raidbots_to_import.py data.json --json         # nur Payload-JSON ausgeben
  python raidbots_to_import.py https://questionablyepic.com/live/upgradereport/abcdefhijklm

Nur Python-Standardbibliothek, Python 3.8+.
"""
import argparse
import base64
import json
import os
import re
import sys
import tempfile
import time
import urllib.request
import zlib
from email.utils import parsedate_to_datetime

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


# ---------- QE Live (Heiler) ----------

QE_API = "https://questionablyepic.com/api/getUpgradeReport.php?reportID={id}"
STATIC_URL = "https://www.raidbots.com/static/data/live/{file}"
STATIC_FILES = ("encounter-items.json", "instances.json")
STATIC_MAX_AGE = 24 * 3600

QE_RAID_DIFF = ["lfr", "normal", "heroic", "mythic"]      # Index = dropDifficulty
QE_KEYS = [0, 2, 4, 5, 6, 7, 8, 10]                       # Index -> kleinste Schlüsselstufe (0 = M0)
QE_SLOTS = {
    "Head": ["head"], "Neck": ["neck"], "Shoulder": ["shoulder"], "Back": ["back"], "Chest": ["chest"],
    "Wrist": ["wrist"], "Hands": ["hands"], "Waist": ["waist"], "Legs": ["legs"], "Feet": ["feet"],
    "Finger": ["finger1", "finger2"], "Trinket": ["trinket1", "trinket2"],
    "1H Weapon": ["main_hand"], "2H Weapon": ["main_hand"],
    "Offhand": ["off_hand"], "Holdable": ["off_hand"], "Shield": ["off_hand"],
}
INVENTORY_SLOTS = {
    1: "head", 2: "neck", 3: "shoulder", 5: "chest", 6: "waist", 7: "legs", 8: "feet", 9: "wrist",
    10: "hands", 11: "finger1", 12: "trinket1", 13: "main_hand", 14: "off_hand", 15: "main_hand",
    16: "back", 17: "main_hand", 20: "chest", 21: "main_hand", 22: "off_hand", 23: "off_hand", 26: "main_hand",
}


def qe_report_id(src):
    """Report-ID aus einem QE-Live-Link oder einer nackten ID (12 Kleinbuchstaben), sonst None."""
    m = re.search(r"questionablyepic\.com/\S*?upgradereport/([A-Za-z0-9]+)", src)
    if m:
        return m.group(1)
    return src if re.fullmatch(r"[a-z]{12}", src) else None


def _get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "droptimizer-import-tool"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read().decode("utf-8")


def decode_qe(body):
    """QE Live liefert einen JSON-String, in dem noch einmal JSON steckt."""
    data = json.loads(body)
    if isinstance(data, str):
        data = json.loads(data)
    if not isinstance(data, dict) or not isinstance(data.get("results"), list):
        raise ValueError((data.get("status") if isinstance(data, dict) else None) or "unbekanntes Format")
    return data


def load_static():
    """Raidbots Static Data (Item -> Boss/Dungeon), 24 Stunden lokal zwischengespeichert."""
    out = []
    for name in STATIC_FILES:
        path = os.path.join(tempfile.gettempdir(), "easiiloot-" + name)
        if not os.path.exists(path) or time.time() - os.path.getmtime(path) > STATIC_MAX_AGE:
            body = _get(STATIC_URL.format(file=name))
            json.loads(body)
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(body)
        with open(path, "r", encoding="utf-8") as fh:
            out.append(json.load(fh))
    return tuple(out)


def parse_qe_report(report_id, data, static, level="max"):
    """level: "max" = Items voll aufgewertet, "drop" = Itemstufe beim Droppen."""
    if (data.get("gameType") or "Retail") != "Retail":
        raise ValueError("Report ist nicht für Retail.")
    items_lib = {}
    for it in static[0]:
        iid = _int(it.get("id"))
        if iid is not None:
            items_lib.setdefault(iid, it)
    inst_names, inst_types, enc_names = {}, {}, {}
    for inst in static[1]:
        iid = _int(inst.get("id"))
        if iid is None:
            continue
        inst_names[iid] = inst.get("name")
        inst_types[iid] = str(inst.get("type") or "").lower()
        for enc in inst.get("encounters") or []:
            eid = _int(enc.get("id"))
            if eid is not None:
                enc_names.setdefault(eid, enc.get("name"))

    # Set-Teile droppen als Token: "contains" nennt die Teile, das Token hat den Boss.
    # Bei mehreren zählt das Token mit den wenigsten Teilen (nicht das Kuriosum für alle Slots).
    tokens = {}
    for tok in static[0]:
        parts = tok.get("contains") or []
        for part in parts:
            pid = _int(part)
            if pid is not None and (pid not in tokens or len(parts) < len(tokens[pid]["contains"])):
                tokens[pid] = tok

    def source(item_id, loc):
        sources = list((items_lib.get(item_id) or {}).get("sources") or [])
        sources += (tokens.get(item_id) or {}).get("sources") or []
        for s in sources:
            iid, eid = _int(s.get("instanceId"), 0), _int(s.get("encounterId"), 0)
            if loc == "Raid" and iid > 0 and eid > 0 and inst_types.get(iid) == "raid":
                return iid, eid
            if loc == "Dungeon":
                if iid == -1 and eid > 0:
                    return eid, 0
                if iid > 0 and inst_types.get(iid) == "dungeon":
                    return iid, 0
        return None

    rows = []
    for r in data["results"]:
        item_id, raw, pct = _int(r.get("item")), _num(r.get("rawDiff")), _num(r.get("percDiff"))
        if item_id is None or raw is None or pct is None or r.get("dropLoc") not in ("Raid", "Dungeon"):
            continue  # Handwerk und Tiefen haben im Addon keinen Reiter
        rows.append((r["dropLoc"], r.get("dropType"), _int(r.get("dropDifficulty"), -1), item_id, _int(r.get("level")), raw, pct))

    # Raid-Items ohne bekannten Boss kommen zum Raid mit den meisten Items (Boss 0)
    count, main_raid = {}, None
    for loc, *_rest in rows:
        src = source(_rest[2], loc) if loc == "Raid" else None
        if src:
            count[src[0]] = count.get(src[0], 0) + 1
            if main_raid is None or count[src[0]] > count[main_raid]:
                main_raid = src[0]

    # HPS der angelegten Ausrüstung aus der Zeile mit dem größten Unterschied (geringster Rundungsfehler)
    base, biggest = 0, 0
    for *_rest, raw, pct in rows:
        if pct and raw / pct > 0 and abs(raw) > biggest:
            biggest, base = abs(raw), round(raw / pct * 100)

    # Ist Dungeon-Loot schon auf dem Vault-Track, gibt es keine "max"-Zeilen: "bonus" ist dort dasselbe
    has_max = {loc: any(r[0] == loc and r[1] == "max" for r in rows) for loc in ("Raid", "Dungeon")}
    groups = {}
    for loc, dtype, diff_idx, item_id, ilvl, raw, pct in rows:
        want = "bonus" if level == "max" and not has_max[loc] else level
        src = source(item_id, loc) or ((main_raid, 0) if loc == "Raid" and main_raid else None)
        if not src:
            continue
        inst_id, enc_id = src
        kinds = (["main"] if dtype == want else []) + (["bonus"] if dtype == "bonus" else [])
        lib = items_lib.get(item_id) or {}
        for k in kinds:
            if loc == "Raid":
                name = QE_RAID_DIFF[diff_idx] if 0 <= diff_idx < len(QE_RAID_DIFF) else "unknown"
                diff = ("raid-vault-" if k == "bonus" else "raid-") + name
            else:
                key = QE_KEYS[diff_idx] if 0 <= diff_idx < len(QE_KEYS) else None
                if key is None:
                    diff = "mythic-plus"
                elif key == 0:
                    diff = "dungeon-mythic"
                else:
                    diff = ("dungeon-mythic-weekly%d" if k == "bonus" else "mythic-plus-%d") % key
            item = {
                "itemId": item_id, "ilvl": ilvl, "slot": INVENTORY_SLOTS.get(_int(lib.get("inventoryType"))),
                "encounterId": enc_id, "encounter": enc_names.get(enc_id) if enc_id else None,
                "name": lib.get("name"), "dps": round(raw, 1), "pct": round(pct, 3),
            }
            groups.setdefault((k, loc, inst_id, diff), []).append({a: b for a, b in item.items() if b is not None})

    simmed_at = None
    if data.get("timeCreated"):
        try:
            simmed_at = int(parsedate_to_datetime(data["timeCreated"]).timestamp())
        except (TypeError, ValueError):
            pass
    reports = []
    for (k, loc, inst_id, diff), items in groups.items():
        kind = "raid" if loc == "Raid" else "dungeon"
        uniq = {(i["itemId"], i["encounterId"]) for i in items}
        rep = {
            "reportId": report_id, "kind": "bonus" if k == "bonus" else kind, "instanceId": inst_id,
            "difficulty": diff, "baseDps": base, "metric": "hps",
            "items": [i for i in items if i["dps"] > 0], "itemCount": len(uniq),
            # intern: Raid-Items aus einem Raid-Report bzw. Dungeon-Items aus einem Dungeon-Report
            "_match": str(data.get("contentType") or "") == loc,
        }
        if k == "bonus":
            rep["source"] = kind
        if simmed_at:
            rep["simmedAt"] = simmed_at
        if inst_names.get(inst_id):
            rep["instanceName"] = inst_names[inst_id]
        if kind == "raid":
            per_enc = {}
            for _iid, eid in uniq:
                per_enc[str(eid)] = per_enc.get(str(eid), 0) + 1
            rep["encounterItemCounts"] = per_enc
        reports.append(rep)

    character = {}
    for dst, val in (("name", data.get("playername")), ("spec", data.get("spec")), ("realm", data.get("realm"))):
        if val:
            character[dst] = val
    if data.get("spec"):
        character["class"] = data["spec"].split()[-1].lower()
    equipped = {}
    for it in data.get("equippedItems") or []:
        iid = _int(it.get("id"))
        free = [s for s in QE_SLOTS.get(it.get("slot"), []) if s not in equipped]
        if iid and free:
            equipped[free[0]] = [iid, _int(it.get("level"), 0)]
    if equipped:
        character["equipped"] = equipped
    return character, reports


def merge_qe(reports):
    """Ein QE-Report enthält immer Raid- und Dungeon-Items. Bei je einem Raid- und Dungeon-Report
    für dieselbe Instanz zählt der mit dem passenden Inhalt."""
    def key(r):
        return r["kind"], r["instanceId"], r["difficulty"]
    good = {key(r) for r in reports if r.get("_match")}
    out = [r for r in reports if r.get("_match") is not False or key(r) not in good]
    return [{k: v for k, v in r.items() if k != "_match"} for r in out]


def build_payload(sources, replace=False, qe_level="max"):
    character, reports, static = None, [], None
    for src in sources:
        qid = qe_report_id(src)
        if qid:
            static = static or load_static()
            ch, reps = parse_qe_report(qid, decode_qe(_get(QE_API.format(id=qid))), static, qe_level)
        else:
            rid, data = load_report(src)
            ch, reps = parse_report(rid, data)
        character = character or ch
        reports.extend(reps)
    payload = {"v": 1, "generatedAt": int(time.time()), "character": character or {}, "reports": merge_qe(reports)}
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
    ap.add_argument("--qe-level", choices=("max", "drop"), default="max",
                    help="QE Live: Items voll aufgewertet (max) oder wie gedroppt (drop)")
    ap.add_argument("--no-compress", action="store_true", help="JSON nur base64-kodieren (größer, zum Debuggen)")
    ap.add_argument("--json", action="store_true", help="Payload als lesbares JSON ausgeben statt Import-String")
    args = ap.parse_args()

    payload = build_payload(args.sources, args.replace, args.qe_level)
    if args.json:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        print(encode(payload, compress=not args.no_compress))
    n = sum(len(r["items"]) for r in payload["reports"])
    print(f"# {len(payload['reports'])} Instanz(en), {n} Upgrade(s)", file=sys.stderr)


if __name__ == "__main__":
    main()
