## ADDED Requirements
### Requirement: Owned Weapons And Ammo
The player SHALL start with a configured loadout and own other weapons only once picked up or bought. Each owned gun SHALL keep a magazine, and the player SHALL keep a reserve per ammo type that every gun using that ammo shares; reloading SHALL draw from the reserve, and a gun with neither SHALL be dry. The HUD SHALL show the rounds in the gun and its ammo type's reserve under the weapon tile.

#### Scenario: Running dry
- **WHEN** the player fires a gun until its magazine and reserve are empty
- **THEN** it no longer fires until they pick up or buy ammo for it

#### Scenario: Two guns share one reserve
- **WHEN** the player owns two guns that use pistol rounds and picks up 30 pistol rounds
- **THEN** both guns reload from the same reserve, which grew by 30

### Requirement: Health And Armour
Health and armour pickups SHALL follow the tone: a first aid kit and a body armour vest in gritty, a ration pack and a shield cell in dystopia, and none in clean, where nothing takes damage. Health SHALL restore part of the player's health up to the maximum. Armour SHALL fill a second bar that takes damage before health and is emptied when the player is caught. A pickup that would give the player nothing SHALL stay in place.

#### Scenario: Armour takes the hit first
- **WHEN** a player with 30 armour and full health takes a 20 damage hit in gritty
- **THEN** their armour drops to 10 and their health stays full

#### Scenario: Full health leaves the kit
- **WHEN** a player at full health walks over a first aid kit
- **THEN** the kit stays where it is

#### Scenario: Dystopia
- **WHEN** the tone is dystopia
- **THEN** the health pickups are ration packs and the armour pickups are shield cells

#### Scenario: Clean
- **WHEN** the tone changes from gritty to clean
- **THEN** no health or armour pickup is shown

### Requirement: Pickups
Pickups SHALL be visible items in the world, taken by walking over them or with the interact button. A weapon, ammo, health or armour pickup SHALL give that item, and a weapon the player already owns SHALL add its ammo to that weapon's reserve up to a cap. Placed pickups SHALL come from pack data and respawn after their time.

#### Scenario: Ammo for a weapon already owned
- **WHEN** the player walks over a gun pickup while owning that gun
- **THEN** the gun's reserve grows by the pickup's ammo, up to the cap

### Requirement: Dropped Items
A downed police officer or gang member SHALL drop their weapon with some ammo, and sometimes health or cash, as pickups that despawn after a time.

#### Scenario: Taking a dropped gun
- **WHEN** the player downs a gang member carrying a gun and walks over the drop
- **THEN** the player owns that gun with the dropped ammo

### Requirement: Covert Gun Shops
A few vacant storefronts per district SHALL hide a gun shop behind a For Lease front, entered through a side or back door that opens only when the player is not wanted and no officer can see them. Inside, a dealer SHALL sell weapons, ammo and armour for cash. In tones without lethal weapons the shop SHALL sell that tone's non-lethal gear.

#### Scenario: Knocking while wanted
- **WHEN** a wanted player knocks at a covert shop's door
- **THEN** the door stays shut

#### Scenario: Buying ammo
- **WHEN** the player, not wanted and unseen, enters a covert shop and buys ammo for a gun they own
- **THEN** their cash goes down by the price and that gun's reserve goes up
