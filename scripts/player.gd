extends Node3D
## Player X-wing: arcade flight model (pitch/roll/yaw + mouse steer),
## quad laser cannons with heat, homing torpedoes, opening S-foils,
## shields/hull, boost, engine trail and damage smoke.

signal fire_laser(from_pos, dir, damage)
signal fire_torpedo(from_pos, dir, target)
signal damaged(amount)
signal bumped
signal died
signal sfoils_changed(open)
signal barrel_rolled

var alive := true
var active := false            # flight input enabled (main controls)
var autopilot := false         # menu backdrop flying
var velocity := Vector3.ZERO
var speed := 0.0
var hull := 100.0
var max_hull := 100.0
var shield := 100.0
var max_shield := 100.0
var heat := 0.0
var overheated := false
var boost_energy := 100.0
var torpedoes := 6
var max_torpedoes := 6
var sfoils_open := false
var sfoil_amount := 0.0
var shield_flash := 0.0
var hull_flash := 0.0
var world_ref = null
var mouse_steer := true
var invert_y := false
var locked_target = null
var is_barrel_rolling := false
var barrel_roll_cd := 0.0
const BARREL_ROLL_COOLDOWN := 2.4
const BARREL_ROLL_DURATION := 0.55

var _pitch_vel := 0.0
var _yaw_vel := 0.0
var _roll_vel := 0.0
var _vis_roll := 0.0
var _vis_pitch := 0.0
var _barrel_t := 0.0
var _barrel_dir := 1.0
var _rmb_was_down := false
var _c_was_down := false
var _deflect_sphere: MeshInstance3D
var _deflect_mat: StandardMaterial3D
var _contrail_l: CPUParticles3D
var _contrail_r: CPUParticles3D

var _model: Node3D
var _model_scale := 1.35
var _wings: Array = []         # {node, base_z}
var _fire_t := 0.0
var _muzzle_idx := 0
var _torp_t := 0.0
var _torp_recharge := 0.0
var _since_damage := 99.0
var _bump_cd := 0.0
var _mouse_acc := Vector2.ZERO
var _time := 0.0
var _smoke: CPUParticles3D
var _trail: CPUParticles3D
var _muzzle_offsets := [
	Vector3(3.1, 0.95, -0.4), Vector3(-3.1, 0.95, -0.4),
	Vector3(3.1, -0.95, -0.4), Vector3(-3.1, -0.95, -0.4),
]

func setup(model_scene: PackedScene, p_world) -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	world_ref = p_world
	add_to_group("player")
	if model_scene:
		_model = model_scene.instantiate()
	else:
		_model = _build_fallback()
	_model.scale = Vector3.ONE * _model_scale
	add_child(_model)
	_collect_wings(_model)
	_build_trail()
	_build_contrails()
	_build_deflect_shield()
	_build_smoke()
	reset_ship(Vector3(0, 60, 90), 0.0)

func _collect_wings(node: Node) -> void:
	if node is Node3D:
		var n := node.name
		if n.begins_with("Wing") and not n.contains("Cannon") and not n.contains("Tip") and not n.contains("Muzzle"):
			_wings.append({"node": node, "base_z": (node as Node3D).rotation.z})
	for c in node.get_children():
		_collect_wings(c)

func _build_trail() -> void:
	_trail = CPUParticles3D.new()
	_trail.amount = 48; _trail.lifetime = 0.38; _trail.local_coords = false
	_trail.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_trail.emission_box_extents = Vector3(1.7, 0.9, 0.3)
	_trail.direction = Vector3(0, 0, 1); _trail.spread = 7.0
	_trail.initial_velocity_min = 3.0; _trail.initial_velocity_max = 7.0
	_trail.gravity = Vector3.ZERO; _trail.damping_min = 2.0; _trail.damping_max = 4.0
	_trail.scale_amount_min = 0.30; _trail.scale_amount_max = 0.75
	_trail.position = Vector3(0, 0, 3.1)
	var s := SphereMesh.new(); s.radius = 0.11; s.height = 0.22; s.radial_segments = 8; s.rings = 4
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.45, 0.85, 1.0, 0.5)
	m.emission_enabled = true; m.emission = Color(0.4, 0.8, 1.0); m.emission_energy_multiplier = 3.0
	s.material = m
	_trail.mesh = s
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.visibility_aabb = AABB(Vector3(-60, -60, -60), Vector3(120, 120, 120))
	add_child(_trail)

func _build_contrails() -> void:
	for sx in [-1.0, 1.0]:
		var c := CPUParticles3D.new()
		c.amount = 34; c.lifetime = 0.55; c.local_coords = false
		c.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINT
		c.direction = Vector3(0, 0, 1); c.spread = 3.5
		c.initial_velocity_min = 0.5; c.initial_velocity_max = 1.6
		c.gravity = Vector3.ZERO
		c.scale_amount_min = 0.22; c.scale_amount_max = 0.55
		c.position = Vector3(sx * 4.7, 0.2, 1.6)
		var sm := SphereMesh.new(); sm.radius = 0.14; sm.height = 0.28; sm.radial_segments = 6; sm.rings = 3
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.94, 0.98, 1.0, 0.42)
		sm.material = m
		c.mesh = sm
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c.visibility_aabb = AABB(Vector3(-60, -60, -60), Vector3(120, 120, 120))
		c.emitting = false
		add_child(c)
		if sx < 0.0:
			_contrail_l = c
		else:
			_contrail_r = c

func _build_deflect_shield() -> void:
	_deflect_mat = StandardMaterial3D.new()
	_deflect_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_deflect_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_deflect_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_deflect_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_deflect_mat.albedo_color = Color(0.28, 0.90, 1.0, 0.28)
	_deflect_mat.emission_enabled = true
	_deflect_mat.emission = Color(0.25, 0.88, 1.0)
	_deflect_mat.emission_energy_multiplier = 1.6
	_deflect_sphere = MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = 4.6; sm.height = 9.2; sm.radial_segments = 18; sm.rings = 10
	_deflect_sphere.mesh = sm
	_deflect_sphere.material_override = _deflect_mat
	_deflect_sphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_deflect_sphere.visible = false
	add_child(_deflect_sphere)

func trigger_barrel_roll(dir_sign: float = 1.0) -> void:
	if is_barrel_rolling or barrel_roll_cd > 0.0 or not alive:
		return
	is_barrel_rolling = true
	_barrel_t = BARREL_ROLL_DURATION
	barrel_roll_cd = BARREL_ROLL_COOLDOWN
	_barrel_dir = -1.0 if dir_sign < 0.0 else 1.0
	velocity += global_transform.basis.x * (_barrel_dir * 18.0)
	if _deflect_sphere:
		_deflect_sphere.visible = true
	barrel_rolled.emit()

func _build_smoke() -> void:
	_smoke = CPUParticles3D.new()
	_smoke.amount = 34; _smoke.lifetime = 1.0; _smoke.local_coords = false
	_smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE; _smoke.emission_sphere_radius = 1.2
	_smoke.direction = Vector3(0, 0, 1); _smoke.spread = 30.0
	_smoke.initial_velocity_min = 2.0; _smoke.initial_velocity_max = 5.0
	_smoke.gravity = Vector3(0, 2.0, 0)
	_smoke.scale_amount_min = 0.8; _smoke.scale_amount_max = 1.9
	var s := SphereMesh.new(); s.radius = 0.5; s.height = 1.0; s.radial_segments = 8; s.rings = 4
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.22, 0.20, 0.25, 0.6); m.roughness = 1.0
	s.material = m
	_smoke.mesh = s
	_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smoke.visibility_aabb = AABB(Vector3(-60, -60, -60), Vector3(120, 120, 120))
	_smoke.emitting = false
	add_child(_smoke)

func _build_fallback() -> Node3D:
	var root := Node3D.new()
	var hull_m := StandardMaterial3D.new(); hull_m.albedo_color = Color(0.80, 0.82, 0.86); hull_m.metallic = 0.35; hull_m.roughness = 0.4
	var red_m := StandardMaterial3D.new(); red_m.albedo_color = Color(0.75, 0.06, 0.05); red_m.roughness = 0.4
	var dark_m := StandardMaterial3D.new(); dark_m.albedo_color = Color(0.15, 0.16, 0.20); dark_m.metallic = 0.7; dark_m.roughness = 0.4
	var fus := MeshInstance3D.new()
	var fb := BoxMesh.new(); fb.size = Vector3(1.0, 0.75, 4.4)
	fus.mesh = fb; fus.material_override = hull_m
	root.add_child(fus)
	var nose := MeshInstance3D.new()
	var nc := CylinderMesh.new(); nc.top_radius = 0.07; nc.bottom_radius = 0.42; nc.height = 2.6; nc.radial_segments = 12
	nose.mesh = nc; nose.rotation_degrees.x = -90.0; nose.position = Vector3(0, 0.05, -3.4)
	nose.material_override = hull_m
	root.add_child(nose)
	var can := MeshInstance3D.new()
	var cs := SphereMesh.new(); cs.radius = 0.5; cs.height = 1.0; cs.radial_segments = 16; cs.rings = 8
	can.mesh = cs; can.scale = Vector3(0.75, 0.55, 1.6); can.position = Vector3(0, 0.55, -1.0)
	var gm := StandardMaterial3D.new(); gm.albedo_color = Color(0.02, 0.10, 0.18); gm.metallic = 0.9; gm.roughness = 0.12
	can.material_override = gm
	root.add_child(can)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var pivot := Node3D.new()
			pivot.name = "Wing" + ("TR" if sx > 0 and sz > 0 else "TL" if sx < 0 and sz > 0 else "BR" if sx > 0 else "BL")
			pivot.position = Vector3(sx * 0.45, sz * 0.28, 0.55)
			pivot.rotation.z = deg_to_rad(27.0) * sz * (1.0 if sx > 0 else -1.0) * -1.0
			var w := MeshInstance3D.new()
			var wb := BoxMesh.new(); wb.size = Vector3(2.6, 0.09, 1.25)
			w.mesh = wb; w.position = Vector3(sx * 1.3, 0, 0); w.material_override = hull_m
			pivot.add_child(w)
			var tip := MeshInstance3D.new()
			var tb := BoxMesh.new(); tb.size = Vector3(0.55, 0.11, 1.27)
			tip.mesh = tb; tip.position = Vector3(sx * 2.3, 0, 0); tip.material_override = red_m
			pivot.add_child(tip)
			root.add_child(pivot)
	return root

func reset_ship(pos: Vector3, yaw_deg: float) -> void:
	global_position = pos
	global_transform.basis = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	velocity = -global_transform.basis.z * 30.0
	speed = 30.0
	hull = max_hull; shield = max_shield; heat = 0.0; overheated = false
	boost_energy = 100.0; torpedoes = max_torpedoes; _torp_recharge = 0.0
	alive = true; _since_damage = 99.0; _fire_t = 0.0; _bump_cd = 0.0
	sfoils_open = false; sfoil_amount = 0.0
	is_barrel_rolling = false; _barrel_t = 0.0; barrel_roll_cd = 0.0
	_pitch_vel = 0.0; _yaw_vel = 0.0; _roll_vel = 0.0
	_vis_roll = 0.0; _vis_pitch = 0.0
	if _deflect_sphere: _deflect_sphere.visible = false
	if _model: _model.rotation = Vector3.ZERO
	_apply_sfoils()
	if _model: _model.visible = true
	if _smoke: _smoke.emitting = false
	if _contrail_l: _contrail_l.emitting = false
	if _contrail_r: _contrail_r.emitting = false

func _apply_sfoils() -> void:
	for w in _wings:
		var node: Node3D = w["node"]
		if is_instance_valid(node):
			node.rotation.z = lerpf(0.0, float(w["base_z"]), sfoil_amount)

func toggle_sfoils() -> void:
	sfoils_open = not sfoils_open
	sfoils_changed.emit(sfoils_open)

func take_damage(amount: float, _at_pos: Vector3) -> void:
	if not alive:
		return
	_since_damage = 0.0
	var remaining := amount
	if shield > 0.0:
		var absorbed := minf(shield, remaining)
		shield -= absorbed; remaining -= absorbed
		shield_flash = 0.25
	if remaining > 0.0:
		hull -= remaining
		hull_flash = 0.3
	damaged.emit(amount)
	if hull <= 0.0:
		hull = 0.0
		alive = false
		died.emit()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and active and mouse_steer:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_mouse_acc += event.relative

func _process(delta: float) -> void:
	_time += delta
	if not alive:
		return
	# s-foil animation
	var target_amt := 1.0 if sfoils_open else 0.0
	if not is_equal_approx(sfoil_amount, target_amt):
		sfoil_amount = move_toward(sfoil_amount, target_amt, delta * 2.2)
		_apply_sfoils()
	_flash_decay(delta)
	_since_damage += delta
	if shield < max_shield and _since_damage > 4.0:
		shield = minf(max_shield, shield + 14.0 * delta)
	_bump_cd = maxf(0.0, _bump_cd - delta)
	_torp_t = maxf(0.0, _torp_t - delta)
	if torpedoes < max_torpedoes:
		_torp_recharge += delta
		if _torp_recharge > 6.0:
			_torp_recharge = 0.0; torpedoes += 1
	if autopilot:
		_fly(delta, 0.08, true)
		return
	if not active:
		global_position += velocity * delta
		return
	var pitch_in := 0.0
	var roll_in := 0.0
	var yaw_in := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_DOWN): pitch_in += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_UP): pitch_in -= 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_Q): roll_in -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_E): roll_in += 1.0
	if Input.is_key_pressed(KEY_LEFT): yaw_in -= 1.0
	if Input.is_key_pressed(KEY_RIGHT): yaw_in += 1.0
	if mouse_steer and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw_in += clampf(_mouse_acc.x * 0.012, -2.0, 2.0)
		var my := _mouse_acc.y * (1.0 if invert_y else -1.0)
		pitch_in += clampf(my * 0.012, -2.0, 2.0)
	_mouse_acc = Vector2.ZERO
	var boosting := Input.is_key_pressed(KEY_SHIFT) and boost_energy > 1.0
	var braking := Input.is_key_pressed(KEY_CTRL)
	if boosting:
		boost_energy = maxf(0.0, boost_energy - 34.0 * delta)
	else:
		boost_energy = minf(100.0, boost_energy + 16.0 * delta)
	var base_speed := 68.0 if boosting else (20.0 if braking else 40.0)
	if sfoils_open:
		base_speed *= 0.86
	speed = lerpf(speed, base_speed, clampf(delta * 1.6, 0.0, 1.0))
	var agility := (1.25 if sfoils_open else 1.0) * (0.78 if boosting else 1.0)
	var damp := clampf(delta * 9.5, 0.0, 1.0)
	_pitch_vel = lerpf(_pitch_vel, pitch_in * 1.62 * agility, damp)
	_roll_vel = lerpf(_roll_vel, roll_in * 2.45 * agility, damp)
	_yaw_vel = lerpf(_yaw_vel, yaw_in * 1.24 * agility, damp)
	rotate_object_local(Vector3.RIGHT, _pitch_vel * delta)
	rotate_object_local(Vector3(0, 0, 1), -_roll_vel * delta)
	rotate_object_local(Vector3.UP, -_yaw_vel * delta)
	global_transform.basis = global_transform.basis.orthonormalized()
	# Barrel roll cooldown & trigger (C or Right Mouse Button)
	barrel_roll_cd = maxf(0.0, barrel_roll_cd - delta)
	var c_down := Input.is_key_pressed(KEY_C)
	var rmb_down := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	if (c_down and not _c_was_down) or (rmb_down and not _rmb_was_down):
		var roll_dir := -1.0 if roll_in < -0.1 or yaw_in < -0.1 else 1.0
		trigger_barrel_roll(roll_dir)
	_c_was_down = c_down
	_rmb_was_down = rmb_down
	var barrel_spin := 0.0
	if is_barrel_rolling:
		_barrel_t -= delta
		var prog := clampf(1.0 - _barrel_t / BARREL_ROLL_DURATION, 0.0, 1.0)
		barrel_spin = prog * TAU * -_barrel_dir
		if _deflect_mat:
			_deflect_mat.albedo_color.a = 0.28 * sin(prog * PI) + 0.08
		if _barrel_t <= 0.0:
			is_barrel_rolling = false
			if _deflect_sphere:
				_deflect_sphere.visible = false
	# Visual G-force ship banking inside chase cam
	_vis_roll = lerpf(_vis_roll, clampf(-_yaw_vel * 0.22 - _roll_vel * 0.06, -0.35, 0.35), clampf(delta * 8.0, 0.0, 1.0))
	_vis_pitch = lerpf(_vis_pitch, clampf(_pitch_vel * 0.08, -0.16, 0.16), clampf(delta * 8.0, 0.0, 1.0))
	if _model:
		_model.rotation = Vector3(_vis_pitch, 0.0, _vis_roll + barrel_spin)
	var contrail_on := boosting or is_barrel_rolling or absf(_pitch_vel) > 0.7 or absf(_yaw_vel) > 0.65
	if _contrail_l: _contrail_l.emitting = contrail_on
	if _contrail_r: _contrail_r.emitting = contrail_on
	_fly(delta, boosting, false)
	# weapons
	_fire_t -= delta
	var overdrive := false
	if world_ref and world_ref.get("race_course") != null:
		overdrive = int(world_ref.get("race_course").get("ring_chain")) >= 2
	heat = maxf(0.0, heat - (38.0 if overdrive else 26.0) * delta)
	if overheated and heat < 35.0:
		overheated = false
	locked_target = _acquire_torpedo_target()
	var firing := (Input.is_key_pressed(KEY_SPACE) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)) and not overheated
	if firing and _fire_t <= 0.0:
		_fire_t = 0.11 if sfoils_open else 0.14
		heat += (5.0 if overdrive else 6.5)
		if heat >= 100.0:
			heat = 100.0; overheated = true
		var off: Vector3 = _muzzle_offsets[_muzzle_idx % 4]
		_muzzle_idx += 1
		var muzzle_pos := global_position + global_transform.basis * (off * _model_scale)
		var fwd := -global_transform.basis.z
		var aim_pt := global_position + fwd * 420.0
		# Subtle magnetic ballistic lead convergence when target is within ~6° of the nose
		if locked_target != null and is_instance_valid(locked_target) and bool(locked_target.get("alive")):
			var tp: Vector3 = locked_target.global_position
			var tv := Vector3(locked_target.get("velocity"))
			var dist := global_position.distance_to(tp)
			var lead_pt := tp + tv * clampf(dist / 520.0, 0.0, 0.85)
			var to_lead := (lead_pt - global_position).normalized()
			if fwd.dot(to_lead) > 0.992:
				aim_pt = lead_pt
		fire_laser.emit(muzzle_pos, (aim_pt - muzzle_pos).normalized(), 11.0 if sfoils_open else 8.0)
	if Input.is_key_pressed(KEY_F) and torpedoes > 0 and _torp_t <= 0.0:
		_torp_t = 0.55
		torpedoes -= 1
		var from_pos := global_position + global_transform.basis * Vector3(0, -0.8, 0.5)
		fire_torpedo.emit(from_pos, -global_transform.basis.z, locked_target)
	# toggle s-foils on X edge
	if Input.is_key_pressed(KEY_X) and not _x_was_down:
		toggle_sfoils()
	_x_was_down = Input.is_key_pressed(KEY_X)

var _x_was_down := false

func _acquire_torpedo_target():
	var best_ahead = null
	var best_ahead_score := -1e9
	var best_any = null
	var best_any_score := -1e9
	var fwd := -global_transform.basis.z
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or not e.get("alive"):
			continue
		var to_e: Vector3 = e.global_position - global_position
		var dist := to_e.length()
		if dist > 520.0 or dist < 0.1:
			continue
		var d := fwd.dot(to_e.normalized())
		var score := d * 1000.0 - dist * 0.4
		if d > 0.35 and score > best_ahead_score:
			best_ahead_score = score; best_ahead = e
		if score > best_any_score:
			best_any_score = score; best_any = e
	return best_ahead if best_ahead != null else best_any

func _fly(delta: float, boosting: bool, auto: bool) -> void:
	if auto:
		rotate_object_local(Vector3.UP, -0.16 * delta)
		rotate_object_local(Vector3.RIGHT, sin(_time * 0.5) * 0.10 * delta)
		speed = lerpf(speed, 30.0, delta)
	var desired := -global_transform.basis.z * speed
	velocity = velocity.lerp(desired, clampf(delta * 2.6, 0.0, 1.0))
	global_position += velocity * delta
	if _trail:
		_trail.initial_velocity_max = 11.0 if boosting else 6.5
		_trail.scale_amount_min = 0.55 if boosting else 0.30
	# terrain scrape / ceiling / arena bounds
	if world_ref:
		var th: float = world_ref.call("terrain_height_at", global_position.x, global_position.z)
		if global_position.y < th + 3.2:
			global_position.y = th + 3.2
			if velocity.y < 0.0:
				velocity.y *= -0.25
				_bump(4.0)
		var avoid: Vector3 = world_ref.call("get_avoidance_offset", global_position)
		if avoid.length() > 0.01 and alive:
			global_position += avoid * delta * 6.0
	if global_position.y > 240.0:
		global_position.y = 240.0
		velocity.y = minf(velocity.y, 0.0)
	var flat := Vector2(global_position.x, global_position.z)
	if flat.length() > 660.0:
		var n := flat.normalized()
		global_position.x = n.x * 660.0; global_position.z = n.y * 660.0
		var radial := Vector3(velocity.x, 0, velocity.z).dot(Vector3(n.x, 0, n.y))
		if radial > 0.0:
			velocity -= Vector3(n.x, 0, n.y) * radial
	_smoke.emitting = hull < 38.0

func _bump(dmg: float) -> void:
	if _bump_cd > 0.0:
		return
	_bump_cd = 0.6
	bumped.emit()
	if dmg > 0.0:
		take_damage(dmg, global_position)

func _flash_decay(delta: float) -> void:
	shield_flash = maxf(0.0, shield_flash - delta)
	hull_flash = maxf(0.0, hull_flash - delta)
