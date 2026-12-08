## ADDED Requirements
### Requirement: Owned Weapons And Ammo
The player SHALL start with a configured loadout and own other weapons only once picked up or bought. Each owned weapon SHALL keep a magazine and a reserve; reloading SHALL draw from the reserve, and a weapon with neither SHALL be dry.

#### Scenario: Running dry
- **WHEN** the player fires a gun until its magazine and reserve are empty
- **THEN** it no longer fires until they pick up or buy ammo for it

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
