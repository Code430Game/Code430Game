## 1. Sentry and patrol
- [x] 1.1 `FactionManager.guard_at: Callable` (the uncarried item's position, or `Vector3.INF`) wired from the mission runner in the testbed; host only, guests mirror as now
- [x] 1.2 While the guarded point lies in a turf: the leader holds within `sentry_m` of it, looking around; `home()` is the item; the others take turf waypoints within `alert_call_m` of it
- [x] 1.3 `sentry_m` (2) in `faction_config.json`, overridable per faction
- [x] 1.4 Tests: the sentry stays by a guarded item; the patrol stays within `alert_call_m`; the sentry seeing the player alerts the whole crew; everyone patrols the whole turf once the item is carried; the sentry spawns by an item already in the turf

## 2. Trailer
- [ ] 2.1 Re-render the grab in gritty, dystopia and clean; check frames show the sentry (gang, repo-man, cat) by the bone and the patrol nearby (after the Deck playtest, with the trailer work in #397)
- [x] 2.2 `scripts/ci-local.sh` passes
