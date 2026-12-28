# Change: Street lights and real traffic signals

**Status: proposed 2026-12-28 (human: "realistic-looking traffic lights which go over the roadway
and appear in front of the drivers per lane on the larger roads. Maybe even street lights would
help add some 'realism' to our world", then "Lets do lights first"). Covers the "Real traffic
lights" and the street-light part of "Street furniture" in `docs/open-work.md`.**

## Why
- **Traffic signals** are a grey pole and one coloured box per approach, on the near right
  corner (`signal_heads.gd`). Real ones in Ottawa hang over the road: a pole on the corner across
  the junction, an arm reaching over the lanes, and a head with separate red, amber and green
  lenses over each lane on larger roads, plus walk signals at the crossings. Ours don't read as
  traffic lights, and a driver waiting at a red looks at nothing.
- **Street lights** don't exist. At night the streets are lit only by headlights, windows and
  signal heads, so a city street at 22:00 looks like a country road.

No suitable models were found: the kits we use have no lamp posts or signal masts, and the only
traffic light on disk (an old Quaternius pack) is a small post with no arm and no licence file.
Both are simple shapes, so they are built in code like the vehicles and buildings.

## What Changes
- **Signal masts.** Each signalised approach gets its signal on the **far side** of the junction,
  facing the drivers coming in (Ontario practice):
  - on an approach with two or more lanes coming in, or a `secondary` or larger road, a pole on
    the far right corner with a **mast arm** over the lanes and **one head per incoming lane**,
    centred over the lane;
  - on smaller approaches, a head on a post at the far right corner, plus a second head at the
    far left when the road is wide enough to lose it (`signal_far_left_min_m`);
  - each head is a dark housing with a backplate and **three lenses** (red over amber over
    green); only the current light's lens glows, the others are dark glass;
  - the arm's length follows the lanes it spans, capped at `signal_arm_max_m`; past the cap the
    outer lanes get a post-mounted head instead.
- **Pedestrian signals.** A walk head on each corner facing each marked crossing: a white walking
  figure while the parallel traffic phase is green, a flashing orange hand during its amber and
  a steady hand otherwise. Visual only: walkers don't wait for it yet.
- **Street lights.** A pole with an arm and a luminaire every `lamp_spacing_m` (30 m) along
  roads from `residential` up (and `service` roads in parking areas off), placed by a seeded
  rule from the road graph, so no pack change:
  - on the right-hand side of each edge, both sides on roads with four or more lanes (staggered);
  - at the back of the curb, kept clear of junction mouths, crossings, driveways and garage
    entrances, bridges' joints and tunnels (tunnels have their own lights);
  - the luminaire glows after dusk with the day-night `night` value, and an additive light pool
    on the ground below (the traffic headlight pools' shader) lights the road and sidewalk;
  - the nearest `street_light_real` lamps (preset: 0 on the Deck, 8 on high) also carry a real
    omni light without shadows.
- **Tone.** The share of lamps that are out, and of those left that flicker, comes from the
  tone's definition (`lamps_out_share`, `lamps_flicker_share`): none in clean, a few in gritty,
  many in dystopia. No tone `if`s in the builders.
- **Drawing.** Masts, heads, walk heads and lamps are MultiMeshes per 256 m chunk (placed once
  at load, culled by visibility range; see design.md), each with a LOD1 mesh (no lenses or backplate, a box luminaire) and a
  visibility range. Signal state is written to instance custom data, refreshed a few times a
  second for chunks within `signal_refresh_m` of a player only. Stop signs stay as they are.
- **Presets.** Same geometry and ranges in `deck` and `high`; `deck` has no real lamp lights
  (`street_light_real`: 0 on the Deck, 8 on high).
- **Authority (co-op).** Static dressing built from the road graph, the same on every peer.
  The lights show each peer's own `SignalController`, which already runs from the shared clock;
  nothing new is replicated.
- **Not in this change:** walkers obeying walk signals, mapped `highway=street_lamp` nodes
  (few in Ottawa; a later pack field), turn arrows and protected turn phases, other street
  furniture (benches, hydrants, bins, post boxes), highway sign gantries.

## Impact
- Specs: traffic (MODIFIED Signal Heads; ADDED Pedestrian Signals), street-dressing (ADDED
  Street Lights), world-time (MODIFIED Lights After Dusk).
- Code: `game/world/traffic/signal_heads.gd` (rewritten as per-chunk masts),
  `signal_head.gdshader` (lens by custom data), new `game/world/dressing/street_lights.gd`,
  `map_pack.gd` chunk build, `presets.json`, the tone definitions, `traffic_config.json`
  defaults, tests and screenshots.
- No pack format change and no re-export.
- Performance: more instances near the player (an estimated 40-120 lamps and 10-40 heads per
  chunk downtown), drawn in a few MultiMesh calls per chunk; a Deck benchmark by day and at
  night against main is part of the tasks.
