# Milestones

This document is the milestone plan for the MSVC build and the log of what each milestone achieved.

## Pins

| What | Value |
| --- | --- |
| vcpkg baseline | `9eec002df1cd109f8f104cd966a763daf9751489` (tag 2026.10.16) |
| Inkscape commit | `8d4435f6cf68215aed00dfd8a092812fea8a8a13` (master, 2026-11-28) |
| Compiler | Visual Studio 2022 Build Tools 17.14.45 (build 17.14.37906.3), MSVC 14.44.35207, `cl.exe` 19.44.35230 |
| vcpkg tool | 2026-09-26 (pinned by the baseline checkout) |

## Log

| Milestone | Date | Result |
| --- | --- | --- |
| M0 | 2026-11-28 | Done. Fresh `cpu.huge` box: `bootstrap.ps1` installs VS 2022 17.14 (MSVC 14.44.35207), Git 2.56.1, Python 3.14.10, 7-Zip 26.06, vcpkg tool 2026-09-26; a second run reports `Changes: none`. Manifest install of zlib (debug + release) took 24 s including tool downloads, and a reinstall restored 3 packages from the binary cache. vcpkg downloads a private msys2 pkgconf even for zlib, to fix up `.pc` files. |
| M1 | 2026-11-28 | Done. 23 packages (15 libraries + pkgconf + vcpkg helpers) built in 23 min on 16 vCPUs. The autotools ports libiconv (6.3 min), gettext-libintl (4.9), ICU (5.1) and libffi (3.8) take most of the time, everything else seconds. `tests/run-deps-smoke.ps1` links and calls every library in Debug and Release and checks the DLL variants. A reinstall restores all 23 from the cache in 1.6 s (cache 0.1 GB). Then switched to the pinned Build Tools compiler: the cache still hits, so the compiler hash is path-independent. Note: `libintl_version` (a data symbol without `dllimport`) can't be linked from the DLL; functions work. |
| M2 | 2026-11-28 | Done. glib 2.90.0, libsigc++ 3.8.1, glibmm/giomm 2.90.0. First build 16 min, of which 13 min is the gettext tools (host dependency of glib). `smoke_glibmm` covers signals, ustring, regex, key files, GIO file I/O, charset conversion, exceptions across DLLs and spawning, in Debug and Release. Spawning needs the gspawn helpers next to the GLib DLL, in the matching variant: GLib and the helper exchange C runtime file descriptors, so the release helper fails under a debug GLib ("Failed to read from child pipe (EOF)"). Upstream deletes the debug helpers, so added the `glib` overlay port that keeps them in `debug/tools/glib`. Inkscape's build (M6/M9) and the package (M13) must copy the matching helpers. glibmm 2.90 removed public constructors such as `Glib::KeyFile()`; Inkscape already uses `create()` there. A reinstall restores all 29 packages in 1.6 s (cache 0.19 GB). |
| M3 | 2026-11-28 | Done. pixman 0.46.4, fontconfig 2.17.1, fribidi 1.0.17, harfbuzz 14.6.0 (with `harfbuzz-cairo`), cairo 1.18.6, pango 1.58.0 with pangoft2 from the upstream port, cairomm 1.19.1, pangomm 2.56.1. Build 6.6 min. `smoke_text` follows Inkscape's libnrtype (pangoft2 font map at 72 dpi, `pango_font_get_hb_font`, `hb_ft_font_lock_face`, glyph outlines) and renders through pangoft2 and pangocairo to PNG; `smoke_textmm` renders through cairomm/pangomm; all in Debug and Release. Findings: (1) the cairomm port's `.pc` files point to include folders that don't exist, which `pkg_check_modules(IMPORTED_TARGET)` rejects; added the `cairomm` overlay port. (2) fontconfig needs `FONTCONFIG_PATH` (not `FONTCONFIG_FILE`) in build trees, see DESIGN principle 10. (3) For M7: `<cairomm/cairomm.h>` pulls in `windows.h`, whose `ERROR` macro breaks `Pango::Underline::ERROR`, while `NOGDI` (Inkscape's workaround) breaks `cairo-win32.h`; Inkscape includes the umbrella header in `display/cairo-utils.h`. (4) `Pango::init()` is declared but not exported by pangomm 2.56; Inkscape uses `Pango::wrap_init()`, which needs glibmm initialized first. (5) Open: Debug test programs sometimes lose buffered stdout at exit; cdb shows a clean exit without exceptions, `unitbuf` avoids it; revisit if Inkscape's console output is affected in M8. Added cdb (Windows SDK debuggers 10.0.26100.9457) to `bootstrap.ps1`. A reinstall restores all 40 packages in 1.7 s (cache 0.24 GB). |
| M4 | 2026-11-28 | Done. gdk-pixbuf 2.44.8 (loaders built in, including `others`, so no `loaders.cache`), graphene 1.10.8, libepoxy 1.5.10, GTK 4.24.1 (win32 backend, Vulkan off), gtkmm 4.24.0. Build 13 min (GTK needs harfbuzz with `glib`, which rebuilt harfbuzz, pango and pangomm). `smoke_gtkmm` (window with label, themed icon, entry, button; uses `<gtkmm.h>`, which compiles fine) runs through the new `scripts/gui-smoke.ps1` in the autologon desktop session; the screenshots of Debug and Release show the window correctly, GTK picks `GskCairoRenderer` (no GPU). Findings: (1) GTK crashes at startup in session 0 (over SSH): `gtk_settings_get_for_display` dereferences a missing display. GUI programs must run through `gui-smoke.ps1`; Inkscape's CLI exports in M8 may hit the same if they initialize GTK. (2) `GApplication` needs `gdbus.exe` next to the GLib DLL ("win32 session dbus binary not found"); builds copy it like the gspawn helpers (release build for both variants). (3) GTK's GSettings schemas are installed as XML only; Inkscape's build must run `glib-compile-schemas` (M8). (4) No icon theme port in vcpkg; GTK's built-in symbolic icons work, Inkscape brings its own themes (M8). A reinstall restores all 50 packages in 2.9 s (cache 0.42 GB). |
| M5 | 2026-11-28 | Done. Boost 1.92.0 as the 30 individual ports for the libraries Inkscape includes (from a scan of `src/`; py2geom and adaptagrams tests excluded), `boost-asio` without default features, `boost-stacktrace[windbg]`; gsl 2.8, lcms 2.19.1, double-conversion 3.4.0, bdwgc 8.2.12, gtest 1.18.0, and potrace 1.16 as a new port (library only, own CMakeLists, DLL exports from upstream's `libpotrace-export.sym`). Build 5 min (88 packages, mostly header-only Boost). `smoke_inkdeps` finds everything as Inkscape does (`find_package(Boost 1.19.0 COMPONENTS stacktrace_windbg)`, FindGSL, double-conversion CMake config, pkg-config `lcms2`/`bdw-gc`, `find_library(potrace)`) and uses the same headers; `smoke_gtest` runs a GoogleTest test. The smoke tests now run Debug and RelWithDebInfo (the configurations of the Inkscape presets) instead of Release: CMake's Release has no PDB, so WinDbg stack traces show only addresses. The whole core set (138 packages) restores from the cache in 8 s; cache 0.48 GB, installed 1.36 GB. Full core build from scratch: about 65 min on `cpu.huge`. |
| M6 | 2026-11-28 | Done. Inkscape's CMake configures with MSVC in all three presets (`msvc-relwithdebinfo` and `msvc-debug` with Ninja, `msvc-vs` with the Visual Studio generator on the pinned Build Tools), all optional features off, all dependencies found by Inkscape's own checks. Superproject series (7): don't assume MinGW on Windows (environment, windres, InstallMSYS2.cmake); GCC-only flags and `-l` link items only for GCC/Clang; MSVC settings (`/utf-8 /bigobj /permissive- /Zc:__cplusplus /Zc:preprocessor`, `_USE_MATH_DEFINES`, `NOMINMAX`, `CMAKE_WINDOWS_EXPORT_ALL_SYMBOLS`); GUI executables via `WIN32_EXECUTABLE`; `G_DISABLE_ASSERT` per configuration; two upstream bugs (`$<BOOL:WITH_CAPYPDF>` tested the string, not the variable; dist targets depend on `install/strip`, which only exists with a strip tool). Submodule series: 2geom, libdepixelize, libuemf pass `-Wall`-style flags only to GCC/Clang (MSVC reads `-Wall` as `/Wall`). New scripts: `prepare-inkscape.ps1`, `export-patches.ps1`, `write-presets.ps1` + `presets/CMakeUserPresets.json.in`, `build-inkscape.ps1`. Findings: (1) some upstream files are committed with CRLF; patches need `-text`, `core.autocrlf=false` and `git am --keep-cr`. (2) Changing line endings of overlay port files changes their vcpkg ABI and rebuilds dependents (happened once on the devbox); CLI and toolchain installs compute the same ABIs. (3) For M7: with the Visual Studio generator, pkg-config and `find_library` results are release-only, so its Debug configuration links release C++ libraries (glibmm, gtkmm, …); the Ninja presets are not affected. Needs a debug mapping before the `.sln` Debug build. (4) The internal libraries are DLLs exporting all symbols; whether that holds (data symbols, 65535-export limit) shows at link time in M7. |
| M7 | 2026-11-29 | Done. `inkscape_base.dll`, `inkscape.exe`, `inkscape.com`, `inkview.exe` and `inkview.com` compile and link in Debug and RelWithDebInfo (Ninja), and in the Debug configuration of the `msvc-vs` solution; `inkscape.com --version` runs in all three. 69 test executables link against the DLL (what fails is the unit-test infrastructure: three unit-test libraries, four test sources, and the tests built on them); a sample of them runs (`test_object-set`, `test_sp-object`, `test_rebase-hrefs` pass, `test_store` and `test_svg-extension` fail, triage in M8). Full build on `cpp.huge` with cached dependencies: RelWithDebInfo 5 min, Debug 5 min, `msvc-vs` Debug 9 min (MSBuild, `-Jobs 4`). Superproject series now 21 patches, submodule series 2geom 1, libcroco 2 (new), libdepixelize 1, libuemf 3. Findings and fixes: (1) cairomm 1.19 added the win32 headers to `cairomm.h`, which pulls `windows.h` into every file through `display/cairo-utils.h` (cairomm 1.18, which MSYS2 has, doesn't); the overlay port leaves them out again. (2) `CMAKE_WINDOWS_EXPORT_ALL_SYMBOLS` exports 155920 symbols from `inkscape_base`, more than a DLL can have (LNK1189). MSYS2's `libinkscape_base.dll` (1.4.4) exports 38287: GNU ld leaves out nearly all inline functions and template instantiations (about 900 `std::` symbols against 106000). The new `CMakeScripts/msvc-export-def.py` exports what the objects define themselves (non-COMDAT and no-duplicates COMDAT sections): 13273 symbols, 191 of them variables. Variables used outside the DLL need `__declspec(dllimport)` with MSVC (`INKSCAPE_BASE_DATA`); so far `Preferences::_instance`, `GC::Core::_ops`, `Extension::db`, and `DocPerCaseTest::_doc` in the tests' DLL (DESIGN principle 11). A static `inkscape_base` worked too, but every test would carry a full copy. (3) Source: iterators assumed to be pointers (`string_view`, `std::array`); POSIX functions (`strcasecmp`, `mkdir`, `S_IRWXU`, `ssize_t`, `<unistd.h>`); GNU extensions (named variadic macros, compound literals, also in libuemf's headers, `__PRETTY_FUNCTION__`); MSVC rejecting `std::to_array({T{...}, {...}})`, elision in `?:` with a non-copyable class, protected access from a nested class; two string literals over 16380 bytes; an internal compiler error in `PencilToolbar::_flattenLPE`; `windows.h` macros (`IN`, `OUT`); `class`/`struct` mismatches in forward declarations, which MSVC encodes in mangled names; libavoid's `dllimport` headers and its MFC `ASSERT` in Debug. (4) CMake: `python3` doesn't exist on Windows (FindPython3 now); libcroco linked `-L`/`-l` flags and libm; MSVC's linker added a second manifest; `inkscape.com` and `inkscape.exe` shared one `.ilk`; `/MP` for Visual Studio generators. (5) `msvc-vs` Debug links the debug libraries through `cmake/debug-libraries.cmake` (DESIGN, overview); three C import libraries stay release (`glib-2.0`, `intl` from autotrace's directory, `charset` from vcpkg's iconv wrapper), which is harmless because their debug and release DLLs have the same names. New: `build-inkscape.ps1 -KeepGoing`. The primary devbox was deleted after M7; its binary cache (751 MB, 160 packages) is kept locally in `.cache/vcpkg-cache.7z` for the next box. |
| M8 | 2026-11-29 | Done. Inkscape runs from an install prefix in RelWithDebInfo and Debug (Ninja): `inkscape.com --version` and the PNG export of `tests/inkscape-smoke/*.svg` (shapes, text, filters; new `tests/run-inkscape-smoke.ps1`) work over SSH, and the GUI shows the main window with a document (`scripts/gui-smoke.ps1`). `ctest` (740 tests, 4 disabled upstream) passes 718 in RelWithDebInfo, 22 fail; Debug the same; triage below and in the open items. Two `cpu.huge` boxes ran the same commands; box 2 from scratch with the restored binary cache (dependencies 27 s from the cache on box 1; 5 min on box 2 for the patched GTK). Superproject series now 29 patches, submodule series unchanged. Install (`build-inkscape.ps1 -Install`, prefix `build\<preset>\inkscape`, about 245 MB): the new `CMakeScripts/InstallVcpkg.cmake` installs the DLLs the executables load (CMake runtime dependency set over the vcpkg `bin` of the variant), GLib's helpers, the compiled GSettings schemas, fontconfig's `etc\fonts` and the compiler's C++ runtime app-local (`InstallRequiredSystemLibraries`; box 2 couldn't resolve `VCRUNTIME140_1.dll` otherwise); `compileall` only runs with a bundled Python. Inkscape's own icon themes render without librsvg. Runtime fixes: (1) GTK crashed in session 0 (SSH, services, CI): without the Text Services Framework GDK has no input-language sink and dereferences NULL reading `gtk-im-module`; new `gtk` overlay port with the fix (still in GTK main). (2) An MSVC code generation bug: inside a class that introduces a vtable pointer, `&C::member` evaluates 8 bytes short (as if there were no vtable pointer); `DrawingItem`'s Boost.Intrusive `member_hook` linked children at the wrong offset and overwrote vtable pointers. `DrawingItem` uses a base hook now; `SPObject` (vtable pointer from a base) is unaffected. (3) `typeid(*this)` in a mem-initializer (`CellRendererItemIcon`) reads the uninitialized vtable pointer with MSVC. (4) MSVC treats bit-fields of unscoped enums without fixed type as signed: `SPMarker::orient_mode` read `auto-start-reverse` (2) back as -2 and `SPPattern` units read `objectBoundingBox` (1) as -1; fixed underlying type `unsigned char`. (5) Upstream bugs found by MSVC's debug STL: `pop_back()` invalidating a loop iterator (`SPItem::invoke_hide`, `DrawingPattern`), `set_difference` on a range sorted by score instead of by pointer (`Drawing::_pickItemsForCaching`, wrong results in every build), dereferencing `end()` of an empty string (`Layout::Calculator`). (6) M7 had linked against a stale static `2geom.lib`: the 2geom DLL exports nothing, so the linker writes no import library; it gets `WINDOWS_EXPORT_ALL_SYMBOLS` (7613 exports). Tests: the unit-test libraries export with the `.def` generator, `Statics::instance` is marked `INKSCAPE_BASE_DATA` (`INKSCAPE_BASE_DLL` now comes from `inkscape_msvc_export_definitions()`), mocks for Windows-only gaps, ctest's cleanup uses `cmake -E rm`, the bitmap comparisons use `awk` instead of `bc`. New `tests/run-inkscape-ctest.ps1` (Git for Windows' bash and POSIX tools, ImageMagick 7.1.2-36 from `bootstrap.ps1`). Failures: 11 EMF checks compare against references from 2020 that predate the 1/100 mm EMF header (Nov 2025): our output differs only in the header frame and the version string, and ImageMagick on Linux can't read EMF, so only Windows compares them; the WMF check is presumably the same (not checked). XAML export and 3 `regression-*` checks need Python with lxml (M11), `actions-open-page` needs PDF import (M10a). `test_split-path`: its Windows-only part never compiled upstream and disagrees with the implementation. Open: `test_lpe` (gears LPE, 84 nodes instead of 79), 3 rendering tests with color and SVG-in-OpenType fonts. Six CLI tests that share output files fail now and then in parallel runs. Devboxes: (a) vcpkg drops a Visual Studio instance whose version equals another one's (`SortedVector` dedup ignores the path); Community came out at exactly the pinned Build Tools version, and on box 1 vcpkg kept Community and rejected `VCPKG_VISUAL_STUDIO_PATH` (box 2 kept the Build Tools). The compilers were byte-identical, so box 1 used Community (DEVELOPMENT.md). (b) Box 1 was brute-forced over SSH from the internet; Windows OpenSSH then failed with "unable to generate sshd virtual token" and reset all connections, repeatedly even after reboots. Password authentication off and the firewall restricted to our address on both boxes. |

## Open items

Collected from the log above; each names the milestone that has to resolve it.

| Item | Where | For |
| --- | --- | --- |
| The build tree doesn't run on its own: no `share\inkscape` (Inkscape falls back to its compile-time data dir), no GLib helpers next to the GLib DLL (DESIGN principle 9; `gdbus.exe` missing gives "win32 session dbus binary not found"), no compiled schemas, no `FONTCONFIG_PATH` (principle 10). The install prefix has all of it; decide for F5 between the two (see M9). | Inkscape CMake / launch environment | M9 |
| `bootstrap.ps1` sets `VCPKG_VISUAL_STUDIO_PATH` to the Build Tools, which vcpkg doesn't see when Community has exactly the same version and vswhere lists Community first (DEVELOPMENT.md). Decide: install only the Build Tools on build boxes, detect the clash in `bootstrap.ps1`, or report it to vcpkg-tool. | `bootstrap.ps1` | M9 |
| `test_lpe` fails for the gears LPE (`path2623`: 84 nodes instead of 79) in RelWithDebInfo and Debug. Compare with a MinGW build; floating-point differences are a guess. | runtime | M9 |
| `render_color-font-test`, `render_text-svg-glyph-custom` and `render_text-gzipped-svg-glyph` render color and SVG-in-OpenType glyphs differently from the references (FreeType has its default features: PNG, zlib, bzip2, brotli). | runtime | M9 |
| Text: the single spaces between `<tspan>`s of one line are missing in `tests/inkscape-smoke/text.svg` ("GrüßeΚαλημέραПривет"). Compare with a MinGW build before calling it a bug. | runtime | M9 |
| Upstream reports (the user decides): the GTK session 0 crash (`gtk` overlay port); the MSVC pointer-to-member bug (Developer Community, with a minimal repro); vcpkg-tool's dedup of Visual Studio instances; Inkscape: the four MSVC portability fixes and the three debug-STL bugs of M8, the stale EMF references, `test_split-path`'s Windows part, and the CLI tests that share output files. | upstream | any |
| Six CLI tests that write the same output files fail now and then under `ctest --parallel`; `tests/run-inkscape-ctest.ps1 -Jobs 1 -CtestArguments --rerun-failed` reruns them. | test sources (upstream) | any |
| The install prefix also gets `include\` and `lib\` (2geom's headers and import libraries, `inkscape_base.lib`). Packages leave them out. | packaging | M13 |
| `class`/`struct` mismatches in forward declarations that still link (e.g. `InkscapeApplication`, `Inkscape::XML::Document`); M8's tests hit none. Fix when the linker names one. | Inkscape source patch | any |
| The version string shows the committer date of the prepared commit, which `prepare-inkscape.ps1` fixes to 2000-01-01 ("Inkscape 1.5-dev (0f8c257d2, 2000-01-01, custom)"). Use the date of the pinned upstream commit instead. | `prepare-inkscape.ps1` | M9 |
| `msvc-vs` is built in Debug only so far; RelWithDebInfo and the IDE build follow with the developer setup. | presets | M9 |

## Plan

### M0 – Repo and devbox foundation

- **Local:** git init, `.gitignore` (justfile, .devbox/, work/, .cache/), README/docs skeleton, the local justfile, `vcpkg-configuration.json`.
- **Primary devbox:** `cpu.huge`, 200 GB.
- **`bootstrap.ps1`:** installs VS 2022 Community (C++ workload, Windows SDK, CMake), git, Python 3, 7-Zip and Ninja. It also clones vcpkg at the baseline commit, sets up the binary-cache folders and configures autologon.
- *Done:* on a fresh box, `bootstrap.ps1` + `vcpkg install zlib:x64-windows` succeeds, and a second run of `bootstrap.ps1` changes nothing.

### M1 – Base C libraries

- Ports: zlib, bzip2, brotli, libpng, libjpeg-turbo, libtiff, freetype, expat, pcre2, libffi, libiconv, gettext (libintl), libxml2, libxslt, ICU.
- *Done:* debug and release variants install from the manifest, the `.pc` files resolve, and a second run is restored from the cache.

### M2 – GLib and C++ base

- Ports: glib (with its tools: schemas/resources compilers, gdbus, gspawn helpers), libsigcpp, glibmm/giomm.
- *Done:* a glibmm test program builds and runs in Debug and in Release.

### M3 – Text and 2D graphics

- Ports: pixman, fontconfig, fribidi, harfbuzz (+ `harfbuzz-cairo`), cairo (win32 + freetype + fontconfig), pango **with pangoft2** (possibly an overlay port), cairomm, pangomm.
- fontconfig runtime config points at `C:\Windows\Fonts`.
- *Done:* a test program renders text through pangoft2 to a PNG.

### M4 – GTK4 and gtkmm4

- Ports: gdk-pixbuf (loaders + loaders.cache), graphene, libepoxy, gtk (Vulkan off), gtkmm.
- *Done:* a gtkmm hello-world window shows in the screenshot, in Debug and in Release.

### M5 – Remaining required dependencies

- From vcpkg: boost (headers, stacktrace windbg), gsl, lcms, double-conversion, bdwgc, gtest.
- **potrace** as an overlay port with a small CMakeLists.txt for the library only.
- Readline stays off.
- *Done:* the manifest's core feature set is fully installed and cached.

### M6 – Inkscape CMake for MSVC, plus presets

- **Patch series:**
  - Put the GCC-only flags behind compiler checks.
  - MSVC flags: `/utf-8 /bigobj /permissive- /Zc:__cplusplus /Zc:preprocessor /EHsc`, `_USE_MATH_DEFINES`, `NOMINMAX`.
  - Link the Windows libraries by name.
  - Make the Find modules (Potrace/Intl/Iconv) work with the vcpkg layout.
  - Make the build work with multiple configurations, using generator expressions instead of `CMAKE_BUILD_TYPE` branches.
  - Put `InstallMSYS2.cmake` behind a MinGW check.
- **`presets/inkscape-msvc.json`:** presets for `msvc-vcpkg` (from source) and `msvc-devlibs`, each with Ninja (Debug and RelWithDebInfo) and with the VS generator.
- *Done:* configure succeeds with every optional feature OFF, using both generators.

### M7 – Compile and link Inkscape core

- Fix the compile errors in `src/` and the submodules (2geom, libcroco, libuemf, libdepixelize): VLAs, GNU attributes and builtins, POSIX headers, `__PRETTY_FUNCTION__`, dllexport and so on.
- Each fix becomes a small commit on `msvc` and goes into `patches/inkscape/`.
- *Done:* `inkscape.exe` and `inkscape.com` link in Debug and RelWithDebInfo.

### M8 – Run Inkscape (core)

- Install into a prefix: DLLs, compiled GSettings schemas, loaders.cache, fontconfig conf, share/inkscape, icons, themes.
- Fix runtime bugs (data paths, the window not showing, fonts). The IDE debugger on the primary box helps here.
- *Done:*
  1. `inkscape --version` and CLI PNG export of `tests/*.svg` work over SSH.
  2. The GUI screenshot shows the main window with a document open.
  3. `ctest` has run, with failures triaged and written down.

### M9 – Developer experience v1 (core features)

- **`setup-dev.ps1`:** checkout + `git am`, writes `CMakeUserPresets.json` with an `include` of our presets, and writes `.vs/launch.vs.json` with the debug environment (PATH to the dependency bin folders, `INKSCAPE_DATADIR`, `XDG_DATA_DIRS`, `GSETTINGS_SCHEMA_DIR`, `GDK_PIXBUF_MODULE_FILE`, `FONTCONFIG_FILE`). The same environment goes into `VS_DEBUGGER_ENVIRONMENT` for the generated `.sln`. Decide here whether F5 starts the build-tree exe with environment variables or an installed prefix that a post-build install step keeps current.
- **First devlibs:** `export-devlibs.ps1` produces devlibs-core, built with VS 2022 v143, both variants.
- *Done:* on a fresh box with only VS and `setup-dev.ps1 -Devlibs`:
  1. Open Folder → pick the preset → Build → F5. A breakpoint in Inkscape code (for example a tool's event handler) is hit, and you can step into gtkmm in Debug.
  2. The same works through the generated `inkscape.sln`.
  3. A second box with VS 2026 builds against the same devlibs.
  4. Configure-to-first-run time is recorded.
  5. **Debug vs RelWithDebInfo benchmark:** startup time, opening a large SVG (complex paths, filters, clips) and zoom/pan redraw times, in both configurations. The recommendation in docs/MANUAL.md is based on these numbers.

### M10 – Optional features, one sub-milestone each, each switched on as a vcpkg feature + CMake option and checked

- **10a – PDF:** poppler (glib + cairo) and capypdf (internal submodule or an overlay port). *Done:* PDF import and export.
- **10b – librevenge family:** new overlay ports for librevenge, libwpg, libvisio and libcdr (own CMakeLists; deps boost/ICU/lcms2/zlib/libxml2; gperf on the host if needed; LibreOffice's MSVC makefiles as a reference). *Done:* import of .wpg, .vsdx and .cdr samples.
- **10c – Raster:** GraphicsMagick. *Done:* the raster extensions/filters work.
- **10d – Editor widgets:** gtksourceview5 overlay (meson), and libspelling + enchant (+ hunspell) overlay ports. *Done:* the XML editor and spell check work.
- **10e – Translations:** NLS with gettext tools on the host, msgfmt for the po submodule. *Done:* the German UI comes up.
- **10f – Extra pixbuf loaders:** webp, libheif, libjxl. *Done:* those formats import.

### M11 – Python extensions runtime

- Embeddable CPython (python.org, built with MSVC) + the official package set from PyPI wheels: lxml, numpy, pillow, cssselect, tinycss2, scour, pyserial, requests, …
- PyGObject built against our glib/gtk with gobject-introspection from vcpkg.
- `setup-dev.ps1` puts it into the developer setup as well.
- *Done:* bundled extensions run from the CLI and from the GUI, including one that uses GTK.

### M12 – Devlibs release (full feature set)

- `export-devlibs.ps1` with every feature on, versioned as `inkscape-devlibs-msvc-x64-<date>`, with a checksum.
- Decide the hosting here: release assets of wherever this repo will be hosted.
- `setup-dev.ps1 -Devlibs` downloads and checks it.
- *Done:* the M9 check passes again with full features, on a fresh box.

### M13 – Portable dist and 7z archive

- `package.ps1`: release variant only. It collects the runtime DLL closure (`file(GET_RUNTIME_DEPENDENCIES)` or a dumpbin walk), the app-local VC++ runtime, share data, schemas, loaders.cache, fontconfig, icons and Python, then writes `inkscape-<ver>-msvc-x64.7z`.
- *Done:* on a fresh box **without VS**, unpack, run the CLI exports, check the GUI screenshot, and run an extension.

### M14 – Reproducibility and docs

- Full from-scratch build on a fresh box with an empty cache using only the repo scripts. Record time and size.
- docs/MANUAL.md (developer guide: prerequisites, setup-dev, presets, debugging, refreshing devlibs), docs/DEVELOPMENT.md (maintaining ports and patches, bumping the Inkscape commit and vcpkg baseline), docs/OPERATIONS.md (devboxes, releases).
