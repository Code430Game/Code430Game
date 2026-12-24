class_name Shooter
extends Node
## The on-foot player's weapons (add-weapons-and-combat 2.2): LB / Tab cycles empty hands,
## melee and gun; LT / right mouse aims over the shoulder with a reticle; RT / left mouse fires
## or swings; B / R reloads. Guns raycast from the camera through the reticle; paintballs are
## pooled bodies with gravity; melee sweeps a short sphere in front of the player. Every hit
## goes through `hit()`: a mark on world surfaces, and on a person a knock-down for a lethal
## variant or paint and a run for a non-lethal one. Gunshots send walkers in earshot running.
##
## Empty hands (add-unarmed-combat): a tap of fire is a punch on release, alternating hands;
## fire held `kick_hold_s` (the leg draws up) and released is a kick with more reach. Fists
## go through `hit()` with the `fist` impact: where the tone allows violence the third punch
## on one person inside `combo_window_s`, or one kick, knocks them down; otherwise a hit is a
## shove that makes them stumble and run off.
##
## Choosing (add-weapon-selector): a tap of LB / Tab steps to the next slot; held past the
## wheel's `hold_s` it opens the `WeaponWheel`, and the release takes what the stick or mouse
## points at. Keys 1 to 9 pick by position. While the wheel is open the camera does not turn and
## fire, aim and reload do nothing; time never changes. The idle tile shows what is in hand and
## flashes on a change.

signal fired(weapon: Dictionary)
## A weapon hit a person; `downed` when it knocked them down (the police hear about it).
signal hit_person(agent: Pedestrian, weapon: Dictionary, downed: bool)

const RETICLE_PROJECT_M := 10.0
const DEFAULT_GUN_RANGE_M := 60.0
const BALL_POOL := 12
const BALL_LIFE_S := 2.0
const MUZZLE_UP_M := 1.35
const PERSON_CONTACT_HEIGHT_M := 1.23

var player: Player
var peds: PedestrianManager
## The police, whose officers the weapons reach (add-police-combat); null: none.
var police: PoliceManager
## The factions, whose members the weapons reach (add-hostile-gang); null: none.
var factions: FactionManager
var effects: CombatEffects
var impacts: CharacterImpactEffects
var hit_hud: PlayerHitHUD
var weapons: WeaponSet
var reticle: Control
## How settled the player's own aim is, 0 to 1 (update-firefight-cover 3.4): it settles while
## they stand still and loosens as they move; settled, shots go where the reticle points.
var aim_settle: float = 1.0
## The weapon in the player's hand (2.6), made once the body's rig exists.
var held: HeldWeapon
## Aim as if the aim control were held (testbed screenshots).
var hold_aim: bool = false
## The weapon wheel and the idle tile (add-weapon-selector); either may be null.
var wheel: WeaponWheel
var tile: WeaponTile
var page: WeaponPage
var _cooldown: float = 0.0
var _reload_left: float = 0.0
var _balls: Array[RigidBody3D] = []
var _ball_age: Dictionary = {}  # RigidBody3D -> seconds alive
var _paint_index: int = 0
var _fist_hold: float = -1.0  # seconds fire has been held with empty hands, or < 0
var _punch_side: int = 0
var _streaks: Dictionary = {}  # Pedestrian -> [punches in a row, _clock at the last]
var _clock: float = 0.0
var _next_held: float = -1.0  # seconds LB / Tab has been held, or < 0
var _wheel_this_press: bool = false  # the wheel already opened during this LB / Tab press
var _last_slot: int = 0


func _ready() -> void:
	weapons = WeaponSet.new()
	if effects != null:
		effects.palette = weapons.config.get("paint_colors", [])
		var caps: Dictionary = weapons.config.get("decal_cap", {})
		effects.cap = int(caps.get(Settings.current_preset_name, caps.get("deck", 48)))
	if peds != null and impacts != null:
		peds.impact_target_removed.connect(_on_walker_removed)
	ContentMode.mode_changed.connect(_on_mode_changed)
	page = WeaponPage.new(weapons)
	if wheel != null and wheel.pages.is_empty():
		wheel.pages.append(page)
	_show_slot(false)


func _on_mode_changed(_id: String) -> void:
	weapons.refill()
	if weapons.slot > 0 and weapons.current().is_empty():
		weapons.slot = 0
	if hit_hud != null:
		hit_hud.clear_confirm()
	if effects != null:
		effects.clear_marks()
	_show_slot(false)
	_update_hud()


func _physics_process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	_clock += delta
	_step_balls(delta)
	if _reload_left > 0.0:
		_reload_left -= delta
		if _reload_left <= 0.0:
			weapons.reload()
	# Getting in or out through the door counts as in the car: the accelerator is the fire trigger,
	# and pressing it as the door shut fired the on-foot gun (Deck, 2026-12-10).
	var on_foot := player != null and not player.is_driving() and not player.in_car_move()
	var active := on_foot and not get_tree().paused and player.stuck_s <= 0.0
	_ensure_held()
	if held != null:
		held.set_weapon(weapons.current() if on_foot else {})
	if tile != null:
		tile.visible = on_foot
	if not active:
		if wheel != null:
			wheel.close(false)
		_next_held = -1.0
		if player != null:
			player.aiming = false
			player.look_locked = false
		if held != null:
			held.aiming = false
		_drop_fists()
		_show_reticle(false)
		return
	step_next(delta, Input.is_action_pressed("weapon_next"))
	for i in range(9):
		if Input.is_action_just_pressed("weapon_slot_%d" % (i + 1)):
			pick_position(i)
	_sync_slot()
	# Before the wheel's early return: time and movement keep settling or loosening the aim.
	update_aim(delta, Vector2(player.velocity.x, player.velocity.z).length())
	var choosing := wheel != null and wheel.is_open()
	player.look_locked = choosing
	if choosing or (wheel != null and wheel.just_closed()):
		if choosing:
			wheel.steer(Input.get_vector("look_left", "look_right", "look_up", "look_down"))
		player.aiming = false
		if held != null:
			held.aiming = false
		_drop_fists()
		_show_reticle(false)
		_update_hud()
		return
	var w := weapons.current()
	player.aiming = not w.is_empty() and (Input.is_action_pressed("aim") or hold_aim)
	_show_reticle(player.aiming and w.get("mechanic", "") != "melee")
	if held != null:
		held.aiming = player.aiming and w.get("mechanic", "") != "melee"
		if held.aiming and held.has_weapon():
			var ray := _aim_ray(float(w.get("range_m", DEFAULT_GUN_RANGE_M)), 0.0)
			held.aim_target = _aim_contact(ray).get("position", ray[1])
	var firing := fire_held()
	if w.is_empty():
		step_fists(delta, firing)
	else:
		if Input.is_action_just_pressed("reload"):
			start_reload()
		if firing:
			pull_trigger()
	_update_hud()


## Whether the fire trigger is held: the `fire` action, and an input bound to it held right now.
## A lost release left the action pressed with nothing held, firing until restart (#454); such
## a stuck action is released here and logged.
func fire_held() -> bool:
	if not Input.is_action_pressed("fire"):
		return false
	if bound_input_down("fire"):
		return true
	Input.action_release("fire")
	PlayLog.event("fire_stuck", {})
	return false


## True when a key, mouse button, pad button or pad axis bound to `action` is held now.
static func bound_input_down(action: StringName) -> bool:
	var deadzone := InputMap.action_get_deadzone(action)
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			var k := e as InputEventKey
			if (k.physical_keycode != KEY_NONE and Input.is_physical_key_pressed(k.physical_keycode)) \
					or (k.keycode != KEY_NONE and Input.is_key_pressed(k.keycode)):
				return true
		elif e is InputEventMouseButton:
			if Input.is_mouse_button_pressed((e as InputEventMouseButton).button_index):
				return true
		elif e is InputEventJoypadButton:
			for device in Input.get_connected_joypads():
				if Input.is_joy_button_pressed(device, (e as InputEventJoypadButton).button_index):
					return true
		elif e is InputEventJoypadMotion:
			var m := e as InputEventJoypadMotion
			for device in Input.get_connected_joypads():
				if Input.get_joy_axis(device, m.axis) * signf(m.axis_value) > deadzone:
					return true
	return false


## LB / Tab, one physics step: released before the wheel's `hold_s` it steps to the next slot;
## held past it the wheel opens, and the release takes what the wheel points at.
func step_next(delta: float, pressed: bool) -> void:
	var hold := float(WeaponWheel.tunables().get("hold_s", 0.2))
	if pressed:
		if _next_held < 0.0:
			_next_held = 0.0
			_wheel_this_press = false
		else:
			_next_held += delta
		# One wheel per press: a wheel cancelled with B / Esc stays shut until LB is let go.
		if wheel != null and not wheel.is_open() and _next_held >= hold and not _wheel_this_press:
			wheel.open_wheel()
			_wheel_this_press = true
		return
	if _next_held < 0.0:
		return
	var held_for := _next_held
	_next_held = -1.0
	var before := weapons.slot
	if wheel != null and wheel.is_open():
		wheel.close(true)
	elif held_for < hold or wheel == null:
		weapons.cycle()
	if weapons.slot != before:
		_switched()


## Picks the `index`th slot the tone fills (keys 1 to 9). Returns true when it did.
func pick_position(index: int) -> bool:
	var slots := weapons.available()
	var before := weapons.slot
	if index < 0 or index >= slots.size() or not weapons.pick(slots[index]):
		return false
	if weapons.slot != before:
		_switched()
	return true


## The player switched weapons: no reload carries over, the fists let go, the tile flashes.
func _switched() -> void:
	_reload_left = 0.0
	_drop_fists()
	_show_slot(true)


## Keeps the idle tile on what is in hand, however the slot changed (the testbed sets it).
func _sync_slot() -> void:
	if weapons.slot != _last_slot:
		_show_slot(true)


func _show_slot(flash: bool) -> void:
	_last_slot = weapons.slot
	if tile != null:
		tile.show_icon(WeaponIcons.texture(weapons.icon_names(weapons.slot)))
		if flash:
			tile.flash()


## Fires or swings once if the weapon is ready. Returns true when it did.
func pull_trigger() -> bool:
	var w := weapons.current()
	if w.is_empty() or _cooldown > 0.0 or _reload_left > 0.0:
		return false
	var mag := int(w.get("magazine", 0))
	if mag > 0 and weapons.rounds() <= 0:
		_reload_left = float(w.get("reload_s", 1.0))
		return false
	_cooldown = float(w.get("rate_s", 0.3))
	if mag > 0:
		weapons.use_round()
	var imp := weapons.impact(str(w.get("impact", "")))
	match str(w.get("mechanic", "")):
		"melee":
			if held != null:
				held.swing()
			_swing(w)
		"projectile":
			if held != null:
				held.recoil()
			_launch(w)
		_:
			if held != null:
				held.recoil()
			_shoot(w)
	if effects != null:
		effects.sound(str(imp.get("sound", "")))
	fired.emit(w)
	return true


## Starts a reload of the weapon in hand, unless it has no magazine, the magazine is full or a
## reload is already running. Returns true when it started one.
func start_reload() -> bool:
	var w := weapons.current()
	var mag := int(w.get("magazine", 0))
	if mag <= 0 or _reload_left > 0.0 or weapons.rounds() >= mag:
		return false
	_reload_left = float(w.get("reload_s", 1.0))
	return true


## Puts the weapons back to rest (busted, wasted): wheel shut, no reload, cooldown, held fire,
## LB hold or punch streaks carried over. The slot and the rounds stay.
func reset() -> void:
	if wheel != null:
		wheel.close(false)
	_next_held = -1.0
	_wheel_this_press = false
	_reload_left = 0.0
	_cooldown = 0.0
	_streaks.clear()
	_drop_fists()
	if hit_hud != null:
		hit_hud.clear_confirm()
	if player != null:
		player.aiming = false
		player.look_locked = false
	if held != null:
		held.aiming = false
	_show_reticle(false)
	_update_hud()


## The empty-hands tunables from combat_config.json.
func fists() -> Dictionary:
	return weapons.config.get("fists", {})


## Fists as a weapon for the hit path: `move` is "punch" or "kick".
func fist_weapon(move: String) -> Dictionary:
	var f := fists()
	return {
		"id": "fists", "name": "Fists", "mechanic": "melee", "impact": "fist", "lethal": false, "move": move,
		"range_m": float(f.get(move + "_range_m", 1.3)), "rate_s": float(f.get(move + "_rate_s", 0.35)),
	}


## Empty hands, one physics step: fire `pressed` or not. Released before `kick_hold_s` it is a
## punch, after it a kick; past the threshold the leg draws up.
func step_fists(delta: float, pressed: bool) -> void:
	var kick_at := float(fists().get("kick_hold_s", 0.4))
	if pressed:
		_fist_hold = 0.0 if _fist_hold < 0.0 else _fist_hold + delta
		if held != null:
			held.chamber = _fist_hold >= kick_at
		return
	if _fist_hold < 0.0:
		return
	var long := _fist_hold >= kick_at
	_fist_hold = -1.0
	if long:
		kick()
	else:
		punch()


## A punch with the next hand, if ready. Returns true when it was thrown.
func punch() -> bool:
	if _cooldown > 0.0:
		return false
	var w := fist_weapon("punch")
	_cooldown = float(w["rate_s"])
	if held != null:
		held.punch(_punch_side)
	_punch_side = 1 - _punch_side
	_swing(w)
	fired.emit(w)
	return true


## A kick, if ready. Returns true when it was thrown.
func kick() -> bool:
	if held != null:
		held.chamber = false
	if _cooldown > 0.0:
		return false
	var w := fist_weapon("kick")
	_cooldown = float(w["rate_s"])
	if held != null:
		held.kick()
	_swing(w)
	fired.emit(w)
	return true


func _drop_fists() -> void:
	_fist_hold = -1.0
	if held != null:
		held.chamber = false


## Settles the player's aim while they stand still (`speed` under `still_mps`) and sets it
## back in proportion to their speed otherwise.
func update_aim(delta: float, speed: float) -> void:
	var c: Dictionary = (ShotOdds.config().get("player", {}) as Dictionary)
	if speed < float(c.get("still_mps", 0.5)):
		aim_settle += delta / maxf(0.01, float(c.get("settle_s", 0.5)))
	else:
		aim_settle -= speed * float(c.get("setback_per_mps", 0.6)) * delta
	aim_settle = clampf(aim_settle, 0.0, 1.0)


## The spread for weapon `w` now: its own, plus the movement spread an unsettled aim adds.
func aim_spread(w: Dictionary) -> float:
	var c: Dictionary = (ShotOdds.config().get("player", {}) as Dictionary)
	return float(w.get("spread_deg", 0.0)) + float(c.get("move_spread_deg", 4.0)) * (1.0 - aim_settle)


func _aim_ray(range_m: float, spread_deg: float) -> Array:
	var aim: Transform3D = player.aim_transform()
	var from: Vector3 = aim.origin
	var dir: Vector3 = -aim.basis.z
	if spread_deg > 0.0:
		var s := deg_to_rad(spread_deg)
		dir = dir.rotated(aim.basis.x, randf_range(-s, s)).rotated(aim.basis.y, randf_range(-s, s))
	return [from, from + dir.normalized() * range_m]


func _muzzle() -> Vector3:
	if held != null:
		var origin := held.shot_origin()
		if origin != Vector3.INF:
			return origin
	var aim: Basis = player.aim_transform().basis
	return player.global_position + Vector3.UP * MUZZLE_UP_M + aim.x * 0.35 - aim.z * 0.5


func _aim_contact(ray: Array) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(ray[0], ray[1])
	q.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(q)


func _effect_muzzle(fallback: Vector3) -> Vector3:
	var visual := held.muzzle() if held != null else Vector3.INF
	return visual if visual != Vector3.INF else fallback


func _shoot(w: Dictionary) -> void:
	var ray := _aim_ray(float(w.get("range_m", DEFAULT_GUN_RANGE_M)), aim_spread(w))
	var res := _aim_contact(ray)
	var end: Vector3 = res["position"] if not res.is_empty() else ray[1]
	var muzzle := _muzzle()
	if effects != null:
		var visual := _effect_muzzle(muzzle)
		var energy := str(w.get("impact", "")) == "energy"
		effects.flash(visual, Color(0.4, 0.9, 1.0) if energy else Color(1.0, 0.85, 0.5))
		if bool(w.get("tracer", false)):
			effects.tracer(visual, end)
	if not res.is_empty():
		hit(w, res["collider"], res["position"], res["normal"], muzzle, (ray[0] - ray[1]).normalized())
	if peds != null and str(w.get("impact", "")) in ["bullet", "energy"]:
		peds.flee(player.global_position, float(weapons.config.get("earshot_m", 30.0)), float(weapons.config.get("flee_s", 6.0)))


func _swing(w: Dictionary) -> void:
	var fwd := -player.aim_transform().basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var centre := player.global_position + Vector3.UP * 1.0 + fwd * (float(w.get("range_m", 1.8)) * 0.6)
	var shape := SphereShape3D.new()
	shape.radius = float(w.get("range_m", 1.8)) * 0.5
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(), centre)
	q.exclude = [player.get_rid()]
	for r in player.get_world_3d().direct_space_state.intersect_shape(q, 8):
		var body: Object = r["collider"]
		if body is OfficerBody and police != null and police.in_fight((body as OfficerBody).officer):
			hit(w, body, centre, -fwd, player.global_position, -fwd)
			return
		if body is FactionBody and factions != null and (factions.mirror or factions.in_fight((body as FactionBody).member)):
			hit(w, body, centre, -fwd, player.global_position, -fwd)
			return
		var who: Pedestrian = peds.agent_of(body as Node) if peds != null and body is Node else null
		if who != null and who.state == Pedestrian.State.WALKING:
			hit(w, body, centre, -fwd, player.global_position, -fwd)
			return
	# Nobody there: a paint brush still daubs the wall it touches.
	var wall := PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP, centre + fwd * 0.6)
	wall.exclude = [player.get_rid()]
	var res := player.get_world_3d().direct_space_state.intersect_ray(wall)
	if not res.is_empty():
		hit(w, res["collider"], res["position"], res["normal"], player.global_position)


func _launch(w: Dictionary) -> void:
	var ball: RigidBody3D = null
	for b in _balls:
		if not _ball_age.has(b):
			ball = b
			break
	if ball == null:
		if _balls.size() >= BALL_POOL:
			ball = _balls[0]
		else:
			ball = _make_ball()
	var ray := _aim_ray(float(w.get("range_m", 45.0)), aim_spread(w))
	var muzzle := _muzzle()
	ball.set_meta("weapon", w)
	ball.freeze = false
	ball.visible = true
	ball.global_position = muzzle
	ball.linear_velocity = (ray[1] - muzzle).normalized() * float(w.get("speed_mps", 40.0))
	ball.set_meta(&"incoming_velocity", ball.linear_velocity)
	_ball_age[ball] = 0.0
	if effects != null:
		effects.flash(_effect_muzzle(muzzle), Color(0.9, 0.95, 1.0))


func _make_ball() -> RigidBody3D:
	var b := RigidBody3D.new()
	b.mass = 0.05
	b.contact_monitor = true
	b.max_contacts_reported = 1
	b.continuous_cd = true
	# The world, walkers' bodies, officers and gang members (a cat dodges it; clean's people
	# crews are painted): a paintball has to land on people, not just walls.
	b.collision_mask = 1 | PedestrianBody.LAYER | OfficerBody.LAYER | FactionBody.LAYER
	b.add_collision_exception_with(player)
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.06
	shape.shape = sphere
	b.add_child(shape)
	var mesh := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.06
	sm.height = 0.12
	mesh.mesh = sm
	b.add_child(mesh)
	b.body_entered.connect(_on_ball_hit.bind(b))
	(player.get_parent() if player.get_parent() != null else self).add_child(b)
	b.freeze = true
	b.visible = false
	_balls.append(b)
	return b


func _on_ball_hit(body: Node, ball: RigidBody3D) -> void:
	if not _ball_age.has(ball):
		return
	var w: Dictionary = ball.get_meta("weapon", {})
	var v: Vector3 = ball.get_meta(&"incoming_velocity", ball.linear_velocity)
	var toward: Vector3 = -v.normalized()
	var normal: Vector3 = -ball.linear_velocity.normalized() if ball.linear_velocity.length() > 0.1 else Vector3.UP
	hit(w, body, ball.global_position, normal, player.global_position, toward)
	_retire(ball)


func _step_balls(delta: float) -> void:
	for b: RigidBody3D in _ball_age.keys():
		b.set_meta(&"incoming_velocity", b.linear_velocity)
		_ball_age[b] = float(_ball_age[b]) + delta
		if float(_ball_age[b]) > BALL_LIFE_S:
			_retire(b)


func _retire(ball: RigidBody3D) -> void:
	_ball_age.erase(ball)
	ball.set_deferred("freeze", true)
	ball.visible = false
	ball.set_deferred("global_position", Vector3(0, -1000, 0))


## Routes any weapon contact through its existing gameplay handler, then presents accepted person hits.
func hit(w: Dictionary, collider: Object, pos: Vector3, normal: Vector3, from: Vector3,
		toward: Vector3 = Vector3.ZERO) -> void:
	var kind: String = str(w.get("impact", ""))
	var imp: Dictionary = weapons.impact(kind)
	var direction: Vector3 = (from - pos).normalized() if toward.is_zero_approx() else toward.normalized()
	if direction.is_zero_approx():
		direction = normal.normalized()
	if collider is OfficerBody:
		var body: OfficerBody = collider
		_hit_officer(body, w, pos, from, direction)
		return
	if collider is FactionBody:
		var body: FactionBody = collider
		_hit_member(body, w, pos, from, direction)
		return
	var a: Pedestrian = peds.agent_of(collider as Node) if peds != null and collider is Node else null
	if a != null:
		if a.state == Pedestrian.State.WALKING:
			_hit_walker(a, collider as CollisionObject3D, w, imp, pos, from, direction)
		return
	var dmg: VehicleDamage = collider.get("damage") if collider is VehicleBody3D and "damage" in collider else null
	if dmg != null:
		# add-vehicle-and-building-damage: a hit on a car (paint does nothing to it).
		dmg.take(float(imp.get("vehicle_damage", 0.0)), (collider as Node3D).to_local(pos))
		return
	if effects != null and collider is StaticBody3D:
		_next_paint()
		effects.mark(str(imp.get("decal", "")), pos, normal, _paint_index)


func _hit_officer(body: OfficerBody, w: Dictionary, pos: Vector3, from: Vector3, toward: Vector3) -> void:
	var officer: Node3D = body.officer
	if police == null or officer == null or not police.in_fight(officer):
		return
	var cue: PersonHit = _rig_contact("officer", officer, body, officer.get_meta("rig"), pos, toward, w)
	var result: String = police.hit_officer(officer, w, pos, from, cue)
	var fall: CharacterRagdoll = officer.get_meta("ragdoll") if result == "down" else null
	_finish_person(cue, w, result, fall, true)


func _hit_member(body: FactionBody, w: Dictionary, pos: Vector3, from: Vector3, toward: Vector3) -> void:
	var member: GangMember = body.member
	if factions == null or member == null:
		return
	if factions.mirror:
		factions.hit_member(member, w, pos, from)
		return
	if not factions.in_fight(member):
		return
	var cue: PersonHit = _rig_contact("gang", member, body, member.rig, pos, toward, w)
	var stood := member.global_position  # before a dodge moves it
	var result: String = factions.hit_member(member, w, pos, from, cue)
	if result == "dodged":  # a cat (add-story-pack) hops out of the shot: the paint lands where it stood
		var imp: Dictionary = weapons.impact(str(w.get("impact", "")))
		if effects != null and str(imp.get("decal", "")) != "":
			_next_paint()
			effects.mark(str(imp.get("decal", "")), Vector3(stood.x, stood.y + 0.02, stood.z), Vector3.UP, _paint_index)
			effects.sound(str(imp.get("sound", "")))
		return
	_finish_person(cue, w, result, member.ragdoll, true)


func _hit_walker(a: Pedestrian, body: CollisionObject3D, w: Dictionary, imp: Dictionary,
		pos: Vector3, from: Vector3, toward: Vector3) -> void:
	var kind: String = str(w.get("impact", ""))
	var cue: PersonHit
	if impacts != null:
		cue = _contact("pedestrian", peds, body, pos, toward, w)
		cue.walker = a
		cue.standing_transform = a.transform
		cue.initial_center = a.position() + Vector3.UP * PERSON_CONTACT_HEIGHT_M
		peds.sample_impact(a, cue, impacts)
		impacts.sample_background(cue, player)
	var result: String
	if kind == "fist":
		result = "down" if _fist_hit(a, w, pos, from) else "shove"
	elif bool(w.get("lethal", false)) and ContentMode.flag("lethal_weapons"):
		var push: Vector3 = pos - from
		push.y = 0.0
		push = push.normalized() * float(imp.get("lethal_push", 400.0)) + Vector3.UP * 60.0
		peds.knock_down(a, push, pos)
		hit_person.emit(a, w, true)
		result = "down"
	else:
		_next_paint()
		peds.paint(a, _paint_index, from, float(weapons.config.get("flee_s", 6.0)), cue == null)
		hit_person.emit(a, w, false)
		result = "painted"
	_finish_person(cue, w, result, a.ragdoll, not peds.mirror)


func _contact(kind: String, actor: Node3D, body: CollisionObject3D, pos: Vector3,
		toward: Vector3, w: Dictionary) -> PersonHit:
	var cue := PersonHit.new()
	cue.target_kind = kind
	cue.actor = actor
	cue.collider = body
	cue.contact = pos
	cue.toward = toward
	cue.variant = impacts.variant_for(str(w.get("impact", "")))
	return cue


func _rig_contact(kind: String, actor: Node3D, body: CollisionObject3D, rig: CharacterRig,
		pos: Vector3, toward: Vector3, w: Dictionary) -> PersonHit:
	if impacts == null:
		return null
	var cue: PersonHit = _contact(kind, actor, body, pos, toward, w)
	cue.rig = rig
	cue.initial_center = rig.global_position + Vector3.UP * PERSON_CONTACT_HEIGHT_M * float(rig.profile["height"])
	impacts.sample_rig(cue)
	impacts.sample_background(cue, player)
	return cue


func _finish_person(cue: PersonHit, w: Dictionary, outcome: String, fall: CharacterRagdoll, accepted: bool) -> void:
	if outcome.is_empty() or outcome == "sent":
		return
	var impact: String = str(w.get("impact", ""))
	# The walker paint path advances the palette before applying paint.
	if impact == "paint" and outcome != "painted":
		_next_paint()
	if impact == "fist" and effects != null:
		effects.sound(str(weapons.impact("fist").get("sound", "")))
	if cue == null:
		return
	cue.outcome = "shove" if outcome == "stagger" and impact == "fist" and not ContentMode.flag("violence") else outcome
	cue.fall = fall
	if fall != null:
		cue.fall_generation = fall.generation
	var confirmed: bool = accepted and player != null
	impacts.play_person(cue, _paint_color(), confirmed)
	if accepted:
		PlayLog.event("person_hit", {"tone": cue.tone, "target_kind": cue.target_kind,
			"impact": impact, "outcome": cue.outcome, "confirmed": confirmed, "location": cue.location}, cue.contact)
	if confirmed:
		if hit_hud != null:
			hit_hud.show_confirm(float(impacts.data["confirm_s"]))
			_update_confirmation()
		if effects != null:
			effects.sound("confirm")


func _next_paint() -> void:
	var palette: Array = weapons.config.get("paint_colors", [])
	_paint_index = (_paint_index + 1) % maxi(palette.size(), 1)


func _paint_color() -> Color:
	var palette: Array = weapons.config.get("paint_colors", [])
	if palette.is_empty():
		return Color.WHITE
	var color: Array = palette[_paint_index]
	return Color(float(color[0]), float(color[1]), float(color[2]))


func _on_walker_removed(a: Pedestrian) -> void:
	impacts.clear_target(a.get_instance_id())


## A punch or kick landing on a walker: a knock-down for a kick or the punch that completes a
## streak where the tone allows violence, otherwise a shove (stumble, then run off).
func _fist_hit(a: Pedestrian, w: Dictionary, pos: Vector3, from: Vector3) -> bool:
	var f := fists()
	var kicked := str(w.get("move", "")) == "kick"
	var downed := false
	if ContentMode.flag("violence"):
		if kicked:
			downed = true
		else:
			var last: Array = _streaks.get(a, [0, -INF])
			var n := int(last[0]) + 1 if _clock - float(last[1]) <= float(f.get("combo_window_s", 2.5)) else 1
			_streaks[a] = [n, _clock]
			downed = n >= int(f.get("punches_to_down", 3))
	_forget_old_streaks(float(f.get("combo_window_s", 2.5)))
	if downed:
		_streaks.erase(a)
		var push := pos - from
		push.y = 0.0
		var strength := float(f.get("kick_push", 300.0)) if kicked else float(weapons.impact("fist").get("lethal_push", 180.0))
		peds.knock_down(a, push.normalized() * strength + Vector3.UP * 40.0, pos)
	else:
		peds.shove(a, from, float(f.get("stumble_s", 0.6)), float(weapons.config.get("flee_s", 6.0)))
	hit_person.emit(a, w, downed)
	return downed


func _forget_old_streaks(window: float) -> void:
	for p: Pedestrian in _streaks.keys():
		if _clock - float(_streaks[p][1]) > window:
			_streaks.erase(p)


func _ensure_held() -> void:
	if held != null or player == null or player.rig() == null:
		return
	held = HeldWeapon.new()
	held.name = "HeldWeapon"
	held.rig = player.rig()
	held.aim_config = player.config
	player.add_child(held)


func _show_reticle(on: bool) -> void:
	if reticle == null:
		return
	reticle.visible = on
	if on:
		_update_reticle()


func _process(_delta: float) -> void:
	if reticle != null and reticle.visible:
		_update_reticle()
	if hit_hud != null and hit_hud.confirm_remaining_s > 0.0:
		_update_confirmation()


func _update_confirmation() -> void:
	var ray: Array = _aim_ray(RETICLE_PROJECT_M, 0.0)
	hit_hud.confirm_center = player.camera().unproject_position(ray[1])


func _update_reticle() -> void:
	var ray: Array = _aim_ray(RETICLE_PROJECT_M, 0.0)
	# An unsettled aim opens the reticle up (update-firefight-cover 3.4); scaled about its centre,
	# set before placing it so its drawn centre lands on the aim point at any scale.
	var grow := float((ShotOdds.config().get("player", {}) as Dictionary).get("reticle_grow", 1.2))
	reticle.pivot_offset = reticle.size * 0.5
	reticle.scale = Vector2.ONE * (1.0 + grow * (1.0 - aim_settle))
	var aim: Vector2 = player.camera().unproject_position(ray[1])
	reticle.global_position += aim - reticle_centre()


## Where the reticle's middle is drawn, with its scale (tests and centring).
func reticle_centre() -> Vector2:
	return reticle.get_global_transform() * (reticle.size * 0.5)


## The tile's ammo ring (update-player-hud): the magazine left, refilling over a reload; none
## for a weapon without a magazine. The tile is the only weapon readout.
func _update_hud() -> void:
	if tile == null:
		return
	var w := weapons.current()
	var mag := int(w.get("magazine", 0))
	tile.show_rounds(weapons.rounds() if mag > 0 and not w.is_empty() else -1, -1)  # reserve: add-pickups stage 2
	if w.is_empty() or mag <= 0:
		tile.show_ammo(-1.0, false)
	elif _reload_left > 0.0:
		tile.show_ammo(1.0 - _reload_left / maxf(float(w.get("reload_s", 1.0)), 0.001), true)
	else:
		tile.show_ammo(float(weapons.rounds()) / float(mag), false)
