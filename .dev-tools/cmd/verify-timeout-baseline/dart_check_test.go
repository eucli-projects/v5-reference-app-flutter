package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestDartTimeoutAntiPatternDetection(t *testing.T) {
	t.Run("allows named timeout constant in lib/", func(t *testing.T) {
		root := t.TempDir()
		p := filepath.Join(root, "lib", "net.dart")
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		code := "const kReqTimeout = Duration(seconds: 2);\nFuture<void> run(Future<void> f) => f.timeout(kReqTimeout);\n"
		if err := os.WriteFile(p, []byte(code), 0o644); err != nil {
			t.Fatal(err)
		}
		stats, findings := auditRepoTimeoutBaseline(root)
		if stats.DartFiles != 1 || len(findings) != 0 {
			t.Fatalf("expected 1 dart file & 0 findings, got stats=%+v findings=%+v", stats, findings)
		}
	})

	t.Run("rejects inline Duration literal inside .timeout()", func(t *testing.T) {
		root := t.TempDir()
		p := filepath.Join(root, "lib", "bad.dart")
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		code := "Future<void> run(Future<void> f) => f.timeout(const Duration(seconds: 5));\n"
		if err := os.WriteFile(p, []byte(code), 0o644); err != nil {
			t.Fatal(err)
		}
		_, findings := auditRepoTimeoutBaseline(root)
		if len(findings) != 1 || findings[0].RuleID != "AP-01" {
			t.Fatalf("expected AP-01 finding, got: %+v", findings)
		}
	})
}
