package main

// Raidbots-Droptimizer data.json -> EasiiLoot-Import-String (RBDT1).
// 1:1-Portierung von tools/raidbots_to_import.py (dessen Strings ingame funktionieren).

import (
	"bytes"
	"compress/zlib"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"
)

const importPrefix = "RBDT1:"
const reportURL = "https://www.raidbots.com/simbot/report/%s/data.json"

var (
	reURLID     = regexp.MustCompile(`simbot/report/([A-Za-z0-9]+)`)
	reBareID    = regexp.MustCompile(`^[A-Za-z0-9]{6,}$`)
	reEncodedID = regexp.MustCompile(`(?:^|,)id=(\d+)`)
)

// ---------- Payload (siehe README "Import-String-Format") ----------

type Item struct {
	ItemID      int     `json:"itemId"`
	Ilvl        *int    `json:"ilvl,omitempty"`
	Slot        string  `json:"slot,omitempty"`
	EncounterID int     `json:"encounterId"`
	Encounter   string  `json:"encounter,omitempty"`
	Name        string  `json:"name,omitempty"`
	BonusIDs    []int   `json:"bonusIds,omitempty"`
	DPS         float64 `json:"dps"`
	Pct         float64 `json:"pct"`
}

type Report struct {
	ReportID   string  `json:"reportId"`
	Kind       string  `json:"kind"`
	InstanceID int     `json:"instanceId"`
	Difficulty string  `json:"difficulty"`
	BaseDPS    float64 `json:"baseDps"`
	Metric     string  `json:"metric"`
	Items      []Item  `json:"items"`
	Source     string  `json:"source,omitempty"` // nur bei kind "bonus": raid | dungeon
	SimmedAt   int64   `json:"simmedAt,omitempty"`
	ItemCount  int     `json:"itemCount"`
	// Gesimmte Items pro Boss (nur encounterId != 0), für Erwartungswerte im Wochenplan
	EncounterItemCounts map[string]int `json:"encounterItemCounts,omitempty"`
	InstanceName        string         `json:"instanceName,omitempty"`

	qe, qeMatch bool // intern, siehe MergeQE
}

type Character struct {
	Name  string `json:"name,omitempty"`
	Spec  string `json:"spec,omitempty"`
	Realm string `json:"realm,omitempty"`
	Class string `json:"class,omitempty"`
	// Ausgerüstetes Gear zum Sim-Zeitpunkt: slot -> [itemId, ilevel]
	Equipped map[string][2]int `json:"equipped,omitempty"`
}

type Payload struct {
	V           int       `json:"v"`
	GeneratedAt int64     `json:"generatedAt"`
	Character   Character `json:"character"`
	Reports     []Report  `json:"reports"`
	Replace     bool      `json:"replace,omitempty"`
}

// ---------- Helfer für lose typisiertes JSON ----------

type obj = map[string]interface{}

func getObj(m obj, k string) obj {
	if m == nil {
		return obj{}
	}
	if v, ok := m[k].(map[string]interface{}); ok {
		return v
	}
	return obj{}
}

func getArr(m obj, k string) []interface{} {
	if m == nil {
		return nil
	}
	if v, ok := m[k].([]interface{}); ok {
		return v
	}
	return nil
}

func getStr(m obj, k string) string {
	if m == nil || m[k] == nil {
		return ""
	}
	switch v := m[k].(type) {
	case string:
		return v
	case float64:
		return strconv.FormatFloat(v, 'f', -1, 64)
	case bool:
		if v {
			return "True"
		}
		return "False"
	}
	return fmt.Sprint(m[k])
}

func toNum(v interface{}) (float64, bool) {
	switch x := v.(type) {
	case float64:
		return x, true
	case string:
		f, err := strconv.ParseFloat(strings.TrimSpace(x), 64)
		return f, err == nil
	case bool:
		if x {
			return 1, true
		}
		return 0, true
	}
	return 0, false
}

func toInt(v interface{}) (int, bool) {
	f, ok := toNum(v)
	if !ok || math.IsNaN(f) || math.IsInf(f, 0) {
		return 0, false
	}
	return int(f), true // wie Python int(float(v)): Richtung 0
}

func firstNonNil(m obj, keys ...string) interface{} {
	for _, k := range keys {
		if v, ok := m[k]; ok && v != nil {
			return v
		}
	}
	return nil
}

func round(x float64, n int) float64 {
	p := math.Pow(10, float64(n))
	return math.RoundToEven(x*p) / p
}

// ---------- Laden ----------

// ParseSource liefert die Report-ID aus einer URL oder nackten ID.
func ParseSource(src string) (string, bool) {
	src = strings.TrimSpace(src)
	if m := reURLID.FindStringSubmatch(src); m != nil {
		return m[1], true
	}
	if reBareID.MatchString(src) {
		return src, true
	}
	return "", false
}

var httpClient = &http.Client{Timeout: 60 * time.Second}

func FetchReport(id string) (obj, error) {
	req, _ := http.NewRequest("GET", fmt.Sprintf(reportURL, id), nil)
	req.Header.Set("User-Agent", "EasiiLoot-Companion/1.0")
	resp, err := httpClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode == 404 {
		return nil, fmt.Errorf("HTTP 404")
	}
	if resp.StatusCode != 200 {
		return nil, fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, err
	}
	var data obj
	if err := json.Unmarshal(body, &data); err != nil {
		return nil, fmt.Errorf("data.json: %v", err)
	}
	return data, nil
}

// ---------- Umwandeln ----------

type ErrNotDroptimizer struct{ SimType string }

func (e ErrNotDroptimizer) Error() string { return "simType=" + e.SimType }

func ParseReport(reportID string, data obj) (Character, []Report, error) {
	simbot := getObj(data, "simbot")
	if st := getStr(simbot, "simType"); st != "" && st != "droptimizer" {
		return Character{}, nil, ErrNotDroptimizer{st}
	}
	meta := getObj(simbot, "meta")
	sim, ok := data["sim"].(map[string]interface{})
	if !ok {
		return Character{}, nil, fmt.Errorf("data.json enthält kein \"sim\"")
	}
	players := getArr(sim, "players")
	if len(players) == 0 {
		return Character{}, nil, fmt.Errorf("data.json enthält keine Spieler")
	}
	player, _ := players[0].(map[string]interface{})
	profilesets := getObj(sim, "profilesets")
	metric := strings.ToLower(getStr(profilesets, "metric"))
	if metric == "" {
		metric = "dps"
	}
	collected := getObj(player, "collected_data")
	mdata := getObj(collected, metric)
	if len(mdata) == 0 {
		mdata = getObj(collected, "dps")
	}
	base, ok := toNum(mdata["mean"])
	if !ok {
		base = 0
	}

	form := getObj(meta, "rawFormData")
	dropForm := getObj(form, "droptimizer")
	reportDifficulty := getStr(dropForm, "difficulty")
	// Bonusroll-Droptimizer: Instanz -101 bzw. Schwierigkeit "bonus-roll-..."
	bonusInst, bonusOK := toInt(dropForm["instance"])
	isBonus := (bonusOK && bonusInst == -101) || strings.HasPrefix(reportDifficulty, "bonus-roll")

	// Bonus-IDs: Schlüssel = itemId + rohe instanceId/encounterId der Zeile + difficulty
	type bkey struct {
		item, inst, enc int
		instOK, encOK   bool
		diff            string
	}
	type bcand struct {
		lvl   int
		lvlOK bool
		ids   string
	}
	itemLib := map[int]obj{}
	bonusLib := map[bkey][]bcand{}
	for _, raw := range getArr(meta, "itemLibrary") {
		it, _ := raw.(map[string]interface{})
		if id, ok := toInt(it["id"]); ok {
			if _, seen := itemLib[id]; !seen {
				itemLib[id] = it
			}
			if b := getStr(it, "bonus_id"); b != "" {
				k := bkey{item: id, diff: getStr(it, "difficulty")}
				k.inst, k.instOK = toInt(it["instanceId"])
				k.enc, k.encOK = toInt(it["encounterId"])
				if !k.instOK {
					k.inst = 0
				}
				if !k.encOK {
					k.enc = 0
				}
				c := bcand{ids: b}
				c.lvl, c.lvlOK = toInt(it["itemLevel"])
				bonusLib[k] = append(bonusLib[k], c)
			}
		}
	}
	bonusIDs := func(k bkey, ilvl int, ilvlOK bool) []int {
		cands := bonusLib[k]
		if len(cands) == 0 {
			return nil
		}
		best := cands[0].ids
		for _, c := range cands {
			if c.lvlOK == ilvlOK && (!ilvlOK || c.lvl == ilvl) {
				best = c.ids
				break
			}
		}
		var ids []int
		for _, x := range strings.Split(best, "/") {
			if x != "" && strings.Trim(x, "0123456789") == "" {
				if n, err := strconv.Atoi(x); err == nil {
					ids = append(ids, n)
				}
			}
		}
		return ids
	}
	instNames, encNames, instTypes := map[int]string{}, map[int]string{}, map[int]string{}
	dungeonEncs := map[int]bool{}
	for _, raw := range getArr(meta, "instanceLibrary") {
		inst, _ := raw.(map[string]interface{})
		iid, ok := toInt(firstNonNil(inst, "id", "instanceId"))
		if !ok {
			continue
		}
		instNames[iid] = getStr(inst, "name")
		t := getStr(inst, "type")
		if t == "" {
			t = getStr(inst, "instanceType")
		}
		if t = strings.ToLower(t); t != "" {
			instTypes[iid] = t
		}
		for _, re := range getArr(inst, "encounters") {
			enc, _ := re.(map[string]interface{})
			if eid, ok := toInt(firstNonNil(enc, "id", "encounterId")); ok {
				encNames[eid] = getStr(enc, "name")
				if strings.ToLower(getStr(enc, "encounterType")) == "dungeon" {
					dungeonEncs[eid] = true
				}
			}
		}
	}

	resolveSource := func(itemID int) (int, int, bool) {
		for _, rs := range getArr(itemLib[itemID], "sources") {
			s, _ := rs.(map[string]interface{})
			if iid, ok := toInt(s["instanceId"]); ok && iid > 0 {
				eid, ok := toInt(s["encounterId"])
				if !ok {
					eid = 0
				}
				return iid, eid, true
			}
		}
		return 0, 0, false
	}

	type gkey struct {
		inst int
		diff string
	}
	var order []gkey
	groups := map[gkey][]Item{}

	for _, rr := range getArr(profilesets, "results") {
		row, _ := rr.(map[string]interface{})
		parts := strings.Split(getStr(row, "name"), "/")
		if len(parts) < 5 {
			continue
		}
		instID, instOK := toInt(parts[0])
		encID, encOK := toInt(parts[1])
		rawKey := bkey{inst: instID, enc: encID, instOK: instOK, encOK: encOK}
		if !instOK {
			rawKey.inst = 0
		}
		if !encOK {
			rawKey.enc = 0
		}
		diff := parts[2]
		if diff == "" {
			diff = reportDifficulty
		}
		itemID, itemOK := toInt(parts[3])
		ilvl, ilvlOK := toInt(parts[4])
		slot := ""
		if len(parts) > 6 {
			slot = parts[6]
		}
		catalyst, catOK := 0, false
		if len(parts) > 7 && parts[len(parts)-1] != "" {
			catalyst, catOK = toInt(parts[len(parts)-1])
		}
		mean, meanOK := toNum(row["mean"])
		if !itemOK || !meanOK {
			continue
		}

		if isBonus && (!instOK || instID <= 0) && encOK && (dungeonEncs[encID] || strings.Contains(instTypes[encID], "dungeon")) {
			// Bonusroll: Dungeon-Zeilen kommen als "-1/<dungeonInstanceId>/..."
			instID, encID = encID, 0
		} else if !instOK || instID <= 0 {
			src := itemID
			if catOK && catalyst != 0 {
				src = catalyst
			}
			var found bool
			instID, encID, found = resolveSource(src)
			if !found {
				continue
			}
			encOK = true
		} else if encOK && encID < 0 {
			continue // Trash-Drops auslassen
		}
		if !encOK {
			encID = 0
		}

		rawKey.item, rawKey.diff = itemID, diff
		gain := mean - base
		it := Item{
			ItemID:      itemID,
			Slot:        slot,
			EncounterID: encID,
			Encounter:   encNames[encID],
			Name:        getStr(itemLib[itemID], "name"),
			BonusIDs:    bonusIDs(rawKey, ilvl, ilvlOK),
			DPS:         round(gain, 1),
		}
		if ilvlOK {
			v := ilvl
			it.Ilvl = &v
		}
		if base != 0 {
			it.Pct = round(gain/base*100, 3)
		}
		k := gkey{instID, diff}
		if _, seen := groups[k]; !seen {
			order = append(order, k)
		}
		groups[k] = append(groups[k], it)
	}

	var simmedAt int64
	if d, ok := toNum(simbot["date"]); ok && d != 0 {
		simmedAt = int64(d / 1000)
	}

	var reports []Report
	for _, k := range order {
		t := instTypes[k.inst]
		isDungeon := strings.Contains(t, "dungeon") || strings.Contains(t, "party") ||
			strings.Contains(k.diff, "mythic-plus") || strings.Contains(reportDifficulty, "mythic-plus") ||
			strings.HasPrefix(k.diff, "dungeon")
		// Anzahl gesimmter Items (auch ohne Upgrade), eindeutig nach (itemId, encounterId)
		type ie struct{ item, enc int }
		uniq := map[ie]bool{}
		perEnc := map[string]int{}
		for _, it := range groups[k] {
			key := ie{it.ItemID, it.EncounterID}
			if !uniq[key] {
				uniq[key] = true
				if it.EncounterID != 0 {
					perEnc[strconv.Itoa(it.EncounterID)]++
				}
			}
		}
		if len(perEnc) == 0 {
			perEnc = nil
		}
		items := []Item{}
		for _, it := range groups[k] {
			if it.DPS > 0 {
				items = append(items, it)
			}
		}
		kind := "raid"
		if isDungeon {
			kind = "dungeon"
		}
		source := ""
		if isBonus {
			source, kind = kind, "bonus"
		}
		reports = append(reports, Report{
			ReportID:            reportID,
			Kind:                kind,
			Source:              source,
			SimmedAt:            simmedAt,
			ItemCount:           len(uniq),
			EncounterItemCounts: perEnc,
			InstanceID:          k.inst,
			Difficulty:          k.diff,
			BaseDPS:             round(base, 1),
			Metric:              metric,
			Items:               items,
			InstanceName:        instNames[k.inst],
		})
	}

	ch := Character{Name: getStr(player, "name"), Spec: getStr(player, "specialization"), Class: getStr(simbot, "charClass")}
	for slot, raw := range getObj(player, "gear") {
		g, ok := raw.(map[string]interface{})
		if !ok {
			continue
		}
		if m := reEncodedID.FindStringSubmatch(getStr(g, "encoded_item")); m != nil {
			id, _ := strconv.Atoi(m[1])
			lvl, ok := toInt(g["ilevel"])
			if !ok {
				lvl = 0
			}
			if ch.Equipped == nil {
				ch.Equipped = map[string][2]int{}
			}
			ch.Equipped[slot] = [2]int{id, lvl}
		}
	}
	for _, src := range []obj{getObj(form, "character"), getObj(simbot, "character")} {
		if r := getStr(src, "realm"); r != "" {
			ch.Realm = r
			break
		}
	}
	return ch, reports, nil
}

func Encode(p Payload) (string, error) {
	var raw bytes.Buffer
	enc := json.NewEncoder(&raw)
	enc.SetEscapeHTML(false)
	if err := enc.Encode(p); err != nil {
		return "", err
	}
	js := bytes.TrimRight(raw.Bytes(), "\n")
	var z bytes.Buffer
	w, _ := zlib.NewWriterLevel(&z, zlib.BestCompression)
	w.Write(js)
	w.Close()
	return importPrefix + base64.StdEncoding.EncodeToString(z.Bytes()), nil
}

// Decode dient nur Tests/Selbstprüfung.
func Decode(s string) (Payload, error) {
	var p Payload
	s = strings.TrimSpace(strings.TrimPrefix(strings.TrimSpace(s), importPrefix))
	b, err := base64.StdEncoding.DecodeString(s)
	if err != nil {
		return p, err
	}
	r, err := zlib.NewReader(bytes.NewReader(b))
	if err != nil {
		return p, err
	}
	js, err := io.ReadAll(r)
	if err != nil {
		return p, err
	}
	err = json.Unmarshal(js, &p)
	return p, err
}
