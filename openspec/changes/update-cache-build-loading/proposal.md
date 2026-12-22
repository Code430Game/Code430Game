# Change: Build a cold city cache behind the loading screen, on every core

**Status: proposed 2026-12-22 (human, after a slow first Deck load of the 4.4 houses build: "I would just highlight the pack cache build is happening. Can we do some of that loading on other cores?")**

## Why
After an update that changes buildings, the first launch rebuilds the facade cache (adopt-art-kit
4.3). On the Deck, Centretown's 345 chunks took 81 s on the deploy prewarm, one chunk at a time:
the tiler runs under a single process-wide lock, and in play the streamer keeps one low-priority
tiler on purpose, because cold tiling beside physics raised p99 frame time. Behind the loading
screen nothing else is running, so the same work can use every core, and the player should see
that this is a one-time cache build, not a hung load.

## What Changes
- **The loading screen says when the city cache is being built.** When the cache misses, a step
  reads "Building the city cache (first launch after an update)" with a chunk count
  (`120 / 345`), so a long first load is explained.
- **A cold cache is built behind the loading screen on worker threads.** Before the spawn ring,
  every facade chunk missing from the cache is tiled in parallel on the `WorkerThreadPool`
  (workers = cores − 1, at least 1). Hits are skipped. Each worker owns its own `FacadeTiler`;
  shared state (kit pieces, the memory map, cache writes) is already locked or per chunk.
- **Play keeps the single low-priority tiler.** The process-wide lock stays for streaming during
  play; the parallel build takes the same lock out of the path only while the loading screen is
  up, so p99 in play is unchanged.
- **The headless prewarm uses the same parallel build**, so deploys warm faster.
- The whole-map building extrusion stays as it is (one job, about 3 s on the Mac, read from the
  cache after the first launch); its loading step names the cache too.

## Impact
- Affected specs: world-streaming (ADDED Cold Cache Builds Behind The Loading Screen).
- Affected code: `game/world/packs/map_pack.gd` (`load_facade`, `prewarm_facades`, a parallel
  build with a progress callback), `game/scenes/play_testbed.gd` (the loading step, prewarm),
  `game/ui/splash/loading_screen.gd` (text only), tests.
- Deck: the first launch after a cache-changing update is shorter (expected: 81 s of tiling down
  to roughly a third on 8 threads); warm launches and play are unchanged.
- Co-op: each peer builds its own local cache; no replicated state.
