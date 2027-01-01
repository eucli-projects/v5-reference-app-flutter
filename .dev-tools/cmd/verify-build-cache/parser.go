package main

import (
	"regexp"
	"strings"

	"v5-reference-app-flutter-devtools/common/toolutil"
)

var (
	legacyCacheActionRe   = regexp.MustCompile(`actions/cache(?:/(?:restore|save))?@v[1-4]\b`)
	unquotedTrailingKeyRe = regexp.MustCompile(`^\s*(?:cache-key|pub-cache-key):\s*[^'"\r\n]*:\s*$`)
	pubCacheOverrideRe    = regexp.MustCompile(`(?:^|[\s"'$])PUB_CACHE\s*(?:=|:)`)
)

type cacheStepSpec struct {
	uses        string
	key         string
	paths       []string
	restoreKeys []string
}

type workflowCacheSpec struct {
	relPath                   string
	flutterStepID             string
	flutterVersion            string
	flutterChannel            string
	flutterCacheEnabled       bool
	flutterPubCacheDisabled   bool
	flutterCacheKey           string
	flutterPubCacheKey        string
	setupGoFound              bool
	setupGoStepID             string
	setupGoVersion            string
	setupGoCacheDisabled      bool
	hasGoCacheEnvExport       bool
	msvcStepID                string
	goCache                   cacheStepSpec
	winBuildCache             cacheStepSpec
	hasLegacyCacheAction      bool
	hasInvalidScopeRunnerEnv  bool
	hasUnquotedTrailingKey    bool
	hasCustomPubCacheOverride bool
	hasFlutterAction          bool
	goCacheFound              bool
	winBuildCacheFound        bool
}

func parseWorkflowCacheSpec(relPath, rawContent string) workflowCacheSpec {
	lines := strings.Split(strings.ReplaceAll(rawContent, "\r\n", "\n"), "\n")
	stripped := make([]string, len(lines))
	for i, raw := range lines {
		stripped[i] = stripTrailingCommentPreservingIndent(raw)
	}

	spec := workflowCacheSpec{
		relPath:                  relPath,
		hasInvalidScopeRunnerEnv: detectDisallowedRunnerEnv(stripped),
	}

	for _, line := range stripped {
		if legacyCacheActionRe.MatchString(line) {
			spec.hasLegacyCacheAction = true
		}
		if unquotedTrailingKeyRe.MatchString(line) {
			spec.hasUnquotedTrailingKey = true
		}
		if strings.Contains(line, "subosito/flutter-action") {
			spec.hasFlutterAction = true
		}
		if pubCacheOverrideRe.MatchString(line) {
			spec.hasCustomPubCacheOverride = true
		}
	}

	for _, step := range extractStepsWithProps(stripped) {
		applyStepToSpec(&spec, step)
	}
	return spec
}

func stripTrailingCommentPreservingIndent(line string) string {
	trimmed := strings.TrimLeft(line, " \t")
	indent := line[:len(line)-len(trimmed)]
	return indent + toolutil.StripYAMLComment(trimmed)
}

// detectDisallowedRunnerEnv flags runner.* expressions inside top-level or job-level env: blocks.
func detectDisallowedRunnerEnv(strippedLines []string) bool {
	inEnvBlock := false
	envIndent := -1
	for _, line := range strippedLines {
		trimmed := strings.TrimSpace(line)
		if trimmed == "" {
			continue
		}
		indent := leadingSpaces(line)
		if inEnvBlock {
			if indent <= envIndent {
				inEnvBlock = false
			} else if strings.Contains(trimmed, "runner.") && strings.Contains(trimmed, "${{") {
				return true
			}
		}
		// Top-level env (indent 0) or job-level env (indent 4); step-level env is deeper (>= 8).
		if trimmed == "env:" && indent <= 4 {
			inEnvBlock = true
			envIndent = indent
		}
	}
	return false
}

type parsedStep struct {
	id   string
	uses string
	run  []string
	with map[string][]string
}

type stepParserState struct {
	steps           []parsedStep
	current         *parsedStep
	stepIndent      int
	inWith          bool
	withIndent      int
	inRun           bool
	runIndent       int
	activeKey       string
	activeKeyIndent int
}

func (s *stepParserState) flush() {
	if s.current != nil {
		s.steps = append(s.steps, *s.current)
		s.current = nil
	}
	s.inWith = false
	s.inRun = false
	s.activeKey = ""
}

func (s *stepParserState) feed(line string) {
	trimmed := strings.TrimSpace(line)
	if trimmed == "" {
		return
	}
	indent := leadingSpaces(line)

	if strings.HasPrefix(trimmed, "- ") && (s.current == nil || indent <= s.stepIndent) {
		s.flush()
		s.current = &parsedStep{with: map[string][]string{}}
		s.stepIndent = indent
		s.parseField(strings.TrimSpace(strings.TrimPrefix(trimmed, "- ")), indent)
		return
	}
	if s.current == nil {
		return
	}
	if indent <= s.stepIndent {
		s.flush()
		return
	}
	if s.inRun && indent > s.runIndent {
		s.current.run = append(s.current.run, trimmed)
		return
	}
	s.inRun = false

	if s.inWith && indent <= s.withIndent {
		s.inWith = false
		s.activeKey = ""
	}
	if s.inWith {
		s.activeKey, s.activeKeyIndent = parseWithLine(s.current, trimmed, indent, s.activeKey, s.activeKeyIndent)
		return
	}
	if trimmed == "with:" {
		s.inWith = true
		s.withIndent = indent
		s.activeKey = ""
		return
	}
	s.parseField(trimmed, indent)
}

func (s *stepParserState) parseField(trimmed string, indent int) {
	switch {
	case strings.HasPrefix(trimmed, "id:"):
		s.current.id = unquoteYAMLValue(strings.TrimPrefix(trimmed, "id:"))
	case strings.HasPrefix(trimmed, "uses:"):
		s.current.uses = unquoteYAMLValue(strings.TrimPrefix(trimmed, "uses:"))
	case strings.HasPrefix(trimmed, "run:"):
		rest := strings.TrimSpace(strings.TrimPrefix(trimmed, "run:"))
		if rest == "|" || rest == "|-" || rest == ">" || rest == ">-" || rest == "" {
			s.inRun = true
			s.runIndent = indent
		} else {
			s.current.run = append(s.current.run, rest)
		}
	}
}

func extractStepsWithProps(lines []string) []parsedStep {
	state := stepParserState{stepIndent: -1, withIndent: -1, runIndent: -1, activeKeyIndent: -1}
	for _, line := range lines {
		state.feed(line)
	}
	state.flush()
	return state.steps
}

func parseWithLine(step *parsedStep, trimmed string, indent int, activeKey string, activeKeyIndent int) (string, int) {
	if activeKey != "" && indent > activeKeyIndent {
		step.with[activeKey] = append(step.with[activeKey], trimmed)
		return activeKey, activeKeyIndent
	}
	colonIdx := strings.IndexByte(trimmed, ':')
	if colonIdx <= 0 {
		return "", -1
	}
	key := strings.TrimSpace(trimmed[:colonIdx])
	rest := strings.TrimSpace(trimmed[colonIdx+1:])
	if rest == "|" || rest == "|-" || rest == ">" || rest == ">-" || rest == "" {
		step.with[key] = nil
		return key, indent
	}
	step.with[key] = []string{unquoteYAMLValue(rest)}
	return "", -1
}

func applyStepToSpec(spec *workflowCacheSpec, step parsedStep) {
	if strings.HasPrefix(step.uses, "subosito/flutter-action@") {
		spec.flutterStepID = step.id
		spec.flutterVersion = joinScalar(step.with["flutter-version"])
		spec.flutterChannel = joinScalar(step.with["channel"])
		spec.flutterCacheEnabled = strings.EqualFold(joinScalar(step.with["cache"]), "true")
		spec.flutterPubCacheDisabled = strings.EqualFold(joinScalar(step.with["pub-cache"]), "false")
		spec.flutterCacheKey = joinScalar(step.with["cache-key"])
		spec.flutterPubCacheKey = joinScalar(step.with["pub-cache-key"])
		return
	}
	if strings.HasPrefix(step.uses, "actions/setup-go@") {
		spec.setupGoFound = true
		spec.setupGoStepID = step.id
		spec.setupGoVersion = joinScalar(step.with["go-version"])
		spec.setupGoCacheDisabled = strings.EqualFold(joinScalar(step.with["cache"]), "false")
		return
	}
	if strings.HasPrefix(step.uses, "actions/cache@") {
		cs := cacheStepSpec{
			uses:        step.uses,
			key:         joinScalar(step.with["key"]),
			paths:       append([]string(nil), step.with["path"]...),
			restoreKeys: append([]string(nil), step.with["restore-keys"]...),
		}
		if strings.Contains(cs.key, "-go-build-") {
			spec.goCache = cs
			spec.goCacheFound = true
		} else if strings.Contains(cs.key, "-flutter-win-build-") {
			spec.winBuildCache = cs
			spec.winBuildCacheFound = true
		}
		return
	}
	runBody := strings.Join(step.run, "\n")
	if strings.Contains(runBody, "GOCACHE=") && strings.Contains(runBody, "GITHUB_ENV") {
		spec.hasGoCacheEnvExport = true
	}
	if strings.Contains(runBody, "fingerprint=") && strings.Contains(runBody, "GITHUB_OUTPUT") {
		spec.msvcStepID = step.id
	}
}

func joinScalar(values []string) string {
	if len(values) == 0 {
		return ""
	}
	return strings.TrimSpace(strings.Join(values, " "))
}

func unquoteYAMLValue(raw string) string {
	val := strings.TrimSpace(raw)
	if len(val) >= 2 && ((val[0] == '\'' && val[len(val)-1] == '\'') || (val[0] == '"' && val[len(val)-1] == '"')) {
		return val[1 : len(val)-1]
	}
	return val
}

func leadingSpaces(line string) int {
	n := 0
	for n < len(line) && line[n] == ' ' {
		n++
	}
	return n
}
