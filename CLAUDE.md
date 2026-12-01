# CLAUDE.md

This repo makes Inkscape master (GTK4) build and debug natively with MSVC and Visual Studio, with dependencies from vcpkg.

- Read docs/DESIGN.md before architectural changes and respect its core principles.
- docs/milestones.md is the plan and the log; record each milestone's result there. Milestones run with the `milestones` skill.
- docs/known-issues.md lists the known test failures and open issues; update it when one is found or fixed.
- Bump a pinned version in a commit of its own, whose message says what, from, to and why; there is no separate bump log.
- Nothing builds on the local machine. Builds and tests run on Exoscale Windows devboxes (exoscale-devbox skill); the primary box is `cpu.huge` with a 200 GB disk.

@docs/DEVELOPMENT.md

Documentation rules:

- The README stays short.
- A change that affects design, usage or behavior updates the matching document in the same change.
- DESIGN.md is kept current and carries no project history.

In `inkscape/` (the Inkscape checkout that setup makes, behind `patches/inkscape`), never `git commit -a` in the superproject: it stages submodule pointers. Commit submodule changes inside the submodule, then run `scripts/export-patches.ps1`.

Scripts in `scripts/` run under Windows PowerShell 5.1 and must stay ASCII-only (5.1 misreads BOM-less UTF-8).
