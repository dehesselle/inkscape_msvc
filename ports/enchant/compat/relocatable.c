/* Replacement for gnulib's relocatable module in the vcpkg build of enchant;
 * see relocatable.h. */
#include <string.h>
#include <windows.h>
#include <glib.h>

#include "configmake.h"
#include "relocatable.h"

static char *orig_prefix;
static char *curr_prefix;

void set_relocation_prefix(const char *orig, const char *curr)
{
    g_free(orig_prefix);
    g_free(curr_prefix);
    orig_prefix = orig ? g_strdup(orig) : NULL;
    curr_prefix = curr ? g_strdup(curr) : NULL;
}

/* The prefix of this DLL: the parent of the folder that holds it. */
static char *module_prefix(void)
{
    HMODULE module = NULL;
    wchar_t path[MAX_PATH * 4];
    char *utf8, *dir, *prefix;
    DWORD length;

    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            (LPCWSTR)&module_prefix, &module))
        return NULL;
    length = GetModuleFileNameW(module, path, (DWORD)G_N_ELEMENTS(path));
    if (length == 0 || length >= G_N_ELEMENTS(path))
        return NULL;
    utf8 = g_utf16_to_utf8((const gunichar2 *)path, length, NULL, NULL, NULL);
    if (!utf8)
        return NULL;
    dir = g_path_get_dirname(utf8);
    prefix = g_path_get_dirname(dir);
    g_free(dir);
    g_free(utf8);
    return prefix;
}

const char *relocate(const char *pathname)
{
    size_t length;

    if (!pathname)
        return pathname;
    if (!orig_prefix) {
        orig_prefix = g_strdup(INSTALLPREFIX);
    }
    if (!curr_prefix) {
        curr_prefix = module_prefix();
        if (!curr_prefix)
            return pathname;
    }
    length = strlen(orig_prefix);
    if (strncmp(pathname, orig_prefix, length) != 0 ||
        (pathname[length] != '\0' && pathname[length] != '/' && pathname[length] != '\\'))
        return pathname;
    return g_strconcat(curr_prefix, pathname + length, NULL);
}
