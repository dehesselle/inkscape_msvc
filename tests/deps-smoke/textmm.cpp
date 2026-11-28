// cairomm and pangomm: render a layout into an image and save it as PNG in the
// folder given as argv[1].
//
// Uses the specific cairomm headers, not <cairomm/cairomm.h>: the umbrella
// header pulls in cairo-win32.h and windows.h, whose wingdi.h defines ERROR,
// which breaks Pango::Underline::ERROR in pangomm; and NOGDI (Inkscape's
// workaround) breaks cairo-win32.h, which needs LOGFONTW.
#include <cairomm/context.h>
#include <cairomm/surface.h>
#include <pangomm.h>
#include <pangomm/wrap_init.h>
#include <glibmm/init.h>

#include <iostream>
#include <string>

static int failures = 0;
#define CHECK(cond, what) do { if (!(cond)) { std::cerr << "FAIL: " << what << "\n"; ++failures; } } while (0)

int main(int argc, char **argv)
{
    const std::string outdir = argc > 1 ? argv[1] : ".";
    // Pango::init() (Glib::init() + Pango::wrap_init()) is declared in
    // pangomm/init.h but not exported by the pangomm 2.56 DLL, so do both
    // steps here. Inkscape calls Pango::wrap_init() in its FontFactory, after
    // gtkmm has initialized glibmm; wrap_init() alone crashes.
    Glib::init();
    Pango::wrap_init();

    std::cout << "cairomm " << CAIROMM_MAJOR_VERSION << "." << CAIROMM_MINOR_VERSION << "." << CAIROMM_MICRO_VERSION
              << ", pangomm " << PANGOMM_MAJOR_VERSION << "." << PANGOMM_MINOR_VERSION << "." << PANGOMM_MICRO_VERSION
              << "\n";

    auto surface = Cairo::ImageSurface::create(Cairo::Surface::Format::ARGB32, 400, 80);
    auto cr = Cairo::Context::create(surface);
    cr->set_source_rgb(1, 1, 1);
    cr->paint();
    cr->set_source_rgb(0, 0, 0);
    cr->move_to(10, 10);

    auto layout = Pango::Layout::create(cr);
    layout->set_font_description(Pango::FontDescription("sans-serif 28"));
    layout->set_text("cairomm + pangomm");
    layout->show_in_cairo_context(cr);

    int width = 0, height = 0;
    layout->get_pixel_size(width, height);
    std::cout << "layout " << width << "x" << height << " px\n";
    CHECK(width > 100 && height > 10, "Pango::Layout::get_pixel_size");

    try {
        surface->write_to_png(outdir + "/text-pangomm.png");
    } catch (const std::exception &e) {
        CHECK(false, "write_to_png: " << e.what());
    }

    if (failures) {
        std::cerr << failures << " check(s) failed\n";
        return 1;
    }
    std::cout << "all checks passed\n";
    return 0;
}
