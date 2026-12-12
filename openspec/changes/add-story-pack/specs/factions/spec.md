## ADDED Requirements

### Requirement: Animal Crews
A faction variant MAY use animal bodies; an animal crew SHALL use the faction's turf, patrol, warning and heat like any crew, but SHALL catch the player by tripping them, with no damage, instead of by weapons, and SHALL never be marked by the player's non-lethal hits.

#### Scenario: A cat trips the player
- **WHEN** a cat of the clean Alley Cats reaches the player holding the bone
- **THEN** the player tumbles and gets up with their health unchanged, the bone lands a couple of metres away, and the tumble counts as one tag

#### Scenario: Paint on a cat
- **WHEN** the player's paint or water hits a cat
- **THEN** the cat is not marked; it flinches, dodges and pauses, and after a few dodges it runs to the turf's edge

#### Scenario: A paint balloon among cats
- **WHEN** a paint balloon lands near cats
- **THEN** they leap away to an unpainted spot, pause, and then return to the turf

#### Scenario: Human crews in clean are unchanged
- **WHEN** the player enters the Double Cross's turf in `clean`
- **THEN** the human crew pelts them with paint and water as before
