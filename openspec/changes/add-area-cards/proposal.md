# Change: Area cards: neighbourhood names and gang turf flashes when you enter

**Status: proposed 2026-12-10 (human, after the gang's HUD mark read as a "V": "I think we should do
some graphics when entering certain areas. We could do some turf flash with that logo. I wonder if
that would work for districts, too. Wellington West. Hintonburg. Westboro.")**

## Why
Nothing tells the player where they are as they move about: the HUD has no place names, and a gang's
turf shows only as hatching on the map and a small tag mark beside the wanted stars, which at that
size reads as a "V" (it is two crossed bats over a bar, for the Double Cross). Open-world games put
a short card on screen as you cross into a neighbourhood or a gang's ground; it orients the player
and gives each place character.

## What Changes
- **Neighbourhood cards.** Crossing into a named area puts its name on screen for a few seconds (a
  fade in, a hold, a fade out), lower in the frame, in the tone's HUD style.
  - The areas come from map data: today the district packs (Centretown, the Glebe, Hintonburg);
    the importer adds OpenStreetMap neighbourhood areas (`place=neighbourhood` / `suburb` with a
    boundary), so names like Wellington West and Westboro appear where OSM has them.
  - A card shows once per crossing, not again until the player has been somewhere else for a while
    (so driving along a boundary doesn't flicker), and never while a menu or a bigger card is up.
- **Turf flashes.** Crossing into a gang's turf flashes the gang's logo with its name (from the
  faction data), bolder than a neighbourhood card, in the faction's colour. A crew that has already
  seen the player (heat above zero) skips it.
- **A logo per gang, as art.** Each faction gets a logo image in its data (pack art, CC0 or ours),
  used for the turf flash and for the small HUD heat glyph, so the glyph reads at any size. The
  Double Cross gets one first.
- **Settings:** a toggle for area cards (on by default).

## Not in this change
- Street names on the HUD; a compass.
- Gang members on the minimap (a separate small change).

## Impact
- Affected specs: wayfinding (ADDED Area Cards), factions (ADDED Turf Flash, ADDED Faction Logo).
- Affected code: `tools/osm_import` (neighbourhood areas into the pack), the pack format and its
  schema, a new HUD card in `game/ui/hud/`, `play_testbed.gd` (crossing checks), the faction data
  and schema (logo, colour), `heat_glyph.gd` (draws the logo), settings, art receipts for any logo.
