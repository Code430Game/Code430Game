## 1. Strikes
- [x] 1.1 A shared vehicle sensor (from `PedestrianBody`) for officer and gang member bodies on
      foot: closing speed above a configured minimum
- [x] 1.2 Gang members (`VehicleSensor` on `FactionBody`, `FactionManager.strike_member`): knocked down (thrown) in gritty and dystopia, tagged out in clean; a slow
      nudge staggers (wall-checked); the car bumped; the crew attacks; tests
- [x] 1.3 Officers: the same through the police outcomes (`PoliceManager.strike_officer`); an
      officer's stagger is wall-checked too (it pushed them into walls like the gang's, #290); tests
- [x] 1.4 Crimes when the player drives: `assault_officer` for an officer, `run_down` for a seen
      gang member; none for traffic or police cars; tests
- [x] 1.5 Co-op: the host decides, a guest's strike is forwarded; struck people can drop health.
      Officers are not shared in co-op at all yet (each peer runs its own police), so only gang
      strikes are forwarded; shared police is its own change
- [ ] 1.6 Screenshots in each tone; `scripts/ci-local.sh`; Deck build
- [ ] 1.7 **Stop: the human drives into a gang and a line of officers on the Deck in each tone**
