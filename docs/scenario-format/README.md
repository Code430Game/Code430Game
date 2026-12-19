# Scenario format (v1)

A scenario is one scripted scene for the trailer and the comparison stills
(`add-trailer-scenarios`). It names where the world starts, the goals its actors carry out with
the game's own systems, and a camera track. The schema is `scenario.schema.v1.json`; the trailer's
scenarios are in `trailer/scenarios/`.

## Rendering one

```sh
godot --path game --windowed --resolution 1920x1080 --write-movie out.avi --fixed-fps 60 \
  res://scenes/scenario_player.tscn -- --scenario=../trailer/scenarios/bust.json --style=gritty \
  --sidecar=out.json --stills=out-stills
```

Movie Maker steps the game exactly 1/60 s a frame however slow the drawing is, so the video is
smooth on any machine. The sidecar records the frame the scenario starts on (the frames before it
are the world loading). Add any testbed flag after `--` (`--preset=high`, `--mute`).

## Steps

Steps run in order. `wait`, `until`, and routes with `"wait": true` hold the next step; the rest
are instant. The render ends when every step is done, or at `length_s`.

| Step | Keys | Does |
|---|---|---|
| `wait` | `s` | Holds for `s` seconds |
| `until` | `event`, `timeout_s` | Holds until `busted`, `route_done` or `arrived` (the car's route ended) |
| `set_style` | `style` | Switches the style live (signs and billboards redraw) |
| `set_time` | `hour` | Sets the time of day |
| `place` | `actor`, `at`, `yaw_deg` or `face` | Puts an actor there, turned by `yaw_deg` or toward `face`; the helicopter is held in the air |
| `turn` | `actor`, `face` | Turns a player where they stand to face `face` (no move: `place` would drop the local player in from above) |
| `fly_route` | `points`, `speed_mps`, `wait` | The helicopter flies a smooth path through the points, banking into turns |
| `drive_route` | `points`, `speed_kph`, `lane_m`, `stop`, `wait` | The car drives through the points (moved `lane_m` right of them: a lane off a road's centre line), then stops |
| `walk_to` / `run_to` | `actor`, `to` or `points`, `speed_mps`, `wait` | A player walks or runs there: the local player by the game's own movement (a scripted stick; the police still catch them), the stand-in straight along the ground |
| `camera_hold` | `on`, `frame`, `distance_m`, `height_m` | Holds the camera where it is (after a bust, the game moves the player away); with `frame` it first moves in on `item` (a dropped story item, as soon as it lies there) or an actor, from the side it already looks from |
| `carry_item` | `mission`, `actor` | Starts a story mission past its grab, with `actor` carrying the item; the stand-in counts as the co-op partner, so a bust drops the item rather than failing the mission |
| `start_mission` | `mission`, `objective`, `item_at` | Starts a story mission, from the start or at `objective` with its item lying at `item_at`; the stand-in counts as the co-op partner |
| `interact` | `actor` | The player presses interact: grabs or picks up the mission item in reach |
| `radio` | `station` | Tunes the car radio |
| `radio_skip` | `by`, `style` | Skips stations; with `style`, the style flips with the skip |
| `wanted` | `stars` | Sets the wanted level |
| `place_officer` | `at` | Puts a police officer on foot at `at` (grounded); they chase and arrest as usual. Set `wanted` first |
| `enter_vehicle` / `exit_vehicle` | `vehicle`, `door` | The local player (the one `plays_as` names) gets in or out. Getting out waits (up to 4 s) for a rolling car to slow enough; `door: true` gets out through the driver's door with the get-out move |
| `still` | `name` | Saves the frame as `<name>.png` in `--stills` |

Actors are `player1`, `player2`, `car` (the start car) and `helicopter`. The player the
scenario `plays_as` (default `player1`) is the local player, whom the game moves (the police
catch them, the car carries them); the other is a stand-in, dressed as their part of the cast,
that only the scenario moves (`place`, `walk_to`, `run_to`). A bust ends the local player's run.

## Camera

Keys in time order. Each places the camera at `pos`, or behind an actor (`follow` + `offset`,
in the actor's heading frame: x right, y up, z behind), and aims it at `look` or an actor
(`look_at` + `look_offset`). An `orbit` key circles an actor instead (`radius`, `height`,
`start_deg`, `deg_per_s`; 0 degrees is due south of it). Between keys the camera eases
(`ease`: `smooth` or `linear`).
