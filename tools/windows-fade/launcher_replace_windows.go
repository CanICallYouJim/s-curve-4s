//go:build windows

package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

type processEntry32 struct {
	Size            uint32
	Usage           uint32
	ProcessID       uint32
	DefaultHeapID   uintptr
	ModuleID        uint32
	Threads         uint32
	ParentProcessID uint32
	PriClassBase    int32
	Flags           uint32
	ExeFile         [260]uint16
}

func parentProcessInfo() (uint32, string) {
	kernel := syscall.NewLazyDLL("kernel32.dll")
	snapshot, _, _ := kernel.NewProc("CreateToolhelp32Snapshot").Call(0x2, 0) // TH32CS_SNAPPROCESS
	if snapshot == 0 || snapshot == ^uintptr(0) {
		return 0, ""
	}
	defer syscall.CloseHandle(syscall.Handle(snapshot))
	var entry processEntry32
	entry.Size = uint32(unsafe.Sizeof(entry))
	ok, _, _ := kernel.NewProc("Process32FirstW").Call(snapshot, uintptr(unsafe.Pointer(&entry)))
	self := uint32(os.Getpid())
	var parentPID uint32
	for ok != 0 {
		if entry.ProcessID == self {
			parentPID = entry.ParentProcessID
			break
		}
		ok, _, _ = kernel.NewProc("Process32NextW").Call(snapshot, uintptr(unsafe.Pointer(&entry)))
	}
	if parentPID == 0 {
		return 0, ""
	}
	handle, _, _ := kernel.NewProc("OpenProcess").Call(0x1000, 0, uintptr(parentPID)) // PROCESS_QUERY_LIMITED_INFORMATION
	if handle == 0 {
		return parentPID, ""
	}
	defer syscall.CloseHandle(syscall.Handle(handle))
	buf := make([]uint16, 32768)
	size := uint32(len(buf))
	res, _, _ := kernel.NewProc("QueryFullProcessImageNameW").Call(handle, 0, uintptr(unsafe.Pointer(&buf[0])), uintptr(unsafe.Pointer(&size)))
	if res == 0 || size == 0 {
		return parentPID, ""
	}
	return parentPID, syscall.UTF16ToString(buf[:size])
}

func waitForProcessExit(pid uint32, timeout time.Duration) {
	if pid == 0 {
		return
	}
	kernel := syscall.NewLazyDLL("kernel32.dll")
	handle, _, _ := kernel.NewProc("OpenProcess").Call(0x00100000, 0, uintptr(pid)) // SYNCHRONIZE
	if handle == 0 {
		return
	}
	defer syscall.CloseHandle(syscall.Handle(handle))
	ms := uint32(timeout.Milliseconds())
	kernel.NewProc("WaitForSingleObject").Call(handle, uintptr(ms))
}

func readLnkDir(dir string, maxDepth int, out *[]string) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	for _, entry := range entries {
		if entry.Type()&os.ModeSymlink != 0 {
			continue
		}
		full := filepath.Join(dir, entry.Name())
		if entry.IsDir() {
			if maxDepth > 0 {
				readLnkDir(full, maxDepth-1, out)
			}
			continue
		}
		if strings.EqualFold(filepath.Ext(entry.Name()), ".lnk") {
			*out = append(*out, full)
		}
	}
}

func readShortcutFiles() []string {
	var files []string
	seenDir := map[string]struct{}{}
	addDir := func(dir string, depth int) {
		if dir == "" {
			return
		}
		clean := filepath.Clean(dir)
		key := strings.ToLower(clean)
		if _, ok := seenDir[key]; ok {
			return
		}
		seenDir[key] = struct{}{}
		readLnkDir(clean, depth, &files)
	}
	if profile := os.Getenv("USERPROFILE"); profile != "" {
		addDir(filepath.Join(profile, "Desktop"), 0)
	}
	for _, env := range []string{"OneDrive", "OneDriveConsumer", "OneDriveCommercial"} {
		if od := os.Getenv(env); od != "" {
			addDir(filepath.Join(od, "Desktop"), 0)
		}
	}
	if pub := os.Getenv("PUBLIC"); pub != "" {
		addDir(filepath.Join(pub, "Desktop"), 0)
	}
	if appData := os.Getenv("APPDATA"); appData != "" {
		addDir(filepath.Join(appData, "Microsoft", "Internet Explorer", "Quick Launch", "User Pinned", "TaskBar"), 0)
		addDir(filepath.Join(appData, "Microsoft", "Windows", "Start Menu", "Programs"), 1)
	}
	return files
}

func discoverShortcutLauncherTargets(cacheRoot string) []string {
	seen := map[string]struct{}{}
	var targets []string
	for _, lnkPath := range readShortcutFiles() {
		info, err := os.Lstat(lnkPath)
		if err != nil || info.Mode()&os.ModeSymlink != 0 || !info.Mode().IsRegular() || info.Size() > 256*1024 {
			continue
		}
		data, err := os.ReadFile(lnkPath)
		if err != nil {
			continue
		}
		for _, cand := range extractExePathsFromLnk(data) {
			key := strings.ToLower(filepath.Clean(cand))
			if _, ok := seen[key]; ok {
				continue
			}
			if isOwnLauncherExecutable(cand, cacheRoot, releaseRepository) {
				seen[key] = struct{}{}
				targets = append(targets, filepath.Clean(cand))
			}
		}
	}
	return targets
}

func notifyWindowsShellIconChanged(exePaths ...string) {
	shell := syscall.NewLazyDLL("shell32.dll")
	notify := shell.NewProc("SHChangeNotify")
	seenDir := map[string]struct{}{}
	for _, exePath := range exePaths {
		if exePath == "" {
			continue
		}
		if ptr, err := syscall.UTF16PtrFromString(exePath); err == nil {
			notify.Call(0x00002000, 0x0005, uintptr(unsafe.Pointer(ptr)), 0) // SHCNE_UPDATEITEM, SHCNF_PATHW
		}
		dir := filepath.Dir(exePath)
		key := strings.ToLower(dir)
		if _, ok := seenDir[key]; !ok {
			seenDir[key] = struct{}{}
			if dirPtr, err := syscall.UTF16PtrFromString(dir); err == nil {
				notify.Call(0x00001000, 0x0005, uintptr(unsafe.Pointer(dirPtr)), 0) // SHCNE_UPDATEDIR, SHCNF_PATHW
			}
		}
	}
	for _, lnkPath := range readShortcutFiles() {
		if p, e := syscall.UTF16PtrFromString(lnkPath); e == nil {
			notify.Call(0x00002000, 0x0005, uintptr(unsafe.Pointer(p)), 0)
		}
	}
	notify.Call(0x08000000, 0x0000, 0, 0) // SHCNE_ASSOCCHANGED, SHCNF_IDLIST
	if sysRoot := os.Getenv("SystemRoot"); sysRoot != "" {
		ie4uinit := filepath.Join(sysRoot, "System32", "ie4uinit.exe")
		if _, err := os.Stat(ie4uinit); err == nil {
			cmd := exec.Command(ie4uinit, "-show")
			configureCommand(cmd)
			_ = cmd.Run()
		}
	}
}

func replaceWithRetry(source, target string, attempts int) error {
	var err error
	for i := 0; i < attempts; i++ {
		err = replaceExecutableFile(source, target)
		if err == nil {
			return nil
		}
		time.Sleep(200 * time.Millisecond)
	}
	return err
}

// tryRestoreOriginalLauncher puts the updated EXE back into the original
// user-facing location when running from the %AppData% update cache, refreshes
// Explorer's icon cache, and relaunches from the original path.
func tryRestoreOriginalLauncher(args []string) bool {
	selfExe, err := os.Executable()
	if err != nil || selfExe == "" {
		return false
	}
	cleanupOldExecutable(selfExe)
	cacheRoot, err := updateCacheRoot()
	if err != nil || !isPathInsideDir(cacheRoot, selfExe) {
		return false
	}
	restorePath, parentPID, forwardArgs := stripRestoreArgs(args)
	if restorePath == "" {
		pid, parentPath := parentProcessInfo()
		if parentPID == 0 {
			parentPID = int(pid)
		}
		if isOwnLauncherExecutable(parentPath, cacheRoot, releaseRepository) {
			restorePath = parentPath
		}
	}
	if parentPID > 0 {
		waitForProcessExit(uint32(parentPID), 5*time.Second)
	}

	var replaced []string
	seen := map[string]struct{}{}
	primaryExplicit := restorePath != "" && !isPathInsideDir(cacheRoot, restorePath)
	if primaryExplicit {
		clean := filepath.Clean(restorePath)
		seen[strings.ToLower(clean)] = struct{}{}
		if replaceWithRetry(selfExe, clean, 10) != nil {
			return false
		}
		restorePath = clean
		replaced = append(replaced, clean)
	}

	for _, cand := range discoverShortcutLauncherTargets(cacheRoot) {
		key := strings.ToLower(cand)
		if _, ok := seen[key]; ok {
			continue
		}
		seen[key] = struct{}{}
		tries := 2
		if restorePath == "" {
			tries = 10
		}
		if replaceWithRetry(selfExe, cand, tries) == nil {
			replaced = append(replaced, cand)
			if restorePath == "" {
				restorePath = cand
			}
		}
	}

	if len(replaced) == 0 || restorePath == "" {
		return false
	}
	notifyWindowsShellIconChanged(replaced...)
	if err := startUpdatedAppArgs(restorePath, forwardArgs); err != nil {
		return false
	}
	return true
}
