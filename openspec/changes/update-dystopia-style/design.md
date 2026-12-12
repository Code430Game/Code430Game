# Design: the dystopia style

## Pictures on billboards
- **Format.** Billboard panels are 6 × 3 m, so ad art is **2:1 landscape**. Pictures ship at
  1024 × 512 (enough at billboard distances; the Deck is the budget). Sources are kept at 2048 ×
  1024 or larger in Art-Sources.
- **One draw for all boards.** The panels are a MultiMesh today. Pictures go in one
  `Texture2DArray` (one layer per picture used in the session), and each panel instance's custom
  data picks its layer. That keeps one material and one draw call. A text-only ad uses its colour
  as now (layer −1).
- **Budget.** At most 24 pictures loaded per session (about 12 MB of compressed video memory with
  mipmaps). The pool is chosen deterministically from the seed, like the ads themselves.
- **Text.** The existing `Label3D` draws the variant's text. A variant may set `text_anchor`
  (`top`, `bottom`, `left`, `right`; default `bottom`) so the slogan sits in the space the picture
  leaves free. Art is made with that space empty: "no text in the image" is a hard rule for both
  pipelines, because image models misspell lettering and because this lets one picture carry
  several slogans.
- **Graffiti.** A variant may carry `graffiti` (a short line) drawn as a second `Label3D` in a
  spray-paint font, tilted, over the slogan. A board picks the defaced form deterministically
  from its id and seed, with a higher chance on gang turf (the turf data) and in areas the map
  marks as rough; the plain form otherwise.
- **Schema.** `image` (a path inside the pack) and `text_anchor` are optional additions to
  `ads.schema.v0.json`. Every existing ad file stays valid; a pack using them needs this game
  version or later, noted in the pack-format README.

## The `suggestive` descriptor
Sexualized imagery and copy, never explicit, never nudity: poses, clothing, innuendo and the
"sex sells anything" joke. Levels: `clean` none, `gritty` mild (the GTA-era lingerie billboard),
`dystopia` strong (the ad that is mostly a body with a product somewhere). It is additive to the
closed descriptor list, with a migration note in `docs/pack-format/README.md`. All characters in
ads are adults; the content policy's lines (no minors, no real people) apply as everywhere.

## Making the pictures
- **Blender (`tools/ad_kit`)**: a script Blender runs headless with a recipe: which Quaternius
  outfit, a pose (bone aims, as the test renders used), lights (key, rim, fill colours), props
  (neon ring, eye), camera. It renders the picture without text. The tests in `screenshots/` have
  text baked in only to show the idea, and are portrait; the real ones are landscape and textless.
- **FLUX.1 [schnell]**: on another Mac with at least 24 GB, through `mflux` (MIT), 4 steps, 8-bit
  quantized. A separate Claude session follows `brief.md`. Apache 2.0 lets us use the outputs
  commercially; FLUX.1 [dev] is non-commercial and is not used.
- **Receipts.** Every shipped picture has an entry in `packs/code430-ads/receipts.v0.json`: id,
  source (`blender` or `flux-schnell`), model and version or the `.blend` and recipe, prompt, seed,
  date, licence, and the Art-Sources release holding the source. CI fails a picture without one.

## The eye
- Buildings of kind `government`, `civic`, `public` or `townhall` (and `office` with a government
  tag, once the importer carries it) get one eye on the facade wall that faces the nearest road,
  centred, at about two-thirds of the height, sized to the wall (1.5–4 m wide).
- It is an emissive quad (outline and iris as separate layers) drawn in `dystopia` only. In
  Ottawa's current packs that is about 30 buildings; eyes beyond 400 m are hidden.
- **Tracking:** with a wanted level and the player within 120 m and in front of the wall, the iris
  offsets toward the player's projected position (at most a third of the eye's width), easing
  over 0.3 s. Otherwise it drifts slowly. It is a cue, not a witness, in this change.

## Cameras
A small camera body with a red status light on light poles at signalled junctions, in `dystopia`
only, one per junction corner that has a pole. It shares a MultiMesh like other dressing.
Witnessing comes with `add-street-cameras`.
