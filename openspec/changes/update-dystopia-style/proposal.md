# Change: The dystopia style: Orwell in the streets, Huxley on the billboards

**Status: proposed 2026-12-11 (human: "It was originally based off of cyberpunk, but dystopian
doesn't overly catch. However, I am trying to think now of how to combine cyberpunk with say…
1984. A red neon eye on government buildings sounds interesting. And ultrasexualized ads?"; then
"I like your idea of leaning in and doing both. The surveilance state for sure has cameras on the
light poles!"; on the art: "The cheapest option uses our own characters … Best idea yet", with
FLUX on a second Mac for photo-style images.)**

## Why
`dystopia` today is "gritty plus cyberpunk-only content": a few ad variants with implant jokes and
rainier weather. It has no look of its own. The idea that gives it one is two halves of the same
machine: **the state watches you** (1984: a red neon eye on government buildings, cameras on the
light poles, propaganda), and **corporations keep everyone docile by selling desire** (cyberpunk
and *Brave New World*: sexualized, everything-for-sale ads for implants, companions, designer drugs
and subscriptions). Billboards only show text on a coloured panel now, so the ads can't carry
that look until they can show pictures.

## What Changes
- **A style guide first** (`style-guide.md` in this change): the two halves, the palette (black and
  deep blue, government red, corporate pink and cyan), lighting, signage, what the ads satirise and
  the lines they don't cross. A mood board of generated images goes with it. The human approves the
  look before the game work starts.
- **Pictures on billboards.** An ad variant may name an image. The game draws the variant's text
  over it, so one picture can carry different slogans and no lettering comes from an image model.
  Text-only ads keep working.
- **A first-party ad pack, `code430-ads`**, with the dystopia ads: implant clinics, companion
  services, designer drugs, subscription medicine, citizen-score credit, and Ministry propaganda
  ("THE EYE PROTECTS"). Each ad has a picture and a slogan, and every picture carries a receipt.
- **Defaced Ministry boards:** some Ministry ads carry a graffiti layer that finishes the
  slogan ("OBEDIENCE IS FREEDOM" + *with extra steps*), drawn as a second text line in a spray
  style over the picture, more often in rough areas and on gang turf.
- **Two ways to make the pictures, both free and licence-clean:**
  - **Our own characters, rendered in Blender** (`tools/ad_kit`): Quaternius people (CC0) posed
    and lit in neon. This matches the game's look exactly. Two tests are in `screenshots/`.
  - **FLUX.1 [schnell] run locally** (Apache 2.0) on a separate Mac, for photo-style ads and the
    mood board, following `brief.md` and `prompts.json` in this change.
- **A new content descriptor, `suggestive`**, for sexualized imagery and copy that is never
  explicit: `clean` none, `gritty` mild, `dystopia` strong. The dystopia ads use it, so they never
  appear in the other styles. That's guaranteed by the variant rules, and the descriptor makes it
  explicit.
- **The red eye.** Government and civic buildings (OSM `government`, `civic`, `public`, town halls)
  get a red neon eye on the street side in `dystopia`. When the player has a wanted level and is
  within sight, the iris turns to follow them.
- **Cameras on the light poles** at junctions in `dystopia`, as street dressing. In this change
  they're part of the look; making them witnesses is the follow-up below.

## Not in this change (follow-ups, each its own proposal)
- **Surveillance as a mechanic** (`add-street-cameras`): pole cameras witness crimes like a walker
  does, a citizen score replaces the stars in `dystopia`, and police drones replace the helicopter.
- **Subscription medics** (`add-subscription-medics`): in `dystopia` the ambulance is a private
  hovercraft with two armed medics who only save subscribers. Around their patient they hold a
  temporary turf that moves with them, reusing the gang turf rules. Our own brand; nothing taken
  from any existing game's medics.
- Posters at bus shelters and on walls (portrait art); animated or video billboards.
- A player-facing name for the style other than "Dystopia".

## Impact
- Affected specs: content-modes (MODIFIED Tone-Aware Billboards; ADDED Suggestive Descriptor,
  ADDED Ad Image Receipts), street-dressing (ADDED The Watching Eye, ADDED Street Cameras).
- Affected code: `docs/pack-format/ads.schema.v0.json` (an optional `image` on a variant, additive),
  `game/core/content/content-descriptors.v0.json` and the three mode files, `billboards.gd` (an
  image layer), a new `packs/code430-ads/`, `tools/ad_kit/` (Blender renders), a receipts check
  in CI, dressing for the eye and the cameras.
- Art: the source renders, `.blend` files and FLUX outputs go in a release of
  `Code430Packs/Art-Sources`; only the finished, downsized pictures ship in the game repo.
