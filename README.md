# Inkscape with MSVC and Visual Studio

Build and debug [Inkscape](https://gitlab.com/inkscape/inkscape) (master, GTK4) on Windows with Microsoft Visual C++ and Visual Studio, without MSYS2. All dependencies come from [vcpkg](https://vcpkg.io). Inkscape's own CMake build is used as is, through CMake presets that Visual Studio opens directly.

This repository holds the vcpkg manifest and overlay ports, the CMake presets, a patch series that makes Inkscape compile with MSVC, and the scripts that tie it together.

> **Status:** work in progress. See [docs/milestones.md](docs/milestones.md) for what works today.

## Quick start (target workflow)

```powershell
git clone <this repository> inkscape_msvc
powershell -ExecutionPolicy Bypass -File inkscape_msvc\scripts\setup-dev.ps1 -Devlibs
```

Then open the prepared Inkscape folder in Visual Studio (*File > Open > Folder*), pick a preset, build, and press F5.

## Documentation

- [docs/DESIGN.md](docs/DESIGN.md): architecture and design decisions.
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md): how this repository is built and tested on Windows build machines.
- [docs/milestones.md](docs/milestones.md): milestone plan and log with the pinned vcpkg baseline and Inkscape commit.
