## 1. Game
- [ ] 1.1 `city_ground.gd`: how built-up the ground is at a point (buildings, roads, sidewalks and lots within 40 m, by a coarse grid), the house, yard, park and water exceptions, tunables in a config file; tests (a downtown gap is paved; a park beside it, a suburban yard and a field are not)
- [ ] 1.2 Terrain meshes carry it per vertex and the shader draws it (wet, snow, every tone); chunk cache version raised; tests
## 2. Check
- [ ] 2.1 Before and after pictures: the playground's downtown, Centretown, a Glebe street, Rive-Nord
- [ ] 2.2 Load time on the Mac and the Deck, and a Deck benchmark, against `main`
- [ ] 2.3 Deck look by the human
