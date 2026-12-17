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

func compare(t *testing.T, input string, ids ...string) GenResult {
	fetcher = load
	r := Generate(input, false, nil)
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
