## ADDED Requirements
### Requirement: Member Roles And Routes
A faction's crew SHALL be described in data as roles (`patrol`, `guard_door`, `inside`, `driver`), each with a count and a route kind, and each member SHALL follow its role's route while on patrol and return to it after a fight; the default roles SHALL reproduce a crew of a leader and members patrolling the turf.

#### Scenario: A gang of one
- **WHEN** a faction's data lists a single `patrol` member and nobody else
- **THEN** one member patrols the turf and no other member is spawned

#### Scenario: Back on the route
- **WHEN** a fight ends and the crew regroups
- **THEN** each member returns to its own route or post

### Requirement: Gang Hideout
Each turf SHALL have a hideout building picked by its faction's rule (by default the building inside the turf nearest the crew's home with an entrance facing a street), whose entrance is drawn as a door in the gang's colour and tag, shown on the minimap, and usable by backup.

#### Scenario: Hideout door
- **WHEN** the player walks past the hideout
- **THEN** a door in the gang's colour stands at the building's entrance and the minimap marks it

### Requirement: Hideout Contents As Data
A hideout's contents SHALL be a list in data of people with roles and of typed slots that later changes may fill (such as a captive or a stash), kept across the player's visits.

#### Scenario: Who is inside
- **WHEN** the player enters a hideout whose data puts the leader and two members `inside`
- **THEN** those three are in the hideout room

#### Scenario: Coming back
- **WHEN** the player beats one of them, leaves, and enters again
- **THEN** the other two are still there and the beaten one is not

### Requirement: Cleared Per Place
The street crew and the hideout SHALL be cleared separately: beating the street crew clears the turf as the crew's backup rules say, and beating everyone in the hideout clears it for a longer configured time and may drop a pickup.

#### Scenario: Hideout cleared
- **WHEN** the player beats the last person inside the hideout
- **THEN** the hideout is cleared for its configured time and the street crew's state is unchanged
