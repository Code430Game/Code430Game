## ADDED Requirements
### Requirement: Baked Clips
Character animation clips SHALL come from CC0 libraries kept with their licence and source receipts in `art/`, and SHALL be retargeted offline onto the game's 11-bone rig into a committed data file that CI can regenerate and compare.

#### Scenario: Regenerating the clips
- **WHEN** CI runs the clip baker on the committed library files
- **THEN** its output matches the committed `clips.json`, and a missing or non-CC0 licence fails the check

### Requirement: Clip Layer
The character rig SHALL play clips on the whole body, the lower body or the upper body, cross-fading between them, with the calculated walk as the fallback where no clip plays, and with weapon poses, leg moves and hit offsets still layered on top.

#### Scenario: Aiming while crouch-walking
- **WHEN** the player crouches and walks with a pistol aimed
- **THEN** the legs play the crouch walk and the arms hold the aim, and neither resets the other

### Requirement: Hold Styles
Each weapon SHALL be held in one of a fixed set of hold styles (`one_hand`, `two_hand`, `shoulder`, `throw`, `melee`), and the upper body's idle, aim, fire and reload poses SHALL come from the weapon's style, so that a new weapon needs no new animation work.

#### Scenario: A pistol
- **WHEN** the player draws the pistol
- **THEN** the upper body plays the pistol idle, and aiming and firing play the pistol aim and shoot clips

#### Scenario: A new weapon picks a style
- **WHEN** a later change adds an assault rifle marked `two_hand`
- **THEN** it is held in both hands with no new animation data

### Requirement: Crouch Clips
A crouching character SHALL play the crouch idle clip standing still and the crouch walk clip while moving, with the feet on the ground and the same collision, camera and cover heights as the crouch already has.

#### Scenario: Crouched behind a car
- **WHEN** the player crouches behind a parked car
- **THEN** the body is visibly crouched with bent knees and the feet on the ground, not sunk into it

### Requirement: Paired Moves
Two characters SHALL be able to play matched one-shot moves timed together and placed relative to an anchor (a car door), so that one person can pull another out of a car with both bodies in step.

#### Scenario: An officer pulls a driver out
- **WHEN** an officer pulls a driver out at the driver's door
- **THEN** the officer's reach and pull and the driver's being dragged out start together at the door, and neither body passes through the other or the car

### Requirement: Hit Reactions
A person hit by a shot that does not knock them down SHALL play a short flinch clip chosen by where it landed (head or body), for the player, officers, gang members and paramedics. Knockdowns and deaths SHALL stay ragdolls.

#### Scenario: Head hit
- **WHEN** an officer is hit in the head and stays standing
- **THEN** they play the head flinch and then go back to what they were doing
