extends SceneTree
## Rebuilds the shop sign icon atlas: godot --headless --path game -s res://world/dressing/build_sign_icon_atlas.gd


func _init() -> void:
	var err: Error = preload("res://world/dressing/sign_icon_atlas.gd").build()
	quit(0 if err == OK else 1)
