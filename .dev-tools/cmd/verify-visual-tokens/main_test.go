package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestVisualTokensSelfRepoAndCLI(t *testing.T) {
	var stdout, stderr bytes.Buffer
	if code := run([]string{"--help"}, &stdout, &stderr); code != 0 {
		t.Fatalf("expected --help exit 0, got %d", code)
	}
	stdout.Reset()
	stderr.Reset()
	if code := run([]string{"--root", "../../..", "--json"}, &stdout, &stderr); code != 0 {
		t.Fatalf("repo itself must pass verify-visual-tokens cleanly (code=%d):\n%s\n%s", code, stdout.String(), stderr.String())
	}
	var rep visualTokensReport
	if err := json.Unmarshal(stdout.Bytes(), &rep); err != nil {
		t.Fatalf("invalid JSON: %v", err)
	}
	if !rep.Passed || rep.ScannedFiles == 0 {
		t.Fatalf("unexpected report: %+v", rep)
	}
}

func TestVisualTokensNegativeProof(t *testing.T) {
	cases := []struct {
		name     string
		rel      string
		code     string
		wantRule string
	}{
		{
			name:     "raw Color hex outside tokens",
			rel:      "lib/features/bad.dart",
			code:     "const c = Color(0xFF123456);\n",
			wantRule: "TOK-01",
		},
		{
			name:     "raw Colors.red outside tokens",
			rel:      "lib/features/bad.dart",
			code:     "const c = Colors.red;\n",
			wantRule: "TOK-01",
		},
		{
			name:     "raw EdgeInsets literal outside tokens",
			rel:      "lib/features/bad.dart",
			code:     "const p = EdgeInsets.all(16);\n",
			wantRule: "TOK-02",
		},
		{
			name:     "raw BorderRadius.circular literal outside tokens",
			rel:      "lib/features/bad.dart",
			code:     "final r = BorderRadius.circular(10);\n",
			wantRule: "TOK-02",
		},
		{
			name:     "raw SizedBox width literal outside tokens",
			rel:      "lib/features/bad.dart",
			code:     "const s = SizedBox(width: 112);\n",
			wantRule: "TOK-02",
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			root := t.TempDir()
			p := filepath.Join(root, filepath.FromSlash(tc.rel))
			if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(p, []byte(tc.code), 0o644); err != nil {
				t.Fatal(err)
			}
			var stdout, stderr bytes.Buffer
			if code := run([]string{"--root", root, "--json"}, &stdout, &stderr); code != 1 {
				t.Fatalf("expected exit 1, got %d: %s", code, stdout.String())
			}
			if !strings.Contains(stdout.String(), tc.wantRule) {
				t.Fatalf("expected %s, got: %s", tc.wantRule, stdout.String())
			}
		})
	}

	// Token definition file itself MUST be allowed to define raw colors and numbers.
	t.Run("allows raw tokens inside lib/app/theme_tokens.dart", func(t *testing.T) {
		root := t.TempDir()
		p := filepath.Join(root, "lib", "app", "theme_tokens.dart")
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte("const c = Color(0xFF3F51B5);\nconst p = EdgeInsets.all(16);\n"), 0o644); err != nil {
			t.Fatal(err)
		}
		var stdout, stderr bytes.Buffer
		if code := run([]string{"--root", root, "--json"}, &stdout, &stderr); code != 0 {
			t.Fatalf("theme_tokens.dart should be exempt, got code=%d: %s", code, stdout.String())
		}
	})
}
