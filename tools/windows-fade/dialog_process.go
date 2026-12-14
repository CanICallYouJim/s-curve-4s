package main

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"
)

func matchesDialogTitle(mode, title string) bool {
	if mode == "check" {
		return title == "Проверка музыки"
	}
	value, ok := strings.CutPrefix(title, "S-кривая · ")
	if !ok {
		return false
	}
	value, ok = strings.CutSuffix(value, " сек")
	seconds, err := strconv.ParseFloat(value, 64)
	return ok && err == nil && seconds >= minFadeSeconds && formatDuration(seconds) == value
}

// Limit only startup. Once the window is shown, the user may take any amount
// of time to choose a folder. Always reap the child, including on timeout.
func waitForDialog(cmd *exec.Cmd, readyPath string, timeout time.Duration, onReady func()) ([]byte, error) {
	var output bytes.Buffer
	cmd.Stdout = &output
	cmd.Stderr = &output
	// A descendant may still hold the output pipe after the host exits.
	cmd.WaitDelay = 2 * time.Second
	if err := cmd.Start(); err != nil {
		return nil, err
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	timer := time.NewTimer(timeout)
	defer timer.Stop()
	tick := time.NewTicker(25 * time.Millisecond)
	defer tick.Stop()
	for {
		select {
		case err := <-done:
			// A quick close can race the first poll. Only a host that never
			// signalled Shown should be reported as a startup failure.
			if err == nil {
				if _, statErr := os.Stat(readyPath); statErr != nil {
					return output.Bytes(), fmt.Errorf("процесс окна завершился до показа формы")
				}
				onReady()
			}
			return output.Bytes(), err
		case <-tick.C:
			if _, err := os.Stat(readyPath); err == nil {
				onReady()
				err := <-done
				return output.Bytes(), err
			}
		case <-timer.C:
			// A window may have become ready at the deadline between two polls.
			if _, err := os.Stat(readyPath); err == nil {
				onReady()
				err := <-done
				return output.Bytes(), err
			}
			_ = cmd.Process.Kill()
			<-done
			return output.Bytes(), fmt.Errorf("окно выбора папки не открылось за %s", timeout)
		}
	}
}
