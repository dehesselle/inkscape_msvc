# Development

This document covers how this repository is worked on: provisioning a Windows build machine, building, and testing.

## Build machine

All builds run on a Windows machine provisioned by [scripts/bootstrap.ps1](../scripts/bootstrap.ps1). Run it elevated:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\bootstrap.ps1
```

It installs Visual Studio 2022 Community with the C++ workload, Git, Python and 7-Zip, clones vcpkg to `C:\vcpkg` at the baseline from [vcpkg-configuration.json](../vcpkg-configuration.json), and sets these machine environment variables:

| Variable | Value |
| --- | --- |
| `VCPKG_ROOT` | `C:\vcpkg` |
| `VCPKG_DOWNLOADS` | `C:\vcpkg-downloads` |
| `VCPKG_DEFAULT_BINARY_CACHE` | `C:\vcpkg-cache` |
| `VCPKG_BINARY_SOURCES` | `clear;files,C:\vcpkg-cache,readwrite` |

It also enables long paths and adds Defender exclusions for the build folders. With `-AutologonPasswordFile <file>` it configures autologon, so GUI programs can be started in an interactive desktop session for screenshots. A second run reports `Changes: none`.

Visual Studio's Developer prompt sets `VCPKG_ROOT` to the copy of vcpkg bundled with Visual Studio. Scripts in this repository therefore call `C:\vcpkg\vcpkg.exe` by path.

## Remote devboxes

We build on Exoscale Windows devboxes and edit code locally. Our private justfile (not committed) has the recipes:

| Recipe | Purpose |
| --- | --- |
| `just bootstrap <alias>` | copy `bootstrap.ps1` to the box and run it |
| `just sync <alias>` | copy the committed `HEAD` of this repo to `C:\work\inkscape_msvc` on the box |
| `just run <alias> <command>` | run a PowerShell command in `C:\work\inkscape_msvc` on the box |

## Milestones

The milestone plan and the log of results are in [milestones.md](milestones.md).
