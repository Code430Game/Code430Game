# Design: trailer scenarios

## The pitch the trailer narrates
**"Real maps of anywhere. Your stories. Your rules."** The game is a framework: the city is built
from OpenStreetMap, stories come in packs, and one setting picks the style. The trailer follows one
person through three styles, each with its own job, and ends on the call to make your own.

Narration is **text cards**, not a voice: easy to change each release, no voice to find, and they
read with the sound off (autoplaying video on GitHub and social sites is muted).

## Storyboard (about 75 s)
| # | Shot | Styles | Needs | Card |
|---|---|---|---|---|
| 1 | Aerial: high top-down over the terrain, descending into the Ottawa skyline | gritty | today | "Any city on Earth, built from real maps." |
| 2 | Street pan: down one street while the style changes, signs and billboards flipping | all three, wiped | today (billboards and shop signs already switch live) | "One city. Three worlds." |
| 3 | Clean: the player finds a lost dog and returns it (or fetches it a bone) | clean | a dog | "Help out." |
| 4 | Gritty: the player robs a bank and runs for the car | gritty | a bank interior | "Cause trouble." |
| 5 | Police swarm: the same arrest in each style (clean tags you out, gritty knocks you down, dystopia sends drones) | all three, cut | today (outcomes per style exist) | "The city answers." |
| 6 | Ambulance: the same fall in each style (revive, stretcher, subscription drone) | all three, cut | today | |
| 7 | Dystopia: the player sprays "with extra steps" under OBEDIENCE IS FREEDOM | dystopia | `update-dystopia-style` (board and graffiti) | "Talk back." |
| 8 | Gang: a gang holds a corner; the player drives through | gritty | gang turf on the Ottawa map | |
| 9 | End card: the last frame frozen, logo, repo link | — | today | "Make your own open-world stories." |

Shots 1, 2, 5, 6 and 9 can be made today, which is a first, 40-second cut. The rest join as their
features land; that is the progress the trailer shows.

**The same person:** one character preset (face, hair, outfit) used in every scenario. Their
clothes stay; the world's palette, signage and responders change.

## Scenarios are goals, not recordings
Recording stick input and playing it back is fragile: change car handling or a junction and the
car ends up somewhere else, and the scene falls apart. Scenarios instead give **goals** the game
carries out with its own systems:
- `walk_to {x, z}` and `run_to` use foot navigation;
- `drive_route {waypoints}` uses the traffic driver along the road graph;
- `enter_vehicle {id}`, `exit_vehicle`, `shoot_at {target}`, `crouch`, `wanted {stars}`;
- `set_style {id}` (calls the content mode), `set_time`, `set_weather`;
- `spawn {kind, preset, at}` for officers, medics, gang members, a dog;
- `wait {s}` and `until {event}` (the arrest happened, the car stopped).

These are close to `add-story-pack`'s objective types, and one runner could serve both.
Whatever the player does between goals is the game's normal behaviour, so a scenario keeps playing
across releases and shows what changed.

## Camera
A camera track per scenario: keys (position, look-at, field of view, time) with smooth
interpolation, plus `follow {target, offset}` and `orbit {target, radius, speed}` segments. The
gameplay camera can also be used for "this is what playing looks like" moments.

## Rendering
Godot's **Movie Maker mode** (`--write-movie out.avi --fixed-fps 60`) advances the game by exactly
1/60 s per frame and writes every frame, however long it takes to draw. So:
- the video is smooth on this Mac, the Deck or the work Mac, with no streaming stutter;
- the same scenario and seed play the same way on one build;
- audio is recorded too (the game's own sound and radio, which are ours to use).

One render per scenario × style, at 1920 × 1080 with the `high` graphics preset. A full set is
roughly 9 scenarios × up to 3 styles; offline rendering is slower than real time, so it's a
background job, not CI (GitHub's runners have no GPU).

## Stills and comparisons
A scenario marks frames by name. The player saves a PNG at each mark for each style, and a
small script tiles them: three styles side by side, or this release beside the last. These
replace hand-taken screenshots in the README and release notes.

## The cut
`trailer/edit.json` lists the clips in order with in and out points, the transition (cut, wipe,
crossfade), and the text cards. `scripts/trailer.sh` renders what's missing and builds the
video with ffmpeg (already installed here). Output: `trailer-vX.Y.Z.mp4` and the stills, attached
to the GitHub release. A short muted loop (or poster frame) for the README.

## Splash
The splash card (`splash_card.gd`) gains an optional background image: the trailer's last frame,
darkened so the wordmark, credits and "Help us improve it" stay readable. `scripts/render-splash.sh`
renders it as today.

## Open questions for the human
1. Text cards only, or a voice later?
2. Sound: the game's own audio and radio (no licences needed), or a CC0 music track over it?
3. Length: about 75 s when every shot exists, 40 s for the first cut?
4. Where it's shown: the GitHub release and the README (poster frame or short loop). Anywhere
   else (YouTube, Steam) is your call.
5. Clean's job: return a lost dog, or fetch it a bone?
6. Which style leads the trailer: gritty (the default) or clean (the friendliest first impression)?
