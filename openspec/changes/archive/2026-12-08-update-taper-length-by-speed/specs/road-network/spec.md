## ADDED Requirements

### Requirement: Speed-Based Road Tapers

The game SHALL use the wider edge's speed to set its taper length. The nominal length SHALL be 25 m at 50 km/h or below, including unknown speed, and 80 m at 100 km/h or above, with linear interpolation between them. The taper SHALL span at most half the trimmed edge length. The ribbon, markings, and traffic lanes SHALL use the same taper, and yielding traffic SHALL keep its front before the taper.

#### Scenario: Highway lane drop

- **WHEN** a 100 km/h edge at least 160 m long narrows into a continuing edge
- **THEN** its taper spans 80 m and the markings and traffic lanes follow the narrowing ribbon
