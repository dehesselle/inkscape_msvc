# Manual

This document is for developers who want to build, run and debug Inkscape on Windows with Visual Studio.

## Setting up

Clone this repository and run its setup, in a command prompt or PowerShell:

```powershell
git clone https://github.com/dehesselle/inkscape_msvc.git
cd inkscape_msvc
.\setup.cmd
```

`setup.cmd` runs `setup.ps1` with Windows PowerShell; the execution policy is bypassed for that one run only. Setup works in three steps and changes nothing before you confirm:

1. **Prerequisites.** It checks what it needs (see [below](#prerequisites)) and says how to fix what is missing. It installs nothing. `.\setup.cmd -Check` stops after this step.
2. **Dependencies.** It asks where Inkscape's dependencies come from: a prebuilt release of them, the *devlibs*, from this repository's [releases](https://github.com/dehesselle/inkscape_msvc/releases), or a build from source. It proposes the newest release that matches your checkout of this repository.
3. **Plan.** It lists everything it is going to do and where, and asks before it starts.

```text
==> Dependencies
    1) prebuilt 2026.12.01    390 MB  (matches this checkout)
    2) build from source with vcpkg (about 1.5 hours on 16 cores, on the first configure)
    Select [1-2, Enter = 1]:

==> Setup will
    download inkscape-devlibs-msvc-x64-2026.12.01.7z (390 MB) -> C:\src\inkscape_msvc\devlibs
    check and unpack the devlibs (about 2.5 GB) -> C:\src\inkscape_msvc\devlibs\inkscape-devlibs-msvc-x64-2026.12.01
    unpack the dependencies' sources (about 420 MB, for the debugger) -> C:\ink-vcpkg\buildtrees
    clone Inkscape (about 2 GB) -> C:\src\inkscape_msvc\inkscape, with the MSVC patches on branch msvc
    write CMakeUserPresets.json and .vs\launch.vs.json in C:\src\inkscape_msvc\inkscape
    and change nothing else: no administrator rights, environment variables, PATH, registry or installed software.
    To remove everything later, delete C:\src\inkscape_msvc, C:\ink-vcpkg.
    Proceed? [Y/n]:
```

It took about 3 minutes on a fresh machine, with the download from GitHub. Then open `inkscape\` in Visual Studio ([below](#building-and-debugging-in-visual-studio)).

### What setup writes

| Where | What | Size |
| --- | --- | ---: |
| `devlibs\` in this clone | the devlibs archive and the unpacked devlibs | 3 GB |
| `inkscape\` in this clone | the Inkscape checkout with the MSVC patches; later its build trees | 2 GB; 5.5 GB per build tree |
| `C:\ink-vcpkg\buildtrees` | the dependencies' sources, at the paths their debug information records (see [Debugging into the dependencies](#debugging-into-the-dependencies)) | 420 MB |

That is all: no administrator rights, environment variables, `PATH`, registry or installed software, and building with the devlibs writes nowhere else either (their `vcpkg.exe`, which runs at every link, has its telemetry switched off). Inkscape itself, when you run it, keeps its preferences in `%APPDATA%\inkscape` and a font cache in `%LOCALAPPDATA%\fontconfig`, as any Inkscape does. To remove everything, delete this clone and `C:\ink-vcpkg`.

A build from source adds `vcpkg_installed\` in this clone (2.5 GB), and in `C:\ink-vcpkg` the vcpkg clone (0.15 GB), its downloads (2.1 GB) and its binary cache `archives\` (0.7 GB). Your own vcpkg settings stay as they are: the build ignores `VCPKG_BINARY_SOURCES` and `VCPKG_DEFAULT_BINARY_CACHE` (packages built with this repository's triplet can't hit in another cache, and a team feed you can write to would get them), and vcpkg's telemetry is off. A `VCPKG_DOWNLOADS` of yours is used, since vcpkg checks every download by its hash.

### Prerequisites

Setup checks them all; `.\setup.cmd -Check` only checks.

- Windows x64 whose own `tar` reads 7z and xz archives: Windows 11 or Windows Server 2025.
- [Git](https://git-scm.com/download/win) on `PATH`.
- Visual Studio 2022 or 2026 (Community is enough) with the workload *Desktop development with C++*, the C++ CMake tools and a Windows SDK (the workload selects both by default), or [.vsconfig](../.vsconfig), which lists them, imported in the Visual Studio Installer (*More > Import configuration*). The MSVC build tools and the CMake tools alone are not enough: without the workload, Visual Studio doesn't load the folder as a CMake project. For an installation that lacks a component, setup prints the installer command that adds it. The Build Tools for Visual Studio with the same components (they have no such workload) are enough to build from the command line with `scripts\build-inkscape.ps1`; setup accepts them and warns that there is no Visual Studio to open the folder in.
- About 12 GB of disk for the devlibs, the checkout and one build tree.
- [Python 3](https://www.python.org/downloads/windows/) only for dependencies without the `python` feature (every release has it): Inkscape's build runs Python scripts, with the dependencies' Python when they have one.

A build from source also needs:

- The *Debugging Tools for Windows* from the [Windows SDK installer](https://learn.microsoft.com/windows/apps/windows-sdk/downloads) (select only them): after each package, the build lists the source files of its PDBs with their `srctool.exe`.
- For the `spelling` feature, the Visual Studio component *C++ Clang Compiler for Windows*: libspelling only compiles with GCC or Clang, so its port builds with clang-cl.

Setup makes the vcpkg clone itself: it clones vcpkg into `C:\ink-vcpkg` (also when the folder already holds the dependencies' sources), or moves an existing clone there to the baseline of [vcpkg-configuration.json](../vcpkg-configuration.json), and downloads the vcpkg tool that the baseline pins. The folder can't be another: the dependencies' debug information names their sources below it, and every port refuses to build anywhere else ([DESIGN.md](DESIGN.md), principle 13). vcpkg's own scripts are part of every package's ABI, so a clone at another commit would build packages that differ from the tested ones.

Microsoft Defender scans every file the compiler writes. Excluding this clone from real-time scanning (or putting it on a Dev Drive) makes builds noticeably faster; setup reminds you when real-time scanning is on.

### Options

| Option | Effect |
| --- | --- |
| `-Check` | only check the prerequisites |
| `-Yes` | take the default answers without asking |
| `-Latest` | the newest devlibs release |
| `-Version 2026.11.29` | that devlibs release, also one older than the five setup lists |
| `-Devlibs <file, https URL or folder>` | a devlibs archive from elsewhere, such as one you exported yourself |
| `-FromSource` | build the dependencies from source, with vcpkg in `C:\ink-vcpkg` |
| `-Features pdf,nls` | only these optional features (below); `core`: none |
| `-InkscapeDir <folder>` | the Inkscape checkout somewhere else than `inkscape\` in this clone |

### Optional features

Inkscape's optional features are vcpkg manifest features of this repository ([vcpkg.json](../vcpkg.json)). Each one brings its dependencies and switches on its Inkscape options in the presets; the options of the features you leave out are off:

| Feature | What it adds | Inkscape options |
| --- | --- | --- |
| `pdf` | PDF import (poppler, with the data files of `poppler-data` for text in fonts that a PDF doesn't embed) and the CapyPDF export | `WITH_POPPLER`, `ENABLE_POPPLER_CAIRO`, `WITH_CAPYPDF` |
| `librevenge` | Import of WordPerfect Graphics, Visio and CorelDRAW files | `WITH_LIBWPG`, `WITH_LIBVISIO`, `WITH_LIBCDR` |
| `raster` | *Extensions > Raster* (GraphicsMagick) | `WITH_GRAPHICS_MAGICK` |
| `gtksourceview` | Syntax highlighting in the XML editor | `WITH_GSOURCEVIEW` |
| `spelling` | Spell checking with the Windows spell checker (libspelling, enchant) | `WITH_LIBSPELLING` |
| `pixbuf-loaders` | Import of WebP, HEIF, AVIF and JPEG XL images; color fonts with SVG glyphs | none (gdk-pixbuf loaders) |
| `nls` | The translated user interface | `WITH_NLS` |
| `python` | Python extensions: Python 3.14 from python.org with the packages of the bundled extensions, and PyGObject for extensions with a GTK dialog; it also runs the build's own Python scripts | none (Python in `bin\`) |

With devlibs you get the features they were built with (`devlibs.json` lists them; the releases have every feature). From source, setup selects every feature; `-Features pdf,nls` selects some, `-Features core` none. Setup remembers the selection for its next run. The presets' description in Visual Studio names the selected features.

### Updating

After `git pull` in this repository, run `.\setup.cmd` again. It moves the checkout to the new patch series and only rewrites files that changed, so builds stay incremental. It proposes the devlibs release that matches the pulled repository, or keeps building from source if you chose that before.

Work on a branch of your own, based on branch `msvc`. Setup moves only `msvc` then, keeps your branch checked out, and prints the command that moves your branch onto the new series. Commits made directly on `msvc` would be lost when it moves, so setup stops instead and asks you to put them on a branch of your own.

```powershell
git -C inkscape rebase --onto msvc <old msvc> <your branch>
```

For a merge request to Inkscape, take your commits without the MSVC patches: `git rebase --onto origin/master msvc <your branch>` on a copy of the branch.

Visual Studio's *Git Changes* lists the submodules that carry MSVC patches (such as `src\3rdparty\2geom`) as changed: each is checked out on its own branch `msvc`, while the superproject records upstream's commit. Leave them out of your commits; *Commit All* (like `git commit -a`) would commit them too. Changes inside a submodule are committed in the submodule.

## Building and debugging in Visual Studio

### Open Folder (CMake)

1. *File > Open > Folder*, and pick `inkscape` in this clone, the Inkscape checkout. Visual Studio reads the presets and configures (30 to 40 seconds with devlibs). If it doesn't configure on its own, start it with *Project > Configure Cache* (Visual Studio 2026 18.12 once didn't; in a later test on a fresh folder it did).
2. Pick the configure preset in the toolbar: `msvc-debug` or `msvc-relwithdebinfo` (see [below](#debug-or-relwithdebinfo)).
3. Pick the startup item **Inkscape** (or **Inkview**) in the toolbar's list of startup items. The list also has every test program and the MSVC projects of a bundled library (adaptagrams' libavoid), and Visual Studio may preselect one of those (`libavoid.sln`, `2junctions.vcxproj`). It remembers your choice, but after a reconfigure it switched once to the plain target `inkscape.exe (bin\inkscape.exe)`, which starts without the arguments of the *Inkscape* entry.
4. *Build > Build All*, or press F5, which builds what Inkscape needs and starts it in the debugger.

Inkscape runs from the build tree as it is, without any environment: `build\<preset>\bin\inkscape.exe` has its DLLs next to it, and `build\<preset>\share\inkscape` points to the checkout's `share\`, so edits to UI files, icons or keyboard shortcuts there take effect on the next start without a build. You can also start `bin\inkscape.exe` from Explorer or a terminal.

To pass arguments, for example a document to open, add them to the *Inkscape* entry in `.vs\launch.vs.json`:

```json
{
  "type": "default",
  "project": "CMakeLists.txt",
  "projectTarget": "inkscape.exe (bin\\inkscape.exe)",
  "name": "Inkscape",
  "args": [ "C:/path/to/drawing.svg" ]
}
```

### Visual Studio solution

If you prefer a solution, generate it in a *Developer PowerShell* in the checkout and open it:

```powershell
cmake --preset msvc-vs
start build\msvc-vs\inkscape.sln
```

F5 starts Inkscape (the startup project). To pass arguments, set *Command Arguments* in the project's properties under *Debugging*; Visual Studio keeps them in `inkscape.vcxproj.user`, which a new `cmake --preset msvc-vs` leaves alone. The solution has the configurations Debug and RelWithDebInfo, each with its own tree: `build\msvc-vs\Debug\bin`, `build\msvc-vs\RelWithDebInfo\bin`. Building in the solution (MSBuild) took longer than with Ninja: 14 minutes against 10 for the Debug build on 8 cores.

### Debugging into the dependencies

The devlibs contain the PDBs of all dependencies in both variants, and the build puts them next to the DLLs in `bin\` (as hard links, or copies when the devlibs are on another drive). So call stacks show the functions of GTK, gtkmm, GLib and the other libraries, and *Step Into* goes into them, for example from `set_resizable(true)` in `InkscapeWindow`'s constructor into `Gtk::Window::set_resizable`. The sources are there too: each package of the devlibs carries the files its PDBs name (`share\<port>\pdb-sources.tar.xz`), and `setup.cmd` unpacks them to the paths the PDBs record, below `C:\ink-vcpkg\buildtrees` (for gtkmm `C:\ink-vcpkg\buildtrees\gtkmm\src\<version>.clean\gtk\gtkmm\window.cc`). Visual Studio opens them without asking, and *Step Into* continues from gtkmm's `.cc` files into GTK's `.c` files. Generated files such as `config.h` are there as well. With `-FromSource`, vcpkg's own buildtrees in `C:\ink-vcpkg` have the sources of the packages it built on your machine; vcpkg keeps them unless told otherwise (`--clean-after-build`). Visual Studio only opens a file whose checksum matches the PDB's, so the sources must belong to the devlibs you build with: run `setup.cmd` again after switching devlibs.

## Debug or RelWithDebInfo

Both configurations have full debug information. Debug uses the debug C runtime with its checks (iterator validity, heap checks) and the debug variants of all dependencies, and nothing is optimized, so stepping is exact. RelWithDebInfo is optimized: some variables show as *optimized away* and stepping jumps around.

Measured with `tests\run-inkscape-benchmark.ps1` on a large generated drawing (3000 Bezier paths with gradients, 30 blurred and 20 clipped groups; 16 vCPUs, median of three runs):

| | Debug | RelWithDebInfo |
| --- | ---: | ---: |
| Start to the start screen | 3.2 s | 1.4 s |
| Open the drawing until it is rendered | 22.2 s | 4.5 s |
| Zoom in one step (three steps) | 1.6, 3.2, 3.7 s | 0.35, 0.6, 0.7 s |
| Export it as PNG from the command line | 107 s | 23.6 s |

Debug is about five times slower wherever Inkscape renders, and about twice as slow to start. Of five scroll steps, four took no time to speak of in both; the one that needed new rendering took 1.1 s in Debug and 0.2 s in RelWithDebInfo.

Use **Debug** while you step through code or chase a crash: the debugger shows every variable and line, and the debug runtime stops at invalid iterators and heap corruption (it found three such bugs in Inkscape while this setup was made). Use **RelWithDebInfo** for everyday work with real drawings, and to judge performance; it still has symbols for call stacks and breakpoints.

## Running the tests

The tests are not part of *Build All*. Build the target `tests` and run `ctest` in the build folder; some tests need ImageMagick and a POSIX shell (Git for Windows' `usr\bin`) on `PATH`. See [DEVELOPMENT.md](DEVELOPMENT.md) for the scripted way.
