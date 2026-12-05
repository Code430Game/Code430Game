# Change: Shop signs with joke brands

**Status: proposed 2026-12-04.** The human asked for "realism downtown with store names — but
goofy or fun mocking ones. Like GTA", with "a set of items in categories" or "madlib style
names". They wanted a favourite coffee shop to still be a coffee shop in the game, and the
popular chains to get "some comical connection" ("pucks coffee, canuck coffee"). Signs should
come in a variety of colours, with light text on dark or dark text on light. Brands keep their
own style and alternate "semi-randomly at map creation time", in a pattern that is "repeatable
so not actually random". Each tone gets its own brands: puns in gritty, darker in dystopia,
"less vulgar" in clean. They don't want to force shops everywhere: main streets are shops "for
sure in chunks", with "dead areas between neighbourhoods". The size must not "go crazy".

This takes over the business signs from `update-commercial-buildings` (its task 1.2 and 2.2 and
its Business Signs requirement). That change keeps the office facades and posters.

## Why
Downtown and the main streets (Bank, Elgin, Somerset, Wellington) read as glass ground floors
with nothing behind them. The importer already sees that a building has a shop (`shopfront`)
but throws away what kind. Most shops are mapped as points inside a building, and the importer
doesn't read those at all.

## What Changes
- **Storefronts from the map.** The importer reads shop, food and service points and areas
  (`shop=*`, `disused:shop=*`, and the amenities listed in the design) and places each one in
  a store-width bay (6–10 m) of the building face that looks onto its street. A long block gets
  several stores. Each bay records a category, the chain if the shop has one (from
  `brand:wikidata`), and a seed. Real business names are never written to the pack.
- **Fill only inside clusters.** A bay with no mapped shop gets a filler store only when it is
  between two mapped shops on the same side of the same street that are less than 60 m apart,
  or when it is inside a `landuse=retail` area. Everything else stays as it is, so the quiet
  stretches between neighbourhoods stay quiet. `shop=vacant` and `disused:shop` get a
  "For Lease" sign.
- **Brands, in three kinds,** shipped once in the game's base content (`game/content/base/`)
  and overridable by packs, like the base ads:
  - **chain parodies:** about 10 to start, each matched to a real chain by its Wikidata id. Every
    store of that chain shows the same joke brand with the same sign style (for example a
    hockey-themed coffee chain);
  - **set brands:** 3 or 4 per category for about 12 common categories (café, restaurant, fast
    food, convenience, bar/pub, hair, bank, pharmacy, grocery, bakery, auto repair, clothes),
    each with a name, an icon and its own sign style;
  - **mad-lib names** for everything else: a name built from a place word and a category word
    ("Glebe Bicycle Depot"), drawn with the category's icon in a sign style from the palette.
- **Per tone:** every brand has a clean, gritty and dystopia variant with its own name and
  slogan, and content descriptors like the ads. Chain parodies and set brands can change their
  colours per tone; the icon shape stays the same unless the brand provides a tone icon.
- **Repeatable variety.** The importer gives each bay a seed hashed from its building and bay
  position. The game uses it to pick a brand: a filler store or a store with no chain is
  sometimes a chain parody of its category, sometimes a set brand and sometimes a mad-lib name.
  The same map always gives the same street, and a re-export keeps every store where it was.
  Switching tone changes the names but not which store is which.
- **Sign colours.** Signs that aren't a brand's fixed style come from a palette of about 16
  colour schemes, each a background and text colour with at least 4.5:1 contrast (light on
  dark or dark on light). The game also picks a sign form: a fascia band, an awning, or a
  projecting blade. Neighbouring signs never share a background colour, and brand styles meet the same contrast. Signs are lit at night.
- **Real names stay out:** no real business name reaches the pack or the screen. Parodies use
  their own names and icons and never copy a real logo's shape or colours.
- **Not in this change:** interiors, enterable shops, posters and office facades
  (`update-commercial-buildings`), districts outside Centretown, the Glebe and Hintonburg.

## Impact
- Affected specs: `street-dressing` (ADDED: Storefronts From The Map, Storefront Clusters,
  Shop Signs, Sign Variety), `content-modes` (ADDED: Brands By Tone). `update-commercial-buildings`
  drops its Business Signs requirement and tasks.
- Affected code: a new `tools/osm_import/storefronts.py`, with `storefronts.v0.json` and its
  schema and validator; `game/content/base/brands.v0.json` and an icon atlas; a new
  `game/world/dressing/shop_signs.gd`; the content mode loader (brand variants); tests. Ottawa
  packs re-exported (minor bump).
- Size: about 50 bytes a bay in the pack (about 1 MB for a busy district, about 200 KB zipped); in the game, the brand
  file is a few KB and the icon atlas is at most 4 MB.
- Performance: signs are a MultiMesh per chunk (panels and icons from one atlas). Text is drawn
  only within a short range. Benchmark Bank Street on the Deck against main.
