# Manual

This document is for developers who want to build, run and debug Inkscape on Windows with Visual Studio.

## Prerequisites

- Windows x64. Tested on Windows Server 2025; `setup-dev.ps1` needs a Windows whose own `tar` reads 7z archives, which current Windows 11 does.
- Visual Studio 2022 or 2026 (Community is enough) with the workload *Desktop development with C++*. It brings the MSVC compiler, the C++ CMake tools and the Windows SDK.
- [Git](https://git-scm.com) and [Python 3](https://www.python.org) on `PATH`. Inkscape's build runs Python scripts.
- About 7 GB of disk besides Visual Studio: 1.4 GB for the unpacked devlibs, 2 GB for the checkout, and 3.3 GB for each build tree (Debug).
- The folder `C:\ink-vcpkg`, which a normal user can create. The dependencies' debug information names their source files there, so `setup-dev.ps1` puts the sources there (about 420 MB, 20,000 files), and a vcpkg that builds the dependencies from source must be there too. Without it everything builds and runs, but the debugger shows *Source Not Found* in the dependencies.

Microsoft Defender scans every file the compiler writes. Excluding the checkout from real-time scanning (or putting it on a Dev Drive) makes builds noticeably faster.

## Setting up

Clone this repository and run `setup-dev.ps1`:

```powershell
git clone https://github.com/dehesselle/inkscape_msvc.git
powershell -ExecutionPolicy Bypass -File inkscape_msvc\scripts\setup-dev.ps1
```

The script gets the prebuilt dependencies, the *devlibs*, from this repository's [releases](https://github.com/dehesselle/inkscape_msvc/releases). It lists the newest five (versions `YYYY.MM.DD`), and you pick one and confirm before it does anything. Other ways to choose:

| Option | Devlibs |
| --- | --- |
| `-Latest` | the newest release, without asking |
| `-Version 2026.11.29` | that release, also one older than the newest five |
| `-Devlibs <file, https URL or folder>` | a devlibs archive from elsewhere, such as one you exported yourself |
| `-FromSource` | none: vcpkg builds the dependencies (see below) |

The script then:

1. checks the prerequisites
2. checks the archive against its `.sha256` file and unpacks it into `inkscape_msvc\devlibs\`
3. clones Inkscape next to this repository (`..\inkscape`, or `-InkscapeDir`) and applies the MSVC patch series on branch `msvc`
4. writes `CMakeUserPresets.json` and `.vs\launch.vs.json`
5. unpacks the dependencies' sources into `C:\ink-vcpkg\buildtrees`, the paths their PDBs record (see [Debugging into the dependencies](#debugging-into-the-dependencies))

It took 2.5 minutes on a fresh machine (8 cores).

Devlibs belong to the commit of this repository they were built from (`devlibs.json` records it). When this checkout's dependencies (`vcpkg.json`, `vcpkg-configuration.json`, `ports\`) differ from that commit's, the script warns: the patch series may need dependencies that the devlibs lack. Then pick the release that matches your checkout, or build from source.

With `-FromSource`, vcpkg builds the dependencies from source on the first configure (1.5 hours on 16 cores with all features). That needs a vcpkg clone in `C:\ink-vcpkg`, exactly there: the build of every port fails with vcpkg anywhere else (see [DESIGN.md](DESIGN.md), principle 13). Check it out at the baseline that [vcpkg-configuration.json](../vcpkg-configuration.json) names, as the build machines do:

```powershell
git clone https://github.com/microsoft/vcpkg C:\ink-vcpkg
git -C C:\ink-vcpkg checkout <baseline from vcpkg-configuration.json>
```

The port versions come from the baseline in any case, but vcpkg's own scripts come from the clone, and they are part of every package's ABI: a clone at a newer commit builds working packages that differ from the tested ones and from the devlibs, so no binary cache of ours serves it. `setup-dev.ps1` warns about it. It also needs the *Debugging Tools for Windows*: after each package, the build lists the source files of its PDBs with their `srctool.exe`, and fails without it. Visual Studio doesn't install them; get them from the [Windows SDK installer](https://learn.microsoft.com/windows/apps/windows-sdk/downloads) by selecting only *Debugging Tools for Windows* (they land in `C:\Program Files (x86)\Windows Kits\10\Debuggers`). The devlibs don't need them. The `spelling` feature also needs the Visual Studio component *C++ Clang Compiler for Windows*: libspelling only compiles with GCC or Clang, so its port builds with clang-cl (in the MSVC ABI). A libspelling restored from a vcpkg binary cache doesn't need it, and neither do the devlibs.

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
| `python` | Python extensions: Python 3.14 from python.org with the packages of the bundled extensions, and PyGObject for extensions with a GTK dialog | none (Python in `bin\`) |

With devlibs you get the features they were built with (`devlibs.json` lists them; the releases have every feature). From source, `setup-dev.ps1` selects every feature; `-Features pdf,nls` selects some, `-Features core` none. The presets' description in Visual Studio names the selected features.

Run `setup-dev.ps1` again after pulling this repository: it moves the checkout to the new patch series and only rewrites files that changed, so builds stay incremental. Your own commits on top of branch `msvc` are not kept, so work on a branch of your own.

## Building and debugging in Visual Studio

### Open Folder (CMake)

1. *File > Open > Folder*, and pick the Inkscape checkout. Visual Studio reads the presets and configures (30 to 40 seconds with devlibs). If it doesn't configure on its own, start it with *Project > Configure Cache* (Visual Studio 2026 18.12 once didn't; in a later test on a fresh folder it did).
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

The devlibs contain the PDBs of all dependencies in both variants, and the build puts them next to the DLLs in `bin\` (as hard links, or copies when the devlibs are on another drive). So call stacks show the functions of GTK, gtkmm, GLib and the other libraries, and *Step Into* goes into them, for example from `set_resizable(true)` in `InkscapeWindow`'s constructor into `Gtk::Window::set_resizable`. The sources are there too: each package of the devlibs carries the files its PDBs name (`share\<port>\pdb-sources.tar.xz`), and `setup-dev.ps1` unpacks them to the paths the PDBs record, below `C:\ink-vcpkg\buildtrees` (for gtkmm `C:\ink-vcpkg\buildtrees\gtkmm\src\<version>.clean\gtk\gtkmm\window.cc`). Visual Studio opens them without asking, and *Step Into* continues from gtkmm's `.cc` files into GTK's `.c` files. Generated files such as `config.h` are there as well. With `-FromSource`, vcpkg's own buildtrees in `C:\ink-vcpkg` have the sources of the packages it built on your machine; vcpkg keeps them unless told otherwise (`--clean-after-build`). Visual Studio only opens a file whose checksum matches the PDB's, so the sources must belong to the devlibs you build with: run `setup-dev.ps1` again after switching devlibs.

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
