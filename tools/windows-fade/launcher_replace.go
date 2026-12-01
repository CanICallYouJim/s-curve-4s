package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"time"
	"unicode/utf16"
)

func isPathInsideDir(parent, target string) bool {
	if parent == "" || target == "" {
		return false
	}
	cleanParent := filepath.Clean(parent)
	cleanTarget := filepath.Clean(target)
	rel, err := filepath.Rel(cleanParent, cleanTarget)
	if err != nil {
		return false
	}
	return rel == "." || (rel != ".." && !strings.HasPrefix(rel, ".."+string(filepath.Separator)))
}

func validateWindowsExecutable(path string) error {
	info, err := os.Lstat(path)
	if err != nil {
		return err
	}
	if info.Mode()&os.ModeSymlink != 0 || !info.Mode().IsRegular() {
		return errors.New("исполняемый файл должен быть обычным файлом")
	}
	file, err := os.Open(path)
	if err != nil {
		return err
	}
	defer file.Close()
	var magic [2]byte
	if _, err = io.ReadFull(file, magic[:]); err != nil {
		return err
	}
	if string(magic[:]) != "MZ" {
		return errors.New("файл не является Windows EXE")
	}
	return nil
}

func fileContainsBytes(path string, needle []byte) bool {
	if len(needle) == 0 {
		return false
	}
	file, err := os.Open(path)
	if err != nil {
		return false
	}
	defer file.Close()
	const chunkSize = 1 << 20
	overlap := len(needle) - 1
	buf := make([]byte, overlap+chunkSize)
	carry := 0
	for {
		n, readErr := file.Read(buf[carry:])
		if n > 0 {
			window := buf[:carry+n]
			if bytes.Contains(window, needle) {
				return true
			}
			if len(window) >= overlap {
				copy(buf, window[len(window)-overlap:])
				carry = overlap
			} else {
				copy(buf, window)
				carry = len(window)
			}
		}
		if readErr != nil {
			return false
		}
	}
}

func isOwnLauncherExecutable(candidatePath, cacheRoot, repoMarker string) bool {
	if candidatePath == "" || repoMarker == "" || !filepath.IsAbs(candidatePath) {
		return false
	}
	if cacheRoot != "" && isPathInsideDir(cacheRoot, candidatePath) {
		return false
	}
	if err := validateWindowsExecutable(candidatePath); err != nil {
		return false
	}
	return fileContainsBytes(candidatePath, []byte(repoMarker))
}

func replaceExecutableFile(sourcePath, targetPath string) error {
	if sourcePath == "" || targetPath == "" {
		return errors.New("не указан путь к исполняемому файлу")
	}
	cleanSource := filepath.Clean(sourcePath)
	cleanTarget := filepath.Clean(targetPath)
	if strings.EqualFold(cleanSource, cleanTarget) {
		return nil
	}
	if err := validateWindowsExecutable(cleanSource); err != nil {
		return err
	}
	if info, err := os.Lstat(cleanTarget); err == nil {
		if info.Mode()&os.ModeSymlink != 0 || !info.Mode().IsRegular() {
			return errors.New("целевой файл обновления повреждён или является ссылкой")
		}
	} else if !os.IsNotExist(err) {
		return err
	}

	dir := filepath.Dir(cleanTarget)
	tempFile, err := os.CreateTemp(dir, ".update-*.exe")
	if err != nil {
		return err
	}
	tempPath := tempFile.Name()
	cleanupTemp := true
	defer func() {
		if cleanupTemp {
			_ = os.Remove(tempPath)
		}
	}()

	src, err := os.Open(cleanSource)
	if err != nil {
		tempFile.Close()
		return err
	}
	_, copyErr := io.Copy(tempFile, src)
	srcErr := src.Close()
	syncErr := tempFile.Sync()
	closeErr := tempFile.Close()
	if copyErr != nil {
		return copyErr
	}
	if srcErr != nil {
		return srcErr
	}
	if syncErr != nil {
		return syncErr
	}
	if closeErr != nil {
		return closeErr
	}
	if err = os.Chmod(tempPath, 0755); err != nil {
		return err
	}

	backupPath := ""
	if _, statErr := os.Lstat(cleanTarget); statErr == nil {
		backupPath = fmt.Sprintf("%s.old.%d", cleanTarget, os.Getpid())
		_ = os.Remove(backupPath)
		if err = os.Rename(cleanTarget, backupPath); err != nil {
			return err
		}
	}
	if err = os.Rename(tempPath, cleanTarget); err != nil {
		if backupPath != "" {
			_ = os.Rename(backupPath, cleanTarget)
		}
		return err
	}
	cleanupTemp = false
	now := time.Now()
	_ = os.Chtimes(cleanTarget, now, now)
	if backupPath != "" {
		_ = os.Remove(backupPath)
	}
	return nil
}

func cleanupOldExecutable(exePath string) {
	if exePath == "" {
		return
	}
	dir := filepath.Dir(exePath)
	prefix := filepath.Base(exePath) + ".old"
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	for _, entry := range entries {
		name := entry.Name()
		if name == prefix || strings.HasPrefix(name, prefix+".") {
			_ = os.Remove(filepath.Join(dir, name))
		}
	}
}

func stripRestoreArgs(args []string) (restorePath string, parentPID int, forward []string) {
	for i := 0; i < len(args); i++ {
		switch {
		case args[i] == "--restore-launcher" && i+1 < len(args):
			restorePath = args[i+1]
			i++
		case strings.HasPrefix(args[i], "--restore-launcher="):
			restorePath = strings.TrimPrefix(args[i], "--restore-launcher=")
		case args[i] == "--parent-pid" && i+1 < len(args):
			fmt.Sscanf(args[i+1], "%d", &parentPID)
			i++
		case strings.HasPrefix(args[i], "--parent-pid="):
			fmt.Sscanf(strings.TrimPrefix(args[i], "--parent-pid="), "%d", &parentPID)
		default:
			forward = append(forward, args[i])
		}
	}
	return restorePath, parentPID, forward
}

func isValidWindowsPathRune(r rune) bool {
	if r < 0x20 || r == 0x7f {
		return false
	}
	switch r {
	case '<', '>', '"', '|', '?', '*':
		return false
	}
	return true
}

func isASCIIAlpha(b byte) bool {
	return (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z')
}

func trimExePathCandidate(s string) string {
	if len(s) < 7 || !isASCIIAlpha(s[0]) || s[1] != ':' || s[2] != '\\' {
		return ""
	}
	lower := strings.ToLower(s)
	idx := strings.Index(lower, ".exe")
	if idx < 3 {
		return ""
	}
	candidate := s[:idx+4]
	if strings.ContainsRune(candidate[3:], ':') {
		return ""
	}
	return candidate
}

// extractExePathsFromLnk scans an MS-SHLLINK (.lnk) payload for embedded
// Windows executable paths in both ASCII and UTF-16LE encodings.
func extractExePathsFromLnk(data []byte) []string {
	if len(data) < 76 || len(data) > 256*1024 {
		return nil
	}
	if data[0] != 0x4C || data[1] != 0 || data[2] != 0 || data[3] != 0 {
		return nil
	}
	seen := map[string]struct{}{}
	var out []string
	add := func(raw string) {
		cand := trimExePathCandidate(raw)
		if cand == "" {
			return
		}
		key := strings.ToLower(cand)
		if _, ok := seen[key]; ok {
			return
		}
		seen[key] = struct{}{}
		out = append(out, cand)
	}

	// Scan ASCII paths: [A-Za-z]:\...
	for i := 0; i+6 < len(data); i++ {
		if isASCIIAlpha(data[i]) && data[i+1] == ':' && data[i+2] == '\\' {
			end := i
			for end < len(data) && data[end] < 0x80 && isValidWindowsPathRune(rune(data[end])) {
				end++
			}
			add(string(data[i:end]))
		}
	}

	// Scan UTF-16LE paths: [A-Za-z]\0:\0\\\0...
	for i := 0; i+13 < len(data); i++ {
		if isASCIIAlpha(data[i]) && data[i+1] == 0 && data[i+2] == ':' && data[i+3] == 0 && data[i+4] == '\\' && data[i+5] == 0 {
			var units []uint16
			for j := i; j+1 < len(data); j += 2 {
				u := uint16(data[j]) | uint16(data[j+1])<<8
				if u == 0 {
					break
				}
				if !isValidWindowsPathRune(rune(u)) {
					break
				}
				units = append(units, u)
				if len(units) > 512 {
					break
				}
			}
			add(string(utf16.Decode(units)))
		}
	}
	return out
}

func buildGUIHandoffArgs(selfExe string, pid int, folder string, recursive *bool) []string {
	var args []string
	if selfExe != "" {
		args = append(args, "--restore-launcher", selfExe)
	}
	if pid > 0 {
		args = append(args, fmt.Sprintf("--parent-pid=%d", pid))
	}
	if folder != "" {
		args = append(args, "--gui-folder", folder)
	}
	if recursive != nil {
		if *recursive {
			args = append(args, "--gui-recursive=true")
		} else {
			args = append(args, "--gui-recursive=false")
		}
	}
	return args
}

func parseGUILaunchArgs(args []string) (isGUILaunch bool, guiFolder string, guiRecursive *bool) {
	if len(args) == 0 {
		return true, "", nil
	}
	onlyGUI := true
	for i := 0; i < len(args); i++ {
		switch {
		case args[i] == "--restore-launcher" && i+1 < len(args):
			i++
		case strings.HasPrefix(args[i], "--restore-launcher="):
		case args[i] == "--parent-pid" && i+1 < len(args):
			i++
		case strings.HasPrefix(args[i], "--parent-pid="):
		case args[i] == "--gui-folder" && i+1 < len(args):
			guiFolder = args[i+1]
			i++
		case strings.HasPrefix(args[i], "--gui-folder="):
			guiFolder = strings.TrimPrefix(args[i], "--gui-folder=")
		case args[i] == "--gui-recursive=true":
			v := true
			guiRecursive = &v
		case args[i] == "--gui-recursive=false":
			v := false
			guiRecursive = &v
		default:
			onlyGUI = false
		}
	}
	return onlyGUI, guiFolder, guiRecursive
}
