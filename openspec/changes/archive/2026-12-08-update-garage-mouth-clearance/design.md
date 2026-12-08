# Garage entrance clearance

Use the garage geometry to index surface footprints by chunk after terrain aprons are known. Account for canopy radius and the full stall rectangle. Apply clearance to surface dressing and stalls before they become visible or collidable. Keep underground stall clearance tied to the existing floor-height checks.

A garage entrance whose connected road edges are all underground receives a roof where the existing terrain can cover it. Determine this from the road graph and sample the terrain across the ramp. A service or residential spur at a garage entrance belongs to garage access. This also covers paired one-way roads that return to the same junction. Use the existing parking-only lane rule so traffic neither spawns on these roads nor routes into them.
