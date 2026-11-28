// Exercises GLib, GIO, libsigc++, glibmm and giomm the way Inkscape uses them:
// signals, ustring, regex, key files, file I/O through GIO, charset
// conversion, exceptions across DLL boundaries, and spawning a child process.
#include <glibmm.h>
#include <giomm.h>
#include <gmodule.h>
#include <sigc++/sigc++.h>

#include <iostream>
#include <string>

static int failures = 0;
#define CHECK(cond, what) do { if (!(cond)) { std::cerr << "FAIL: " << what << "\n"; ++failures; } } while (0)

int main()
{
    std::cout << std::unitbuf;   // keep output if the process ends abnormally
    Gio::init();

    std::cout << "glib " << glib_major_version << "." << glib_minor_version << "." << glib_micro_version
              << ", glibmm " << GLIBMM_MAJOR_VERSION << "." << GLIBMM_MINOR_VERSION << "." << GLIBMM_MICRO_VERSION
              << ", sigc++ " << SIGCXX_MAJOR_VERSION << "." << SIGCXX_MINOR_VERSION << "." << SIGCXX_MICRO_VERSION
              << "\n";
    CHECK(g_module_supported(), "g_module_supported");

    sigc::signal<int(int)> doubled;
    doubled.connect([](int x) { return 2 * x; });
    CHECK(doubled.emit(21) == 42, "sigc::signal");

    // "Inkscape" with umlauts, as UTF-8 escapes to keep the source ASCII.
    Glib::ustring word = "\xc3\x8enksc\xc3\xa4pe";
    CHECK(word.length() == 8, "ustring::length");
    CHECK(word.uppercase() == "\xc3\x8eNKSC\xc3\x84PE", "ustring::uppercase");

    auto re = Glib::Regex::create("^(\\d+(?:\\.\\d+)?)px$");
    Glib::MatchInfo match;
    CHECK(re->match("12.5px", match) && match.fetch(1) == "12.5", "Glib::Regex");

    auto keys = Glib::KeyFile::create();   // as Inkscape does; glibmm 2.90 has no public constructor
    keys->load_from_data("[document]\nwidth=210\n");
    CHECK(keys->get_integer("document", "width") == 210, "Glib::KeyFile");

    try {
        keys->get_integer("document", "missing");
        CHECK(false, "KeyFileError not thrown");
    } catch (const Glib::KeyFileError &e) {
        CHECK(e.code() == Glib::KeyFileError::Code::KEY_NOT_FOUND, "KeyFileError code");
    }

    const std::string path = Glib::build_filename(Glib::get_tmp_dir(), "inkscape-msvc-smoke.txt");
    Glib::file_set_contents(path, "hello from giomm");
    auto file = Gio::File::create_for_path(path);
    char *data = nullptr;
    gsize size = 0;
    CHECK(file->load_contents(data, size) && std::string(data, size) == "hello from giomm", "Gio::File::load_contents");
    g_free(data);
    file->remove();

    CHECK(Glib::convert("\xe9", "UTF-8", "ISO-8859-1") == "\xc3\xa9", "Glib::convert");

    // GLib on Windows starts child processes through gspawn-win64-helper*.exe,
    // which it looks for next to the GLib DLL. Inkscape runs every Python
    // extension this way.
    try {
        std::string out;
        int status = -1;
        Glib::spawn_command_line_sync("cmd.exe /c echo spawned", &out, nullptr, &status);
        CHECK(out.find("spawned") != std::string::npos, "spawn output");
        std::cout << "spawn ok\n";
    } catch (const Glib::Error &e) {
        CHECK(false, "spawn_command_line_sync: " << e.what());
    }

    if (failures) {
        std::cerr << failures << " check(s) failed\n";
        return 1;
    }
    std::cout << "all checks passed\n";
    return 0;
}
