/* Replacement for gnulib's relocatable module in the vcpkg build of enchant.
 * Paths below INSTALLPREFIX (configmake.h) are relocated to the prefix of
 * the installed DLL: the parent of the folder that holds it (bin). */
#ifndef ENCHANT_VCPKG_RELOCATABLE_H
#define ENCHANT_VCPKG_RELOCATABLE_H

#ifdef __cplusplus
extern "C" {
#endif

/* Sets the prefix that paths below orig_prefix are relocated to. */
void set_relocation_prefix(const char *orig_prefix, const char *curr_prefix);

/* Returns pathname relocated, as a new string the caller frees with g_free,
 * or pathname itself if it is not below the original prefix. */
const char *relocate(const char *pathname);

#ifdef __cplusplus
}
#endif

#endif
