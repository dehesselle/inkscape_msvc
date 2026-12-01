# Milestones

This document is the milestone plan for the MSVC build and the log of what each milestone achieved. Known failures and open issues are in [known-issues.md](known-issues.md). The plan and log of M0 to M19 are in git history (`git show 825393c:docs/milestones.md`).

## Log

| Milestone | Date | Result |
| --- | --- | --- |
| Release check 2026.12.01 | 2026-12-01 | Done. The first devlibs release (tag `v2026.12.01` on 6b424ac, 408,535,154 bytes) set up a developer machine from GitHub, on two Clouding `16x32` boxes with only Git and Visual Studio Community installed with `--config .vsconfig`, no Python: VS 2022 17.14.37906.3 (MSVC 14.44) and VS 2026 18.12.12412.261 (MSVC 14.52). **Setup:** `git clone` from GitHub, `setup.cmd -Check`, then `setup.cmd` interactively in a console of the desktop session (Enter at both questions): the menu listed `prebuilt 2026.12.01  390 MB (matches this checkout)` as the default, setup downloaded the archive from the release, checked its SHA-256, unpacked 173 packages and the sources of 79, and applied the series; 183 s and 160 s. Runs with `-Yes`, `-Version 2026.12.01` and `-Latest` afterwards: 13 s each, nothing downloaded, everything up to date; the next build only relinked (15 s). Over SSH the prompts can't run, even with a pseudo-terminal (`UserInteractive` is false there); `-Yes` covers that. **Build:** `build-inkscape.ps1 -Build` with the recorded devlibs and their Python 3.14: 488 s (VS 2022) and 418 s (VS 2026). Footprint after setup and build: nothing outside the clone and `C:\ink-vcpkg` besides the test tooling's own temp folders and Windows' shim database (as in M17). Smoke test and every feature check pass on the RelWithDebInfo and Debug trees of both. **Found and fixed:** with only the components of `.vsconfig`, Visual Studio didn't load the folder as a CMake project (VS 2022: *No Configurations*, `Project.ConfigureCache` unavailable; VS 2026: no CMake toolbar; both: "install any workload" for Git); `VC.CoreIde` alone didn't help, the workload *Desktop development with C++* did. `.vsconfig` now has the workload, setup names it when it's missing, and provisioning keeps it out of the Build Tools. Tested: without the workload, setup printed the installer command with `.vsconfig`; run as printed, Visual Studio configured again. With the workload, *Open Folder* configured `msvc-debug`, *Build All* built in 392 s (VS 2022) and 332 s (VS 2026), F5 stopped in `InkscapeWindow`'s constructor, *Step Into* went through gtkmm's `window.cc` into GTK's `gtkwindow.c` from `C:\ink-vcpkg\buildtrees`, and the `SelectTool::root_handler` breakpoint hit. Also fixed: the release notes said `setup -Version`, which PowerShell doesn't run from the current folder (now `.\setup.cmd -Version`); the MANUAL's example shows the release's size and time. The MANUAL now warns that *Git Changes* lists the patched submodules as changed and *Commit All* would commit them. |
| M20 – Unit tests that run | 2026-12-01 | Done. Every gtest program runs its tests. On one Clouding `16x32` build box (200 GB, provisioned with `-NoIde`) against the release devlibs 2026.12.01: with MSVC, googletest builds **both** `gmock.dll` and `gmock_main.dll` with a copy of gtest of their own (dumpbin: both export `MakeAndRegisterTestInfo` and `UnitTest::GetInstance` and import no gtest; `gtest_main.dll` imports `gtest.dll`). So the plan's `gtest_main` wouldn't do: linked with `gtest`, `gmock` and `gtest_main`, `mod360-test` still ran no test, and gmock's failures would go to `gmock.dll`'s copy anyway. New patch `1014 CMake: Link the unit tests with gmock_main only`: one DLL with gtest, gmock and `main()`; elsewhere `gmock_main` brings gmock and gtest through its link interface (Inkscape needs CMake 3.24, FindGTest has that since 3.23). Builds: 6 and 5 min (RelWithDebInfo, Debug), tests 1 min each. All 109 single-program ctest entries list their tests (`--gtest_list_tests`) in both presets; run through ctest, they ran 517 tests, none with zero. The 42 `add_unit_test` programs (the 41 known plus `assertions-in-tests`, whose `EXPECT_DEATH` the earlier count missed) all pass. Negative check: a test with an unmet `EXPECT_CALL` and one with an unexpected call both failed (exit 1). ctest: 886 checks, 25 (RelWithDebInfo) and 26 (Debug) failures in the parallel run, 67 s and 293 s; after the one-job rerun the same 15 known ones in both presets, nothing new. **Found:** `setup.ps1` on a Build-Tools-only machine asks for *Desktop development with C++* and prints an installer command that can't add it (the workload of 5b56d90 exists only in the IDE products); fixed afterwards: setup accepts the Build Tools for command-line builds, and build machines now set up their clone with it too. |

## Plan

### M20 – Unit tests that run

41 of the 108 unit-test programs register no test and pass in ctest without testing anything: with MSVC, `gmock_main.dll` brings its own copy of gtest.

- Give the `add_unit_test` programs a `main()` that runs `gtest.dll`'s registry (e.g. `GTest::gtest_main` instead of `GTest::gmock_main`), as a patch in the `cmake` block.
- Build the tests for both Ninja presets, run ctest, and triage the programs' failures: MSVC defects get patches, the rest goes into known-issues.md.
- *Done:* every unit-test program lists its tests (`--gtest_list_tests`); ctest after the one-job rerun shows only failures recorded in known-issues.md.

### M21 – Portable archive in the CI

The CI uploads the install prefixes, not the portable archive.

- Run `scripts\package-inkscape.ps1` in the CI's `msvc-relwithdebinfo` job and upload the archive.
- To settle at the go: upstream's compression (`-mx9`, about 10 GB of memory; the runners have 16 GB) or `-Fast`; whether a release ships the archive next to the devlibs. The CI builds Inkscape with Visual Studio 2026, so the archive would carry its runtime (MSVC 14.5x).
- *Done:* a CI run produces the archive, and it passes the smoke test and the feature checks unpacked on a machine without Visual Studio.

### M22 – vcpkg baseline bump

- Bump the vcpkg baseline as [DEVELOPMENT.md](DEVELOPMENT.md#vcpkg-baseline) describes.
- In the same full rebuild, fix the old script names in files that are part of package ABIs: `scripts/setup-dev.ps1` (now `setup.ps1`) in the header of `triplets/pdb-sources.cmake`, and `scripts/bootstrap.ps1` (now `scripts/provision-build-machine.ps1`) in its message for a missing srctool and in `ports/libspelling/portfile.cmake`. The triplet is part of every package's ABI, so changing it alone would rebuild everything.
- *Done:* all packages rebuild, the tests show only the failures in known-issues.md, the bump's commit message says from, to and why, and new devlibs are released.
