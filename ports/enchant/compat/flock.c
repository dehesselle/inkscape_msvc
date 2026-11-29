/* flock() with LockFileEx, for the vcpkg build of enchant with MSVC. */
#include <errno.h>
#include <io.h>
#include <windows.h>

#include "sys/file.h"

int flock(int fd, int operation)
{
    HANDLE handle = (HANDLE)_get_osfhandle(fd);
    OVERLAPPED range = { 0 };
    DWORD flags = 0;

    if (handle == INVALID_HANDLE_VALUE) {
        errno = EBADF;
        return -1;
    }
    if (operation & LOCK_UN) {
        if (!UnlockFileEx(handle, 0, MAXDWORD, MAXDWORD, &range)) {
            errno = EINVAL;
            return -1;
        }
        return 0;
    }
    if (operation & LOCK_EX)
        flags |= LOCKFILE_EXCLUSIVE_LOCK;
    if (operation & LOCK_NB)
        flags |= LOCKFILE_FAIL_IMMEDIATELY;
    if (!LockFileEx(handle, flags, 0, MAXDWORD, MAXDWORD, &range)) {
        errno = GetLastError() == ERROR_LOCK_VIOLATION ? EWOULDBLOCK : EINVAL;
        return -1;
    }
    return 0;
}
