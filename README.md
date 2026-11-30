# Inkscape with MSVC and Visual Studio

Build and debug [Inkscape](https://gitlab.com/inkscape/inkscape) (master, GTK4) on Windows with Microsoft Visual C++ and Visual Studio, without MSYS2. All dependencies come from [vcpkg](https://vcpkg.io). Inkscape's own CMake build is used as is, through CMake presets that Visual Studio opens directly.

This repository holds the vcpkg manifest and overlay ports, the CMake presets, a patch series that makes Inkscape compile with MSVC, and the scripts that tie it together.

> **Status:** work in progress. See [docs/milestones.md](docs/milestones.md) for what works today.

## Quick start

With Visual Studio 2022 or 2026 (*Desktop development with C++*), Git and Python installed:

```powershell
git clone https://github.com/dehesselle/inkscape_msvc.git
powershell -ExecutionPolicy Bypass -File inkscape_msvc\scripts\setup-dev.ps1
```

The script lets you pick a release of the prebuilt dependencies (`-Latest` takes the newest). Then open the prepared Inkscape folder in Visual Studio (*File > Open > Folder*), pick a preset and the startup item *Inkscape*, and press F5. See [docs/MANUAL.md](docs/MANUAL.md).

## Documentation

- [docs/MANUAL.md](docs/MANUAL.md): setting up, building and debugging Inkscape in Visual Studio.

- [docs/DESIGN.md](docs/DESIGN.md): architecture and design decisions.
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md): how this repository is built and tested on Windows build machines, how ports and patches are maintained and the pinned versions bumped.
- [docs/OPERATIONS.md](docs/OPERATIONS.md): build machines, the CI with its caches, and devlibs releases.
- [docs/from-scratch-build.md](docs/from-scratch-build.md): time, disk and reproducibility of a full build from scratch.
- [docs/relocatable-sources.md](docs/relocatable-sources.md): investigation of debugging into the dependencies' sources without the fixed vcpkg root.
- [docs/milestones.md](docs/milestones.md): milestone plan and log with the pinned vcpkg baseline and Inkscape commit.
