# Design: update-suburb-streets

## The three concepts
| | A Parkway Circuit | B Three Half-Moons | C Old Crossroads |
|---|---|---|---|
| Idea | one 4.7 km loop, crescents off it | arcs round stations and riverfront | two old roads, areas by era |
| For | best single drive | boldest shape, no dead ends | areas look different; best jump |
| Against | areas alike; there is a lap already | arcs look alike from a car | longest straight-on run 2.1 km |

C was chosen by the human.

## Decisions
- **Headroom.** Every suburban street that passes under the highway does so where the deck stands
  6.4 m above the ground, as River Road does today.
- **Middle bridge at Tenth Street.** It is the only downtown street that already passes the city
  ramps on its way to the river, so nothing has to go under or over a ramp. It bends about 40 m west
  to meet Cross Boulevard.
- **New way ids.** Tests hardcode a few way ids. Downtown keeps its ids (its ways are generated
  first); tests naming suburban ways change to look streets up by name.

## Risks
- The railway bridge's ramps run beside the tracks, so its level deck has a tight bend (17 to 20 m
  radius) at each end. The first drive decides whether it needs to move.
- Curved streets give curved rows of houses; `update-yard-lots` fans their side lines. Its counts in
  the validation report show how many houses fell back to an irregular yard.
- The riverside path passes close to where three road bridges come down. Where there is no headroom
  it gets a crosswalk.
- The plan is checked on paper only. The first import may move junctions by a few metres.
- One PR is large. Streets (1), dressing (2) and the gang (3) are separate PRs if it grows too big.
