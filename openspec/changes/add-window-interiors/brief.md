# Brief: window interior cards with FLUX.1 [schnell]

For a Claude Code session on this Mac (Apple Silicon, 24 GB), which already has mflux and the
schnell weights from the dystopia ad runs. Generate the cards listed in `prompts.json` (next to
this file), check them, and hand them back with receipts. **Wait for the human's approval of this
proposal before generating.** Nothing here spends money or uses a paid service.

## Rules (stop and ask the human if any can't be met)
1. **Model: FLUX.1 [schnell] only** (`black-forest-labs/FLUX.1-schnell`, Apache 2.0). Never [dev]
   or [pro], or any model with a non-commercial licence.
2. **Tool: `mflux`**, as installed (`uv tool list` gives its version for the receipts). Check
   `mflux-generate --help` before the first run.
3. **No lettering at all.** Discard any image with letters, numbers, menus, price boards, screens
   showing text, signage or logos, even gibberish. This was the main reason images failed in the
   ad runs.
4. **Adults only**, small in frame and doing ordinary things. Discard anything sexual, violent or
   gory, and anyone who could read as under 18.
5. **No real people, brands, logos or landmarks**, and nothing that copies another game or film.
6. **The room only:** discard images that draw a window frame, glass, curtains in front of the
   camera (except `win.home.bedroom_curtains`) or a strong reflection. The game supplies the frame.
7. Work in one folder; install nothing system-wide.

## Generate
Write into `/Volumes/downloads/code430-window-cards-v1/` (the NAS, beside the ad runs); if it is
not mounted, use `~/code430-window-cards-v1/` and copy it there at the end. Close Docker and other
heavy apps first: mflux takes most of the 24 GB.

For each entry: seeds `first_seed` + 0..3, 1024 × 1024, 4 steps, 8-bit, `--low-ram`:
```sh
mflux-generate --model schnell --steps 4 -q 8 --low-ram --width 1024 --height 1024 \
  --seed <seed> --prompt "<style_prefix> <prompt>, <people_suffix or 'no people'> <style_suffix>" \
  --output out/<id>/<id>-<seed>.png
```
Load the model once per entry (several seeds per call where mflux allows it), as in the v2 run's
`generate.py` (in `~/code430-ads/`); reuse that script with this file's fields.

Write one line per image to `out/receipts.jsonl`, in the ad runs' format: file, id, group,
source `flux-schnell`, model, mflux version, quantize, steps, width, height, seed, the full prompt,
the date, licence ("Apache-2.0 (model); outputs ours"), `low_ram: true`, `kept`, and
`reject_reason`.

## Check
Look at every image at full size, and zoom into anything that might be lettering (menus, screens,
shelf labels, boxes) and into every person. Mark `kept: false` with a reason for anything that
breaks a rule. For an entry with no keeper, run 4 more seeds; if that fails too, simplify the
prompt (fewer objects, nothing on the walls), record the change in the receipt, and try once more.

## Hand back
1. `contact-sheet.jpg`: every kept image, labelled, at three looks: nearest-neighbour reduced to
   64, 96 and 128 px and scaled back to 256 px. The human picks the look from this sheet.
2. `code430-window-cards-v1.zip`: all of `out/` with `receipts.jsonl`.
3. `HANDOFF.md`: kept per entry, entries with no keeper and why, near-misses, timing.
4. Post nothing. Tell the human where the folder is.
