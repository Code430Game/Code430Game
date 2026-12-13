# Change: Trailer scenarios: scripted scenes replayed in every style

**Status: approved 2026-12-13 (the human: "Let's approve it. We can always add updates of revisions later."); drafted 2026-12-12.** The human:
"instead of a repo photo, it would be good to get a trailer. I feel like we could script a couple
scenarios, replay them in different tones, and since we will be updating features replaying the
different scenarios will show progress in the video. We could reuse these scenarios to generate
static comparison images too. … we narrate a game framework to create your own open world stories
anywhere on the planet. … having that player represent the same person in each tone. … And then
hopefully doing this we could combine these elements into a splash screen update for the game."

## Why
The repository shows one screenshot, and the game's pitch is a framework: real maps of anywhere,
stories in packs, three styles. A still image can't show any of that. A trailer can, and if its
shots are scenarios the game replays, rather than footage captured once, the same files give:
- a trailer that is re-rendered each release, so it never goes stale;
- a side-by-side of one scene in clean, gritty and dystopia;
- a progress reel (the same shot in v0.4 and v0.6);
- comparison stills for the README and release notes, at the frames each scenario marks;
- the splash card, from the trailer's last shot.

Today screenshots come from about twenty one-off testbed flags (`--wanted=N`, `--officer=down`,
`--time=HH`, `--screenshot=path` …). Scenario files would gather those into one place.

## What Changes
- **Scenario files** (`trailer/scenarios/*.json`, schema in `docs/scenario-format/`): a map
  spot, seed, time and weather, which styles to render, actors to place (the player's character
  preset, officers, medics, gang members, a dog), a timeline of **directed actions** (walk to,
  drive a route, enter a car, shoot at, raise wanted level, set the style) and a **camera track**
  (keys, rails, follow and orbit). Actions are goals carried out by the game's own navigation and
  driving, not recorded stick input, so a scenario still plays after car handling changes.
- **Scenario player** (`game/scenes/scenario_player.tscn`): loads a scenario, plays it once per
  requested style, and quits. With Godot's **Movie Maker mode** (`--write-movie`, fixed 60 fps)
  every frame is rendered whatever the machine's speed, so the video is smooth on any Mac and the
  timing is the same on every run.
- **Stills:** a scenario marks frames (`"still": "street_tones"`); the player saves those as PNGs,
  and a script lays the per-style stills side by side as comparison images.
- **The cut** (`scripts/trailer.sh`): renders every scenario × style, then joins the clips with
  ffmpeg using an edit list (`trailer/edit.json`): cuts on the beats (style changes happen live in the scene), text cards, the voice and the
  end card. One command per release; the output and the stills go on the GitHub release.
  v0.5.0 (The Bone) waits for the first trailer and ships with it; every release after that
  re-renders it.
- **One shared mission in three styles:** two co-op players run the game's first mission, The Bone
  (`add-story-pack`), in gritty, then dystopia, then clean; one is busted by the police, the other makes it.
  The cast changes each version (`trailer/cast.json`). The storyboard is in `design.md`.
- **Voice and music:** an AI movie-trailer voice from a local text-to-speech model with a
  commercial-use licence, the game's radio in the intro, then Redline (the racing station's
  song) expanded into a full trailer mix, kept in the `Code430Game/music` repo; the cuts follow its beats.
- **Two versions:** the full trailer and a clean-only cut.
- **Splash from the end card:** the splash card gains an optional background frame from the
  trailer's last shot, behind the existing wordmark, credits and "Help us improve it".

## Not in this change
- The features some shots need: a dog (an animal model and behaviour), a bank interior, gang turf
  on the Ottawa map, the Ministry board and its graffiti (`update-dystopia-style`). Those shots
  are in the storyboard, marked as waiting; each joins the trailer when its feature lands.
- Paid voices or licensed music. Posting outside GitHub: the human will set up a YouTube channel.
- A clean-only lock for parents (start in clean with the setting locked): its own proposal later.

## Impact
- Affected specs: a new capability, `scenario-capture` (ADDED Scenario Files, ADDED Directed
  Actions, ADDED Styles per Scenario, ADDED Movie Rendering, ADDED Comparison Stills, ADDED Cast per Version,
  ADDED Trailer Cut, ADDED Clean Cut, ADDED Splash Background).
- Affected code: `game/scenes/scenario_player.*`, `game/core/scenario/` (loader, action runner,
  camera track), `docs/scenario-format/scenario.schema.v1.json`, `trailer/` (scenarios, cast, edit list, voice script), `scripts/trailer.sh`,
  `game/ui/splash/splash_card.gd` (optional background). The testbed's screenshot flags stay; new
  screenshots move to scenarios over time.
- Related: `add-story-pack` (its objective types, `go_to`, `enter_vehicle`, `follow`, are close to
  directed actions and could share a runner), `add-splash-screen`, `update-dystopia-style`.
