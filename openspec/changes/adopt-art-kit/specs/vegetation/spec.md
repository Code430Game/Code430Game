## ADDED Requirements

### Requirement: Kit Trees
Trees and bushes SHALL be drawn with kit models chosen per archetype, still as instanced meshes per chunk.

#### Scenario: A park
- **WHEN** the player walks through a park after the trees stage
- **THEN** its trees and bushes are kit models in the shared style

#### Scenario: Snow on the ground
- **WHEN** ground snow starts accumulating or finishes melting
- **THEN** loaded plant batches switch meshes in place and newly streamed batches use the current season

## MODIFIED Requirements

### Requirement: Instanced Trees And Bushes
The game SHALL draw trees and bushes as per-chunk instanced meshes with two LODs selected by the chunk's streaming tier, capped per chunk by the active preset in the pack's priority order, with trunk collision near roads in the near tier, and no city-wide instanced mesh.

#### Scenario: Deck cap
- **WHEN** a chunk holds more trees than the `deck` cap
- **THEN** the chunk shows the first cap trees in priority order and every tagged street tree is among them

#### Scenario: Tiers
- **WHEN** a chunk moves out of the near tier
- **THEN** it keeps only the impostor set until the chunk unloads

#### Scenario: Tree by the road
- **WHEN** the player's car hits a tree trunk beside a street
- **THEN** the car stops against it

#### Scenario: Both presets
- **WHEN** vegetation is rendered on the `deck` preset
- **THEN** canopies do not sway and each 64 m cell of a chunk draws at most one batch per selected kit model within the detail range, or one impostor batch per archetype beyond it; the plant caps stay per chunk
