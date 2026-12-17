package main

import (
	"errors"
	"strings"
	"sync"
	"time"
)

type ReportSummary struct {
	Kind         string  `json:"kind"`
	Source       string  `json:"source,omitempty"`
	InstanceID   int     `json:"instanceId"`
	InstanceName string  `json:"instanceName"`
	Difficulty   string  `json:"difficulty"`
	Items        int     `json:"items"`
	Bosses       int     `json:"bosses"`
	BestPct      float64 `json:"bestPct"`
}

type SourceResult struct {
	Input     string          `json:"input"`
	ReportID  string          `json:"reportId"`
	OK        bool            `json:"ok"`
	ErrCode   string          `json:"errCode,omitempty"` // invalid | duplicate | fetch | notdrop | parse | othercharacter
	ErrDetail string          `json:"errDetail,omitempty"`
	Character Character       `json:"character"`
	Reports   []ReportSummary `json:"reports"`
}

type GenResult struct {
	String    string         `json:"string"`
	Character Character      `json:"character"`
	Sources   []SourceResult `json:"sources"`
	Reports   int            `json:"reports"`
	Items     int            `json:"items"`
}

// Fetcher ist austauschbar (Tests).
var fetcher = FetchReport

func SplitInputs(text string) []string {
	f := func(r rune) bool { return r == '\n' || r == '\r' || r == ' ' || r == '\t' || r == ',' || r == ';' }
	var out []string
	for _, s := range strings.FieldsFunc(text, f) {
		if s = strings.TrimSpace(s); s != "" {
			out = append(out, s)
		}
	}
	return out
}

func Generate(text string, replace bool, progress func(done, total int)) GenResult {
	inputs := SplitInputs(text)
	res := GenResult{Sources: make([]SourceResult, len(inputs))}
	seen := map[string]bool{}
	var jobs []int
	for i, in := range inputs {
		sr := SourceResult{Input: in, Reports: []ReportSummary{}}
		id, ok := ParseSource(in)
		switch {
		case !ok:
			sr.ErrCode = "invalid"
		case seen[id]:
			sr.ReportID, sr.ErrCode = id, "duplicate"
		default:
			seen[id] = true
			sr.ReportID = id
			jobs = append(jobs, i)
		}
		res.Sources[i] = sr
	}

	parsed := make([][]Report, len(inputs))
	var wg sync.WaitGroup
	var mu sync.Mutex
	done := 0
	sem := make(chan struct{}, 4)
	if progress != nil {
		progress(0, len(jobs))
	}
	for _, i := range jobs {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			sem <- struct{}{}
			defer func() { <-sem }()
			sr := &res.Sources[i]
			data, err := fetcher(sr.ReportID)
			if err != nil {
				sr.ErrCode, sr.ErrDetail = "fetch", err.Error()
			} else if ch, reps, err := ParseReport(sr.ReportID, data); err != nil {
				var nd ErrNotDroptimizer
				if errors.As(err, &nd) {
					sr.ErrCode, sr.ErrDetail = "notdrop", nd.SimType
				} else {
					sr.ErrCode, sr.ErrDetail = "parse", err.Error()
				}
			} else {
				sr.OK, sr.Character, parsed[i] = true, ch, reps
			}
			mu.Lock()
			done++
			d := done
			mu.Unlock()
			if progress != nil {
				progress(d, len(jobs))
			}
		}(i)
	}
	wg.Wait()

	// Ein String = ein Charakter: der erste erfolgreiche Report bestimmt ihn.
	var all []Report
	charSet := false
	for i := range res.Sources {
		sr := &res.Sources[i]
		if !sr.OK {
			continue
		}
		if !charSet {
			res.Character, charSet = sr.Character, true
		} else if !sameChar(res.Character, sr.Character) {
			sr.OK, sr.ErrCode, sr.ErrDetail = false, "othercharacter", sr.Character.Name
			continue
		}
		if res.Character.Realm == "" && sr.Character.Realm != "" {
			res.Character.Realm = sr.Character.Realm
		}
		for _, r := range parsed[i] {
			sr.Reports = append(sr.Reports, summarize(r))
			res.Items += len(r.Items)
		}
		all = append(all, parsed[i]...)
	}
	res.Reports = len(all)
	if len(all) > 0 {
		s, err := Encode(Payload{V: 1, GeneratedAt: time.Now().Unix(), Character: res.Character, Reports: all, Replace: replace})
		if err == nil {
			res.String = s
		}
	}
	return res
}

func sameChar(a, b Character) bool {
	if !strings.EqualFold(a.Name, b.Name) {
		return false
	}
	return a.Realm == "" || b.Realm == "" || strings.EqualFold(a.Realm, b.Realm)
}

func summarize(r Report) ReportSummary {
	s := ReportSummary{Kind: r.Kind, Source: r.Source, InstanceID: r.InstanceID, InstanceName: r.InstanceName, Difficulty: r.Difficulty, Items: len(r.Items)}
	bosses := map[int]bool{}
	for _, it := range r.Items {
		bosses[it.EncounterID] = true
		if it.Pct > s.BestPct {
			s.BestPct = it.Pct
		}
	}
	s.Bosses = len(bosses)
	return s
}
