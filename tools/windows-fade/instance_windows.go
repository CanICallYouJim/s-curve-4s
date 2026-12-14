package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"
)

var releaseGUIInstance = func() {}

func appWindowTitle() string {
	if applicationMode == "check" {
		return "Проверка музыки"
	}
	return "S-кривая · 4 сек"
}

func acquireGUIInstance() (bool, error) {
	name, _ := syscall.UTF16PtrFromString("Local\\IG.LenaDJ." + applicationMode)
	handle, _, err := syscall.NewLazyDLL("kernel32.dll").NewProc("CreateMutexW").Call(0, 0, uintptr(unsafe.Pointer(name)))
	if handle == 0 {
		return false, fmt.Errorf("запуск приложения: %w", err)
	}
	if err == syscall.ERROR_ALREADY_EXISTS {
		syscall.CloseHandle(syscall.Handle(handle))
		return false, nil
	}
	var once sync.Once
	releaseGUIInstance = func() { once.Do(func() { syscall.CloseHandle(syscall.Handle(handle)) }) }
	return true, nil
}

// Older versions hold the same mutex while their console is still open.
// Only restore a WinForms dialog, whose caption includes the chosen duration.
func activateExistingGUI() {
	user := syscall.NewLazyDLL("user32.dll")
	visible := user.NewProc("IsWindowVisible")
	className := user.NewProc("GetClassNameW")
	caption := user.NewProc("GetWindowTextW")
	var window uintptr
	find := syscall.NewCallback(func(hwnd, _ uintptr) uintptr {
		if ok, _, _ := visible.Call(hwnd); ok == 0 {
			return 1
		}
		var buf [512]uint16
		n, _, _ := className.Call(hwnd, uintptr(unsafe.Pointer(&buf[0])), uintptr(len(buf)))
		if !strings.HasPrefix(syscall.UTF16ToString(buf[:n]), "WindowsForms10.") {
			return 1
		}
		n, _, _ = caption.Call(hwnd, uintptr(unsafe.Pointer(&buf[0])), uintptr(len(buf)))
		if matchesDialogTitle(applicationMode, syscall.UTF16ToString(buf[:n])) {
			window = hwnd
			return 0
		}
		return 1
	})
	// Allow a first launch still building the form to finish.
	deadline := time.Now().Add(5 * time.Second)
	for {
		user.NewProc("EnumWindows").Call(find, 0)
		if window != 0 {
			user.NewProc("ShowWindowAsync").Call(window, 9) // SW_RESTORE
			user.NewProc("SetForegroundWindow").Call(window)
			return
		}
		if time.Now().After(deadline) {
			reportAppError("Программа уже запущена, но её окно пока не найдено.", "instance.log",
				errors.New("Дождитесь открытия окна. Если осталась только консоль старой версии, дождитесь окончания обработки, закройте её и снова откройте скачанный EXE."))
			return
		}
		time.Sleep(150 * time.Millisecond)
	}
}

func reportDialogError(err error) {
	reportAppError("Не удалось открыть окно программы.", "startup.log", err)
}

func reportUpdateError(action string, err error) {
	reportAppError("Не удалось "+action+" обновление. Текущая версия сохранена.", "update.log", err)
}

func reportAppError(explanation, logName string, err error) {
	message := explanation + "\n\n" + err.Error()
	if folder, e := os.UserCacheDir(); e == nil {
		folder = filepath.Join(folder, "LenaDJ", "SCurve")
		if os.MkdirAll(folder, 0700) == nil {
			log := filepath.Join(folder, logName)
			if os.WriteFile(log, []byte(message), 0600) == nil {
				message += "\n\nПодробности: " + log
			}
		}
	}
	if os.Getenv("CI") != "" {
		return
	}
	text, _ := syscall.UTF16PtrFromString(message)
	title, _ := syscall.UTF16PtrFromString(appWindowTitle())
	syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW").Call(0, uintptr(unsafe.Pointer(text)), uintptr(unsafe.Pointer(title)), 0x10)
}

func startUpdatedGUI(target string) error {
	releaseGUIInstance()
	err := startUpdatedApp(target)
	if err != nil && len(os.Args) == 1 {
		// A failed handoff must reacquire the lock before the folder session can retry.
		acquired, lockErr := acquireGUIInstance()
		if !acquired || lockErr != nil {
			return errors.Join(err, lockErr, errCancelled)
		}
	}
	return err
}
