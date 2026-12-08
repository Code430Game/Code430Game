## 1. Skills
- [ ] 1.1 `PlayerSkills`: six skills, levels 0-10 from use, the tunables each level moves (data); saved with the profile; co-op keeps each peer's own; tests on gaining a level and its effect
- [ ] 1.2 Stamina bar: sprint drains, rest refills, size and refill from the stamina skill; HUD; tests
- [ ] 1.3 Shooting skill sizes the player's aim spread and settling; driving skill sizes grip and scrape damage; toughness sizes maximum health; tests

## 2. Locks
- [ ] 2.1 Parked cars locked by default; break in (time, noise, alarm chance, a crime if witnessed) or pick (quiet, slower), each timed by skill; tests
- [ ] 2.2 Locked doors on interiors use the same pick (after add-building-interiors); tests

## 3. Perks
- [ ] 3.1 `perks.v0.json` in the base pack (schema, validator): perks per skill, a point every few levels; effects as tunable changes; tests
- [ ] 3.2 Skills page in the pause menu: levels, progress, perks, assign points with a controller; tests

## 4. Verification
- [ ] 4.1 Play-log events for skill levels and perks chosen; Deck evidence of a level gained
- [ ] 4.2 **Stop: the human plays an hour on the Deck and says whether the skills feel like progress**
