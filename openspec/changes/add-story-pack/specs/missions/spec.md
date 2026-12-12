## ADDED Requirements

### Requirement: Declarative Mission Definitions
Story packs SHALL define missions as data validated against the published mission schema: a giver placement, an ordered list of typed objectives (`go_to`, `enter_vehicle`, `follow`, `deliver`, `survive_until`, `grab`, `escape`) with positions, radii, texts and markers, fail conditions, descriptors and per-mode variants with a fallback. Missions SHALL contain no scripts.

#### Scenario: Unknown step type
- **WHEN** a mission file uses an objective type not in the schema
- **THEN** the validator fails naming the pack, the mission and the type

#### Scenario: Position off the map
- **WHEN** an objective's position lies outside the bounding box of the map pack the story depends on
- **THEN** the validator fails naming the mission and the objective

### Requirement: Mission Givers
Each placed mission SHALL have a giver character built from the character pipeline, standing at its declared position, that offers the mission through a controller-driven text dialogue when a player interacts within reach.

#### Scenario: Accept
- **WHEN** a player stands within 2.5 m of the giver, presses interact and accepts the last dialogue line
- **THEN** the mission becomes active, its first objective's text and marker appear, and its deadline starts if it has one

#### Scenario: Decline
- **WHEN** the player presses cancel during the dialogue
- **THEN** the dialogue closes and the giver can be talked to again

### Requirement: Objective Evaluation
The mission runner SHALL evaluate the current objective against world state every physics tick, advance on success, and fail the mission on its deadline or on abandonment, showing the outcome on the HUD and re-offering the mission at the giver.

#### Scenario: Deliver in time
- **WHEN** the player drives into the delivery radius before the deadline
- **THEN** the mission succeeds, the marker and countdown clear, and the HUD shows the success text for a few seconds

#### Scenario: Deadline passes
- **WHEN** the countdown reaches zero with objectives remaining
- **THEN** the mission fails, the HUD shows the failure text, and the giver offers it again

### Requirement: Mission Variants By Tone
The mission runner SHALL show the variant picked by the active tone mode for every text the player sees, and SHALL not place a mission that has no allowed variant in the active mode.

#### Scenario: Clean thieves
- **WHEN** the active mode is `clean` and The Bone is enabled
- **THEN** the owner's lines and objective texts are the clean variant's, the bone's guards are the clean Alley Cats, who are cats, and nothing from the gritty or dystopia variants appears

### Requirement: Host-Owned Mission State
In co-op the host SHALL own mission state and send it to peers on every change, and any peer inside an objective's radius SHALL be able to complete that objective. The mission item SHALL drop where its holder is busted or downed, any player SHALL be able to pick it up, and the mission SHALL fail only when every player is busted or downed at once.

#### Scenario: Guest delivers
- **WHEN** the host accepted the mission and a guest drives into the delivery radius first
- **THEN** the objective completes for the session and both players see the success text

#### Scenario: One player busted
- **WHEN** the player holding the bone is busted and the other player is free
- **THEN** the bone drops where they were caught, the mission continues, and the other player can pick it up and finish

### Requirement: Grab and Escape Steps
A `grab` objective SHALL place the mission item at its position, guarded by the named faction's members as on any turf, and SHALL complete when a player picks the item up; an `escape` objective SHALL complete when the holder has no wanted level and no gang heat and is outside every turf.

#### Scenario: Grabbing the bone
- **WHEN** a player reaches the bone inside the thieves' turf and presses interact
- **THEN** that player holds the bone, the turf's members react to them, and the next objective starts

#### Scenario: Getting away
- **WHEN** the holder loses their wanted level and gang heat and leaves the turf
- **THEN** the escape objective completes

### Requirement: Stories and Gates
Story packs SHALL group missions into stories, each `main` or `side`, with an ordered mission list and gates naming stories or missions that must be complete before the story is offered; the validator SHALL refuse gates that name unknown ids or form a cycle, and completed stories and missions SHALL be saved so gates hold across sessions.

#### Scenario: A gated side story
- **WHEN** a side story requires the main story and the main story is not complete
- **THEN** the side story's giver is not placed

#### Scenario: A gate opens
- **WHEN** the main story completes
- **THEN** the side story's giver is placed and stays placed in later sessions

#### Scenario: A gate cycle
- **WHEN** story A requires story B and story B requires story A
- **THEN** the validator fails naming both stories

### Requirement: Story Complete Event
When a story's last mission succeeds, the game SHALL mark the story complete, show a story-complete card with its title, record a `story_complete` play-log event and signal it to the rest of the game.

#### Scenario: The Bone completes
- **WHEN** the bone is delivered back to the dog
- **THEN** the card "Story complete: The Bone" shows, the play log records `story_complete`, and any gate requiring The Bone opens

### Requirement: First Story Pack
The base game SHALL ship a story pack with one main story of one complete mission, The Bone, on the Ottawa map, offered in all three tone modes with the thieves changing by style, that validates in CI.

#### Scenario: Pack enabled
- **WHEN** the game starts with the Ottawa map and the first story pack enabled
- **THEN** the dog and its owner wait in the park and The Bone can be completed
