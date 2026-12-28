extends Node3D
## Imperial drone / TIE fighter / elite interceptor AI.
## In race-course mode, squads visibly weave through the energy circle rings
## just ahead of the player with rubber-banded chase pacing and rear-firing
## defense cannons when tailed. Falls back to pursuit AI without a race course.

signal fire_requested(enemy, from_pos, dir)
signal died(enemy)
signal kamikaze(enemy)

var kind := "tie"            # drone | tie | elite | boss
var alive := true
var active := true
var hp := 30.0
var max_hp := 30.0
var shield := 0.0
var max_shield := 0.0
var hit_radius := 4.0
var score_value := 250
var velocity := Vector3.ZERO
var player = null
var world_ref = null
var track_dist := 0.0

var _model: Node3D
var _cruise := 34.0
var _turn := 1.5
var _speed := 20.0
var _fire_cd := 2.0
var _burst_left := 0
var _burst_t := 0.0
var _burst_cd := 1.4
var _burst_rear := false
var _phase := 0.0
var _time := 0.0
var _bank := 0.0
var _flash_t := 0.0
var _flash_mat: StandardMaterial3D
var _smoke: CPUParticles3D
var _muzzle_side := 1.0
var _evade := 5.0
var _preferred := 95.0
var _fire_range := 215.0
var _lane_x := 0.0
var _lane_y := 0.0
var _weave_freq := 1.2
var _track_init := false
var _shield_delay := 0.0
var _boss_mat: StandardMaterial3D

func setup(p_kind: String, model_scene: PackedScene, model_scale: float, p_player, p_world) -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	kind = p_kind
	player = p_player
	world_ref = p_world
	_phase = randf() * TAU
	_lane_x = randf_range(-9.5, 9.5)
	_lane_y = randf_range(-6.5, 7.5)
	_weave_freq = randf_range(0.9, 1.65)
	match kind:
		"drone":
			hp = 8.0; _cruise = 52.0; _turn = 2.6; hit_radius = 2.1; score_value = 100
			_evade = 6.5; _preferred = 56.0; _fire_range = 170.0; _burst_cd = 1.9
		"boss":
			hp = 140.0; shield = 100.0; max_shield = 100.0
			_cruise = 56.0; _turn = 2.4; hit_radius = 6.2; score_value = 1500
			_evade = 4.2; _preferred = 78.0; _fire_range = 260.0; _burst_cd = 0.85
		"elite":
			hp = 70.0; shield = 0.0; max_shield = 0.0
			_cruise = 58.0; _turn = 2.3; hit_radius = 5.6; score_value = 600
			_evade = 3.5; _preferred = 82.0; _fire_range = 240.0; _burst_cd = 1.05
		_:
			hp = 30.0; shield = 0.0; max_shield = 0.0
			_cruise = 54.0; _turn = 1.95; hit_radius = 4.3; score_value = 250
			_evade = 5.0; _preferred = 72.0; _fire_range = 215.0; _burst_cd = 1.5
	max_hp = hp
	_speed = _cruise * 0.72
	_fire_cd = randf_range(0.9, 2.2)
	if model_scene and kind != "drone":
		_model = model_scene.instantiate()
	else:
		_model = _build_fallback()
	_model.scale = Vector3.ONE * model_scale
	add_child(_model)
	if kind == "boss":
		_boss_mat = StandardMaterial3D.new()
		_boss_mat.albedo_color = Color(0.06, 0.06, 0.09)
		_boss_mat.metallic = 0.90; _boss_mat.roughness = 0.24
		_boss_mat.emission_enabled = true
		_boss_mat.emission = Color(0.85, 0.16, 0.06)
		_boss_mat.emission_energy_multiplier = 0.85
		_apply_override(_model, _boss_mat)
		# Armored crimson-gold wingtrim rings for unmistakable Ace silhouette
		var trim_mat := StandardMaterial3D.new()
		trim_mat.albedo_color = Color(0.88, 0.62, 0.14)
		trim_mat.metallic = 0.85; trim_mat.roughness = 0.22
		trim_mat.emission_enabled = true; trim_mat.emission = Color(0.92, 0.22, 0.06)
		trim_mat.emission_energy_multiplier = 0.9
		for sx in [-1.0, 1.0]:
			var bar := MeshInstance3D.new()
			var bm := BoxMesh.new(); bm.size = Vector3(0.28, 3.3, 0.55)
			bar.mesh = bm; bar.position = Vector3(sx * 1.95, 0, 0)
			bar.material_override = trim_mat
			bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_model.add_child(bar)
	elif kind == "elite":
		var em := StandardMaterial3D.new()
		em.albedo_color = Color(0.55, 0.08, 0.10); em.metallic = 0.65; em.roughness = 0.35
		em.emission_enabled = true; em.emission = Color(0.5, 0.03, 0.05); em.emission_energy_multiplier = 0.7
		_apply_override(_model, em)
	# damage flash overlay material
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.albedo_color = Color(1, 1, 1, 0.65)
	_flash_mat.emission_enabled = true; _flash_mat.emission = Color(1, 1, 1); _flash_mat.emission_energy_multiplier = 2.0
	add_to_group("enemies")
	# orient along track if available, otherwise face the player
	var course = _get_course()
	if course != null:
		track_dist = float(course.call("find_closest_dist", global_position))
		_track_init = true
		var fwd_t: Vector3 = course.call("sample_tangent", track_dist)
		if fwd_t.length_squared() > 0.001:
			global_transform.basis = Basis.looking_at(fwd_t.normalized(), Vector3.UP)
			velocity = -global_transform.basis.z * _speed
	elif player:
		var d: Vector3 = player.global_position - global_position
		if d.length() > 0.1:
			global_transform.basis = Basis.looking_at(d.normalized(), Vector3.UP)
			velocity = -global_transform.basis.z * _speed

func _get_course():
	if not world_ref or not is_instance_valid(world_ref):
		return null
	var course = world_ref.get("race_course")
	if course == null or not is_instance_valid(course):
		return null
	var tl = course.get("total_length")
	if tl == null or float(tl) <= 10.0:
		return null
	return course

func _apply_override(node: Node, m: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = m
	for c in node.get_children():
		_apply_override(c, m)

func _set_flash(on: bool) -> void:
	_set_flash_rec(_model, on)

func _set_flash_rec(node: Node, on: bool) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_overlay = _flash_mat if on else null
	for c in node.get_children():
		_set_flash_rec(c, on)

func _build_fallback() -> Node3D:
	var root := Node3D.new()
	var hull := StandardMaterial3D.new()
	hull.albedo_color = Color(0.18, 0.21, 0.26)
	hull.metallic = 0.78; hull.roughness = 0.34
	var crimson := StandardMaterial3D.new()
	crimson.albedo_color = Color(0.62, 0.09, 0.12)
	crimson.metallic = 0.62; crimson.roughness = 0.38
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.36, 0.40, 0.46)
	metal.metallic = 0.85; metal.roughness = 0.28
	var red_glow := StandardMaterial3D.new()
	red_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	red_glow.albedo_color = Color(1.0, 0.18, 0.14)
	red_glow.emission_enabled = true
	red_glow.emission = Color(1.0, 0.16, 0.10)
	red_glow.emission_energy_multiplier = 2.0
	var blue_glow := StandardMaterial3D.new()
	blue_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	blue_glow.albedo_color = Color(0.28, 0.78, 1.0)
	blue_glow.emission_enabled = true
	blue_glow.emission = Color(0.22, 0.72, 1.0)
	blue_glow.emission_energy_multiplier = 1.8

	if kind == "drone":
		# Sleek stealth interceptor drone (faces -Z)
		var core := MeshInstance3D.new()
		var cm := BoxMesh.new(); cm.size = Vector3(1.15, 0.56, 2.15)
		core.mesh = cm; core.material_override = hull
		root.add_child(core)

		var nose := MeshInstance3D.new()
		var nm := PrismMesh.new(); nm.size = Vector3(0.95, 0.48, 1.15)
		nose.mesh = nm; nose.rotation_degrees.x = -90.0; nose.position = Vector3(0, 0, -1.55)
		nose.material_override = hull
		root.add_child(nose)

		var canopy := MeshInstance3D.new()
		var cap := BoxMesh.new(); cap.size = Vector3(0.72, 0.24, 1.2)
		canopy.mesh = cap; canopy.position = Vector3(0, 0.34, -0.15)
		canopy.material_override = crimson
		root.add_child(canopy)

		# Swept angular wings + crimson leading trim + vertical tips
		for sx in [-1.0, 1.0]:
			var wing := MeshInstance3D.new()
			var wm := BoxMesh.new(); wm.size = Vector3(2.2, 0.12, 1.15)
			wing.mesh = wm; wing.position = Vector3(sx * 1.45, -0.02, 0.25)
			wing.rotation_degrees = Vector3(0, sx * 24.0, sx * -10.0)
			wing.material_override = hull
			root.add_child(wing)

			var trim := MeshInstance3D.new()
			var tm := BoxMesh.new(); tm.size = Vector3(2.15, 0.14, 0.22)
			trim.mesh = tm; trim.position = Vector3(sx * 1.45, 0.0, -0.22)
			trim.rotation_degrees = Vector3(0, sx * 24.0, sx * -10.0)
			trim.material_override = crimson
			root.add_child(trim)

			var fin := MeshInstance3D.new()
			var fm := BoxMesh.new(); fm.size = Vector3(0.10, 0.72, 0.85)
			fin.mesh = fm; fin.position = Vector3(sx * 2.38, 0.24, 0.55)
			fin.rotation_degrees = Vector3(-16.0, sx * 12.0, sx * 22.0)
			fin.material_override = crimson
			root.add_child(fin)

		# 3-lens glowing red front sensor array
		for ox in [-0.28, 0.0, 0.28]:
			var eye := MeshInstance3D.new()
			var em := SphereMesh.new(); em.radius = 0.09 if ox != 0.0 else 0.12
			em.height = em.radius * 2.0; em.radial_segments = 8; em.rings = 5
			eye.mesh = em; eye.position = Vector3(ox, 0.02, -1.62 if ox == 0.0 else -1.42)
			eye.material_override = red_glow
			root.add_child(eye)

		# Twin rear ion thruster ports
		for sx in [-0.36, 0.36]:
			var nozzle := MeshInstance3D.new()
			var nzm := CylinderMesh.new(); nzm.top_radius = 0.22; nzm.bottom_radius = 0.18; nzm.height = 0.36; nzm.radial_segments = 10
			nozzle.mesh = nzm; nozzle.rotation_degrees.x = 90.0; nozzle.position = Vector3(sx, -0.02, 1.18)
			nozzle.material_override = metal
			root.add_child(nozzle)

			var glow := MeshInstance3D.new()
			var gm := SphereMesh.new(); gm.radius = 0.15; gm.height = 0.26; gm.radial_segments = 8; gm.rings = 5
			glow.mesh = gm; glow.position = Vector3(sx, -0.02, 1.34)
			glow.material_override = blue_glow
			root.add_child(glow)

		# Prominent twin-barrel rear-facing defense blaster turret aimed aft (+Z)
		var turret := MeshInstance3D.new()
		var turm := CylinderMesh.new(); turm.top_radius = 0.24; turm.bottom_radius = 0.28; turm.height = 0.26; turm.radial_segments = 8
		turret.mesh = turm; turret.position = Vector3(0, 0.32, 0.72)
		turret.material_override = metal
		root.add_child(turret)
		for bx in [-0.11, 0.11]:
			var barrel := MeshInstance3D.new()
			var bm := CylinderMesh.new(); bm.top_radius = 0.045; bm.bottom_radius = 0.055; bm.height = 0.92; bm.radial_segments = 6
			barrel.mesh = bm; barrel.rotation_degrees.x = 90.0; barrel.position = Vector3(bx, 0.34, 1.24)
			barrel.material_override = red_glow if bx == 0.0 else metal
			root.add_child(barrel)
	else:
		var b := MeshInstance3D.new()
		var s := SphereMesh.new(); s.radius = 1.0; s.height = 2.0; s.radial_segments = 16; s.rings = 8
		b.mesh = s; b.material_override = hull
		root.add_child(b)
		for sx in [-1.0, 1.0]:
			var p := MeshInstance3D.new()
			var cm := CylinderMesh.new(); cm.top_radius = 1.8; cm.bottom_radius = 1.8; cm.height = 0.14; cm.radial_segments = 6
			p.mesh = cm; p.rotation_degrees.z = 90.0; p.position = Vector3(sx * 2.4, 0, 0)
			var pm := StandardMaterial3D.new(); pm.albedo_color = Color(0.06, 0.08, 0.13); pm.metallic = 0.7; pm.roughness = 0.35
			p.material_override = pm
			root.add_child(p)
	return root

func take_damage(amount: float, _at_pos: Vector3) -> void:
	if not alive:
		return
	var rem := amount
	if max_shield > 0.0:
		_shield_delay = 4.5
		if shield > 0.0:
			var absorbed := minf(shield, rem)
			shield -= absorbed
			rem -= absorbed
	if rem > 0.0:
		hp -= rem
	_flash_t = 0.09
	_set_flash(true)
	if hp < max_hp * 0.35:
		if _smoke == null:
			_smoke = CPUParticles3D.new()
			_smoke.amount = 18; _smoke.lifetime = 0.8; _smoke.local_coords = false
			_smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE; _smoke.emission_sphere_radius = 0.7
			_smoke.direction = Vector3(0, 0, 1); _smoke.spread = 22.0
			_smoke.initial_velocity_min = 1.0; _smoke.initial_velocity_max = 3.2
			_smoke.gravity = Vector3(0, 1.5, 0)
			_smoke.scale_amount_min = 0.65; _smoke.scale_amount_max = 1.4
			var ssm := SphereMesh.new(); ssm.radius = 0.42; ssm.height = 0.84; ssm.radial_segments = 8; ssm.rings = 4
			var smm := StandardMaterial3D.new()
			smm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			smm.albedo_color = Color(0.32, 0.28, 0.34, 0.48); smm.roughness = 1.0
			ssm.material = smm
			_smoke.mesh = ssm
			_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_smoke.visibility_aabb = AABB(Vector3(-30, -30, -30), Vector3(60, 60, 60))
			add_child(_smoke)
		_smoke.emitting = true
	if hp <= 0.0:
		alive = false
		died.emit(self)

func _muzzle_pos() -> Vector3:
	var fwd := -global_transform.basis.z
	var right := global_transform.basis.x
	var down := -global_transform.basis.y
	var off := hit_radius * (1.55 if kind != "drone" else 0.6)
	_muzzle_side = -_muzzle_side
	return global_position + fwd * hit_radius * 0.9 + right * off * _muzzle_side + down * (hit_radius * 0.35)

func _rear_muzzle_pos() -> Vector3:
	var fwd := -global_transform.basis.z
	var right := global_transform.basis.x
	var off := hit_radius * (0.45 if kind != "drone" else 0.32)
	_muzzle_side = -_muzzle_side
	return global_position - fwd * hit_radius * 0.9 + right * off * _muzzle_side

func _signed_track_diff(from_d: float, to_d: float, total_len: float) -> float:
	var diff := fposmod(to_d - from_d, total_len)
	if diff > total_len * 0.5:
		diff -= total_len
	return diff

func _process(delta: float) -> void:
	if not alive or not active:
		return
	if not player or not is_instance_valid(player) or not player.get("alive"):
		return
	_time += delta
	if max_shield > 0.0 and shield < max_shield:
		if _shield_delay > 0.0:
			_shield_delay -= delta
		else:
			shield = minf(max_shield, shield + 10.0 * delta)
	if _boss_mat:
		_boss_mat.emission_energy_multiplier = 0.65 + sin(_time * 4.5) * 0.35
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0:
			_set_flash(false)

	var p_pos: Vector3 = player.global_position
	var p_vel: Vector3 = player.get("velocity")
	var my_pos := global_position
	var to_p: Vector3 = p_pos - my_pos
	var dist := to_p.length()
	var predicted := p_pos + p_vel * clampf(dist / 320.0, 0.0, 0.9)

	var course = _get_course()
	var desired := Vector3.FORWARD
	var want_speed := _cruise

	if course != null:
		var total_len: float = float(course.get("total_length"))
		if not _track_init:
			track_dist = float(course.call("find_closest_dist", my_pos))
			_track_init = true
		else:
			# Snap smoothly to closest track progress to avoid drift
			var closest := float(course.call("find_closest_dist", my_pos))
			track_dist = fposmod(track_dist + _signed_track_diff(track_dist, closest, total_len) * clampf(delta * 3.0, 0.0, 1.0), total_len)
		var player_dist := float(course.call("find_closest_dist", p_pos))
		var ahead_dist := _signed_track_diff(player_dist, track_dist, total_len)

		# Lead band keeps enemies close and clearly visible in front of the player
		var min_lead := 38.0
		var max_lead := 85.0
		if kind == "tie":
			min_lead = 48.0; max_lead = 105.0
		elif kind == "boss":
			min_lead = 52.0; max_lead = 110.0
		elif kind == "elite":
			min_lead = 55.0; max_lead = 115.0

		var p_speed := p_vel.length()
		var base_pace := maxf(_cruise, p_speed * 0.92)
		if ahead_dist > max_lead:
			# Far ahead: slow right down so player catches up fast
			var excess := clampf((ahead_dist - max_lead) / 80.0, 0.0, 1.0)
			want_speed = lerpf(base_pace * 0.62, maxf(20.0, base_pace * 0.34), excess)
		elif ahead_dist < 26.0:
			# Too close or behind player: surge forward to weave back ahead
			var deficit := clampf((26.0 - ahead_dist) / 70.0, 0.0, 1.0)
			want_speed = maxf(base_pace * 1.48, p_speed * 1.42) + deficit * 32.0
		elif ahead_dist < min_lead:
			want_speed = maxf(base_pace * 1.18, p_speed * 1.12)
		else:
			# Inside the sweet-spot dogfight zone: pace the player smoothly
			want_speed = lerpf(base_pace * 0.92, base_pace * 1.08, 1.0 - (ahead_dist - min_lead) / maxf(max_lead - min_lead, 1.0))

		# Aim toward a weaving lane point ahead along the race spline
		var look_dist := track_dist + clampf(28.0 + want_speed * 0.35, 34.0, 62.0)
		var target_pt: Vector3 = course.call("sample_pos", look_dist)
		var target_tan: Vector3 = course.call("sample_tangent", look_dist)
		var lane_right := target_tan.cross(Vector3.UP)
		if lane_right.length_squared() < 0.0001:
			lane_right = Vector3.RIGHT
		else:
			lane_right = lane_right.normalized()
		var lane_up := lane_right.cross(target_tan).normalized()
		var weave_x := sin(_time * _weave_freq + _phase) * _evade
		var weave_y := cos(_time * (_weave_freq * 1.35) + _phase * 1.7) * (_evade * 0.65)
		target_pt += lane_right * clampf(_lane_x + weave_x, -13.0, 13.0)
		target_pt += lane_up * clampf(_lane_y + weave_y, -9.0, 10.0)
		desired = (target_pt - my_pos).normalized()
		track_dist = fposmod(track_dist + want_speed * delta * 0.85, total_len)
	else:
		# Classic pursuit fallback when no race course exists
		var aim_pt := predicted
		if kind != "drone":
			var ahead: Vector3 = predicted - player.global_transform.basis.z * 18.0
			aim_pt = predicted.lerp(ahead, 0.55)
		aim_pt += global_transform.basis.x * sin(_time * 1.7 + _phase) * _evade
		aim_pt += global_transform.basis.y * cos(_time * 2.3 + _phase * 1.7) * _evade * 0.7
		desired = (aim_pt - my_pos).normalized()
		if dist < _preferred * 0.55 and kind != "drone":
			var tangent := global_transform.basis.x * (1.0 if sin(_phase) > 0.0 else -1.0)
			desired = (desired * 0.35 + tangent).normalized()
		want_speed = _cruise * (1.75 if dist > 280.0 else (0.85 if dist < 70.0 else 1.0))

	# world avoidance + bounds + terrain floor
	if world_ref:
		var avoid: Vector3 = world_ref.call("get_avoidance_offset", my_pos)
		if avoid.length() > 0.001:
			desired = (desired + avoid.normalized() * minf(avoid.length(), 1.6) * 1.4).normalized()
		var th: float = world_ref.call("terrain_height_at", my_pos.x, my_pos.z)
		if my_pos.y < th + 14.0:
			desired = (desired + Vector3.UP * 1.8).normalized()
	var flat := Vector2(my_pos.x, my_pos.z)
	if flat.length() > 560.0:
		desired = (desired + Vector3(-my_pos.x, 0, -my_pos.z).normalized() * 1.8).normalized()
	if my_pos.y > 215.0:
		desired = (desired + Vector3.DOWN * 1.2).normalized()

	# turn toward desired (guard against degenerate zero/collinear vectors)
	var fwd := -global_transform.basis.z
	if desired.length_squared() < 0.0001:
		desired = fwd if fwd.length_squared() > 0.0001 else Vector3.FORWARD
	else:
		desired = desired.normalized()
	var up_hint := Vector3.UP
	if absf(desired.dot(Vector3.UP)) > 0.95:
		up_hint = Vector3.RIGHT
	var target_basis := Basis.looking_at(desired, up_hint)
	var k := clampf(_turn * delta, 0.0, 1.0)
	var nb := global_transform.basis.slerp(target_basis, k)
	# banking roll from lateral turn error
	var lat := fwd.cross(desired).dot(global_transform.basis.y)
	_bank = lerpf(_bank, clampf(lat * 2.6, -1.15, 1.15), clampf(delta * 4.2, 0.0, 1.0))
	nb = nb * Basis(Vector3(0, 0, 1), _bank)
	global_transform.basis = nb.orthonormalized()

	_speed = lerpf(_speed, want_speed, clampf(delta * 2.2, 0.0, 1.0))
	velocity = velocity.lerp(-global_transform.basis.z * _speed, clampf(delta * 3.5, 0.0, 1.0))
	global_position += velocity * delta

	# visuals: crisp sleek banking/roll for drones so their silhouette stays awesome
	if _model:
		if kind == "drone":
			_model.rotation.z = sin(_time * 4.2 + _phase) * 0.28 + _bank * 0.35
			_model.rotation.x = sin(_time * 2.7 + _phase * 1.3) * 0.06
			_model.rotation.y = cos(_time * 3.1 + _phase) * 0.08
		else:
			_model.rotation.z = sin(_time * 2.1 + _phase) * 0.06

	# firing bursts (forward OR rear-firing defense cannons when tailed!)
	_fire_cd -= delta
	if _burst_left > 0:
		_burst_t -= delta
		if _burst_t <= 0.0 and dist < _fire_range:
			_burst_t = 0.11 if kind == "boss" else (0.16 if _burst_rear else 0.15)
			_burst_left -= 1
			var spread: float = 0.0
			if _burst_rear:
				spread = 11.0 if kind == "drone" else (6.5 if kind == "tie" else (3.8 if kind == "boss" else 4.5))
			else:
				spread = 10.0 if kind == "drone" else (4.0 if kind == "tie" else (2.2 if kind == "boss" else 2.0))
			var lead := predicted + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * spread
			var muzzle := _rear_muzzle_pos() if _burst_rear else _muzzle_pos()
			var dir := (lead - muzzle).normalized()
			fire_requested.emit(self, muzzle, dir)
	elif _fire_cd <= 0.0 and dist < _fire_range:
		var to_dir := to_p.normalized()
		var dot_fwd := fwd.dot(to_dir)
		if dot_fwd < 0.25 and dist >= 22.0 and dist <= (210.0 if kind == "boss" else 170.0):
			# Rear defense turret fires backwards at the chasing player!
			_burst_rear = true
			_burst_left = 3 if kind == "boss" else (randi_range(2, 4) if kind == "drone" else (randi_range(3, 5) if kind == "tie" else randi_range(4, 6)))
			_burst_t = 0.0
			_fire_cd = _burst_cd * randf_range(0.75, 1.3)
		elif dot_fwd > 0.85:
			# Forward cannons
			_burst_rear = false
			_burst_left = 3 if kind == "boss" else (randi_range(3, 6) if kind != "elite" else randi_range(5, 8))
			_burst_t = 0.0
			_fire_cd = _burst_cd * randf_range(0.8, 1.5)
		else:
			_fire_cd = 0.25

	# drone kamikaze only on direct collision
	if kind == "drone" and dist < 5.5:
		alive = false
		kamikaze.emit(self)
