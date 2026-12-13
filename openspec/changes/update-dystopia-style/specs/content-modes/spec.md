## MODIFIED Requirements
### Requirement: Tone-Aware Billboards
Billboards SHALL display ads from the active packs' ad pool using variant selection, chosen deterministically per billboard id and session seed. A variant MAY name a picture, which the billboard SHALL show behind the variant's text; a variant without a picture SHALL show its text on its colour.

#### Scenario: Same seed, same ads
- **WHEN** the same map pack and session seed are loaded twice in the same mode
- **THEN** every billboard shows the same ad both times

#### Scenario: A picture ad in dystopia
- **WHEN** the mode is `dystopia` and a board's ad has a `dystopia` variant with an image
- **THEN** the board shows that picture with the variant's slogan drawn over it at its anchor

#### Scenario: The same ad in gritty
- **WHEN** the mode is `gritty` and that ad has only a text fallback besides the `dystopia` variant
- **THEN** the board shows the fallback's text on its colour and never the dystopia picture

## ADDED Requirements
### Requirement: Suggestive Descriptor
The content descriptors SHALL include `suggestive`, for sexualized imagery and copy that is never explicit, allowed at `none` in `clean`, `mild` in `gritty` and `strong` in `dystopia`.

#### Scenario: A strong suggestive ad in gritty
- **WHEN** an ad variant tagged `suggestive: strong` is the only variant that would apply in `gritty`
- **THEN** it is not shown, and the board falls back as for any content above the mode's maximum

### Requirement: Ad Image Receipts
Every picture shipped in an ad pack SHALL have a receipt naming its source, licence and how it was made, and the pack check SHALL fail a pack with a picture that has none.

#### Scenario: A picture without a receipt
- **WHEN** `packs/code430-ads` contains `images/ad.bliss.webp` and `receipts.v0.json` has no entry for it
- **THEN** the pack check fails, naming the picture
