package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestDartAnalysisOptionsBaseline(t *testing.T) {
	valid := `include: package:flutter_lints/flutter.yaml
analyzer:
  exclude:
    - build/**
  language:
    strict-casts: true
    strict-inference: true
    strict-raw-types: true
linter:
  rules:
    avoid_print: true
    cancel_subscriptions: true
    close_sinks: true
    empty_catches: true
    unawaited_futures: true
`
	t.Run("passes valid strict analysis_options.yaml", func(t *testing.T) {
		root := t.TempDir()
		if err := os.WriteFile(filepath.Join(root, "analysis_options.yaml"), []byte(valid), 0o644); err != nil {
			t.Fatal(err)
		}
		checked, findings := auditRepoLintBaseline(root)
		if len(checked) != 1 || checked[0].Stack != "dart" || len(findings) != 0 {
			t.Fatalf("expected 1 dart checked & 0 findings, got checked=%+v findings=%+v", checked, findings)
		}
	})

	t.Run("rejects missing strict-casts", func(t *testing.T) {
		root := t.TempDir()
		bad := strings.ReplaceAll(valid, "strict-casts: true", "strict-casts: false")
		if err := os.WriteFile(filepath.Join(root, "analysis_options.yaml"), []byte(bad), 0o644); err != nil {
			t.Fatal(err)
		}
		_, findings := auditRepoLintBaseline(root)
		if len(findings) == 0 || findings[0].RuleID != "LINT-12" {
			t.Fatalf("expected LINT-12 finding, got: %+v", findings)
		}
	})

	t.Run("rejects excluding lib/**", func(t *testing.T) {
		root := t.TempDir()
		bad := strings.ReplaceAll(valid, "- build/**", "- build/**\n    - lib/**")
		if err := os.WriteFile(filepath.Join(root, "analysis_options.yaml"), []byte(bad), 0o644); err != nil {
			t.Fatal(err)
		}
		_, findings := auditRepoLintBaseline(root)
		if len(findings) == 0 || findings[0].RuleID != "LINT-12" {
			t.Fatalf("expected LINT-12 finding for lib/** exclude, got: %+v", findings)
		}
	})
}
