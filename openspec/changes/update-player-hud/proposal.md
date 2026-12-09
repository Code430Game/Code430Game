# Change: A cleaner player HUD (vitals and ammo as rings)

**Status: proposed 2026-12-09 (human: "I think this highlights that we need to rethink our HUD for the player. The duplicate text isnt needed (a pistol icon and pistol text) we could do the ammo cleaner -- if we keep the circles like the eye then we can also circle for ammo left. Present health and armour, and then maybe the health could stobe if we're already full - like get slightly larger to highlight it - and the pickup could dim when were standing over it.").**

**Started 2026-12-09 (human: "So i thought i had less than 100 health. That makes sense that i thiught it was an issue. Thats where the strobe could help, it would direct the player to the correct meter.").**

Came out of #289: a first aid kit stayed on the ground because armour had soaked every hit and
health was full, and nothing on screen said so. Health only appeared once hurt, and armour was
a bare "⛨ 77" after the stars.

## Why
The top right says the same thing twice (the weapon tile's pistol icon and the word "Pistol"
above it), the rounds are a text line, and health and armour are numbers tacked onto the
wanted stars that come and go. The round badges (the heat mark, the seen eye, the weapon tile)
already read well at a glance on the Deck; the rest should match them.

## What Changes
- **The weapon text line goes.** The weapon tile is the only weapon readout. Its icon already
  shows what is in hand; the name shows in the wheel.
- **Ammo is a ring round the weapon tile.** The ring is the magazine: full when loaded, drawn
  down a notch per shot, drained to empty and refilled over the reload time while reloading.
  A weapon with no magazine (fists, melee, paint brush) has no ring. Under the tile a small
  number line gives the exact count: the rounds in the gun, then the reserve for its ammo
  type ("9 / 120"), with the reserve capped at "999+". Until add-pickups stage 2 gives ammo a
  reserve it shows only the rounds in the gun ("9").
- **A vitals badge, always shown when the tone has damage.** A round badge the size of the
  others, beside the weapon tile, with the tone's health glyph in the middle (a cross in
  gritty, the ration mark in dystopia), an inner ring for health and an outer ring for armour
  in the tone's accent wrapped tight round it like a nested donut (the armour track shows faintly at zero). Health turns from white to red as it drops.
  Clean has no damage, so it shows no vitals badge. The "♥" and "⛨/◈" numbers leave the stars
  line, which goes back to only stars.
- **Standing on a pickup you can't use says so.** The pickup dims in the world, and the ring
  it would fill (health or armour) on the vitals badge pulses: the badge grows a little and
  the ring strobes while the player stays on it, pointing the player at the meter that is
  full (in #289 the player read the armour number as health). Stepping off ends both. A usable pickup is
  still taken at once, and the ring it filled flashes once.
- **One layout for the top right.** With the text line gone, the stars sit at a standard
  padding from the top and right edges and the round badges (heat, eye, vitals, weapon) form
  one row under them, all the same size and ring width, centred on one line with an even gap.
- **The minimap's pickup diamond dims** while its kind would give the player nothing.

## Impact
- Affected specs: combat (Weapon Wheel: the tile gains the ammo ring and the text line
  goes), player-character (new: Player Vitals).
- Affected code: `game/ui/hud/weapon_tile.gd`, a new `game/ui/hud/vitals_badge.gd`,
  `hud_config.json`, `game/actors/combat/shooter.gd` (`_update_hud`),
  `game/scenes/play_testbed.gd` (`_update_stars`, HUD layout), `game/world/pickups/`
  (dim and "would give nothing" signal), `game/ui/map/minimap.gd` (dim diamond).
- Fixes the confusion in #289. Builds on add-pickups stage 1; stage 2 (reserve ammo) reuses
  the tile's number slot.

## Not in this change
- The wanted stars are still a text label; the font's space above the glyphs makes the top
  padding read larger than 20 px. Drawing the stars (like the badges) so they sit exactly on
  the padding is a follow-up (human, on review: the stars "might be causing the feeling like
  it's far away").
