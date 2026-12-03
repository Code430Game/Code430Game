## ADDED Requirements

### Requirement: Session Play Log
The game SHALL write a play log for each session on the device: a first line describing the session (build, map packs, preset, tone, weather, time of day, co-op role), then one line per game event with its time, kind, place and fields, and a sample of the player's position and frame times each minute. Event kinds SHALL come from one list with their fields, and an unknown kind SHALL be refused. The log SHALL keep the last 30 sessions and SHALL hold no account, hardware id or free text. Writing it SHALL need no network.

#### Scenario: An ambulance call is logged
- **WHEN** a player knocks a pedestrian down and an ambulance arrives
- **THEN** that session's log has an `ambulance_dispatched` line and then an `ambulance_arrived` line with the place

#### Scenario: Old sessions are removed
- **WHEN** a 31st session starts
- **THEN** the oldest session's log is deleted and 30 remain

#### Scenario: A crash keeps the log
- **WHEN** the game is killed mid-session
- **THEN** the log up to the last flush, at most 10 seconds old, is readable line by line

### Requirement: Deck Checks From The Log
A tool SHALL copy the play logs from the Deck and check them against notes beside the open Deck tasks, each naming the event or events that confirm the task. It SHALL report each task as seen, with the session and time of the evidence, or not seen, and SHALL tick a seen task and note the evidence only when asked. A task asking how something feels SHALL remain the human's to answer.

#### Scenario: A session confirms a check
- **WHEN** the human plays a session in which rain starts, and `add-weather` 4.2 notes `weather_changed` with kind rain
- **THEN** the check reports that task as seen, naming the session and the minute rain started

#### Scenario: Something didn't happen
- **WHEN** no session has a `gang_spawned` event
- **THEN** the check reports `add-hostile-gang` 4.2 as not seen

### Requirement: Play Logs With Reports
The game SHALL save a “Share play logs with bug reports” setting, off by default, and attach a snapshot of the current session's play log only when the player has enabled it. The form SHALL say when a log goes with the report. The snapshot SHALL include recent gameplay events, with at most 16 KiB of UTF-8 JSON Lines. The game SHALL remove the oldest complete entries to meet the cap and exclude session identifiers, absolute timestamps, paths and open-ended text or identifiers. The relay SHALL reject attachments over 16 KiB and show accepted entries in a collapsed “Play log” section on the issue. The game SHALL NOT send play logs at any other time. Including a play log SHALL have no effect on the reporter id choice.

#### Scenario: Setting off
- **WHEN** a player with the setting off sends a report
- **THEN** the form and report omit the play log

#### Scenario: Setting on
- **WHEN** a player with the setting on sends a report
- **THEN** the form discloses the attachment before sending and the issue shows the current session's recent events, including events still pending a local file flush

#### Scenario: A long session fills the attachment
- **WHEN** the session's shareable entries exceed 16 KiB
- **THEN** the attachment keeps the newest complete entries in order

#### Scenario: The relay receives an oversized attachment
- **WHEN** a submitted play log exceeds 16 KiB
- **THEN** the relay refuses the report with HTTP 413 before filing an issue
