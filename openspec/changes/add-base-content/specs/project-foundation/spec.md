## ADDED Requirements

### Requirement: Built-in Base Content
The game SHALL ship a built-in base pack (`code430.base`) whose content is always loaded, below every installed pack. The content registry SHALL keep one item per id, preferring the active map, then its districts, then other enabled packs, then the base pack. A pack content entry marked `"base": "replace"` SHALL replace the base pack's items of that type.

#### Scenario: A map with no ads
- **WHEN** a map pack that ships no `ads.v0.json` is played
- **THEN** its billboards show the base pack's ads in the current tone mode

#### Scenario: A pack overrides one base ad
- **WHEN** an enabled pack ships an ad with the same id as a base ad
- **THEN** billboards show the pack's ad in its place, and the other base ads still appear

#### Scenario: A map replaces the base ads
- **WHEN** the active map's `ads` content entry is marked `"base": "replace"`
- **THEN** billboards show only that map's ads and the other packs' ads, never the base pack's
