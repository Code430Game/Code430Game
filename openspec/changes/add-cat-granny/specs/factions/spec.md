## ADDED Requirements

### Requirement: Animal Crews Are Driven
An animal crew SHALL never drive. Its car SHALL be driven by the person its variant names (in
the clean Alley Cats, a white-haired granny), who brings the cats, lets them out near the
player, and drives off out of sight; she SHALL never join the fight and SHALL never be a
target.

#### Scenario: Full heat with the clean Alley Cats
- **WHEN** the clean Alley Cats' heat fills
- **THEN** a car driven by the granny arrives from out of sight, stops near the player, two cats
  hop out and chase, and the granny drives away out of sight and her car is gone

#### Scenario: A reserve cat with no door nearby
- **WHEN** a downed cat is replaced and there is no building entrance near the turf
- **THEN** the replacement rides in with the granny and hops out; no cat is ever the driver

#### Scenario: The granny is left alone
- **WHEN** the player's paint or water hits the granny's car, or the player tries to pull her out
- **THEN** she is not marked, not pulled out, and does not get out; she keeps driving off

#### Scenario: Other styles are unchanged
- **WHEN** the Alley Cats' heat fills in `gritty` or `dystopia`
- **THEN** the crew's own leader drives their car in with riders, as before
