package runtimes

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"

	"dsh-mygo/internal/version"
)

// A self-contained install ships the runtime beside the executable; it is the
// selection until the store records one of its own.
func TestBundledRuntimeIsSelectedWhenStoreIsEmpty(t *testing.T) {
	root := t.TempDir()
	resources := t.TempDir()
	bundle := filepath.Join(resources, "runtime")
	expected := CurrentExpected()
	files := map[string]string{
		"manifest.json": mustJSON(t, map[string]any{
			"app":             version.App,
			"protocolVersion": version.Protocol,
			"dsh":             version.DSH,
			"node":            "24.21.0",
			"platform":        expected.Platform,
			"arch":            expected.Arch,
		}),
		"mygo-host.mjs": "// entry\n",
		"node/node":     "fake node",
		"node_modules/@deepseek-ai/dsh/package.json": mustJSON(t, map[string]string{"version": version.DSH}),
	}
	for name, body := range files {
		path := filepath.Join(bundle, name)
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
	}

	manager := NewManager(root, resources, version.Repository)
	if err := manager.Load(); err != nil {
		t.Fatal(err)
	}
	selected, ok := manager.Selected()
	if !ok {
		t.Fatal("bundled runtime was not selected")
	}
	if selected.ID != "legacy-bundled" || selected.Dir != bundle {
		t.Fatalf("selected = %+v, want the bundled runtime", selected)
	}
	if _, ok := manager.Find("legacy-bundled"); !ok {
		t.Fatal("bundled runtime is missing from Find")
	}
	if err := manager.Remove("legacy-bundled"); err == nil {
		t.Fatal("bundled runtime was removed")
	}
}

func TestBundledRuntimeDoesNotOverrideAStoredSelection(t *testing.T) {
	root := t.TempDir()
	resources := t.TempDir()
	bundle := filepath.Join(resources, "runtime")
	expected := CurrentExpected()
	if err := os.MkdirAll(filepath.Join(bundle, "node"), 0o755); err != nil {
		t.Fatal(err)
	}
	manifest := mustJSON(t, map[string]any{
		"app": version.App, "protocolVersion": version.Protocol, "dsh": version.DSH,
		"node": "24.21.0", "platform": expected.Platform, "arch": expected.Arch,
	})
	if err := os.WriteFile(filepath.Join(bundle, "manifest.json"), []byte(manifest), 0o644); err != nil {
		t.Fatal(err)
	}
	for name, body := range map[string]string{
		"mygo-host.mjs": "// entry\n",
		"node/node":     "fake node",
		"node_modules/@deepseek-ai/dsh/package.json": mustJSON(t, map[string]string{"version": version.DSH}),
	} {
		path := filepath.Join(bundle, name)
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
	}

	// A stored selection wins over the bundled runtime.
	managedDir := t.TempDir()
	state := mustJSON(t, map[string]any{
		"version":  1,
		"selected": "dsh-installed",
		"runtimes": []map[string]any{{
			"id": "dsh-installed", "kind": "managed", "dir": managedDir,
			"dsh": version.DSH, "hostVersion": version.App,
		}},
	})
	if err := os.MkdirAll(root, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, stateFileName), []byte(state), 0o644); err != nil {
		t.Fatal(err)
	}

	manager := NewManager(root, resources, version.Repository)
	if err := manager.Load(); err != nil {
		t.Fatal(err)
	}
	selected, ok := manager.Selected()
	if !ok || selected.ID != "dsh-installed" {
		t.Fatalf("selected = %+v (%v), want the stored runtime", selected, ok)
	}

	// Picking the bundled runtime replaces the stored selection instead of
	// failing with "not installed".
	if err := manager.Select("legacy-bundled"); err != nil {
		t.Fatal(err)
	}
	selected, ok = manager.Selected()
	if !ok || selected.ID != "legacy-bundled" {
		t.Fatalf("selected = %+v (%v), want the bundled runtime after selecting it", selected, ok)
	}
}

func mustJSON(t *testing.T, value any) string {
	t.Helper()
	data, err := json.Marshal(value)
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}
