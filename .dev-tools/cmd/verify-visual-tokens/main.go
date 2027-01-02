package main

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"v5-reference-app-flutter-devtools/common/toolutil"
)

const tokenSourceFile = "lib/app/theme_tokens.dart"

var (
	rawColorCallRe   = regexp.MustCompile(`\bColor\s*\(\s*0[xX][0-9a-fA-F]+\s*\)|\bColor\s*\.\s*from(?:ARGB|RGBO)\s*\(|\bColors\s*\.\s*[A-Za-z_][A-Za-z0-9_]*\b`)
	rawSpacingCallRe = regexp.MustCompile(`\b(?:EdgeInsets(?:Directional)?\s*\.\s*(?:all|symmetric|only|fromLTRB|fromSTEB)|BorderRadius\s*\.\s*circular)\s*\([^)]*[0-9]+(?:\.[0-9]+)?`)
	rawSizedBoxNumRe = regexp.MustCompile(`\bSizedBox\s*\([^)]*\b(?:width|height)\s*:\s*[0-9]+(?:\.[0-9]+)?`)
)

type visualTokensReport struct {
	Name         string             `json:"name"`
	Title        string             `json:"title"`
	Status       string             `json:"status"`
	Passed       bool               `json:"passed"`
	ScannedFiles int                `json:"scannedFiles"`
	Findings     []toolutil.Finding `json:"findings,omitempty"`
}

func main() {
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr))
}

func run(args []string, stdout, stderr io.Writer) int {
	if stdout == nil {
		stdout = io.Discard
	}
	if stderr == nil {
		stderr = io.Discard
	}

	fsFlag := flag.NewFlagSet("verify-visual-tokens", flag.ContinueOnError)
	fsFlag.SetOutput(stderr)
	root := fsFlag.String("root", ".", "目标仓库根目录")
	asJSON := fsFlag.Bool("json", false, "以结构化 JSON 输出检查结果")
	fsFlag.Usage = func() {}

	if err := fsFlag.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			if _, werr := fmt.Fprintf(stdout, "用法: verify-visual-tokens [--root <DIR>] [--json] [--help]\n\n校验 lib/ 下全部 Dart 源码（除 lib/app/theme_tokens.dart）禁止裸写色号与固定间距/圆角字面量。\n"); werr != nil {
				return 1
			}
			fsFlag.SetOutput(stdout)
			fsFlag.PrintDefaults()
			return 0
		}
		return 2
	}
	if fsFlag.NArg() > 0 {
		_, _ = fmt.Fprintf(stderr, "[verify-visual-tokens] 不支持额外位置参数: %s\n", strings.Join(fsFlag.Args(), " "))
		return 2
	}

	absRoot, err := toolutil.ResolveExistingDir(*root)
	if err != nil {
		_, _ = fmt.Fprintf(stderr, "[verify-visual-tokens] %v\n", err)
		return 2
	}

	scanned, findings := auditDartVisualTokens(absRoot)
	if *asJSON {
		return emitReportJSON(scanned, findings, stdout, stderr)
	}
	return emitReportHuman(scanned, findings, stdout, stderr)
}

func auditDartVisualTokens(absRoot string) (int, []toolutil.Finding) {
	libDir := filepath.Join(absRoot, "lib")
	if _, err := os.Stat(libDir); err != nil {
		return 0, nil
	}
	scanned := 0
	var findings []toolutil.Finding

	_ = filepath.WalkDir(libDir, func(p string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		if d.IsDir() {
			return nil
		}
		if !strings.HasSuffix(d.Name(), ".dart") {
			return nil
		}
		rel, err := filepath.Rel(absRoot, p)
		if err != nil {
			return err
		}
		relSlash := filepath.ToSlash(rel)
		if relSlash == tokenSourceFile {
			return nil
		}
		scanned++
		raw, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		findings = append(findings, inspectDartTokens(relSlash, string(raw))...)
		return nil
	})
	toolutil.SortFindings(findings)
	return scanned, findings
}

func inspectDartTokens(relSlash, src string) []toolutil.Finding {
	clean := toolutil.StripJSCommentsPreserveNewlines(strings.ReplaceAll(src, "\r\n", "\n"))
	var findings []toolutil.Finding

	for _, loc := range rawColorCallRe.FindAllStringIndex(clean, -1) {
		line := 1 + strings.Count(clean[:loc[0]], "\n")
		findings = append(findings, toolutil.Finding{
			RuleID:  "TOK-01",
			File:    relSlash,
			Line:    line,
			Message: "禁止在令牌定义文件外裸写硬编码色号或 Colors.*: " + strings.TrimSpace(clean[loc[0]:loc[1]]),
			FixHint: "改为从 Theme.of(context).colorScheme 或 lib/app/theme_tokens.dart 读取语义色",
		})
	}

	for _, re := range []*regexp.Regexp{rawSpacingCallRe, rawSizedBoxNumRe} {
		for _, loc := range re.FindAllStringIndex(clean, -1) {
			line := 1 + strings.Count(clean[:loc[0]], "\n")
			findings = append(findings, toolutil.Finding{
				RuleID:  "TOK-02",
				File:    relSlash,
				Line:    line,
				Message: "禁止在令牌定义文件外裸写固定间距/圆角/尺寸字面量",
				FixHint: "改为引用 lib/app/theme_tokens.dart 中的 AppSpacing / AppRadii / AppLayout 设计令牌",
			})
		}
	}
	return findings
}

func emitReportJSON(scanned int, findings []toolutil.Finding, stdout, stderr io.Writer) int {
	report := visualTokensReport{
		Name:         "verify-visual-tokens",
		Title:        "视觉色号与间距设计令牌化门禁",
		Status:       "passed",
		Passed:       len(findings) == 0,
		ScannedFiles: scanned,
		Findings:     findings,
	}
	exitCode := 0
	if len(findings) > 0 {
		report.Status = "failed"
		exitCode = 1
	}
	enc := json.NewEncoder(stdout)
	enc.SetIndent("", "  ")
	enc.SetEscapeHTML(false)
	if err := enc.Encode(report); err != nil {
		_, _ = fmt.Fprintf(stderr, "[verify-visual-tokens] 编码 JSON 失败: %v\n", err)
		return 1
	}
	return exitCode
}

func emitReportHuman(scanned int, findings []toolutil.Finding, stdout, stderr io.Writer) int {
	if len(findings) > 0 {
		for _, f := range findings {
			_, _ = fmt.Fprintf(stderr, "%s\n", f.String())
		}
		_, _ = fmt.Fprintf(stderr, "[verify-visual-tokens] FAIL (%d findings)\n", len(findings))
		return 1
	}
	if _, err := fmt.Fprintf(stdout, "[verify-visual-tokens] PASS: 已扫描 %d 份 Dart 源码，零裸写色号与间距字面量\n", scanned); err != nil {
		return 1
	}
	return 0
}
