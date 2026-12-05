# Design: Shop signs with joke brands

## Goals / Non-goals
- **Goals:** stores where the map has shops, signs that read as their category, joke brands by
  tone, the same street on every load, and a small cost in size and frame time.
- **Non-goals:** real business names, interiors, filling streets the map shows as quiet, and
  districts outside the three Ottawa packs.

## Data from the map
- **Query:** `nwr["shop"]`, `nwr["disused:shop"]`, and these amenities in the district bounds,
  along with the `landuse=retail` areas:
  - food and drink: cafe, restaurant, fast_food, bar, pub, ice_cream, nightclub;
  - services: pharmacy, bank, bureau_de_change, cinema, dentist, doctors, veterinary,
    post_office, car_rental.

  This list is the whole scope: the "service businesses" in the spec mean these. Civic
  buildings (police, hospital, library, school) keep their own treatment. These are cached like the other Overpass queries.
- **Category:** the `shop` or `amenity` value goes through a table in `storefronts.py`, which
  maps about 60 raw values to about 20 game categories. Any other value becomes `shop`.
  `shop=vacant` and anything with only `disused:shop` become vacant bays that show "For Lease".
- **Chain:** the `brand:wikidata` id, such as `Q175106`. A shop with a `brand` tag but no Wikidata
  id has no chain. We key chains by Wikidata id so that real brand names don't appear in our
  files.
- **The name tag is never read.** A test checks that no `name` value from the source data shows
  up in `storefronts.v0.json`.

## Bays
- A building's street faces are the outline edges that face a road within 25 m, using the
  existing road graph. A building with no face that close uses its one face nearest a road,
  so a shop set back in a plaza or courtyard still gets a bay. A face shorter than 12 m is one bay. A longer face is
  split into equal bays: of the counts that keep every bay 6-10 m wide, the one whose width
  is closest to 8 m (the fewer on a tie). From 12 m up,
  that width always falls between 6 and 10 m.
- A mapped shop takes the bay closest to it on its building. When two shops land in the same
  bay, the second takes the nearest free bay on that face. When every bay on the face is
  taken, that face is split into one bay per shop, with no minimum width. This applies only to
  shops at the frontage, within 20 m of the face. Shops deeper inside, as in a mall, take only
  free bays, and the rest get no sign; Rideau Centre alone has 173 shops mapped inside it.
  Every shop at a frontage gets a bay, and the validation report lists faces split narrower
  than 6 m and counts the inner shops left without one.
- **Filler** is decided per bay, by the cluster rule in the proposal. Homes never take
  filler: apartments, terraces and other residential kinds, and buildings the house rules took
  for houses. Neither do churches, schools, hospitals, garages and the like. The 60 m gap is measured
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
  checks every palette scheme and every brand style has at least 4.5:1 contrast. A palette
  sign picks again if its background colour matches a neighbouring sign's, whether that sign
  uses the palette or a brand style. Text colours may repeat, since most are white or
  near-black.
- **Brand styles:** chain parodies and set brands carry their own scheme, form and font, and
  always look the same. Two stores of the same chain next to each other share a style;
  that is how real chains look.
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
- **Pack:** about 50 bytes a bay as JSON. A district with 20,000 bays comes to about 1 MB,
  about 200 KB zipped in the release.
- **Game:** one icon atlas of at most 4 MB, with 128 px cells, BC7 on desktop and ETC2 or ASTC on
  the Deck. A brand with a tone-specific icon uses its own cell. Most brands share one icon
  across tones.

## Risks / Trade-offs
- **Map gaps:** where OSM is missing shops, a real strip shows up quiet. That's the accepted cost
  of not forcing shops. Better mapping upstream fixes it on the next export.
- **Brand edits move signs:** changing the brand list changes which brand a seed picks. The
  pattern stays fixed between edits, not forever.
- **Parodies and trademarks:** a joke too close to a real brand is a legal risk. Each brand is
  reviewed before it merges, against the content rules above.
- **Frame time:** downtown has many signs. The MultiMesh and the 40-label limit are the budget;
  the Deck benchmark on Bank Street is the gate.

## Migration Plan
- Packs get a new optional file, `storefronts.v0.json`. A game without this change ignores it, and
  a pack without it shows no shop signs, so old and new packs and builds mix safely.
- The Ottawa packs are re-exported with a minor version bump and locked. Rollback is to point
  `packs.lock.json` back at the previous tags (centretown-v0.8.2, glebe-v0.5.2,
  hintonburg-v0.5.1) and run `scripts/fetch-packs.sh`.

## Open Questions
- Do the starting weights (20% chain parody, 50% set brand, 30% mad-lib) feel right? Tune them on
  the Deck.
- Which roughly 10 chains get parodies first? Count `brand:wikidata` across the three districts and
  take the most common.
