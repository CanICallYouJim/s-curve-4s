package main

import (
	"bytes"
	"encoding/binary"
	"os"
	"path/filepath"
	"reflect"
	"runtime"
	"testing"
	"unicode/utf16"
)

func TestUpdateLauncherReplaceAndCleanup(t *testing.T) {
	dir := t.TempDir()
	source := filepath.Join(dir, "new.exe")
	target := filepath.Join(dir, "Music-check-Windows.exe")
	newPayload := append([]byte("MZ"), bytes.Repeat([]byte("A"), 128)...)
	oldPayload := append([]byte("MZ"), bytes.Repeat([]byte("B"), 64)...)
	if err := os.WriteFile(source, newPayload, 0755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(target, oldPayload, 0755); err != nil {
		t.Fatal(err)
	}
	if err := replaceExecutableFile(source, target); err != nil {
		t.Fatalf("replace failed: %v", err)
	}
	got, err := os.ReadFile(target)
	if err != nil || !bytes.Equal(got, newPayload) {
		t.Fatalf("replaced bytes mismatch: err=%v len=%d", err, len(got))
	}
	staleOld := target + ".old.1234"
	if err := os.WriteFile(staleOld, []byte("old"), 0600); err != nil {
		t.Fatal(err)
	}
	cleanupOldExecutable(target)
	if _, err := os.Stat(staleOld); !os.IsNotExist(err) {
		t.Fatalf("stale .old file remained: %v", err)
	}
}

func TestUpdateLauncherReplaceRejectsInvalidAndReadOnly(t *testing.T) {
	dir := t.TempDir()
	badSource := filepath.Join(dir, "bad.exe")
	target := filepath.Join(dir, "app.exe")
	if err := os.WriteFile(badSource, []byte("NOTMZ"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(target, []byte("MZoriginal"), 0755); err != nil {
		t.Fatal(err)
	}
	if err := replaceExecutableFile(badSource, target); err == nil {
		t.Fatal("accepted non-MZ source")
	}
	got, _ := os.ReadFile(target)
	if string(got) != "MZoriginal" {
		t.Fatalf("target altered after invalid source: %q", got)
	}
	if runtime.GOOS != "windows" {
		roDir := filepath.Join(dir, "readonly")
		if err := os.Mkdir(roDir, 0755); err != nil {
			t.Fatal(err)
		}
		roTarget := filepath.Join(roDir, "app.exe")
		if err := os.WriteFile(roTarget, []byte("MZro"), 0755); err != nil {
			t.Fatal(err)
		}
		if err := os.Chmod(roDir, 0555); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { _ = os.Chmod(roDir, 0755) })
		validSource := filepath.Join(dir, "valid.exe")
		_ = os.WriteFile(validSource, []byte("MZvalid"), 0755)
		if err := replaceExecutableFile(validSource, roTarget); err == nil {
			t.Fatal("expected read-only dir error")
		}
	}
}

func TestUpdateLauncherReplaceOwnExecutableCheck(t *testing.T) {
	root := t.TempDir()
	cacheRoot := filepath.Join(root, "updates")
	if err := os.MkdirAll(filepath.Join(cacheRoot, "1.0.5"), 0700); err != nil {
		t.Fatal(err)
	}
	cachedExe := filepath.Join(cacheRoot, "1.0.5", "app.exe")
	ownData := append(append([]byte("MZ"), bytes.Repeat([]byte("X"), 2<<20)...), []byte("prefix-"+releaseRepository+"-suffix")...)
	if err := os.WriteFile(cachedExe, ownData, 0755); err != nil {
		t.Fatal(err)
	}
	if isOwnLauncherExecutable(cachedExe, cacheRoot, releaseRepository) {
		t.Fatal("accepted executable inside update cache")
	}
	desktopExe := filepath.Join(root, "Music-check-Windows.exe")
	if err := os.WriteFile(desktopExe, ownData, 0755); err != nil {
		t.Fatal(err)
	}
	if !isOwnLauncherExecutable(desktopExe, cacheRoot, releaseRepository) {
		t.Fatal("rejected own executable outside cache")
	}
	otherExe := filepath.Join(root, "explorer.exe")
	if err := os.WriteFile(otherExe, []byte("MZunrelated"), 0755); err != nil {
		t.Fatal(err)
	}
	if isOwnLauncherExecutable(otherExe, cacheRoot, releaseRepository) {
		t.Fatal("accepted foreign executable")
	}
}

func TestUpdateLauncherReplaceStripAndGUIArgs(t *testing.T) {
	path, pid, rest := stripRestoreArgs([]string{"--restore-launcher", `C:\App\Music.exe`, "--parent-pid", "4242", "--gui-folder", `D:\Music`, "--gui-recursive=false"})
	if path != `C:\App\Music.exe` || pid != 4242 || len(rest) != 3 || rest[0] != "--gui-folder" || rest[1] != `D:\Music` || rest[2] != "--gui-recursive=false" {
		t.Fatalf("unexpected strip: path=%q pid=%d rest=%v", path, pid, rest)
	}
	rec := false
	handoff := buildGUIHandoffArgs(`C:\App\Music.exe`, 99, `D:\Музыка`, &rec)
	isGUI, folder, gotRec := parseGUILaunchArgs(handoff)
	if !isGUI || folder != `D:\Музыка` || gotRec == nil || *gotRec {
		t.Fatalf("unexpected GUI parse: isGUI=%t folder=%q rec=%v", isGUI, folder, gotRec)
	}
	isGUI, _, _ = parseGUILaunchArgs([]string{"--folder", `D:\Музыка`})
	if isGUI {
		t.Fatal("CLI --folder run misclassified as GUI launch")
	}
}

func TestUpdateLauncherReplaceExtractLnkTargets(t *testing.T) {
	if got := extractExePathsFromLnk([]byte("not a link")); len(got) != 0 {
		t.Fatalf("accepted invalid header: %v", got)
	}
	var buf bytes.Buffer
	header := make([]byte, 76)
	header[0] = 0x4C
	buf.Write(header)
	buf.WriteString(`junk C:\Users\Admin\Desktop\Music-check-Windows.exe`)
	buf.WriteByte(0)
	widePath := `D:\Музыка\Программы\S-curve-4s-Windows.exe`
	for _, u := range utf16.Encode([]rune(widePath)) {
		var b [2]byte
		binary.LittleEndian.PutUint16(b[:], u)
		buf.Write(b[:])
	}
	buf.Write([]byte{0, 0})
	// Duplicate with different case should be deduplicated.
	buf.WriteString(`c:\users\admin\desktop\music-check-windows.exe`)
	buf.WriteByte(0)
	// Non-exe path must be ignored.
	buf.WriteString(`C:\Windows\System32\notepad.dll`)
	buf.WriteByte(0)

	got := extractExePathsFromLnk(buf.Bytes())
	want := []string{
		`C:\Users\Admin\Desktop\Music-check-Windows.exe`,
		widePath,
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("extractExePathsFromLnk = %#v, want %#v", got, want)
	}
}

func TestUpdateCSharpFilesArePureASCII(t *testing.T) {
	for _, name := range []string{"BrandControl.cs", "FolderDropZone.cs", "LauncherRunner.cs"} {
		data, err := os.ReadFile(name)
		if err != nil {
			t.Fatalf("read %s: %v", name, err)
		}
		for i, b := range data {
			if b >= 128 {
				t.Fatalf("%s contains non-ASCII byte 0x%02x at offset %d", name, b, i)
			}
		}
	}
}
