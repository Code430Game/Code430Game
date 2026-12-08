## 1. Doors
- [ ] 1.1 Door positions on storefront faces and apartment main doors (importer, from storefronts and building entrances), plus `overrides.json` doors; schema; tests; packs re-exported
- [ ] 1.2 The prompt and the fade in and out; one entered interior loaded at a time below the map; the exit returns the player outside the door; tests

## 2. Interiors
- [ ] 2.1 Kits by category (convenience, fast food, bar, apartment lobby and unit, office, warehouse) from the art kit; collision; lighting; tests on each kit's bounds and exits
- [ ] 2.2 Walk-in buildings: doorway cut, ground floor, interior walls and dressing in place; chosen by override or story pack; tests
- [ ] 2.3 People inside: a clerk and customers; flee and report; tests

## 3. Play
- [ ] 3.1 Police lose sight of a player who enters unseen; officers who saw them follow; tests
- [ ] 3.2 Interior ids for missions; the mission schema gains interior targets (with add-story-pack); tests
- [ ] 3.3 Locked doors (with add-player-skills); tests
- [ ] 3.4 Co-op: the host's loaded interior is shared; tests
- [ ] 3.5 Play-log event `interior_entered`; Mac screenshots of each kit

## 4. Verification
- [ ] 4.1 Deck benchmark entering and leaving interiors
- [ ] 4.2 **Stop: the human enters a shop, a bar and an apartment on the Deck, and walks into a walk-in building**
