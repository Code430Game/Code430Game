## MODIFIED Requirements
### Requirement: Reports Filed Without an Account
The game SHALL file reports as GitHub issues without the player having or signing in to any account. It SHALL send them to a relay service that holds the repository credentials. The game SHALL contain no credential: only the relay's URL. The relay SHALL:
- create the issue with the area, severity and `in-game-report` labels, the diagnostics, and the screenshot linked from the issue;
- lay the issue out with the classifiers first, then the screenshot, a place for the summary and one line of facts (where, build, tone), and fold the player's words, the diagnostics, the play log and the log tail into sections closed by default;
- file a given report id at most once, however often it is retried;
- enforce per-sender rate limits, size limits and schema validation, and defuse mentions and markup;
- keep no copy of reports or IP addresses;
- have a switch that stops it from accepting reports without a game update.

#### Scenario: Player without a GitHub account files a report
- **WHEN** a player with no GitHub account sends a report with a screenshot while online
- **THEN** an issue appears in the configured repository with the report's title, labels, description, screenshot and diagnostics, and the form shows the issue's link

#### Scenario: Retry after a lost response
- **WHEN** the relay files a report but the game never receives the answer and sends the same report again
- **THEN** no second issue is created, and the game receives the first issue's link

#### Scenario: Flooding is refused
- **WHEN** one sender submits a sixth report within an hour
- **THEN** the relay refuses it with a retry time, and the game keeps the report queued until then

#### Scenario: Screenshot first, player's words folded
- **WHEN** a report with a screenshot and a description is filed
- **THEN** the issue shows the classifiers and then the screenshot at the top, and the player's description is in a section that is closed until opened

## ADDED Requirements
### Requirement: AI Summary On The Issue
Each new in-game report SHALL be summarised by an AI model with no tools that only fills a fixed schema, using free models only. The summary SHALL be written into the issue body under the screenshot, and its headline SHALL retitle the issue as `Report: <headline> · <road> (x, y, z)` while the title is still the one the game made. Nothing the model writes SHALL contain bad language: our code SHALL check the headline and every summary field against a word list and mask what it finds. The model's area SHALL become the issue's `area:` label, with the player's pick kept in the summary, and when the model's confidence in it is below 0.85 the issue SHALL also get `area:unsure`. A report whose description reads like an attempt to instruct an AI SHALL get no summary and keep the game's title.

#### Scenario: Retitled from the summary
- **WHEN** a report filed as "Report: Pedestrians · Cosmetic · Cross Alley (x 690, z 485) · Stuck" is summarised with the headline "Gang member walks through a building wall"
- **THEN** the issue is titled "Report: Gang member walks through a building wall · Cross Alley (x 690, y 62, z 485)"

#### Scenario: An edited title stays
- **WHEN** a person has already changed a report's title and the summary runs again
- **THEN** the title is unchanged and only the summary in the body is replaced

#### Scenario: Swearing in the report
- **WHEN** a player's description swears and the model echoes a swear word in its summary
- **THEN** the word is masked in the summary and the headline, and the player's own words are unchanged in their folded section

#### Scenario: The AI's area is the label
- **WHEN** a report about police shooting through a wall is filed as Roads and junctions
- **THEN** its area label is police, and the summary says it was filed as Roads and junctions

#### Scenario: An unsure area is flagged
- **WHEN** the model names the area combat with a confidence of 0.6
- **THEN** the issue gets both `area:combat` and `area:unsure`, and the summary says it is not sure
