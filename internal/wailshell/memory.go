package wailshell

import "os"

// The desktop shell is a GTK 4 window that hosts the Host's web application.
// Its resident set is dominated by three things that can each be capped:
//
//   - GTK's default renderer (ngl) cannot get a DRIscreen on LoongArch
//     machines without /dev/dri access, and Cairo makes WebKitGTK 6.0 paint a
//     blank page. The GL renderer works on both, so it is pinned here; an
//     explicit GSK_RENDERER from the caller still wins.
//   - The web process sizes its JavaScript heap from physical memory and keeps
//     pages the page no longer needs, so a long session keeps growing.
//   - glibc keeps freed blocks in its arenas instead of returning them to the
//     operating system, which inflates the resident set of a long lived
//     desktop process.
//
// Every value here is only a default: an explicit setting from the caller
// always wins, so a user can raise a limit or pick a renderer.
const (
	defaultJSCHeap          = "67108864"
	defaultGSKRenderer      = "gl"
	defaultMallocMMapLimit  = "131072"
	defaultMallocTrimLimit  = "131072"
	defaultMallocTopPadding = "0"
)

// processMemoryDefaults are applied to the shell process before GTK starts.
// WebKit and every other child process inherit them.
var processMemoryDefaults = []struct {
	key   string
	value string
}{
	{"JSC_gcMaxHeapSize", defaultJSCHeap},
	{"GSK_RENDERER", defaultGSKRenderer},
	{"MALLOC_MMAP_THRESHOLD_", defaultMallocMMapLimit},
	{"MALLOC_TRIM_THRESHOLD_", defaultMallocTrimLimit},
	{"MALLOC_TOP_PAD_", defaultMallocTopPadding},
}

func applyProcessMemoryBudget() {
	for _, entry := range processMemoryDefaults {
		if _, ok := os.LookupEnv(entry.key); ok {
			continue
		}
		_ = os.Setenv(entry.key, entry.value)
	}
}
