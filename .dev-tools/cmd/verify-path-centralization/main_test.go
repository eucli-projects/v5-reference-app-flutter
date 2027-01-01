package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestPathCentralizationSelfRepo(t *testing.T) {
	var stdout, stderr bytes.Buffer
	if code := run([]string{"--help"}, &stdout, &stderr); code != 0 {
		t.Fatalf("expected --help exit 0, got %d", code)
	}
	stdout.Reset()
	stderr.Reset()
	if code := run([]string{"--root", "../../..", "--json"}, &stdout, &stderr); code != 0 {
		t.Fatalf("repo itself must pass verify-path-centralization cleanly (code=%d):\n%s\n%s", code, stdout.String(), stderr.String())
	}
	var rep pathCentralizationReport
	if err := json.Unmarshal(stdout.Bytes(), &rep); err != nil {
		t.Fatalf("invalid JSON: %v", err)
	}
	if !rep.Passed || rep.ScannedFiles == 0 {
		t.Fatalf("unexpected report: %+v", rep)
	}
}

func TestPathCentralizationNegativeProof(t *testing.T) {
	root := t.TempDir()
	bad := filepath.Join(root, "lib", "features", "leak.dart")
	if err := os.MkdirAll(filepath.Dir(bad), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(bad, []byte("const p = 'window-bounds.json';\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	var stdout, stderr bytes.Buffer
	if code := run([]string{"--root", root, "--json"}, &stdout, &stderr); code != 1 {
		t.Fatalf("expected exit 1, got %d", code)
	}
	if !strings.Contains(stdout.String(), "PATH-01") {
		t.Fatalf("expected PATH-01, got: %s", stdout.String())
	}

	// Authority module itself must be exempt.
	root2 := t.TempDir()
	auth := filepath.Join(root2, "lib", "fast_window", "launch_config.dart")
	if err := os.MkdirAll(filepath.Dir(auth), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(auth, []byte("const p = 'user-data';\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	stdout.Reset()
	stderr.Reset()
	if code := run([]string{"--root", root2, "--json"}, &stdout, &stderr); code != 0 {
		t.Fatalf("authority module must pass, got %d: %s", code, stdout.String())
	}
}
