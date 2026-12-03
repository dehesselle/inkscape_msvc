# Operations

This document covers how this repository's builds are run: the build machines we use, the continuous integration, its caches, and releases of the devlibs.

## Build machines

Builds and tests run on throwaway Windows cloud machines ("devboxes"), provisioned with [scripts/provision-build-machine.ps1](../scripts/provision-build-machine.ps1) (see [DEVELOPMENT.md](DEVELOPMENT.md#build-machine)); code is edited locally. Use 16 vCPUs, 32 GB of memory and a 200 GB disk: provisioning and a full from-scratch build of everything (both Inkscape configurations, tests, devlibs and portable archive) use about 47 GB of the disk, and packing the portable archive needs about 10 GB of memory. On such a machine, provisioning takes about 10 minutes and the whole chain from an empty machine to a tested build, devlibs and portable archive about 2.1 to 2.5 hours, most of it for the dependencies; [from-scratch-build.md](from-scratch-build.md) has the measurements of two providers.

Our private justfile (not committed) has the recipes:

| Recipe | Purpose |
| --- | --- |
|| `just provision <alias>` | copy the provisioning script with what it reads to the box and run it with `-Yes` and autologon ||
| `just sync <alias>` | copy the committed `HEAD` of this repo to `C:\work\inkscape_msvc` on the box |
| `just run <alias> <command>` | run a PowerShell command in `C:\work\inkscape_msvc` on the box |

A box that isn't needed any more is deleted. Its binary cache (`C:\ink-vcpkg\archives`) can be kept as an archive and unpacked into the same folder on the next box: every package whose ABI is unchanged restores from it instead of being built. The cache keys hold a hash of the compiler binary, which the provisioning pins, so the cache of one box hits on another.

## Continuous integration

[.github/workflows/ci.yml](../.github/workflows/ci.yml) runs on GitHub's standard `windows-2025` runners (4 vCPUs; Windows Server 2025, whose own `tar` reads 7z as `setup.ps1` needs; the label gives the image `windows-2025-vs2026`, with Visual Studio 2026 Enterprise) for pushes to `main`, pull requests, tags `v*` and manual runs. Changes to `docs/` and Markdown files alone don't start it. It has three jobs:

1. **devlibs** builds the dependencies with all features and exports them (`export-devlibs.ps1`), as the artifact `devlibs`. It first runs `provision-build-machine.ps1 -Yes -NoIde -NoTestTools` for the pinned Build Tools (DESIGN principles 7 and 8) and a vcpkg clone at the baseline in `C:\ink-vcpkg`. The later steps need no environment from it: `build-deps.ps1` and `export-devlibs.ps1` find the Build Tools and set vcpkg's environment themselves, as on build machines. The binary cache is `C:\ink-vcpkg\archives`, as on build machines and developer machines.
2. **inkscape** builds `msvc-debug` and `msvc-relwithdebinfo` in parallel with the runner's own Visual Studio (2026, against the devlibs of the pinned 2022 Build Tools), as a developer would: `setup.ps1 -Yes -Devlibs` with the job's archive, then `build-inkscape.ps1 -Build -Install`, which keeps the devlibs that setup recorded in the presets, then `tests\run-inkscape-smoke.ps1` on the prefix. `tests\check-footprint.ps1` takes a snapshot before setup and fails the job if setup or the build changed anything outside the clone, `C:\ink-vcpkg`, the checkout and ccache's folder (DESIGN principle 14). It ignores Firefox's user folders and `HKCU\Software\Mozilla`, which the runner image's Firefox creates by itself now and then, and `StructuredQuery.log` in `%TEMP%`, which Windows' search component writes by itself. The prefixes are uploaded as the artifacts `inkscape-<preset>` (14 days) and are not released. The `msvc-relwithdebinfo` job also makes the portable archive (`scripts\package-inkscape.ps1`, at upstream's `-mx9` settings), checks it against its `.sha256`, unpacks it and runs the smoke test on it, and uploads it as the artifact `inkscape-portable` (14 days, not released). It carries the Visual C++ runtime of the runner's Visual Studio 2026.
3. **release** runs for tags `vYYYY.MM.DD` only, and only when both Inkscape builds passed. It publishes the devlibs archive and its `.sha256` as the GitHub release `vYYYY.MM.DD`, which `setup.ps1` lists (see [MANUAL.md](MANUAL.md#setting-up)). The archive is named after the tag with the same version string, `inkscape-devlibs-msvc-x64-YYYY.MM.DD`.

A cold build of all dependencies on 4 vCPUs took 2 hours 58 minutes in the devlibs job. The build step stops after 300 minutes (GitHub's job limit is 6 hours), and the binary cache is saved with what was built, so re-running the job resumes from there.

ccache can't cache MSVC's `/Zi`, where all compilations of a target write one PDB. The CI passes `-DCMAKE_POLICY_DEFAULT_CMP0141=NEW -DCMAKE_MSVC_DEBUG_INFORMATION_FORMAT=Embedded` and ccache as compiler launcher through `build-inkscape.ps1 -CMakeArguments`. That makes CMake compile with `/Z7`: the debug information goes into the object files, and the linker still writes the PDBs. Inkscape and its bundled libraries require CMake versions older than 3.25, so they leave the policy unset and take the default. The job prints `ccache --show-stats` after the build.

### Nightly patch check

[.github/workflows/patches.yml](../.github/workflows/patches.yml) applies the patch series to the current Inkscape master: `apply-patches.ps1 -Commit <master>`, with each submodule series onto the submodule commit that master records. It builds nothing and takes a few minutes. It runs nightly, by hand, and on pushes to `main` that change `patches/`, `inkscape.commit`, `apply-patches.ps1` or the helpers it uses. A failure means a patch no longer applies to master: time to bump the Inkscape commit ([DEVELOPMENT.md](DEVELOPMENT.md#inkscape-commit)). The apply step's log names the patch, and the run's summary shows how many commits master is ahead of the pinned commit. GitHub emails failed scheduled runs to whoever last changed the workflow's `cron` line, and disables scheduled workflows of a public repository after 60 days without activity.

### Caches

All caches are saved on `main` only. Tags and pull requests read `main`'s caches, and older entries of a cache are deleted when a new one is saved.

| Cache | Key | Contents |
| --- | --- | --- |
| Devlibs | `devlibs-<inputs>` | the exported archive. `<inputs>` is a hash of the manifest, `vcpkg-configuration.json`, `ports/`, `triplets/`, the scripts that provision, build and export, and `.vsconfig`. On a hit, the devlibs job only uploads it, so changes that touch only Inkscape cost about two minutes there. Tags always export anew. |
| Binary cache | `vcpkg-bin-<inputs>-<run>` | `C:\ink-vcpkg\archives`, saved when packages were added, also after a failed or timed-out build. After a successful build, zips of packages that are no longer installed are pruned (the ABIs in `vcpkg_installed\vcpkg\status`). |
| ccache | `ccache-<preset>-<run>` | one per preset, at most 2 GB each, saved even when the build fails. |

## Releases

A release is the devlibs archive of one commit of `main`, published by the CI. To release: push to `main`, wait for a green run, then `git tag vYYYY.MM.DD` on that commit and `git push origin vYYYY.MM.DD`. A tag that doesn't match the pattern fails at the first step. The release job builds nothing new: the devlibs export restores every package from the binary cache of that commit's run.

Devlibs belong to the commit they were built from (`devlibs.json` records it), and `setup.ps1` warns when a checkout's dependencies differ from that commit's. Release after every change to the dependencies (`vcpkg.json`, `vcpkg-configuration.json`, `ports/`, `triplets/`) that the patch series needs, so that a developer on the newest commit finds matching devlibs.

Releases hold the devlibs only. The portable Inkscape archive ([DEVELOPMENT.md](DEVELOPMENT.md#packaging-inkscape)) is a CI artifact of every run (`inkscape-portable`), not a release asset.
