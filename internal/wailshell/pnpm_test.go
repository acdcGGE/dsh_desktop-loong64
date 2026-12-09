package wailshell

import (
	"os"
	"path/filepath"
	"runtime"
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

// Windows spells the variable "Path", so the prefix has to land on that entry
// instead of appending a second PATH that nothing reads.
func TestWithPathPrefixKeepsTheOriginalSpelling(t *testing.T) {
	orig := host.Config{Env: []string{"Path=C:\\Windows", "HOME=x"}}
	got := withPathPrefix(orig, `C:\cache\pnpm-bin`)
	want := `Path=C:\cache\pnpm-bin` + string(os.PathListSeparator) + `C:\Windows`
	if runtime.GOOS == "windows" {
		if got.Env[0] != want {
			t.Errorf("Path = %q, want %q", got.Env[0], want)
		}
		if len(got.Env) != 2 {
			t.Errorf("env = %q, want the lowercase entry untouched", got.Env)
		}
		return
	}
	// Unix stays case-sensitive: "Path" is not PATH there.
	if len(got.Env) != 3 || got.Env[2] != `PATH=C:\cache\pnpm-bin` {
		t.Errorf("env = %q", got.Env)
	}
}

func TestWritePnpmShim(t *testing.T) {
	dir := t.TempDir()
	node := filepath.Join(dir, "node")
	entry := filepath.Join(dir, "pnpm.cjs")
	got, err := writePnpmShim(dir, node, entry)
	if err != nil {
		t.Fatal(err)
	}
	if got != dir {
		t.Fatalf("dir = %q, want %q", got, dir)
	}
	file := filepath.Join(dir, pnpmShimName())
	info, err := os.Stat(file)
	if err != nil {
		t.Fatal(err)
	}
	if runtime.GOOS != "windows" && info.Mode().Perm()&0o111 == 0 {
		t.Errorf("shim is not executable: %v", info.Mode())
	}
	body, err := os.ReadFile(file)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(body), "pnpm.cjs") {
		t.Errorf("shim does not name the entry:\n%s", body)
	}
	if runtime.GOOS == "windows" {
		for _, want := range []string{"@echo off", "%*"} {
			if !strings.Contains(string(body), want) {
				t.Errorf("batch shim missing %q:\n%s", want, body)
			}
		}
		if strings.Contains(string(body), "\\\\") {
			t.Errorf("batch shim over-escaped the path:\n%s", body)
		}
	} else {
		for _, want := range []string{"#!/bin/sh", `"$@"`} {
			if !strings.Contains(string(body), want) {
				t.Errorf("shim missing %q:\n%s", want, body)
			}
		}
	}
	if _, err := writePnpmShim(dir, "node", entry); err != nil {
		t.Fatalf("rewrite: %v", err)
	}
	body, err = os.ReadFile(file)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(body), `"node"`) {
		t.Errorf("relative node should fall back to PATH:\n%s", body)
	}
}
