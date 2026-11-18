# Performance review for 0.9.169-alpha

Compared with 0.9.168-alpha on the same offline Lua runtime. The review followed work from auction and bag events through saved-price lookup, profession and inventory views, chart and accounting preparation, storage maintenance, and logout. The benchmarks below cover the named paths. Client frame rendering and live auction-server response times require in-game measurement.

| Operation | 0.9.168-alpha | 0.9.169-alpha |
| --- | ---: | ---: |
| Handle a complete browse response with 19,243 variants | 18 ms | 6 ms |
| Look up 5,000 offline market prices | 69–80 ms | 46 ms |
| Pack and verify 16,000 market rows | 477–526 ms | 308–341 ms |
| Open Home and return to cached Crafting 100 times | 108–117 ms | 97–99 ms |
| Make all 2,056 crafting rows available after opening the page | 234–247 frames | 183–203 frames |
| Finish indexing 551,612 older observations | 1,719–1,784 frames | 1,532–1,558 frames |

Two replays per version alternated build order, using a fixed copy of the same save and the same observation date. Frame counts come from a simulated 60 Hz clock with real time budgets for Lua work. In a separate three-run test, saving the original database took a median of 693 ms before and 465 ms after. Every round trip preserved all values and shared table references.

## Changes

- Full scans copy each native item key before the client can reuse it. Summary scans skip the second catalogue and per-variant lookup map. Detailed scans reuse the captured catalogue during classification.
- Shared archive lookups reuse compatible character archives until membership, the scan list, the client build, or its revision changes. Exact variant keys no longer need a temporary table on each lookup.
- Quantity checks for bag events and crafting skip item descriptions. The native exact item key takes priority, with link resolution as a fallback. Workbench and disenchant learning still request the metadata they display or record.
- Price and volume charts read an archived observation once for both series. Short unit-price charts skip older indexed observations. A chart with an explicit price basis can load its chosen series directly.
- Account reports and the market history overview share an incremental sort. Accounting publishes the finished lists together. The crafting details panel skips overwritten item comparisons, and ordinary status text changes leave progress bar repainting to its animation timer.
- Scan verification compares decoded fields directly, including nested values. Sequential reads of an already active compressed block skip cache bookkeeping. The save writer appends tokens that already fit its current chunk directly.

## Verification and remaining costs

The same 5,000 price lookups produced the same price sum in both builds. Twenty cached Home and Crafting round trips caused zero archive decompressions. Each of the 16,000 repacked rows matched the original field for field. The Lua suite passed 1,649 checks, including coverage for reordered market pages, bag counts, chart reads, and account reports that change during sorting. All 11 packaging checks passed.

Older-history indexing remains the largest measured background job. Current prices and recipes were usable while it ran. Full-market browse capture still has a synchronous step to copy the results owned by the client. The two places to measure next in-game are the frame that receives the final browse page and frame time during cold archive indexing.
