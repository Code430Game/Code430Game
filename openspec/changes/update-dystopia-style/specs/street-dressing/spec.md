## ADDED Requirements
### Requirement: The Watching Eye
In `dystopia`, government and civic buildings SHALL show a red neon eye on the wall facing the nearest road, and while the player has a wanted level and is in front of it within 120 m, its iris SHALL turn toward the player.

#### Scenario: Wanted in front of a ministry
- **WHEN** the mode is `dystopia`, the player has one star and stands 50 m in front of a `civic` building
- **THEN** the eye's iris is offset toward the player and follows as they move

#### Scenario: Other styles
- **WHEN** the mode is `gritty` or `clean`
- **THEN** no eyes are drawn

### Requirement: Street Cameras
In `dystopia`, light poles at signalled junctions SHALL carry a street camera with a red status light, drawn as shared dressing.

#### Scenario: A signalled junction in dystopia
- **WHEN** the mode is `dystopia` and a signalled junction has light poles
- **THEN** each corner pole carries a camera, and switching to `gritty` removes them
