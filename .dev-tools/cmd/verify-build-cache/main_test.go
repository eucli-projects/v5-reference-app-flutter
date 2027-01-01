package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func validWorkflowYAML() string {
	return `name: Sample
jobs:
  build:
    runs-on: windows-latest
    steps:
      - name: Setup Flutter
        id: flutter
        uses: subosito/flutter-action@v2
        with:
          flutter-version: '3.47.6'
          channel: stable
          cache: true
          cache-key: 'flutter-:os:-:channel:-:version:-:arch:-:hash:'
      - name: Setup Go
        id: setup-go
        uses: actions/setup-go@v7
        with:
          go-version: '^1.24.0'
          cache: false
      - name: Configure Go build cache
        shell: pwsh
        run: |
          $goCache = Join-Path $env:RUNNER_TEMP "go-build-cache"
          Add-Content -Path $env:GITHUB_ENV -Value "GOCACHE=$goCache"
      - name: Cache Go build cache
        uses: actions/cache@v5
        with:
          path: ${{ runner.temp }}\go-build-cache
          key: ${{ runner.os }}-go-build-${{ steps.setup-go.outputs.go-version }}-${{ hashFiles('.dev-tools/**/*.go', '.dev-tools/go.mod') }}
          restore-keys: |
            ${{ runner.os }}-go-build-${{ steps.setup-go.outputs.go-version }}-
      - name: Detect MSVC
        id: msvc
        shell: pwsh
        run: |
          Add-Content -Path $env:GITHUB_OUTPUT -Value "fingerprint=vs18-msvc14.52"
      - name: Cache Windows native build
        uses: actions/cache@v5
        with:
          path: |
            build/windows/x64
            windows/flutter/ephemeral/*
            !windows/flutter/ephemeral/.plugin_symlinks
            .dart_tool/flutter_build
          key: ${{ runner.os }}-flutter-win-build-${{ steps.flutter.outputs.VERSION }}-${{ steps.msvc.outputs.fingerprint }}-${{ hashFiles('**/pubspec.lock', 'windows/CMakeLists.txt', 'windows/runner/CMakeLists.txt', 'windows/flutter/CMakeLists.txt', 'windows/flutter/generated_plugins.cmake') }}
`
}

func seedWorkflowPair(t *testing.T, ciContent, releaseContent string) string {
	t.Helper()
	root := t.TempDir()
	wfDir := filepath.Join(root, ".github", "workflows")
	if err := os.MkdirAll(wfDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(wfDir, "ci.yml"), []byte(ciContent), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(wfDir, "release.yml"), []byte(releaseContent), 0o644); err != nil {
		t.Fatal(err)
	}
	return root
}

func TestSelfRepoBuildCacheAndCLIBehavior(t *testing.T) {
	var stdout, stderr bytes.Buffer
	if code := run([]string{"--help"}, &stdout, &stderr); code != 0 {
		t.Fatalf("expected --help exit 0, got %d", code)
	}
	if !strings.Contains(stdout.String(), "verify-build-cache") {
		t.Fatalf("unexpected help output: %s", stdout.String())
	}

	for _, badArgs := range [][]string{{"--unknown"}, {"extra-pos"}, {"--root", filepath.Join(t.TempDir(), "missing")}} {
		stdout.Reset()
		stderr.Reset()
		if code := run(badArgs, &stdout, &stderr); code != 2 {
			t.Fatalf("args %v expected exit 2, got %d", badArgs, code)
		}
	}

	stdout.Reset()
	stderr.Reset()
	if code := run([]string{"--root", "../../.."}, &stdout, &stderr); code != 0 {
		t.Fatalf("repo itself must pass human mode (code=%d): %s %s", code, stdout.String(), stderr.String())
	}
	if !strings.Contains(stdout.String(), "[verify-build-cache] PASS") {
		t.Fatalf("unexpected human PASS output: %s", stdout.String())
	}

	stdout.Reset()
	stderr.Reset()
	if code := run([]string{"--root", "../../..", "--json"}, &stdout, &stderr); code != 0 {
		t.Fatalf("repo itself must pass JSON mode (code=%d):\n%s\n%s", code, stdout.String(), stderr.String())
	}
	var rep buildCacheReport
	if err := json.Unmarshal(stdout.Bytes(), &rep); err != nil {
		t.Fatalf("invalid JSON: %v\n%s", err, stdout.String())
	}
	if !rep.Passed || rep.Status != "passed" || len(rep.Findings) != 0 {
		t.Fatalf("unexpected report: %+v", rep)
	}
}

func TestCommentsDoNotCauseFalsePositivesOrFalseNegatives(t *testing.T) {
	clean := validWorkflowYAML() + "# NOTE: replaced actions/cache@v4 and PUB_CACHE=override\n"
	root := seedWorkflowPair(t, clean, clean)
	var stdout, stderr bytes.Buffer
	if code := run([]string{"--root", root, "--json"}, &stdout, &stderr); code != 0 {
		t.Fatalf("comments should not trigger false positives (code=%d): %s", code, stdout.String())
	}

	commentedOut := strings.ReplaceAll(
		validWorkflowYAML(),
		"!windows/flutter/ephemeral/.plugin_symlinks",
		"# !windows/flutter/ephemeral/.plugin_symlinks",
	)
	root2 := seedWorkflowPair(t, commentedOut, commentedOut)
	stdout.Reset()
	stderr.Reset()
	if code := run([]string{"--root", root2, "--json"}, &stdout, &stderr); code != 1 {
		t.Fatalf("commented-out exclusion must fail CACHE-03, got %d", code)
	}
}

func TestNegativeProofBuildCacheRules(t *testing.T) {
	cases := []struct {
		name      string
		wantRule  string
		ciMutate  func(string) string
		relMutate func(string) string
		extraFile map[string]string
	}{
		{
			name:     "mismatch between ci and release windows cache path order",
			wantRule: "CACHE-01",
			relMutate: func(s string) string {
				return strings.ReplaceAll(
					s,
					"build/windows/x64\n            windows/flutter/ephemeral/*",
					"windows/flutter/ephemeral/*\n            build/windows/x64",
				)
			},
		},
		{
			name:     "mismatch between ci and release flutter version",
			wantRule: "CACHE-01",
			relMutate: func(s string) string {
				return strings.ReplaceAll(s, "flutter-version: '3.47.6'", "flutter-version: '3.47.5'")
			},
		},
		{
			name:     "mismatch between ci and release flutter channel",
			wantRule: "CACHE-01",
			relMutate: func(s string) string {
				return strings.ReplaceAll(s, "channel: stable", "channel: beta")
			},
		},
		{
			name:     "mismatch between ci and release go-version",
			wantRule: "CACHE-01",
			relMutate: func(s string) string {
				return strings.ReplaceAll(s, "go-version: '^1.24.0'", "go-version: '1.25.0'")
			},
		},
		{
			name:     "flutter pub-cache disabled",
			wantRule: "CACHE-01",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "cache: true", "cache: true\n          pub-cache: false")
			},
		},
		{
			name:     "job name embedded in cache key",
			wantRule: "CACHE-02",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "-go-build-", "-${{ github.job }}-go-build-")
			},
		},
		{
			name:     "workflow name embedded in cache key",
			wantRule: "CACHE-02",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "-flutter-win-build-", "-${{ github.workflow }}-flutter-win-build-")
			},
		},
		{
			name:     "missing flutter step id",
			wantRule: "CACHE-03",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "        id: flutter\n", "")
			},
		},
		{
			name:     "missing setup-go step id",
			wantRule: "CACHE-03",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "        id: setup-go\n", "")
			},
		},
		{
			name:     "missing msvc step id",
			wantRule: "CACHE-03",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "        id: msvc\n", "")
			},
		},
		{
			name:     "missing GOCACHE export to GITHUB_ENV",
			wantRule: "CACHE-03",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "GOCACHE=$goCache", "FOO=$goCache")
			},
		},
		{
			name:     "bare windows/flutter/ephemeral breaks exclusion",
			wantRule: "CACHE-03",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "windows/flutter/ephemeral/*", "windows/flutter/ephemeral")
			},
		},
		{
			name:     "reversed ephemeral exclusion before wildcard breaks glob",
			wantRule: "CACHE-03",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(
					s,
					"windows/flutter/ephemeral/*\n            !windows/flutter/ephemeral/.plugin_symlinks",
					"!windows/flutter/ephemeral/.plugin_symlinks\n            windows/flutter/ephemeral/*",
				)
			},
		},
		{
			name:     "missing .dart_tool/flutter_build in windows cache paths",
			wantRule: "CACHE-03",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "            .dart_tool/flutter_build\n", "")
			},
		},
		{
			name:     "missing generated_plugins.cmake in windows cache key",
			wantRule: "CACHE-03",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, ", 'windows/flutter/generated_plugins.cmake'", "")
			},
		},
		{
			name:     "missing MSVC toolchain fingerprint in windows cache key",
			wantRule: "CACHE-03",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "-${{ steps.msvc.outputs.fingerprint }}", "")
			},
		},
		{
			name:     "root-only pubspec.lock misses nested pubspec.lock",
			wantRule: "CACHE-03",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "'**/pubspec.lock'", "'pubspec.lock'")
			},
		},
		{
			name:     "hardcoded go version in go cache key",
			wantRule: "CACHE-03",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "${{ steps.setup-go.outputs.go-version }}", "1.24")
			},
		},
		{
			name:     "deprecated actions/cache/restore@v4 in extra workflow",
			wantRule: "CACHE-04",
			extraFile: map[string]string{
				"extra.yml": "name: Extra\njobs:\n  x:\n    steps:\n      - uses: actions/cache/restore@v4\n",
			},
		},
		{
			name:     "job-level env referencing runner.temp",
			wantRule: "CACHE-04",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "runs-on: windows-latest\n", "runs-on: windows-latest\n    env:\n      FOO: ${{ runner.temp }}\\x\n")
			},
		},
		{
			name:     "unquoted trailing colon cache-key",
			wantRule: "CACHE-04",
			ciMutate: func(s string) string {
				return strings.ReplaceAll(s, "'flutter-:os:-:channel:-:version:-:arch:-:hash:'", "flutter-:os:-:channel:-:version:-:arch:-:hash:")
			},
		},
		{
			name:     "custom PUB_CACHE override in YAML env",
			wantRule: "CACHE-05",
			ciMutate: func(s string) string {
				return s + "        env:\n          PUB_CACHE: foo\n"
			},
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			ci := validWorkflowYAML()
			rel := validWorkflowYAML()
			if tc.ciMutate != nil {
				ci = tc.ciMutate(ci)
			}
			if tc.relMutate != nil {
				rel = tc.relMutate(rel)
			}
			root := seedWorkflowPair(t, ci, rel)
			for name, body := range tc.extraFile {
				if err := os.WriteFile(filepath.Join(root, ".github", "workflows", name), []byte(body), 0o644); err != nil {
					t.Fatal(err)
				}
			}

			var stdout, stderr bytes.Buffer
			code := run([]string{"--root", root, "--json"}, &stdout, &stderr)
			if code != 1 {
				t.Fatalf("expected exit 1 for %s, got %d\n%s", tc.wantRule, code, stdout.String())
			}
			var rep buildCacheReport
			if err := json.Unmarshal(stdout.Bytes(), &rep); err != nil {
				t.Fatalf("invalid JSON: %v", err)
			}
			found := false
			for _, f := range rep.Findings {
				if f.RuleID == tc.wantRule {
					found = true
					break
				}
			}
			if !found {
				t.Fatalf("expected rule %s in findings, got: %+v", tc.wantRule, rep.Findings)
			}

			stdout.Reset()
			stderr.Reset()
			if hcode := run([]string{"--root", root}, &stdout, &stderr); hcode != 1 || !strings.Contains(stderr.String(), tc.wantRule) {
				t.Fatalf("expected human FAIL with %s, got code=%d stderr=%s", tc.wantRule, hcode, stderr.String())
			}
		})
	}
}

func TestMissingWorkflowFailsCache01(t *testing.T) {
	root := t.TempDir()
	var stdout, stderr bytes.Buffer
	if code := run([]string{"--root", root, "--json"}, &stdout, &stderr); code != 1 {
		t.Fatalf("expected exit 1 when workflows missing, got %d", code)
	}
	if !strings.Contains(stdout.String(), "CACHE-01") {
		t.Fatalf("expected CACHE-01 finding, got: %s", stdout.String())
	}
}
