## ADDED Requirements
### Requirement: Gang Members Struck By A Vehicle
A vehicle closing on a gang member on foot faster than a configured strike speed SHALL strike them as it strikes a pedestrian, with the tone's gang outcome: knocked down and thrown in gritty and dystopia, tagged out and never thrown in clean. A slower nudge SHALL only stagger them, and the stagger SHALL stop at walls and vehicles. The vehicle SHALL be bumped back. When the player drives, a strike SHALL count as an attack on the crew, and, where a walker or officer sees it, as the crime `run_down`.

#### Scenario: Driving into a gang in gritty
- **WHEN** the player drives at 40 km/h into a gang member in gritty
- **THEN** the member is thrown as a ragdoll, leaves the fight, the car is bumped back and the crew attacks

#### Scenario: Clean
- **WHEN** the player drives into a gang member in clean faster than the strike speed
- **THEN** the member is tagged out, sitting with hands up, and is never thrown

#### Scenario: A slow nudge
- **WHEN** a car rolls into a gang member slower than the strike speed, with a wall just behind them
- **THEN** the member staggers aside, stops short of the wall and is not knocked down

#### Scenario: A witnessed strike
- **WHEN** the player strikes a gang member in gritty with a walker in sight of it
- **THEN** the wanted level rises for `run_down`

### Requirement: Strikes In Co-op
In co-op the host SHALL decide every vehicle strike on a gang member: a guest's strike SHALL be forwarded to the host, which applies the outcome, every peer SHALL see the host's result, and the host SHALL answer the guest so the guest's car is bumped and the guest's own police count a run-down. Officers are not shared between peers yet (each peer runs its own police, add-coop-multiplayer 6.1), so each peer SHALL decide strikes on its own officers until they are.

#### Scenario: A guest drives into a gang member
- **WHEN** a guest drives into a gang member at 40 km/h in gritty
- **THEN** the host knocks the member down, every peer sees them thrown and out of the fight, and the guest's car is bumped back
