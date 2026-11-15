# Release preparation

## Source and naming

The addon folder and manifest are `SWMG/SWMG.toc`; the public name is **Shadow Wizard Money Gang**. Keep the saved-data global and historical integration identifiers stable. Source control should contain runtime source, tests, tools, docs and intended branding assets. Scratch data, backups, saved variables and generated ZIPs are ignored.

## Version format

Use `MAJOR.MINOR.PATCH-alpha` during alpha, `MAJOR.MINOR.PATCH-beta` during beta, and `MAJOR.MINOR.PATCH` for release. Keep the stage suffix unnumbered: no alpha1, alpha2 or beta1. Increment the numeric version for each subsequent update (for example, 0.9.116-alpha to 0.9.117-alpha). Change the stage only when the owner chooses to move to beta or release.

Keep the TOC, current changelog heading, installed copy and generated ZIP version in sync. Preserve historical changelog entries as originally released.

## Prepare a candidate

1. Update `## Version` in the TOC and add the matching changelog entry.
2. Confirm the owner's chosen project license is recorded in the repository and matches the CurseForge project setting. Preserve upstream recipe licensing and notices.
3. Run the Lua regression suite and packaging checks from `docs/DEVELOPMENT.md`.
4. Build with `python -B build.py` and inspect the ZIP and SHA256.
5. Install a clean copy in WoW Forever and check the flows below.

The build is intentionally independent of GitHub and CurseForge credentials. It creates a local artifact and never uploads it.

## In-game checks before publication

- A clean install loads and enables without Lua errors; existing saves survive a reload.
- Open with `/sw`, dock/undock, resize, and verify native AH and EllesmereUI tabs.
- Run a market scan, switch pages during it, and verify completed status and offline prices after reload.
- Import a profession, learn a recipe, reload, and check known/all recipes and both crafting modes.
- Check current quotes and buy a low-cost item/material, post it, then cancel it. Verify success and inventory/ledger changes, including multiple consecutive actions.
- Check material price caps, partial fills and reservations across two recipes sharing a material.
- Open sale mail, collect through normal mailbox controls and SWMG, and check Accounting for net proceeds and units. Reopen the mailbox to confirm income is not duplicated; verify unknown costs stay unknown.
- Check DE materials, missing-price behavior and history panels.
- Check writ/crate prices, quantity controls, row stability and cooldown views.
- Confirm closed/idle windows and repeated tab switches remain responsive.

Use a small test budget for live transactions. Offline mocks cannot prove server permissions, throttling, fills or skin compatibility.

## Initial CurseForge submission

Upload the installable ZIP from `dist/` through the project's file page. Select the actual WoW Forever game version and mark this candidate **Alpha**; do not select a different game flavor to work around a missing option. Add the public changelog, verify title/logo/description/license, then submit for moderation.

Official file and release-type documentation:
https://support.curseforge.com/support/solutions/articles/9000197242-file-project-types-and-additional-fields

Later, a tagged GitHub release can trigger a packager/upload workflow. Configure that separately after the initial package and project metadata are approved. Keep API tokens in repository secrets, never in source files.
