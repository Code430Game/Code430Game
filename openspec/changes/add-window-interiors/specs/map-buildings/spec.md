## ADDED Requirements

### Requirement: Window Interiors
Kit windows SHALL show a low-resolution picture of a room behind the glass, chosen per window from a shared library of interior cards: shop windows by their storefront's category group, upper-floor windows by the facade style's room mix. The choice SHALL be deterministic from the building's seed, the floor and the bay, and SHALL add no draw calls. Card pictures SHALL contain no lettering and no recognisable person, brand or logo, and each SHALL have a receipt.

#### Scenario: A restaurant window
- **WHEN** the player looks into the ground-floor window of a storefront whose category is `restaurant`
- **THEN** the window shows an eating card (for example diners at tables) behind the glass

#### Scenario: An apartment at night
- **WHEN** it is night and the player looks at an apartment block up close
- **THEN** lit windows show home cards lit by their lit look, and dark windows do not glow

#### Scenario: The same window twice
- **WHEN** a chunk is unloaded and built again
- **THEN** every window shows the same card as before

#### Scenario: Near and far agree
- **WHEN** the player backs away past the kit range
- **THEN** each lit window keeps the colour of its card (the card's average colour) in the far facade

#### Scenario: An unknown category
- **WHEN** a storefront's category has no card group
- **THEN** its windows show a card from the fallback shop group and nothing fails

### Requirement: Window Interiors In Both Presets
Window interiors SHALL be drawn in both graphics presets: on `deck` to 60 m with no depth offset, and on `high` to the full kit range with a view-dependent depth offset. Beyond those distances the window falls back to the card's average colour.

#### Scenario: Deck preset
- **WHEN** the `deck` preset is active and a window is 80 m away
- **THEN** the window shows its card's average colour, not the picture
