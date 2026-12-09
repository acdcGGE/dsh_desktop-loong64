//go:build windows

package platform

import (
	"unsafe"

	"golang.org/x/sys/windows"
)

// KeepChildrenInJob puts this process in a job object that kills every
// descendant when the process exits. The app owns a Node Host and, with the web
// panel open, a WebView2 browser tree; both must disappear with the window even
// when WebView2's own shutdown leaves processes behind or the app is killed.
//
// The handle stays open for the process lifetime on purpose: closing it is what
// triggers the kill. Failure is not fatal - some launchers already place the
// process in a job - so callers log and continue.
func KeepChildrenInJob() error {
	job, err := windows.CreateJobObject(nil, nil)
	if err != nil {
		return err
	}
	limits := windows.JOBOBJECT_EXTENDED_LIMIT_INFORMATION{
		BasicLimitInformation: windows.JOBOBJECT_BASIC_LIMIT_INFORMATION{
			// BREAKAWAY_OK lets a child that deliberately starts outside the job
			// (a front-end switch restart) survive this job's kill-on-close.
			LimitFlags: windows.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | windows.JOB_OBJECT_LIMIT_BREAKAWAY_OK,
		},
	}
	if _, err := windows.SetInformationJobObject(
		job,
		windows.JobObjectExtendedLimitInformation,
		uintptr(unsafe.Pointer(&limits)),
		uint32(unsafe.Sizeof(limits)),
	); err != nil {
		windows.CloseHandle(job)
		return err
	}
	if err := windows.AssignProcessToJobObject(job, windows.CurrentProcess()); err != nil {
		windows.CloseHandle(job)
		return err
	}
	return nil
}
