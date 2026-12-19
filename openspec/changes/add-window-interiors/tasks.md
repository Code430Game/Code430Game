## 0. Approval
- [ ] 0.1 The human approves this proposal and the card list in `prompts.json` (the list of rooms, not each prompt)

## 1. The pictures (can start once approved; does not wait for adopt-art-kit 4.3)
- [ ] 1.1 FLUX run from `brief.md` on this Mac, written to the NAS (`/Volumes/downloads/code430-window-cards-v1/`): 4 seeds per card, retry seeds for cards with no keeper, receipts
- [ ] 1.2 Review every image against the brief's rules; contact sheet at three chunkiness levels (64, 96, 128 px before upscaling)
- [ ] 1.3 The human picks the keepers and the chunkiness from the contact sheet

## 2. Packing
- [ ] 2.1 `tools/window_kit`: downscale, pack, average colours, `window_cards.json` (layer, group, colour, receipt, descriptors, mode replacements); fails on a missing receipt; deterministic; pytest with golden output on three fixture images
- [ ] 2.2 Cards and receipts into the repo (`game/assets/buildings/windows/`, sources and receipts in `art/flux/window-interiors/` with `SOURCE.md`); size check under 4 MB

## 3. In game (after adopt-art-kit 4.3 merges)
- [ ] 3.1 Card index in the window custom data: shop windows by storefront category group, upper windows by style room mix; tests (same seed same card, unknown category falls back)
- [ ] 3.2 Kit window shader samples the card (depth offset on `high` only), lit by the 4.3 night looks, dimmed dark windows by day; preset distances in `presets.json`; test the preset values
- [ ] 3.3 `facade.gdshader` uses the card's average colour through the shared choice function; test both shaders include it
- [ ] 3.4 Mode replacements and descriptors honoured; test that a disallowed card never shows
- [ ] 3.5 Screenshots: a shop street by day and night and an apartment block at night, on the proving ground and on Bank Street (`screenshots/`)
- [ ] 3.6 Deck: frame time against `main` on the proving-ground lap and in Centretown, within the budget
