package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestDialogWindowTitles(t *testing.T) {
	for title, want := range map[string]bool{
		"S-кривая · 4 сек": true, "S-кривая · 3.5 сек": true,
		"S-кривая · 0.1 сек": true, "S-кривая · 12.75 сек": true,
		"S-кривая · 4 сек · обработка": false, "Проверка музыки": false,
		"S-кривая · 4 сек — Терминал": false, "S-кривая · текст сек": false,
	} {
		if matchesDialogTitle("fade", title) != want || matchesDialogTitle("check", title) != (title == "Проверка музыки") {
			t.Errorf("unexpected window match for %q", title)
		}
	}
}

func TestDialogChildHelper(t *testing.T) {
	mode := os.Getenv("TEST_DIALOG_CHILD")
	if mode == "" {
		return
	}
	if mode == "silent" {
		os.Exit(0)
	}
	if mode == "ready" || mode == "quick" {
		if err := os.WriteFile(os.Getenv("TEST_DIALOG_READY"), []byte("ready"), 0600); err != nil {
			os.Exit(8)
		}
		if mode == "ready" {
			time.Sleep(1200 * time.Millisecond)
		}
		os.Exit(0)
	}
	if mode == "blocked" {
		time.Sleep(20 * time.Second)
		os.Exit(0)
	}
	fmt.Fprintln(os.Stderr, "dialog startup failed")
	os.Exit(7)
}

func TestDialogStartupLifecycle(t *testing.T) {
	for _, mode := range []string{"ready", "quick", "silent", "blocked", "failure"} {
		t.Run(mode, func(t *testing.T) {
			ready := filepath.Join(t.TempDir(), "ready")
			cmd := exec.Command(os.Args[0], "-test.run=^TestDialogChildHelper$")
			cmd.Env = append(os.Environ(), "TEST_DIALOG_CHILD="+mode, "TEST_DIALOG_READY="+ready)
			notified := false
			timeout := time.Second
			if mode == "blocked" {
				timeout = 100 * time.Millisecond
			}
			started := time.Now()
			output, err := waitForDialog(cmd, ready, timeout, func() { notified = true })
			switch mode {
			case "quick":
				if err != nil || !notified {
					t.Fatalf("lost Shown on quick close: %v %v", err, notified)
				}
			case "silent":
				if err == nil || notified || !strings.Contains(err.Error(), "до показа") {
					t.Fatalf("silent exit treated as normal close: %v %v", err, notified)
				}
			case "ready":
				if err != nil || !notified || time.Since(started) < time.Second {
					t.Fatalf("shown dialog should outlive startup deadline: %v %v %s", err, notified, output)
				}
			case "blocked":
				if err == nil || notified || !strings.Contains(err.Error(), "не открылось") || cmd.ProcessState == nil {
					t.Fatalf("timeout must reap child: %v %v", err, notified)
				}
			case "failure":
				if err == nil || notified || !strings.Contains(string(output), "dialog startup failed") {
					t.Fatalf("lost startup error: %v %s", err, output)
				}
			}
		})
	}
}
