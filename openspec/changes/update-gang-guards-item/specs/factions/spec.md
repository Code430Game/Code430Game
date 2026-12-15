## MODIFIED Requirements
### Requirement: Turf And Patrol
Each faction SHALL hold turf polygons placed by the map pack, SHALL keep members patrolling inside them on foot and in a faction car up to a cap, and SHALL show the turf on the map and the minimap. While an active mission's item lies uncarried inside a turf, that turf's crew SHALL guard it in every tone while still patrolling the turf: the leader and the faction's guard count of members SHALL stay within its guard radius of the item, the other members SHALL keep patrolling the whole turf, and the guards SHALL return to the whole turf once the item is carried or leaves the turf.

#### Scenario: Members stay home
- **WHEN** the player stands outside every turf
- **THEN** no member leaves the turf to approach, and the map shows the turf's edge

#### Scenario: The crew guards the bone
- **WHEN** the Alley Cats' bone lies in their turf in `gritty`, `dystopia` or `clean`
- **THEN** the leader and the guards stay within the guard radius of it, and the other members patrol the rest of the turf

#### Scenario: Guarding ends when the item is taken
- **WHEN** the player picks up the bone
- **THEN** the crew no longer holds to the bone's spot and patrols the whole turf again, apart from members chasing or fighting the player
