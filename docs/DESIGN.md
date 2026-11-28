# Design

This document describes how the MSVC build of Inkscape is put together and why.

## Overview

```text
inkscape_msvc (this repo)                    Inkscape checkout (prepared by setup-dev.ps1)
├── vcpkg.json + vcpkg-configuration.json    ├── upstream source at inkscape.commit
├── ports/            (overlay ports)        ├── branch msvc = upstream + patches/inkscape/*
├── presets/inkscape-msvc.json  <──include── ├── CMakeUserPresets.json   (untracked)
├── patches/inkscape/ (MSVC patch series)    └── .vs/launch.vs.json      (untracked)
└── scripts/
```

- **Dependencies** are built by vcpkg in manifest mode, using the manifest in this repository. Upstream ports are pinned by the baseline in `vcpkg-configuration.json`. Ports that upstream lacks, or that need changes, live in `ports/` as overlay ports.
- **Inkscape** is built by its own CMake. The presets in `presets/inkscape-msvc.json` set the vcpkg toolchain, the manifest location, and the MSVC options. Visual Studio's *Open Folder* reads them through `CMakeUserPresets.json`, and the same presets can generate a Visual Studio solution.
- **Source fixes** that Inkscape needs for MSVC are kept as a `git format-patch` series and applied on top of a pinned upstream commit.
- **Developers get the dependencies** either as a prebuilt devlibs archive (`vcpkg export`, which carries its own toolchain file) or by letting vcpkg build them from source on first configure.

## Core principles

1. **No MSYS2 in any result.** No MinGW compiler, runtime or DLL may end up in a build or archive. vcpkg may use the msys2 tools it downloads privately (bash and make for configure scripts of autotools ports, pkgconf to fix up `.pc` files in every port), because they do not end up in the produced binaries.
2. **Follow vcpkg conventions.** The standard `x64-windows` triplet, both debug and release variants, the vcpkg toolchain file, and manifest features. Developers who know vcpkg must find what they expect.
3. **Inkscape's CMake is the only build description.** No hand-written `.sln` or `.vcxproj`, so the Windows build cannot drift from everyone else's.
4. **Never modify tracked files of the Inkscape checkout outside the patch series.** Generated developer files (`CMakeUserPresets.json`, `.vs/`) are untracked and listed in `.git/info/exclude`.
5. **Devlibs are built with the oldest supported toolset (VS 2022, v143),** because the toolset that links must be at least as new as the toolset that built the libraries.
6. **Everything is pinned:** the vcpkg baseline, the Inkscape commit, the compiler (a fixed-version Visual Studio Build Tools, selected through `VCPKG_VISUAL_STUDIO_PATH`), and the tool versions in `scripts/bootstrap.ps1`. Bumping any of them is a deliberate, recorded step. A different compiler binary invalidates every binary cache entry.
7. **GLib's runtime helpers sit next to the GLib DLL.** GLib looks for them in the folder of `glib-2.0-0.dll`, so every build tree and package that runs GLib code copies them there:
   - `gspawn-win64-helper*.exe` start child processes (and with them every Python extension). GLib exchanges C runtime file descriptors with them, so they must match the variant: the debug helpers (`debug/tools/glib`, installed by our glib overlay port) for Debug builds, the release ones (`tools/glib`) otherwise.
   - `gdbus.exe` starts the session bus that `GApplication` uses. It talks over sockets, so the release build serves both variants.
8. **fontconfig finds its configuration through `FONTCONFIG_PATH` in build trees, and through the layout in packages.** fontconfig looks for `..\etc\fonts` next to its DLL. A package keeps that layout (`bin\`, `etc\fonts\`); build trees with app-local DLLs set `FONTCONFIG_PATH` to vcpkg's `etc\fonts`. `FONTCONFIG_FILE` is not enough, because `fonts.conf` includes `conf.d` by a relative path that fontconfig resolves against its configuration folder. Without `conf.d` there are no aliases, and `sans-serif` resolves to an arbitrary font.
9. **Every script in `scripts/` runs on its own** on a Windows machine. Our devbox tooling (justfile, `.devbox/`) is private convenience and is not committed.
