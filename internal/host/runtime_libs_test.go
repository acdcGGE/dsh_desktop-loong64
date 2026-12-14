package host

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

func TestWithRuntimeLibraries(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("LD_LIBRARY_PATH injection is Linux-only")
	}
	runtimeDir := t.TempDir()
	libDir := filepath.Join(runtimeDir, "lib")
	if err := os.MkdirAll(libDir, 0o755); err != nil {
		t.Fatal(err)
	}
	lib := filepath.Join(libDir, "libstdc++.so.6")
	if err := os.WriteFile(lib, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}

	t.Run("injects bundle lib dir", func(t *testing.T) {
		got := withRuntimeLibraries([]string{"HOME=/x"}, runtimeDir)
		want := "LD_LIBRARY_PATH=" + libDir
		if !contains(got, want) {
			t.Fatalf("want %q in %v", want, got)
		}
	})

	t.Run("keeps caller value", func(t *testing.T) {
		got := withRuntimeLibraries([]string{"LD_LIBRARY_PATH=/custom"}, runtimeDir)
		want := "LD_LIBRARY_PATH=" + libDir + ":/custom"
		if !contains(got, want) {
			t.Fatalf("want %q in %v", want, got)
		}
		if countPrefix(got, "LD_LIBRARY_PATH=") != 1 {
			t.Fatalf("duplicate LD_LIBRARY_PATH in %v", got)
		}
	})

	t.Run("case insensitive key", func(t *testing.T) {
		got := withRuntimeLibraries([]string{"ld_library_path=/custom"}, runtimeDir)
		want := "LD_LIBRARY_PATH=" + libDir + ":/custom"
		if !contains(got, want) {
			t.Fatalf("want %q in %v", want, got)
		}
		if countPrefix(got, "LD_LIBRARY_PATH=") != 1 {
			t.Fatalf("duplicate LD_LIBRARY_PATH in %v", got)
		}
	})
}

func TestWithRuntimeLibrariesNoBundle(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("Linux-only")
	}
	runtimeDir := t.TempDir()
	base := []string{"HOME=/x"}
	got := withRuntimeLibraries(base, runtimeDir)
	if countPrefix(got, "LD_LIBRARY_PATH=") != 0 {
		t.Fatalf("should not inject without bundle lib: %v", got)
	}
}

func contains(entry []string, want string) bool {
	for _, e := range entry {
		if e == want {
			return true
		}
	}
	return false
}

func countPrefix(entry []string, prefix string) int {
	n := 0
	for _, e := range entry {
		if strings.HasPrefix(strings.ToUpper(e), strings.ToUpper(prefix)) {
			n++
		}
	}
	return n
}
