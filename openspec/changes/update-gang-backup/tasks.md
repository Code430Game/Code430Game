## 1. Backup
- [x] 1.1 A reserve per crew (per faction config); a downed member draws one; empty sends nobody;
      refills one per configured time while on patrol with no player in the turf; tests
- [x] 1.2 A shared "can any player see this point" check (`PlayerSight`) (on screen and in line of sight) for the
      gang and, later, the police
- [x] 1.3 Backup on foot from a building entrance in or near the turf, out of sight where one is,
      never within the configured distance of a player; walks to the fight; tests
- [x] 1.4 Backup by car (the usual way: drawn doors are only on about a fifth of vacant Ottawa
      shopfronts, so most turfs have none; walking in from the edge is only for a map without
      roads; a car that has let its riders out parks and frees the crew to send the next): the faction car starts from a road point out of sight and farther away,
      brings riders, lets them out near the fight; the full-heat car uses the same start; tests
- [x] 1.5 The faction car drives by the tone, with the police's rule (one shared check of the
      tone outcomes: `PursuitApproach`, `outcomes.pursuit`): rams a driving player in every tone; stops short beside a player on foot
      in clean and gritty; drives at them in dystopia; tests
- [x] 1.6 Downed bodies cleared only out of sight (or after a long limit); tests

## 2. Cleared turf
- [x] 2.1 All down with an empty reserve clears the turf: heat drains, the glyph empties, the crew
      returns after the configured time by car or door; tests
- [x] 2.2 Play log `gang_backup` and `turf_cleared` in `events.json` and the report schema

## 3. Check
- [ ] 3.1 Screenshots of backup arriving by door and by car; `scripts/ci-local.sh`; Deck build
- [ ] 3.2 **Stop: the human beats a crew on the Deck and sees backup arrive, run out, and the
      turf stay cleared**
