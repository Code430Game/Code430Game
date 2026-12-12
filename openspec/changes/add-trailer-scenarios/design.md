# Design: trailer scenarios

## The pitch the trailer narrates
**"Real maps of anywhere. Your stories. Your rules."** The game is a framework: the city is built
from OpenStreetMap, stories come in packs, and one setting picks the style. The trailer tells
**one shared mission played in all three styles** by two co-op players, so it shows the point of
the framework: the same story works in any style.

## Decisions so far (the human, 2026-12-12)
- **Voice:** an AI movie-trailer voice ("In a world…"), played straight, because that's funny.
  Text cards stay as captions, since autoplaying video is often muted.
- **Sound:** the car radio plays through the intro, and the driver skips through the stations; the
  last skip lands on the trailer music, which carries the rest.
- **One mission, three styles**, not three different jobs: "steal back the bone".
- **Two players in co-op:** one gets busted by the police (the bad ending), the other makes it
  through (the good ending).
- **A new cast every version:** v0.5 has one pair of player characters, v0.6 another.
- **Style order: gritty, then dystopia, then clean.** What you'd expect, then a level up, then a
  comic break. The pattern repeats through the trailer, with gritty getting the most screen time.
- **Cut to a waltz (oom-pa-pa):** each bar is one beat of the mission in three styles: the long
  "oom" is gritty, the two short "pa"s are dystopia and clean.
- **Two versions:** the full trailer and a **clean-only cut**.
- **Not scripted move by move:** scenarios give goals and let the game play.
- **Publishing:** the GitHub release and README; the human will set up a YouTube channel.

## The shared mission: "the bone"
One mission with variants per style (the `add-story-pack` mission schema already has variants by
mode): the same objectives (find out who has it, go to their turf, grab it, get away), dressed
differently.

| | Gritty | Dystopia | Clean |
|---|---|---|---|
| "The bone" is | a stolen package the crew's owed ("the bone") | a stolen implant chip | the dog's actual bone |
| Who took it | a street gang | a corporate clinic's repo-men | **a cat gang** |
| Grab it from | the gang's corner | the clinic's back room | a cat-guarded yard |
| The bust | police knock the player down | drones and officers swarm | officers tag the player out |
| The good ending | the payout in the car | the chip back in someone's arm | the dog gets its bone |

The exact matching is still open; the rule is that every row is the same objective in each style.

## Storyboard (about 90 s; the bars are waltz bars)
| Part | Shots | Sound | Needs |
|---|---|---|---|
| **Intro** | Aerial top-down over the terrain, descending into the Ottawa skyline. Then a street pan: a car drives down the street while pedestrians walk on the near sidewalk under the billboards and shop signs. Each time the driver skips a radio station, the style changes, gritty → dystopia → clean, and the signs flip. The last skip lands on the trailer music. | The car radio from the aerial shot on; station skips; voice: *"In a world… built from real maps…"* | today (the radio and its stations exist) |
| **The mission** | The two players get the job (one shot per style, oom-pa-pa). They head for the turf. | Trailer music | the mission (`add-story-pack`), gangs on the Ottawa map, the cat gang |
| **The grab** | The grab in each style: the gang's corner, the clinic back room, the cat yard. | Music builds | a bank or back-room interior, the dog and cats |
| **The bust** | Player 2 is caught: knocked down (gritty), drone swarm (dystopia), tagged out (clean). | | today (police outcomes per style exist) |
| **The getaway** | Player 1 makes it out: the car, the chip, the dog with its bone. | | the ending beats |
| **End card** | The last frame frozen, logo, the repo link. | Voice: *"Make your own open-world stories."* | today |

**The intro camera:** first try the full street, with the far sidewalk and its walkers too.
Godot has depth of field (blur near and far) in its camera settings, so the far side can be
softened. If it still looks busy, fall back to the near sidewalk only: the car and the walkers
under the billboards we're showing.

**A first cut can be made today:** the intro, the bust in three styles, and the end card,
about 40 s. Each later part joins when its feature lands, which is the progress the trailer shows.

## Cast per version
`trailer/cast.json` lists, per version, the two player characters (character presets: face,
hair, outfit). A new version gets a new pair; the scenarios refer to "player 1" and "player 2",
so nothing else changes. Old renders keep their cast, so the progress reel shows both.

## Scenarios are goals, not recordings
Recording stick input and playing it back is fragile: change car handling or a junction and the
car ends up somewhere else, and the scene falls apart. Scenarios give **goals** the game carries
out with its own systems:
- `walk_to {x, z}` and `run_to` use foot navigation;
- `drive_route {waypoints}` uses the traffic driver along the road graph;
- `enter_vehicle {id}`, `exit_vehicle`, `shoot_at {target}`, `crouch`, `wanted {stars}`;
- `set_style {id}` (calls the content mode), `set_time`, `set_weather`;
- `spawn {kind, preset, at}` for officers, medics, gang members, animals;
- `start_mission {id}`, `wait {s}` and `until {event}` (the arrest happened, the car stopped).

Each step names which player does it. These are close to `add-story-pack`'s objective types, and
one runner could serve both. Between goals the game behaves normally, so a scenario keeps playing
across releases and shows what changed.

## Camera
A camera track per scenario: keys (position, look-at, field of view, depth of field, time) with
smooth interpolation, plus `follow {target, offset}` and `orbit {target, radius, speed}` segments.
The gameplay camera can also be used for "this is what playing looks like" moments.

## Rendering
Godot's **Movie Maker mode** (`--write-movie out.avi --fixed-fps 60`) advances the game by exactly
1/60 s per frame and writes every frame, however long it takes to draw. So:
- the video is smooth on this Mac, the Deck or the work Mac, with no streaming stutter;
- the same scenario and seed play the same way on one build;
- the game's audio is recorded too (the radio stations are ours).

One render per scenario × style, at 1920 × 1080 with the `high` graphics preset. Offline rendering
is slower than real time, so it's a background job on a Mac, not CI (GitHub's runners have no GPU).

## Voice and music
- **Voice:** a text-to-speech model run locally, with a licence that allows commercial use. The
  first candidate is Kokoro (82M parameters, Apache 2.0; to check before use), with its deepest
  voice pitched down for the trailer sound. The script is a text file in `trailer/`, so each
  version's lines are easy to change. No paid service, and no model with a non-commercial licence.
- **Music:** a public-domain or CC0 waltz-time trailer track (for example from FreePD, which
  publishes public-domain music; to check), or one made for us. The edit list places cuts on its
  beats. The intro uses the game's own radio: a `radio_skip` action changes station and style
  together, and the last skip hands over to the trailer track.

## Stills and comparisons
A scenario marks frames by name. The player saves a PNG at each mark for each style, and a
small script tiles them: three styles side by side, or this release beside the last. These
replace hand-taken screenshots in the README and release notes.

## The cut
`trailer/edit.json` lists the clips in order with in and out points, the transitions (cut, wipe,
crossfade), the beat times, the text cards and the voice lines. `scripts/trailer.sh` renders what's
missing and builds the video with ffmpeg. The clean-only cut uses the same edit list with every
clip's clean render. Outputs: `trailer-vX.Y.Z.mp4`, `trailer-vX.Y.Z-clean.mp4` and the stills,
attached to the GitHub release; a short muted loop or poster frame for the README.

## Splash
The splash card (`splash_card.gd`) gains an optional background image: the trailer's last frame,
darkened so the wordmark, credits and "Help us improve it" stay readable. `scripts/render-splash.sh`
renders it as today.

## Related, not in this change
- **A clean-only lock** for parents: a way to start the game in clean with the style setting
  locked. That's its own proposal, `add-style-lock`, later.

## Open questions for the human
1. How the three styles' "bone" match exactly (the table above is a first try).
2. Which voice and music, once there are samples to hear.
3. The first cast: which two characters for v0.5?
