// Package version is the Go view of the release identity. versions.json at the
// repository root is authoritative; the tests keep this package in sync.
//
// The app version follows the DSH version, including its pre-release suffix
// (DSH 0.2.2-rc.5 ships as app 0.2.2-rc.5), so the comparison below has to
// order pre-releases below their release and compare pre-release identifiers
// the semver way: numbers before words, numbers by value, words lexically.
package version

import (
	"fmt"
	"strconv"
	"strings"
)

const (
	App             = "0.2.2-rc.5"
	Identifier      = "com.acdcgge.dshmygo"
	Protocol        = 1
	DSH             = "0.2.2-rc.5"
	Repository      = "acdcGGE/dsh_desktop-loong64"
	AppMin          = "0.2.2-rc.5"
	AppMaxExclusive = "0.2.3"
)

// CompareAppVersion compares two versions of the form major.minor.patch with
// an optional "-pre.release" suffix, as "0.2.2-rc.5".
func CompareAppVersion(left, right string) (int, error) {
	a, err := parseAppVersion(left)
	if err != nil {
		return 0, err
	}
	b, err := parseAppVersion(right)
	if err != nil {
		return 0, err
	}
	for i := range a.numbers {
		if a.numbers[i] < b.numbers[i] {
			return -1, nil
		}
		if a.numbers[i] > b.numbers[i] {
			return 1, nil
		}
	}
	return comparePreRelease(a.pre, b.pre), nil
}

// AppVersionInRange reports whether value satisfies min <= value < maxExclusive.
func AppVersionInRange(value, min, maxExclusive string) (bool, error) {
	lower, err := CompareAppVersion(value, min)
	if err != nil {
		return false, err
	}
	upper, err := CompareAppVersion(value, maxExclusive)
	if err != nil {
		return false, err
	}
	return lower >= 0 && upper < 0, nil
}

type appVersion struct {
	numbers [3]int
	pre     []string
}

func parseAppVersion(value string) (appVersion, error) {
	var parsed appVersion
	core, pre, hasPre := strings.Cut(value, "-")
	fields := strings.Split(core, ".")
	if len(fields) != 3 {
		return parsed, fmt.Errorf("invalid app version %q", value)
	}
	for i, field := range fields {
		if !allDigits(field) {
			return parsed, fmt.Errorf("invalid app version %q", value)
		}
		number, err := strconv.Atoi(field)
		if err != nil {
			return parsed, fmt.Errorf("invalid app version %q", value)
		}
		parsed.numbers[i] = number
	}
	if hasPre {
		if pre == "" {
			return parsed, fmt.Errorf("invalid app version %q", value)
		}
		for _, part := range strings.Split(pre, ".") {
			if !isIdentifier(part) {
				return parsed, fmt.Errorf("invalid app version %q", value)
			}
			parsed.pre = append(parsed.pre, part)
		}
	}
	return parsed, nil
}

// comparePreRelease orders the pre-release parts: a version without one is
// greater than any version with one, and identifiers compare numerically when
// both are numbers, lexically otherwise, with numbers ranking lower than words.
func comparePreRelease(a, b []string) int {
	if len(a) == 0 && len(b) == 0 {
		return 0
	}
	if len(a) == 0 {
		return 1
	}
	if len(b) == 0 {
		return -1
	}
	for i := 0; i < len(a) && i < len(b); i++ {
		if order := compareIdentifier(a[i], b[i]); order != 0 {
			return order
		}
	}
	if len(a) < len(b) {
		return -1
	}
	if len(a) > len(b) {
		return 1
	}
	return 0
}

func compareIdentifier(left, right string) int {
	ln, lerr := strconv.Atoi(left)
	rn, rerr := strconv.Atoi(right)
	switch {
	case lerr == nil && rerr == nil:
		if ln < rn {
			return -1
		}
		if ln > rn {
			return 1
		}
		return 0
	case lerr == nil:
		return -1
	case rerr == nil:
		return 1
	}
	return strings.Compare(left, right)
}

func allDigits(value string) bool {
	if value == "" {
		return false
	}
	for _, r := range value {
		if r < '0' || r > '9' {
			return false
		}
	}
	return true
}

func isIdentifier(value string) bool {
	if value == "" {
		return false
	}
	for _, r := range value {
		if r >= '0' && r <= '9' || r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r == '-' {
			continue
		}
		return false
	}
	return true
}
