# Development

This document covers how this repository is worked on: provisioning a Windows build machine, building and testing the dependencies, building and testing Inkscape, maintaining the ports and the patch series, and bumping the pinned versions.

## Build machine

All builds run on a throwaway Windows machine provisioned by [scripts/provision-build-machine.ps1](../scripts/provision-build-machine.ps1). It installs software and changes machine-wide settings (below), so don't run it on a workstation; developers use `setup.ps1` ([MANUAL.md](MANUAL.md)). Run it elevated:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\provision-build-machine.ps1 [-Yes]
```

It checks the machine first and changes nothing until it has listed every change it would make and you have confirmed them; `-Yes` confirms in advance, as SSH sessions and the CI need. It installs:

- **Visual Studio 2022 Build Tools** at the version that `$InkBuildTools` in [scripts/lib/VisualStudio.ps1](../scripts/lib/VisualStudio.ps1) pins (17.14.45, MSVC 14.44), from Microsoft's fixed-version bootstrapper. This is the compiler for vcpkg and all our builds. It is pinned because vcpkg's binary cache keys include a hash of the compiler binary, and devlibs must always come from the same toolset.
- **Visual Studio 2022 Community** as the IDE, following its release channel (Microsoft offers no fixed-version Community bootstrapper). `-NoIde` skips it.
- Both with their product's C++ workload, the components of [.vsconfig](../.vsconfig) (the list that developers' Visual Studio is checked against too) and the *C++ Clang Compiler for Windows* (clang-cl 19.1.5), which only the `libspelling` port uses (see [ports/README.md](../ports/README.md)). An installation that lacks a component (one added later) gets it through the Visual Studio Installer's `modify`, which keeps its version.
- Git, Python and 7-Zip at pinned versions. Inkscape's build runs Python scripts: with the `python` feature, the dependencies' Python (set in the presets), otherwise the one CMake's FindPython3 finds.
- ImageMagick (portable, in `C:\Program Files\ImageMagick`, with `convert.exe` added) for Inkscape's CLI and rendering tests. It is not on PATH, because Windows has a `convert.exe` of its own.
- Debugging Tools for Windows (in `C:\Program Files (x86)\Windows Kits\10\Debuggers\x64`) from the Windows SDK installer. Building the dependencies needs their `srcsrv\srctool.exe`, which lists the source files of a PDB ([DESIGN.md](DESIGN.md), *Dependency sources*); `cdb.exe` gets stack traces of crashes over SSH, e.g. `cdb -g -G -c "g; kn 30; q" program.exe`.
- vcpkg in `C:\ink-vcpkg`, checked out at the baseline from [vcpkg-configuration.json](../vcpkg-configuration.json), made the same way as by `setup.ps1 -FromSource` (`Update-VcpkgClone` in [scripts/lib/Vcpkg.ps1](../scripts/lib/Vcpkg.ps1)): cloned into the folder (also when it holds the binary cache already), with the vcpkg tool that the baseline pins and its telemetry off. vcpkg keeps its downloads (sources and tools, among them its private MSYS2) in its default folder `C:\ink-vcpkg\downloads`, as on developer machines and in the CI.

It also enables long paths, sets Git's system `core.longpaths`, creates `C:\work` and the binary cache folder `C:\ink-vcpkg\archives`, and adds Defender exclusions for `C:\work` and `C:\ink-vcpkg` (unless `-SkipDefenderExclusions`). `-NoTestTools` skips ImageMagick, which only the tests need (the CI's devlibs job uses it). With `-AutologonPasswordFile <file>` it configures autologon, so GUI programs can be started in an interactive desktop session for screenshots. A second run reports `Changes: none`.

It sets no environment variables and adds nothing to `PATH` for vcpkg. Each script gives its own process vcpkg's environment (`Enter-InkscapeBuildEnvironment` in [scripts/lib/Vcpkg.ps1](../scripts/lib/Vcpkg.ps1)):

| Variable | Value |
| --- | --- |
| `VCPKG_ROOT` | `C:\ink-vcpkg` |
| `VCPKG_BINARY_SOURCES` | `clear;files,C:\ink-vcpkg\archives,readwrite`, as in the presets of a build from source, so a configure from source finds what `build-deps.ps1` built |
| `VCPKG_VISUAL_STUDIO_PATH` | when the pinned Build Tools are installed: their installation (or a Visual Studio of the same version, see below), so vcpkg ignores a newer Visual Studio; one that is set already stays |

The scripts that run vcpkg or the compiler find the same installation through `Find-VisualStudio` in [scripts/lib/VisualStudio.ps1](../scripts/lib/VisualStudio.ps1), and `Enter-InkscapeVsDevShell` enters its developer environment; Visual Studio's developer environment sets `VCPKG_ROOT` to its bundled copy of vcpkg, so it keeps ours. To run vcpkg by hand on a build machine, do the same in the shell: dot-source `scripts\lib\Native.ps1`, `Vcpkg.ps1` and `VisualStudio.ps1`, run `Enter-InkscapeBuildEnvironment`, and call `C:\ink-vcpkg\vcpkg.exe`.

The compiler hash in vcpkg's cache keys depends on the compiler binary, not its install path: a box with the same Build Tools version gets cache hits from another box's cache.

When Community installs at exactly the Build Tools version, vcpkg would fail with "Unable to find a valid Visual Studio instance": it drops instances whose version equals another one's, regardless of their path, and keeps the first one vswhere lists, Community. The lookup detects this: it checks that the two compilers are the same binary and then names the instance vcpkg keeps, which gives the same compiler and the same cache hits.

The scripts share their helpers through [scripts/lib](../scripts/lib): Visual Studio lookup and the pinned compiler (`VisualStudio.ps1`), the vcpkg clone, environment and dependency sources (`Vcpkg.ps1`), native commands (`Native.ps1`), downloads with a checksum (`Download.ps1`), steps and questions (`Prompt.ps1`), features (`Features.ps1`), and the choice recorded in the presets (`Presets.ps1`).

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

[scripts/export-devlibs.ps1](../scripts/export-devlibs.ps1) packs the installed dependencies (`build-deps.ps1` first) into `out\<name>.7z` with `<name>.7z.sha256`; the default name is `inkscape-devlibs-msvc-x64-<yyyyMMdd>` (with `-core` when it has no features). `-Features` (default: all) names the features it is exported with; the script checks that their packages are installed. It refuses to run with another compiler than Visual Studio 2022's (MSVC 14.4x, DESIGN principle 7). The archive holds vcpkg's export of the installed tree, including the export's `vcpkg.exe`, which the toolchain runs after linking (`vcpkg z-applocal`), with `vcpkg.disable-metrics` next to it so that it sends no telemetry, and `devlibs.json` with the vcpkg baseline, the compiler, the features, the vcpkg root and the package list. Each package carries the sources its PDBs name (`share/<port>/pdb-sources.tar.xz`); the script reports their total size and any package with PDBs but no sources. Developers pass it to `setup.ps1 -Devlibs` (see [MANUAL.md](MANUAL.md)); on a build machine, `build-inkscape.ps1 -Devlibs <unpacked folder>` builds against it.

## Testing the dependencies

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-deps-smoke.ps1
```

[tests/run-deps-smoke.ps1](../tests/run-deps-smoke.ps1) builds [tests/deps-smoke](../tests/deps-smoke) with the vcpkg toolchain in Debug and RelWithDebInfo (the configurations of the Inkscape presets; plain Release has no PDB, so stack traces lack names), finds the libraries the way Inkscape does (pkg-config modules, FindIconv, FindIntl), runs the programs, which call into every library, and checks that each configuration loads the DLLs of the matching variant. Each program's output goes to `<name>.log` in its build folder, and the rendered PNGs of `smoke_text` and `smoke_textmm` land there too.

## Inkscape and its patch series

The MSVC fixes for Inkscape are `git format-patch` series in [patches/inkscape](../patches/inkscape): `*.patch` for the superproject, `<submodule path>/*.patch` for submodules, with the full path for nested ones such as `share/extensions/other/inkman` (see [DESIGN.md](DESIGN.md) for how they are applied).

A build machine sets up its clone the way a developer does ([MANUAL.md](MANUAL.md)), with the Build Tools: setup applies the series to `inkscape\` (clone if needed, branch `msvc`) and records the dependencies in the presets. Then configure or build it:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File setup.ps1 -Yes [-Devlibs <archive or folder> | -FromSource | -Version <release>]
scripts\build-inkscape.ps1 -InkscapeDir inkscape -Preset msvc-relwithdebinfo [-Build [-KeepGoing]] [-Install] [-Fresh] [-Devlibs <dir> | -FromSource] [-CMakeArguments <arg>,...]
scripts\apply-patches.ps1 [-InkscapeDir <checkout>]
```

Setup warns there that no Visual Studio can open the folder; the build doesn't need one. [scripts/apply-patches.ps1](../scripts/apply-patches.ps1) applies the series alone (setup runs it too), to `inkscape\` in this clone by default. [scripts/build-inkscape.ps1](../scripts/build-inkscape.ps1) enters the MSVC developer environment (on build machines of the pinned Build Tools), regenerates `CMakeUserPresets.json` ([scripts/write-presets.ps1](../scripts/write-presets.ps1)) and runs `cmake --preset`; with `-Build` also `cmake --build` (`-KeepGoing`: Ninja continues after errors, to collect all compile errors in one run; `-Configuration Debug` for `msvc-vs`), and with `-Install` also `cmake --install` into `build\<preset>\inkscape` (`msvc-vs`: `build\msvc-vs\inkscape-<configuration>`). The install prefix is self-contained: the dependency DLLs, GLib's helpers, compiled GSettings schemas and fontconfig's `etc\fonts` come from vcpkg (see [DESIGN.md](DESIGN.md)). The build tree has the same layout and runs as it is: `build\<preset>\bin\inkscape.exe`, for `msvc-vs` `build\msvc-vs\<configuration>\bin\inkscape.exe`. Logs go to `logs\inkscape-<preset>\` (or `-LogDir`). Presets: `msvc-debug` and `msvc-relwithdebinfo` (Ninja), `msvc-vs` (Visual Studio solution with Debug and RelWithDebInfo; on build machines it uses the pinned Build Tools through `CMAKE_GENERATOR_INSTANCE`). `-Devlibs` builds against an unpacked devlibs archive, `-FromSource` against `vcpkg_installed\` (built by vcpkg on the first configure); without either, the checkout keeps the choice its `CMakeUserPresets.json` records (from `setup.ps1` or an earlier run), and a new checkout builds from source. `-CMakeArguments` appends arguments to `cmake --preset`, such as cache variables; pass it with `&` from PowerShell, since `powershell -File` can't pass a list.

To change a patch, edit the Inkscape checkout that setup makes, `inkscape\` in this clone (gitignored; on a machine without Visual Studio or the Build Tools, `scripts\apply-patches.ps1` makes it alone), on branch `msvc` in the superproject and in each submodule you change:

1. Commit changes in the superproject and in submodules separately. Never `git commit -a` in the superproject: it stages the changed submodule pointers. To change an existing patch, amend its commit (`git rebase -i`, with `fixup`). The superproject series has three blocks, in this order: portable source fixes (`Patch-Block: source`, files `0001-…`), MSVC support in CMake (`cmake`, `1001-…`), the vcpkg integration (`vcpkg`, `2001-…`) ([DESIGN.md](DESIGN.md)). Give a new superproject commit the trailer of its block as the last line of its message, e.g. `git commit --trailer "Patch-Block: cmake"`, and move it to the end of its block (`git rebase -i`). Submodule commits need none.
2. Run `scripts\export-patches.ps1` (defaults to `inkscape\`). It rewrites `patches\inkscape` with unnumbered subjects, so a new patch only renames the files after it in its block. It refuses superproject commits without a block, out of block order, or that change submodule pointers. When a patch goes upstream, leave out its `Patch-Block:` line.
3. Commit this repository, and run setup or `apply-patches.ps1` on the build machine.

Running setup or `apply-patches.ps1` again in your own checkout applies the exported series: same tree, other commit ids (the series' fixed committer), so `msvc` moves to them without touching a file. Commits on `msvc` that aren't exported yet stop it instead; export them first, or move them to a branch of your own.

## Packaging Inkscape

```powershell
scripts\package-inkscape.ps1 -BuildDir C:\work\inkscape\build\msvc-relwithdebinfo [-Name <name>] [-OutputDir <dir>] [-Fast]
```

[scripts/package-inkscape.ps1](../scripts/package-inkscape.ps1) makes the portable archive of a release build (`build-inkscape.ps1 -Build` first; Debug builds need Visual C++'s debug runtime, which isn't redistributable): it runs `cmake --install` into a fresh staging folder `out\package-staging\inkscape`, leaves out the development files (`include\`, `lib\cmake`, `lib\pkgconfig`, `lib\*.lib`), and packs `out\<name>.7z` with `<name>.7z.sha256`. The default name follows upstream's Windows archives with `-msvc` added, `inkscape-<version>_<date>_<commit>-msvc-x64`, from `inkscape --version` of the package. The archive holds the folder `inkscape`, needs nothing installed on the machine (the Visual C++ runtime is app-local), and has no PDBs. It compresses like upstream's `dist-win-7z` (`-mx9 -md512m -mfb256`, about 10 GB of memory); `-Fast` takes 7-Zip's default level. The install log goes to `logs\package-inkscape\install.log`. The CI makes the archive in every run, as the artifact `inkscape-portable` ([OPERATIONS.md](OPERATIONS.md#continuous-integration)).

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

[tests/run-inkscape-ctest.ps1](../tests/run-inkscape-ctest.ps1) runs Inkscape's ctest suite in the build tree of a Ninja preset (build the tests first with `build-inkscape.ps1 -Build -Target tests`; the `msvc-vs` solution doesn't contain them, see [known-issues.md](known-issues.md#visual-studio-solution-msvc-vs)). It puts ImageMagick and Git for Windows' `usr\bin` (bash and the POSIX tools of the CLI and rendering test scripts) on PATH for the run, and with the `python` feature a `python3` for bash that runs the build tree's Python (some checks run Python scripts that use lxml). Logs and a JUnit report go to `logs\inkscape-ctest\<preset>\`. Some CLI tests write the same output files and fail now and then when run in parallel; rerun failures with `-Jobs 1 -CtestArguments --rerun-failed`. The failures that remain after that are listed with their causes in [known-issues.md](known-issues.md#known-ctest-failures).

### Footprint

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\check-footprint.ps1 -Save $env:TEMP\footprint.json
# setup.ps1, build-inkscape.ps1 ...
& tests\check-footprint.ps1 -Compare $env:TEMP\footprint.json [-Allow <folder>,...] [-Ignore <entry>,...]
```

[tests/check-footprint.ps1](../tests/check-footprint.ps1) checks DESIGN principle 14: that setting up and building changed nothing outside this clone, `C:\ink-vcpkg` and the folders in `-Allow`. It compares the top level of every fixed drive, the user profile, `%LOCALAPPDATA%`, `%APPDATA%` and `%TEMP%`, every file in vcpkg's user folders (`%LOCALAPPDATA%\vcpkg`, `%APPDATA%\vcpkg`, `%TEMP%\vcpkg`), the user and machine environment, the keys at the top of `HKCU\Software` and `HKLM\SOFTWARE`, and the installed programs, and exits with 1 on any difference. `-Ignore` names entries that something else on the machine changes by itself, as the snapshot writes them (`path|<folder>`, `reg|<key>`; an entry also covers everything below it): their changes are listed but don't fail the check. Compare before running Inkscape, which keeps its own preferences and font cache in the profile. The CI's inkscape job runs it around `setup.ps1` and the build.

## GUI programs

Programs started over SSH run in session 0, which has no desktop: windows they open aren't visible. (GTK also crashed there at startup; the `gtk` overlay port fixes that, so Inkscape's command line works over SSH.) [tests/gui-smoke.ps1](../tests/gui-smoke.ps1) runs a program in the interactive session of the autologon user through a scheduled task, saves a screenshot after `-WaitSeconds`, and reports the program's output and exit code:

```powershell
tests\gui-smoke.ps1 -Exe build\deps-smoke\Release\smoke_gtkmm.exe `
    -Environment GTK_SMOKE_SECONDS=15 -Screenshot C:\work\logs\gtkmm.png
```

Pass the environment explicitly: the scheduled task does not inherit the caller's. The desktop must be the active console session; an RDP connection takes it over. `tests\run-deps-smoke.ps1`, `run-inkscape-features.ps1` and `run-inkscape-benchmark.ps1` run their GUI programs this way.

## Changing the dependencies

The dependencies are the manifest [vcpkg.json](../vcpkg.json), with a feature for each optional Inkscape feature (see [MANUAL.md](MANUAL.md#optional-features)), and the overlay ports in [ports](../ports), which [ports/README.md](../ports/README.md) lists with the reason for each. A patched copy of an upstream port says in its `vcpkg.json` description which baseline it was copied from and why it was changed; keep that up to date.

vcpkg's ABI of a package hashes the files of its port, the triplet with its post-portfile include, the compiler and the ABIs of its dependencies. So a change to a port rebuilds that package and everything that depends on it, on every machine and in the CI, whose caches miss once; a change to the triplets rebuilds everything. Line endings count: a port file checked out with other line endings has another ABI.

After a change, on a build machine:

1. `build-deps.ps1`, then `tests\run-deps-smoke.ps1`.
2. `build-inkscape.ps1 -Build -Install` for both Ninja presets, then `tests\run-inkscape-smoke.ps1` and `tests\run-inkscape-features.ps1` on the build trees and the prefixes, and `tests\run-inkscape-ctest.ps1` for changes that reach Inkscape's tests.
3. For a new optional feature: a manifest feature with the Inkscape options it switches on (`$inkscape-options`), and a check in `tests\run-inkscape-features.ps1` with a sample in [tests/inkscape-features](../tests/inkscape-features).
4. For the `inkscape-python` port: `scripts\update-python-packages.ps1` (see [Python packages](#python-packages)).

Devlibs built before the change don't fit the new patch series if it needs the change; release new ones ([OPERATIONS.md](OPERATIONS.md#releases)).

## Bumping the pins

Each bump is a deliberate step (DESIGN principle 8). The files named below hold the current values. Make each bump a commit of its own whose message says what, from, to and why; `git log -G<pattern> -- <file>` finds the earlier bumps of a pin, e.g. `git log -G'"baseline"' -- vcpkg-configuration.json`.

### vcpkg baseline

1. Put the new vcpkg commit into `baseline` in [vcpkg-configuration.json](../vcpkg-configuration.json).
2. Compare each patched copy of an upstream port with the upstream port at the new baseline: take over upstream's changes, or drop the overlay where upstream now has the fix. Update the baseline in its description.
3. On a build machine, sync and run `provision-build-machine.ps1` again: it fetches and checks out `C:\ink-vcpkg` at the new baseline, and bootstraps the vcpkg tool version that the baseline pins.
4. `build-deps.ps1`. Every package rebuilds, because vcpkg's own scripts are part of every ABI: about 1.5 hours on 16 vCPUs ([from-scratch-build.md](from-scratch-build.md)). Versions that changed can need port or patch changes.
5. Test as after any change to the dependencies (above), and compare the ctest failures with the known ones ([known-issues.md](known-issues.md#known-ctest-failures)).
6. Commit the bump with the vcpkg tool version the baseline pins in its message, and release new devlibs.

### Inkscape commit

The pinned commit is in [inkscape.commit](../inkscape.commit). The nightly patch check ([OPERATIONS.md](OPERATIONS.md#nightly-patch-check)) fails once the series no longer applies to upstream master; that is the signal to bump. The patch series must apply to the pinned commit, so move the series in the Inkscape checkout `inkscape\` (see [Inkscape and its patch series](#inkscape-and-its-patch-series)):

1. Fetch upstream, and rebase branch `msvc` of the superproject onto the new commit: `git rebase --onto <new> <old> msvc`, with `<old>` from `inkscape.commit`. Resolve conflicts patch by patch.
2. For each submodule with a series (`patches\inkscape\<submodule path>`), the new commit may record another submodule commit. Rebase the submodule's branch `msvc` from the commit the old superproject commit records onto the one the new commit records (`git ls-tree <commit> <submodule path>` shows it); nested submodules the same way, against their parent's recorded commits.
3. Write the new commit into `inkscape.commit` and run `scripts\export-patches.ps1`.
4. On a build machine, setup (or `apply-patches.ps1` in a clone set up before), then `build-inkscape.ps1 -Build -KeepGoing` for both Ninja presets to collect every new MSVC error in one run. Fix them as new commits in `inkscape\`, export again, and repeat until both build.
5. Run the smoke test, the feature checks and ctest, and triage new failures.
6. Commit the bump. The devlibs stay valid unless the new commit needs newer or additional dependencies (check upstream's CMake for changed minimum versions); then change the dependencies first.

### Compiler

The compiler is the fixed-version Visual Studio 2022 Build Tools that `provision-build-machine.ps1` installs: version, version range (the build number vswhere reports), bootstrapper URL and SHA-256 in `$InkBuildTools` of [scripts/lib/VisualStudio.ps1](../scripts/lib/VisualStudio.ps1), where the scripts also look the Build Tools up. Another compiler binary changes every ABI, so the whole binary cache misses and everything rebuilds, locally and in the CI. The devlibs stay on Visual Studio 2022 (v143, DESIGN principle 7); within it, bump only to fix a compiler bug or to follow a vcpkg baseline that requires a newer toolset.

### GitHub Actions

The workflows in [.github/workflows](../.github/workflows) reference each action by the full commit of a release, with the release in a comment: `uses: actions/checkout@<commit> # v7.0.1`. To bump one, read the release notes of the versions in between, take the commit of the new release tag (`git ls-remote --tags https://github.com/<owner>/<action>.git`), and change every workflow that uses the action.

### Tools of the build machines

Git, Python, 7-Zip, ImageMagick and the Debugging Tools for Windows are pinned at the top of [scripts/provision-build-machine.ps1](../scripts/provision-build-machine.ps1), ccache in the CI's workflow. Their versions don't reach the dependencies' ABIs.

## Build machines and CI

How the builds are run, on our devboxes and in the CI, with its caches and releases, is in [OPERATIONS.md](OPERATIONS.md).

## Milestones

The milestone plan and the log of results are in [milestones.md](milestones.md).
