class_name PickupManager
extends Node3D
## Items in the world the player takes by walking over them (add-pickups stage 1): placed
## pickups from the pack's `pickups.v0.json`, which come back after their time, and drops a
## downed officer or gang member sometimes leaves, which despawn. Health and armour so far;
## what each one is follows the tone, and a kind the tone has no use for is hidden.

signal taken(kind: String, name: String, amount: float, at: Vector3, dropped: bool)

const KINDS_PATH := "res://world/pickups/pickup_kinds.v0.json"
const FILE_NAME := "pickups.v0.json"

var data: Dictionary = {}
var kinds: Dictionary = {}  # id -> kind definition
var player: Node3D  # the local Player (health, max_health, armour, max_armour, is_driving)
var ground: Callable  # (x, z) -> y; Callable() keeps the y given
var placed: Array[Pickup] = []
var drops: Array[Pickup] = []
var rng := RandomNumberGenerator.new()


func _init(kinds_path: String = KINDS_PATH) -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(kinds_path))
	data = parsed if parsed is Dictionary else {}
	for k: Dictionary in data.get("kinds", []):
		kinds[str(k["id"])] = k


func _ready() -> void:
	ContentMode.mode_changed.connect(_on_tone_changed)


## A pack's placed pickups as dictionaries ({id, kind, at: [x, z] or [x, y, z], respawn_s}).
static func load_spots(pack_dir: String) -> Array:
	var path := pack_dir.path_join(FILE_NAME)
	if not FileAccess.file_exists(path):
		return []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary) or not (parsed.get("pickups") is Array):
		push_warning("PickupManager: %s is not a pickups file" % path)
		return []
	return parsed["pickups"]


func place_all(spots: Array) -> void:
	for s: Dictionary in spots:
		var at: Array = s.get("at", [])
		var pos := Vector3(float(at[0]), 0.0, float(at[1])) if at.size() == 2 else Vector3(float(at[0]), float(at[1]), float(at[2]))
		if at.size() == 2:
			pos.y = _ground_at(pos)
		place(str(s.get("kind", "")), pos, float(s.get("respawn_s", -1.0)), str(s.get("id", "")))


## A placed pickup of `kind` at `at`; `respawn_s` < 0 takes the kind's default.
func place(kind: String, at: Vector3, respawn_s: float = -1.0, id: String = "") -> Pickup:
	if not kinds.has(kind):
		push_warning("PickupManager: unknown kind '%s'" % kind)
		return null
	var p := _make(kind, at)
	p.spot_id = id
	p.respawn_s = respawn_s if respawn_s >= 0.0 else float(kinds[kind].get("respawn_s", 60.0))
	placed.append(p)
	return p


## A dropped pickup that despawns; the oldest goes when there are too many.
func drop(kind: String, at: Vector3) -> Pickup:
	if not kinds.has(kind) or _variant(kind).is_empty():
		return null
	var cfg: Dictionary = data.get("drops", {})
	while drops.size() >= int(cfg.get("max", 6)):
		_remove_drop(drops[0])
	at.y = _ground_at(at)
	var p := _make(kind, at)
	p.expire_left_s = float(cfg.get("despawn_s", 45.0))
	drops.append(p)
	return p


## Someone went down at `at`: maybe they leave health behind.
func on_downed(at: Vector3) -> void:
	var chance := float((data.get("drops", {}) as Dictionary).get("health_chance", 0.0))
	if rng.randf() < chance:
		drop("health", at + Vector3(rng.randf_range(-0.6, 0.6), 0.0, rng.randf_range(-0.6, 0.6)))


func _physics_process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	for p in placed:
		p.step(delta)
	for p in drops.duplicate():
		if not p.step(delta):
			_remove_drop(p)
	_try_take()


## Pickups ready to take within `minimap_m` of `at`, for the minimap: [{"at", "kind", "dropped"}].
func nearby(at: Vector3) -> Array:
	var out: Array = []
	var r := float(data.get("minimap_m", 90.0))
	for p in placed + drops:
		if p.available() and Vector2(p.global_position.x - at.x, p.global_position.z - at.z).length() <= r:
			out.append({"at": p.global_position, "kind": p.kind, "dropped": drops.has(p)})
	return out


## What taking `kind` would give the player now (0 when it would give nothing).
func would_give(kind: String) -> float:
	if player == null or not kinds.has(kind):
		return 0.0
	var amount := float(kinds[kind].get("amount", 0.0))
	match str(kinds[kind].get("gives", kind)):
		"health":
			return clampf(float(player.max_health) - float(player.health), 0.0, amount)
		"armour":
			return clampf(float(player.max_armour) - float(player.armour), 0.0, amount)
	return 0.0


func _try_take() -> void:
	if player == null or not player.is_inside_tree() or (player.has_method("is_driving") and player.is_driving()):
		return
	var radius := float(data.get("take_radius_m", 1.1))
	var height := float(data.get("take_height_m", 1.8))
	var at := player.global_position
	for p in placed + drops:
		if not p.available():
			continue
		var d := p.global_position - at
		if Vector2(d.x, d.z).length() > radius or absf(d.y) > height:
			continue
		var amount := would_give(p.kind)
		if amount <= 0.0:
			continue  # full: it stays for later
		_apply(p.kind, amount)
		var dropped := drops.has(p)
		taken.emit(p.kind, str(_variant(p.kind).get("name", p.kind)), amount, p.global_position, dropped)
		if dropped:
			_remove_drop(p)
		else:
			p.take(p.respawn_s)


func _apply(kind: String, amount: float) -> void:
	match str(kinds[kind].get("gives", kind)):
		"health":
			player.health = minf(float(player.health) + amount, float(player.max_health))
			if player.has_method("refresh_low_health"):
				player.refresh_low_health()
		"armour":
			player.armour = minf(float(player.armour) + amount, float(player.max_armour))


## The variant the tone shows for `kind`, or {} when it shows nothing.
func _variant(kind: String) -> Dictionary:
	var k: Dictionary = kinds.get(kind, {})
	var flag := str(k.get("needs_flag", ""))
	if flag != "" and not ContentMode.flag(flag):
		return {}
	return ContentMode.allowed_variant(k)


func _make(kind: String, at: Vector3) -> Pickup:
	var p := Pickup.new()
	p.name = "Pickup_%s" % kind
	p.kind = kind
	add_child(p)
	p.global_position = at
	p.set_model(str(_variant(kind).get("model", "")))
	return p


func _remove_drop(p: Pickup) -> void:
	drops.erase(p)
	if is_instance_valid(p):
		p.queue_free()


func _on_tone_changed(_id: String) -> void:
	for p in placed + drops:
		p.set_model(str(_variant(p.kind).get("model", "")))


func _ground_at(at: Vector3) -> float:
	if ground.is_valid():
		var y: Variant = ground.call(at.x, at.z)
		if y is float and not is_nan(y):
			return y
	return at.y


func clear() -> void:
	for p in placed + drops:
		if is_instance_valid(p):
			p.queue_free()
	placed.clear()
	drops.clear()
