# vehicles Specification

## Purpose
The vehicles players drive and traffic is drawn from: a data catalogue of body classes with handling, generated bodies at two levels of detail, and the player's car built from a catalogue entry.
## Requirements
### Requirement: Car Body Mesh
The game SHALL build car bodies procedurally from a body profile with a cabin, wheel arches, head and tail lights, with body vertices left white so instance or material colour paints them while glass and lights keep their own colours.

#### Scenario: Traffic colours
- **WHEN** traffic draws cars through its MultiMesh with per-instance colours
- **THEN** each car's body shows its colour and its glass and lights do not

### Requirement: Shared Mesh
The player's car and traffic cars SHALL use the same generated mesh, and traffic draw calls SHALL not increase from using it.

#### Scenario: Taken car
- **WHEN** the player takes a traffic car
- **THEN** the drivable car shows the same body shape and colour as the traffic car it replaced

### Requirement: Vehicle Catalogue
Vehicles SHALL be defined in a data catalogue with a body class, dimensions, mass, handling tunables, seats, a colour palette, descriptors and tone-mode livery variants, validated against a schema; packs MAY add entries that merge after the base set.

#### Scenario: Pack adds a vehicle
- **WHEN** an enabled pack ships a `vehicles.v0.json` with a new id
- **THEN** that vehicle can spawn in traffic and be driven, and the validator rejects a file with an unknown body class

### Requirement: Body Classes With LODs
The game SHALL generate each body class from one parametric generator with wheel wells, bumpers, pillars, inset glass, mirrors, lights and plates at LOD0 and a reduced LOD1, within the triangle budgets per class, with body vertices white so instance colour and a shared generated trim sheet paint them.

#### Scenario: Lineup
- **WHEN** every catalogue entry is built at LOD0 and LOD1
- **THEN** each mesh is within its triangle budget, every triangle faces outward, and the body surface is white while glass and lights are not

### Requirement: Player Car From The Catalogue
The player's car SHALL take its mesh, wheel layout, mass and handling tunables from a catalogue entry, and taking a traffic car SHALL keep that car's class and colour.

#### Scenario: Take a van
- **WHEN** the player takes a traffic van
- **THEN** the drivable car is a van with the van's mass and handling and the colour it had in traffic

### Requirement: Flyable Helicopter
The police helicopter SHALL park on its helipad when idle, and the player SHALL be able to take it there and fly it with arcade controls that hold position when released. The player SHALL be able to get out only when landed or hovering low. Stealing it SHALL be a crime, and crashes SHALL follow the tone's outcome data. Holding reset SHALL unstick the helicopter by lifting it clear, and SHALL put a player on foot on the nearest street.

#### Scenario: Stealing it from the pad
- **WHEN** the player walks up to the parked police helicopter and presses get in
- **THEN** the player is flying it, the wanted level rises by two stars, and the police have no air unit while the player has it

#### Scenario: Letting go of the controls
- **WHEN** the player releases every flight control at speed
- **THEN** the helicopter slows, levels and holds its height

#### Scenario: Getting out in the air
- **WHEN** the player presses get out 30 m above the ground
- **THEN** nothing happens except a "Land first" hint

#### Scenario: Stuck in a building
- **WHEN** the helicopter is wedged in a tower's wall and the pilot holds reset
- **THEN** it rises clear above the tower and hovers there with the pilot in control

#### Scenario: Stuck on foot
- **WHEN** the player on foot is stuck in a building's wall and holds reset
- **THEN** the player is put on the nearest street, or at the start if no street is near

#### Scenario: Hitting a building in clean
- **WHEN** the player flies into a building in the clean tone
- **THEN** the helicopter bounces off and lands gently, and is not destroyed

