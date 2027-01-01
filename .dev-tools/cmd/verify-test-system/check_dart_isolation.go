package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"v5-reference-app-flutter-devtools/common/toolutil"
)

var dartImportLineRe = regexp.MustCompile(`(?m)^\s*import\s+['"]([^'"]+)['"]`)

// checkDartLayerIsolation enforces that lib/fast_window/ remains a pure,
// business-agnostic desktop shell layer with zero imports from lib/app/ or lib/features/.
func checkDartLayerIsolation(absRoot string) []toolutil.Finding {
	fwDir := filepath.Join(absRoot, "lib", "fast_window")
	if _, err := os.Stat(fwDir); err != nil {
		return nil
	}
	var findings []toolutil.Finding
	_ = filepath.WalkDir(fwDir, func(p string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil || d.IsDir() || !strings.HasSuffix(d.Name(), ".dart") {
			return walkErr
		}
		rel, err := filepath.Rel(absRoot, p)
		if err != nil {
			return err
		}
		relSlash := filepath.ToSlash(rel)
		raw, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		text := strings.ReplaceAll(string(raw), "\r\n", "\n")
		for _, m := range dartImportLineRe.FindAllStringSubmatchIndex(text, -1) {
			imp := text[m[2]:m[3]]
			if strings.Contains(imp, "/app/") || strings.Contains(imp, "/features/") ||
				strings.HasPrefix(imp, "../app/") || strings.HasPrefix(imp, "../features/") {
				line := 1 + strings.Count(text[:m[0]], "\n")
				findings = append(findings, toolutil.Finding{
					RuleID:  "ISO-04",
					File:    relSlash,
					Line:    line,
					Message: "lib/fast_window/ 通用桌面壳层禁止反向导入上层业务或界面模块: " + imp,
					FixHint: "将共享身份与回调从上层注入 lib/fast_window/，保持桌面壳层单向解耦",
				})
			}
		}
		return nil
	})
	return findings
}
