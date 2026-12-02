package main

import (
	"context"
	"embed"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"
)

func configureConsole() {
	kernel := syscall.NewLazyDLL("kernel32.dll")
	window, _, _ := kernel.NewProc("GetConsoleWindow").Call()
	if window == 0 {
		return
	}
	kernel.NewProc("SetConsoleOutputCP").Call(65001)
	kernel.NewProc("SetConsoleCP").Call(65001)
	title, _ := syscall.UTF16PtrFromString(appWindowTitle() + " · обработка")
	kernel.NewProc("SetConsoleTitleW").Call(uintptr(unsafe.Pointer(title)))
}

func configureCommand(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
}

//go:embed choose-folder.ps1
var folderDialog string

//go:embed brand.png
var brandSprite []byte

//go:embed BrandControl.cs
var brandControl []byte

//go:embed FolderDropZone.cs windows-folder.png windows-folder-LICENSE.txt LauncherRunner.cs
var folderAssets embed.FS

func showConsole(show bool) {
	kernel := syscall.NewLazyDLL("kernel32.dll")
	window, _, _ := kernel.NewProc("GetConsoleWindow").Call()
	mode := uintptr(0)
	if show {
		mode = 5
	}
	if window != 0 {
		syscall.NewLazyDLL("user32.dll").NewProc("ShowWindow").Call(window, mode)
	}
}

func chooseFolder(history []string) (string, error) {
	selection, err := chooseFolderDialog(history, false)
	if err != nil {
		return "", err
	}
	var action struct {
		Action string `json:"action"`
	}
	if json.Unmarshal([]byte(selection), &action) == nil && action.Action == "update" {
		fmt.Println("Загружаем обновление…")
		target, err := installAppUpdate(context.Background())
		if err != nil {
			reportUpdateError("установить", err)
			return "", err
		}
		if err = startUpdatedGUI(target); err != nil {
			reportUpdateError("запустить", err)
			return "", err
		}
		return "", errCancelled
	}
	return selection, nil
}

func chooseCheckFolder(history []string) (string, bool, error) {
	selection, err := chooseFolderDialog(history, true)
	if err != nil || selection == "" {
		return selection, false, err
	}
	var result struct {
		Folder    string `json:"folder"`
		Recursive bool   `json:"recursive"`
	}
	if err = json.Unmarshal([]byte(selection), &result); err != nil {
		return "", false, err
	}
	return result.Folder, result.Recursive, nil
}

func runWindowsGUI(initialFolder string, initialRecursive *bool) error {
	var historyPath string
	if applicationMode == "check" {
		config, err := os.UserConfigDir()
		if err != nil {
			return err
		}
		historyPath = filepath.Join(config, "LenaDJ", "MusicCheck", "folders.json")
	} else {
		var err error
		historyPath, err = historyFile()
		if err != nil {
			return err
		}
	}
	history := loadHistory(historyPath)
	selection, err := chooseFolderDialogWithInitial(history, applicationMode == "check", initialFolder, initialRecursive)
	if err != nil || selection == "" {
		return err
	}
	var payload struct {
		Action    string `json:"action"`
		Target    string `json:"target"`
		Folder    string `json:"folder"`
		Recursive *bool  `json:"recursive"`
	}
	if json.Unmarshal([]byte(selection), &payload) == nil && payload.Action == "launch_update" {
		if err = validateUpdateTarget(payload.Target); err != nil {
			reportUpdateError("запустить", err)
			return err
		}
		selfExe, _ := os.Executable()
		handoffArgs := buildGUIHandoffArgs(selfExe, os.Getpid(), payload.Folder, payload.Recursive)
		releaseGUIInstance()
		if err = startUpdatedAppArgs(payload.Target, handoffArgs); err != nil {
			reportUpdateError("запустить", err)
			return err
		}
		return nil
	}
	return nil
}

// The GUI host needs no console, but MUST NOT inherit SW_HIDE: that also
// hides its first WinForms window. HideWindow remains for audio tools only.
func folderDialogCommand(ctx context.Context, binary string, args ...string) *exec.Cmd {
	cmd := exec.CommandContext(ctx, binary, args...)
	cmd.SysProcAttr = &syscall.SysProcAttr{CreationFlags: 0x08000000} // CREATE_NO_WINDOW
	return cmd
}

func writeCSWithBOM(path string, content []byte) error {
	bom := []byte{0xEF, 0xBB, 0xBF}
	if len(content) >= 3 && content[0] == 0xEF && content[1] == 0xBB && content[2] == 0xBF {
		bom = nil
	}
	out := make([]byte, len(bom)+len(content))
	copy(out, bom)
	copy(out[len(bom):], content)
	return os.WriteFile(path, out, 0600)
}

func chooseFolderDialog(history []string, check bool) (string, error) {
	return chooseFolderDialogWithInitial(history, check, "", nil)
}

func chooseFolderDialogWithInitial(history []string, check bool, initialFolder string, initialRecursive *bool) (selection string, err error) {
	check = check || applicationMode == "check"
	defer func() {
		if err != nil {
			reportDialogError(err)
		}
	}()
	executable, err := os.Executable()
	if err != nil {
		return "", err
	}
	temp, err := os.MkdirTemp("", "lena-folder-")
	if err != nil {
		return "", err
	}
	defer os.RemoveAll(temp)
	result := filepath.Join(temp, "selected.txt")
	ready := filepath.Join(temp, "ready")
	updatePath := filepath.Join(temp, "update")
	historyTextPath := filepath.Join(temp, "history.txt")
	if err = os.WriteFile(historyTextPath, []byte(strings.Join(history, "\n")), 0600); err != nil {
		return "", err
	}
	if !check {
		ctx, cancel := context.WithCancel(context.Background())
		var wg sync.WaitGroup
		wg.Add(1)
		go func() {
			defer wg.Done()
			var nextResult int
			pollAppUpdates(ctx, time.Hour, func(status UpdateStatus) {
				data, _ := json.Marshal(status)
				if os.WriteFile(updatePath+".tmp", data, 0600) == nil &&
					os.Rename(updatePath+".tmp", fmt.Sprintf("%s-%d.json", updatePath, nextResult)) == nil {
					nextResult++
				}
			})
		}()
		defer func() { cancel(); wg.Wait() }()
	}
	brandImagePath := filepath.Join(temp, "brand.png")
	brandCodePath := filepath.Join(temp, "BrandControl.cs")
	if err = os.WriteFile(brandImagePath, brandSprite, 0600); err != nil {
		return "", err
	}
	if err = writeCSWithBOM(brandCodePath, brandControl); err != nil {
		return "", err
	}
	for _, name := range []string{"FolderDropZone.cs", "LauncherRunner.cs", "windows-folder.png", "windows-folder-LICENSE.txt"} {
		asset, readErr := folderAssets.ReadFile(name)
		if readErr != nil {
			return "", readErr
		}
		targetPath := filepath.Join(temp, name)
		if strings.HasSuffix(name, ".cs") {
			err = writeCSWithBOM(targetPath, asset)
		} else {
			err = os.WriteFile(targetPath, asset, 0600)
		}
		if err != nil {
			return "", err
		}
	}
	scriptPath := filepath.Join(temp, "choose-folder.ps1")
	if err = writeCSWithBOM(scriptPath, []byte(folderDialog)); err != nil {
		return "", err
	}
	powershell := filepath.Join(os.Getenv("SystemRoot"), "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
	cmd := folderDialogCommand(context.Background(), powershell, "-NoProfile", "-STA", "-ExecutionPolicy", "Bypass", "-File", scriptPath)
	env := append(os.Environ(),
		"LENA_FADE_EXE="+executable,
		"LENA_FADE_HISTORY_FILE="+historyTextPath,
		"LENA_FADE_SELECTION="+result,
		"LENA_FADE_READY="+ready,
		"LENA_FADE_UPDATE_STATUS="+updatePath,
		"LENA_FADE_VERSION="+appVersion,
		"LENA_FADE_BRAND_IMAGE="+brandImagePath,
		"LENA_FADE_BRAND_CODE="+brandCodePath,
		"LENA_FADE_FOLDER_ASSETS="+temp,
	)
	if cacheDir, cacheErr := os.UserCacheDir(); cacheErr == nil {
		env = append(env, "LENA_CHECK_LOG="+filepath.Join(cacheDir, "LenaDJ", "MusicCheck", "last-check.log"))
	}
	if initialFolder != "" {
		env = append(env, "LENA_INITIAL_FOLDER="+initialFolder)
	}
	if initialRecursive != nil {
		if *initialRecursive {
			env = append(env, "LENA_INITIAL_RECURSIVE=1")
		} else {
			env = append(env, "LENA_INITIAL_RECURSIVE=0")
		}
	}
	if check {
		env = append(env, "LENA_MUSIC_CHECK=1")
	} else if durationPath, dErr := durationFile(); dErr == nil {
		env = append(env,
			"LENA_FADE_DURATION="+formatDuration(loadDuration(durationPath)),
			"LENA_FADE_DURATION_FILE="+durationPath,
		)
	}
	cmd.Env = env
	var housekeeping sync.WaitGroup
	defer housekeeping.Wait()
	if output, err := waitForDialog(cmd, ready, 45*time.Second, func() {
		showConsole(false)
		if !check {
			housekeeping.Add(1)
			go func() { defer housekeeping.Done(); _ = cleanupUpdateCache(nil) }()
		}
	}); err != nil {
		return "", fmt.Errorf("выбор папки: %w\n%s", err, output)
	}
	selected, err := os.ReadFile(result)
	if os.IsNotExist(err) {
		return "", nil
	}
	return string(selected), err
}
