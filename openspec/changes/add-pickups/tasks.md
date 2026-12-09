## 0. Stage 1: health and armour (one PR)
- [x] 0.1 `game/world/pickups/pickup_kinds.v0.json`: health and armour kinds with tone variants (gritty first aid kit and vest, dystopia ration pack and shield cell, none in clean), amounts and respawn defaults; `Pickup` node (float, turn, glint) built in code per variant; tests
- [x] 0.2 Player armour: `armour` and `max_armour` on the player, damage taken from armour first in `_receive_player_hit`, cleared when caught; HUD shows armour beside health; tests
- [x] 0.3 `PickupManager`: walk over to take; health and armour applied up to their max, a pickup that would give nothing stays; respawn after its time; the tone switch rebuilds or hides them; no pickups while driving; tests
- [x] 0.4 `pickups.v0.json` schema (`docs/pack-format/pickups.schema.v0.json`) and `validate.py`; the proving ground's (`tools/proving_ground`, turf block and alleys) regenerated; the loader reads it; tests
- [x] 0.5 Drops: a downed officer or gang member drops health at a configured chance; drops despawn after a time and are capped; tests
- [x] 0.5a Minimap markers for close pickups (within `minimap_m`): a pulsing diamond in the tone's accent, a cross for health, a bar for armour; tests
  - 2026-12-08 human: "We should put a mini map marker for close items, thats very cyberpunk."
- [ ] 0.6 Play-log event `pickup_taken`; `--pickups-near` testbed flag that places one of each beside the spawn for screenshots; `scripts/ci-local.sh --quiet`; Mac screenshots in gritty and dystopia; Deck benchmark on the proving ground against main
  - 2026-12-08: `scripts/ci-local.sh --quiet` passes on the Mac (all seven steps; it also needed main's openspec fixes: the factions Purpose and the add-underpass-interiors delta). Mac screenshots `screenshots/pickups-gritty.png` and `screenshots/pickups-dystopia.png` (`--pickups-near`). Deck benchmark still to run.
- [x] 0.7 **Stop: the human takes health and armour on the proving ground and a dropped health pack on Ottawa on the Deck** (2026-12-08, accepted on trust: "I will trust you"; the Deck play that followed raised #289, taken up by update-player-hud)

## 1. Weapons and ammo
- [ ] 1.1 `WeaponSet`: owned weapons from a configured starting loadout; a magazine per gun and a reserve per ammo type (each gun names its `ammo`; guns using the same rounds share one reserve); reload from the reserve; the HUD shows the rounds in the gun and that ammo type's reserve under the weapon tile (`9 / 120`, reserve capped at `999+`, via `WeaponTile.rounds_text`); dry at zero; tester "full loadout"; tests
- [ ] 1.2 Body armour as a second bar taking damage first; HUD; tests

## 2. Pickups
- [ ] 2.1 `Pickup` (float, turn, glint, outline near) and `PickupManager`: walk over to take weapons and ammo, interact when holding a better one; a weapon already owned adds ammo up to a cap; health and armour; tests
- [ ] 2.2 `pickups.v0.json` schema and validator; placed pickups with respawn; the proving ground's (turf block and alleys) and a handful per Ottawa pack; tests
- [ ] 2.3 Drops from downed officers and gang members (weapon, some ammo, sometimes health, gang cash); despawn and per-area cap; tests
- [ ] 2.4 Tone variants: what each pickup is per tone; no lethal item when `lethal_weapons` is off; tests
- [ ] 2.5 Co-op: host-owned pickups (placed and dropped, so a guest sees the drops of downs the host adjudicates), first taker gets it; tests

## 3. Covert gun shops
- [ ] 3.1 A few vacant storefront bays per district chosen by seed (plus overrides) as covert shops: For Lease front, papered windows, a side or back door; importer and pack data; tests
- [ ] 3.2 Knock prompt; refused while wanted or seen by an officer; the back room interior (add-building-interiors); tests
- [ ] 3.3 Cash wallet (HUD, pause menu); the dealer sells weapons, ammo and armour; clean tone sells paintball and foam gear; tests

## 4. Verification
- [ ] 4.1 Play-log events: pickup taken, item bought; Deck evidence of both
- [ ] 4.2 Deck benchmark with the pickups in view against main
- [ ] 4.3 **Stop: the human finds a weapon, runs low, takes a dropped gun and buys ammo at a covert shop on the Deck**
