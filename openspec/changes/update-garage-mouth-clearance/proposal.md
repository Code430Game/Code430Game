# Keep garage entrances clear

## Why

Centretown reports #216 and #215 show plants and stopped traffic in a NAC entrance and an artificial surface cut above City Hall P2.

## What changes

- Keep surface dressing and surface parking stalls clear of garage ramps, mouths and aprons.
- Reserve terminal garage driveways for garage access, excluding them from ambient traffic.
- Keep ramps reached from an underground road below the surface, with the park terrain above them intact.

## Impact

This updates parking, map dressing and traffic path selection on Deck and High. Clearance is computed at load or chunk build time. Both peers derive the same dressing and stalls from the pack. The host retains authority over traffic and stall claims, with guests mirroring its state. The pack schema and data are unchanged.
