# Change: Pickups, ammo and covert gun shops

**Status: proposed 2026-12-07 (human: "We should also add picking up items too, guns that are placed and items that are dropped including adding ammo to existing weapons. We could add a couple for lease stores as gun shops with interiors — its canada so they would need to be covert somehow").**

**Stage 1 (tasks 0.1 to 0.7) started 2026-12-08 (human: "We should do a health pack / rations, body armour (shield on dystopian? Idk), and weapons with ammo. The weapons and ammo are stretch, but health would be good").** Health and armour come first; owned weapons, reserve ammo, cash and the covert shops follow.

## Why
The player always has every weapon (the melee weapon and a 12-round gun) and reloads never
run out, so weapons are never something to find, earn or lose. Downed officers and gang
members leave nothing behind. Picking things up, and running low, gives fights a before and
an after and gives the city places worth knowing.

## What Changes
- **Stage 1, health and armour first:** the pickup itself (a small floating, turning item
  with a glint, taken by walking over it) and the two kinds that matter before any weapon
  change: health and armour. Health is a first aid kit in gritty and a ration pack in
  dystopia, and gives back part of the player's health. Armour is a body armour vest in gritty
  and a shield cell in dystopia; it fills a second bar that takes damage before health, shown on
  the HUD beside health (a shield mark for the vest, a diamond for the shield cell).
  Clean has no damage, so it places none of either. A pickup the player cannot use (full
  health, full armour) stays where it is. They come from pack data (`pickups.v0.json`) on the
  proving ground, around the turf block and the alleys, and respawn; a downed officer or gang
  member sometimes drops health. The Ottawa packs get theirs with the weapons stage (an
  importer change and re-export), so on Ottawa stage 1 shows only drops.
- **Owned weapons and reserve ammo:** the player starts with empty hands and the melee weapon
  (a configured loadout); other weapons are owned once picked up. Each owned weapon keeps a
  magazine and a reserve; reloading draws from the reserve, and at zero it is dry. Tester
  options keep a "full loadout" switch.
- **Pickups:** a pickup is a small floating, slowly turning item with a glint and an outline
  close up, picked up by walking over it (weapons and ammo) or with the interact button
  (when the player already holds a better one). Kinds: a weapon (with a magazine), ammo for a
  weapon, health, body armour (a second bar that takes damage first). Picking up a weapon the
  player owns adds its ammo to that weapon's reserve, up to a cap.
- **Placed pickups:** pack data (`pickups.v0.json`: position, kind, item, respawn seconds),
  validated; the proving ground gets a few around the turf block and the alleys; the Ottawa
  packs a handful in alleys and parks. A taken pickup respawns after its time.
- **Dropped pickups:** a downed officer or gang member drops their weapon (with some ammo),
  sometimes health; drops despawn after a time and are capped per area.
- **Covert gun shops:** a few "For Lease" storefronts per district (chosen by seed from the
  vacant bays, plus overrides) hide a gun shop: the front stays papered over with the For Lease
  sign; the way in is a side or back door with a knock prompt. It will not open while the
  player is wanted or an officer can see them. Inside (an add-building-interiors "back room"
  kit) a dealer sells weapons, ammo and armour.
- **Cash:** a small wallet to buy with: dropped by downed gang members, found as a pickup,
  later paid by missions. Shown on the HUD and the pause menu.
- **Tones:** what a pickup is follows the tone (a gun in gritty is a paint marker in clean;
  `lethal_weapons` off never shows a lethal item); in clean the back room is a paintball and
  foam supply run out of the same empty shop.
- **Co-op:** pickups are host-owned; the first peer to take one gets it.
- **Not in this change:** throwing weapons, selling to the dealer, vehicle weapons, a pickup
  editor.

## Impact
- Affected specs: `pickups` (new); `combat` (owned weapons, reserve ammo, armour).
- Affected code: `game/actors/combat/weapon_set.gd` (ownership, reserve), `shooter.gd`,
  `game/world/pickups/` (new), the police and faction managers (drops), the storefront data
  (covert shops), `docs/pack-format/pickups.schema.v0.json`, the HUD, co-op sync.
- Depends on add-building-interiors for the back room; cash is shared with
  add-player-skills and add-story-pack.
