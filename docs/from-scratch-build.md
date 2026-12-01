# From-scratch build

This document records a full build from scratch with only the repository's scripts: how long each step takes, how much disk it needs, and how reproducible the result is. Measured on 2026-11-30 at commit bfeaa7b (vcpkg baseline `9eec002df1` and Inkscape commit `8d4435f6cf`), on six fresh machines at the same time: three Exoscale `cpu.huge` and three Clouding `16x32`, each with 16 vCPUs, 32 GB of memory and a 200 GB disk, Windows Server 2025, empty binary cache.

## Steps

Each machine ran the same chain, every step a script of this repository with its defaults, all optional features. The scripts had other names then: `bootstrap.ps1` is now `provision-build-machine.ps1`, `prepare-inkscape.ps1` is now `apply-patches.ps1`.

1. `bootstrap.ps1 -AutologonPasswordFile <file>`, then a reboot
2. `build-deps.ps1` (all 173 packages, debug and release)
3. `tests\run-deps-smoke.ps1`
4. `prepare-inkscape.ps1` (clone Inkscape and its submodules, apply the patch series)
5. `build-inkscape.ps1 -Preset msvc-relwithdebinfo -Build -Install`, `tests\run-inkscape-smoke.ps1` on the prefix, `tests\run-inkscape-features.ps1` on the build tree and on the prefix
6. `package-inkscape.ps1` (portable archive, `-mx9`)
7. `export-devlibs.ps1`
8. `build-inkscape.ps1 -Preset msvc-debug -Build -Install`, smoke test on the prefix, feature checks on the build tree
9. `build-inkscape.ps1 -Preset msvc-relwithdebinfo -Build -Target tests`, `tests\run-inkscape-ctest.ps1`, then again with `-Jobs 1 -CtestArguments --rerun-failed`

## Time

Seconds per step, range over the three machines of each provider:

| Step | Exoscale `cpu.huge` | Clouding `16x32` |
| --- | ---: | ---: |
| bootstrap (download and install the tools) | 542-567 | 547-589 |
| dependencies | 5531-5662 | 6150-6301 |
| dependency smoke tests | 68-70 | 135-139 |
| prepare Inkscape | 104-109 | 84-93 |
| RelWithDebInfo build and install | 409-415 | 431-443 |
| smoke test and feature checks (tree and prefix) | 72-73 | 70 |
| portable archive | 156-163 | 152-175 |
| devlibs export | 95-97 | 98-107 |
| Debug build and install | 355-369 | 369-394 |
| Debug smoke test and feature checks (tree) | 49-52 | 106-109 |
| build the tests | 68-70 | 70-73 |
| ctest, and the one-job rerun of its failures | 143-153 | 121-410 |
| **total** | **7609-7788** | **8408-8898** |

From an empty machine to tested Debug and RelWithDebInfo builds, devlibs and the portable archive took 2.1 hours on Exoscale and 2.3 to 2.5 hours on Clouding. The dependencies are three quarters of it: 92 to 94 minutes on Exoscale, 103 to 105 on Clouding. Exoscale was 10 % faster there and 7 to 15 % faster in total; the dependency smoke tests and the Debug feature checks took twice as long on Clouding, the other steps were about the same. The longest ctest (410 s) waited 300 s for a hung unit test, which passed on its own in the rerun.

Microsoft Defender kept scanning despite the exclusions that `bootstrap.ps1` sets for the build folders (they cover paths, not the compilers' temporary files or process starts): about 50 minutes into the dependencies, its process had used 41 minutes of CPU time on one Clouding machine and 52 minutes on one Exoscale machine, close to one of the 16 cores.

## Size

The same on all six machines:

| What | Size |
| --- | ---: |
| binary cache (`C:\vcpkg-cache`, 173 packages) | 737 MiB |
| downloads (sources and tools; then `C:\vcpkg-downloads`, now `C:\ink-vcpkg\downloads`) | 2.1 GiB |
| installed tree (`vcpkg_installed`) | 2.5 GiB, 23,589 files |
| vcpkg root (`C:\ink-vcpkg` without the downloads, buildtrees after the build) | 0.4 GiB |
| Inkscape checkout with both build trees and their install prefixes | 11.3 GiB |
| RelWithDebInfo build tree / Debug build tree | 5.5 GiB / 5.3 GiB |
| install prefix RelWithDebInfo / Debug | 506 MiB / 624 MiB |
| devlibs archive | 392 MiB (411 MB) |
| portable archive | 86 MiB (90.5 MB) |
| disk used, including Visual Studio and the tools (Clouding) | 47 GB |

## Reproducibility

- **Package ABIs:** all 173 packages had the same vcpkg ABI on all six machines, and 171 of them the same ABI as the binary cache built two milestones earlier on another machine (M13); the other two are poppler and poppler-data, which changed in M14. So a binary cache from any build machine serves every other one.
- **Tests:** after the one-job rerun, every machine had the same 15 ctest failures, all known ([known-issues.md](known-issues.md#known-ctest-failures)); the first, parallel run had 24 to 33, the difference being the tests that share output files and a unit test that hung once. All smoke tests and feature checks passed everywhere.
- **Archives:** the devlibs and portable archives are not byte-identical between machines (their sizes differ by a few hundred KB): the compiler and linker write timestamps, and the archives record file times.
