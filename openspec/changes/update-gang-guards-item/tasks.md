## 1. Guarding
- [ ] 1.1 `FactionManager.guard_at: Callable` (returns the item's position, or `Vector3.INF`) wired from the mission runner in the testbed; host only, guests mirror as now
- [ ] 1.2 While the guarded point lies in a turf: `home()` is the walk point nearest it, `_waypoint()` picks points within `guard_radius_m` of it (falling back to the point itself)
- [ ] 1.3 `guard_radius_m` (12) in `faction_config.json`, overridable per faction
- [ ] 1.4 Tests: members stay within the radius of a guarded item; patrol widens to the whole turf once the item is carried; the leader spawns by an item already in the turf

## 2. Trailer
- [ ] 2.1 Re-render the grab in gritty, dystopia and clean; check frames show the crew (gang, repo-men, cats) at the bone
- [ ] 2.2 `scripts/ci-local.sh` passes
