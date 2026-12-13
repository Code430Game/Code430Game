# Brief: dystopia ad pictures and mood board with FLUX.1 [schnell]

For a Claude Code session on a Mac with Apple Silicon and **at least 24 GB of memory**. You will
install a local image model, generate the pictures listed in `prompts.json` (next to this file),
check them, and hand them back with receipts. Read `style-guide.md` first: it is the look and the
rules. Nothing here spends money or uses a paid service.

## Rules (stop and ask the human if any can't be met)
1. **Model: FLUX.1 [schnell] only** (`black-forest-labs/FLUX.1-schnell`, Apache 2.0, outputs usable
   commercially). Never FLUX.1 [dev] or [pro], or any model with a non-commercial licence.
   If Hugging Face asks for a login or a licence acceptance, stop and ask the human.
2. **Tool: `mflux`** (MIT), installed with `uv tool install mflux` (or `pipx install mflux`).
   Run `mflux-generate --help` and use the flags it lists; the ones below may have changed.
3. **No text in the pictures.** Discard any image with letters, numbers, logos or signage text,
   even gibberish. Prompts already ask for none; schnell sometimes adds it anyway.
4. **Adults only; suggestive, never explicit.** Discard anything with nudity, anything sexual
   beyond a pose and clothing, and anyone who could read as under 18.
5. **No real people, brands, logos or landmarks**, and nothing that copies another game or film.
   Discard images with a recognisable face, logo or trademark.
6. Keep everything inside one working folder; don't install anything else system-wide.

## Setup
The files are in the public repo, `openspec/changes/update-dystopia-style/` (on `main` once the
proposal merges, or on the branch `change/update-dystopia-style` until then):
```sh
gh repo clone Code430Game/Code430Game ~/Code430Game -- --depth 1 --branch change/update-dystopia-style  # or main
uv tool install mflux            # or: pipx install mflux
mkdir -p ~/code430-ads && cd ~/code430-ads
cp ~/Code430Game/openspec/changes/update-dystopia-style/{prompts.json,style-guide.md} .
```
The first run downloads the model (several GB) into the Hugging Face cache.

## Generate
For each entry in `prompts.json`, make `seeds` images (default 4), 1536 × 768 (2:1; the game
downsizes to 1024 × 512), 4 steps, 8-bit:
```sh
mflux-generate --model schnell --steps 4 -q 8 --width 1536 --height 768 \
  --seed <seed> --prompt "<style_prefix> <prompt> <style_suffix>" \
  --output out/<id>/<id>-<seed>.png
```
On a Mac with 24 GB or less, add `--low-ram` (v1 peaked at 26.5 GB without it) and record
`"low_ram": true` in the receipt.
Close other apps first (other Claude sessions, browsers, Docker): during v1 the Mac had only
2–3 GB free, so the run swapped to disk and took most of a night.
Use seeds 1001, 1002, … per entry so a picture can be remade. `style_prefix` and `style_suffix`
come from the top of `prompts.json`; replace `{band}` in the suffix with the entry's `band`
(`bottom`, `left`, `right`), where the game will put the slogan. Mood-board entries (`"kind": "mood"`) use the same command.

Write one line per image to `out/receipts.jsonl`:
```json
{"file": "out/ad.bliss/ad.bliss-1001.png", "id": "ad.bliss", "source": "flux-schnell",
 "model": "black-forest-labs/FLUX.1-schnell", "mflux_version": "<mflux --version>",
 "quantize": 8, "steps": 4, "width": 1536, "height": 768, "seed": 1001,
 "prompt": "<the full prompt sent>", "date": "<YYYY-MM-DD>", "licence": "Apache-2.0 (model); outputs ours",
 "kept": true, "reject_reason": null}
```

## Check
Look at every image. Mark `kept: false` with a reason for anything breaking the rules above, or
that doesn't fit the style guide (wrong palette, daylight, cluttered, no clear band for the slogan).
Aim for at least one kept image per entry; if an entry gets none in 4 seeds, try 4 more, then move on
and note it.

## Lessons from v1 (2026-12-12)
- schnell writes gibberish on every sign, billboard and fuselage it draws. Scenes with signs in
  them (the street mood boards) got no keepers in 8 seeds; close-ups of people and objects did.
  Prefer framings without signs; three near-misses only needed one patch of lettering painted out.
- "adults only" in the suffix was sometimes drawn in as text; the suffix no longer says it (the
  rules above still apply).
- Medic scenes came out as helicopters with a red cross, a protected emblem: reject those.
- v1 kept 13 of 112 (Art-Sources release `ad-sources-flux-v1`).

## If the run stops or fails
Write `HANDOFF-ERROR.md` into this folder straight away: what failed, the last lines of the log,
how many images exist, and what you need from the human. Do this for any stop you can't fix
yourself (an error, a licence prompt, the disk full, memory pressure turning red), so the session
watching this folder knows within minutes instead of finding an idle run an hour later.
Keep `run.log` appending one line per image, so a stall is visible from the image count too.

## Hand back
1. Make `contact-sheet.jpg`: every kept image small, labelled with its file name.
2. Zip `out/` (kept and rejected, with `receipts.jsonl`) as `code430-ad-sources-flux-v1.zip`.
3. If `gh` is logged in with access to `Code430Packs/Art-Sources`, publish it there:
   `gh release create ad-sources-flux-v1 code430-ad-sources-flux-v1.zip contact-sheet.jpg -R Code430Packs/Art-Sources --title "Dystopia ad sources (FLUX.1 schnell) v1" --notes "Generated per openspec/changes/update-dystopia-style/brief.md; receipts inside."`
   Otherwise, tell the human where the zip is so they can move it.
4. Report: how many kept per entry, anything skipped and why, total time.
