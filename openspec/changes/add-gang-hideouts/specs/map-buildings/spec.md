## ADDED Requirements
### Requirement: Building Entrances
New map exports SHALL give each building an entrance with its outer-ring point, edge index, outward unit direction and source. An authored override takes precedence. Automatic placement reuses the house hint, then uses the centre of the widest storefront bay, then uses a clear stretch of wall facing the nearest in-reach street. Service roads and parking aisles are considered only when no other road is in reach, followed by footways when no road is in reach. Street-based placement avoids garage openings and leaves at least 1 m to either corner.

Garages, sheds, roofs and carports use a 30 m reach and may omit an entrance. For other buildings the search extends to 80 m. If no clear wall faces the street, use the nearest clear wall. When those buildings have no usable non-party wall, the street placement uses the longest edge with less than 90% shared wall and room for the entrance in the clear part. The entrance is null if the search finds no street or no wall can accommodate it.

New exports SHALL reserve outer-ring wall spans for entrances (1.2 m wide), storefront bays and garage portals. Spans SHALL lie within their edges and SHALL NOT overlap. The importer SHALL count entrances by source, missing entrances, reserved spans by kind and conflicts resolved between spans. Existing packs may omit both fields.

#### Scenario: Entrance faces the street
- **WHEN** a building's footprint has one edge along a road and the others against neighbours
- **THEN** its entrance lies on the road-side edge and points toward the road

#### Scenario: Service lane runs behind a building
- **WHEN** an in-reach street fronts a building and a service lane runs closer along its back wall
- **THEN** the street placement uses the frontage

#### Scenario: No ordinary wall is available in a terrace
- **WHEN** every wall is mostly shared and one or more edges under 90% shared have room for a door
- **THEN** the street placement uses a clear stretch of the longest such edge

#### Scenario: Vacant bay has an entrance
- **WHEN** a For Lease bay contains its building's entrance
- **THEN** its door uses that position, and the wall spans reserve both the door and the rest of the bay

#### Scenario: Existing pack has no placement data
- **WHEN** a pack omits entrance and reserved wall spans
- **THEN** the game reads a null entrance and an empty span list, and For Lease doors use their bay centres

#### Scenario: Placements without drawn doors
- **WHEN** a building is neither a For Lease front nor a hideout
- **THEN** its entrance is in the pack data and no door is drawn there yet
