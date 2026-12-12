## 1. The look, approved first
- [ ] 1.1 `style-guide.md`: the two halves, palette, lighting, signage, the satire's targets and lines
- [ ] 1.2 Mood board: 8–12 images from `brief.md` (FLUX on the second Mac) and Blender renders, in `screenshots/`
- [ ] 1.3 The human approves the style guide and mood board (or asks for changes)

## 2. Pictures on billboards
- [ ] 2.1 `ads.schema.v0.json`: optional `image` and `text_anchor` on a variant; pack-format README note
- [ ] 2.2 `suggestive` in `content-descriptors.v0.json`; mode maxima (clean none, gritty mild, dystopia strong); test
- [ ] 2.3 `billboards.gd`: a `Texture2DArray` of the session's pictures, per-panel layer in custom data, text at the anchor; tests (same seed same pictures; no picture leaks into gritty)
- [ ] 2.3a Defaced boards: an optional `graffiti` line on a variant, drawn in a spray style over the slogan; chosen more often in rough areas and on turf; test
- [ ] 2.4 Receipts: `receipts.v0.json` schema and a pack check that fails a picture without one; test

## 3. The pictures
- [ ] 3.1 `tools/ad_kit`: Blender recipe → textless 2:1 render (outfit, pose, lights, props, camera); README
- [ ] 3.2 FLUX batch on the second Mac from `brief.md` / `prompts.json`; outputs and receipts to an Art-Sources release
- [ ] 3.3 `packs/code430-ads`: 12–20 dystopia ads (pictures at 1024 × 512, slogans, descriptors, receipts); `LICENSE-ASSETS` credits
- [ ] 3.4 Screenshot of the Ottawa streets in dystopia with the new ads

## 4. Surveillance dressing
- [ ] 4.1 The eye on government and civic buildings (placement, dystopia only, hidden past 400 m); test
- [ ] 4.2 Iris tracking when wanted and in front within 120 m; test
- [ ] 4.3 Cameras on signalled-junction poles in dystopia; test

## 5. Check
- [ ] 5.1 Deck: dystopia frame time against `main` on the Ottawa route (`--holdout`), within the budget
