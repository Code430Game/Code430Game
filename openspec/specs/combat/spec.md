# combat Specification

## Purpose
The player fights with fists, kicks and weapons, and the people of the city react: hits, falls, fleeing and fighting back, shaped by the tone mode.
## Requirements
### Requirement: Weapons As Tagged Data
Weapons SHALL be defined in data with a tone-neutral mechanic and per-mode variants, and the game SHALL equip the variant the active tone mode allows, refusing any variant marked lethal when the mode's `lethal_weapons` flag is off.

#### Scenario: Clean mode
- **WHEN** the active mode is `clean` and the player cycles to the sidearm slot
- **THEN** a paintball marker is in hand, firing paintballs, and no bullet weapon can be equipped

#### Scenario: Gritty mode
- **WHEN** the active mode is `gritty` and the player cycles to the sidearm slot
- **THEN** a pistol is in hand

#### Scenario: Dystopia mode
- **WHEN** the active mode is `dystopia`
- **THEN** the melee slot holds a sabre and the gun slot a blaster that fires glowing bolts

#### Scenario: Mode switch
- **WHEN** the mode changes from `gritty` to `clean` during play
- **THEN** every slot swaps to its clean variant and all impact decals are cleared

### Requirement: Aiming And Firing
A player on foot SHALL aim over the shoulder with a reticle, fire hitscan guns, launch paintball projectiles and swing melee weapons, with magazines and reloads, using one hit path for all three mechanics.

#### Scenario: Reload
- **WHEN** the magazine is empty and the player presses fire
- **THEN** the weapon reloads for its reload time and then fires

#### Scenario: Projectile hit
- **WHEN** a paintball strikes a wall
- **THEN** a paint splat decal appears at the contact point and the ball is gone

### Requirement: Weapon Wheel
The player SHALL be able to hold the next-weapon button to open a wheel of the weapon slots, built from the weapon data with an icon per slot, and choose one by direction, without the game pausing or slowing. A tap SHALL still step to the next slot, and a tile SHALL show the slot in hand while the wheel is closed.

#### Scenario: Choosing from the wheel
- **WHEN** the player on foot in gritty holds next weapon, points the right stick at the pistol and releases
- **THEN** the pistol is in hand, the wheel closes and the game ran at full speed throughout

#### Scenario: Cancelling the wheel
- **WHEN** the player opens the wheel and presses B
- **THEN** the wheel closes and the slot in hand is unchanged

#### Scenario: Tapping still cycles
- **WHEN** the player taps next weapon with fists in hand
- **THEN** the melee weapon is in hand and the idle tile flashes its icon without the wheel opening

#### Scenario: Segments follow the tone
- **WHEN** the tone changes from gritty to clean
- **THEN** the wheel's segments show the fists, paint brush and paintball gun icons in the clean accent colour

#### Scenario: A weapon from data gets a segment
- **WHEN** a weapon with no icon of its own is added to the weapon data
- **THEN** the wheel shows a segment for it using its model's icon, or the generic icon for its mechanic, and the game does not fail

### Requirement: Unarmed Moves
With empty hands the player SHALL punch on fire and kick on a held-then-released fire, with poses on the body, and hits SHALL follow the tone: knock-downs in gritty and dystopia, shoves in clean.

#### Scenario: Punching in clean
- **WHEN** the player punches a walker three times in clean
- **THEN** the walker stumbles and runs off and is never knocked down

#### Scenario: Kicking in gritty
- **WHEN** the player kicks a walker in gritty
- **THEN** the walker is knocked down and the kick counts as an assault where it is witnessed

### Requirement: Line Of Fire
A police officer or gang member SHALL fire at the player only with a clear line of sight to them and with no other member of their own side within 0.8 m of the line between them.

#### Scenario: Behind a wall
- **WHEN** a wall stands between an officer and the player
- **THEN** the officer does not fire

#### Scenario: Down an alley
- **WHEN** officers chase the player into a narrow alley one behind another
- **THEN** only an officer with no other officer in the line fires

### Requirement: Shots Can Miss
Each shot fired at the player by a police officer or gang member SHALL hit with a chance that falls with distance and with the player's speed across the shooter's view. A missed shot SHALL still flash and sound and SHALL show a puff near the player, and SHALL do no damage.

#### Scenario: Near and far
- **WHEN** a member fires many shots at a standing player at 7 m and then at the fire range
- **THEN** a smaller share of the far shots hit than of the near ones

#### Scenario: Running
- **WHEN** the player runs across a shooter's view
- **THEN** a smaller share of shots hit than when they stand still at the same distance

### Requirement: Stray Shots
A shot fired at the player that misses SHALL carry on past them along its line to the weapon's range and hit the first person, vehicle or wall in its path: a pedestrian is knocked down, a vehicle stops it and takes bullet damage when it carries damage (a drivable car), a wall is marked, a gang member hit by a police stray is hit as by any shot, and a police officer hit by a gang member's stray turns the police on that member.

#### Scenario: A crowd behind the player
- **WHEN** an officer's shot misses a player standing in front of pedestrians
- **THEN** a pedestrian in the shot's line can be hit and knocked down, and the people nearby flee

#### Scenario: Crossfire
- **WHEN** a gang member's stray shot hits a police officer
- **THEN** the police fight the gang member who fired it

### Requirement: Aim Settles
A shooter's aim SHALL start poor when they first get a line on their target and improve while the line holds, and SHALL be set back when the target moves across their view or the line is lost. Shooters SHALL differ in skill. The player's own aim SHALL spread while they move and tighten while they stand still, and a still, settled player SHALL aim as true as an unsettled one would without this rule.

#### Scenario: Holding still under fire
- **WHEN** the player stands still in an officer's view for several seconds
- **THEN** the officer's shots hit a larger share than their first shots did

#### Scenario: The player shooting on the move
- **WHEN** the player fires while running
- **THEN** their shots spread wider than when they stop and fire

