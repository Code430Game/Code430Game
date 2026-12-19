# Change: Window interiors: something to see through shop and upper-floor windows

**Status: proposed 2026-12-19.** The human, while reviewing adopt-art-kit 4.3's kit windows
(which showed flat grey by day and went dark at night): "I wonder if we use this opportunity to do
a couple lit windows we can reuse around the city for variety", then "we would eventually want
shop windows to do the same … a couple shop windows for types", and "do the shop windows and the
upper windows. Like … bad pixelated people eating in restaurant windows, etc." Posters over
windows are left out of this change.

## Why
Up close, a window is still a tinted pane with a procedural glow behind it. Streets read as
empty boxes: a restaurant shows nobody eating, and an apartment at night shows a lamp colour and
nothing in the room. A small set of low-resolution interior pictures, reused across the city and
chosen per window, would make shop streets and residential blocks feel lived in for a few
megabytes of texture and no extra draw calls.

## What Changes
- **Interior cards:** a small library of square, low-resolution pictures of rooms seen through a
  window, with no text in them:
  - **shop cards** per storefront category group, two or three variants each. Examples: diners at
    tables, a counter with a cook, stools at a bar, salon chairs, clothes racks, convenience
    shelves, a pharmacy counter, a bank's teller line;
  - **upper-floor cards** for homes and offices. Examples: a sofa and TV with someone on it, a
    kitchen, a bedroom behind curtains, a bare room, office cubicles, a meeting table.

  People in them are small, simple and deliberately low-detail.
- **The art is made locally with FLUX.1 [schnell]**, using the setup and review routine of the
  dystopia ad runs: a brief and `prompts.json` in this change, receipts per image, and every image
  reviewed against the rules (no lettering, adults only, no recognisable person, brand or logo).
  The images are downscaled to a chunky look and packed into one texture array with a receipt
  file.
- **The window shader shows them:** the kit window shader that adopt-art-kit 4.3 introduces
  samples a card behind the glass, with a cheap depth offset so the room shifts with the view.
  The card is chosen per window from the instance custom data: shop windows by their storefront's
  category, upper windows by the facade style's room mix. The lit-window looks of 4.3 (lamp,
  curtains, blinds, TV, office) become how a card is lit at night; dark windows show the card
  dimly or not at all. By day cards are visible behind the glass tint.
- **Far windows match:** beyond the kit range, the facade shader uses each card's average colour
  for the same window, so lit windows keep their colour at the switch.
- **Tone modes:** the base cards suit every mode. A mode may swap a category's cards through data
  (for example, dystopia offices with surveillance screens); missing variants fall back to the
  base cards. A card that shows anything rated (a bar's drinks, say) carries descriptors and is
  never shown in a mode that disallows them.

## Impact
- Affected specs: map-buildings (window interiors), content-modes (window card variants).
- Affected code: the kit window shader and `facade.gdshader` from adopt-art-kit 4.3,
  `FacadeTiler` (custom data per window), the storefront category lookup, a new
  `tools/window_kit` (downscale, pack, average colours, receipts), new assets under
  `game/assets/buildings/windows/` with sources and receipts under `art/flux/window-interiors/`.
- **Depends on adopt-art-kit 4.3** (kit facades, the window shader with per-window custom data and
  the lit-window looks). Implementation starts after 4.3 merges. The image run can start as soon
  as this proposal is approved.
- **Performance:** one texture array (about 48 cards at 256 px, under 4 MB compressed), one extra
  texture sample per window pixel, and no new draw calls. Each rendering feature states its
  behaviour in both presets: on `deck`, cards are drawn to 60 m with the depth offset off; on
  `high`, to the full kit range with the offset on.
- **Co-op:** purely visual and derived from pack data and seeds, so every peer sees the same
  windows with nothing to replicate.
