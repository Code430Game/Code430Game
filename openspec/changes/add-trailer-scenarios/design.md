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
  last skip lands on Redline FM, the game's racing station, whose chiptune swells into the
  full trailer mix of the same song, which carries the rest.
- **One mission, three styles**, not three different jobs: The Bone, which is also the game's
  first mission. It's a bone in every style ("Simple is best").
- **Style changes happen in the scene,** not in the edit: the scenario switches the style live
  (signs and billboards already redraw), so a cut is one continuous render.
- **Two players in co-op:** one gets busted by the police (the bad ending), the other makes it
  through (the good ending).
- **A new cast every version:** v0.5 has one pair of player characters, v0.6 another.
- **Style order: gritty, then dystopia, then clean.** What you'd expect, then a level up, then a
  comic break. The pattern repeats through the trailer, with gritty getting the most screen time.
- **Cut on the beat (4/4, 156 BPM):** each moment of the mission is shown in three styles: a longer
  gritty cut, then two equal, shorter cuts for dystopia and clean (about 2:1:1, a guide rather than
  a rule; how many beats a cycle takes stays open per section). Every cut lands on a beat.
- **Two versions:** the full trailer and a **clean-only cut**.
- **Not scripted move by move:** scenarios give goals and let the game play.
- **Publishing:** the GitHub release and README; the human will set up a YouTube channel.

## The shared mission: "The Bone"
The trailer's story is the game's first mission, **The Bone**, from the first story pack
(`add-story-pack`). A dog's bone has been stolen; get it back. It's a bone in every style, which
is the joke; the thieves are the Alley Cats in every style: a street gang in gritty, Alley Cat
Recovery's repo-men in dystopia, actual alley cats in clean (who trip you rather than fight). Because it's a real mission the player can play, the trailer doesn't have
to explain missions or stories; it just shows one.

## Storyboard (about 85 s, the length of the music)
| Part | Shots | Sound | Needs |
|---|---|---|---|
| **Intro** | A helicopter ride: the camera rides behind a helicopter already in the air, flying in toward the Ottawa skyline over the river, then peels off as it banks between towers and dives to the street. Then a street pan: a car drives down the street while pedestrians walk on the near sidewalk under the billboards and shop signs. Each time the driver skips a radio station, the style changes, gritty → dystopia → clean, and the signs flip. The last skip lands on the trailer music. | The car radio from the aerial shot on; station skips; voice: *"In a world… built from real maps…"* | today (the radio and its stations exist) |
| **The mission** | The two players meet the dog and its owner (one shot per style, cut on the beat: gritty longer, then dystopia and clean, about 2:1:1). They head for the turf. | Trailer music | The Bone (`add-story-pack`), the Alley Cats' turf on the Ottawa map, the dog and cats |
| **The grab** | The bone grabbed in each style: from the gang, the repo-men, the cats (a cat trips player 2 and the bone goes flying). | Music builds | the same |
| **The bust** | Player 2 is caught: knocked down (gritty), drone swarm (dystopia), tagged out (clean). | | today (police outcomes per style exist) |
| **The getaway** | Player 1 picks up the dropped bone, gets away and brings it home; "Story complete: The Bone". | | the same |
| **End card** | The last frame frozen, logo, the repo link. | Voice: *"Make your own open-world stories."* | today |

### Timed storyboard (draft, on Redline synth3's beats)
Times are trailer time. The music starts at 0:12 (its `radio` section is the car radio landing on
Redline FM); before that, 12 s of pre-roll carries the helicopter (rotor noise) and the first two
station skips, so the trailer runs about 96 s. One bar is 1.54 s; cuts land on bar lines.

| # | Time | Music (bars) | Shot | Style | Scenario |
|---|---|---|---|---|---|
| 1 | 0:00-0:08 | pre-roll | Helicopter ride in over the river, banking between towers, diving to the street | gritty | `helicopter` |
| 2 | 0:08-0:12 | pre-roll | Street pan: a car under the billboards; skip 1 (signs flip), skip 2 | gritty, dystopia | `street` |
| 3 | 0:12-0:18 | radio (4) | Skip 3 lands on Redline FM; the pan goes on; voice "In a world... built from real maps..." | clean | `street` |
| 4 | 0:18-0:21 | swell (2) | The radio swells into the full mix; title card "Your stories. Your rules." over the street | clean | `street` |
| 5 | 0:21-0:27 | verse (4) | The two players meet the owner and the dog | gritty | `meet` |
| 6 | 0:27-0:30 | verse (2) | The same moment | dystopia | `meet` |
| 7 | 0:30-0:33 | verse (2) | The same moment; they head for the turf | clean | `meet` |
| 8 | 0:33-0:40 | chorus (4) | The grab from the Alley Cats | gritty | `grab` |
| 9 | 0:40-0:43 | chorus (2) | The grab from the repo-men | dystopia | `grab` |
| 10 | 0:43-0:46 | chorus (2) | The grab: a cat trips player 2, the bone flies | clean | `grab` |
| 11 | 0:46-0:52 | break (4) | Player 2 busted: knocked down, the helicopter's searchlight | gritty | `bust` |
| 12 | 0:52-0:55 | break (2) | Player 2 busted: the drone swarm | dystopia | `bust` |
| 13 | 0:55-0:58 | break (2) | Player 2 tagged out | clean | `bust` |
| 14 | 0:58-1:01 | build (2) | Player 1 scoops up the dropped bone | gritty | `getaway` |
| 15 | 1:01-1:14 | final (8) | The getaway: the chase out of the turf | gritty | `getaway` |
| 16 | 1:14-1:20 | final (4) | The getaway | dystopia | `getaway` |
| 17 | 1:20-1:26 | final (4) | Home with the bone; "Story complete: The Bone" | clean | `getaway` |
| 18 | 1:26-1:36 | end (4) + ring-out | The last frame frozen, logo, repo link; voice "Make your own open-world stories." | clean | none (a still) |

**Six scenarios, fourteen renders:** `helicopter` and `street` render once each (the street
switches style live); `meet`, `grab`, `bust` and `getaway` render once per style. The clean-only
cut reuses the clean renders and the clean half of the street.

**Shoot long, cut later** (the human, 2026-12-13: "Let's see what the shots look like before
we go to that. More footage is always good."): every render plays its whole moment, start to
finish, at least two or three times the slot it fills, so the edit has room to choose and to
condense. The times above are the first cut, not the length of the footage; the trailer will
likely be condensed once the shots are seen.

**The helicopter ride** (the human, 2026-12-12: "I wonder if we script a ride in the helicopter
as part of the intro"). No take-off: the helicopter's pad is near the edge of the map, so the
scenario places the helicopter already flying, partway in, and the camera faces in toward
downtown so the map edge stays behind it. For now it's the one helicopter the game has, the
police one; when more helicopter models exist (a news or tour helicopter; their own proposal),
the ride uses one of those, and the police helicopter keeps its job in the bust, sweeping its
searchlight over player 2. Rotor noise carries the ride; the car radio starts when the camera
reaches the car.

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

- **Picked automatically:** the human doesn't want to choose a cast every release. When a version
  has no entry, `scripts/trailer.sh` picks two random characters (`CharacterProfile.random`, seeded
  from the version number so a re-render gets the same pair) and writes them into the cast list.
  Every version is picked this way, v0.5.0 included; the human can still replace a pair by hand.
- **Rule:** every trailer shows both sexes: one male and one female (body A is male, body B
  female), whether the pair is picked by hand or automatically; a cast list breaking it is
  refused. Beyond that the look is random.
- **No obvious repeats:** `cast.json` keeps every version's pair, so it is already the record of
  who was used; nothing else is tracked. A full look almost never repeats (per body: 7 everyday
  outfits x 6 hair styles x 6 hair colours x 6 skin tones, about 1,500 looks), but the parts a
  viewer remembers do: one outfit in seven. So the picker draws again (still seeded, so it is
  repeatable) while a character shares their **outfit or hair colour** with the same-sex
  character of either of the last two versions, or their **skin tone** with the last version's.
  That also gives the skin-tone variety the human wants.
- **One look across the three styles:** each player keeps the same outfit in gritty, dystopia
  and clean, so viewers can follow the same two people through the mission; the styles already
  change the world around them.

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
- **Voice (chosen by ear, 2026-12-12; to tweak once there's footage):** Kokoro (82M, Apache-2.0)
  run locally. The narrator is `am_michael` at 88% speed, a semitone down, lower still and
  stepping down half a semitone a word on "One… very… bad… day". The product line ("Code four
  thirty. Make your own open-world stories.") is a second voice, `bf_emma` (British), faster and
  at 95% volume. Each line is spoken on its own and joined with set pauses: the pauses, not
  punctuation, make the drama. `voice/script.json` holds the lines, voices, pitches and pauses;
  `voice/make_voice.py` rebuilds the track. Lessons: pitch by resampling only (time-stretching
  tore the sound); no trailing "…" (it closed words with a stop: "oned", "worlt"); slower than
  about 85% sounds mechanical.
- **Music (chosen 2026-12-13):** Redline, the game's racing chiptune, expanded into a full
  trailer mix: the synth version, `synth3` (E minor, 156 BPM, 4/4, 52 bars, 83.5 s). It lives in
  the `Code430Game/music` repo with its tools, notes and a `.beats.json` listing every bar and beat
  time; the edit list places cuts on those beats. Style cycles use about 2:1:1 (gritty longer, then
  two equal cuts for dystopia and clean) as a guide, and every cut lands on a beat. A rock version
  exists as a demo; the human plans to redo its lead guitar and may swap it in later. The intro uses
  the game's own radio: a `radio_skip` action changes station and style together, and the last skip
  lands on Redline FM, whose chip version is the mix's opening four bars.

## Stills and comparisons
A scenario marks frames by name. The player saves a PNG at each mark for each style, and a
small script tiles them: three styles side by side, or this release beside the last. These
replace hand-taken screenshots in the README and release notes.

## The cut
`trailer/edit.json` lists the clips in order with in and out points, the transitions (cuts and
crossfades; style changes inside a shot are done live in the scene), the beat times, the text cards and the voice lines. `scripts/trailer.sh` renders what's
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
1. Voice: answered (Kokoro `am_michael` narrating, `bf_emma` on the product line; `voice/`).
2. Music: answered (Redline's trailer mix, `synth3`, from `Code430Game/music`; first-party, so
   no receipt is needed). The rock version may replace it once its guitar is redone.
3. The cast: answered (random every version, v0.5.0 included, always one male and one female,
   avoiding recent outfits, hair colours and skin tones; see "Cast per version").

## Releasing with the trailer
v0.5.0, whose main feature is The Bone, is held until the first trailer is ready and ships with
it, whatever `release-due.sh` says (the human, 2026-12-13). From then on every release
re-renders the trailer from the scenario files on the tagged build and attaches it, with the
stills, to the draft release before it is published, so the video moves with the game.
