# Known issues

This document lists the known test failures of the MSVC build, the limitations and open issues found while building it, and what hasn't been tested yet, each with its cause as far as it is known. Update it when an issue is found or fixed.

## Test results

### Known ctest failures

After the one-job rerun (`tests\run-inkscape-ctest.ps1 -Jobs 1 -CtestArguments --rerun-failed`), the same 15 checks fail in RelWithDebInfo and Debug, with all features. None of them is an MSVC defect in Inkscape's code.

| Check | Cause |
| --- | --- |
| 11 EMF checks: `cli_export-type_emf_check`, `cli_export-area-page_emf_check`, `cli_export-margin_*_emf_check` (7), `cli_export-ignore-filters_emf_check`, `cli_export-extension_emf_check` | The reference files date from 2020 and predate the 1/100 mm frame in Inkscape's EMF header (November 2025). Our output differs only in the header frame and the version string, so ImageMagick renders it 2 to 3 pixels smaller than the reference. ImageMagick on Linux can't read EMF, so only Windows builds compare these files. |
| `cli_export-area-page_wmf_check` | Upstream's `toColorRef()` (`src/extension/internal/metafile-print.cpp`, since the color model rework of April 2024) writes the alpha value into the reserved byte of each COLORREF, which must be 0. ImageMagick then draws the star's purple outline black; the 2020 reference has 0 there. The file is otherwise identical to the reference. Not MSVC-specific. |
| `test_split-path` | Its Windows-only part never compiled upstream (patch `Tests: Fix the UNC path check of split-path-test` fixes the compile) and disagrees with the implementation. |
| `test_lpe` | The gears LPE: `Gear::spawn()` takes a chained gear's number of teeth as `floor()` of a value that the test file puts exactly on whole numbers, so the C runtime's last bits decide (MSVC gives 13.999999999999998 and 2.9999999999999987, among others). A tolerance in the `floor()` fixes `path2623` but breaks `path2583`: the reference data encodes glibc's rounding. Upstream could move the test's gears off whole tooth counts. |
| `cli_pdfinput-XObj_layer_check` | The PDF has optional content groups that its page doesn't map, and Inkscape names their layers `OC1`, `OC2`, ... in the iteration order of poppler's `std::unordered_map<Ref, ...>` (`pdf-parser.cpp`). libstdc++ and MSVC's STL iterate differently, and the reference has libstdc++'s order. Upstream could number the groups in the order of the catalog's `/OCGs`. |

### Unit tests that run nothing

41 of the 108 unit-test programs register no test: the 41 `add_unit_test` programs (`colors-*`, `libnrtype-*`, `path-*`, `css-syntactic-decomposition-test`, `mod360-test`, `svg-length-test`, `svg-stringstream-test`, `treeify-test`, `util-units-test`, `version-test`). gtest prints "This test program does NOT link in any test case", exits 0, and ctest counts them as passed. With MSVC, googletest builds `gmock_main` from its own copy of gtest, so `gmock_main.dll` exports a complete gtest: the programs register their tests in `gtest.dll`, while `main()` in `gmock_main.dll` runs its own, empty registry. vcpkg's `gtest_main.dll` uses `gtest.dll` instead. Being fixed in [M20](milestones.md); the ctest failures above may grow once these programs run.

### Flaky tests

- CLI tests that write the same output files fail now and then under `ctest --parallel`, among them `cli_preserve-text_eps_build`, `cli_export-with-filters_eps_build` and the CapyPDF export `cli_pdfoutput-02-test-fills-build` (which crashed with 0xC0000409 in a parallel run and passed alone). Rerun the failures with one job.
- `test_sp-object-tags` hung once in a parallel run (one of six machines; 0.06 s of CPU in 5 minutes, killed by ctest's 300 s timeout) and passed alone in 0.1 s.
- `render_test-peppercarrot-text` in Debug runs close to ctest's 300 s timeout (237 s on 16 vCPUs; once 613 s for the export alone). It doesn't hang: the render threads are busy in the morphology filter, where every `std::deque::emplace_back` of the Debug STL orphans iterators under a global lock. RelWithDebInfo takes 2.5 s.

## Visual Studio solution (`msvc-vs`)

- **No tests in the solution.** Inkscape adds `testfiles` with `EXCLUDE_FROM_ALL`, and that directory has no `project()`. With a Visual Studio generator its targets get `.vcxproj` files but stay out of `inkscape.sln`, so neither Visual Studio nor `build-inkscape.ps1 -Preset msvc-vs -Build -Target tests` (MSBuild: "Project file does not exist") can build them. Build and run the tests with the Ninja presets.
- **Debug of the unit-test libraries links release libraries.** Built by hand from their `.vcxproj`, the Debug configuration of the unit-test libraries (`colors_unit_lib`, `libnrtype_unit_lib`) links some dependencies' release import libraries. `pkg_check_modules(... IMPORTED_TARGET ...)` runs in `testfiles\`, whose imported targets `VcpkgDebugLibraries.cmake` can't reach. Most of those DLLs have the same name in both variants, so the debug DLL loads anyway. FreeType and zlib don't (`freetyped.dll`, `zd.dll`): `libnrtype_unit_lib.dll` imports `freetype.dll` and `z.dll`, which the Debug build tree doesn't have, and its test programs fail to start (0xC0000135). Inkscape's own targets are right, and the Ninja presets are not affected.

## Inkscape

- **PDF import crashes on a font that poppler can't create:** `FontData::FontData` (`src/extension/internal/pdfinput/poppler-utils.cpp`, from `getPdfFonts()` in `PdfInput::open`) calls `GfxFont::isItalic()` on it unchecked. With poppler-data in the `pdf` feature, the CJK sample imports; any other font poppler fails on would still crash. Not MSVC-specific.
- **`class`/`struct` mismatches in forward declarations** that still link (e.g. `InkscapeApplication`, `Inkscape::XML::Document`). MSVC encodes the keyword in mangled names, so a function whose callers see the other keyword than its definition fails to link. None does so far; fix each one when the linker names it.
- **The extension manager's spinner stays visible** as an hourglass when Windows' animations are off (as on Windows Server): GTK 4.24 then uses its reduced-motion spinner (`sand-watch.svg`), which stays visible when stopped. inkman also stops it from a worker thread; moving that call to the main loop changed nothing.

## Dependencies

- **librsvg is vcpkg's 2.40.23,** the last C version (2018, unmaintained); current librsvg needs Rust (`cargo-c`). It serves the gdk-pixbuf SVG loader (SVG-in-OpenType glyphs).

## Builds

- **A configure from source failed twice without a reproducible cause:** once in Visual Studio (pkg-config found no libxslt, though `pkgconf` worked on its own) and once with `build-inkscape.ps1` in a fresh build folder (no pkg-config module found). The second log had no "Running vcpkg install", although the cache had the toolchain's entries, as if the toolchain's include guard (`VCPKG_TOOLCHAIN`) had been set. The next configure passed both times.

## Not tested yet

- `setup.cmd`'s interactive menu and prompts (SSH sessions aren't interactive; only `-Yes` is tested), choosing a GitHub release end to end, and the CI's release notes: there is no release yet. After the first release, check its notes and run `setup.cmd` in a desktop session on a fresh developer machine.
- A full build of the dependencies from source on a developer machine with Visual Studio 2026: its compiler gets no binary cache hits from the build machines. The same routing passed with Visual Studio 2022 and on a build machine.
