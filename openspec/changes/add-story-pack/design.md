# Design: declarative missions

## Why typed steps and not a script
Story packs are data-only by the constitution. A closed set of step types keeps the author's
power inside what the validator can check and the host can replicate. Seven steps cover a
courier loop and a grab-and-run; later changes add types rather than a scripting language.

## Step semantics
- `go_to {x, z, radius_m}`: done when any peer's controlled body is within the radius.
- `enter_vehicle {}`: done when the peer who holds the item is driving (`Player.is_driving()`).
- `follow {target: "nearest_traffic" | "bus", keep_within_m, for_s}`: the runner picks the
  nearest matching traffic agent when the step starts and succeeds after `for_s` seconds within
  range; leaving the range resets the clock, not the mission.
- `deliver {x, z, radius_m}`: `go_to` that also clears the carried item and ends the mission.
- `survive_until {s}`: a timer; failing conditions can still end it early.
- `grab {x, z, radius_m, guarded_by}`: the item lies at the place (a prop, the bone); done when a
  player reaches it and presses interact. `guarded_by` names a faction whose turf covers the place;
  its members react as on any turf (warn, then fight; in clean, tag or trip), using that faction's
  variant for the style.
- `escape {}`: done when the holder has no wanted level, no gang heat and is outside every turf.
- The item is a flag on the mission state, not an inventory: "who carries it" is a peer id. It
  starts with the peer that accepted the mission (or nobody, until a `grab`). If the holder is
  busted or downed, the item drops as a prop where they fell, and any player can pick it up.
  The mission fails when every player is busted or downed at once, on the deadline, or on
  abandonment (`abandon_radius_m` from the current objective for 30 s).

## Positions
- Local metres, as the HUD prints them, so the human can author a mission from a Deck drive.
  The validator checks each position lies inside the dependency map pack's bbox projected to
  local coordinates (it reads that pack's manifest from the same root). Y comes from a terrain
  raycast at placement.
- The Bone: the owner and the dog in a Centretown park; the thieves' turf a few blocks away
  (where the Ottawa pack's faction turf is placed); the drop-off is the dog. No deadline: the
  chase is the pressure. The implementing agent takes exact x,z from the HUD on a Deck drive.

## The Bone, per style
It is a bone in every style; that's the joke. Only the thieves and their reactions change, and
those come from the faction's variant, not the mission:
| | Gritty (fallback) | Dystopia | Clean |
|---|---|---|---|
| Thieves | the Alley Cats, a street gang | Alley Cat Recovery, a clinic's repo-men | alley cats |
| Owner's line (draft) | "They took his bone. Nobody takes his bone." | "Repossessed. His bone. On a payment plan." | "The cats took Biscuit's bone again!" |
| Busted | officers knock you down | drones and officers | tagged out (by officers, or tripped once too often) |

## The cats (clean)
The clean Alley Cats are a faction variant with cat bodies; they use the faction system (turf,
patrol, warn, heat), and only their attacks and reactions differ:
- **They trip you.** A cat darts between the player's legs or pounces: a slapstick tumble, up
  again in about a second, no damage. Whatever the player carries (the bone) flies a couple of
  metres and lands; a cat may grab it and run, which makes the clean chase keep-away. A tumble
  counts as a tag, so enough tumbles tag the player out, as the paint crews do.
- **They're never painted.** The player's paint and water hit nothing on a cat: the cat flinches
  and dodges sideways and pauses for a moment, which buys the player time. After a few dodges it
  runs to the turf's edge and sits there.
- **Paint balloons** (once there are thrown weapons): cats near the landing spot leap away to a
  clean spot, pause, and come back.
- The human clean crews (the Double Cross's paint crew) stay as they are; clean needs both.

## Animal sources
- **The dog (Biscuit) is a pug:** Quaternius, *Farm Animals Animated* (itch.io, "Farm Animals
  Animated by Quaternius.zip", 6.6 MB; Cow, Horse, Llama, Pig, Pug, Sheep, Zebra). The zip holds
  no licence file; the itch.io page says "6 Animated Animals with Death, Idle, Jump, Run and Walk
  animations in FBX, OBJ and Blend format. CC0 License https://creativecommons.org/publicdomain/zero/1.0/"
  (checked by the human, 2026-12-12). Keep a saved copy of that page as the receipt.
- **The cats: J-Toastie's "Cat"** (Poly Pizza, https://poly.pizza/m/DJ9rpAhrh3, CC-BY: credit
  "Cat by J-Toastie" in `LICENSE-ASSETS`). Faceted low-poly, about 1,900 triangles, a 22-bone rig,
  only an idle animation: we animate walk, run, pounce, flinch, leap and sit in Blender. The inner
  ears are recoloured (no purple); the nose is reshaped in a later pass. Looked at
  and passed over: Kenney's Cube Pets and Quaternius's boxy cat (CC0, too stylised for this; the
  human liked the boxy one, just not here), drummyfish's OpenGameArt cat (CC0, too basic).

## Stories, gates and completion
- `stories.v1.json` in a story pack: `[{id, title, kind: "main" | "side", missions: [ids],
  gates: {requires: [story or mission ids]}, variants}]`. A mission belongs to one story.
- **Gates:** a story's first mission is offered (its giver placed) only when every id in
  `requires` is complete. Gates name only things in the same pack or in packs it depends on; the
  validator checks they exist and that there are no cycles. Later missions in a story are
  offered in order, each after the previous one succeeds.
- **Story complete:** when a story's last mission succeeds, `StoryProgress` marks it complete,
  shows a full-width card ("Story complete: The Bone") for a few seconds, writes a
  `story_complete` play-log event, and emits `story_completed(id)`, which unlocks gates and which
  scenarios can wait for (`until story_complete`).
- **Main and side:** both work the same way; `kind` is for menus and the map (main stories are
  marked differently; a later in-game list sorts by it). A pack has at most one main story.
- **Saved progress:** completed missions and stories go in `user://progress.json`, keyed by pack
  id. In co-op the host's progress decides what's offered; guests' own saves are not changed.

## Giver
- For The Bone: the dog's owner, with the dog sitting beside them (the dog model is part of the
  pack's needs; it idles and wags, nothing more).
- A `PlacedCharacter` scene: `CharacterRig` with the mission's profile, a static idle pose with
  a slow breathing bob, a collision capsule so it can be bumped, and an interact prompt that
  reuses the vehicle-entry prompt label. It does not walk and is not a pedestrian agent;
  pedestrians treat it as an obstacle via `PedestrianManager.obstacles`.

## Dialogue box
- Bottom panel: speaker name, one line at a time, accept advances, cancel declines. Lines come
  from the picked variant. Text only; a future change can add portraits or voice. Works with the
  Deck's controller and pauses nothing (traffic keeps moving behind it).

## Replication
- `mission_state` reliable RPC from the host on change: `{mission_id, phase, step, deadline_at,
  holder_peer}`. Clients render markers and HUD from it and send `mission_interact(mission_id)`
  and nothing else; the host evaluates every step using the positions it already has for every
  peer. If the holder leaves the session, the item drops where they were, as when busted.

## Markers
- `MapRenderer` gets `set_overlay(points)`; the minimap draws the current objective as a ring
  clamped to its edge when out of view, the overview map as a ring at its position. The world
  beam is a `MeshInstance3D` cylinder with an unshaded additive material, 40 m tall, visible to
  600 m on both presets.
