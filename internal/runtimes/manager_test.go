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
	if err := os.WriteFile(filepath.Join(managedDir, "manifest.json"), []byte(mustJSON(t, map[string]any{
		"dsh": version.DSH, "hostVersion": version.App, "protocolVersion": version.Protocol,
		"platform": expected.Platform, "arch": expected.Arch,
	})), 0o644); err != nil {
		t.Fatal(err)
	}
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

// An install over an older one inherits its store. Entries this build cannot
// launch must go, and the selection must fall back to the bundled runtime, or
// the app keeps reading the previous runtime after an upgrade.
func TestLoadDropsRuntimesFromAnOlderInstall(t *testing.T) {
	root := t.TempDir()
	resources := t.TempDir()
	writeBundledRuntime(t, filepath.Join(resources, "runtime"))
	oldCommand := filepath.Join(t.TempDir(), "old-runtime", "cli", "bin", "dsh.cmd")
	writeState(t, root, map[string]any{
		"version":  1,
		"selected": "external-1e354ffae328",
		"runtimes": []map[string]any{{
			"id": "external-1e354ffae328", "kind": "external",
			"command": oldCommand, "nodePath": oldCommand,
			"dsh": "0.2.2-rc.5", "node": "24.21.0", "hostVersion": "0.1.2",
		}},
	})

	manager := NewManager(root, resources, version.Repository)
	if err := manager.Load(); err != nil {
		t.Fatal(err)
	}
	if _, ok := manager.Find("external-1e354ffae328"); ok {
		t.Fatal("a runtime from the previous install survived the load")
	}
	selected, ok := manager.Selected()
	if !ok || selected.ID != "legacy-bundled" {
		t.Fatalf("selected = %+v (%v), want the bundled runtime after pruning", selected, ok)
	}
	stored := readState(t, root)
	if len(stored.Runtimes) != 0 || stored.Selected != "" {
		t.Fatalf("state = %+v, want the stale entry and selection removed from disk", stored)
	}
}

func TestLoadKeepsACompatibleExternalRuntime(t *testing.T) {
	root := t.TempDir()
	command := filepath.Join(t.TempDir(), "dsh.cmd")
	if err := os.WriteFile(command, []byte("@echo off\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	writeState(t, root, map[string]any{
		"version":  1,
		"selected": "external-abcdef123456",
		"runtimes": []map[string]any{{
			"id": "external-abcdef123456", "kind": "external",
			"command": command, "nodePath": command,
			"dsh": version.DSH, "node": "24.24.0", "hostVersion": version.App,
		}},
	})

	manager := NewManager(root, t.TempDir(), version.Repository)
	if err := manager.Load(); err != nil {
		t.Fatal(err)
	}
	selected, ok := manager.Selected()
	if !ok || selected.ID != "external-abcdef123456" {
		t.Fatalf("selected = %+v (%v), want the compatible external runtime", selected, ok)
	}
}

func TestLoadDropsAManagedRuntimeWhoseFilesAreGone(t *testing.T) {
	root := t.TempDir()
	gone := filepath.Join(root, "dsh-removed")
	if err := os.MkdirAll(gone, 0o755); err != nil {
		t.Fatal(err)
	}
	writeState(t, root, map[string]any{
		"version": 1,
		"runtimes": []map[string]any{{
			"id": "dsh-removed", "kind": "managed",
			"dir": gone, "dsh": version.DSH, "hostVersion": version.App,
		}},
	})

	manager := NewManager(root, t.TempDir(), version.Repository)
	if err := manager.Load(); err != nil {
		t.Fatal(err)
	}
	if _, ok := manager.Find("dsh-removed"); ok {
		t.Fatal("a managed runtime with no files on disk survived the load")
	}
	if len(readState(t, root).Runtimes) != 0 {
		t.Fatal("the stale managed runtime is still in the store")
	}
	if _, err := os.Stat(gone); !os.IsNotExist(err) {
		t.Fatal("the dead managed runtime was left on disk")
	}
}

func TestLoadKeepsManagedFilesOutsideTheStoreRoot(t *testing.T) {
	root := t.TempDir()
	outside := filepath.Join(t.TempDir(), "dsh-elsewhere")
	if err := os.MkdirAll(outside, 0o755); err != nil {
		t.Fatal(err)
	}
	writeState(t, root, map[string]any{
		"version": 1,
		"runtimes": []map[string]any{{
			"id": "dsh-outside", "kind": "managed",
			"dir": outside, "dsh": version.DSH, "hostVersion": "0.1.2",
		}},
	})

	manager := NewManager(root, t.TempDir(), version.Repository)
	if err := manager.Load(); err != nil {
		t.Fatal(err)
	}
	if len(readState(t, root).Runtimes) != 0 {
		t.Fatal("the incompatible managed runtime is still in the store")
	}
	if _, err := os.Stat(outside); err != nil {
		t.Fatal("a directory outside the store root was deleted")
	}
}

func writeState(t *testing.T, root string, value map[string]any) {
	t.Helper()
	if err := os.MkdirAll(root, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, stateFileName), []byte(mustJSON(t, value)), 0o644); err != nil {
		t.Fatal(err)
	}
}

func readState(t *testing.T, root string) state {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(root, stateFileName))
	if err != nil {
		t.Fatal(err)
	}
	var stored state
	if err := json.Unmarshal(data, &stored); err != nil {
		t.Fatal(err)
	}
	return stored
}

func writeBundledRuntime(t *testing.T, dir string) {
	t.Helper()
	expected := CurrentExpected()
	files := map[string]string{
		"manifest.json": mustJSON(t, map[string]any{
			"app": version.App, "protocolVersion": version.Protocol, "dsh": version.DSH,
			"node": "24.24.0", "platform": expected.Platform, "arch": expected.Arch,
		}),
		"mygo-host.mjs": "// entry\n",
		"node/node":     "fake node",
		"node_modules/@deepseek-ai/dsh/package.json": mustJSON(t, map[string]string{"version": version.DSH}),
	}
	for name, body := range files {
		path := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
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
