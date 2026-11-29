/* config.h for the vcpkg build of enchant with MSVC (upstream: configure).
 * Only what the library, the gnulib modules it compiles (bcp47, c-ctype)
 * and the winspell provider use. */
#ifndef ENCHANT_VCPKG_CONFIG_H
#define ENCHANT_VCPKG_CONFIG_H

#include <basetsd.h>
typedef SSIZE_T ssize_t;

/* gnulib's config.h provides bool to C code, as C23 does. */
#ifndef __cplusplus
#include <stdbool.h>
#endif

/* gnulib's string.h adds these (bcp47.c uses them). */
#include <string.h>
static __inline bool memeq(const void *s1, const void *s2, size_t n) { return !memcmp(s1, s2, n); }
static __inline bool streq(const char *s1, const char *s2) { return !strcmp(s1, s2); }

#define _GL_CONFIG_H_INCLUDED 1
#define _GL_UNUSED
#define _GL_ATTRIBUTE_NONSTRING
#define _GL_INLINE_HEADER_BEGIN
#define _GL_INLINE_HEADER_END
#define _GL_INLINE static __inline
#define _GL_EXTERN_INLINE static __inline

#endif
