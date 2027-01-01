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

var (
	pathAuthorityFiles = map[string]bool{
		"lib/fast_window/launch_config.dart":    true,
		"lib/fast_window/portable_storage.dart": true,
	}
	rawPathTokenRe = regexp.MustCompile(`['"](?:user-data|window-bounds\.json|single-instance\.json|launch\.local\.json|shared_preferences\.json)['"]`)
)

type pathCentralizationReport struct {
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

	fsFlag := flag.NewFlagSet("verify-path-centralization", flag.ContinueOnError)
	fsFlag.SetOutput(stderr)
	root := fsFlag.String("root", ".", "目标仓库根目录")
	asJSON := fsFlag.Bool("json", false, "以结构化 JSON 输出检查结果")
	fsFlag.Usage = func() {}

	if err := fsFlag.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			if _, werr := fmt.Fprintf(stdout, "用法: verify-path-centralization [--root <DIR>] [--json] [--help]\n\n校验 lib/ 下除路径权威模块外禁止散落手拼核心持久化目录与文件名。\n"); werr != nil {
				return 1
			}
			fsFlag.SetOutput(stdout)
			fsFlag.PrintDefaults()
			return 0
		}
		return 2
	}
	if fsFlag.NArg() > 0 {
		_, _ = fmt.Fprintf(stderr, "[verify-path-centralization] 不支持额外位置参数: %s\n", strings.Join(fsFlag.Args(), " "))
		return 2
	}

	absRoot, err := toolutil.ResolveExistingDir(*root)
	if err != nil {
		_, _ = fmt.Fprintf(stderr, "[verify-path-centralization] %v\n", err)
		return 2
	}

	scanned, findings := auditDartPathCentralization(absRoot)
	if *asJSON {
		return emitPathJSON(scanned, findings, stdout, stderr)
	}
	return emitPathHuman(scanned, findings, stdout, stderr)
}

func auditDartPathCentralization(absRoot string) (int, []toolutil.Finding) {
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
		if d.IsDir() || !strings.HasSuffix(d.Name(), ".dart") {
			return nil
		}
		rel, err := filepath.Rel(absRoot, p)
		if err != nil {
			return err
		}
		relSlash := filepath.ToSlash(rel)
		if pathAuthorityFiles[relSlash] {
			return nil
		}
		scanned++
		raw, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		clean := toolutil.StripJSCommentsPreserveNewlines(strings.ReplaceAll(string(raw), "\r\n", "\n"))
		for _, loc := range rawPathTokenRe.FindAllStringIndex(clean, -1) {
			line := 1 + strings.Count(clean[:loc[0]], "\n")
			findings = append(findings, toolutil.Finding{
				RuleID:  "PATH-01",
				File:    relSlash,
				Line:    line,
				Message: "禁止在路径权威模块外硬拼接受管文件名或数据目录串: " + clean[loc[0]:loc[1]],
				FixHint: "改为引用 LaunchConfig 或 PortableSharedPreferencesStore 的集中路径常量与访问器",
			})
		}
		return nil
	})
	toolutil.SortFindings(findings)
	return scanned, findings
}

func emitPathJSON(scanned int, findings []toolutil.Finding, stdout, stderr io.Writer) int {
	report := pathCentralizationReport{
		Name:         "verify-path-centralization",
		Title:        "路径与文件名函数化归口门禁",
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
		_, _ = fmt.Fprintf(stderr, "[verify-path-centralization] 编码 JSON 失败: %v\n", err)
		return 1
	}
	return exitCode
}

func emitPathHuman(scanned int, findings []toolutil.Finding, stdout, stderr io.Writer) int {
	if len(findings) > 0 {
		for _, f := range findings {
			_, _ = fmt.Fprintf(stderr, "%s\n", f.String())
		}
		_, _ = fmt.Fprintf(stderr, "[verify-path-centralization] FAIL (%d findings)\n", len(findings))
		return 1
	}
	if _, err := fmt.Fprintf(stdout, "[verify-path-centralization] PASS: 已扫描 %d 份 Dart 源码，零散落物理路径字面量\n", scanned); err != nil {
		return 1
	}
	return 0
}
