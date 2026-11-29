# Overlay ports

This directory holds vcpkg overlay ports: ports that upstream vcpkg lacks, and patched copies of upstream ports. It is listed in `overlay-ports` in [vcpkg-configuration.json](../vcpkg-configuration.json), so a port here takes precedence over the upstream port of the same name.

Every port that is a patched copy of an upstream port says in its `vcpkg.json` `description` which upstream baseline it was copied from and why it was changed.

## Ports

| Port | Kind | Why |
| --- | --- | --- |
| `glib` | patched copy of upstream | Also installs the debug gspawn helpers to `debug/tools/glib`. GLib and the helper exchange C runtime file descriptors, so a debug GLib needs a helper built against the debug runtime; upstream deletes the debug helpers. |
| `cairomm` | patched copy of upstream | Fixes the `Cflags` of the installed `cairomm*.pc` files. Upstream moves the headers to `include/cairomm` but the `.pc` files still list `include/cairomm-1.16` and `lib/cairomm-1.16/include`, which CMake's `pkg_check_modules(IMPORTED_TARGET)` rejects. Also leaves `win32_font.h` and `win32_surface.h` out of `cairomm.h`, as cairomm 1.18 did: since 1.19 the umbrella header pulls in `windows.h`, whose macros break gtkmm and pangomm headers. |
| `gtk` | patched copy of upstream | GDK no longer crashes when the Windows Text Services Framework is unavailable. In session 0 (services, SSH sessions, CI runners) `gtk_init_check()` succeeds, but GDK gets no input-language notification sink and dereferences it when GTK reads its settings; Inkscape's command line, which starts GTK whenever it can, crashed there on every export. |
| `graphicsmagick` | patched copy of upstream | Built with configure and MSVC, the headers took two settings meant for GraphicsMagick's own Visual Studio projects: `magick_types.h` and `nt_base.h` test `WIN64`, which only those projects define (MSVC defines `_WIN64`), so the 32-bit types were used, `magick_uintptr_t` truncated pointers and `InitializeMagick` crashed in `MagickMallocAligned` (vcpkg's `gm.exe` too); and `studio.h` assumed coder modules whenever `_DLL` (the `/MD` runtime) is defined, so the coders built into the library were never registered and no image could be read. The patch tests `_WIN64` too and leaves modules to configure. |
| `libheif` | patched copy of upstream | The `gdk-pixbuf` feature also builds the loader with MSVC (upstream: only `UNIX OR MINGW`), and installs it to `lib/gdk-pixbuf-2.0/<version>/loaders` below the package instead of the absolute module folder of `gdk-pixbuf-2.0.pc`. |
| `libjxl` | patched copy of upstream | Adds the `gdk-pixbuf` feature: the loader plugin, which upstream leaves out for MSVC, installed below the package like libheif's. |
| `librsvg` | patched copy of upstream | Also builds the gdk-pixbuf loader (`gdk-pixbuf-loader/io-svg.c`), which vcpkg's meson build leaves out. SVG-in-OpenType glyphs need it. |
| `potrace` | new | libpotrace 1.16 (bitmap tracing). Upstream builds with autotools; the port builds only the library with its own `CMakeLists.txt`, as a DLL that exports the symbols from upstream's `libpotrace-export.sym`. |
| `librevenge` | new | librevenge 0.0.5 (`librevenge`, `librevenge-generators`, `librevenge-stream`), the base of the Document Liberation Project's import filters. |
| `libwpd` | new | libwpd 0.10.3, which libwpg needs. |
| `libwpg` | new | libwpg 0.3.4 (WordPerfect Graphics). |
| `libvisio` | new | libvisio 0.1.8 (Visio). The tarball has the headers that upstream generates with gperf. |
| `libcdr` | new | libcdr 0.1.8 (CorelDRAW). |
| `enchant` | new | Enchant 2.8.21 with the winspell provider (Windows Spell Checking API, so no dictionaries to ship). Upstream builds with autotools and gnulib and needs Doxygen and groff for its documentation; the port compiles the C sources that the tarball has generated from Vala, with its own `CMakeLists.txt` and replacements for `config.h` and the gnulib modules the library uses (`relocatable`, which finds `lib/enchant-2` relative to the DLL, and `flock`). The installed `enchant.h` gets `ssize_t` for MSVC, and the broker loads only the DLLs in `lib/enchant-2` (upstream tries every file, including the PDBs that build trees keep next to the provider). |
| `gtksourceview5` | new | GtkSourceView 5.22 (meson). Without the icon cache post-install step, and with the one `g_autoptr`/`g_autofree` use replaced: they need GCC or Clang. |
| `libspelling` | new | libspelling 0.4.9 (meson), the spell checker of GTK 4 text views, with the enchant backend. It uses `g_autoptr`, `g_autofree` and `glib_typeof` throughout, which GLib only provides for GCC and Clang, so the port builds with clang-cl of the Visual Studio instance that vcpkg uses (component *C++ Clang Compiler for Windows*): it writes a chainload toolchain with clang-cl as compiler and MSVC's `link.exe`. clang-cl targets the MSVC ABI and links the same C runtime. Only this port is built with Clang; its binary cache key has the triplet's compiler (MSVC), so restoring it from the cache needs no Clang. |
| `webp-pixbuf-loader` | new | The WebP loader for gdk-pixbuf (meson), installed below the package like the other loaders. |

The Document Liberation Project libraries (`librevenge`, `libwpd`, `libwpg`, `libvisio`, `libcdr`) build with autotools and libtool upstream. Each port builds the library with its own `CMakeLists.txt`, which follows `src/lib/Makefile.am` and writes the `.pc` files from the upstream templates. Their API headers export with `DLL_EXPORT` and `<LIB>_BUILD`, and import only when the consumer defines `DLL_EXPORT` (libtool does that inside the project), so the ports make the installed headers import unconditionally for DLL builds. librevenge also gets `S_ISREG` and `S_ISDIR`, which MSVC's `sys/stat.h` lacks.

gdk-pixbuf loaders (`libheif`, `libjxl`, `librsvg`, `webp-pixbuf-loader`) are installed into `lib/gdk-pixbuf-2.0/<version>/loaders` of the package, where vcpkg's relocatable gdk-pixbuf looks for them relative to its own prefix. The ports write no `loaders.cache`; Inkscape's build tree and install prefix get one from the patch series (`CMakeScripts/VcpkgPixbufLoaders.cmake`).
