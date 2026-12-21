# Quaternius — Downtown City MegaKit facade pieces

These CC0 1.0 Universal models and textures are built by `tools/building_kit` from
the Downtown City MegaKit Standard edition. The original license, download
details and model hashes are in [the kit receipt](../../../../art/quaternius/downtown_city/SOURCE.md).

The GLBs share 1024 px base color, normal and ORM PNGs from the Standard edition.
ORM supplies occlusion, roughness and metalness. All referenced maps were kept.
Godot imports them with mipmaps and VRAM compression for both graphics presets.
The pale-brick color map is derived from the red atlas. Green and dark trim use
tinted materials, and window interiors use a dark backing behind the kit glass.
The Standard exports' wear masks are excluded from the rendered vertex colors.

Pieces are measured in metres. The street mounting plane is Z=0 with +Z facing
out. Sills, stairs and other protrusions can extend past that plane.
`pieces.json` records the bounding dimensions, triangles and kit material names.

The three `T_HouseClapboard_*.png` maps are project-made. Generate the 1024 px
material with `uv run python -m building_kit.build_clapboard` from `tools/`.
Sixteen boards repeat over 2.4 m for a 0.15 m exposure.
