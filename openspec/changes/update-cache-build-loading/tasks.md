## 1. Parallel cold build
- [x] 1.1 `MapPack.cold_facade_chunks()` + `start_cold_facade_build()` (progress by `cold_build_done()`): list chunks missing from the cache, tile them on `WorkerThreadPool` group tasks (cores − 1 workers), each with its own tiler, outside the play lock; report done / total
- [x] 1.2 `prewarm_facades` uses it; counts unchanged (hits, written, failed)
- [x] 1.3 Tests: a parallel build writes byte-identical cache files to a serial build; hits are skipped; progress reaches total

## 2. Loading screen
- [x] 2.1 On a cache miss, a loading step "Building the city cache (first launch after an update)" with `done / total`, before the spawn ring; the bar moves through it and never goes backwards
- [x] 2.2 The extrusion step names the cache when it builds rather than reads
- [x] 2.3 Test: a cold load shows the cache step; a warm load does not

## 3. Verification
- [x] 3.1 `scripts/ci-local.sh`
- [ ] 3.2 Deck: deploy prewarm time for Centretown before and after; a cold launch with the loading screen
