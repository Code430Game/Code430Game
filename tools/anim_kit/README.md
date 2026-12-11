# anim_kit

Bakes animation clips from CC0 glTF libraries onto the game's 11-bone rig
(add-character-animations). `recipe.json` lists the clips and maps our bones to the library's
joints. The output is `game/assets/people/clips.json`.

```
cd tools
uv run python -m anim_kit.bake           # write clips.json
uv run python -m anim_kit.bake --check   # fail if the committed file is stale (pytest runs this)
```

To see the clips on our people (from the repository root):

```
cd ..
Godot --path game res://scenes/character_lineup.tscn -- --clips=all --screenshot=/tmp/clips.png
```

The libraries are fetched into `art/quaternius/universal_animation_library*/` by
`scripts/fetch-art.sh` (from Code430Packs/Art-Sources); their licence and
sha256 receipts are committed there.
