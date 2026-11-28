# Design

This document describes how the MSVC build of Inkscape is put together and why.

## Overview

```text
inkscape_msvc (this repo)                       Inkscape checkout (scripts/prepare-inkscape.ps1)
├── vcpkg.json + vcpkg-configuration.json       ├── branch msvc = inkscape.commit + patches/inkscape/*.patch
├── ports/                (overlay ports)       ├── src/3rdparty/<sub>: branch msvc = recorded commit
├── patches/inkscape/     (MSVC patch series)   │                       + patches/inkscape/src/3rdparty/<sub>/*.patch
│   └── <submodule path>/ (submodule series)    ├── CMakeUserPresets.json  (generated, untracked)
├── presets/CMakeUserPresets.json.in ─generate─>└── build/<preset>/        (untracked)
├── cmake/debug-libraries.cmake (included by the msvc-vs preset)
└── scripts/
```

- **Dependencies** are built by vcpkg in manifest mode, using the manifest in this repository. Upstream ports are pinned by the baseline in `vcpkg-configuration.json`. Ports that upstream lacks, or that need changes, live in `ports/` as overlay ports.
- **Inkscape** is built by its own CMake. `scripts/write-presets.ps1` generates `CMakeUserPresets.json` in the Inkscape checkout from `presets/CMakeUserPresets.json.in`: the vcpkg toolchain, this repository's manifest and installed tree, and the Inkscape options. Visual Studio's *Open Folder* reads it; the `msvc-debug` and `msvc-relwithdebinfo` presets use Ninja, `msvc-vs` generates a Visual Studio solution. The file is generated rather than included because it needs absolute paths (the vcpkg clone, this repository) that can't be written relative to the Inkscape checkout, and `$env{VCPKG_ROOT}` is unreliable: Visual Studio's developer environment points it at its bundled vcpkg.
- **Debug libraries in the Visual Studio solution.** The vcpkg toolchain puts the release variant first in the search paths when `CMAKE_BUILD_TYPE` is empty, as with every multi-configuration generator, so `pkg_check_modules()` and `find_library()` return release libraries for all configurations. The `msvc-vs` preset includes `cmake/debug-libraries.cmake` through `CMAKE_PROJECT_INCLUDE`. At the end of configure it rewrites those library paths into `$<CONFIG:Debug>` generator expressions that pick the `debug/lib` variant. The Ninja presets are single-configuration and get the right variant from the toolchain.
- **Source fixes** that Inkscape needs for MSVC are kept as `git format-patch` series: one for the superproject, one per changed submodule. `scripts/prepare-inkscape.ps1` applies each series onto the pinned commit (submodules: the commit the superproject records) in a temporary worktree, with fixed committer data, and then checks out the result on branch `msvc`. The same series always gives the same commit, and only files that differ are rewritten, so builds stay incremental. `scripts/export-patches.ps1` writes the series from a maintainer's working copy.
- **Developers get the dependencies** either as a prebuilt devlibs archive (`vcpkg export`, which carries its own toolchain file) or by letting vcpkg build them from source on first configure.

## Core principles

1. **No MSYS2 in any result.** No MinGW compiler, runtime or DLL may end up in a build or archive. vcpkg may use the msys2 tools it downloads privately (bash and make for configure scripts of autotools ports, pkgconf to fix up `.pc` files in every port), because they do not end up in the produced binaries.
2. **Follow vcpkg conventions.** The standard `x64-windows` triplet, both debug and release variants, the vcpkg toolchain file, and manifest features. Developers who know vcpkg must find what they expect.
3. **Inkscape's CMake is the only build description.** No hand-written `.sln` or `.vcxproj`, so the Windows build cannot drift from everyone else's.
4. **Never modify tracked files of the Inkscape checkout outside the patch series.** Generated developer files (`CMakeUserPresets.json`, `.vs/`, `build/`) are untracked and listed in `.git/info/exclude`.
5. **Superproject patches never change submodule pointers.** A submodule change lives in that submodule's own series (`patches/inkscape/<submodule path>/`); a pointer to a commit that exists only locally could not be checked out anywhere else. `export-patches.ps1` refuses to export such commits.
6. **Patch series are byte-exact.** Some upstream files are committed with CRLF line endings, so `*.patch` files are `-text` (`.gitattributes`), Inkscape is checked out with `core.autocrlf=false`, and `git am --keep-cr` keeps the CRs in the patch lines.
7. **Devlibs are built with the oldest supported toolset (VS 2022, v143),** because the toolset that links must be at least as new as the toolset that built the libraries.
8. **Everything is pinned:** the vcpkg baseline, the Inkscape commit, the compiler (a fixed-version Visual Studio Build Tools, selected through `VCPKG_VISUAL_STUDIO_PATH`), and the tool versions in `scripts/bootstrap.ps1`. Bumping any of them is a deliberate, recorded step. A different compiler binary invalidates every binary cache entry.
9. **GLib's runtime helpers sit next to the GLib DLL.** GLib looks for them in the folder of `glib-2.0-0.dll`, so every build tree and package that runs GLib code copies them there:
   - `gspawn-win64-helper*.exe` start child processes (and with them every Python extension). GLib exchanges C runtime file descriptors with them, so they must match the variant: the debug helpers (`debug/tools/glib`, installed by our glib overlay port) for Debug builds, the release ones (`tools/glib`) otherwise.
   - `gdbus.exe` starts the session bus that `GApplication` uses. It talks over sockets, so the release build serves both variants.
10. **fontconfig finds its configuration through `FONTCONFIG_PATH` in build trees, and through the layout in packages.** fontconfig looks for `..\etc\fonts` next to its DLL. A package keeps that layout (`bin\`, `etc\fonts\`); build trees with app-local DLLs set `FONTCONFIG_PATH` to vcpkg's `etc\fonts`. `FONTCONFIG_FILE` is not enough, because `fonts.conf` includes `conf.d` by a relative path that fontconfig resolves against its configuration folder. Without `conf.d` there are no aliases, and `sans-serif` resolves to an arbitrary font.
11. **The DLLs export what they define, as with MinGW.** `inkscape_base` has no export annotations. GNU ld exports the symbols a MinGW DLL defines on its own, but MSVC's linker exports nothing, and CMake's `WINDOWS_EXPORT_ALL_SYMBOLS` exports every external symbol of every object file: 155920 for `inkscape_base`, more than the 65535 a DLL can have. Most of these are inline functions and template instantiations that each object carries a copy of. So the patch series runs `CMakeScripts/msvc-export-def.py` before linking. It reads the object files and exports only the symbols they define for themselves, about 13000: symbols in sections that aren't COMDATs, or COMDATs that must not have duplicates. Consumers compile their own copies of the rest from the headers. Two consequences:
   - With MSVC, code outside a DLL can use the DLL's variables only through a declaration with `__declspec(dllimport)`; MinGW imports them automatically. The variables used outside `inkscape_base` are marked with `INKSCAPE_BASE_DATA`. A missing mark shows up as an unresolved external symbol when the executable or test links.
   - A static variable in an inline function or a class template exists once per module (DLL or executable), as with MinGW for everything GNU ld doesn't export.
12. **Every script in `scripts/` runs on its own** on a Windows machine. Our devbox tooling (justfile, `.devbox/`) is private convenience and is not committed.
