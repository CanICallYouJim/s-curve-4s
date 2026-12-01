//go:build !windows

package main

import "os"

func tryRestoreOriginalLauncher(args []string) bool {
	if exe, err := os.Executable(); err == nil {
		cleanupOldExecutable(exe)
	}
	return false
}
