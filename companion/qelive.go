package main

// QE Live (questionablyepic.com) "Upgrade Finder" -> dieselben Reports wie bei Raidbots.
// 1:1-Portierung der QE-Funktionen aus tools/raidbots_to_import.py.
//
// QE Live liefert nur Item-IDs. Boss bzw. Dungeon kommen aus den Raidbots Static Data
// (offiziell dokumentiert, sollen lokal zwischengespeichert werden).

import (
	"encoding/json"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/mail"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

const (
	qeAPI        = "https://questionablyepic.com/api/getUpgradeReport.php?reportID=%s"
	staticURL    = "https://www.raidbots.com/static/data/live/%s"
	staticMaxAge = 24 * time.Hour
)

var (
	reQEURL  = regexp.MustCompile(`questionablyepic\.com/\S*?upgradereport/([A-Za-z0-9]+)`)
	reQEBare = regexp.MustCompile(`^[a-z]{12}$`) // Raidbots-IDs sind länger und gemischt

	qeRaidDiff = []string{"lfr", "normal", "heroic", "mythic"} // Index = dropDifficulty
	qeKeys     = []int{0, 2, 4, 5, 6, 7, 8, 10}                // Index -> kleinste Schlüsselstufe (0 = M0)
	qeSlots    = map[string][]string{
		"Head": {"head"}, "Neck": {"neck"}, "Shoulder": {"shoulder"}, "Back": {"back"}, "Chest": {"chest"},
		"Wrist": {"wrist"}, "Hands": {"hands"}, "Waist": {"waist"}, "Legs": {"legs"}, "Feet": {"feet"},
		"Finger": {"finger1", "finger2"}, "Trinket": {"trinket1", "trinket2"},
		"1H Weapon": {"main_hand"}, "2H Weapon": {"main_hand"},
		"Offhand": {"off_hand"}, "Holdable": {"off_hand"}, "Shield": {"off_hand"},
	}
	inventorySlots = map[int]string{
		1: "head", 2: "neck", 3: "shoulder", 5: "chest", 6: "waist", 7: "legs", 8: "feet", 9: "wrist",
		10: "hands", 11: "finger1", 12: "trinket1", 13: "main_hand", 14: "off_hand", 15: "main_hand",
		16: "back", 17: "main_hand", 20: "chest", 21: "main_hand", 22: "off_hand", 23: "off_hand", 26: "main_hand",
	}
)

// ParseQESource liefert die Report-ID aus einem QE-Live-Link oder einer nackten ID.
func ParseQESource(src string) (string, bool) {
	src = strings.TrimSpace(src)
	if m := reQEURL.FindStringSubmatch(src); m != nil {
		return m[1], true
	}
	return src, reQEBare.MatchString(src)
}

// StaticData ordnet Items ihrem Boss bzw. Dungeon zu.
type StaticData struct {
	items     map[int]obj
	tokens    map[int]obj // Set-Teil -> Token, das es enthält
	instNames map[int]string
	instTypes map[int]string
	encNames  map[int]string
}

func NewStaticData(items, instances []interface{}) *StaticData {
	s := &StaticData{map[int]obj{}, map[int]obj{}, map[int]string{}, map[int]string{}, map[int]string{}}
	for _, raw := range items {
		it, _ := raw.(map[string]interface{})
		if id, ok := toInt(it["id"]); ok {
			if _, seen := s.items[id]; !seen {
				s.items[id] = it
			}
		}
		// Set-Teile droppen als Token: "contains" nennt die Teile, das Token hat den Boss.
		// Bei mehreren zählt das Token mit den wenigsten Teilen (nicht das Kuriosum für alle Slots).
		parts := getArr(it, "contains")
		for _, p := range parts {
			if pid, ok := toInt(p); ok {
				if t, seen := s.tokens[pid]; !seen || len(parts) < len(getArr(t, "contains")) {
					s.tokens[pid] = it
				}
			}
		}
	}
	for _, raw := range instances {
		inst, _ := raw.(map[string]interface{})
		id, ok := toInt(inst["id"])
		if !ok {
			continue
		}
		s.instNames[id] = getStr(inst, "name")
		s.instTypes[id] = strings.ToLower(getStr(inst, "type"))
		for _, re := range getArr(inst, "encounters") {
			enc, _ := re.(map[string]interface{})
			if eid, ok := toInt(enc["id"]); ok {
				if _, seen := s.encNames[eid]; !seen {
					s.encNames[eid] = getStr(enc, "name")
				}
			}
		}
	}
	return s
}

// source: Instanz und Boss eines Items (loc = "Raid" | "Dungeon")
func (s *StaticData) source(itemID int, loc string) (inst, enc int, ok bool) {
	sources := append([]interface{}{}, getArr(s.items[itemID], "sources")...)
	for _, rs := range append(sources, getArr(s.tokens[itemID], "sources")...) {
		src, _ := rs.(map[string]interface{})
		iid, _ := toInt(src["instanceId"])
		eid, _ := toInt(src["encounterId"])
		switch loc {
		case "Raid":
			if iid > 0 && eid > 0 && s.instTypes[iid] == "raid" {
				return iid, eid, true
			}
		case "Dungeon":
			if iid == -1 && eid > 0 {
				return eid, 0, true
			}
			if iid > 0 && s.instTypes[iid] == "dungeon" {
				return iid, 0, true
			}
		}
	}
	return 0, 0, false
}

func httpGet(url string) ([]byte, error) {
	req, err := http.NewRequest("GET", url, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "EasiiLoot-Companion/1.0")
	resp, err := httpClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return nil, fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	return io.ReadAll(resp.Body)
}

// LoadStatic holt die Raidbots Static Data, höchstens einmal in 24 Stunden.
func LoadStatic() (*StaticData, error) {
	dir := filepath.Join(os.TempDir(), "EasiiLoot-Companion")
	if d, err := os.UserCacheDir(); err == nil {
		dir = filepath.Join(d, "EasiiLoot-Companion")
	}
	load := func(name string) ([]interface{}, error) {
		path := filepath.Join(dir, name)
		var out []interface{}
		cached := func() bool {
			b, err := os.ReadFile(path)
			return err == nil && json.Unmarshal(b, &out) == nil
		}
		if st, err := os.Stat(path); err == nil && time.Since(st.ModTime()) < staticMaxAge && cached() {
			return out, nil
		}
		b, err := httpGet(fmt.Sprintf(staticURL, name))
		if err == nil {
			err = json.Unmarshal(b, &out)
		}
		if err != nil {
			if cached() { // lieber alte Zuordnung als gar keine
				return out, nil
			}
			return nil, fmt.Errorf("%s: %v", name, err)
		}
		if os.MkdirAll(dir, 0o755) == nil {
			os.WriteFile(path, b, 0o644)
		}
		return out, nil
	}
	items, err := load("encounter-items.json")
	if err != nil {
		return nil, err
	}
	instances, err := load("instances.json")
	if err != nil {
		return nil, err
	}
	return NewStaticData(items, instances), nil
}

func FetchQEReport(id string) (obj, error) {
	body, err := httpGet(fmt.Sprintf(qeAPI, id))
	if err != nil {
		return nil, err
	}
	return DecodeQE(body)
}

// DecodeQE: QE Live liefert einen JSON-String, in dem noch einmal JSON steckt.
func DecodeQE(body []byte) (obj, error) {
	var v interface{}
	if err := json.Unmarshal(body, &v); err != nil {
		return nil, err
	}
	if s, ok := v.(string); ok {
		if err := json.Unmarshal([]byte(s), &v); err != nil {
			return nil, err
		}
	}
	data, _ := v.(map[string]interface{})
	if _, ok := data["results"].([]interface{}); !ok {
		if st := getStr(data, "status"); st != "" {
			return nil, fmt.Errorf("%s", st)
		}
		return nil, fmt.Errorf("QE Live: unknown format")
	}
	return data, nil
}

// ParseQEReport: level "max" = Items voll aufgewertet, "drop" = Itemstufe beim Droppen.
func ParseQEReport(reportID string, data obj, static *StaticData, level string) (Character, []Report, error) {
	if gt := getStr(data, "gameType"); gt != "" && gt != "Retail" {
		return Character{}, nil, fmt.Errorf("gameType=%s", gt)
	}
	type row struct {
		loc, dtype       string
		diff, item, ilvl int
		ilvlOK           bool
		raw, pct         float64
	}
	var rows []row
	hasMax := map[string]bool{}
	for _, rr := range getArr(data, "results") {
		m, _ := rr.(map[string]interface{})
		r := row{loc: getStr(m, "dropLoc"), dtype: getStr(m, "dropType")}
		var ok1, ok2, ok3, ok4 bool
		r.item, ok1 = toInt(m["item"])
		r.raw, ok2 = toNum(m["rawDiff"])
		r.pct, ok3 = toNum(m["percDiff"])
		if !ok1 || !ok2 || !ok3 || (r.loc != "Raid" && r.loc != "Dungeon") {
			continue // Handwerk und Tiefen haben im Addon keinen Reiter
		}
		if r.diff, ok4 = toInt(m["dropDifficulty"]); !ok4 {
			r.diff = -1
		}
		r.ilvl, r.ilvlOK = toInt(m["level"])
		if r.dtype == "max" {
			hasMax[r.loc] = true
		}
		rows = append(rows, r)
	}

	// Raid-Items ohne bekannten Boss kommen zum Raid mit den meisten Items (Boss 0)
	count, mainRaid := map[int]int{}, 0
	for _, r := range rows {
		if r.loc != "Raid" {
			continue
		}
		if inst, _, ok := static.source(r.item, r.loc); ok {
			count[inst]++
			if mainRaid == 0 || count[inst] > count[mainRaid] {
				mainRaid = inst
			}
		}
	}

	// HPS der angelegten Ausrüstung aus der Zeile mit dem größten Unterschied (geringster Rundungsfehler)
	base, biggest := 0.0, 0.0
	for _, r := range rows {
		if r.pct != 0 && r.raw/r.pct > 0 && math.Abs(r.raw) > biggest {
			biggest, base = math.Abs(r.raw), math.RoundToEven(r.raw/r.pct*100)
		}
	}

	type gkey struct {
		bonus bool
		loc   string
		inst  int
		diff  string
	}
	var order []gkey
	groups := map[gkey][]Item{}
	for _, r := range rows {
		want := level
		if level == "max" && !hasMax[r.loc] {
			want = "bonus" // Dungeon-Loot schon auf dem Vault-Track: "bonus" ist dort dasselbe
		}
		inst, enc, ok := static.source(r.item, r.loc)
		if !ok {
			if r.loc != "Raid" || mainRaid == 0 {
				continue
			}
			inst, enc = mainRaid, 0
		}
		lib := static.items[r.item]
		invType, _ := toInt(lib["inventoryType"])
		for _, bonus := range []bool{false, true} {
			if (bonus && r.dtype != "bonus") || (!bonus && r.dtype != want) {
				continue
			}
			it := Item{ItemID: r.item, Slot: inventorySlots[invType], EncounterID: enc, Name: getStr(lib, "name"),
				DPS: round(r.raw, 1), Pct: round(r.pct, 3)}
			if enc != 0 {
				it.Encounter = static.encNames[enc]
			}
			if r.ilvlOK {
				v := r.ilvl
				it.Ilvl = &v
			}
			k := gkey{bonus, r.loc, inst, qeDifficulty(r.loc, r.diff, bonus)}
			if _, seen := groups[k]; !seen {
				order = append(order, k)
			}
			groups[k] = append(groups[k], it)
		}
	}

	var simmedAt int64
	if t, err := mail.ParseDate(getStr(data, "timeCreated")); err == nil {
		simmedAt = t.Unix()
	}
	match := getStr(data, "contentType")
	var reports []Report
	for _, k := range order {
		kind := "dungeon"
		var perEnc map[string]int
		if k.loc == "Raid" {
			kind, perEnc = "raid", map[string]int{}
		}
		uniq := map[[2]int]bool{}
		items := []Item{}
		for _, it := range groups[k] {
			id := [2]int{it.ItemID, it.EncounterID}
			if !uniq[id] {
				uniq[id] = true
				if perEnc != nil {
					perEnc[strconv.Itoa(it.EncounterID)]++
				}
			}
			if it.DPS > 0 {
				items = append(items, it)
			}
		}
		rep := Report{ReportID: reportID, Kind: kind, InstanceID: k.inst, Difficulty: k.diff, BaseDPS: base, Metric: "hps",
			Items: items, SimmedAt: simmedAt, ItemCount: len(uniq), EncounterItemCounts: perEnc,
			InstanceName: static.instNames[k.inst], qe: true, qeMatch: match == k.loc}
		if k.bonus {
			rep.Kind, rep.Source = "bonus", kind
		}
		reports = append(reports, rep)
	}

	spec := getStr(data, "spec")
	ch := Character{Name: getStr(data, "playername"), Spec: spec, Realm: getStr(data, "realm")}
	if f := strings.Fields(spec); len(f) > 0 {
		ch.Class = strings.ToLower(f[len(f)-1])
	}
	for _, raw := range getArr(data, "equippedItems") {
		it, _ := raw.(map[string]interface{})
		id, _ := toInt(it["id"])
		lvl, _ := toInt(it["level"])
		if id == 0 {
			continue
		}
		for _, slot := range qeSlots[getStr(it, "slot")] {
			if _, used := ch.Equipped[slot]; !used {
				if ch.Equipped == nil {
					ch.Equipped = map[string][2]int{}
				}
				ch.Equipped[slot] = [2]int{id, lvl}
				break
			}
		}
	}
	return ch, reports, nil
}

func qeDifficulty(loc string, idx int, bonus bool) string {
	if loc == "Raid" {
		name := "unknown"
		if idx >= 0 && idx < len(qeRaidDiff) {
			name = qeRaidDiff[idx]
		}
		if bonus {
			return "raid-vault-" + name
		}
		return "raid-" + name
	}
	switch {
	case idx < 0 || idx >= len(qeKeys):
		return "mythic-plus"
	case qeKeys[idx] == 0:
		return "dungeon-mythic"
	case bonus:
		return fmt.Sprintf("dungeon-mythic-weekly%d", qeKeys[idx])
	}
	return fmt.Sprintf("mythic-plus-%d", qeKeys[idx])
}

// MergeQE: Ein QE-Report enthält immer Raid- und Dungeon-Items. Bei je einem Raid- und
// Dungeon-Report für dieselbe Instanz zählt der mit dem passenden Inhalt.
func MergeQE(reports []Report) []Report {
	type key struct {
		kind string
		inst int
		diff string
	}
	good := map[key]bool{}
	for _, r := range reports {
		if r.qe && r.qeMatch {
			good[key{r.Kind, r.InstanceID, r.Difficulty}] = true
		}
	}
	var out []Report
	for _, r := range reports {
		if !r.qe || r.qeMatch || !good[key{r.Kind, r.InstanceID, r.Difficulty}] {
			out = append(out, r)
		}
	}
	return out
}
