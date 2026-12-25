# Change: Tunnel looks

**Status: proposed 2026-12-25 (human: "I wonder if we do archways or look up actual tunnel architecture to improve the look and feel… I feel gta had lots of bored style tunnels"). Builds on add-road-tunnels.**

## Why
Road tunnels (add-road-tunnels) are boxes: flat walls, a flat ceiling and a plain slab over
each portal. Real road tunnels come in two shapes. A **cut-and-cover** tunnel (dug as a trench
and roofed, close under the surface) is a box. A **bored** or **mined** tunnel (dug through
the ground, deep under a hill) is round or horseshoe-shaped, with an arched ceiling, a
concrete portal facade with wing walls holding back the slope, and a line of lights along the
ceiling. The deep tunnels read as boxes cut into the hill, and they are dark inside.

## What Changes
- **Arched ceiling:** where a tunnel has its full headroom (the cover over both ends of a
  segment is at least the road plus `HEADROOM_M`), its ceiling is a horseshoe arch: the
  walls stand straight to `SPRING_M` and the arch rises to the crown at `HEADROOM_M` over
  the road's centre. The arch stays inside the box the importer already allows for, so no
  pack changes and no new terrain cuts. Shallow stretches keep the flat ceiling (the
  cut-and-cover shape), and a face fills the gap where an arch meets a flat ceiling.
- **Portal facade:** each portal's headwall follows the arch, in a lighter concrete, with a
  trim ring standing proud around the opening, and two wing walls flaring out from the
  portal, stepping down from the cover to a low kerb.
- **Ceiling lights:** a row of small lit panels along the crown every `LIGHT_EVERY_M`, drawn
  with the garage lights' unshaded material (no real lights, so no cost on the Deck).
- **Presets:** the same geometry in `deck` and `high`; the lights are unshaded meshes in both.
- **Authority (co-op):** static world geometry built from the pack, the same for every peer.
- **Not in this change:** pack format changes, retaining walls for open cuttings, tunnel
  sound, real light sources.

## Impact
- Specs: road-network (adds Tunnel Looks).
- Code: `game/world/roads/road_tunnel_builder.gd`, `game/world/packs/map_pack.gd` (tunnel
  light meshes), tests.
