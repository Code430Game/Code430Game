## ADDED Requirements

### Requirement: Window Card Variants By Mode
Window interior cards SHALL follow the content modes: a mode MAY replace a card group's cards through data, a card that shows rated content SHALL carry content descriptors, and a card whose descriptors the active mode disallows SHALL never be shown; the group's base cards are used instead.

#### Scenario: A mode with its own office cards
- **WHEN** the active mode lists replacement cards for the office group
- **THEN** office windows pick from those cards, and other groups keep the base cards

#### Scenario: A rated card in a lower mode
- **WHEN** a card carries a descriptor the active mode does not allow
- **THEN** no window shows that card, and its group's other cards fill in
