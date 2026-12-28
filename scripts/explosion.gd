extends Node3D
## One-shot dramatic multi-piece ship shatter explosion:
## expanding shockwave ring, flash core, fireball + spark + smoke particles,
## dynamic omni light, and 24-38 ship-specific tumbling debris pieces with
## burning ember/smoke trails on the larger chunks.

var _t := 0.0
var _life := 2.6
var _light: OmniLight3D
var _flash: MeshInstance3D
var _flash_mat: StandardMaterial3D
var _shockwave: MeshInstance3D
var _shockwave_mat: StandardMaterial3D
var _debris: Array = []  # {node, vel, spin}
var _intensity := 1.0
var _ship_kind := "generic"
var _hot_color := Color(1.0, 0.45, 0.12)
var _chain_stage := 0
var _extra_rings: Array = []  # {node, mat, t0}

func setup(intensity: float = 1.0, hot_color: Color = Color(1.0, 0.45, 0.12), ship_kind: String = "generic") -> void:
	_intensity = intensity
	_ship_kind = ship_kind
	_hot_color = hot_color
	_life = 3.2 if ship_kind == "boss" else 2.6
	process_mode = Node.PROCESS_MODE_PAUSABLE

	# Bright flash core
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.albedo_color = Color(hot_color.lerp(Color.WHITE, 0.45), 0.95)
	_flash_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flash = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.8 * intensity; sm.height = 3.6 * intensity
	sm.radial_segments = 16; sm.rings = 8
	_flash.mesh = sm
	_flash.material_override = _flash_mat
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flash)

	# Expanding glowing shockwave ring (subtle alpha amber/orange, no blowout)
	_shockwave_mat = StandardMaterial3D.new()
	_shockwave_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shockwave_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shockwave_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shockwave_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_shockwave_mat.albedo_color = Color(hot_color.lerp(Color(1.0, 0.72, 0.24), 0.3), 0.45)
	_shockwave_mat.emission_enabled = true
	_shockwave_mat.emission = hot_color
	_shockwave_mat.emission_energy_multiplier = 1.2
	_shockwave = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.40
	tm.outer_radius = 1.55
	tm.rings = 32
	tm.ring_segments = 8
	_shockwave.mesh = tm
	_shockwave.material_override = _shockwave_mat
	_shockwave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shockwave.rotation = Vector3(randf_range(-0.4, 0.4), randf_range(0, TAU), randf_range(-0.4, 0.4))
	add_child(_shockwave)

	# Fireball, sparks, and billowing dark smoke
	_add_particles(int(85.0 * intensity), 1.05, 30.0, hot_color, 0.36, false)
	_add_particles(int(58.0 * intensity), 0.8, 62.0, Color(1.0, 0.88, 0.45), 0.14, true)
	_add_particles(int(28.0 * intensity), 1.9, 10.5, Color(0.28, 0.24, 0.30, 0.6), 1.05, false)

	# Dynamic flash light
	_light = OmniLight3D.new()
	_light.light_color = hot_color
	_light.light_energy = 4.2 * intensity
	_light.omni_range = 38.0 * intensity
	_light.shadow_enabled = false
	add_child(_light)

	# Multi-piece ship shatter debris (24-38 normal, 40-56 for boss)
	var piece_count := clampi(int(round(42.0 * maxf(intensity, 1.0))), 40, 56) if ship_kind == "boss" else clampi(int(round(26.0 * intensity)), 24, 38)
	var trail_count := clampi(int(round(10.0 * maxf(intensity, 1.0))), 8, 12) if ship_kind == "boss" else clampi(int(round(7.0 * intensity)), 6, 10)
	var rng := RandomNumberGenerator.new()
	rng.seed = randi()

	var hull_mat := StandardMaterial3D.new()
	if ship_kind == "boss":
		hull_mat.albedo_color = Color(0.08, 0.07, 0.11)
	elif ship_kind == "elite":
		hull_mat.albedo_color = Color(0.48, 0.10, 0.12)
	else:
		hull_mat.albedo_color = Color(0.32, 0.35, 0.40)
	hull_mat.metallic = 0.72; hull_mat.roughness = 0.42

	var panel_mat := StandardMaterial3D.new()
	panel_mat.albedo_color = Color(0.07, 0.09, 0.14)
	panel_mat.metallic = 0.8; panel_mat.roughness = 0.32

	var strut_mat := StandardMaterial3D.new()
	strut_mat.albedo_color = Color(0.24, 0.26, 0.30)
	strut_mat.metallic = 0.85; strut_mat.roughness = 0.35

	var crimson_mat := StandardMaterial3D.new()
	crimson_mat.albedo_color = Color(0.42, 0.07, 0.09)
	crimson_mat.metallic = 0.65; crimson_mat.roughness = 0.38

	var glow_mat := StandardMaterial3D.new()
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.albedo_color = hot_color.lerp(Color(1.0, 0.7, 0.25), 0.35)
	glow_mat.emission_enabled = true
	glow_mat.emission = hot_color
	glow_mat.emission_energy_multiplier = 2.6

	var trail_mesh := SphereMesh.new()
	trail_mesh.radius = 0.28; trail_mesh.height = 0.56
	trail_mesh.radial_segments = 6; trail_mesh.rings = 4
	var trail_mat := StandardMaterial3D.new()
	trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail_mat.albedo_color = Color(hot_color.r, hot_color.g, hot_color.b, 0.7)
	trail_mesh.material = trail_mat

	for i in piece_count:
		var is_large := i < trail_count
		var piece := _make_debris_piece(ship_kind, i, rng, intensity, is_large, hull_mat, panel_mat, strut_mat, crimson_mat, glow_mat)
		piece.position = Vector3(rng.randf_range(-1.4, 1.4), rng.randf_range(-1.2, 1.2), rng.randf_range(-1.4, 1.4)) * intensity
		piece.rotation = Vector3(rng.randf_range(0, TAU), rng.randf_range(0, TAU), rng.randf_range(0, TAU))
		add_child(piece)

		if is_large:
			var trail := CPUParticles3D.new()
			trail.amount = 14
			trail.lifetime = 0.65
			trail.local_coords = false
			trail.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINT
			trail.direction = Vector3(0, 1, 0)
			trail.spread = 35.0
			trail.initial_velocity_min = 0.5
			trail.initial_velocity_max = 2.4
			trail.gravity = Vector3(0, 1.2, 0)
			trail.scale_amount_min = 0.45
			trail.scale_amount_max = 1.25
			trail.mesh = trail_mesh
			trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			trail.emitting = true
			piece.add_child(trail)

		var out_dir := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.45, 1.05), rng.randf_range(-1.0, 1.0)).normalized()
		var speed := rng.randf_range(12.0, 34.0) * intensity * (0.9 if is_large else 1.15)
		_debris.append({
			"node": piece,
			"vel": out_dir * speed,
			"spin": Vector3(rng.randf_range(-7.5, 7.5), rng.randf_range(-7.5, 7.5), rng.randf_range(-7.5, 7.5)),
		})

func _make_debris_piece(
	ship_kind: String,
	idx: int,
	rng: RandomNumberGenerator,
	intensity: float,
	is_large: bool,
	hull_mat: Material,
	panel_mat: Material,
	strut_mat: Material,
	crimson_mat: Material,
	glow_mat: Material
) -> MeshInstance3D:
	var d := MeshInstance3D.new()
	d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var s := rng.randf_range(0.75, 1.35) * intensity if is_large else rng.randf_range(0.28, 0.72) * intensity

	match ship_kind:
		"tie", "elite", "boss":
			var kind_roll := idx % 3
			if kind_roll == 0:
				# Hexagonal flat dark solar-panel shard
				var hex := CylinderMesh.new()
				hex.top_radius = s * rng.randf_range(0.7, 1.25)
				hex.bottom_radius = hex.top_radius
				hex.height = maxf(0.08, s * 0.14)
				hex.radial_segments = 6
				d.mesh = hex
				d.material_override = crimson_mat if (ship_kind == "boss" and idx % 6 == 0) else panel_mat
			elif kind_roll == 1:
				# Metallic strut rod
				var rod := CylinderMesh.new()
				rod.top_radius = maxf(0.06, s * 0.12)
				rod.bottom_radius = rod.top_radius
				rod.height = s * rng.randf_range(1.6, 2.8)
				rod.radial_segments = 8
				d.mesh = rod
				d.material_override = strut_mat
			else:
				# Curved gray/crimson hull chunk
				var chunk := BoxMesh.new()
				chunk.size = Vector3(s * rng.randf_range(0.8, 1.5), s * rng.randf_range(0.35, 0.8), s * rng.randf_range(0.6, 1.2))
				d.mesh = chunk
				d.material_override = glow_mat if (idx % 7 == 2) else hull_mat
		"drone":
			var droll := idx % 3
			if droll == 0:
				# Dark crimson fin shard
				var fin := PrismMesh.new()
				fin.size = Vector3(s * rng.randf_range(0.9, 1.7), s * rng.randf_range(0.6, 1.3), maxf(0.1, s * 0.18))
				d.mesh = fin
				d.material_override = crimson_mat
			elif droll == 1:
				# Armored carapace plate
				var plate := BoxMesh.new()
				plate.size = Vector3(s * rng.randf_range(0.9, 1.5), s * 0.3, s * rng.randf_range(0.7, 1.3))
				d.mesh = plate
				d.material_override = panel_mat
			else:
				# Red-hot glowing thruster / core fragment
				var core := SphereMesh.new()
				core.radius = s * rng.randf_range(0.32, 0.58)
				core.height = core.radius * 1.6
				core.radial_segments = 8; core.rings = 5
				d.mesh = core
				d.material_override = glow_mat
		_:
			var groll := idx % 4
			if groll == 0:
				var plate2 := BoxMesh.new()
				plate2.size = Vector3(s * rng.randf_range(0.8, 1.6), s * 0.26, s * rng.randf_range(0.7, 1.3))
				d.mesh = plate2
				d.material_override = hull_mat
			elif groll == 1:
				var fin2 := PrismMesh.new()
				fin2.size = Vector3(s * 1.3, s * 0.85, maxf(0.1, s * 0.2))
				d.mesh = fin2
				d.material_override = panel_mat
			elif groll == 2:
				var rod2 := CylinderMesh.new()
				rod2.top_radius = maxf(0.06, s * 0.12)
				rod2.bottom_radius = rod2.top_radius
				rod2.height = s * 2.0
				rod2.radial_segments = 8
				d.mesh = rod2
				d.material_override = strut_mat
			else:
				var burn := BoxMesh.new()
				burn.size = Vector3(s * 0.65, s * 0.45, s * 0.65)
				d.mesh = burn
				d.material_override = glow_mat
	return d

func _spawn_chain_blast(offset: Vector3, scale_mul: float, col: Color) -> void:
	_add_offset_particles(int(55.0 * _intensity * scale_mul), 0.95, 26.0 * scale_mul, col, 0.42 * scale_mul, false, offset)
	_add_offset_particles(int(36.0 * _intensity * scale_mul), 0.75, 48.0 * scale_mul, Color(1.0, 0.88, 0.42), 0.16, true, offset)
	_add_offset_particles(int(20.0 * _intensity * scale_mul), 1.65, 11.0 * scale_mul, Color(0.24, 0.20, 0.26, 0.55), 1.15, false, offset)
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	rmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	rmat.albedo_color = Color(col.lerp(Color(1.0, 0.8, 0.3), 0.3), 0.48)
	rmat.emission_enabled = true; rmat.emission = col; rmat.emission_energy_multiplier = 1.2
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.40; tm.outer_radius = 1.55; tm.rings = 32; tm.ring_segments = 8
	ring.mesh = tm
	ring.material_override = rmat
	ring.position = offset
	ring.rotation = Vector3(randf_range(-0.5, 0.5), randf_range(0, TAU), randf_range(-0.5, 0.5))
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	_extra_rings.append({"node": ring, "mat": rmat, "t0": _t, "scale": scale_mul})
	if _light:
		_light.light_energy = maxf(_light.light_energy, 4.6 * _intensity)

func _add_particles(amount: int, lifetime: float, speed: float, col: Color, size: float, sparks: bool) -> void:
	_add_offset_particles(amount, lifetime, speed, col, size, sparks, Vector3.ZERO)

func _add_offset_particles(amount: int, lifetime: float, speed: float, col: Color, size: float, sparks: bool, offset: Vector3) -> void:
	# Use CPUParticles3D (avoids OpenGL 3.3 transform-feedback artifacts on AMD Radeon)
	var p := CPUParticles3D.new()
	p.position = offset
	p.amount = maxi(amount, 4)
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-80, -80, -80), Vector3(160, 160, 160))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 1.35 * _intensity
	p.direction = Vector3(0, 1, 0)
	p.spread = 180.0
	p.initial_velocity_min = speed * 0.35
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -6.5 if sparks else -1.5, 0)
	p.damping_min = 1.0
	p.damping_max = 3.0
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size * 1.55
	var mesh := SphereMesh.new()
	mesh.radius = 0.5; mesh.height = 1.0; mesh.radial_segments = 8; mesh.rings = 4
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = Color(col.r, col.g, col.b)
	m.emission_energy_multiplier = 1.8 if sparks else 1.25
	mesh.material = m
	p.mesh = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.emitting = true

func _process(delta: float) -> void:
	_t += delta
	if _ship_kind == "boss":
		if _chain_stage == 0 and _t >= 0.28:
			_chain_stage = 1
			_spawn_chain_blast(Vector3(randf_range(-4.2, 4.2), randf_range(-2.2, 3.0), randf_range(-4.2, 4.2)), 0.92, Color(1.0, 0.30, 0.08))
		elif _chain_stage == 1 and _t >= 0.58:
			_chain_stage = 2
			_spawn_chain_blast(Vector3(randf_range(-5.0, 5.0), randf_range(-2.5, 3.5), randf_range(-5.0, 5.0)), 1.15, Color(1.0, 0.62, 0.16))
	if _light:
		_light.light_energy = maxf(0.0, 4.2 * _intensity * (1.0 - _t * (1.2 if _ship_kind == "boss" else 2.0)))
	if _flash:
		var k := clampf(_t * 4.8, 0.0, 1.0)
		_flash.scale = Vector3.ONE * (0.35 + k * 2.75)
		_flash_mat.albedo_color.a = 0.95 * (1.0 - k)
	if _shockwave:
		var sk := clampf(_t / 0.65, 0.0, 1.0)
		var ease_out := 1.0 - pow(1.0 - sk, 2.6)
		_shockwave.scale = Vector3.ONE * (0.6 + ease_out * 11.5 * _intensity)
		_shockwave_mat.albedo_color.a = 0.45 * (1.0 - sk)
		if sk >= 1.0:
			_shockwave.visible = false
	for er in _extra_rings:
		var rn: MeshInstance3D = er["node"]
		var rm: StandardMaterial3D = er["mat"]
		var age := _t - float(er["t0"])
		var esk := clampf(age / 0.7, 0.0, 1.0)
		var ee := 1.0 - pow(1.0 - esk, 2.5)
		if is_instance_valid(rn):
			rn.scale = Vector3.ONE * (0.6 + ee * 12.0 * _intensity * float(er["scale"]))
			rm.albedo_color.a = 0.48 * (1.0 - esk)
			if esk >= 1.0:
				rn.visible = false
	for d in _debris:
		var node: Node3D = d["node"]
		if is_instance_valid(node):
			var vel: Vector3 = d["vel"]
			vel.y -= 7.8 * delta
			d["vel"] = vel
			node.position += vel * delta
			var sp: Vector3 = d["spin"]
			node.rotation += sp * delta
	if _t > _life:
		queue_free()
