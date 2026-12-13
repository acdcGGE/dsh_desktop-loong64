package host

import "strings"

// Node's V8 sizes its old space from physical memory. On a desktop with many
// plugins the DSH host then grows to several hundred MB and keeps the pages
// after the work is done. A bounded old space plus a smaller young generation
// keeps the resident set stable; measured on the bundled Node 24.24.0 runtime,
// the idle host drops from about 196 MB to about 189 MB.
const (
	defaultNodeOldSpace  = "256"
	defaultNodeSemiSpace = "16"
)

// withNodeMemoryBudget adds V8's memory flags to NODE_OPTIONS without touching
// flags the caller already chose. Both flags are accepted in NODE_OPTIONS;
// --optimize-for-size is not, so it is deliberately not used here.
func withNodeMemoryBudget(environment []string) []string {
	options := ""
	for _, entry := range environment {
		if strings.HasPrefix(strings.ToUpper(entry), "NODE_OPTIONS=") {
			options = entry[len("NODE_OPTIONS="):]
			break
		}
	}
	hasOld := strings.Contains(options, "--max-old-space-size=")
	hasSemi := strings.Contains(options, "--max-semi-space-size=")
	if hasOld && hasSemi {
		return environment
	}
	flags := []string{}
	if !hasOld {
		flags = append(flags, "--max-old-space-size="+defaultNodeOldSpace)
	}
	if !hasSemi {
		flags = append(flags, "--max-semi-space-size="+defaultNodeSemiSpace)
	}
	value := strings.TrimSpace(options)
	if value != "" {
		value += " "
	}
	value += strings.Join(flags, " ")
	return setEnv(environment, "NODE_OPTIONS", value)
}
