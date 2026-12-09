package wailshell

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"dsh-mygo/internal/host"
)

func TestWithPathPrefixPrependsWithoutMutating(t *testing.T) {
	orig := host.Config{Env: []string{"HOME=/home/u", "PATH=/usr/bin:/bin"}}
	got := withPathPrefix(orig, "/cache/pnpm-bin")
	if len(got.Env) != 2 {
		t.Fatalf("env len = %d, want 2", len(got.Env))
	}
	want := "/cache/pnpm-bin" + string(os.PathListSeparator) + "/usr/bin:/bin"
	if got.Env[1] != "PATH="+want {
		t.Errorf("PATH = %q, want %q", got.Env[1], "PATH="+want)
	}
	if orig.Env[1] != "PATH=/usr/bin:/bin" {
		t.Errorf("input env mutated: %q", orig.Env[1])
	}
}

func TestWithPathPrefixAppendsMissingPath(t *testing.T) {
	got := withPathPrefix(host.Config{Env: []string{"HOME=/home/u"}}, "/cache/pnpm-bin")
	if len(got.Env) != 2 || got.Env[1] != "PATH=/cache/pnpm-bin" {
		t.Fatalf("env = %q", got.Env)
	}
}

func TestWritePnpmShim(t *testing.T) {
	dir := t.TempDir()
	got, err := writePnpmShim(dir, "/opt/dsh/runtime/node/node", "/opt/dsh/pnpm/bin/pnpm.cjs")
	if err != nil {
		t.Fatal(err)
	}
	if got != dir {
		t.Fatalf("dir = %q, want %q", got, dir)
	}
	info, err := os.Stat(filepath.Join(dir, "pnpm"))
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm()&0o111 == 0 {
		t.Errorf("shim is not executable: %v", info.Mode())
	}
	body, err := os.ReadFile(filepath.Join(dir, "pnpm"))
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"/opt/dsh/runtime/node/node", "/opt/dsh/pnpm/bin/pnpm.cjs", `"$@"`} {
		if !strings.Contains(string(body), want) {
			t.Errorf("shim missing %q:\n%s", want, body)
		}
	}
	if _, err := writePnpmShim(dir, "node", "/x/pnpm.cjs"); err != nil {
		t.Fatalf("rewrite: %v", err)
	}
	body, err = os.ReadFile(filepath.Join(dir, "pnpm"))
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(body), `exec "node"`) {
		t.Errorf("relative node should fall back to PATH:\n%s", body)
	}
}
