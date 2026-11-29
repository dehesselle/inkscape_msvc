/* flock() for the vcpkg build of enchant with MSVC (gnulib's sys/file.h and
 * flock modules on other Windows builds). */
#ifndef ENCHANT_VCPKG_SYS_FILE_H
#define ENCHANT_VCPKG_SYS_FILE_H

#include <stdio.h>

#define LOCK_SH 1
#define LOCK_EX 2
#define LOCK_NB 4
#define LOCK_UN 8


#ifdef __cplusplus
extern "C" {
#endif

int flock(int fd, int operation);

#ifdef __cplusplus
}
#endif

#endif
