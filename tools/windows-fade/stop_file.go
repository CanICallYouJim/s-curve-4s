package main

import (
	"context"
	"os"
	"time"
)

// watchStopFile cancels ctx when stopPath appears so GUI hosts on Windows can
// interrupt child processes cleanly without console signal propagation.
func watchStopFile(ctx context.Context, stopPath string) (context.Context, context.CancelFunc) {
	if stopPath == "" {
		return ctx, func() {}
	}
	derived, cancel := context.WithCancel(ctx)
	done := make(chan struct{})
	go func() {
		defer close(done)
		tick := time.NewTicker(100 * time.Millisecond)
		defer tick.Stop()
		for {
			if _, err := os.Stat(stopPath); err == nil {
				cancel()
				return
			}
			select {
			case <-derived.Done():
				return
			case <-tick.C:
			}
		}
	}()
	return derived, func() {
		cancel()
		<-done
	}
}
