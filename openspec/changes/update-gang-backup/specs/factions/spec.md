## MODIFIED Requirements
### Requirement: Recognition And Threat
A member who sees the player inside the turf SHALL warn, then attack with the group, using melee and the mode's ranged variant, SHALL flee when outnumbered, hurt or when officers arrive, and SHALL regroup before patrolling again; reactions to the player's hits SHALL come from the mode data, with no knock-downs or blood in clean.

#### Scenario: Attacked on sight in gritty
- **WHEN** the player walks into the turf in `gritty` and a member sees them for the warning time
- **THEN** the group attacks, the nearest with a knife and others with the pistol at range, and the player's health falls on hits

#### Scenario: Tagged in clean
- **WHEN** the player walks into the turf in `clean`
- **THEN** the crew pelts them with paint and water, nobody is knocked down, and a tagged player is marked, not hurt

#### Scenario: Fighting back
- **WHEN** the player downs more than half of the group
- **THEN** the rest flee to the turf centre and backup comes from the crew's reserve, arriving out of sight

## ADDED Requirements
### Requirement: Limited Backup
Each crew SHALL have a reserve of backup members from its faction data; a downed member SHALL draw one replacement from it, an empty reserve SHALL send nobody, and the reserve SHALL refill one member per configured time only while the crew is on patrol and no player is in the turf.

#### Scenario: The reserve runs out
- **WHEN** the player downs more members than the crew has standing plus its reserve
- **THEN** no further replacements arrive

### Requirement: Backup Arrives Out Of Sight
Backup and the faction car SHALL arrive from a place no player can see and farther than a configured distance from every player: on foot from a building entrance in or near the turf, or riding the faction car in from the road; downed bodies SHALL be removed only out of sight or after a long limit.

#### Scenario: Out of a doorway
- **WHEN** a replacement is due and a building entrance in or near the turf is out of every player's sight
- **THEN** the member comes out of that entrance and walks to the crew

#### Scenario: Driving in
- **WHEN** the faction car brings backup
- **THEN** it starts on a road out of every player's sight, drives in, and its riders get out near the crew

#### Scenario: No blinking
- **WHEN** the player is looking at the turf centre during a fight
- **THEN** no member appears there and no body vanishes in view

### Requirement: Cleared Turf
A crew with every member down and an empty reserve SHALL leave its turf cleared: its heat drains, and the crew returns after a configured time by car or from a building entrance.

#### Scenario: Beaten crew
- **WHEN** the player downs the last standing member with the reserve empty
- **THEN** the turf is cleared, the gang glyph empties, and no member returns until the configured time has passed

### Requirement: Faction Car Driving Follows The Tone
The faction car SHALL ram and pin a player who is driving in every tone; closing on a player on foot it SHALL slow and stop short of them, beside them, and let its riders out in `clean` and `gritty`, and SHALL keep driving at them in `dystopia`, the same rule as police cars.

#### Scenario: Pinned in the car
- **WHEN** the faction car reaches a player who is driving, in any tone
- **THEN** it drives into the player's car to pin it

#### Scenario: Gritty on foot
- **WHEN** the faction car closes on a player on foot in `gritty`
- **THEN** it stops several metres away, beside them, and its riders get out to fight

#### Scenario: Dystopia on foot
- **WHEN** the faction car closes on a player on foot in `dystopia`
- **THEN** it drives at the player without stopping short
