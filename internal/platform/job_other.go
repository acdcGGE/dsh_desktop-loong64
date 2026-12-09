//go:build !windows

package platform

// KeepChildrenInJob is a Windows-only guarantee; other platforms reap children
// through their own process model.
func KeepChildrenInJob() error { return nil }