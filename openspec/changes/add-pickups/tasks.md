## 1. Weapons and ammo
- [ ] 1.1 `WeaponSet`: owned weapons from a configured starting loadout; magazine plus reserve per weapon; reload from the reserve; dry at zero; tester "full loadout"; tests
- [ ] 1.2 Body armour as a second bar taking damage first; HUD; tests

## 2. Pickups
- [ ] 2.1 `Pickup` (float, turn, glint, outline near) and `PickupManager`: walk over to take weapons and ammo, interact when holding a better one; a weapon already owned adds ammo up to a cap; health and armour; tests
- [ ] 2.2 `pickups.v0.json` schema and validator; placed pickups with respawn; the proving ground's (turf block and alleys) and a handful per Ottawa pack; tests
- [ ] 2.3 Drops from downed officers and gang members (weapon, some ammo, sometimes health, gang cash); despawn and per-area cap; tests
- [ ] 2.4 Tone variants: what each pickup is per tone; no lethal item when `lethal_weapons` is off; tests
- [ ] 2.5 Co-op: host-owned pickups, first taker gets it; tests

## 3. Covert gun shops
- [ ] 3.1 A few vacant storefront bays per district chosen by seed (plus overrides) as covert shops: For Lease front, papered windows, a side or back door; importer and pack data; tests
- [ ] 3.2 Knock prompt; refused while wanted or seen by an officer; the back room interior (add-building-interiors); tests
- [ ] 3.3 Cash wallet (HUD, pause menu); the dealer sells weapons, ammo and armour; clean tone sells paintball and foam gear; tests

## 4. Verification
- [ ] 4.1 Play-log events: pickup taken, item bought; Deck evidence of both
- [ ] 4.2 Deck benchmark with the pickups in view against main
- [ ] 4.3 **Stop: the human finds a weapon, runs low, takes a dropped gun and buys ammo at a covert shop on the Deck**
