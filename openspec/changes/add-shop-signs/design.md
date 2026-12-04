# Design: Shop signs with joke brands

## Data from the map
- **Query:** `nwr["shop"]` plus food and service amenities (cafe, restaurant, fast_food, bar,
  pub, pharmacy, bank, ice_cream, cinema, nightclub) in the district bounds, along with the
  `landuse=retail` areas. These are cached like the other Overpass queries.
- **Category:** the `shop` or `amenity` value goes through a table in `storefronts.py`, which
  maps about 60 raw values to about 20 game categories. Any other value becomes `shop`.
- **Chain:** the `brand:wikidata` id, such as `Q175106`. A shop with a `brand` tag but no Wikidata
  id has no chain. We key chains by Wikidata id so that real brand names don't appear in our
  files.
- **The name tag is never read.** A test checks that no `name` value from the source data shows
  up in `storefronts.v0.json`.

## Bays
- A building's street faces are the outline edges that face a road within 25 m, using the
  existing road graph. Each face is split into equal bays as close to 8 m as possible, each
  between 6 and 10 m wide. A face shorter than 6 m is one bay.
- A mapped shop takes the bay closest to it on its building. When two shops land in the same
  bay, the second takes the nearest free bay; if none is free, it is dropped and the drop is
  logged in the validation report.
- **Filler** is decided per bay, by the cluster rule in the proposal. The 60 m gap is measured
  along the same street, on the same side. Filler bays get the category of the nearest mapped
  shop on that block, so a café strip fills with cafés and restaurants and a car-repair strip
  fills with auto trades. Inside `landuse=retail` with no mapped shop nearby, the category
  comes from the seed.
- A bay stores: building id, face index, bay index, category, chain (or none), whether it is
  mapped, filler or vacant, and its seed.

## Seeds
`seed = xxhash32("<location>/<building osm id>/<face>/<bay>")`. `<location>` is the city's repo
name, so neighbouring districts agree along a shared street. The seed depends only on OSM ids
and geometry, so a re-export of the same OSM data gives the same seeds.

## Picking a brand (in the game)
1. A bay with a chain that matches a chain parody shows that parody.
2. Otherwise the seed picks the kind of brand. A starting weighting: 20% a chain parody of the
   category if it has one, 50% a set brand, 30% a mad-lib name. These are tuning values in
   `brands.v0.json`.
3. Within that kind, the seed picks one brand. A mad-lib name takes its place word from the
   street name or the district, its category word from that tone's list, and sometimes a
   suffix ("& Sons", "Express", "Co-op").
4. Variants follow `ContentMode.pick_variant`, so a tone shows its own name, slogan and colours,
   or the fallback.

The importer stores the seed rather than the brand. That way, adding or renaming a brand in
the game doesn't need a re-export. The pattern stays the same until someone edits the brand
list.

## Signs
- **Forms:** fascia band (the default), awning, and projecting blade. The seed picks one, with a
  bias per category, such as awnings for cafés and blades for pubs.
- **Palette:** about 16 schemes in `brands.v0.json`, each a background and text colour. A test
  checks every scheme has at least 4.5:1 contrast. Bays next to each other pick again if they
  land on the same scheme.
- **Brand styles:** chain parodies and set brands carry their own scheme, form and font, and
  always look the same.
- **Drawing:** the panels and icons are one MultiMesh per chunk with a single atlas material.
  Text uses `Label3D` within 60 m, at most 40 at once, nearest first; beyond that, the icon and
  colour carry the sign. Emission is turned on at night, the same way lit windows are.

## Content
- `brands.v0.json` has the same shape as `ads.v0.json`: an id, descriptors, and variants for
  clean, gritty, dystopia and fallback. On top of that it has the icon, the style, the category,
  and the matching chain ids for parodies.
- Tone guide: **clean** is friendly and local; **gritty** is GTA-style puns, with `profanity`, `drugs` and `crime`
  descriptors kept within what the tone allows; **dystopia** is corporate and surveillance satire.
  Every name is original. Parodies poke fun at the chain's theme but never copy its logo shape,
  colour scheme or a sound-alike name.
- **Packs can add or override brands,** the way they override ads. A city pack could add its
  own local chains.

## Size
- **Pack:** about 8 bytes a bay. A district with 20,000 bays comes to roughly 160 KB of JSON
  before compression.
- **Game:** one icon atlas of at most 4 MB, with 128 px cells, BC7 on desktop and ETC2 or ASTC on
  the Deck. A brand with a tone-specific icon uses its own cell. Most brands share one icon
  across tones.
