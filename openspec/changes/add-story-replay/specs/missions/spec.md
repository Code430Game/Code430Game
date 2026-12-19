## ADDED Requirements
### Requirement: Replaying A Story
The game SHALL let the player replay a complete story from the pause menu's Packs tab: after a confirmation it SHALL forget that story and its missions in the saved progress, offer its first mission again in the current tone, and leave every other story's progress unchanged. In co-op only the host SHALL be able to replay.

#### Scenario: Replay in another tone
- **WHEN** the player finished The Bone in gritty, switches to clean and picks Replay on it in the Packs tab and confirms
- **THEN** Biscuit's giver marker shows again and the mission plays in its clean variant

#### Scenario: Other stories are kept
- **WHEN** the player replays one story
- **THEN** every other complete story stays complete and no story it gated is locked again

#### Scenario: A guest can't replay
- **WHEN** a co-op guest opens the Packs tab
- **THEN** Replay is greyed out with "The host's game decides"
