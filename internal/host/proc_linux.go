//go:build linux

package host

import (
	"os"
	"os/exec"
	"syscall"
)

// configureCommand starts the Host in its own process group and ties it to the
// shell: the kernel kills it if the shell dies without running Stop, which is
// what the Windows job object provides there. Wails quits on SIGTERM without
// returning from Run, so a signal must not leave Node behind.
func configureCommand(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true, Pdeathsig: syscall.SIGKILL}
}

func killProcess(process *os.Process) {
	if process == nil {
		return
	}
	if err := syscall.Kill(-process.Pid, syscall.SIGKILL); err != nil {
		_ = process.Kill()
	}
}
