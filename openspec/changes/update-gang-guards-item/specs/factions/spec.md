## MODIFIED Requirements
### Requirement: Turf And Patrol
Each faction SHALL hold turf polygons placed by the map pack, SHALL keep members patrolling inside them on foot and in a faction car up to a cap, and SHALL show the turf on the map and the minimap. While an active mission's item lies uncarried inside a turf, that turf's crew SHALL keep it in every tone: the leader SHALL stand within the faction's sentry distance of the item as a sentry, the other members SHALL patrol only the parts of the turf within the faction's alert-call distance of the item, the crew SHALL regroup at the item, and once the item is carried or leaves the turf the whole crew SHALL patrol the whole turf again.

#### Scenario: Members stay home
- **WHEN** the player stands outside every turf
- **THEN** no member leaves the turf to approach, and the map shows the turf's edge

#### Scenario: A sentry on the bone, the patrol in reach
- **WHEN** the Alley Cats' bone lies in their turf in `gritty`, `dystopia` or `clean`
- **THEN** the leader stands by the bone and the other members patrol the turf within the alert-call distance of it

#### Scenario: The sentry raises the alarm
- **WHEN** the player slips past the patrol and the sentry sees them
- **THEN** the whole crew goes on alert and the patrol comes for the player

#### Scenario: Guarding ends when the item is taken
- **WHEN** the player picks up the bone
- **THEN** the sentry leaves its post and the crew patrols the whole turf again, apart from members chasing or fighting the player
