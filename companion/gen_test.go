package main

import (
	"bytes"
	"compress/zlib"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"strings"
	"testing"
)

var files = map[string]string{"RaidRep01": "raid", "MplusRep1": "mplus", "BonusRep1": "bonus"}

func load(id string) (obj, error) {
	b, err := os.ReadFile("testdata/" + files[id] + ".json")
	if err != nil {
		return nil, fmt.Errorf("HTTP 404")
	}
	var d obj
	return d, json.Unmarshal(b, &d)
}

func readJSON(t *testing.T, name string) []interface{} {
	b, err := os.ReadFile("testdata/" + name)
	if err != nil {
		t.Fatal(err)
	}
	var v []interface{}
	if err := json.Unmarshal(b, &v); err != nil {
		t.Fatal(err)
	}
	return v
}

func compare(t *testing.T, input string, ids ...string) GenResult {
	fetcher = load
	qeFetcher = func(id string) (obj, error) {
		b, err := os.ReadFile("testdata/" + map[string]string{"qeraidreport": "qe_raid", "qedungreport": "qe_dungeon"}[id] + ".json")
		if err != nil {
			return nil, err
		}
		return DecodeQE(b)
	}
	staticLoader = func() (*StaticData, error) {
		return NewStaticData(readJSON(t, "static_items.json"), readJSON(t, "static_instances.json")), nil
	}
	level := "max"
	if strings.HasPrefix(ids[0], "--level=") {
		level = strings.TrimPrefix(ids[0], "--level=")
	}
	r := Generate(input, false, level, nil)
	raw, err := decodeRaw(r.String)
	if err != nil {
		t.Fatal(err)
	}
	out, err := exec.Command("python3", append([]string{"py_ref.py"}, ids...)...).Output()
	if err != nil {
		t.Fatal(err)
	}
	var ref map[string]interface{}
	if err := json.Unmarshal(out, &ref); err != nil {
		t.Fatal(err)
	}
	delete(raw, "generatedAt")
	delete(ref, "generatedAt")
	a, _ := json.Marshal(raw) // Map-Schlüssel sortiert -> vergleichbar
	b, _ := json.Marshal(ref)
	if string(a) != string(b) {
		t.Fatalf("Mismatch\nGo: %s\nPy: %s", a, b)
	}
	return r
}

func TestMatchesPython(t *testing.T) {
	r := compare(t, "https://www.raidbots.com/simbot/report/RaidRep01\nMplusRep1 RaidRep01 kaputt https://www.raidbots.com/simbot/report/Missing999", "RaidRep01", "MplusRep1")
	js, _ := json.MarshalIndent(r, "", " ")
	fmt.Println(string(js))
}

func TestBonusMatchesPython(t *testing.T) {
	r := compare(t, "https://www.raidbots.com/simbot/report/BonusRep1", "BonusRep1")
	var lines []string
	for _, s := range r.Sources[0].Reports {
		lines = append(lines, fmt.Sprintf("%s/%s %d %s %s items=%d best=%.3f", s.Kind, s.Source, s.InstanceID, s.InstanceName, s.Difficulty, s.Items, s.BestPct))
	}
	fmt.Println(strings.Join(lines, "\n"))
	p, _ := Decode(r.String)
	for _, rp := range p.Reports {
		if rp.Kind != "bonus" || (rp.Source != "raid" && rp.Source != "dungeon") {
			t.Fatalf("kind/source falsch: %+v", rp)
		}
	}
}

const qeRaid, qeDung = "https://questionablyepic.com/live/upgradereport/qeraidreport", "https://questionablyepic.com/live/upgradereport/qedungreport"

func TestQEMatchesPython(t *testing.T) {
	compare(t, qeRaid, "--level=drop", "qeraidreport")
	r := compare(t, qeRaid, "qeraidreport")
	if r.Character.Spec != "Restoration Shaman" || r.Character.Class != "shaman" {
		t.Fatalf("Charakter: %+v", r.Character)
	}
	p, _ := Decode(r.String)
	var tier, unknown bool
	for _, rp := range p.Reports {
		if rp.Metric != "hps" || rp.BaseDPS != 350000 {
			t.Fatalf("Metrik/Basis: %+v", rp)
		}
		for _, it := range rp.Items {
			tier = tier || (it.ItemID == 1001 && it.EncounterID == 2874 && rp.InstanceID == 1320)
			unknown = unknown || (it.ItemID == 1008 && it.EncounterID == 0 && rp.InstanceID == 1320)
			if it.ItemID == 1999 {
				t.Fatal("Handwerk/Tiefen dürfen nicht enthalten sein")
			}
		}
	}
	if !tier || !unknown {
		t.Fatal("Set-Teil nicht beim Token-Boss oder Item ohne Boss fehlt")
	}
}

// Raid- und Dungeon-Report zusammen: jeder Reiter bekommt den passenden Report,
// unabhängig von der Reihenfolge.
func TestQEMerge(t *testing.T) {
	for _, order := range [][]string{{"qeraidreport", "qedungreport"}, {"qedungreport", "qeraidreport"}} {
		p, _ := Decode(compare(t, strings.Join(order, "\n"), order...).String)
		if len(p.Reports) != 8 {
			t.Fatalf("%d Reports", len(p.Reports))
		}
		for _, rp := range p.Reports {
			want := "qeraidreport"
			if rp.Kind == "dungeon" || rp.Source == "dungeon" {
				want = "qedungreport"
			}
			if rp.ReportID != want {
				t.Fatalf("%s %s aus %s", rp.Kind, rp.Source, rp.ReportID)
			}
		}
	}
}

// Der Raidbots-Report gehört zu einer anderen Spec/einem anderen Charakter und darf nicht vermischt werden.
func TestQENotMixed(t *testing.T) {
	r := compare(t, qeRaid+" RaidRep01", "qeraidreport")
	if c := r.Sources[1].ErrCode; c != "othercharacter" && c != "otherspec" {
		t.Fatalf("ErrCode %q", c)
	}
	if sameSpec(Character{Spec: "Elemental Shaman"}, Character{Spec: "Restoration Shaman"}) {
		t.Fatal("Specs verwechselt")
	}
}

func TestQEErrors(t *testing.T) {
	if _, err := DecodeQE([]byte(`{"status":"Report not found"}`)); err == nil || err.Error() != "Report not found" {
		t.Fatal(err)
	}
	if _, ok := ParseQESource("RaidRep01"); ok {
		t.Fatal("Raidbots-ID als QE Live erkannt")
	}
}

func decodeRaw(s string) (map[string]interface{}, error) {
	b, err := base64.StdEncoding.DecodeString(strings.TrimPrefix(s, importPrefix))
	if err != nil {
		return nil, err
	}
	zr, err := zlib.NewReader(bytes.NewReader(b))
	if err != nil {
		return nil, err
	}
	js, err := io.ReadAll(zr)
	if err != nil {
		return nil, err
	}
	var m map[string]interface{}
	return m, json.Unmarshal(js, &m)
}
