## MODIFIED Requirements
### Requirement: Recognition And Threat
A member who sees the player inside the turf SHALL warn, then attack with the group, using melee and the mode's ranged variant, SHALL flee when outnumbered, hurt or when officers arrive, and SHALL regroup before patrolling again; reactions to the player's hits SHALL come from the mode data, with no knock-downs or blood in clean. A member on foot SHALL NOT go more than the faction's `leash_m` past the turf's edge, and the crew SHALL give up the attack once no member or crew car has seen the player for the faction's `lose_s`.

#### Scenario: Attacked on sight in gritty
- **WHEN** the player walks into the turf in `gritty` and a member sees them for the warning time
- **THEN** the group attacks, the nearest with a knife and others with the pistol at range, and the player's health falls on hits

#### Scenario: Tagged in clean
- **WHEN** the player walks into the turf in `clean`
- **THEN** the crew pelts them with paint and water, nobody is knocked down, and a tagged player is marked, not hurt

#### Scenario: Fighting back
- **WHEN** the player downs more than half of the group
- **THEN** the rest flee to the turf centre, stop chasing, and downed members return after the respawn time

#### Scenario: The leash
- **WHEN** the player runs out of the turf with members chasing
- **THEN** no member goes more than `leash_m` past the turf's edge; each stops there, faces the player and walks back

#### Scenario: Losing them
- **WHEN** no member and no crew car has seen the player for `lose_s`
- **THEN** the crew regroups and patrols, and the HUD shows "You lost them"

### Requirement: Gang Heat
The game SHALL keep a per-player gang heat that rises while members can see the player in turf, shows as a glyph on the HUD, sends the faction car at full, and drains only once the player is out of the turf and no member or crew car sees them, separate from the wanted level. The faction car SHALL return to its turf once it has not seen the player for the faction's `car_lose_s` or the player is more than `car_leash_m` from the turf.

#### Scenario: Leaving cools it
- **WHEN** the player leaves the turf and stays out of every member's and the car's sight for the configured time
- **THEN** the glyph empties and members on the next visit start from patrol

#### Scenario: The car gives up
- **WHEN** the faction car chasing the player loses sight of them for `car_lose_s`, or the player gets more than `car_leash_m` from the turf
- **THEN** the car drives back to the turf instead of chasing on

#### Scenario: A story pack tunes the chase
- **WHEN** a pack's faction sets `leash_m`, `lose_s`, `car_lose_s` or `car_leash_m`
- **THEN** that crew chases by its own values and other crews keep the defaults
