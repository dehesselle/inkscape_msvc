# Relocatable dependency sources

This document records an investigation: how the debugger could show the dependencies' sources without the fixed vcpkg root `C:\ink-vcpkg` (DESIGN principle 13), with the devlibs and their sources in any folder. Tested on 2026-11-30 with the devlibs of commit bfeaa7b, Visual Studio 2022 17.14.37906.3 and Visual Studio 2026 18.12.12412.261.

## The problem

The PDBs of the dependencies record the absolute paths of their sources, below `C:\ink-vcpkg\buildtrees` of the machine that built them. The debugger opens a source file at that path, so today the sources must be there: `setup-dev.ps1` unpacks them to `C:\ink-vcpkg\buildtrees`, and builds from source must run vcpkg in `C:\ink-vcpkg`. Everything else (devlibs, checkout, build trees) can be anywhere.

## Options

| Option | How | Result |
| --- | --- | --- |
| Fixed root (today) | sources at the recorded paths | works without any setting; needs `C:\ink-vcpkg` |
| Source indexing (srcsrv) | a `srcsrv` stream in each PDB maps each recorded path to `%INKSCAPE_VCPKG_SOURCES%\<path below buildtrees>` | works anywhere, see below; needs one Visual Studio option and an environment variable |
| Source Link | the linker embeds a JSON map from local paths to URLs (`/SOURCELINK`), the debugger downloads the files | needs the sources on an HTTP server, at URLs fixed when the DLLs are linked; not tried |
| *Browse* | the developer points Visual Studio to one file of a library when it shows *Source Not Found* | works per library and per solution, a manual step each time; not tried here |
| A directory junction `C:\ink-vcpkg` to another folder | moves the files, not the path | needs `C:\ink-vcpkg` all the same |

## Source indexing, tested

The test moved `C:\ink-vcpkg` away, unpacked a devlibs archive into `C:\reloc` and the sources of all 79 packages that carry them (`share\<port>\pdb-sources.tar.xz`) into `C:\reloc\src`, and wrote a srcsrv stream into each of the devlibs' 272 PDBs with `pdbstr` from the Debugging Tools for Windows:

```text
SRCSRV: ini ------------------------------------------------
VERSION=2
VERCTRL=inkscape-msvc devlibs
SRCSRV: variables ------------------------------------------
SRCSRVTRG=%INKSCAPE_VCPKG_SOURCES%\%var2%
SRCSRV: source files ---------------------------------------
C:\ink-vcpkg\buildtrees\gtkmm\src\gtkmm-4-a8af53a92e.clean\untracked\gtk\gtkmm\window.cc*gtkmm\src\gtkmm-4-a8af53a92e.clean\untracked\gtk\gtkmm\window.cc
...
SRCSRV: end ------------------------------------------------
```

The stream has no command (`SRCSRVCMD`): srcsrv only computes the target path, and a variable it can't resolve from the stream it takes from the environment. The source files list (`srctool -r`) is the same that the triplet hook archives, so `srctool` found 40,084 files to map; 333 more below `buildtrees` are not in the archives, and 124,205 are outside (Windows SDK, compiler headers). Indexing all 272 PDBs took 20 seconds. Inkscape Debug was then built against these devlibs (its build tree hard-links the indexed PDBs), with the user variable `INKSCAPE_VCPKG_SOURCES=C:\reloc\src`.

Results:

- **cdb** (Debugging Tools 10.0.26100.9457) with `.srcpath srv*`, at a breakpoint in glibmm, showed `ustring.cc` from `C:\reloc\src`; without the source server it showed nothing.
- **Visual Studio 2022 and 2026**, *Open Folder*, F5 to `InkscapeWindow`'s constructor, *Step Into* `set_resizable`: with *Tools > Options > Debugging > General > Enable source server support* off (the default), *Source Not Found* for `window.cc` with *Browse*; with it on, Visual Studio opened gtkmm's `window.cc:704` and `window.h:217`, then GTK's `gtkwindow.c:5875`, all from `C:\reloc\src`, the same lines as at the fixed root, and showed no dialog. Visual Studio warns before running a source server command, and this stream has none.

## What an implementation would take

- **Indexing:** `export-devlibs.ps1` writes the stream into every PDB of the export after `vcpkg export`. Done there, it changes no package ABI and needs no rebuild; the Debugging Tools are already a requirement of build machines.
- **Sources:** `setup-dev.ps1` unpacks them into a folder of the developer's choice (for example next to the devlibs) instead of `C:\ink-vcpkg\buildtrees`, and sets `INKSCAPE_VCPKG_SOURCES` for the user. Visual Studio has to be restarted to see a new variable.
- **The option:** the developer turns on *Enable source server support* once. MANUAL.md would say so; a script could set it through Visual Studio's automation interface, but not without starting Visual Studio.
- **Both ways at once:** the PDBs keep their original paths, so the fixed root keeps working without the option. The stream only matters where the recorded path doesn't exist.
- **Builds from source** (`-FromSource`) record the developer's own paths, and vcpkg keeps its buildtrees, so with vcpkg in another root they would work as they are. What stops them is the triplet hook's hard stop (principle 13), which guards binary caches shared between machines: a package built elsewhere carries that machine's paths under the same ABI. Lifting the stop would need the hook to index every package when it is built, which changes every ABI once.

## Recommendation

Keep the fixed root as the default: it needs no setting, and its only requirement is a folder in `C:\`. If developers ask for another location, add the source index to the devlibs as an additional way (export and `setup-dev.ps1 -SourcesDir`), which costs 20 seconds per export and one Visual Studio option for those who use it.
