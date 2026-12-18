# Development

## Layout

- `SWMG/`: runtime Lua, the manifest and third-party notices. This is the folder installed in the game.
- `tests/`: offline Lua 5.1 regression suite and Python packaging checks.
- `tools/`: optional catalogue regeneration tools; never loaded by the addon.
- `docs/`: contributor and release guidance.
- `branding/`: project artwork.
- `build.py`: release manifest validation and deterministic ZIP packaging.
- `work/`, `backups/`, `dist/`: local scratch data, backups and build outputs; ignored by Git and excluded from the addon ZIP.

The local workspace's historical directory name has no effect on the installed addon name. Public packages always contain a single `SWMG/` root. Do not publish local saved-data replays or development history.

## Module map

The TOC is the authoritative load order. All runtime modules receive the same addon namespace as their second vararg. Initialization belongs in `Main.lua`, which loads last.

| Responsibility | Main modules |
| --- | --- |
| DE data and valuation | DisenchantData, Overrides, Engine, Inventory, DEBatch |
| Auction transport and scans | Scanner, Market, SharedMarket, ListRefresh |
| Saved observations and prices | Persistence, PriceStorage, LibDeflate, ArchiveStorage, HistoryRetention, Snapshot, DECache, DEPreview, SavedMarket, HistoryIndex |
| Quotes, orders and trade confirmation | Trading, TradeProgress, CraftShopping, SellingSelection, OwnedAuctions |
| Crafting models and catalogue | Crafting, Professions, RecipeCatalogue, CraftCatalogue, CraftDE |
| Recipe/Favor/writ/crate comparisons | RecipeDiscovery, FavorRecipes, Writs, Crates, FirstAid |
| Inventory, accounts and accounting | Inventory, Ledger, Accounts, Mailbox, VendorTrade |
| Scheduling and derived views | Performance, Preload, Workflow, Home, MarketInsights |
| Integration and presentation | Integration, Windowing, DisenchantUI, SuiteUI, EnhancedUI, ProfessionUI, WorkflowUI, HomeUI, AccountUI |
| Bundled factual datasets | BuiltinRecipes, FavorData, WritData, CrateData |

The flat runtime directory keeps WoW packaging and TOC references simple. Domain boundaries matter more than adding folders. Some UI builders are large; extract a cohesive component when changing it, rather than splitting files mechanically.

## Contracts to preserve

- `A.GetBaseYields` owns baseline/custom yield data. `A.GetYields` applies learned-sample policy and falls back to the base provider.
- Money values are integer copper where transactions require exact amounts; starting-price estimates must not be mislabeled as verified unit quotes.
- Unknown prices are not zero. Do not turn missing inputs into profit.
- Saved-price analysis must not silently start live auction searches.
- Price changes invalidate derived views through existing revision keys. Reuse cached results and the bounded background scheduler.
- Trading records success only after the relevant native confirmation. Preserve protected-click requirements, quote limits and stale-result guards.
- Mail accounting reads settled invoices before collection and retries unavailable details for a bounded interval. Collection hooks must pass through the original action exactly once, preserve return values and never block it on an import error. Partial reads must not retire invoice fingerprints.
- `ForeverDisenchantDB`, historical frame names, skin registrations and profile identifiers remain compatibility keys. Visible branding is SWMG.
- Never include account saves, captured auction snapshots, credentials, temporary mocks or local install paths in a release.

## Test

Python 3.9+ and Lua 5.1 or LuaJIT are required. No third-party Python packages are needed.

```text
python -B tests/run.py --lua lua5.1
python -B tests/test_build.py
```

On Windows, a compatible Lua 5.1 DLL can be used instead:

```text
python -B tests/run.py --lua-dll "path/to/lua51.dll"
```

The local runner also detects the existing OBS Lua DLL when no runtime argument is supplied. Tests emulate client APIs; they do not replace in-game checks.

An optional `--saved-variables PATH` performs a read-only replay of an existing save. Keep the input and generated fixtures private. Very large saves may exceed Lua 5.1's single-function constant limit; local replay utilities can normalize them before use.

## Build

```text
python -B build.py
```

The TOC version determines `dist/SWMG-VERSION.zip`. The builder rejects missing/unlisted Lua modules, duplicate manifest entries, unsafe paths, BOMs and a missing changelog entry. It includes only TOC modules, the manifest and explicit documentation/license files. Archive order and timestamps are stable; hashes are written beside the ZIP.

## Catalogue maintenance

Normal builds use checked-in Lua datasets, with no network access or external-addon dependency. Regeneration is separate:

- `tools/bundle-recipes.py --source PATH --lua-dll PATH`: pinned OneForAll 6.2.1 profession snapshot.
- `tools/build-favor-data.py --source PATH --data-dir PATH --lua-dll PATH`: pinned recipe source plus captured commerce catalogue. A previously captured recipe JSON can replace `--source`/`--lua-dll` with `--recipe-json PATH`.
- `tools/build-writ-data.py --source PATH`: directory containing factual writ JSON, levels JSON and the original source hash input.
- `tools/build-crate-data.py --source PATH`: captured favor.js containing the factual crate records.

Use `--output` to generate a review copy where supported. Review dataset diffs, provenance and tests before replacing bundled data. Never erase unrelated notices when refreshing one dataset. Public source attribution is maintained in `SWMG/THIRD-PARTY-NOTICES.txt`.

The recipe tools deliberately reject other OneForAll versions. Regeneration requires the pinned 6.2.1 source snapshot or the documented captured input; installing a newer OneForAll does not update SWMG's bundled data.


## Shared fixes and price refreshes

Apply a reusable improvement to every affected page in the same change. Audit the shared data path, warm list caches, selected details, charts and tooltips before treating a single-page fix as complete.

Saved-price consumers use A.PriceRevision() (realm/character scope, archive changes, live observations and lookup readiness) in their cache identity. Add page-specific settings and inventory revisions where needed. Do not use a clock in a long-running job identity; apply age-based expiry after publication. DE valuation also keys on its actual material prices and observation revisions, so lookup preparation alone does not restart it.

Price changes must recalculate locally from retained observations. Opening another tab must not launch an auction scan. Keep current rows visible while bounded background work prepares replacements, reuse completed results while inputs are unchanged, and update the selected details with the published row.

Historical archive views and checked transaction quotes have separate purposes: preserve their original observations and approvals. A saved estimate must never become an auction ID, a live stock guarantee or purchase authorization. Retain price limits and manual selling drafts.

For price-related changes, run the shared tests in tests/price_refresh.lua along with the existing page and transaction tests. Cover an already-open page, leaving and returning to a warm page, unavailable prices, preserved history, zero unsolicited AH queries and bounded work on a large list.

## Transaction feedback

TradeProgress is session-only presentation state, scoped to the active character and page. It may observe existing transaction states and matched receipts; it must never send, retry, authorize or infer a transaction. Keep protected auction calls in their existing physical-click chain, and avoid refreshing controls before those calls. Progress counts represent confirmed actions and required material quantities covered, not inferred success from a missing listing or an updated bag.

Keep final counts visible through local refreshes and tab changes while allowing newer validation feedback to remain readable. Reuse the existing page status areas and the common color roles. Test duplicate replies, partial fills, stale prices, timeouts, a late receipt after Stop, and character changes. No progress records belong in SavedVariables.


Run Market:TradeTick before optional background work in the main update loop. Cancellation requests check server throttle readiness before entering the waiting state and expire after 15 seconds without a matched receipt. Timeout recovery releases the UI and reports an unconfirmed action; it must not retry, infer success or record a ledger entry. Do not wrap protected auction calls in pcall or move them into a timer. Attribute another addon's blocked-action event only when it matches the API currently executing synchronously in our own call.

Cancellation receipts include AUCTION_CANCELED (exact ID or the zero-ID sentinel), AUCTION_HOUSE_SHOW_NOTIFICATION with Enum.AuctionHouseNotification.AuctionRemoved, and CHAT_MSG_SYSTEM with ERR_AUCTION_REMOVED. Generic removal notices require one waiting CancelAuction call. Dispatch these before optional chat observers; sold/expired notices and disappearance from owned results are not cancellation receipts. Remove the confirmed auction ID from the existing owned list before UI refresh, preserving remaining rows and undercut checks. Single cancellations must not clear and re-query that list merely to remove their confirmed row.

TradeUpdates owns receipt-driven list reconciliation. A confirmed Shopping/DE purchase may start one targeted search for the purchased variant, through the existing throttled query engine. Capture the displayed result before submission and reject callbacks after the page/result changes. Preserve quantity and ceiling fields; refresh callbacks never buy. Craft material plans retain their existing next-material query. Purchased exact auction IDs are session-only exclusions; never alter archived scan offers.

Confirmed postings apply temporary bag-quantity limits while the native cache settles. Re-read at most every 0.5 seconds for up to five seconds, release the limit as soon as native counts catch up, and stay idle on hidden/unrelated pages. Keep valid selections and manual prices; cap the posting quantity to the remaining stock. Owned-auction refresh is a single deferred read when Auctions is visible, with existing rows retained. Do not infer a receipt from bag or listing changes. Test late receipts after AH closure, duplicate confirmations, failed refreshes, partial stacks and stale callback isolation in tests/trade_updates.lua.

## Action wording

Use A.ActionText for shared action labels. Check prices requests a selected-item or recipe quote; View listings opens the listing comparison; Search filters or searches the current view. Keep Refresh list for the current list, Update market for the full market scan and Recalculate for local saved-data calculations.

Use A.MaterialBuyText for material orders. Buy now accepts a fresh quote, including a reviewed remainder. Buy next continues an accepted batch. First Aid includes the quoted purchase quantity. Keep bulk-buy scope explicit with Buy all at this price. Button text must never determine purchase authorization or replace existing transaction checks.

Keep help/status instructions in sync with their button labels. Transaction reviews name the action (Post now, Cancel auction or Start cancelling); Back only dismisses the review.


## Market navigation

Update market uses the per-character scan mode selected in More > Settings and never changes the active page. Refresh its shared progress controls without calling OpenSuite or resetting recipe quantities or selling drafts. Moving scan controls must not change scanner transport, throttling or retained data.

Refresh list resolves the visible context before starting work. Live Shopping offers use one exact-variant search, even for an empty result; Auctions queries owned listings; an item-history view queries its displayed item. Selling reloads bags before collecting the currently filtered items. Other market and profession lists retain bounded grouped checks for their filtered items and related materials. No full-market query is implied.

Keep previous rows while a request runs, preserve quantity and price fields, and reapply the selected sort only after successful explicit refresh. Publish Shopping results through ReplaceShoppingListings so automatic and manual refreshes share purchased-auction exclusions and stale-result guards. Page changes must not redirect a callback into a different view. Stop, failures and metadata waits must end the shared progress state, without retries or transaction calls. Cover these routes in tests/current_refresh.lua and retain tests/list_refresh.lua and tests/trade_updates.lua.

Shopping is the normal saved-market browser. The internal Scan page key remains only for the saved-snapshot viewer reached from History > Scan log; it has no top-level tab. Keep its explicit archive isolation and bounded view cache. Load complete scan in Settings restores locally and stays on Settings. Retain the regression coverage in tests/market_navigation.lua.

## Shopping navigation

A physical click on a Shopping search or saved-list row opens its exact-variant listings when the AH is open and the player is out of combat. Programmatic SelectItemRow remains selection-only; live-offer clicks select a price tier/auction and never buy. Shift-click inserts an item link without navigating. Buy now remains a separate protected click; stale results use the header Refresh list action.

Market:OpenListings captures one session-only return state by reference, then shows an empty loading view for the selected item. Back restores the query, source list, sort, offset, selection and quantity/ceiling fields without launching a full-market query. Saved price updates still use the shared bounded refresh pipeline. Do not copy whole catalogues or store navigation state in SavedVariables.

Back may stop only the displayed item's read-only lookup; it cannot abandon a pending transaction or interrupt an unrelated job. Publish a lookup reply only while its captured Shopping view/result is still active. Keep the return state through an empty result or failed lookup, and discard it when starting a new saved search. Regression coverage is in tests/shopping_navigation.lua, with existing purchase checks in tests/workflow_followup.lua.

## Navigation and consolidated views

Navigation.lua owns session-only page memory, scoped to FeatureState and the suite frame. Keep row arrays by reference; do not serialize navigation state or copy scan catalogues. Restore selection against current results after loading completes, matching auction IDs, recipe IDs and character-scoped ledger IDs. A removed row must lose selection. Explicit search/filter changes and Refresh list keep their intentional reset/sort behavior. Contextual Shopping visits use VisitShopping; Back cannot abandon a submitted transaction.

Crafting owns recipe favorites, personal notes and restock editing in RecipeSettingsUI.lua. Keep the legacy recipe model/routes readable for compatibility, but do not add a duplicate Recipes tab. Hide the material purchase panel while editing recipe settings. Imported favorites and existing recipeNotes/craftRestock records remain authoritative. Money fields use the shared coin input and retain exact copper validation.

AccountingUI.lua shares accountingScope/accountingDays across Overview, Transactions, Sales and Characters. Existing P/L preferences are fallback values until changed. AccountWork accumulates report rows under its existing budget; Transactions must reference original ledger entries so cost edits persist. Include accountScope when matching entry IDs, since IDs are local to each character. Do not count unknown costs as known profits. Report filtering never requests market data.

The header owns current-list refreshes. Embedded First Aid hides its local refresh control; the standalone profession fallback retains it. Materials is an Enchanting option and Vendor -> AH is a Deals mode. Scroll surfaces track row geometry and window height, and only reanchor when layout changes. Regression checks live in tests/navigation_cleanup.lua alongside the existing transaction, scrolling, import and current-refresh suites.

Profession dropdowns use RecipeProfessionChoices in RecipeCatalogue.lua. Read the small bundled profession index plus already available imported names; never call CraftingRows or decode recipes merely to open a menu. Choices must stay available during loading and empty learned/favorite/search results. Selecting a profession does not silently change recipe access or price filters. Regression coverage is in tests/profession_choices.lua.

### On-demand DE work

Automatic market restoration and price changes use `RequestDERebuild`, which marks hidden DE results dirty without evaluating offers. Page-started preview and valuation jobs carry `visibleOnly` and pause offscreen; explicit local calculations remain usable by the data layer. Full-market preload skips both Disenchant and Craft -> DE so they cannot delay ordinary Crafting. Other pages use shared market/history indexes independently. Never make recipe visibility or a live price refresh depend on a hidden DE job. The shared status bar must show only visible local analysis or the active market request.

List refresh honors the native AH throttle, reports whether it is waiting to send or waiting for a response, stops a continuous native busy state after 30 seconds, and retains a 90-second overall queued-action deadline. Do not bypass server readiness or retry purchase/post/cancel submissions.


## Retained price data

Persistence format 2 accepts legacy raw tables and format 1, preserving unknown fields, exact scalars and shared/cyclic references. Compact dense arrays omit their numeric keys; repeated strings use a bounded dictionary. It is typed data, never executable Lua.

ArchiveStorage schema 3 compresses immutable blocks of 64 rows, with a print-safe codec and checksum validation before publication. Compression is limited to one block per maintenance slice; blocks over 16 KiB remain raw. The session decompression LRU is capped at 128 blocks / 2 MiB of row text. Schema 1 and 2 readers remain supported. Account-wide metadata pooling and mark/sweep cleanup retain their original ownership rules.

HistoryRetention runs through the shared maintenance budget, stages changes independently, and abandons work after archive/live-history revision changes. Keep the five newest complete full-market snapshots per shared market and client interface within the 90-day window. Rank by completion time, owner scope, then local ID. Other scans and live checks keep the current UTC day and seven previous days of detail. Consolidate older observations by UTC day, exact variant and price basis. Store sums and counts, not averages of averages; count missing/sold-out observations without pricing them as zero. Keep complete-only price sums separately and only include fresh complete-market quantities in supply averages.

Preserve latest actual observations (including sold-out states), latest positive quotes and their original timestamps separately from chart averages. Retain the latest gear and partial catalogues for offline consumers. When a character’s complete-scan pointer ages out of the five, restore from the newest compatible complete scan in the shared market. Exclude already-rolled rows from history. Live history keeps its latest actual point for existing quote readers; exclude its rolled copy from charts. Do not merge realms, interfaces or item variants, or treat starting asks as unit quotes. No migration may issue auction queries or rewrite the game save externally.

Regression coverage: tests/history_retention.lua, tests/storage.lua and tests/persistence.lua. Before releasing a migration, replay a private save read-only, compare every original row through compression, compare independently calculated daily sums/counts, verify all latest actual quotes and cold reload, and measure size/encode cost. Never commit the replay input or its account paths.


### Compressed-data read performance

HistoryWork adds session-only valuation scalars to existing unit-price references. VisitPriceStats traverses these inputs and live quotes without ArchiveRow or decompression, coalescing same-market daily samples by count. PriceStats keeps its cache across minute changes but expires at exact rolling-window and staleness boundaries; successful live checks still invalidate it through PriceRevision. Do not add these derived inputs to SavedVariables.

PriceHistory uses the indexed basis to skip irrelevant archive blocks before decoding. The decompression LRU keys on immutable encoded content, not scan ownership or a global archive revision; decode cells using each caller's own columns and metadata directory. Keep the 128-block / 2-MiB text limits and avoid holding obsolete scan objects.

Tests in tests/compressed_performance.lua cover zero historical row reads during prepared valuation, live invalidation, expiry, basis filtering, metadata isolation and bounded eviction. Profile cold recipe preparation and repeated cached tab navigation separately from initial background index loading; offline CPU timings do not establish live-client FPS.
