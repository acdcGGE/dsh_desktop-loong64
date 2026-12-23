package platform

import (
	"os/exec"
	"runtime"
)

// OpenURL opens an external URL in the platform's default handler without
// waiting for it to exit. Callers keep validation of what may be opened; this
// only launches the desktop opener with the URL as a single argument.
func OpenURL(url string) error {
	var command *exec.Cmd
	switch runtime.GOOS {
	case "windows":
		command = exec.Command("rundll32", "url.dll,FileProtocolHandler", url)
	case "darwin":
		command = exec.Command("open", url)
	default:
		command = exec.Command("xdg-open", url)
	}
	if err := command.Start(); err != nil {
		return err
	}
	go func() { _ = command.Wait() }()
	return nil
}
