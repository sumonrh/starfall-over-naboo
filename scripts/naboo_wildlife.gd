extends Node3D
## Naboo Alien Wildlife — articulated ground herds (Fambaa, Shaak, Kaadu inspired)
## and soaring flocks of giant alien pterodactyls (Aiwha/Thranta inspired).
## Shares meshes and materials per species for lightweight rendering in Forward+.

const MEADOW_CLUSTERS: Array[Vector2] = [
	Vector2(-180.0, 80.0),
	Vector2(130.0, 110.0),
	Vector2(-90.0, -270.0),
	Vector2(230.0, 20.0),
	Vector2(-210.0, -80.0),
	Vector2(60.0, -240.0),
]

const FLOCK_CENTERS: Array[Dictionary] = [
	{"center": Vector3(180.0, 95.0, -160.0), "rx": 78.0, "rz": 62.0, "amp_y": 10.0, "count": 6, "figure8": false},
	{"center": Vector3(0.0, 75.0, -80.0), "rx": 92.0, "rz": 68.0, "amp_y": 9.0, "count": 6, "figure8": true},
	{"center": Vector3(-40.0, 65.0, -120.0), "rx": 74.0, "rz": 64.0, "amp_y": 8.0, "count": 6, "figure8": false},
	{"center": Vector3(-230.0, 80.0, -190.0), "rx": 68.0, "rz": 56.0, "amp_y": 9.0, "count": 6, "figure8": true},
	{"center": Vector3(-280.0, 110.0, 120.0), "rx": 95.0, "rz": 72.0, "amp_y": 12.0, "count": 6, "figure8": false},
]

const WATER_FALLBACK_Y := 2.3
const MIN_SKY_CLEARANCE := 18.0
const MAX_GROUND_HEIGHT := 58.0
const MIN_WALKABLE_NORMAL_Y := 0.80

var _world_provider: Node = null
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _initialized := false

var _ground_root: Node3D
var _sky_root: Node3D
var _ground_animals: Array[Dictionary] = []
var _pterodactyls: Array[Dictionary] = []

# Shared meshes & materials
var _mats: Dictionary = {}
var _meshes: Dictionary = {}


# ============================================================ Public API
func setup(world_provider: Node) -> void:
	_world_provider = world_provider
	_rng.seed = 20260719
	_time = 0.0

	if not _initialized:
		_init_shared_resources()
		_initialized = true

	_clear_existing()

	_ground_root = Node3D.new()
	_ground_root.name = "GroundWildlife"
	add_child(_ground_root)

	_sky_root = Node3D.new()
	_sky_root.name = "SkyPterodactyls"
	add_child(_sky_root)

	_spawn_fambaa_herds()
	_spawn_shaak_herds()
	_spawn_kaadu_packs()
	_spawn_pterodactyl_flocks()


func update_wildlife(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.08)
	if dt <= 0.0:
		return
	_time += dt
	_update_ground_animals(dt)
	_update_pterodactyls(dt)


func get_counts() -> Dictionary:
	return {
		"ground": _ground_animals.size(),
		"pterodactyls": _pterodactyls.size(),
	}


# ============================================================ Cleanup
func _clear_existing() -> void:
	_ground_animals.clear()
	_pterodactyls.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_ground_root = null
	_sky_root = null


# ============================================================ Shared Resources
func _make_mat(color: Color, roughness: float = 0.78, metallic: float = 0.04, double_sided: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	if double_sided:
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


func _build_wing_panel_mesh(points: Array[Vector3]) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, points.size(), 3):
		var a := points[i]
		var b := points[i + 1]
		var c := points[i + 2]
		var n := (c - a).cross(b - a).normalized()
		if n.length_squared() < 0.001:
			n = Vector3.UP
		st.set_normal(n)
		st.set_uv(Vector2(0.0, 0.0))
		st.add_vertex(a)
		st.set_normal(n)
		st.set_uv(Vector2(1.0, 0.0))
		st.add_vertex(b)
		st.set_normal(n)
		st.set_uv(Vector2(0.5, 1.0))
		st.add_vertex(c)
	return st.commit()


func _init_shared_resources() -> void:
	# ---- Materials ----
	# Fambaa (giant olive-sage & tan quadruped)
	_mats["fambaa_body"] = _make_mat(Color(0.37, 0.45, 0.29), 0.86, 0.02)
	_mats["fambaa_belly"] = _make_mat(Color(0.61, 0.53, 0.37), 0.88, 0.02)
	_mats["fambaa_ridge"] = _make_mat(Color(0.24, 0.30, 0.19), 0.78, 0.05)
	_mats["fambaa_leg"] = _make_mat(Color(0.33, 0.38, 0.26), 0.88, 0.02)
	_mats["eye_dark"] = _make_mat(Color(0.06, 0.06, 0.07), 0.25, 0.15)
	_mats["eye_amber"] = _make_mat(Color(0.95, 0.70, 0.18), 0.20, 0.10)

	# Shaak (plump mottled ochre/cream/rust grazers)
	_mats["shaak_ochre"] = _make_mat(Color(0.76, 0.56, 0.31), 0.84, 0.02)
	_mats["shaak_rust"] = _make_mat(Color(0.68, 0.37, 0.24), 0.85, 0.02)
	_mats["shaak_cream"] = _make_mat(Color(0.84, 0.77, 0.62), 0.86, 0.02)
	_mats["shaak_spot"] = _make_mat(Color(0.45, 0.28, 0.18), 0.85, 0.02)
	_mats["shaak_hoof"] = _make_mat(Color(0.24, 0.19, 0.16), 0.72, 0.05)

	# Kaadu (sleek teal-gold bipedal striders)
	_mats["kaadu_teal"] = _make_mat(Color(0.14, 0.53, 0.57), 0.68, 0.08)
	_mats["kaadu_gold"] = _make_mat(Color(0.84, 0.64, 0.24), 0.72, 0.05)
	_mats["kaadu_dark"] = _make_mat(Color(0.09, 0.30, 0.36), 0.64, 0.10)
	_mats["kaadu_bill"] = _make_mat(Color(0.76, 0.54, 0.22), 0.58, 0.06)

	# Pterodactyl sky palettes (warm amber, teal, terracotta, slate)
	_mats["ptero_body_0"] = _make_mat(Color(0.68, 0.44, 0.20), 0.70, 0.06)
	_mats["ptero_wing_0"] = _make_mat(Color(0.88, 0.62, 0.28), 0.74, 0.04, true)
	_mats["ptero_body_1"] = _make_mat(Color(0.16, 0.43, 0.48), 0.68, 0.08)
	_mats["ptero_wing_1"] = _make_mat(Color(0.28, 0.68, 0.70), 0.72, 0.05, true)
	_mats["ptero_body_2"] = _make_mat(Color(0.58, 0.26, 0.20), 0.72, 0.05)
	_mats["ptero_wing_2"] = _make_mat(Color(0.82, 0.41, 0.28), 0.74, 0.04, true)
	_mats["ptero_body_3"] = _make_mat(Color(0.29, 0.35, 0.44), 0.66, 0.10)
	_mats["ptero_wing_3"] = _make_mat(Color(0.49, 0.58, 0.68), 0.70, 0.06, true)
	_mats["ptero_beak"] = _make_mat(Color(0.84, 0.76, 0.58), 0.60, 0.06)
	_mats["ptero_spar"] = _make_mat(Color(0.32, 0.24, 0.18), 0.72, 0.08)

	# ---- Reusable Primitive Meshes ----
	var unit_sphere := SphereMesh.new()
	unit_sphere.radius = 1.0
	unit_sphere.height = 2.0
	unit_sphere.radial_segments = 10
	unit_sphere.rings = 6
	_meshes["sphere"] = unit_sphere

	var low_sphere := SphereMesh.new()
	low_sphere.radius = 1.0
	low_sphere.height = 2.0
	low_sphere.radial_segments = 8
	low_sphere.rings = 4
	_meshes["sphere_low"] = low_sphere

	var unit_box := BoxMesh.new()
	unit_box.size = Vector3.ONE
	_meshes["box"] = unit_box

	var unit_cyl := CylinderMesh.new()
	unit_cyl.top_radius = 0.8
	unit_cyl.bottom_radius = 1.0
	unit_cyl.height = 1.0
	unit_cyl.radial_segments = 7
	_meshes["cyl"] = unit_cyl

	var taper_cone := CylinderMesh.new()
	taper_cone.top_radius = 0.12
	taper_cone.bottom_radius = 1.0
	taper_cone.height = 1.0
	taper_cone.radial_segments = 6
	_meshes["cone"] = taper_cone

	var unit_capsule := CapsuleMesh.new()
	unit_capsule.radius = 0.5
	unit_capsule.height = 1.8
	unit_capsule.radial_segments = 8
	unit_capsule.rings = 4
	_meshes["capsule"] = unit_capsule

	# ---- Custom Pterodactyl Wing & Tail ArrayMeshes ----
	# Inner wing panel spans x from 0 -> +2.6 (mirrored for left via negative X scale or separate mesh)
	_meshes["ptero_inner_r"] = _build_wing_panel_mesh([
		Vector3(0.0, 0.0, -0.75), Vector3(2.65, 0.10, -0.45), Vector3(2.65, -0.04, 1.05),
		Vector3(0.0, 0.0, -0.75), Vector3(2.65, -0.04, 1.05), Vector3(0.0, -0.05, 1.15),
	])
	_meshes["ptero_inner_l"] = _build_wing_panel_mesh([
		Vector3(0.0, 0.0, -0.75), Vector3(-2.65, -0.04, 1.05), Vector3(-2.65, 0.10, -0.45),
		Vector3(0.0, 0.0, -0.75), Vector3(0.0, -0.05, 1.15), Vector3(-2.65, -0.04, 1.05),
	])
	# Outer swept wing panel spans from hinge 0 -> +3.1
	_meshes["ptero_outer_r"] = _build_wing_panel_mesh([
		Vector3(0.0, 0.0, -0.45), Vector3(3.15, 0.08, 0.55), Vector3(1.55, -0.04, 0.72),
		Vector3(0.0, 0.0, -0.45), Vector3(1.55, -0.04, 0.72), Vector3(0.0, -0.06, 1.05),
	])
	_meshes["ptero_outer_l"] = _build_wing_panel_mesh([
		Vector3(0.0, 0.0, -0.45), Vector3(-1.55, -0.04, 0.72), Vector3(-3.15, 0.08, 0.55),
		Vector3(0.0, 0.0, -0.45), Vector3(0.0, -0.06, 1.05), Vector3(-1.55, -0.04, 0.72),
	])
	# Forked tail vane
	_meshes["ptero_tail_vane"] = _build_wing_panel_mesh([
		Vector3(0.0, 0.0, 0.0), Vector3(0.72, 0.04, 1.85), Vector3(0.0, 0.0, 0.95),
		Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, 0.95), Vector3(-0.72, 0.04, 1.85),
	])
	# Aerodynamic swept head crest
	_meshes["ptero_crest"] = _build_wing_panel_mesh([
		Vector3(0.0, 0.16, -0.55), Vector3(0.0, 0.92, 1.45), Vector3(0.0, 0.05, 0.35),
	])


# ============================================================ Terrain Helpers
func _get_ground_y(x: float, z: float) -> float:
	if _world_provider != null and is_instance_valid(_world_provider) and _world_provider.has_method("terrain_height_at"):
		return float(_world_provider.call("terrain_height_at", x, z))
	return 0.0


func _is_water(x: float, z: float, ground_y: float) -> bool:
	if _world_provider != null and is_instance_valid(_world_provider) and _world_provider.has_method("is_water_at"):
		return bool(_world_provider.call("is_water_at", x, z))
	return ground_y < WATER_FALLBACK_Y


func _get_ground_normal(x: float, z: float) -> Vector3:
	var step := 2.4
	var hl := _get_ground_y(x - step, z)
	var hr := _get_ground_y(x + step, z)
	var hb := _get_ground_y(x, z - step)
	var hf := _get_ground_y(x, z + step)
	return Vector3(hl - hr, 2.0 * step, hb - hf).normalized()


func _is_walkable(x: float, z: float) -> bool:
	var y := _get_ground_y(x, z)
	if _is_water(x, z, y):
		return false
	if y < 2.2 or y > MAX_GROUND_HEIGHT:
		return false
	var n := _get_ground_normal(x, z)
	return n.y >= MIN_WALKABLE_NORMAL_Y


func _find_walkable_spot(center: Vector2, spread: float, attempts: int = 24) -> Vector2:
	for i in range(attempts):
		var ang := _rng.randf() * TAU
		var r := _rng.randf_range(0.0, spread)
		var cand := center + Vector2(cos(ang), sin(ang)) * r
		if _is_walkable(cand.x, cand.y):
			return cand
	# Wider fallback ring search
	for r_step in range(1, 5):
		var rad := spread + float(r_step) * 18.0
		for j in range(12):
			var ang := float(j) * (TAU / 12.0)
			var cand := center + Vector2(cos(ang), sin(ang)) * rad
			if _is_walkable(cand.x, cand.y):
				return cand
	return center


# ============================================================ Mesh Part Helper
func _add_part(parent: Node3D, mesh_key: String, mat_key: String, pos: Vector3, scale_v: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[mesh_key]
	mi.material_override = _mats[mat_key]
	mi.position = pos
	mi.scale = scale_v
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi


# ============================================================ Species 1: Fambaa (~12)
func _build_fambaa_rig() -> Dictionary:
	var root := Node3D.new()
	var body_pivot := Node3D.new()
	root.add_child(body_pivot)

	# Heavy olive-sage torso (~6.2m long total with head & tail)
	_add_part(body_pivot, "sphere", "fambaa_body", Vector3(0.0, 2.55, 0.0), Vector3(1.55, 1.32, 2.35))
	# Warm tan rounded underbelly
	_add_part(body_pivot, "sphere_low", "fambaa_belly", Vector3(0.0, 2.02, 0.1), Vector3(1.32, 0.85, 2.05))
	# Armored dorsal ridge plates
	for i in range(5):
		var z_pos := -1.55 + float(i) * 0.78
		var h_scale := 0.50 if (i == 1 or i == 2) else 0.36
		_add_part(body_pivot, "box", "fambaa_ridge", Vector3(0.0, 3.68, z_pos), Vector3(0.92 - absf(float(i - 2)) * 0.12, h_scale, 0.62), Vector3(6.0, 0.0, 0.0))
	# Shoulder & hip armor pads
	_add_part(body_pivot, "sphere_low", "fambaa_ridge", Vector3(0.0, 2.85, -1.35), Vector3(1.62, 0.88, 0.92))
	_add_part(body_pivot, "sphere_low", "fambaa_ridge", Vector3(0.0, 2.75, 1.25), Vector3(1.52, 0.84, 0.88))

	# Neck + crested reptilian head (faces -Z)
	var neck_pivot := Node3D.new()
	neck_pivot.position = Vector3(0.0, 2.82, -2.05)
	body_pivot.add_child(neck_pivot)
	_add_part(neck_pivot, "cyl", "fambaa_body", Vector3(0.0, 0.35, -0.62), Vector3(0.68, 1.45, 0.68), Vector3(58.0, 0.0, 0.0))
	_add_part(neck_pivot, "sphere", "fambaa_body", Vector3(0.0, 0.72, -1.35), Vector3(0.62, 0.48, 0.76))
	_add_part(neck_pivot, "box", "fambaa_belly", Vector3(0.0, 0.52, -1.85), Vector3(0.58, 0.30, 0.95), Vector3(6.0, 0.0, 0.0))
	# Head crest
	_add_part(neck_pivot, "box", "fambaa_ridge", Vector3(0.0, 1.15, -1.05), Vector3(0.24, 0.55, 0.92), Vector3(-24.0, 0.0, 0.0))
	# Eyes
	_add_part(neck_pivot, "sphere_low", "eye_amber", Vector3(-0.48, 0.84, -1.55), Vector3(0.11, 0.11, 0.11))
	_add_part(neck_pivot, "sphere_low", "eye_amber", Vector3(0.48, 0.84, -1.55), Vector3(0.11, 0.11, 0.11))

	# Sweeping heavy tail
	var tail_pivot := Node3D.new()
	tail_pivot.position = Vector3(0.0, 2.38, 2.15)
	body_pivot.add_child(tail_pivot)
	_add_part(tail_pivot, "cone", "fambaa_body", Vector3(0.0, -0.18, 1.15), Vector3(0.62, 2.45, 0.62), Vector3(98.0, 0.0, 0.0))
	_add_part(tail_pivot, "cone", "fambaa_ridge", Vector3(0.0, -0.32, 2.35), Vector3(0.32, 1.35, 0.32), Vector3(95.0, 0.0, 0.0))

	# 4 Thick articulated pillar legs
	var legs: Array[Node3D] = []
	var leg_offsets: Array[Vector3] = [
		Vector3(-1.05, 1.85, -1.35),
		Vector3(1.05, 1.85, -1.35),
		Vector3(-1.08, 1.85, 1.28),
		Vector3(1.08, 1.85, 1.28),
	]
	for off in leg_offsets:
		var lp := Node3D.new()
		lp.position = off
		root.add_child(lp)
		_add_part(lp, "cyl", "fambaa_leg", Vector3(0.0, -0.62, 0.0), Vector3(0.44, 1.25, 0.44))
		_add_part(lp, "cyl", "fambaa_belly", Vector3(0.0, -1.36, 0.04), Vector3(0.36, 0.78, 0.36))
		_add_part(lp, "box", "fambaa_ridge", Vector3(0.0, -1.75, -0.06), Vector3(0.56, 0.24, 0.66))
		legs.append(lp)

	return {
		"root": root,
		"body": body_pivot,
		"neck": neck_pivot,
		"tail": tail_pivot,
		"legs": legs,
		"base_body_y": 0.0,
	}


func _spawn_fambaa_herds() -> void:
	var fambaa_clusters: Array[Vector2] = [
		MEADOW_CLUSTERS[0],
		MEADOW_CLUSTERS[3],
		MEADOW_CLUSTERS[2],
		MEADOW_CLUSTERS[5],
	]
	for c_idx in range(fambaa_clusters.size()):
		var center := fambaa_clusters[c_idx]
		var count := 3 # 4 herds x 3 = 12 Fambaas
		for i in range(count):
			var pos2 := _find_walkable_spot(center, 34.0)
			var ground_y := _get_ground_y(pos2.x, pos2.y)
			var rig := _build_fambaa_rig()
			var root: Node3D = rig["root"]
			var sc := _rng.randf_range(0.92, 1.18)
			root.scale = Vector3.ONE * sc
			root.position = Vector3(pos2.x, ground_y, pos2.y)
			var heading := _rng.randf() * TAU
			root.rotation.y = heading
			_ground_root.add_child(root)
			_ground_animals.append({
				"species": "fambaa",
				"rig": rig,
				"home": center,
				"home_radius": 52.0,
				"heading": heading,
				"target_heading": heading,
				"speed": _rng.randf_range(1.6, 2.5),
				"phase": _rng.randf() * TAU,
				"state_timer": _rng.randf_range(2.0, 6.0),
				"grazing": false,
				"turn_cooldown": 0.0,
				"normal": _get_ground_normal(pos2.x, pos2.y),
				"scale": sc,
			})


# ============================================================ Species 2: Shaak (~24)
func _build_shaak_rig(coat_mat: String) -> Dictionary:
	var root := Node3D.new()
	var body_pivot := Node3D.new()
	root.add_child(body_pivot)

	# Plump rounded Naboo meadow grazer (~3.1m long)
	_add_part(body_pivot, "sphere", coat_mat, Vector3(0.0, 1.28, 0.05), Vector3(0.98, 0.84, 1.38))
	# Rounded creamy rump & underside
	_add_part(body_pivot, "sphere_low", "shaak_cream", Vector3(0.0, 0.98, 0.25), Vector3(0.86, 0.56, 1.10))
	_add_part(body_pivot, "sphere_low", "shaak_spot", Vector3(-0.38, 1.62, 0.42), Vector3(0.46, 0.34, 0.54))
	_add_part(body_pivot, "sphere_low", "shaak_spot", Vector3(0.32, 1.66, -0.35), Vector3(0.42, 0.30, 0.48))

	# Hunched neck + grazing head
	var neck_pivot := Node3D.new()
	neck_pivot.position = Vector3(0.0, 1.32, -1.08)
	body_pivot.add_child(neck_pivot)
	_add_part(neck_pivot, "capsule", coat_mat, Vector3(0.0, 0.14, -0.35), Vector3(0.72, 0.52, 0.72), Vector3(72.0, 0.0, 0.0))
	_add_part(neck_pivot, "sphere_low", "shaak_cream", Vector3(0.0, 0.22, -0.78), Vector3(0.38, 0.32, 0.48))
	_add_part(neck_pivot, "box", "shaak_spot", Vector3(0.0, 0.14, -1.10), Vector3(0.32, 0.24, 0.38))
	# Stubby ears
	_add_part(neck_pivot, "cone", "shaak_spot", Vector3(-0.32, 0.42, -0.68), Vector3(0.11, 0.32, 0.11), Vector3(-20.0, 0.0, 38.0))
	_add_part(neck_pivot, "cone", "shaak_spot", Vector3(0.32, 0.42, -0.68), Vector3(0.11, 0.32, 0.11), Vector3(-20.0, 0.0, -38.0))

	# Short tufted tail
	var tail_pivot := Node3D.new()
	tail_pivot.position = Vector3(0.0, 1.24, 1.26)
	body_pivot.add_child(tail_pivot)
	_add_part(tail_pivot, "cone", "shaak_spot", Vector3(0.0, -0.18, 0.28), Vector3(0.18, 0.62, 0.18), Vector3(115.0, 0.0, 0.0))

	# 4 Short curved legs
	var legs: Array[Node3D] = []
	var leg_offsets: Array[Vector3] = [
		Vector3(-0.56, 0.88, -0.68),
		Vector3(0.56, 0.88, -0.68),
		Vector3(-0.60, 0.88, 0.72),
		Vector3(0.60, 0.88, 0.72),
	]
	for off in leg_offsets:
		var lp := Node3D.new()
		lp.position = off
		root.add_child(lp)
		_add_part(lp, "cyl", coat_mat, Vector3(0.0, -0.34, 0.0), Vector3(0.22, 0.68, 0.22), Vector3(6.0, 0.0, 0.0))
		_add_part(lp, "box", "shaak_hoof", Vector3(0.0, -0.78, -0.02), Vector3(0.24, 0.20, 0.30))
		legs.append(lp)

	return {
		"root": root,
		"body": body_pivot,
		"neck": neck_pivot,
		"tail": tail_pivot,
		"legs": legs,
		"base_body_y": 0.0,
	}


func _spawn_shaak_herds() -> void:
	var shaak_clusters: Array[Vector2] = [
		MEADOW_CLUSTERS[1],
		MEADOW_CLUSTERS[4],
		MEADOW_CLUSTERS[0],
		MEADOW_CLUSTERS[5],
	]
	var coats: Array[String] = ["shaak_ochre", "shaak_rust", "shaak_cream"]
	for c_idx in range(shaak_clusters.size()):
		var center := shaak_clusters[c_idx]
		var count := 6 # 4 herds x 6 = 24 Shaaks
		for i in range(count):
			var pos2 := _find_walkable_spot(center, 38.0)
			var ground_y := _get_ground_y(pos2.x, pos2.y)
			var coat: String = coats[_rng.randi_range(0, coats.size() - 1)]
			var rig := _build_shaak_rig(coat)
			var root: Node3D = rig["root"]
			var sc := _rng.randf_range(0.88, 1.15)
			root.scale = Vector3.ONE * sc
			root.position = Vector3(pos2.x, ground_y, pos2.y)
			var heading := _rng.randf() * TAU
			root.rotation.y = heading
			_ground_root.add_child(root)
			_ground_animals.append({
				"species": "shaak",
				"rig": rig,
				"home": center,
				"home_radius": 46.0,
				"heading": heading,
				"target_heading": heading,
				"speed": _rng.randf_range(1.8, 3.0),
				"phase": _rng.randf() * TAU,
				"state_timer": _rng.randf_range(1.5, 6.5),
				"grazing": _rng.randf() < 0.42,
				"turn_cooldown": 0.0,
				"normal": _get_ground_normal(pos2.x, pos2.y),
				"scale": sc,
			})


# ============================================================ Species 3: Kaadu (~18)
func _build_kaadu_rig() -> Dictionary:
	var root := Node3D.new()
	var body_pivot := Node3D.new()
	root.add_child(body_pivot)

	# Sleek teal-gold bipedal alien runner (~2.9m tall)
	_add_part(body_pivot, "sphere", "kaadu_teal", Vector3(0.0, 1.55, 0.0), Vector3(0.56, 0.48, 0.92), Vector3(-10.0, 0.0, 0.0))
	_add_part(body_pivot, "sphere_low", "kaadu_gold", Vector3(0.0, 1.38, -0.10), Vector3(0.42, 0.34, 0.72), Vector3(-10.0, 0.0, 0.0))
	# Feathered hip stripes
	_add_part(body_pivot, "box", "kaadu_dark", Vector3(0.0, 1.92, 0.18), Vector3(0.28, 0.18, 0.78), Vector3(-8.0, 0.0, 0.0))

	# Arched neck + duck-billed crest head
	var neck_pivot := Node3D.new()
	neck_pivot.position = Vector3(0.0, 1.72, -0.68)
	body_pivot.add_child(neck_pivot)
	_add_part(neck_pivot, "cyl", "kaadu_teal", Vector3(0.0, 0.46, -0.22), Vector3(0.22, 1.05, 0.22), Vector3(24.0, 0.0, 0.0))
	_add_part(neck_pivot, "sphere_low", "kaadu_gold", Vector3(0.0, 0.96, -0.45), Vector3(0.24, 0.22, 0.32))
	# Duck-bill snout
	_add_part(neck_pivot, "box", "kaadu_bill", Vector3(0.0, 0.90, -0.82), Vector3(0.26, 0.11, 0.52), Vector3(8.0, 0.0, 0.0))
	# Swept-back crest
	_add_part(neck_pivot, "cone", "kaadu_dark", Vector3(0.0, 1.18, -0.18), Vector3(0.10, 0.56, 0.16), Vector3(-62.0, 0.0, 0.0))
	# Eyes
	_add_part(neck_pivot, "sphere_low", "eye_amber", Vector3(-0.20, 1.00, -0.56), Vector3(0.055, 0.055, 0.055))
	_add_part(neck_pivot, "sphere_low", "eye_amber", Vector3(0.20, 1.00, -0.56), Vector3(0.055, 0.055, 0.055))

	# Counter-balancing long tail
	var tail_pivot := Node3D.new()
	tail_pivot.position = Vector3(0.0, 1.62, 0.80)
	body_pivot.add_child(tail_pivot)
	_add_part(tail_pivot, "cone", "kaadu_teal", Vector3(0.0, 0.04, 0.82), Vector3(0.22, 1.68, 0.22), Vector3(84.0, 0.0, 0.0))
	_add_part(tail_pivot, "box", "kaadu_gold", Vector3(0.0, 0.08, 1.38), Vector3(0.08, 0.28, 0.68), Vector3(4.0, 0.0, 0.0))

	# 2 Long muscular bipedal stride legs
	var legs: Array[Node3D] = []
	var leg_offsets: Array[Vector3] = [
		Vector3(-0.36, 1.38, 0.06),
		Vector3(0.36, 1.38, 0.06),
	]
	for off in leg_offsets:
		var lp := Node3D.new()
		lp.position = off
		root.add_child(lp)
		_add_part(lp, "cyl", "kaadu_teal", Vector3(0.0, -0.34, 0.08), Vector3(0.18, 0.72, 0.22), Vector3(-16.0, 0.0, 0.0))
		_add_part(lp, "cyl", "kaadu_gold", Vector3(0.0, -0.94, 0.02), Vector3(0.11, 0.72, 0.12), Vector3(14.0, 0.0, 0.0))
		_add_part(lp, "box", "kaadu_dark", Vector3(0.0, -1.32, -0.14), Vector3(0.22, 0.10, 0.44))
		legs.append(lp)

	return {
		"root": root,
		"body": body_pivot,
		"neck": neck_pivot,
		"tail": tail_pivot,
		"legs": legs,
		"base_body_y": 0.0,
	}


func _spawn_kaadu_packs() -> void:
	var kaadu_clusters: Array[Vector2] = [
		MEADOW_CLUSTERS[2],
		MEADOW_CLUSTERS[3],
		MEADOW_CLUSTERS[4],
	]
	for c_idx in range(kaadu_clusters.size()):
		var center := kaadu_clusters[c_idx]
		var count := 6 # 3 packs x 6 = 18 Kaadus
		for i in range(count):
			var pos2 := _find_walkable_spot(center, 42.0)
			var ground_y := _get_ground_y(pos2.x, pos2.y)
			var rig := _build_kaadu_rig()
			var root: Node3D = rig["root"]
			var sc := _rng.randf_range(0.92, 1.14)
			root.scale = Vector3.ONE * sc
			root.position = Vector3(pos2.x, ground_y, pos2.y)
			var heading := _rng.randf() * TAU
			root.rotation.y = heading
			_ground_root.add_child(root)
			_ground_animals.append({
				"species": "kaadu",
				"rig": rig,
				"home": center,
				"home_radius": 58.0,
				"heading": heading,
				"target_heading": heading,
				"speed": _rng.randf_range(5.2, 7.6),
				"phase": _rng.randf() * TAU,
				"state_timer": _rng.randf_range(1.2, 4.0),
				"grazing": false,
				"turn_cooldown": 0.0,
				"normal": _get_ground_normal(pos2.x, pos2.y),
				"scale": sc,
			})


# ============================================================ Sky Pterodactyls (30)
func _build_pterodactyl_rig(palette_idx: int) -> Dictionary:
	var root := Node3D.new()
	var body_mat := "ptero_body_%d" % palette_idx
	var wing_mat := "ptero_wing_%d" % palette_idx

	# Streamlined torso (faces -Z)
	_add_part(root, "sphere", body_mat, Vector3(0.0, 0.0, 0.0), Vector3(0.54, 0.44, 1.48))
	# Forward neck + aerodynamic beak/snout
	_add_part(root, "cyl", body_mat, Vector3(0.0, 0.08, -1.45), Vector3(0.24, 1.15, 0.24), Vector3(84.0, 0.0, 0.0))
	_add_part(root, "cone", "ptero_beak", Vector3(0.0, 0.08, -2.55), Vector3(0.22, 1.65, 0.18), Vector3(-92.0, 0.0, 0.0))
	# Dramatic swept-back head crest
	_add_part(root, "ptero_crest", wing_mat, Vector3(0.0, 0.14, -1.52), Vector3(1.0, 1.0, 1.0))
	# Trailing tail shaft + forked tail vane
	_add_part(root, "cyl", body_mat, Vector3(0.0, -0.02, 1.95), Vector3(0.11, 1.90, 0.11), Vector3(90.0, 0.0, 0.0))
	_add_part(root, "ptero_tail_vane", wing_mat, Vector3(0.0, 0.0, 2.35), Vector3(1.0, 1.0, 1.0))

	# Articulated Right Wing (inner -> outer)
	var wing_r_in := Node3D.new()
	wing_r_in.position = Vector3(0.35, 0.08, -0.10)
	root.add_child(wing_r_in)
	_add_part(wing_r_in, "ptero_inner_r", wing_mat, Vector3.ZERO, Vector3.ONE)
	_add_part(wing_r_in, "cyl", "ptero_spar", Vector3(1.32, 0.05, -0.60), Vector3(0.09, 2.68, 0.09), Vector3(0.0, -6.5, -88.0))

	var wing_r_out := Node3D.new()
	wing_r_out.position = Vector3(2.65, 0.10, 0.0)
	wing_r_in.add_child(wing_r_out)
	_add_part(wing_r_out, "ptero_outer_r", wing_mat, Vector3.ZERO, Vector3.ONE)
	_add_part(wing_r_out, "cyl", "ptero_spar", Vector3(1.58, 0.04, 0.05), Vector3(0.07, 3.25, 0.07), Vector3(0.0, -18.0, -88.5))

	# Articulated Left Wing (inner -> outer)
	var wing_l_in := Node3D.new()
	wing_l_in.position = Vector3(-0.35, 0.08, -0.10)
	root.add_child(wing_l_in)
	_add_part(wing_l_in, "ptero_inner_l", wing_mat, Vector3.ZERO, Vector3.ONE)
	_add_part(wing_l_in, "cyl", "ptero_spar", Vector3(-1.32, 0.05, -0.60), Vector3(0.09, 2.68, 0.09), Vector3(0.0, 6.5, 88.0))

	var wing_l_out := Node3D.new()
	wing_l_out.position = Vector3(-2.65, 0.10, 0.0)
	wing_l_in.add_child(wing_l_out)
	_add_part(wing_l_out, "ptero_outer_l", wing_mat, Vector3.ZERO, Vector3.ONE)
	_add_part(wing_l_out, "cyl", "ptero_spar", Vector3(-1.58, 0.04, 0.05), Vector3(0.07, 3.25, 0.07), Vector3(0.0, 18.0, 88.5))

	return {
		"root": root,
		"wing_r_in": wing_r_in,
		"wing_r_out": wing_r_out,
		"wing_l_in": wing_l_in,
		"wing_l_out": wing_l_out,
	}


func _sample_flight_pos(p: Dictionary, t: float) -> Vector3:
	var c: Vector3 = p["center"]
	var rx: float = p["rx"]
	var rz: float = p["rz"]
	var amp_y: float = p["amp_y"]
	var ang := t
	var x := c.x + cos(ang) * rx
	var z: float
	if bool(p["figure8"]):
		z = c.z + sin(ang * 2.0) * rz * 0.65
	else:
		z = c.z + sin(ang) * rz
	var y := c.y + sin(ang * 1.5 + float(p["alt_phase"])) * amp_y
	var ground_y := _get_ground_y(x, z)
	return Vector3(x, maxf(y, ground_y + MIN_SKY_CLEARANCE), z)


func _spawn_pterodactyl_flocks() -> void:
	for f_idx in range(FLOCK_CENTERS.size()):
		var cfg: Dictionary = FLOCK_CENTERS[f_idx]
		var center: Vector3 = cfg["center"]
		var count: int = cfg["count"]
		var base_palette := f_idx % 4
		for i in range(count):
			var palette := (base_palette + (i % 2)) % 4
			var rig := _build_pterodactyl_rig(palette)
			var root: Node3D = rig["root"]
			# Base wingspan is ~12.3m; scaling 0.72..1.08 gives crisp ~8.8m..13.3m spans
			var sc := _rng.randf_range(0.72, 1.08)
			root.scale = Vector3.ONE * sc
			_sky_root.add_child(root)

			var p_data := {
				"rig": rig,
				"center": center + Vector3(_rng.randf_range(-10.0, 10.0), _rng.randf_range(-6.0, 8.0), _rng.randf_range(-10.0, 10.0)),
				"rx": float(cfg["rx"]) + _rng.randf_range(-12.0, 16.0),
				"rz": float(cfg["rz"]) + _rng.randf_range(-10.0, 14.0),
				"amp_y": float(cfg["amp_y"]) + _rng.randf_range(-2.0, 4.0),
				"figure8": bool(cfg["figure8"]),
				"orbit_t": float(i) * (TAU / float(count)) + _rng.randf_range(-0.2, 0.2),
				"orbit_speed": _rng.randf_range(0.16, 0.26) * (1.0 if (f_idx % 2 == 0) else -1.0),
				"alt_phase": _rng.randf() * TAU,
				"flap_phase": _rng.randf() * TAU,
				"flap_freq": _rng.randf_range(3.2, 4.6),
				"cycle_timer": _rng.randf_range(0.0, 9.0),
				"flap_blend": 0.0,
				"prev_forward": Vector3.FORWARD,
				"bank": 0.0,
				"scale": sc,
			}
			var pos0 := _sample_flight_pos(p_data, float(p_data["orbit_t"]))
			var pos1 := _sample_flight_pos(p_data, float(p_data["orbit_t"]) + float(p_data["orbit_speed"]) * 0.12)
			root.position = pos0
			var fwd := (pos1 - pos0).normalized()
			if fwd.length_squared() > 0.001:
				p_data["prev_forward"] = fwd
				root.look_at(pos0 + fwd, Vector3.UP)
			_pterodactyls.append(p_data)


# ============================================================ Animation Updates
func _update_ground_animals(dt: float) -> void:
	for a in _ground_animals:
		var rig: Dictionary = a["rig"]
		var root: Node3D = rig["root"]
		var body: Node3D = rig["body"]
		var neck: Node3D = rig["neck"]
		var tail: Node3D = rig["tail"]
		var legs: Array[Node3D] = rig["legs"]
		var species: String = a["species"]

		a["state_timer"] = float(a["state_timer"]) - dt
		a["turn_cooldown"] = maxf(0.0, float(a["turn_cooldown"]) - dt)

		var pos2 := Vector2(root.position.x, root.position.z)
		var home: Vector2 = a["home"]
		var to_home := home - pos2
		var heading: float = a["heading"]
		var target_heading: float = a["target_heading"]

		# Periodic behavior changes (grazing pauses for Shaak, wandering turns for all)
		if float(a["state_timer"]) <= 0.0:
			if species == "shaak":
				if bool(a["grazing"]):
					a["grazing"] = false
					a["state_timer"] = _rng.randf_range(4.0, 9.0)
					target_heading = heading + _rng.randf_range(-0.9, 0.9)
				else:
					a["grazing"] = _rng.randf() < 0.45
					a["state_timer"] = _rng.randf_range(2.8, 6.2)
					if not bool(a["grazing"]):
						target_heading = heading + _rng.randf_range(-0.85, 0.85)
			else:
				a["state_timer"] = _rng.randf_range(3.0, 7.5)
				target_heading = heading + _rng.randf_range(-0.95, 0.95)

		# Pull gently back toward herd home meadow if drifting too far
		if to_home.length() > float(a["home_radius"]):
			target_heading = atan2(-to_home.x, -to_home.y)

		var is_grazing := bool(a["grazing"])
		var move_speed := 0.0 if is_grazing else float(a["speed"])

		# Obstacle/water/cliff check along forward step
		if move_speed > 0.0:
			var step_dist := maxf(3.2, move_speed * dt + 2.6)
			var fwd2 := Vector2(-sin(heading), -cos(heading))
			var probe := pos2 + fwd2 * step_dist
			if not _is_walkable(probe.x, probe.y):
				move_speed = 0.0
				if float(a["turn_cooldown"]) <= 0.0:
					var found := false
					for deg_off in [45.0, -45.0, 90.0, -90.0, 135.0, -135.0, 180.0]:
						var test_h := heading + deg_to_rad(deg_off)
						var test_p := pos2 + Vector2(-sin(test_h), -cos(test_h)) * step_dist
						if _is_walkable(test_p.x, test_p.y):
							target_heading = test_h
							found = true
							break
					if not found:
						target_heading = atan2(-to_home.x, -to_home.y)
					a["turn_cooldown"] = 0.45

		heading = lerp_angle(heading, target_heading, minf(1.0, dt * (2.6 if species == "kaadu" else 1.4)))
		a["heading"] = heading
		a["target_heading"] = target_heading

		if move_speed > 0.0:
			var fwd := Vector2(-sin(heading), -cos(heading))
			var next_pos := pos2 + fwd * move_speed * dt
			if _is_walkable(next_pos.x, next_pos.y):
				pos2 = next_pos

		var target_y := _get_ground_y(pos2.x, pos2.y)
		var smooth_y := lerpf(root.position.y, target_y, minf(1.0, dt * 8.0))
		root.position = Vector3(pos2.x, smooth_y, pos2.y)

		# Smooth terrain-normal pitch/roll alignment while keeping heading around Y
		var target_n := _get_ground_normal(pos2.x, pos2.y)
		var cur_n: Vector3 = (a["normal"] as Vector3).lerp(target_n, minf(1.0, dt * 4.5)).normalized()
		# Clamp lean gently so creatures stay natural
		cur_n = Vector3.UP.lerp(cur_n, 0.55).normalized()
		a["normal"] = cur_n
		var horiz_fwd := Vector3(-sin(heading), 0.0, -cos(heading))
		var right_axis := horiz_fwd.cross(cur_n).normalized()
		var aligned_fwd := cur_n.cross(right_axis).normalized()
		var sc: float = a["scale"]
		root.basis = Basis(right_axis, cur_n, -aligned_fwd).scaled(Vector3.ONE * sc)

		# Limb, neck & tail procedural animation
		var stride_rate := 0.0
		if species == "fambaa":
			stride_rate = 2.0 if move_speed > 0.1 else 0.7
		elif species == "shaak":
			stride_rate = 4.2 if move_speed > 0.1 else 1.1
		else:
			stride_rate = 7.4 if move_speed > 0.1 else 1.4

		var phase := float(a["phase"]) + dt * stride_rate
		a["phase"] = phase

		if species == "fambaa":
			var swing := 0.34 if move_speed > 0.1 else 0.04
			legs[0].rotation.x = sin(phase) * swing
			legs[3].rotation.x = sin(phase) * swing
			legs[1].rotation.x = -sin(phase) * swing
			legs[2].rotation.x = -sin(phase) * swing
			body.position.y = absf(sin(phase)) * (0.09 if move_speed > 0.1 else 0.015)
			body.rotation.z = sin(phase * 0.5) * 0.03
			neck.rotation.x = sin(phase * 0.8) * 0.07
			neck.rotation.y = sin(phase * 0.35) * 0.10
			tail.rotation.y = sin(phase * 0.65) * 0.22
		elif species == "shaak":
			var swing := 0.38 if move_speed > 0.1 else 0.02
			legs[0].rotation.x = sin(phase) * swing
			legs[3].rotation.x = sin(phase) * swing
			legs[1].rotation.x = -sin(phase) * swing
			legs[2].rotation.x = -sin(phase) * swing
			body.position.y = absf(sin(phase)) * (0.06 if move_speed > 0.1 else 0.01)
			if is_grazing:
				neck.rotation.x = lerpf(neck.rotation.x, -0.78 + sin(phase * 1.4) * 0.09, minf(1.0, dt * 3.2))
			else:
				neck.rotation.x = lerpf(neck.rotation.x, sin(phase * 0.9) * 0.08, minf(1.0, dt * 3.2))
			tail.rotation.y = sin(phase * 1.3) * 0.26
		else: # kaadu (bipedal runner)
			var swing := 0.64 if move_speed > 0.1 else 0.05
			legs[0].rotation.x = sin(phase) * swing
			legs[1].rotation.x = -sin(phase) * swing
			body.position.y = absf(sin(phase)) * (0.14 if move_speed > 0.1 else 0.02)
			body.rotation.x = -0.08 + sin(phase * 2.0) * 0.04
			neck.rotation.x = 0.08 + sin(phase * 2.0) * 0.09
			tail.rotation.x = -0.06 - sin(phase * 2.0) * 0.08
			tail.rotation.y = sin(phase) * 0.12


func _update_pterodactyls(dt: float) -> void:
	for p in _pterodactyls:
		var rig: Dictionary = p["rig"]
		var root: Node3D = rig["root"]
		var wing_r_in: Node3D = rig["wing_r_in"]
		var wing_r_out: Node3D = rig["wing_r_out"]
		var wing_l_in: Node3D = rig["wing_l_in"]
		var wing_l_out: Node3D = rig["wing_l_out"]

		var orbit_speed: float = p["orbit_speed"]
		var orbit_t: float = float(p["orbit_t"]) + orbit_speed * dt
		p["orbit_t"] = orbit_t

		var pos := _sample_flight_pos(p, orbit_t)
		var next_pos := _sample_flight_pos(p, orbit_t + orbit_speed * 0.10)
		var fwd := (next_pos - pos).normalized()
		if fwd.length_squared() < 0.0001:
			fwd = p["prev_forward"]

		# Compute smooth banking into turns
		var prev_fwd: Vector3 = p["prev_forward"]
		var prev_flat := Vector2(prev_fwd.x, prev_fwd.z).normalized()
		var cur_flat := Vector2(fwd.x, fwd.z).normalized()
		var turn_cross := prev_flat.x * cur_flat.y - prev_flat.y * cur_flat.x
		var target_bank := clampf(turn_cross / maxf(dt, 0.01) * 0.42, -0.58, 0.58)
		var bank := lerpf(float(p["bank"]), target_bank, minf(1.0, dt * 3.0))
		p["bank"] = bank
		p["prev_forward"] = fwd

		root.position = pos
		var sc: float = p["scale"]
		root.look_at(pos + fwd, Vector3.UP)
		root.rotate_object_local(Vector3.BACK, bank)
		root.scale = Vector3.ONE * sc

		# Alternate rhythmic flapping bursts with graceful thermal glides
		var cycle_t := fmod(float(p["cycle_timer"]) + dt, 9.5)
		p["cycle_timer"] = cycle_t
		var target_flap_blend := 1.0 if cycle_t < 4.2 else 0.0
		var flap_blend := lerpf(float(p["flap_blend"]), target_flap_blend, minf(1.0, dt * 2.4))
		p["flap_blend"] = flap_blend

		var flap_phase := float(p["flap_phase"]) + float(p["flap_freq"]) * dt
		p["flap_phase"] = flap_phase

		var flap_in := sin(flap_phase) * 0.56
		var flap_out := sin(flap_phase - 0.72) * 0.44
		var glide_in := 0.14 + sin(flap_phase * 0.35) * 0.05
		var glide_out := -0.06 + sin(flap_phase * 0.35 - 0.5) * 0.04

		var ang_in := lerpf(glide_in, flap_in, flap_blend)
		var ang_out := lerpf(glide_out, flap_out, flap_blend)

		wing_r_in.rotation.z = ang_in
		wing_r_out.rotation.z = ang_out
		wing_l_in.rotation.z = -ang_in
		wing_l_out.rotation.z = -ang_out
