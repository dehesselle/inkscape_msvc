// GTK 4 and gtkmm 4: open a window with a label, a themed icon, an entry and a
// button, report when it is mapped and which GSK renderer GTK chose, and quit
// after GTK_SMOKE_SECONDS seconds (default 3).
//
// Includes the umbrella header <gtkmm.h> on purpose, as several Inkscape files
// do, to catch header conflicts (such as windows.h macros) early.
#include <gtkmm.h>

#include <cstdlib>
#include <iostream>
#include <memory>
#include <string>

int main(int argc, char **argv)
{
    std::cout << std::unitbuf;   // keep output if the process ends abnormally
    (void)argc;

    int seconds = 3;
    if (const char *s = std::getenv("GTK_SMOKE_SECONDS")) seconds = std::atoi(s);

    std::cout << "gtkmm " << GTKMM_MAJOR_VERSION << "." << GTKMM_MINOR_VERSION << "." << GTKMM_MICRO_VERSION
              << ", GTK " << gtk_get_major_version() << "." << gtk_get_minor_version() << "." << gtk_get_micro_version()
              << "\n";

    auto app = Gtk::Application::create("org.inkscape.msvc.smoke", Gio::Application::Flags::NON_UNIQUE);
    std::unique_ptr<Gtk::Window> window;
    bool mapped = false;

    app->signal_activate().connect([&] {
        window = std::make_unique<Gtk::Window>();
        window->set_title("Inkscape MSVC smoke test");
        window->set_default_size(520, 260);

        auto box = Gtk::make_managed<Gtk::Box>(Gtk::Orientation::VERTICAL, 12);
        box->set_margin(24);
        box->append(*Gtk::make_managed<Gtk::Label>("Hello from gtkmm on MSVC"));
        auto image = Gtk::make_managed<Gtk::Image>();
        image->set_from_icon_name("dialog-information");
        image->set_pixel_size(48);
        box->append(*image);
        auto entry = Gtk::make_managed<Gtk::Entry>();
        entry->set_text("Text entry \xc3\xa4\xc3\xb6\xc3\xbc");
        box->append(*entry);
        auto button = Gtk::make_managed<Gtk::Button>("Quit");
        button->signal_clicked().connect([&] { app->quit(); });
        box->append(*button);
        window->set_child(*box);

        window->signal_map().connect([&] {
            mapped = true;
            GskRenderer *renderer = gtk_native_get_renderer(GTK_NATIVE(window->gobj()));
            std::cout << "window mapped, renderer " << (renderer ? G_OBJECT_TYPE_NAME(renderer) : "(none)") << "\n";
        });

        app->add_window(*window);
        window->present();
        Glib::signal_timeout().connect_seconds_once([&] { app->quit(); }, seconds);
    });

    // Don't let GApplication parse our arguments (argv[1] is an output folder).
    int status = app->run(1, argv);
    window.reset();

    if (status != 0 || !mapped) {
        std::cerr << "FAIL: " << (mapped ? "application exit status" : "window was never mapped") << "\n";
        return 1;
    }
    std::cout << "all checks passed\n";
    return 0;
}
