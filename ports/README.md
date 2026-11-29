# Overlay ports

This directory holds vcpkg overlay ports: ports that upstream vcpkg lacks, and patched copies of upstream ports. It is listed in `overlay-ports` in [vcpkg-configuration.json](../vcpkg-configuration.json), so a port here takes precedence over the upstream port of the same name.

Every port that is a patched copy of an upstream port says in its `vcpkg.json` `description` which upstream baseline it was copied from and why it was changed.

## Ports

| Port | Kind | Why |
| --- | --- | --- |
| `glib` | patched copy of upstream | Also installs the debug gspawn helpers to `debug/tools/glib`. GLib and the helper exchange C runtime file descriptors, so a debug GLib needs a helper built against the debug runtime; upstream deletes the debug helpers. |
| `cairomm` | patched copy of upstream | Fixes the `Cflags` of the installed `cairomm*.pc` files. Upstream moves the headers to `include/cairomm` but the `.pc` files still list `include/cairomm-1.16` and `lib/cairomm-1.16/include`, which CMake's `pkg_check_modules(IMPORTED_TARGET)` rejects. Also leaves `win32_font.h` and `win32_surface.h` out of `cairomm.h`, as cairomm 1.18 did: since 1.19 the umbrella header pulls in `windows.h`, whose macros break gtkmm and pangomm headers. |
| `gtk` | patched copy of upstream | GDK no longer crashes when the Windows Text Services Framework is unavailable. In session 0 (services, SSH sessions, CI runners) `gtk_init_check()` succeeds, but GDK gets no input-language notification sink and dereferences it when GTK reads its settings; Inkscape's command line, which starts GTK whenever it can, crashed there on every export. |
| `potrace` | new | libpotrace 1.16 (bitmap tracing). Upstream builds with autotools; the port builds only the library with its own `CMakeLists.txt`, as a DLL that exports the symbols from upstream's `libpotrace-export.sym`. |
