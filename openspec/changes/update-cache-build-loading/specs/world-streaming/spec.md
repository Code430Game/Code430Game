## ADDED Requirements
### Requirement: Cold Cache Builds Behind The Loading Screen
When the local facade cache lacks chunks for the map being loaded, the game SHALL build them
behind the loading screen on worker threads before play starts, and the loading screen SHALL say
that the city cache is being built and how many chunks are done. Streaming during play SHALL keep
building at most one missing chunk at a time.

#### Scenario: First launch after an update
- **WHEN** the map loads and the facade cache has none of its chunks
- **THEN** the loading screen shows "Building the city cache" with a done / total chunk count
- **AND** the missing chunks are tiled in parallel and written to the cache before the player spawns

#### Scenario: Warm launch
- **WHEN** every chunk is already in the cache
- **THEN** no cache step is shown and nothing is tiled

#### Scenario: Same output as a serial build
- **WHEN** the same pack is built in parallel and serially
- **THEN** the cache files hold the same layouts
