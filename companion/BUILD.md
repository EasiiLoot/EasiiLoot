# EasiiLoot Companion – Build

Go 1.24+. Builds from Linux or Windows without cgo:

```sh
go install github.com/tc-hib/go-winres@latest
go-winres make --arch amd64          # icon/manifest -> rsrc_windows_amd64.syso
GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-H windowsgui -s -w" -o EasiiLoot-Companion.exe .
```

Tests (compare the Go output with the Python prototype in `../tools/raidbots_to_import.py`, needs `python3`):

```sh
go test .
```

- UI: `ui/index.html` (WebView2; bindings `elGenerate`/`elCopy`/`elPaste`/`elOpen` in `main_windows.go`).
- Logic: `convert.go` (1:1 port of the Python prototype), `generate.go` (several links -> one string).
- Format changes go into the Python prototype first, then get ported to Go; `go test` compares the raw JSON.
