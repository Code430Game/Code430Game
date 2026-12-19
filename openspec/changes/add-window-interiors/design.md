# Design: window interiors

## Context
adopt-art-kit 4.3 gives every kit window one opaque shader with per-window custom data (building
seed, floor, bay, and a shop flag) and procedural lit looks. This change puts a picture of a room
behind that glass. The far extrusion (`facade.gdshader`) has no picture, but it already shares the
lit-look choice with the kit shader through a `.gdshaderinc`.

## Goals / Non-Goals
- **Goals:** shop windows that show the kind of shop; upper windows that show homes or offices;
  variety from a small library reused city-wide; no new draw calls; matching near and far colours.
- **Non-goals:** posters or text on windows; animated people; real interior geometry; signs (the
  shop-sign system already draws names and awnings).

## Decisions

### The card library
About 48 cards, square, generated at 1024 px and reduced to 256 px (the `deck` preset can load the
128 px mips only). Nearest-neighbour downscaling to 64 or 96 px and then back up to 256 px gives
the deliberately chunky look; the exact factor is chosen on the contact sheet with the human.

| Group | Storefront categories | Cards |
|---|---|---|
| Eating | restaurant, fast_food, cafe, bakery | 6 (tables with diners, a counter with a cook, a café bar, a bakery case) |
| Drinking | bar, liquor | 3 (stools and a back bar, a pub booth, shelves of bottles) |
| Grooming | hair_beauty | 2 (salon chairs and mirrors, a nail bar) |
| Wearing | clothes, sports_bikes | 3 (clothes racks, a shoe wall, bikes on hooks) |
| Daily | convenience, grocery, pharmacy, health | 4 (aisles, a fruit stand, a pharmacy counter, a waiting room) |
| Things | shop, books_gifts, home, electronics, entertainment | 4 (bookshelves, gift tables, furniture, screens) |
| Service | services, bank, auto | 3 (a teller line, desks with a client, a parts counter) |
| Vacant | For Lease storefronts | 2 (an empty room, papered-over glass without text) |
| Home | upper floors of house-like styles | 12 (sofa and TV with a figure, a kitchen, a dining table, a bedroom behind curtains, a bare room, plants, a home office, a stairwell…) |
| Office | upper floors of office and institutional styles | 6 (cubicles, a meeting table, a corner office, a corridor, filing, a server room) |
| Industrial | industrial style | 2 (a dim workshop, shelving) |

Category to group and style to room mix live in data (`window_cards.json`). A missing group falls
back to `Things` for shops and `Home` for upper floors.

### Generation (see `brief.md`, `prompts.json`)
FLUX.1 [schnell] through mflux on this Mac (already installed; the 31 GB model is in the
Hugging Face cache), 4 steps, 8-bit, `--low-ram`, 1024 × 1024, 4 seeds per card, more seeds for
cards with no keeper. The review rules are those of the ad runs, with these additions:
- the room is seen straight on through a window, with the floor visible and no window frame or
  glass drawn in the picture (the kit supplies the frame);
- reject any lettering, including menus, price boards, screens with text and shop signage. This is
  the most likely failure, given the v1 and v2 runs;
- people are optional, adult, small in frame and seated or standing still.

Outputs and receipts go to the NAS beside the earlier runs, for the human to review before
anything enters the repo.

### Packing (`tools/window_kit`)
A Python tool reads the kept images and the receipts. It downscales to the chosen look, packs a
`Texture2DArray`-ready strip of PNGs (KTX2 if the repo's texture pipeline supports it), writes
`window_cards.json` (layer index, group, average colour per card, receipt id) and fails without a
receipt. Its output is deterministic.

### In the shader
The custom data carries a card index: shop windows by their bay's category group, upper windows by
the facade style's room mix, picked with the building seed, floor and bay. The card is sampled at
UV + view-direction × depth (one sample, `high` only), tinted by the 4.3 day glass and lit by the
4.3 night look. The far shader uses the card's average colour in its lit windows, chosen by the
same `.gdshaderinc` function, so no window changes colour at the switch.

### Tone modes
`window_cards.json` may list per-mode replacement layers for a group. Cards whose content is rated
carry descriptors. The choice function skips a card whose descriptors the active mode disallows,
and falls back to the group's base cards.

## Risks / Trade-offs
- **Lettering:** schnell adds lettering often. Many seeds will be rejected, and some groups may
  need simpler prompts (no menus, nothing on the walls).
- **Faces:** the chunky downscale also keeps any face from reading as a real person.
- **Repetition:** with 48 cards, the same room repeats on a long street. Horizontal mirroring per
  window and a tint variation hide some of it.

## Open Questions
- How chunky should the downscale be? Decided on the contact sheet with the human.
- Do the cards go into the repo (`game/assets`, as the kit pieces did) or into a first-party pack?
  Proposed: the repo, since every map uses them.
