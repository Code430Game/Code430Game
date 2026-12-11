## 1. Areas
- [ ] 1.1 Importer: OSM neighbourhood and suburb areas (name, boundary) into the pack; pack format and
      schema; the district packs' own names as areas; tests on fixtures
- [ ] 1.2 Rebuild the Ottawa packs; check that Hintonburg, Wellington West and Westboro come through
      where OSM has them

## 2. Cards
- [ ] 2.1 The neighbourhood card (fade in, hold, fade out; tone style); shown once per crossing with a
      hold-off; never over a menu or a bigger card; settings toggle; tests
- [ ] 2.2 The turf flash: the gang's logo and name in its colour on crossing into turf, skipped when the
      crew already has heat; tests

## 3. Logo
- [ ] 3.1 A logo image per faction in data (the Double Cross first), with its receipt; the heat glyph
      draws it; tests

## 4. Check
- [ ] 4.1 Screenshots of a neighbourhood card and a turf flash in each tone; `scripts/ci-local.sh`;
      Deck build
- [ ] 4.2 **Stop: the human drives across neighbourhoods and into turf on the Deck**
