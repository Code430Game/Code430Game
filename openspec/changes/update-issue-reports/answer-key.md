# Answer key: the last 39 in-game reports

The area each report really belongs to, under the new list (task 0.1), worked out from the fix
that closed it, a maintainer's note on it, its summary card or its screenshot. "Filed" is what
the player picked; "AI" is the summary card's suggestion where it differed (blank: it agreed or
there was no card). Skimmed by the human 2026-12-09 (274 confirmed; 289 moved to combat; 218 removed: not an issue, deleted).
The key is what the report itself points to, since that is all the AI sees, not where the
fix landed.

New areas: **roads** (surfaces, kerbs, sidewalks, lots, garages, ramps, underpasses) ·
**traffic** · **vehicles** · **pedestrians** · **police** · **combat** (fights, gangs, weapons,
pickups, damage) · **world** · **visuals** · **performance** · **controls** (buttons, menus,
the map, the HUD, the player character) · **audio** · **crash** · **other**.

| # | Filed | AI | Correct | Why |
|---|---|---|---|---|
| 170 | roads | | roads | garage ramp slab too high (note; #206) |
| 172 | roads | | roads | path meets sidewalk at the wrong height (#237) |
| 173 | vehicles | | vehicles | a car drawn invisible (note: car body and swap code) |
| 174 | roads | | vehicles | a car drawn as only its wheels (note: same as #160) |
| 179 | roads | | roads | lot asphalt floats over a ramp cut (#231) |
| 180 | roads | | roads | ground covers a sidewalk (#234) |
| 199 | roads | | vehicles | parked cars keep their bodies (#205) |
| 200 | roads | | visuals | headlight pools (#208) |
| 201 | roads | | visuals | headlight pools (#208) |
| 202 | roads | | controls | the player character walks facing the camera after a Go to jump or a car exit (#207) |
| 203 | roads | | roads | wall under a garage ramp (#238) |
| 204 | roads | | roads | stuck in the stadium garage (note: clearance) |
| 212 | roads | | roads | underpass roof pokes through the walk (#239) |
| 213 | roads | | roads | kerbs stick up into the lanes (#232) |
| 214 | roads | | vehicles | the pickup's cab has no back wall (#224) |
| 215 | roads | | roads | City Hall P2 ramp mouth (#227) |
| 216 | roads | | roads | trees and parked cars in a garage mouth (#227) |
| 219 | roads | | roads | no room to turn at the foot of a ramp (#226) |
| 220 | roads | | roads | parked cars off the asphalt and overlapping (#225) |
| 221 | roads | | traffic | mid-street U-turns on a short segment (#222) |
| 243 | roads | | roads | a sidewalk sunk in a cut below the grass (screenshot) |
| 247 | performance | | police | officers jumping onto things (#248) |
| 250 | roads | other | police | can police see me in the garage (note) |
| 251 | roads | other | police | arrests too quick (note: #249) |
| 258 | roads | | roads | a bump cars can drive up onto |
| 261 | roads | visuals | visuals | helicopter searchlight cone misplaced |
| 273 | roads | other | police | officers walk and shoot through hospital walls |
| 274 | world | other | combat | ambulance gone on catching fire; helicopter can't be damaged (confirmed) |
| 275 | world | pedestrians | pedestrians | paramedics walk through vehicles |
| 277 | roads | | roads | terrain floats at a garage entrance |
| 278 | visuals | other | police | gritty police fire energy bolts (#285) |
| 279 | world | controls | police | the eye says seen while hidden: sight through walls (#276) |
| 280 | other | vehicles | vehicles | foot speed carried into the car on entry |
| 281 | world | | world | climbing fences (a request) |
| 288 | roads | | roads | a parking lot with one row |
| 289 | pedestrians | other | combat | can't pick up a health drop (pickups; the fix was the HUD, #293, but the report reads as pickups) |
| 290 | pedestrians | world | combat | a gang member through a wall in a fight |
| 291 | visuals | | visuals | paintballs stick as flat shapes |
| 292 | visuals | | visuals | a yellow mark and a green object look wrong |
| 305 | roads | controls | controls | weather mark misplaced on the big map |
| 320 | traffic | | traffic | a traffic car stuck in the air outside the ammo shop |
| 324 | visuals | vehicles | controls | the player left tilted after getting out of a leaning car (#340) |
| 325 | roads | controls | controls | the minimap should show paths (a request) |
| 330 | roads | | roads | fell through (choppy and doubled audio were two game copies running, #333) |
| 331 | roads | | roads | fell through, no words (the tag and the state only) |
| 343 | roads | | roads | an intersection's pavement looks warped |
| 344 | roads | | roads | a sidewalk and path over the road surface |
| 345 | roads | | roads | a floating concrete wall along a bridge |
| 346 | roads | | roads | a gap at the walls under a bridge |
| 347 | roads | | roads | sidewalks don't meet, one floating |

Added 2026-12-11: the 11 reports filed since (#332 left out, a double submission of #331).

## Tally (the first 39)
- The player's pick was right on **20 of 39**; 27 were filed as roads, of which 16 were roads.
- The AI suggested a different area on 13; it was right on **3** of those (261, 275, 280).
  Seven were "other" because the list had no police, fights or HUD.
- Under the new list every report has a fitting area; only **other** is unused. Replaying the
  key through the summary step (task 0.3) measures the AI on the new list.
