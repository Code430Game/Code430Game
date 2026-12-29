## ADDED Requirements

### Requirement: Bundled And Library Packs
Each locked pack SHALL be marked bundled or library; game builds SHALL contain only bundled packs and a list of the library ones, and CI SHALL still fetch and test every locked pack.

#### Scenario: A personal map stays out of the build
- **WHEN** Rive-Nord is locked with `bundle: false` and the game is packaged
- **THEN** the build has no Rive-Nord folder, and the Library lists Rive-Nord with its version and size

#### Scenario: A bundled pack can't need a library one
- **WHEN** a bundled pack depends on a pack locked as library
- **THEN** the lock check fails and names both packs

### Requirement: Cities And Districts
The Packs list and the Library SHALL show a city's district packs as sub-rows of one city row, grouped by the districts' `map.city` or, without one, by a shared origin and grid, and SHALL let the player install or update a whole city at once.

#### Scenario: Ottawa in the menu
- **WHEN** the player opens the Packs tab with Ottawa's three districts installed
- **THEN** one Ottawa row shows with its district count, and expanding it lists Centretown, the Glebe and Hintonburg as smaller rows

#### Scenario: Playing a city
- **WHEN** the player presses A twice on a city that is not in play
- **THEN** the game restarts there with every district of the city that is turned on

#### Scenario: Turning a district off
- **WHEN** the player turns a district off
- **THEN** the city loads without it from the next load on, starting in a district still on, and the last district on can't be turned off

#### Scenario: Installing a whole city
- **WHEN** the player installs a city row from the Library
- **THEN** every district of that city is downloaded and installed

### Requirement: The Pack Library
The Packs tab SHALL offer a Library page listing installed packs, the packs this build lists, and, on request and when online, packs found on GitHub by their topics, each with its version, size and source, with found packs marked as not reviewed.

#### Scenario: Browsing offline
- **WHEN** the player opens the Library with no network
- **THEN** installed and listed packs show, listed ones say a download needs a connection, and nothing else is attempted

#### Scenario: Finding a community pack
- **WHEN** the player chooses Find more while online
- **THEN** releases of repositories carrying a Code 430 pack topic appear as rows marked "not reviewed"

### Requirement: Installing A Pack
The game SHALL install a pack only after its download matches the expected sha256, every entry of its zip passes the path and file-type rules, and the loader's manifest and data-only checks pass, and it SHALL move the pack into the user pack folder in one step so a failure leaves nothing behind.

#### Scenario: Installing a listed map
- **WHEN** the player installs Rive-Nord from the Library
- **THEN** it downloads with progress, appears installed, and can be chosen as the map

#### Scenario: A tampered download
- **WHEN** a downloaded zip doesn't match its expected sha256
- **THEN** nothing is installed and the reason is shown

#### Scenario: A path escape in a zip
- **WHEN** a zip holds an entry like `../../autoload.gd` or an absolute path
- **THEN** the whole pack is refused and nothing is written outside the staging folder

### Requirement: Updating And Removing Packs
An installed pack with a newer catalog version SHALL show an update the player starts, which keeps the old version until the new one loads; removing SHALL be refused for bundled packs and the map in play.

#### Scenario: A failed update
- **WHEN** an update's new version fails its checks
- **THEN** the old version stays installed and enabled

#### Scenario: Removing the map in play
- **WHEN** the player tries to remove the map they are driving on
- **THEN** it is refused with the reason

### Requirement: Custom Packs
A player SHALL be able to add their own pack by opening the user pack folder (or seeing its path on the Deck), by installing a pack zip or folder from a file on desktop, and by rescanning, with the same checks as a download.

#### Scenario: A pack made by hand
- **WHEN** a player zips their pack with `pack_tools zip` and installs the file from the Packs tab
- **THEN** it appears in the Library as installed, after the same checks as a download

### Requirement: What The Game May Fetch
The game SHALL use the network only when the player acts on the Library page, only to GitHub's API and release download hosts, sending no player data and a generic user agent, and a setting SHALL turn it off entirely.

#### Scenario: Starting the game
- **WHEN** the game starts and the player never opens the Library
- **THEN** it makes no network request

#### Scenario: Online off
- **WHEN** Library: online is off
- **THEN** Find more and Add from GitHub are hidden and no request is made
