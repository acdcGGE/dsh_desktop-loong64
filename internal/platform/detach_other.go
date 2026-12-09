//go:build !windows

package platform

import "os/exec"

// DetachedCommand builds the restart command for the front-end switch. Outside
// Windows there is no job object to escape, so a plain command is enough.
func DetachedCommand(name string, args ...string) *exec.Cmd {
	return exec.Command(name, args...)
}
