## MODIFIED Requirements
### Requirement: Report Diagnostics
Each report SHALL carry diagnostics without the player typing them:
- the build (commit, branch, build date, dirty flag) and the Godot version;
- the OS, CPU, GPU and driver, memory, resolution, and whether a Steam Deck was detected;
- the graphics preset, tone mode, loaded packs, and co-op role and peer count;
- the player's position, heading, whether they are on foot or in a car, the nearest road name, edge id and junction id, and the time of day;
- what was going on when the form opened: the wanted stars, whether an officer could see the player, their speed and vehicle, their health, their height above the terrain under them (negative below it), the nearest road's level (tunnel, bridge or street) and the garage they were in;
- frame time over the last 30 seconds;
- the last 200 lines of the game log.

The home directory and the OS account name SHALL be redacted from the diagnostics and the log tail. Generic account names such as the Steam Deck's `deck` identify nobody, so they are kept; the home directory is still redacted. What the player types is sent as typed. Before anything is sent, the form SHALL show every field that will be sent.

#### Scenario: Exported build identifies itself
- **WHEN** a report is made from a build packaged by `scripts/package-linux.sh`
- **THEN** its diagnostics name the commit and build date the package was made from

#### Scenario: Paths are redacted
- **WHEN** the log tail contains a path under the player's home directory
- **THEN** the saved and sent report shows that path starting with `~`, and neither the home directory nor a personal account name appears in its diagnostics or log tail

#### Scenario: A report from underground
- **WHEN** the player opens the report form on a lower level of an underground garage
- **THEN** its diagnostics give a negative height above the terrain and name the garage
