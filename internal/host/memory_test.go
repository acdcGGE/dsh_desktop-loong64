package host

import (
	"strings"
	"testing"
)

func TestNodeMemoryBudgetAddsFlags(t *testing.T) {
	got := withNodeMemoryBudget([]string{"HOME=/tmp"})
	options := ""
	for _, entry := range got {
		if strings.HasPrefix(entry, "NODE_OPTIONS=") {
			options = entry
		}
	}
	want := "NODE_OPTIONS=--max-old-space-size=256 --max-semi-space-size=16"
	if options != want {
		t.Fatalf("NODE_OPTIONS = %q, want %q (env %v)", options, want, got)
	}
}

func TestNodeMemoryBudgetPreservesExistingOptions(t *testing.T) {
	got := withNodeMemoryBudget([]string{`NODE_OPTIONS=--require=/tmp/hook.cjs`, "HOME=/tmp"})
	options := ""
	for _, entry := range got {
		if strings.HasPrefix(entry, "NODE_OPTIONS=") {
			options = entry
		}
	}
	want := "NODE_OPTIONS=--require=/tmp/hook.cjs --max-old-space-size=256 --max-semi-space-size=16"
	if options != want {
		t.Fatalf("NODE_OPTIONS = %q, want %q", options, want)
	}
}

func TestNodeMemoryBudgetDoesNotOverrideExplicitOldSpace(t *testing.T) {
	explicit := []string{"NODE_OPTIONS=--max-old-space-size=512 --require=/tmp/hook.cjs"}
	got := withNodeMemoryBudget(explicit)
	want := "NODE_OPTIONS=--max-old-space-size=512 --require=/tmp/hook.cjs --max-semi-space-size=16"
	if len(got) != 1 || got[0] != want {
		t.Fatalf("env = %v, want %q", got, want)
	}
}

func TestNodeMemoryBudgetLeavesCompleteExplicitSettingsAlone(t *testing.T) {
	explicit := []string{"NODE_OPTIONS=--max-old-space-size=512 --max-semi-space-size=32"}
	got := withNodeMemoryBudget(explicit)
	if len(got) != 1 || got[0] != explicit[0] {
		t.Fatalf("env = %v, want the explicit settings untouched", got)
	}
}
