## ADDED Requirements

### Requirement: Storefronts From The Map
The importer SHALL place each mapped shop, food place and service business in the design's list in a bay of its building's street face (or, when no face is within 25 m of a road, the face nearest a road), store-width where the face has room; a shop more than 20 m inside its building (in a mall) SHALL take only a free bay, and SHALL NOT narrow the frontage. Each bay records its category, its chain's Wikidata id if it has one, and a seed, and SHALL NOT write real business names to the pack.

#### Scenario: A café mapped as a point
- **WHEN** a café is mapped as a point inside a building on Bank Street
- **THEN** the pack has a café bay on that building's Bank Street face, and the café's name appears nowhere in the pack

#### Scenario: More shops than bays
- **WHEN** a 12 m face has three mapped shops at its frontage (within 20 m of it)
- **THEN** each shop gets its own narrower bay, and the validation report lists the face

#### Scenario: A shop set back from the street
- **WHEN** a mapped shop is in a building whose nearest face is 40 m from any road
- **THEN** it gets a bay on that nearest face

#### Scenario: A mall
- **WHEN** a mall has more shops mapped more than 20 m inside it than free bays on its street faces
- **THEN** those inner shops fill the free bays without narrowing any, the rest get no sign, and shops at the frontage still each get a bay

#### Scenario: A long block
- **WHEN** a building's street face is 40 m long
- **THEN** it is split into bays between 6 and 10 m wide, each of which can hold its own store

### Requirement: Storefront Clusters
Bays with no mapped shop SHALL become stores only between mapped shops less than 60 m apart on the same side of the same street, or inside a mapped retail area. Apartments, terraces, other homes and buildings taken for houses SHALL NOT get filler. Other bays SHALL keep the building's own ground floor, and vacant shops SHALL show a "For Lease" sign.

#### Scenario: A gap in a shopping strip
- **WHEN** two mapped shops on the same side of Bank Street are 40 m apart
- **THEN** the bays between them get filler stores in the category of a nearby mapped shop

#### Scenario: Between neighbourhoods
- **WHEN** a building stands on a main street with no mapped shop within 60 m on that side and outside any retail area
- **THEN** it gets no storefront

### Requirement: Shop Signs
Each store SHALL show a sign with a brand chosen from its category: the chain's parody brand for a store of a matched chain; otherwise a chain parody, a set brand or a mad-lib name, picked by the bay's seed. The same map SHALL always show the same brand in the same bay.

#### Scenario: A chain's stores
- **WHEN** the map has several stores of a chain with a parody brand
- **THEN** every one of them shows that parody brand with the same sign style

#### Scenario: Loading the map twice
- **WHEN** the same pack is loaded twice, or re-exported from the same map data
- **THEN** every bay shows the same brand and sign both times

### Requirement: Sign Variety
Every sign's text and background, palette schemes and brand styles alike, SHALL have at least 4.5:1 contrast. Signs that are not in a brand's own style SHALL use a scheme from a palette, and SHALL NOT share a background colour with a neighbouring sign; text colours may repeat, since most are white or near-black. Brand styles SHALL stay fixed, so two neighbouring stores of the same chain look alike. Signs SHALL be lit at night.

#### Scenario: A row of independent shops
- **WHEN** the player looks along a row of stores with no chain
- **THEN** the signs differ in colour and form, the text reads against its background, and no palette sign shares a background colour with its neighbour
