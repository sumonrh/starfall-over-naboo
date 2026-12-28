extends Node3D
## Star Wars-style long plasma laser bolt or true guided homing missile.
## Moves itself, acquires/re-acquires targets mid-flight for missiles, checks
## sphere/proximity hits against enemies/player/obstacles, and emits signals.

signal struck(target, damage, at_pos, is_torpedo)
signal world_hit(at_pos, is_torpedo)
signal deflected(at_pos)

var velocity := Vector3.ZERO
var damage := 10.0
var from_player := true
var is_torpedo := false
var target = null            # homing target (enemy node) for torpedoes
var world_ref = null         # main scene: terrain_height_at(), obstacles array
var life := 2.2
var _age := 0.0
var _dead := false
var _model: Node3D
var _outer_sheath: MeshInstance3D
var _halo_sheath: MeshInstance3D
var _plume: MeshInstance3D
var _light: OmniLight3D
var _bank := 0.0

func setup(from_pos: Vector3, dir: Vector3, dmg: float, from_pl: bool, torpedo: bool = false, home_target = null) -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	global_position = from_pos
	damage = dmg
	from_player = from_pl
	is_torpedo = torpedo
	target = home_target
	var d := dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	var up := Vector3.UP if absf(d.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	global_transform.basis = Basis.looking_at(d, up)
	velocity = d * (165.0 if torpedo else (520.0 if from_pl else 360.0))
	life = 9.0 if torpedo else 2.2
	_model = build_model(torpedo, from_pl)
	add_child(_model)
	if torpedo:
		_add_trail()
		_add_missile_light()
	else:
		# Start slightly compressed for rapid muzzle-extension stretch-in
		_model.scale = Vector3(1.0, 1.0, 0.25)

func _glow_mat(col: Color, energy: float, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(col, alpha)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func build_model(torpedo: bool, from_pl: bool) -> Node3D:
	var root := Node3D.new()
	if torpedo:
		# Sleek guided homing missile fuselage (faces -Z)
		var hull_mat := StandardMaterial3D.new()
		hull_mat.albedo_color = Color(0.88, 0.89, 0.91)
		hull_mat.metallic = 0.65; hull_mat.roughness = 0.30
		var dark_mat := StandardMaterial3D.new()
		dark_mat.albedo_color = Color(0.22, 0.25, 0.30)
		dark_mat.metallic = 0.80; dark_mat.roughness = 0.32
		var fin_mat := StandardMaterial3D.new()
		fin_mat.albedo_color = Color(0.75, 0.14, 0.10)
		fin_mat.metallic = 0.55; fin_mat.roughness = 0.38

		var body := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.18; cm.bottom_radius = 0.24; cm.height = 2.3; cm.radial_segments = 12
		body.mesh = cm
		body.rotation_degrees.x = 90.0
		body.material_override = hull_mat
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(body)

		# Gunmetal mid-band collar
		var collar := MeshInstance3D.new()
		var colm := CylinderMesh.new()
		colm.top_radius = 0.225; colm.bottom_radius = 0.235; colm.height = 0.38; colm.radial_segments = 12
		collar.mesh = colm
		collar.rotation_degrees.x = 90.0
		collar.position = Vector3(0, 0, -0.35)
		collar.material_override = dark_mat
		collar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(collar)

		# Glowing red-orange warhead nose
		var nose := MeshInstance3D.new()
		var nm := CylinderMesh.new()
		nm.top_radius = 0.04; nm.bottom_radius = 0.20; nm.height = 0.72; nm.radial_segments = 12
		nose.mesh = nm
		nose.rotation_degrees.x = 90.0
		nose.position = Vector3(0, 0, -1.48)
		nose.material_override = _glow_mat(Color(1.0, 0.34, 0.08), 3.4, 0.98)
		nose.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(nose)

		var tip := MeshInstance3D.new()
		var hs := SphereMesh.new(); hs.radius = 0.12; hs.height = 0.24; hs.radial_segments = 8; hs.rings = 5
		tip.mesh = hs; tip.position = Vector3(0, 0, -1.82)
		tip.material_override = _glow_mat(Color(1.0, 0.72, 0.24), 4.0)
		tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(tip)

		# 4 cruciform tail fins
		for i in 4:
			var ang := float(i) * (PI * 0.5)
			var fin_piv := Node3D.new()
			fin_piv.rotation.z = ang
			var fin := MeshInstance3D.new()
			var fb := BoxMesh.new(); fb.size = Vector3(0.055, 0.62, 0.58)
			fin.mesh = fb
			fin.position = Vector3(0, 0.34, 0.86)
			fin.material_override = fin_mat if (i % 2 == 0) else dark_mat
			fin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			fin_piv.add_child(fin)
			root.add_child(fin_piv)

		# Nozzle ring + fiery exhaust plume
		var nozzle := MeshInstance3D.new()
		var nzm := CylinderMesh.new()
		nzm.top_radius = 0.18; nzm.bottom_radius = 0.22; nzm.height = 0.28; nzm.radial_segments = 10
		nozzle.mesh = nzm
		nozzle.rotation_degrees.x = 90.0
		nozzle.position = Vector3(0, 0, 1.24)
		nozzle.material_override = dark_mat
		nozzle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(nozzle)

		_plume = MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.02; pm.bottom_radius = 0.26; pm.height = 1.65; pm.radial_segments = 10
		_plume.mesh = pm
		_plume.rotation_degrees.x = -90.0
		_plume.position = Vector3(0, 0, 2.15)
		_plume.material_override = _glow_mat(Color(1.0, 0.62, 0.18), 3.6, 0.88)
		_plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(_plume)
	else:
		# Iconic long Star Wars plasma laser bolt:
		# Player = vibrant crimson-red (14.5m), Enemy = vivid Imperial emerald-green (12.5m)
		var bolt_len := 14.5 if from_pl else 12.5
		var col := Color(1.0, 0.16, 0.10) if from_pl else Color(0.20, 1.0, 0.32)

		# Soft wide outer halo layer
		_halo_sheath = MeshInstance3D.new()
		var hm := CylinderMesh.new()
		hm.top_radius = 0.30; hm.bottom_radius = 0.18; hm.height = bolt_len * 1.06; hm.radial_segments = 8
		_halo_sheath.mesh = hm
		_halo_sheath.rotation_degrees.x = 90.0
		_halo_sheath.material_override = _glow_mat(col, 1.9, 0.28)
		_halo_sheath.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(_halo_sheath)

		# Saturated crimson / emerald plasma outer sheath (slightly tapered tip -> tail)
		_outer_sheath = MeshInstance3D.new()
		var om := CylinderMesh.new()
		om.top_radius = 0.145; om.bottom_radius = 0.085; om.height = bolt_len; om.radial_segments = 8
		_outer_sheath.mesh = om
		_outer_sheath.rotation_degrees.x = 90.0
		_outer_sheath.material_override = _glow_mat(col, 2.8, 0.82)
		_outer_sheath.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(_outer_sheath)

		# Blinding white-hot inner core
		var core := MeshInstance3D.new()
		var cm2 := CylinderMesh.new()
		cm2.top_radius = 0.058; cm2.bottom_radius = 0.032; cm2.height = bolt_len * 0.94; cm2.radial_segments = 6
		core.mesh = cm2
		core.rotation_degrees.x = 90.0
		core.material_override = _glow_mat(Color(1.0, 0.98, 0.95), 4.2, 0.98)
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(core)

		# Bright plasma head flare at tip
		var head := MeshInstance3D.new()
		var hs := SphereMesh.new(); hs.radius = 0.18; hs.height = 0.42; hs.radial_segments = 8; hs.rings = 5
		head.mesh = hs
		head.position = Vector3(0, 0, -bolt_len * 0.48)
		head.material_override = _glow_mat(col.lerp(Color.WHITE, 0.55), 3.6, 0.9)
		head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(head)
	return root

func _add_missile_light() -> void:
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.56, 0.20)
	_light.light_energy = 2.8
	_light.omni_range = 24.0
	_light.shadow_enabled = false
	_light.position = Vector3(0, 0, 1.45)
	add_child(_light)

func _add_trail() -> void:
	# Dense billowing white-amber smoke & glowing ember exhaust trail
	var p := CPUParticles3D.new()
	p.amount = 70
	p.lifetime = 0.85
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.22
	p.direction = Vector3(0, 0, 1)
	p.spread = 14.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 9.0
	p.gravity = Vector3(0, 0.6, 0)
	p.scale_amount_min = 0.55
	p.scale_amount_max = 1.65
	p.position = Vector3(0, 0, 1.55)
	var s := SphereMesh.new(); s.radius = 0.28; s.height = 0.56; s.radial_segments = 8; s.rings = 4
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tm.albedo_color = Color(1.0, 0.86, 0.66, 0.72)
	s.material = tm
	p.mesh = s
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-50, -50, -50), Vector3(100, 100, 100))
	add_child(p)
	p.emitting = true

func _acquire_target():
	var fwd := -global_transform.basis.z
	var best = null
	var best_score := INF
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or not e.get("alive"):
			continue
		var rel: Vector3 = e.global_position - global_position
		var dist := rel.length()
		if dist > 550.0 or dist < 0.5:
			continue
		var dot := fwd.dot(rel / dist)
		var score := dist * (0.75 if dot > 0.35 else (1.15 if dot > -0.1 else 1.85))
		if score < best_score:
			best_score = score
			best = e
	return best

func _kill() -> void:
	if _dead:
		return
	_dead = true
	queue_free()

func _check_hit(step_len: float) -> bool:
	var pos := global_position
	# enemies (player shots / guided missiles) or player (enemy shots)
	if from_player:
		for e in get_tree().get_nodes_in_group("enemies"):
			if not is_instance_valid(e) or not e.get("alive"):
				continue
			var r: float = float(e.get("hit_radius"))
			var extra := 2.2 if is_torpedo else 0.0
			if pos.distance_to(e.global_position) < r + extra + step_len * 0.6:
				struck.emit(e, damage, pos, is_torpedo)
				return true
	else:
		var pl := get_tree().get_first_node_in_group("player")
		if pl and is_instance_valid(pl) and pl.get("alive"):
			if pos.distance_to(pl.global_position) < 3.4 + step_len * 0.6:
				if bool(pl.get("is_barrel_rolling")):
					# Barrel roll deflector shield bounces incoming enemy lasers back out!
					from_player = true
					damage = maxf(damage * 2.0, 14.0)
					var ref_n: Vector3 = (pos - pl.global_position).normalized()
					if ref_n.length_squared() < 0.001:
						ref_n = Vector3.UP
					var bdir := velocity.normalized().bounce(ref_n)
					var spd := maxf(velocity.length() * 1.15, 420.0)
					velocity = bdir * spd
					var bup := Vector3.UP if absf(bdir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
					global_transform.basis = Basis.looking_at(bdir, bup)
					_age = 0.0
					global_position = pl.global_position + ref_n * 4.5
					deflected.emit(pos)
					return false
				struck.emit(pl, damage, pos, false)
				return true
	# terrain + obstacles
	if world_ref:
		var th: float = world_ref.call("terrain_height_at", pos.x, pos.z)
		if pos.y < th + 0.4:
			world_hit.emit(pos, is_torpedo)
			return true
		var obs: Array = world_ref.get("obstacles")
		if obs:
			for o in obs:
				var op: Vector3 = o["pos"]; var orad: float = o["radius"]
				if pos.distance_to(op) < orad + step_len * 0.5:
					world_hit.emit(pos, is_torpedo)
					return true
	return false

func _process(delta: float) -> void:
	if _dead:
		return
	_age += delta
	if _age > life:
		_kill()
		return

	if is_torpedo:
		# Acquire / re-acquire closest live enemy mid-flight if target is lost
		if target == null or not is_instance_valid(target) or not target.get("alive"):
			target = _acquire_target()
		var fwd := -global_transform.basis.z
		var want_dir := fwd
		var spd := clampf(velocity.length() + 260.0 * delta, 165.0, 360.0)
		if target != null and is_instance_valid(target) and target.get("alive"):
			var tp: Vector3 = target.global_position
			var e_vel := Vector3(target.get("velocity"))
			var dist := global_position.distance_to(tp)
			var lead_t := clampf(dist / maxf(spd, 165.0), 0.0, 0.85)
			var lead := tp + e_vel * lead_t
			want_dir = (lead - global_position).normalized()
		if want_dir.length_squared() < 0.0001:
			want_dir = fwd if fwd.length_squared() > 0.0001 else Vector3.FORWARD
		else:
			want_dir = want_dir.normalized()
		var up := Vector3.UP if absf(want_dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
		var nb := Basis.looking_at(want_dir, up)
		var turned := global_transform.basis.slerp(nb, clampf(delta * 8.0, 0.0, 1.0))
		var lat := fwd.cross(want_dir).dot(global_transform.basis.y)
		_bank = lerpf(_bank, clampf(lat * 2.5, -0.9, 0.9), clampf(delta * 8.0, 0.0, 1.0))
		global_transform.basis = (turned * Basis(Vector3(0, 0, 1), _bank)).orthonormalized()
		velocity = -global_transform.basis.z * spd
		if _plume:
			var flicker := 0.88 + sin(_age * 70.0) * 0.18
			_plume.scale = Vector3(1.0 + sin(_age * 52.0) * 0.08, flicker, 1.0 + sin(_age * 52.0) * 0.08)
	else:
		# Rapid muzzle-extension stretch-in + high-frequency plasma shimmer
		if _model:
			var ext := lerpf(0.25, 1.0, clampf(_age / 0.035, 0.0, 1.0))
			_model.scale = Vector3(1.0, 1.0, ext)
		var pulse := 1.0 + sin(_age * 95.0) * 0.14
		if _outer_sheath:
			_outer_sheath.scale = Vector3(pulse, 1.0, pulse)
		if _halo_sheath:
			var hp := 1.0 + sin(_age * 80.0 + 1.2) * 0.18
			_halo_sheath.scale = Vector3(hp, 1.0, hp)

	var step := velocity * delta
	global_position += step
	if _check_hit(step.length()):
		_kill()
