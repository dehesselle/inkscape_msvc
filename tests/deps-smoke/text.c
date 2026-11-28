/* Text and 2D graphics stack, exercised the way Inkscape's libnrtype uses it:
 * a pangoft2 font map on fontconfig, pango_font_get_hb_font(), FreeType faces
 * through hb-ft, glyph outlines, HarfBuzz shaping. Also renders text through
 * pangoft2 and pangocairo to PNG files in the folder given as argv[1]. */
#include <stdio.h>
#include <string.h>

#include <fontconfig/fontconfig.h>
#include <pixman.h>
#include <fribidi.h>
#include <hb.h>
#include <hb-ft.h>
#include <hb-cairo.h>
#include <cairo.h>
#include <pango/pangoft2.h>
#include <pango/pangofc-fontmap.h>
#include <pango/pangocairo.h>
#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_OUTLINE_H

static int failures = 0;
#define CHECK(cond, what) do { if (!(cond)) { fprintf(stderr, "FAIL: %s\n", what); failures++; } } while (0)

static int count_move(const FT_Vector *to, void *user) { (void)to; ++*(int *)user; return 0; }
static int count_line(const FT_Vector *to, void *user) { (void)to; ++*(int *)user; return 0; }
static int count_conic(const FT_Vector *c, const FT_Vector *to, void *user) { (void)c; (void)to; ++*(int *)user; return 0; }
static int count_cubic(const FT_Vector *c1, const FT_Vector *c2, const FT_Vector *to, void *user)
{ (void)c1; (void)c2; (void)to; ++*(int *)user; return 0; }

static int dark_pixels(cairo_surface_t *surface)
{
    int n = 0, x, y;
    int w = cairo_image_surface_get_width(surface), h = cairo_image_surface_get_height(surface);
    int stride = cairo_image_surface_get_stride(surface);
    const unsigned char *data;
    cairo_surface_flush(surface);
    data = cairo_image_surface_get_data(surface);
    for (y = 0; y < h; ++y)
        for (x = 0; x < w; ++x) {
            if (cairo_image_surface_get_format(surface) == CAIRO_FORMAT_A8) {
                if (data[y * stride + x] > 128) ++n;
            } else if ((data[y * stride + 4 * x] & 0xff) < 128) {
                ++n;   /* blue channel of ARGB32 on white */
            }
        }
    return n;
}

int main(int argc, char **argv)
{
    const char *outdir = argc > 1 ? argv[1] : ".";
    char path[1024];

    printf("pixman %s, fribidi %.20s, harfbuzz %s, cairo %s, pango %s, fontconfig %d\n",
           pixman_version_string(), fribidi_version_info, hb_version_string(), cairo_version_string(),
           pango_version_string(), FcGetVersion());

    /* fontconfig must find a configuration and the Windows fonts. */
    {
        FcPattern *pattern = FcPatternCreate();
        FcObjectSet *os = FcObjectSetBuild(FC_FAMILY, (char *)NULL);
        FcFontSet *fonts;
        FcStrList *files;
        int nfiles = 0;
        CHECK(FcInit(), "FcInit");
        fonts = FcFontList(NULL, pattern, os);
        printf("fontconfig: %d fonts\n", fonts ? fonts->nfont : -1);
        CHECK(fonts && fonts->nfont > 10, "FcFontList finds fonts");
        if (fonts) FcFontSetDestroy(fonts);
        FcObjectSetDestroy(os);
        FcPatternDestroy(pattern);

        /* fonts.conf includes conf.d by a relative path, which fontconfig
         * resolves against FONTCONFIG_PATH (or ..\etc\fonts next to its DLL),
         * not against FONTCONFIG_FILE. Without conf.d there are no aliases. */
        files = FcConfigGetConfigFiles(NULL);
        while (FcStrListNext(files)) ++nfiles;
        FcStrListDone(files);
        printf("fontconfig: %d configuration files loaded\n", nfiles);
        CHECK(nfiles > 10, "fontconfig loads conf.d");

        {
            FcResult result;
            FcPattern *query = FcNameParse((const FcChar8 *)"sans-serif");
            FcPattern *match;
            int spacing = FC_PROPORTIONAL;
            FcConfigSubstitute(NULL, query, FcMatchPattern);
            FcDefaultSubstitute(query);
            match = FcFontMatch(NULL, query, &result);
            CHECK(match != NULL, "FcFontMatch sans-serif");
            if (match) {
                FcPatternGetInteger(match, FC_SPACING, 0, &spacing);
                CHECK(spacing != FC_MONO, "sans-serif must not resolve to a monospace font");
                FcPatternDestroy(match);
            }
            FcPatternDestroy(query);
        }
    }

    /* pangoft2 font map as in Inkscape's FontFactory. */
    {
        PangoFontMap *fontmap = pango_ft2_font_map_new();
        PangoContext *context;
        PangoFontFamily **families = NULL;
        int nfamilies = 0;
        PangoFontDescription *desc;
        PangoFont *font;

        pango_ft2_font_map_set_resolution(PANGO_FT2_FONT_MAP(fontmap), 72, 72);
        /* pango_fc_font_map_get_config() returns NULL here: the font map uses
         * fontconfig's current configuration, as in Inkscape. */
        context = pango_font_map_create_context(fontmap);
        pango_font_map_list_families(fontmap, &families, &nfamilies);
        printf("pangoft2: %d families\n", nfamilies);
        CHECK(nfamilies > 5, "pango_font_map_list_families");
        g_free(families);

        desc = pango_font_description_from_string("sans-serif 40");
        font = pango_font_map_load_font(fontmap, context, desc);
        CHECK(font != NULL, "pango_font_map_load_font");
        if (font) {
            PangoFontDescription *actual = pango_font_describe(font);
            char *name = pango_font_description_to_string(actual);
            hb_font_t *hb_font = pango_font_get_hb_font(font);
            hb_font_t *hb_copy = hb_font_create_sub_font(hb_font);
            FT_Face face;
            hb_buffer_t *buffer;

            printf("sans-serif 40 -> %s\n", name);
            g_free(name);
            pango_font_description_free(actual);

            hb_ft_font_set_funcs(hb_copy);
            face = hb_ft_font_lock_face(hb_copy);
            CHECK(face != NULL, "hb_ft_font_lock_face");
            if (face) {
                FT_Outline_Funcs funcs = { count_move, count_line, count_conic, count_cubic, 0, 0 };
                int segments = 0;
                FT_UInt glyph = FT_Get_Char_Index(face, 'g');
                CHECK(FT_Load_Glyph(face, glyph, FT_LOAD_NO_SCALE) == 0, "FT_Load_Glyph");
                CHECK(face->glyph->format == FT_GLYPH_FORMAT_OUTLINE, "outline glyph");
                FT_Outline_Decompose(&face->glyph->outline, &funcs, &segments);
                printf("glyph 'g' of %s: %d outline segments\n", face->family_name, segments);
                CHECK(segments > 4, "FT_Outline_Decompose");
                hb_ft_font_unlock_face(hb_copy);
            }

            buffer = hb_buffer_create();
            hb_buffer_add_utf8(buffer, "Inkscape", -1, 0, -1);
            hb_buffer_guess_segment_properties(buffer);
            hb_shape(hb_copy, buffer, NULL, 0);
            CHECK(hb_buffer_get_length(buffer) == 8, "hb_shape");
            hb_buffer_destroy(buffer);

            {
                cairo_font_face_t *cface = hb_cairo_font_face_create_for_font(hb_copy);
                CHECK(cairo_font_face_status(cface) == CAIRO_STATUS_SUCCESS, "hb_cairo_font_face_create_for_font");
                cairo_font_face_destroy(cface);
            }
            hb_font_destroy(hb_copy);
            g_object_unref(font);
        }

        /* Render a layout with pangoft2 into an FT_Bitmap, save as PNG. */
        {
            PangoLayout *layout = pango_layout_new(context);
            cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_A8, 400, 80);
            FT_Bitmap bitmap;
            int x, y, n;

            pango_layout_set_font_description(layout, desc);
            pango_layout_set_text(layout, "pangoft2", -1);
            memset(&bitmap, 0, sizeof bitmap);
            bitmap.rows = 80;
            bitmap.width = 400;
            bitmap.pitch = 400;
            bitmap.num_grays = 256;
            bitmap.pixel_mode = FT_PIXEL_MODE_GRAY;
            bitmap.buffer = g_malloc0(80 * 400);
            pango_ft2_render_layout(&bitmap, layout, 10, 10);

            cairo_surface_flush(surface);
            for (y = 0; y < 80; ++y)
                for (x = 0; x < 400; ++x)
                    cairo_image_surface_get_data(surface)[y * cairo_image_surface_get_stride(surface) + x] =
                        bitmap.buffer[y * 400 + x];
            cairo_surface_mark_dirty(surface);
            n = dark_pixels(surface);
            printf("pangoft2 rendering: %d dark pixels\n", n);
            CHECK(n > 500, "pango_ft2_render_layout draws text");
            snprintf(path, sizeof path, "%s/text-pangoft2.png", outdir);
            CHECK(cairo_surface_write_to_png(surface, path) == CAIRO_STATUS_SUCCESS, "write text-pangoft2.png");
            g_free(bitmap.buffer);
            cairo_surface_destroy(surface);
            g_object_unref(layout);
        }

        pango_font_description_free(desc);
        g_object_unref(context);
        g_object_unref(fontmap);
    }

    /* pangocairo rendering into an ARGB32 image, save as PNG. */
    {
        cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 400, 80);
        cairo_t *cr = cairo_create(surface);
        PangoLayout *layout = pango_cairo_create_layout(cr);
        PangoFontDescription *desc = pango_font_description_from_string("serif 32");
        int n;

        cairo_set_source_rgb(cr, 1, 1, 1);
        cairo_paint(cr);
        cairo_set_source_rgb(cr, 0, 0, 0);
        cairo_move_to(cr, 10, 10);
        pango_layout_set_font_description(layout, desc);
        pango_layout_set_text(layout, "pangocairo", -1);
        pango_cairo_show_layout(cr, layout);
        n = dark_pixels(surface);
        printf("pangocairo rendering: %d dark pixels\n", n);
        CHECK(n > 500, "pango_cairo_show_layout draws text");
        snprintf(path, sizeof path, "%s/text-pangocairo.png", outdir);
        CHECK(cairo_surface_write_to_png(surface, path) == CAIRO_STATUS_SUCCESS, "write text-pangocairo.png");
        pango_font_description_free(desc);
        g_object_unref(layout);
        cairo_destroy(cr);
        cairo_surface_destroy(surface);
    }

    /* fribidi: Hebrew text gives a right-to-left paragraph. */
    {
        FriBidiChar text[3] = { 0x05D0, 0x05D1, 'a' };
        FriBidiChar visual[3];
        FriBidiLevel levels[3];
        FriBidiParType base = FRIBIDI_PAR_ON;
        CHECK(fribidi_log2vis(text, 3, &base, visual, NULL, NULL, levels) != 0, "fribidi_log2vis");
        CHECK(base == FRIBIDI_PAR_RTL, "fribidi paragraph direction");
    }

    /* pixman: fill a small image. */
    {
        pixman_image_t *img = pixman_image_create_bits(PIXMAN_a8r8g8b8, 4, 4, NULL, 0);
        pixman_color_t red = { 0xffff, 0, 0, 0xffff };
        pixman_rectangle16_t rect = { 0, 0, 4, 4 };
        CHECK(img != NULL, "pixman_image_create_bits");
        pixman_image_fill_rectangles(PIXMAN_OP_SRC, img, &red, 1, &rect);
        CHECK(pixman_image_get_data(img)[5] == 0xffff0000u, "pixman fill");
        pixman_image_unref(img);
    }

    if (failures) {
        fprintf(stderr, "%d check(s) failed\n", failures);
        return 1;
    }
    printf("all checks passed\n");
    return 0;
}
