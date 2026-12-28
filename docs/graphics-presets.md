# Graphics presets

Two presets exist from day one, defined as data in `game/core/settings/presets.json`. Every rendering feature must appear in both, and the test `test_every_feature_declared_in_both_presets` enforces it. The `deck` preset is selected automatically on Steam Deck hardware; the player can override it and the choice persists in `user://settings.cfg`.

| Feature | `deck` | `high` | Where it is applied |
|---|---|---|---|
| 3D scaling | FSR 2 at 0.77 (about 986×616 internal) | bilinear at 1.0 | viewport |
| MSAA 3D | off | 2x | viewport |
| Screen-space AA | FXAA | off | viewport |
| SDFGI | off (required by AGENTS.md) | on | Environment via `PresetEnvironment` |
| Screen-space reflections | off | on | Environment |
| SSAO | off | on | Environment |
| SSIL | off | off | Environment |
| Volumetric fog | off | on | Environment |
| Volumetric fog density | 0 (unused) | 0.002 per metre, a light haze | Environment |
| Glow | on | on | Environment |
| Directional shadow atlas | 2048 | 4096 | RenderingServer |
| Positional shadow atlas | 2048 | 4096 | viewport |
| Soft shadow quality | low | high | RenderingServer |
| FPS cap | none | none | Engine |
| Vehicle detail distance (`vehicle_lod0_m`) | 60 m | 110 m | traffic: LOD0 bodies within this distance of a player, LOD1 beyond |
| Traffic cars with a real headlight at night (`traffic_headlights`) | 6 | 16 | traffic: the nearest cars; every car near a player also lights a soft patch of road (one MultiMesh) |
| Street lights with a real light at night (`street_light_real`) | 0 | 8 | street lights: the nearest lit lamps get an omni light without shadows; every lamp glows and lights a soft pool on the ground in both presets (per-chunk MultiMeshes) |
| Street lamp glow and ground pool brightness (`street_light_glow`, `street_light_pool`) | 0.5, 0.6 | 1, 1 | multipliers on the lamps' glow and their pools' strength; softer on the deck, where the upscaled glow pass blooms bright lamps into harsh blobs |
| Parked cars per chunk (`parked_cars_per_chunk`) | 120 | 300 | parked cars: the stalls farthest from any player stay empty above this |
| Parked car bodies (`parked_car_bodies`) | 8 | 16 | parked cars: how many of the nearest get physics bodies |
| Surface detail (`surface_detail_px`, `surface_detail_macro`) | 512 px, one sample | 1024 px, plus a large-scale sample against tiling | ground materials (asphalt, concrete, paint) via `SurfaceDetail` |
| Building facade kit distance and fade margin (`facade_lod0_m`, `facade_fade_m`) | 112 m / 12 m | 224 m / 20 m | `FacadeTiler` and the generated wall LOD use the same 64 m cell bounds |
| Aircraft look-ahead (`aircraft_lookahead_m`) | 300 m | 600 m | streaming: a second anchor this far at most ahead of a flying helicopter, so the city ahead is built in time (add-flyable-helicopter) |
| Cloud layers (`cloud_layers`) | 1 | 2 (a second, slower high layer) | sky shader via `DayNight` (add-weather) |
| Cloud shadows (`cloud_shadows`) | off | on: a noise projector on the sun once the sky is mostly cloud | `DayNight` |
| Rain / snow particles (`rain_particles`, `snow_particles`) | 1500 / 600 | 6000 / 2500 | `Precipitation`, the particle box around the camera |
| Horizon past the map (`horizon_far_m`, `horizon_ease_m`, `horizon_fade_start_m`, `horizon_fade_end_m`) | 9 km out, eased over 2 km, fading into the sky from 2.5 to 7.6 km | the same, fading from 3.5 km | `Horizon`: one static mesh (a few thousand triangles, one draw, no collision) around the map's extent (add-map-horizon) |
| Police helicopter searchlight shadows (`searchlight_shadows`) | off: when the beam meets a roof or deck short of its aim, the spotlight goes out and only the beam shows, ending there | on: the spotlight casts shadows, so a roof keeps its light off what lies under it | `PoliceHelicopter` (#387); one narrow spotlight, only at night while it chases or searches |

## Adding a feature
1. Add the key to both presets in `presets.json`.
2. Apply it in `Settings.apply_preset` (viewport or server level) or `Settings.apply_to_environment` (Environment level).
3. Say in the OpenSpec proposal how it behaves in each preset and whether it changes Deck frame time.

## Deck detection
`DeckDetector.is_steam_deck` returns true on Linux when any of these holds: the `SteamDeck` environment variable is set, the DMI product name starts with `Jupiter` or `Galileo`, or the screen is exactly 1280×800. A false positive only costs a lower preset, and the override fixes it.
