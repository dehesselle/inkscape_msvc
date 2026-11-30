# Development

This document covers how this repository is worked on: provisioning a Windows build machine, building and testing the dependencies, and building and testing Inkscape.

## Build machine

All builds run on a Windows machine provisioned by [scripts/bootstrap.ps1](../scripts/bootstrap.ps1). Run it elevated:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\bootstrap.ps1
```

It installs:

- **Visual Studio 2022 Build Tools 17.14.45** (MSVC 14.44) from Microsoft's fixed-version bootstrapper. This is the compiler for vcpkg and all our builds. It is pinned because vcpkg's binary cache keys include a hash of the compiler binary, and devlibs must always come from the same toolset. With the *C++ Clang Compiler for Windows* (clang-cl 19.1.5), which only the `libspelling` port uses (see [ports/README.md](../ports/README.md)).
- **Visual Studio 2022 Community** as the IDE, following its release channel (Microsoft offers no fixed-version Community bootstrapper), with the same components. `-NoIde` skips it. An installation that lacks a component of the list (one added later) gets it through the Visual Studio Installer's `modify`, which keeps its version.
- Git, Python and 7-Zip at pinned versions. Inkscape's build runs Python scripts (found by CMake's FindPython3).
- ImageMagick (portable, in `C:\Program Files\ImageMagick`, with `convert.exe` added) for Inkscape's CLI and rendering tests. It is not on PATH, because Windows has a `convert.exe` of its own.
- Debugging Tools for Windows (in `C:\Program Files (x86)\Windows Kits\10\Debuggers\x64`) from the Windows SDK installer. Building the dependencies needs their `srcsrv\srctool.exe`, which lists the source files of a PDB ([DESIGN.md](DESIGN.md), *Dependency sources*); `cdb.exe` gets stack traces of crashes over SSH, e.g. `cdb -g -G -c "g; kn 30; q" program.exe`.
- vcpkg in `C:\ink-vcpkg`, checked out at the baseline from [vcpkg-configuration.json](../vcpkg-configuration.json).

It sets these machine environment variables:

| Variable | Value |
| --- | --- |
| `VCPKG_ROOT` | `C:\ink-vcpkg` |
| `VCPKG_DOWNLOADS` | `C:\vcpkg-downloads` |
| `VCPKG_DEFAULT_BINARY_CACHE` | `C:\vcpkg-cache` |
| `VCPKG_BINARY_SOURCES` | `clear;files,C:\vcpkg-cache,readwrite` |
| `VCPKG_VISUAL_STUDIO_PATH` | the Build Tools installation (or a Visual Studio of the same version, see below), so vcpkg ignores the newer Community toolset |

It also enables long paths and adds Defender exclusions for the build folders. `-NoTestTools` skips ImageMagick, which only the tests need (the CI's devlibs job uses it). With `-AutologonPasswordFile <file>` it configures autologon, so GUI programs can be started in an interactive desktop session for screenshots. A second run reports `Changes: none`.

The compiler hash in vcpkg's cache keys depends on the compiler binary, not its install path: a box with the same Build Tools version gets cache hits from another box's cache.

When Community installs at exactly the Build Tools version, vcpkg would fail with "Unable to find a valid Visual Studio instance": it drops instances whose version equals another one's, regardless of their path, and keeps the first one vswhere lists, Community. `bootstrap.ps1` detects this: it checks that the two compilers are the same binary and then sets `VCPKG_VISUAL_STUDIO_PATH` to the instance vcpkg keeps, which gives the same compiler and the same cache hits. Once Community has updated, a bootstrap run sets the variable back to the Build Tools.

Visual Studio's developer environment sets `VCPKG_ROOT` to the copy of vcpkg bundled with Visual Studio. [scripts/VsDevShell.ps1](../scripts/VsDevShell.ps1) (`Enter-InkscapeVsDevShell`) enters the developer environment of `VCPKG_VISUAL_STUDIO_PATH` and keeps our `VCPKG_ROOT`.

## Building the dependencies

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-deps.ps1 [-Features <f1>,<f2>]
```

[scripts/build-deps.ps1](../scripts/build-deps.ps1) runs vcpkg in manifest mode for `x64-windows` (debug and release) and installs into `vcpkg_installed\`, with every optional feature of the manifest (see [MANUAL.md](MANUAL.md#optional-features)) unless `-Features` names some (`core`: none). The vcpkg output goes to `logs\deps-<timestamp>\vcpkg-install.log` (or `-LogDir`). When a port fails, the logs of the failed port are copied from vcpkg's buildtrees into the same folder. vcpkg must be in `C:\ink-vcpkg` (DESIGN principle 13): the overlay triplet fails every port built anywhere else. After each portfile it packs the sources that the package's PDBs name into `share\<port>\pdb-sources.tar.xz` and logs `pdb-sources: <n> files, <size> KiB`.

### Python packages

The `inkscape-python` port pins python.org's NuGet package and the PyPI files of the extensions' packages in `ports\inkscape-python\sources.cmake`. After changing the port's version (`vcpkg.json`) or `requirements.txt`, regenerate it:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\update-python-packages.ps1
```

[scripts/update-python-packages.ps1](../scripts/update-python-packages.ps1) downloads the NuGet package into `%TEMP%\inkscape-python-update` and lets its pip resolve the requirements (wheels only, except for the packages `requirements.txt` exempts) and `build-requirements.txt` (what pip needs to build those). It checks each file against PyPI's SHA-256 and writes its SHA-512. The machine needs no Python.

## Devlibs

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\export-devlibs.ps1 [-Name <name>] [-OutputDir <dir>]
```

[scripts/export-devlibs.ps1](../scripts/export-devlibs.ps1) packs the installed dependencies (`build-deps.ps1` first) into `out\<name>.7z` with `<name>.7z.sha256`; the default name is `inkscape-devlibs-msvc-x64-<yyyyMMdd>` (with `-core` when it has no features). `-Features` (default: all) names the features it is exported with; the script checks that their packages are installed. It refuses to run with another compiler than Visual Studio 2022's (MSVC 14.4x, DESIGN principle 7). The archive holds vcpkg's export of the installed tree, including the export's `vcpkg.exe`, which the toolchain runs after linking (`vcpkg z-applocal`), and `devlibs.json` with the vcpkg baseline, the compiler, the features, the vcpkg root and the package list. Each package carries the sources its PDBs name (`share/<port>/pdb-sources.tar.xz`); the script reports their total size and any package with PDBs but no sources. Developers pass it to `setup-dev.ps1 -Devlibs` (see [MANUAL.md](MANUAL.md)); on a build machine, `build-inkscape.ps1 -Devlibs <unpacked folder>` builds against it.

## Testing the dependencies

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-deps-smoke.ps1
```

[tests/run-deps-smoke.ps1](../tests/run-deps-smoke.ps1) builds [tests/deps-smoke](../tests/deps-smoke) with the vcpkg toolchain in Debug and RelWithDebInfo (the configurations of the Inkscape presets; plain Release has no PDB, so stack traces lack names), finds the libraries the way Inkscape does (pkg-config modules, FindIconv, FindIntl), runs the programs, which call into every library, and checks that each configuration loads the DLLs of the matching variant. Each program's output goes to `<name>.log` in its build folder, and the rendered PNGs of `smoke_text` and `smoke_textmm` land there too.

## Inkscape and its patch series

The MSVC fixes for Inkscape are `git format-patch` series in [patches/inkscape](../patches/inkscape): `*.patch` for the superproject, `<submodule path>/*.patch` for submodules, with the full path for nested ones such as `share/extensions/other/inkman` (see [DESIGN.md](DESIGN.md) for how they are applied).

Prepare a checkout (clone if needed, apply the series, branch `msvc`) and configure or build it:

```powershell
scripts\prepare-inkscape.ps1 -InkscapeDir C:\work\inkscape
scripts\build-inkscape.ps1 -InkscapeDir C:\work\inkscape -Preset msvc-relwithdebinfo [-Build [-KeepGoing]] [-Install] [-Fresh] [-Devlibs <dir>] [-CMakeArguments <arg>,...]
```

[scripts/build-inkscape.ps1](../scripts/build-inkscape.ps1) enters the MSVC developer environment, regenerates `CMakeUserPresets.json` ([scripts/write-presets.ps1](../scripts/write-presets.ps1)) and runs `cmake --preset`; with `-Build` also `cmake --build` (`-KeepGoing`: Ninja continues after errors, to collect all compile errors in one run; `-Configuration Debug` for `msvc-vs`), and with `-Install` also `cmake --install` into `build\<preset>\inkscape` (`msvc-vs`: `build\msvc-vs\inkscape-<configuration>`). The install prefix is self-contained: the dependency DLLs, GLib's helpers, compiled GSettings schemas and fontconfig's `etc\fonts` come from vcpkg (see [DESIGN.md](DESIGN.md)). The build tree has the same layout and runs as it is: `build\<preset>\bin\inkscape.exe`, for `msvc-vs` `build\msvc-vs\<configuration>\bin\inkscape.exe`. Logs go to `logs\inkscape-<preset>\` (or `-LogDir`). Presets: `msvc-debug` and `msvc-relwithdebinfo` (Ninja), `msvc-vs` (Visual Studio solution with Debug and RelWithDebInfo; on build machines it uses the pinned Build Tools through `CMAKE_GENERATOR_INSTANCE`). `-Devlibs` builds against an unpacked devlibs archive instead of `vcpkg_installed\`. `-CMakeArguments` appends arguments to `cmake --preset`, such as cache variables; pass it with `&` from PowerShell, since `powershell -File` can't pass a list.

To change a patch, edit the maintainer working copy `work\inkscape` (gitignored), on branch `msvc` in the superproject and in each submodule you change:

1. Commit changes in the superproject and in submodules separately. Never `git commit -a` in the superproject: it stages the changed submodule pointers.
2. Run `scripts\export-patches.ps1` (defaults to `work\inkscape`). It rewrites `patches\inkscape` and refuses superproject commits that change submodule pointers.
3. Commit this repository and run `prepare-inkscape.ps1` on the build machine.

## Packaging Inkscape

```powershell
scripts\package-inkscape.ps1 -BuildDir C:\work\inkscape\build\msvc-relwithdebinfo [-Name <name>] [-OutputDir <dir>] [-Fast]
```

[scripts/package-inkscape.ps1](../scripts/package-inkscape.ps1) makes the portable archive of a release build (`build-inkscape.ps1 -Build` first; Debug builds need Visual C++'s debug runtime, which isn't redistributable): it runs `cmake --install` into a fresh staging folder `out\package-staging\inkscape`, leaves out the development files (`include\`, `lib\cmake`, `lib\pkgconfig`, `lib\*.lib`), and packs `out\<name>.7z` with `<name>.7z.sha256`. The default name follows upstream's Windows archives with `-msvc` added, `inkscape-<version>_<date>_<commit>-msvc-x64`, from `inkscape --version` of the package. The archive holds the folder `inkscape`, needs nothing installed on the machine (the Visual C++ runtime is app-local), and has no PDBs. It compresses like upstream's `dist-win-7z` (`-mx9 -md512m -mfb256`, about 10 GB of memory); `-Fast` takes 7-Zip's default level. The install log goes to `logs\package-inkscape\install.log`.

## Testing Inkscape

```powershell
tests\run-inkscape-smoke.ps1 -Prefix C:\work\inkscape\build\msvc-relwithdebinfo\inkscape
tests\run-inkscape-features.ps1 -Prefix C:\work\inkscape\build\msvc-relwithdebinfo [-Features pdf,nls]
tests\run-inkscape-ctest.ps1 -BuildDir C:\work\inkscape\build\msvc-relwithdebinfo [-Jobs 1] [-CtestArguments --rerun-failed]
```

[tests/run-inkscape-smoke.ps1](../tests/run-inkscape-smoke.ps1) runs an installed Inkscape (`build-inkscape.ps1 -Install`) or a build tree with the caller's environment: `--version` and a PNG export of each [tests/inkscape-smoke](../tests/inkscape-smoke) SVG (shapes, text, filters), which must have the SVG's size and more than one color. Output and PNGs go to `logs\inkscape-smoke\<path below build\>\`.

[tests/run-inkscape-features.ps1](../tests/run-inkscape-features.ps1) checks the optional features in the same way (`-Features`, default all): PDF export with cairo and CapyPDF and the import of both PDFs, GraphicsMagick's *Negate* on an embedded image, the import of the WebP, JPEG XL, HEIC and AVIF samples in [tests/inkscape-features](../tests/inkscape-features), `--help` in German, that GtkSourceView's DLL is there, and for `python` that the prefix's Python imports the extensions' packages and PyGObject with GTK 4, and that Inkscape runs a Python output extension and a Python effect. ctest covers the librevenge formats and more of the others. Output goes to `logs\inkscape-features\<path below build\>\`.

```powershell
tests\run-inkscape-benchmark.ps1 -Prefix C:\work\inkscape\build\msvc-debug,C:\work\inkscape\build\msvc-relwithdebinfo [-Runs 3] [-NoGui]
```

[tests/run-inkscape-benchmark.ps1](../tests/run-inkscape-benchmark.ps1) compares builds on a large generated SVG ([tests/inkscape-bench/make-large-svg.ps1](../tests/inkscape-bench/make-large-svg.ps1): 3000 Bezier paths with gradients, 30 blurred and 20 clipped groups): `--version` and a PNG export from the command line, and in the GUI ([tests/inkscape-bench/bench-gui.ps1](../tests/inkscape-bench/bench-gui.ps1), through `gui-smoke.ps1`) the startup, opening the SVG, and zoom and scroll steps, each until Inkscape is idle again. It reports the median of the runs and writes `results.json` and `results.md` to `logs\inkscape-benchmark\`.

[tests/run-inkscape-ctest.ps1](../tests/run-inkscape-ctest.ps1) runs Inkscape's ctest suite in a build tree (build the tests first with `build-inkscape.ps1 -Build -Target tests`). It puts ImageMagick and Git for Windows' `usr\bin` (bash and the POSIX tools of the CLI and rendering test scripts) on PATH for the run, and with the `python` feature a `python3` for bash that runs the build tree's Python (some checks run Python scripts that use lxml). Logs and a JUnit report go to `logs\inkscape-ctest\<preset>\`. Some CLI tests write the same output files and fail now and then when run in parallel; rerun failures with `-Jobs 1 -CtestArguments --rerun-failed`.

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

## Continuous integration

[.github/workflows/ci.yml](../.github/workflows/ci.yml) runs on GitHub's standard `windows-2025` runners (4 vCPUs; Windows Server 2025, whose own `tar` reads 7z as `setup-dev.ps1` needs; the label gives the image `windows-2025-vs2026`, with Visual Studio 2026 Enterprise) for pushes to `main`, pull requests, tags `v*` and manual runs. Changes to `docs/` and Markdown files alone don't start it. It has three jobs:

1. **devlibs** builds the dependencies with all features and exports them (`export-devlibs.ps1`), as the artifact `devlibs`. It first runs `bootstrap.ps1 -NoIde -NoTestTools` for the pinned Build Tools (DESIGN principles 7 and 8) and a vcpkg clone at the baseline in `C:\ink-vcpkg`, and copies the machine variables bootstrap sets into the job's environment.
2. **inkscape** builds `msvc-debug` and `msvc-relwithdebinfo` in parallel with the runner's own Visual Studio (2026, against the devlibs of the pinned 2022 Build Tools), as a developer would: `setup-dev.ps1 -Devlibs` with the job's archive, `build-inkscape.ps1 -Build -Install`, then `tests\run-inkscape-smoke.ps1` on the prefix. The prefixes are uploaded as the artifacts `inkscape-<preset>` (14 days) and are not released.
3. **release** runs for tags `vYYYY.MM.DD` only, and only when both Inkscape builds passed. It publishes the devlibs archive and its `.sha256` as the GitHub release `vYYYY.MM.DD`, which `setup-dev.ps1` lists (see [MANUAL.md](MANUAL.md#setting-up)). The archive is named `inkscape-devlibs-msvc-x64-YYYYMMDD` after the tag.

To release: push to `main`, wait for a green run, then `git tag vYYYY.MM.DD` on that commit and `git push origin vYYYY.MM.DD`. A tag that doesn't match the pattern fails at the first step.

Caches. All are saved on `main` only. Tags and pull requests read `main`'s caches, and older entries of a cache are deleted when a new one is saved.

| Cache | Key | Contents |
| --- | --- | --- |
| Devlibs | `devlibs-<inputs>` | the exported archive. `<inputs>` is a hash of the manifest, `vcpkg-configuration.json`, `ports/` and the scripts that build and export. On a hit, the devlibs job only uploads it, so changes that touch only Inkscape cost about two minutes there. Tags always export anew. |
| Binary cache | `vcpkg-bin-<inputs>-<run>` | `C:\vcpkg-cache`, saved when packages were added, also after a failed or timed-out build. After a successful build, zips of packages that are no longer installed are pruned (the ABIs in `vcpkg_installed\vcpkg\status`). |
| ccache | `ccache-<preset>-<run>` | one per preset, at most 2 GB each, saved even when the build fails. |

A cold build of all dependencies on 4 vCPUs may exceed GitHub's 6-hour job limit. The build step stops after 300 minutes, and the binary cache is saved with what was built, so re-running the job resumes from there.

ccache can't cache MSVC's `/Zi`, where all compilations of a target write one PDB. The CI passes `-DCMAKE_POLICY_DEFAULT_CMP0141=NEW -DCMAKE_MSVC_DEBUG_INFORMATION_FORMAT=Embedded` and ccache as compiler launcher through `build-inkscape.ps1 -CMakeArguments`. That makes CMake compile with `/Z7`: the debug information goes into the object files, and the linker still writes the PDBs. Inkscape and its bundled libraries require CMake versions older than 3.25, so they leave the policy unset and take the default. The job prints `ccache --show-stats` after the build.

## Milestones

The milestone plan and the log of results are in [milestones.md](milestones.md).
