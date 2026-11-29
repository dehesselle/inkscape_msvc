# Development

This document covers how this repository is worked on: provisioning a Windows build machine, building and testing the dependencies, and building and testing Inkscape.

## Build machine

All builds run on a Windows machine provisioned by [scripts/bootstrap.ps1](../scripts/bootstrap.ps1). Run it elevated:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\bootstrap.ps1
```

It installs:

- **Visual Studio 2022 Build Tools 17.14.45** (MSVC 14.44) from Microsoft's fixed-version bootstrapper. This is the compiler for vcpkg and all our builds. It is pinned because vcpkg's binary cache keys include a hash of the compiler binary, and devlibs must always come from the same toolset.
- **Visual Studio 2022 Community** as the IDE, following its release channel (Microsoft offers no fixed-version Community bootstrapper). `-NoIde` skips it.
- Git, Python and 7-Zip at pinned versions. Inkscape's build runs Python scripts (found by CMake's FindPython3).
- ImageMagick (portable, in `C:\Program Files\ImageMagick`, with `convert.exe` added) for Inkscape's CLI and rendering tests. It is not on PATH, because Windows has a `convert.exe` of its own.
- Debugging Tools for Windows (`cdb.exe` in `C:\Program Files (x86)\Windows Kits\10\Debuggers\x64`) from the Windows SDK installer, to get stack traces of crashes over SSH, e.g. `cdb -g -G -c "g; kn 30; q" program.exe`.
- vcpkg in `C:\vcpkg`, checked out at the baseline from [vcpkg-configuration.json](../vcpkg-configuration.json).

It sets these machine environment variables:

| Variable | Value |
| --- | --- |
| `VCPKG_ROOT` | `C:\vcpkg` |
| `VCPKG_DOWNLOADS` | `C:\vcpkg-downloads` |
| `VCPKG_DEFAULT_BINARY_CACHE` | `C:\vcpkg-cache` |
| `VCPKG_BINARY_SOURCES` | `clear;files,C:\vcpkg-cache,readwrite` |
| `VCPKG_VISUAL_STUDIO_PATH` | the Build Tools installation, so vcpkg ignores the newer Community toolset |

It also enables long paths and adds Defender exclusions for the build folders. With `-AutologonPasswordFile <file>` it configures autologon, so GUI programs can be started in an interactive desktop session for screenshots. A second run reports `Changes: none`.

The compiler hash in vcpkg's cache keys depends on the compiler binary, not its install path: a box with the same Build Tools version gets cache hits from another box's cache.

When Community installs at exactly the Build Tools version, vcpkg fails with "Unable to find a valid Visual Studio instance": it drops instances whose version equals another one's, regardless of their path, and keeps only one of the two. The compilers are then byte-identical, so pointing `VCPKG_VISUAL_STUDIO_PATH` at the Community installation works and keeps the cache hits (until Community updates; a bootstrap run sets the variable back).

Visual Studio's developer environment sets `VCPKG_ROOT` to the copy of vcpkg bundled with Visual Studio. [scripts/VsDevShell.ps1](../scripts/VsDevShell.ps1) (`Enter-InkscapeVsDevShell`) enters the developer environment of `VCPKG_VISUAL_STUDIO_PATH` and keeps our `VCPKG_ROOT`.

## Building the dependencies

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-deps.ps1 [-Features <f1>,<f2>]
```

[scripts/build-deps.ps1](../scripts/build-deps.ps1) runs vcpkg in manifest mode for `x64-windows` (debug and release) and installs into `vcpkg_installed\`. The vcpkg output goes to `logs\deps-<timestamp>\vcpkg-install.log` (or `-LogDir`). When a port fails, the logs of the failed port are copied from vcpkg's buildtrees into the same folder.

## Testing the dependencies

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-deps-smoke.ps1
```

[tests/run-deps-smoke.ps1](../tests/run-deps-smoke.ps1) builds [tests/deps-smoke](../tests/deps-smoke) with the vcpkg toolchain in Debug and RelWithDebInfo (the configurations of the Inkscape presets; plain Release has no PDB, so stack traces lack names), finds the libraries the way Inkscape does (pkg-config modules, FindIconv, FindIntl), runs the programs, which call into every library, and checks that each configuration loads the DLLs of the matching variant. Each program's output goes to `<name>.log` in its build folder, and the rendered PNGs of `smoke_text` and `smoke_textmm` land there too.

## Inkscape and its patch series

The MSVC fixes for Inkscape are `git format-patch` series in [patches/inkscape](../patches/inkscape): `*.patch` for the superproject, `<submodule path>/*.patch` for submodules (see [DESIGN.md](DESIGN.md) for how they are applied).

Prepare a checkout (clone if needed, apply the series, branch `msvc`) and configure or build it:

```powershell
scripts\prepare-inkscape.ps1 -InkscapeDir C:\work\inkscape
scripts\build-inkscape.ps1 -InkscapeDir C:\work\inkscape -Preset msvc-relwithdebinfo [-Build [-KeepGoing]] [-Install] [-Fresh]
```

[scripts/build-inkscape.ps1](../scripts/build-inkscape.ps1) enters the MSVC developer environment, regenerates `CMakeUserPresets.json` ([scripts/write-presets.ps1](../scripts/write-presets.ps1)) and runs `cmake --preset`; with `-Build` also `cmake --build` (`-KeepGoing`: Ninja continues after errors, to collect all compile errors in one run; `-Configuration Debug` for `msvc-vs`), and with `-Install` also `cmake --install` into `build\<preset>\inkscape` (`msvc-vs`: `build\msvc-vs\inkscape-<configuration>`). The install prefix is self-contained: the dependency DLLs, GLib's helpers, compiled GSettings schemas and fontconfig's `etc\fonts` come from vcpkg (see [DESIGN.md](DESIGN.md)). Logs go to `logs\inkscape-<preset>\` (or `-LogDir`). Presets: `msvc-debug` and `msvc-relwithdebinfo` (Ninja), `msvc-vs` (Visual Studio solution with Debug and RelWithDebInfo; on build machines it uses the pinned Build Tools through `CMAKE_GENERATOR_INSTANCE`).

To change a patch, edit the maintainer working copy `work\inkscape` (gitignored), on branch `msvc` in the superproject and in each submodule you change:

1. Commit changes in the superproject and in submodules separately. Never `git commit -a` in the superproject: it stages the changed submodule pointers.
2. Run `scripts\export-patches.ps1` (defaults to `work\inkscape`). It rewrites `patches\inkscape` and refuses superproject commits that change submodule pointers.
3. Commit this repository and run `prepare-inkscape.ps1` on the build machine.

## Testing Inkscape

```powershell
tests\run-inkscape-smoke.ps1 -Prefix C:\work\inkscape\build\msvc-relwithdebinfo\inkscape
tests\run-inkscape-ctest.ps1 -BuildDir C:\work\inkscape\build\msvc-relwithdebinfo [-Jobs 1] [-CtestArguments --rerun-failed]
```

[tests/run-inkscape-smoke.ps1](../tests/run-inkscape-smoke.ps1) runs an installed Inkscape (`build-inkscape.ps1 -Install`) with the caller's environment: `--version` and a PNG export of each [tests/inkscape-smoke](../tests/inkscape-smoke) SVG (shapes, text, filters), which must have the SVG's size and more than one color. Output and PNGs go to `logs\inkscape-smoke\<preset>\`.

[tests/run-inkscape-ctest.ps1](../tests/run-inkscape-ctest.ps1) runs Inkscape's ctest suite in a build tree (build the tests first with `build-inkscape.ps1 -Build -Target tests`). It sets `FONTCONFIG_PATH` (DESIGN principle 10) and puts ImageMagick and Git for Windows' `usr\bin` (bash and the POSIX tools of the CLI and rendering test scripts) on PATH for the run. Logs and a JUnit report go to `logs\inkscape-ctest\<preset>\`. Some CLI tests write the same output files and fail now and then when run in parallel; rerun failures with `-Jobs 1 -CtestArguments --rerun-failed`.

## GUI programs

Programs started over SSH run in session 0, which has no desktop: windows they open aren't visible. (GTK also crashed there at startup; the `gtk` overlay port fixes that, so Inkscape's command line works over SSH.) [scripts/gui-smoke.ps1](../scripts/gui-smoke.ps1) runs a program in the interactive session of the autologon user through a scheduled task, saves a screenshot after `-WaitSeconds`, and reports the program's output and exit code:

```powershell
scripts\gui-smoke.ps1 -Exe build\deps-smoke\Release\smoke_gtkmm.exe `
    -Environment GTK_SMOKE_SECONDS=15 -Screenshot C:\work\logs\gtkmm.png
```

Pass the environment explicitly: the scheduled task does not inherit the caller's. The desktop must be the active console session; an RDP connection takes it over. `tests\run-deps-smoke.ps1` runs its GUI programs this way.

## Remote devboxes

We build on Exoscale Windows devboxes and edit code locally. Our private justfile (not committed) has the recipes:

| Recipe | Purpose |
| --- | --- |
| `just bootstrap <alias>` | copy `bootstrap.ps1` to the box and run it |
| `just sync <alias>` | copy the committed `HEAD` of this repo to `C:\work\inkscape_msvc` on the box |
| `just run <alias> <command>` | run a PowerShell command in `C:\work\inkscape_msvc` on the box |

## Milestones

The milestone plan and the log of results are in [milestones.md](milestones.md).
