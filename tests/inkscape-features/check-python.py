"""Imports what Inkscape's bundled extensions use, with the Python of an
Inkscape prefix (tests/run-inkscape-features.ps1): the packages, pycairo, and
PyGObject with the typelibs of GTK 4 and its libraries. Exits with 1 when an
import fails."""

import importlib
import sys

failed = []


def check(name, version=lambda m: getattr(m, "__version__", "")):
    try:
        module = importlib.import_module(name)
        print("ok:", name, version(module))
        return module
    except Exception as e:  # noqa: BLE001 - report every failure
        print("FAILED:", name, repr(e))
        failed.append(name)
        return None


print(sys.version)
check("lxml.etree", lambda m: ".".join(map(str, m.LXML_VERSION)))
for name in ("numpy", "PIL", "scour", "serial", "cssselect", "tinycss2", "pyparsing",
             "packaging", "zstandard", "six", "platformdirs", "msgpack", "cachecontrol",
             "requests", "bs4", "filelock"):
    check(name)
check("cairo", lambda m: m.version)

gi = check("gi")
if gi:
    try:
        gi.require_version("Gtk", "4.0")
        from gi.repository import GLib, GObject, Gio, Gdk, Gsk, Gtk, Pango, PangoCairo, GdkPixbuf, Graphene

        print("ok: GLib", GLib.glib_version, "GTK", Gtk.get_major_version(), Gtk.get_minor_version(),
              Gtk.get_micro_version(), "Pango", Pango.version_string())
        # pycairo through PyGObject (gi._gi_cairo).
        gi.require_foreign("cairo")
        import cairo

        surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, 8, 8)
        layout = PangoCairo.create_layout(cairo.Context(surface))
        layout.set_text("Inkscape", -1)
        print("ok: PangoCairo layout", layout.get_pixel_size())
    except Exception as e:  # noqa: BLE001
        print("FAILED: gi.repository", repr(e))
        failed.append("gi.repository")

sys.exit(1 if failed else 0)
