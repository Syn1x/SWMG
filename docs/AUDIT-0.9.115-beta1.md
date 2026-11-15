# Pre-release audit: 0.9.115-beta1

## Scope and result

Reviewed release structure, naming, manifest order, source boundaries, data compatibility, packaging, catalogue maintenance and the existing regression/performance coverage. This is an offline-reviewed beta candidate, not a live-server certification.

## Changes

- Kept the install root and manifest consistently named SWMG.
- Replaced generic Data.lua/UI.lua names with DisenchantData.lua/DisenchantUI.lua.
- Separated the baseline DE yield provider from learned-yield selection explicitly, without changing the valuation rules.
- Grouped the TOC by responsibility while preserving the exact runtime order and all 60 modules.
- Set the configured author name, Syn1x, and the owner's chosen GPL-3.0-or-later license. Preserved upstream copyright, license and provenance.
- Replaced the 290,599-byte development-log README with a concise user guide. The original remains in local development history and is excluded from publication.
- Added source exclusions, line-ending rules, contributor documentation and release instructions.
- Replaced glob-based packaging with an explicit allowlist, TOC-derived version, required notices/license, stable ZIP metadata, checksum and content verification.
- Promoted four catalogue scripts into tools/, removed machine-specific source paths, fixed the obsolete output directory and preserved unrelated notices when updating recipe attribution.
- Added an executable Lua 5.1/LuaJIT option to the test runner while keeping the tested Windows Lua DLL route.

## Verification

- 1,241 offline Lua 5.1 regression checks passed.
- 11 packaging regression checks passed, covering version/changelog agreement, exact/reproducible contents, private-file exclusion, missing/orphan/duplicate modules, path escape, BOM rejection and required compatibility/license files.
- 234 mock UI layouts rendered without clipped-button reports or control-overlap failures. Crafting materials and DE material details were visually inspected.
- Main and profession interaction checks passed, including dock/float behavior at three scales, modals, writs, crates, First Aid and shared progress controls.
- A private saved-data replay restored charts for all 19,658 priced item variants in that fixture without auction requests.
- Warm recipe/Favor switching reused existing caches across 30 repeated cycles without new recipe quotes, catalogue steps or auction requests.
- Idle Scan and closed-window checks each ran 600 simulated frames with no history-worker calls or full-page refreshes.
- Favor, writ and crate generators reproduced the checked-in datasets from captured inputs.
- Maintained Python files parsed, and a targeted credential/account-path scan found no matches in maintained source and public documentation.

## Compatibility and remaining checks

The saved global ForeverDisenchantDB, legacy frame/skin identifiers and historical local workspace name are intentionally retained. Changing them provides no player-facing benefit and risks existing data/integration compatibility.

The installed OneForAll is now 6.2.9, while SWMG's recipe generator is pinned to 6.2.1. The wrong version is rejected clearly. Full raw-source recipe regeneration was not re-run because that original source snapshot is not available locally; normal builds and the runtime use the existing, tested bundled Lua data.

Large UI modules remain candidates for gradual component extraction during future feature changes. No broad UI rewrite or auction transport replacement was made immediately before release.

No live purchases, posts, cancellations or scans were performed during this audit. Complete the in-game checks in RELEASE.md before publication, especially consecutive protected transactions and EllesmereUI behavior. Offline CPU and geometry checks do not establish live game FPS.

Nothing was uploaded to CurseForge or GitHub during this audit.
