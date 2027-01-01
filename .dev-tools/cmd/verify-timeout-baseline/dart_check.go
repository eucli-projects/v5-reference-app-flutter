package main

import (
	"os"
	"regexp"
	"strings"

	"v5-reference-app-flutter-devtools/common/toolutil"
)

var dartInlineTimeoutRe = regexp.MustCompile(`(?:\.\s*timeout\s*\(|\bFuture\s*\.\s*delayed\s*\(|\bTimer\s*\(|\bconnectionTimeout\s*=\s*)(?:const\s+)?Duration\s*\(`)

func isNonTestDartFile(relSlash, name string) bool {
	lower := strings.ToLower(name)
	if !strings.HasSuffix(lower, ".dart") {
		return false
	}
	if strings.HasSuffix(lower, "_test.dart") {
		return false
	}
	return strings.HasPrefix(relSlash, "lib/")
}

func inspectDartTimeoutAntiPatterns(absPath, relSlash string) []toolutil.Finding {
	raw, err := os.ReadFile(absPath)
	if err != nil {
		return nil
	}
	clean := toolutil.StripJSCommentsPreserveNewlines(strings.ReplaceAll(string(raw), "\r\n", "\n"))
	matches := dartInlineTimeoutRe.FindAllStringIndex(clean, -1)
	if len(matches) == 0 {
		return nil
	}
	findings := make([]toolutil.Finding, 0, len(matches))
	for _, loc := range matches {
		line := 1 + strings.Count(clean[:loc[0]], "\n")
		findings = append(findings, ap01Finding(
			relSlash,
			line,
			"检测到 Dart 内联硬编码超时字面量（直接将 Duration(...) 传入 timeout/Timer/Future.delayed/connectionTimeout）",
			"将超时时长提取为具名常量或外部可配置参数（如 kControlClientTimeout / focusHideDelay）",
		))
	}
	return findings
}
