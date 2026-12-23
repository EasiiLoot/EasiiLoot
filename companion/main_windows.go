//go:build windows

package main

import (
	_ "embed"
	"encoding/base64"
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"sync"
	"time"
	"unsafe"

	webview2 "github.com/jchv/go-webview2"
	"golang.org/x/sys/windows"
)

const version = "1.3.0-beta"

var (
	watchOnce  sync.Once
	reURLIDAll = regexp.MustCompile(`raidbots\.com/simbot/report/([A-Za-z0-9]+)`)
)

//go:embed ui/index.html
var pageHTML string

//go:embed ui/logo.png
var logoPNG []byte

func main() {
	runtime.LockOSThread()
	dataDir := filepath.Join(os.TempDir(), "EasiiLoot-Companion")
	if d, err := os.UserConfigDir(); err == nil {
		dataDir = filepath.Join(d, "EasiiLoot-Companion")
	}
	w := webview2.NewWithOptions(webview2.WebViewOptions{
		Debug:     false,
		AutoFocus: true,
		DataPath:  dataDir,
		WindowOptions: webview2.WindowOptions{
			Title: "EasiiLoot Companion", Width: 980, Height: 760, IconId: 1, Center: true,
		},
	})
	if w == nil {
		msg := "Microsoft Edge WebView2 Runtime fehlt / is missing.\n\nhttps://developer.microsoft.com/microsoft-edge/webview2/"
		windows.MessageBox(0, windows.StringToUTF16Ptr(msg), windows.StringToUTF16Ptr("EasiiLoot Companion"), windows.MB_ICONERROR)
		return
	}
	defer w.Destroy()
	w.SetSize(760, 560, webview2.HintMin)

	w.Bind("elGenerate", func(text string, replace bool, qeLevel string) {
		go func() {
			res := Generate(text, replace, qeLevel, func(d, t int) {
				w.Dispatch(func() { w.Eval("window.elProgress(" + itoa(d) + "," + itoa(t) + ")") })
			})
			b, _ := json.Marshal(res)
			w.Dispatch(func() { w.Eval("window.elResult(" + string(b) + ")") })
		}()
	})
	settingsFile := filepath.Join(dataDir, "settings.json")
	w.Bind("elLoad", func() map[string]string {
		m := map[string]string{}
		if b, err := os.ReadFile(settingsFile); err == nil {
			json.Unmarshal(b, &m)
		}
		return m
	})
	w.Bind("elSave", func(k, v string) {
		m := map[string]string{}
		if b, err := os.ReadFile(settingsFile); err == nil {
			json.Unmarshal(b, &m)
		}
		m[k] = v
		b, _ := json.MarshalIndent(m, "", "  ")
		os.MkdirAll(dataDir, 0o755)
		os.WriteFile(settingsFile, b, 0o644)
	})
	// Zwischenablage überwachen: neue Raidbots- und QE-Live-Links an die Oberfläche melden
	w.Bind("elWatchStart", func() {
		watchOnce.Do(func() {
			go func() {
				var last uintptr = ^uintptr(0)
				for {
					seq, _, _ := pGetClipSeq.Call()
					if seq != last {
						last = seq
						if txt, err := getClipboard(); err == nil {
							var ids []string
							for _, m := range reURLIDAll.FindAllStringSubmatch(txt, 20) {
								ids = append(ids, "https://www.raidbots.com/simbot/report/"+m[1])
							}
							for _, m := range reQEURL.FindAllStringSubmatch(txt, 20) {
								ids = append(ids, "https://questionablyepic.com/live/upgradereport/"+m[1])
							}
							if len(ids) > 0 {
								b, _ := json.Marshal(ids)
								w.Dispatch(func() { w.Eval("window.elClipLinks && window.elClipLinks(" + string(b) + ")") })
							}
						}
					}
					time.Sleep(700 * time.Millisecond)
				}
			}()
		})
	})
	w.Bind("elCopy", func(s string) error { return setClipboard(s) })
	w.Bind("elPaste", func() (string, error) { return getClipboard() })
	w.Bind("elOpen", func(url string) {
		if strings.HasPrefix(url, "https://") {
			windows.ShellExecute(0, windows.StringToUTF16Ptr("open"), windows.StringToUTF16Ptr(url), nil, nil, windows.SW_SHOWNORMAL)
		}
	})

	html := strings.ReplaceAll(pageHTML, "{{LOGO}}", "data:image/png;base64,"+base64.StdEncoding.EncodeToString(logoPNG))
	html = strings.ReplaceAll(html, "{{VERSION}}", version)
	w.SetHtml(html)
	w.Run()
}

func itoa(i int) string { b, _ := json.Marshal(i); return string(b) }

// ---------- Zwischenablage (Win32) ----------

var (
	user32          = windows.NewLazySystemDLL("user32.dll")
	kernel32        = windows.NewLazySystemDLL("kernel32.dll")
	pOpenClipboard  = user32.NewProc("OpenClipboard")
	pCloseClipboard = user32.NewProc("CloseClipboard")
	pEmptyClipboard = user32.NewProc("EmptyClipboard")
	pSetClipboard   = user32.NewProc("SetClipboardData")
	pGetClipboard   = user32.NewProc("GetClipboardData")
	pGetClipSeq     = user32.NewProc("GetClipboardSequenceNumber")
	pGlobalAlloc    = kernel32.NewProc("GlobalAlloc")
	pGlobalLock     = kernel32.NewProc("GlobalLock")
	pGlobalUnlock   = kernel32.NewProc("GlobalUnlock")
	pGlobalFree     = kernel32.NewProc("GlobalFree")
)

const cfUnicodeText = 13

func openClip() error {
	for i := 0; i < 10; i++ {
		if r, _, _ := pOpenClipboard.Call(0); r != 0 {
			return nil
		}
		windows.SleepEx(30, false)
	}
	return windows.ERROR_ACCESS_DENIED
}

func setClipboard(s string) error {
	u, err := windows.UTF16FromString(s)
	if err != nil {
		return err
	}
	if err := openClip(); err != nil {
		return err
	}
	defer pCloseClipboard.Call()
	pEmptyClipboard.Call()
	size := uintptr(len(u) * 2)
	h, _, e := pGlobalAlloc.Call(0x0002, size) // GMEM_MOVEABLE
	if h == 0 {
		return e
	}
	p, _, e := pGlobalLock.Call(h)
	if p == 0 {
		pGlobalFree.Call(h)
		return e
	}
	copy(unsafe.Slice((*uint16)(unsafe.Pointer(p)), len(u)), u)
	pGlobalUnlock.Call(h)
	if r, _, e := pSetClipboard.Call(cfUnicodeText, h); r == 0 {
		pGlobalFree.Call(h)
		return e
	}
	return nil
}

func getClipboard() (string, error) {
	if err := openClip(); err != nil {
		return "", err
	}
	defer pCloseClipboard.Call()
	h, _, _ := pGetClipboard.Call(cfUnicodeText)
	if h == 0 {
		return "", nil
	}
	p, _, e := pGlobalLock.Call(h)
	if p == 0 {
		return "", e
	}
	defer pGlobalUnlock.Call(h)
	return windows.UTF16PtrToString((*uint16)(unsafe.Pointer(p))), nil
}
