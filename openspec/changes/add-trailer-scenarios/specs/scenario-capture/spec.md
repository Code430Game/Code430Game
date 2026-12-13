## ADDED Requirements

### Requirement: Scenario Files
The project SHALL describe trailer and screenshot scenes as scenario files validated against a published schema, each naming a map spot, seed, time of day, weather, the styles to render, the actors to place, a timeline of actions and a camera track.

#### Scenario: A valid scenario loads
- **WHEN** the scenario player is started with `trailer/scenarios/street_pan.json`
- **THEN** it loads the named map spot at the given time and weather, places the actors and starts the timeline

#### Scenario: An invalid scenario is refused
- **WHEN** a scenario names an action that is not in the schema
- **THEN** validation fails naming the file and the action, and nothing is rendered

### Requirement: Directed Actions
Scenario actions SHALL be goals carried out by the game's own navigation, driving and combat systems, not recorded input, so that a scenario still plays after those systems change.

#### Scenario: Driving a route
- **WHEN** a scenario's timeline reaches `drive_route` with three waypoints and the player is in a car
- **THEN** the car drives along the road graph through the waypoints and the timeline continues when it reaches the last one

#### Scenario: A helicopter already in the air
- **WHEN** a scenario starts with `fly_route` from a point 150 m up over the river toward downtown
- **THEN** the helicopter appears there already flying, with no take-off, and flies the path while the camera follows

#### Scenario: Waiting for an event
- **WHEN** a timeline step is `until` the player is arrested
- **THEN** the next step starts only after the arrest has happened

### Requirement: Styles per Scenario
The scenario player SHALL play a scenario once for each style it lists, from the same seed, with the active style set before the scene starts, and the same player characters in every style.

#### Scenario: One scene in three styles
- **WHEN** a scenario lists `gritty`, `dystopia` and `clean`
- **THEN** three renders are produced, each with that style's signage, billboards, mission dressing and responders, and the same two player characters

### Requirement: Cast per Version
The trailer SHALL take its player characters from a cast list keyed by game version, and scenarios SHALL refer to players by role (player 1, player 2), so a new version's cast changes no scenario. Every version's cast SHALL show both sexes: one male (body A) and one female (body B); everything else about them MAY be random.

#### Scenario: A new cast for a new version
- **WHEN** the trailer is rendered for v0.6 and the cast list gives v0.6 a different pair than v0.5
- **THEN** every scene shows the v0.6 pair, and the v0.5 renders keep the v0.5 pair

#### Scenario: A version without a cast is cast automatically
- **WHEN** the trailer is rendered for a version that has no entry in the cast list
- **THEN** two random characters, one male (body A) and one female (body B), are picked, seeded from the version number, and written into the cast list, so rendering again gives the same pair

#### Scenario: A new cast doesn't repeat the last ones
- **WHEN** a version is cast automatically and the cast list holds earlier versions
- **THEN** neither new character has the outfit or hair colour of the same-sex character in either of the two previous versions, nor the skin tone of the same-sex character in the previous version

### Requirement: Movie Rendering
The scenario player SHALL work under Godot's Movie Maker mode at a fixed frame rate, so every frame is rendered regardless of machine speed and a scenario's timing is the same on every run of one build.

#### Scenario: Smooth video on a slow machine
- **WHEN** a scenario is rendered with `--write-movie` at 60 fps on a machine that draws the scene at 20 fps
- **THEN** the video has 60 frames per second of game time with no skipped frames

### Requirement: Comparison Stills
A scenario MAY mark named frames; the scenario player SHALL save a PNG at each marked frame for each style, and a script SHALL tile the stills of one mark into a comparison image.

#### Scenario: Styles side by side
- **WHEN** `street_pan` marks the frame `street_tones` and is rendered in three styles
- **THEN** three PNGs are saved and the comparison script makes one image with gritty, dystopia and clean side by side

### Requirement: Trailer Cut
The project SHALL build the trailer from an edit list of scenario clips, transitions, beat times, captions and voice lines with one command that renders any missing clips and joins them into a video.

#### Scenario: Re-rendering for a release
- **WHEN** `scripts/trailer.sh` runs on a new release with no clips rendered yet
- **THEN** it renders every clip in the edit list and writes `trailer-vX.Y.Z.mp4` with the cards and transitions in order

### Requirement: Clean Cut
The trailer script SHALL also build a clean-only version from the same edit list, using each clip's clean render, with nothing from the other styles.

#### Scenario: The clean trailer
- **WHEN** `scripts/trailer.sh` builds the clean cut
- **THEN** every clip in it was rendered in `clean`, and no gritty or dystopia frame appears

### Requirement: Splash Background
The splash card SHALL accept an optional background image, drawn darkened behind the wordmark and credits so the text stays readable, and the release flow SHALL be able to use the trailer's final frame for it.

#### Scenario: Splash from the end card
- **WHEN** the splash is rendered with the trailer's last frame as its background
- **THEN** the boot splash shows that frame darkened, with the wordmark, the Godot and OpenStreetMap credits and "Help us improve it" on top

#### Scenario: A cast without both sexes is refused
- **WHEN** a version's cast list gives two males or two females
- **THEN** the trailer render stops with an error naming the version, and nothing is rendered
