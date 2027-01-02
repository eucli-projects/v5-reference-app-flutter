package main

import (
	"os"
	"path/filepath"
	"strings"

	"v5-reference-app-flutter-devtools/common/toolutil"
)

var (
	requiredDartLanguageFlags = []string{
		"strict-casts",
		"strict-inference",
		"strict-raw-types",
	}
	requiredDartLinterRules = []string{
		"empty_catches",
		"unawaited_futures",
		"avoid_print",
		"cancel_subscriptions",
		"close_sinks",
	}
)

func checkDartLintConfigs(absRoot string, analysisRels []string) ([]CheckedConfig, []toolutil.Finding) {
	if len(analysisRels) == 0 {
		return nil, nil
	}
	var checked []CheckedConfig
	var findings []toolutil.Finding
	for _, rel := range analysisRels {
		checked = append(checked, CheckedConfig{Stack: "dart", File: rel})
		abs := filepath.Join(absRoot, filepath.FromSlash(rel))
		findings = append(findings, checkSingleAnalysisOptions(abs, rel)...)
	}
	return checked, findings
}

func checkSingleAnalysisOptions(absPath, relFile string) []toolutil.Finding {
	raw, err := os.ReadFile(absPath)
	if err != nil {
		return []toolutil.Finding{lint12Finding(relFile, 0, "无法读取 "+relFile+": "+err.Error(), "检查文件可读性")}
	}
	lines := strings.Split(strings.ReplaceAll(string(raw), "\r\n", "\n"), "\n")
	langEnabled := map[string]bool{}
	rulesEnabled := map[string]bool{}
	var findings []toolutil.Finding

	inExclude := false
	excludeIndent := -1

	for idx, line := range lines {
		clean := toolutil.StripYAMLComment(line)
		trimmed := strings.TrimSpace(clean)
		if trimmed == "" {
			continue
		}
		indent := len(line) - len(strings.TrimLeft(line, " "))

		if inExclude && indent <= excludeIndent && !strings.HasPrefix(trimmed, "-") {
			inExclude = false
		}
		if trimmed == "exclude:" {
			inExclude = true
			excludeIndent = indent
			continue
		}
		if inExclude && strings.HasPrefix(trimmed, "-") {
			pat := strings.Trim(strings.TrimSpace(strings.TrimPrefix(trimmed, "-")), `"'`)
			if pat == "lib/**" || pat == "test/**" || pat == "lib" || pat == "test" {
				findings = append(findings, lint12Finding(
					relFile, idx+1,
					"analysis_options.yaml 禁止屏蔽核心源码或测试目录: "+pat,
					"从 analyzer.exclude 中移除 lib/** 与 test/**",
				))
			}
			continue
		}

		k, v, ok := strings.Cut(trimmed, ":")
		if !ok {
			continue
		}
		key := strings.TrimSpace(k)
		val := strings.TrimSpace(v)
		if strings.EqualFold(val, "true") {
			langEnabled[key] = true
			rulesEnabled[key] = true
		}
	}

	var missingLang []string
	for _, flag := range requiredDartLanguageFlags {
		if !langEnabled[flag] {
			missingLang = append(missingLang, flag)
		}
	}
	if len(missingLang) > 0 {
		findings = append(findings, lint12Finding(
			relFile, 0,
			"Dart analyzer.language 缺少严格类型开关: "+strings.Join(missingLang, ", "),
			"在 analysis_options.yaml 的 analyzer.language 下启用 strict-casts、strict-inference 与 strict-raw-types",
		))
	}

	var missingRules []string
	for _, rule := range requiredDartLinterRules {
		if !rulesEnabled[rule] {
			missingRules = append(missingRules, rule)
		}
	}
	if len(missingRules) > 0 {
		findings = append(findings, lint12Finding(
			relFile, 0,
			"Dart linter.rules 缺少关键安全与反偷懒规则: "+strings.Join(missingRules, ", "),
			"在 analysis_options.yaml 的 linter.rules 中补齐上述规则并设为 true",
		))
	}
	return findings
}

func lint12Finding(file string, line int, msg, hint string) toolutil.Finding {
	return toolutil.Finding{
		RuleID:  "LINT-12",
		File:    file,
		Line:    line,
		Message: msg,
		FixHint: hint,
	}
}
