# Milestones

This document is the milestone plan for the MSVC build and the log of what each milestone achieved. Known failures and open issues are in [known-issues.md](known-issues.md). The plan and log of M0 to M19 are in git history (`git show 825393c:docs/milestones.md`).

## Log

| Milestone | Date | Result |
| --- | --- | --- |

## Plan

### M20 – Unit tests that run

41 of the 108 unit-test programs register no test and pass in ctest without testing anything ([known-issues.md](known-issues.md#unit-tests-that-run-nothing)): with MSVC, `gmock_main.dll` brings its own copy of gtest.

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
