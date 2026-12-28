# Design: Street lights and real traffic signals

## Placement of signal heads
For each signalised node (`SignalController.is_signalised`) and each edge that carries traffic
into it (the approach):

1. The approach's travel direction `t` and its incoming lane count `n` (`lanes_forward` when the
   edge ends at the node, else `lanes_backward`), lane width `w = lane width / lane count`, and
   the lanes' centre offset (`RoadEdge` already has it).
2. The **far side** is the opposite edge of the junction: the arm whose direction from the node is
   closest to `t` (straight on). Its corner on the right of `t` is the pole's base: the far edge's
   trim point plus half its width plus `CORNER_OUT_M`. A T-junction with no arm straight on uses the
   far curb of the junction polygon along `t`.
3. **Mast arm** when `n >= 2` or the road class is `secondary` or larger: the arm runs from the
   pole across `t` (to the left) at `signal_arm_height_m` (5.6 m), to the centre of the leftmost
   incoming lane plus half a head. One head hangs over each lane centre. Arm longer than
   `signal_arm_max_m` (12 m): it stops there and the remaining lanes' heads go on a post on the
   median or far left corner.
4. **Post** otherwise: a head at `HEAD_HEIGHT_M` on the pole; a second post on the far left
   when the far road is wider than `signal_far_left_min_m`.

Heads face `-t` (toward drivers coming in). The positions are computed once per graph, then
grouped by the chunk the pole stands in.

## Lenses in one draw
The head mesh carries a lens index in its vertex colour's red channel (0 housing, 1 red,
2 amber, 3 green, 4 walk figure, 5 hand). The MultiMesh's instance custom data `x` holds the
lit lens (1-5) and `y` a flash flag. `signal_head.gdshader` lights the vertices whose lens
matches, in that lens's colour, with the existing `day_energy`/`night_energy`/`night`; other
lenses draw as dark tinted glass. So one MultiMesh per chunk draws every head whatever its
state, and a state change is a custom data write.

The walk signal is a box with two lit panels, the hand above the walking figure (Ontario's
stacked layout): white for walk, orange for the hand, each drawn as its symbol from distance
functions over the lens UVs (no texture).

Head style (second pass, after the Deck drive): the tone's `world.signal_style` picks round
(the default: round lenses under cutaway visors on a one-piece
school-bus yellow body) or square (dystopia: slim light housings with square LED lenses, drawn as a dot
grid, the green an arrow, under flat shades with rounded side wings). The vertex colour's green channel marks the square style; each style
has its own cached meshes, and `SignalHeads.set_style` swaps the meshes of every chunk's
MultiMeshes on a tone change, so the instance data (what each head shows) stays.

## Street light placement
Per edge of class `residential` or larger (from the road classes already in the graph):
- Walk the right-hand curb line (the ribbon edge offset by `lamp_curb_back_m`) from `start =
  junction trim + lamp_clear_junction_m` to `end - lamp_clear_junction_m`, every
  `lamp_spacing_m`, with the first offset seeded by the edge id (deterministic).
- Skip a spot within `lamp_clear_m` of a crossing, a driveway or garage entrance, a building
  footprint, a tree, a bus stop or a tunnel span; on a bridge only at the bridge's piers spacing.
- Four or more lanes: also the left curb, offset by half a spacing (staggered).
- The arm points over the road; the luminaire sits at `lamp_height_m` (8 m).

Lamps are grouped by chunk, like the signals.

## Night look and cost
- Luminaire: an emissive face in a shader registered with DayNight (like the signal heads).
- Light pool: one multiplying box per lamp around the ground under it, in the lamp chunk's
  MultiMesh, faded by `night`. Its shader reads the depth buffer and lights whatever surface is
  seen inside the box with a soft round falloff (a projected decal), so the pool lies on the
  raised sidewalk and slopes, not only at road height (a flat quad sank under the sidewalk).
  Cheap on the Deck (one box's back faces per lamp; capped by `lamp_pool_range_m`).
- It multiplies the surface by up to `lamp_pool_strength` instead of adding the lamp's colour: added
  light painted dark cars solid beige (human, 2026-12-28). It draws before the headlight beams.
- Brightness per preset: `street_light_glow` and `street_light_pool` scale the glow and the pool
  (deck 0.5 and 0.6, high 1): on the Deck the upscaled glow pass bloomed bright lamps harshly.
- Real lights: a pool of `street_light_real` OmniLight3D (no shadows) moved to the nearest lit
  lamps to the active camera twice a second; a flickering lamp gets none (its steady light would
  not flicker). 0 on the Deck: the traffic headlights already use the Deck's real-light budget.
  A preset change resizes the pool without placing the lamps again.

## Tone
`lamps_out_share` and `lamps_flicker_share` live in each tone's definition. The choice per lamp
is a hash of its position, so it is the same for every peer and every visit. A lamp that is out
has no pool and no glow; a flickering one has a custom data flag the shader uses with a noise
on time.

## Streaming
(Built:) `SignalHeads` and `StreetLights` place everything once at load, from the road graph,
and group it by 256 m chunk into their own MultiMeshInstances, each with a visibility range
(`signal_lod0_m`/`signal_far_m`, `lamp_lod0_m`/`lamp_far_m`/`lamp_pool_range_m`): a near and
a far mesh for heads, walk signals and lamps. Far chunks are culled by their range, so nothing
streams with `map_pack.gd`'s chunk build; the transforms of a whole district are a few hundred
kilobytes. `SignalHeads` refreshes custom data only for chunks within `signal_refresh_m` of a
player. This replaces the single city-wide MultiMesh, which could not use a visibility range
(its range was measured to the middle of the city). The tunables live in
`traffic_config.json` (signals) and `street_lights_config.json` (lamps); the presets key is
`street_light_real`.

## Testing
- Unit: placement on a four-way of two-lane roads (heads over each lane, on the far side, facing
  in), a T-junction, a one-way, an arm cap; lamp spacing, clearances, both sides on wide roads,
  determinism; lens custom data per light state; tone shares.
- Proving ground: counts of heads and lamps in the validation report.
- Screenshots: a downtown junction by day and at 22:00 (deck and high), a residential street at
  night, each tone.
- Deck: benchmark by day and at night against main.
