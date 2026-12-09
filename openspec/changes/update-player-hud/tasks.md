## 1. Weapon tile
- [x] 1.1 Remove the weapon text line (`Weapon` label); `Shooter._update_hud` drives the tile
- [x] 1.2 Ammo ring on the tile: magazine fraction, drains and refills over the reload; none
      for weapons without a magazine; tunables in `hud_config.json`
- [x] 1.2a Rounds under the tile: "9" now, "9 / 999+" once add-pickups stage 2 gives a reserve
      per ammo type (`WeaponTile.rounds_text`)
- [x] 1.3 Tests: ring fraction after shots, during and after a reload, no ring on melee

## 2. Vitals badge
- [x] 2.1 `VitalsBadge`: tone health glyph, inner health ring (white to red), outer armour
      ring in the accent, hidden in clean; placed beside the weapon tile
- [x] 2.2 The stars line shows only stars
- [x] 2.3 Tests: rings follow health and armour, hidden in clean, follows a tone change

- [x] 2.4 One badge size and ring width (44 px, 3 px); the stars at a standard padding from
      the top and right, the badge row under them on one centre line with an even gap

## 3. Pickups you can't use
- [x] 3.1 Standing on a pickup that would give nothing dims it in the world and pulses
      (grows and strobes) its ring on the vitals badge; stepping off ends both
- [x] 3.2 Taking a pickup flashes the ring it filled once
- [x] 3.3 The minimap diamond dims while its kind would give nothing
- [x] 3.4 Tests: full health on a kit dims it and pulses the health ring; stepping off ends it

## 4. Check
- [x] 4.1 Screenshots in gritty and dystopia (loaded, reloading, hurt with armour, full on a
      kit), clean without the badge
      (`screenshots/hud-*.png`; flags `--vitals=H,A` and `--pickups-near=under` added for them)
- [ ] 4.2 `scripts/ci-local.sh`, Deck build
- [ ] 4.3 **Stop: the human reads the HUD on the Deck in a fight and on a kit at full health**
