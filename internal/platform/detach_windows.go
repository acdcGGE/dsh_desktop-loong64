//go:build windows

package platform

import (
	"os/exec"
	"syscall"

	"golang.org/x/sys/windows"
)

// DetachedCommand builds a command that starts outside the app's job object, so
// the restart that switches front ends is not killed when the current process
// exits and its job closes. KeepChildrenInJob sets BREAKAWAY_OK for this.
func DetachedCommand(name string, args ...string) *exec.Cmd {
	cmd := exec.Command(name, args...)
	cmd.SysProcAttr = &syscall.SysProcAttr{CreationFlags: windows.CREATE_BREAKAWAY_FROM_JOB}
	return cmd
}
