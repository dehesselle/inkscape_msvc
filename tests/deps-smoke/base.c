/* Calls into every base C library so that linking and DLL loading are tested,
 * not just header lookup. Prints versions; exits non-zero on a failed check. */
#include <stdio.h>
#include <string.h>

#include <zlib.h>
#include <bzlib.h>
#include <brotli/decode.h>
#include <png.h>
#include <jpeglib.h>
#include <tiffio.h>
#include <ft2build.h>
#include FT_FREETYPE_H
#include <expat.h>
#define PCRE2_CODE_UNIT_WIDTH 8
#include <pcre2.h>
#include <ffi.h>
#include <iconv.h>
#include <libintl.h>
#include <libxml/parser.h>
#include <libxslt/xslt.h>
#include <libexslt/exslt.h>
#include <unicode/uversion.h>
#include <unicode/ucol.h>

static int failures = 0;
#define CHECK(cond, what) do { if (!(cond)) { fprintf(stderr, "FAIL: %s\n", what); failures++; } } while (0)

static int add(int a, int b) { return a + b; }

int main(void)
{
    fprintf(stdout, "zlib %s\n", zlibVersion());
    fprintf(stdout, "bzip2 %s\n", BZ2_bzlibVersion());
    fprintf(stdout, "brotli 0x%08x\n", (unsigned)BrotliDecoderVersion());
    fprintf(stdout, "libpng %lu\n", (unsigned long)png_access_version_number());
    {
        struct jpeg_error_mgr err;
        CHECK(jpeg_std_error(&err) == &err, "jpeg_std_error");
        fprintf(stdout, "libjpeg API %d\n", JPEG_LIB_VERSION);
    }
    fprintf(stdout, "%.40s\n", TIFFGetVersion());
    {
        FT_Library ft;
        FT_Int major, minor, patch;
        CHECK(FT_Init_FreeType(&ft) == 0, "FT_Init_FreeType");
        FT_Library_Version(ft, &major, &minor, &patch);
        fprintf(stdout, "freetype %d.%d.%d\n", major, minor, patch);
        FT_Done_FreeType(ft);
    }
    fprintf(stdout, "%s\n", XML_ExpatVersion());
    {
        int errcode;
        PCRE2_SIZE erroffset;
        pcre2_code *re = pcre2_compile((PCRE2_SPTR)"ink(scape)?", PCRE2_ZERO_TERMINATED, 0,
                                       &errcode, &erroffset, NULL);
        pcre2_match_data *md;
        CHECK(re != NULL, "pcre2_compile");
        md = pcre2_match_data_create_from_pattern(re, NULL);
        CHECK(pcre2_match(re, (PCRE2_SPTR)"hello inkscape", PCRE2_ZERO_TERMINATED, 0, 0, md, NULL) == 2,
              "pcre2_match");
        pcre2_match_data_free(md);
        pcre2_code_free(re);
        fprintf(stdout, "pcre2 %d.%d\n", PCRE2_MAJOR, PCRE2_MINOR);
    }
    {
        ffi_cif cif;
        ffi_type *types[2] = { &ffi_type_sint, &ffi_type_sint };
        int a = 2, b = 3;
        void *values[2] = { &a, &b };
        ffi_arg result = 0;
        CHECK(ffi_prep_cif(&cif, FFI_DEFAULT_ABI, 2, &ffi_type_sint, types) == FFI_OK, "ffi_prep_cif");
        ffi_call(&cif, FFI_FN(add), &result, values);
        CHECK((int)result == 5, "ffi_call");
        fprintf(stdout, "libffi call ok\n");
    }
    {
        iconv_t cd = iconv_open("UTF-8", "ISO-8859-1");
        char in[] = "\xe9";
        char out[8] = { 0 };
        char *inp = in, *outp = out;
        size_t inleft = 1, outleft = sizeof out;
        CHECK(cd != (iconv_t)-1, "iconv_open");
        CHECK(iconv(cd, &inp, &inleft, &outp, &outleft) != (size_t)-1, "iconv");
        CHECK(memcmp(out, "\xc3\xa9", 2) == 0, "iconv result");
        iconv_close(cd);
        fprintf(stdout, "iconv ok\n");
    }
    /* libintl_version is a data symbol that libintl.h does not mark dllimport,
     * so MSVC cannot link it against the DLL; only use functions. */
    CHECK(strcmp(gettext("Hello"), "Hello") == 0, "gettext");
    CHECK(strcmp(textdomain(NULL), "messages") == 0, "textdomain");
    fprintf(stdout, "libintl ok\n");
    {
        static const char doc[] = "<svg xmlns='http://www.w3.org/2000/svg'><rect/></svg>";
        xmlDocPtr d;
        LIBXML_TEST_VERSION
        d = xmlReadMemory(doc, (int)strlen(doc), "test.svg", NULL, 0);
        CHECK(d != NULL, "xmlReadMemory");
        xmlFreeDoc(d);
        fprintf(stdout, "libxml2 %s\n", LIBXML_DOTTED_VERSION);
    }
    exsltRegisterAll();
    fprintf(stdout, "libxslt %d, libexslt %d\n", xsltLibxsltVersion, exsltLibexsltVersion);
    {
        UVersionInfo v;
        char s[U_MAX_VERSION_STRING_LENGTH];
        UErrorCode status = U_ZERO_ERROR;
        UCollator *coll = ucol_open("de", &status);
        u_getVersion(v);
        u_versionToString(v, s);
        CHECK(U_SUCCESS(status), "ucol_open (icu-i18n + ICU data)");
        if (coll) ucol_close(coll);
        fprintf(stdout, "icu %s\n", s);
    }

    if (failures) {
        fprintf(stderr, "%d check(s) failed\n", failures);
        return 1;
    }
    fprintf(stdout, "all checks passed\n");
    return 0;
}
