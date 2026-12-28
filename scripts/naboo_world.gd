extends Node3D
## Planet Naboo environment — sunlit azure sky, rolling emerald valleys,
## winding turquoise river & central lake, dramatic cliff promontory with
## waterfall, multi-layer Earth-like forests, drifting sunlit clouds, and
## classical Theed-inspired domed sandstone habitats.

const TERRAIN_SIZE := 1900.0
const TERRAIN_SEG := 144
const WATER_Y := 2.0

const SPAWN_CENTER := Vector2(0.0, 90.0)
const MAIN_LAKE_CENTER := Vector2(-40.0, -120.0)
const MAIN_LAKE_RADIUS := 92.0

const CLIFF_CENTER := Vector2(180.0, -160.0)
const CLIFF_HEIGHT := 48.0
const MINARET_POS := Vector2(132.0, -124.0)
const MINARET_HEIGHT := 41.0

const VILLA_POS := Vector2(-240.0, -210.0)
const EAST_VILLAGE_POS := Vector2(150.0, 140.0)
const WEST_VILLAGE_POS := Vector2(-190.0, 130.0)

var obstacles: Array = []       # Array of {"pos": Vector3, "radius": float}
var habitat_anchors: Array = [] # Array of Vector3
var lake_centers: Array = []    # Array of {"center": Vector2, "radius": float, "water_y": float}

var _n_main: FastNoiseLite
var _n_ridge: FastNoiseLite
var _n_detail: FastNoiseLite
var _n_color: FastNoiseLite

var _cloud_layers: Array = []
var _cloud_mats: Array = []
var _water_mat: ShaderMaterial
var _waterfall_mat: ShaderMaterial
var _motes: CPUParticles3D
var _royal_cruisers: Array = []
var _lake_skiffs: Array = []
var _palace_banners: Array = []
var _world_time := 0.0
var _built := false

# Shared architectural materials
var _mat_sandstone: StandardMaterial3D
var _mat_limestone: StandardMaterial3D
var _mat_terracotta: StandardMaterial3D
var _mat_copper_dome: StandardMaterial3D
var _mat_copper_dark: StandardMaterial3D
var _mat_gold_finial: StandardMaterial3D
var _mat_window: StandardMaterial3D
var _mat_hedge: StandardMaterial3D
var _mat_plaza: StandardMaterial3D
var _mat_cliff_foundation: StandardMaterial3D

# Shared reusable meshes
var _ribbed_dome_mesh: ArrayMesh
var _wide_dome_mesh: ArrayMesh


# ============================================================ public api
func build_world() -> void:
	if _built:
		return
	_built = true
	_ensure_noise()
	_init_shared_assets()
	lake_centers = [
		{"center": MAIN_LAKE_CENTER, "radius": MAIN_LAKE_RADIUS, "water_y": WATER_Y},
	]
	_build_environment()
	_build_lights()
	_build_terrain()
	_build_water()
	_build_waterfall()
	_build_clouds()
	_build_habitats()
	_build_forests()
	_build_royal_cruisers()
	_build_lake_skiffs()
	_build_motes()


func terrain_height_at(x: float, z: float) -> float:
	_ensure_noise()
	var p := Vector2(x, z)
	var d := p.length()

	# Base rolling Naboo valleys & foothills
	var n1 := _n_main.get_noise_2d(x, z)
	var n_det := _n_detail.get_noise_2d(x, z)
	var ridge_raw := 1.0 - absf(_n_ridge.get_noise_2d(x, z))
	var ridge := ridge_raw * ridge_raw
	var high_noise := _n_ridge.get_noise_2d(x * 3.1 + 740.0, z * 3.1 - 520.0)

	# Perimeter Earth-like mountains (r > 430m, 65m - 145m)
	var foothill := smoothstep(260.0, 520.0, d)
	var mountain := smoothstep(430.0, 760.0, d)
	var outer_rim := smoothstep(700.0, 950.0, d)

	var h := 6.5 + n1 * 7.5 + n_det * 2.2
	h += foothill * (ridge * 28.0 + high_noise * 8.0)
	h += mountain * (36.0 + ridge * 62.0 + high_noise * 18.0)
	h += outer_rim * (32.0 + ridge * 24.0)

	# Winding river & central lake carving
	var river_d := _river_distance(x, z)
	var river_hw := _river_half_width(z)
	var river_f := 1.0 - smoothstep(river_hw * 0.58, river_hw * 1.65, river_d)
	h = lerpf(h, -2.4, river_f * 0.96)

	var lake_d := p.distance_to(MAIN_LAKE_CENTER)
	var lake_f := 1.0 - smoothstep(MAIN_LAKE_RADIUS * 0.58, MAIN_LAKE_RADIUS * 1.24, lake_d)
	h = lerpf(h, -2.8, lake_f * 0.98)

	# Clear gentle spawn corridor around (0, 90) heading -Z
	var spawn_f := 1.0 - smoothstep(46.0, 145.0, p.distance_to(SPAWN_CENTER))
	h = lerpf(h, 5.2, spawn_f * 0.90)

	# Keep the central sightline corridor gentle (-Z from spawn toward lake)
	if z > -60.0 and z < 160.0:
		var cor_x := 1.0 - smoothstep(22.0, 62.0, absf(x))
		var cor_z := smoothstep(-60.0, 20.0, z) * (1.0 - smoothstep(100.0, 160.0, z))
		var cor_f := cor_x * cor_z
		h = lerpf(h, maxf(h, 4.6) * 0.55 + 2.4, cor_f * 0.55)

	# Flatten gentle plateaus for secondary habitats
	var villa_f := 1.0 - smoothstep(38.0, 88.0, p.distance_to(VILLA_POS))
	h = lerpf(h, 10.5, villa_f * 0.92)

	var east_v_f := 1.0 - smoothstep(36.0, 82.0, p.distance_to(EAST_VILLAGE_POS))
	h = lerpf(h, 9.2, east_v_f * 0.90)

	var west_v_f := 1.0 - smoothstep(36.0, 82.0, p.distance_to(WEST_VILLAGE_POS))
	h = lerpf(h, 8.6, west_v_f * 0.90)

	# Grand Cliff Promontory around (180, -160) — plateau ~48m with sheer rocky walls
	var cliff_vec := p - CLIFF_CENTER
	var cliff_warp := _n_detail.get_noise_2d(x * 1.4 + 210.0, z * 1.4 - 180.0) * 16.0
	var cliff_ell := Vector2(cliff_vec.x * 0.90, cliff_vec.y * 1.02).length() + cliff_warp
	var cliff_mask := 1.0 - smoothstep(54.0, 94.0, cliff_ell)
	var cliff_plateau := CLIFF_HEIGHT + _n_detail.get_noise_2d(x * 0.6, z * 0.6) * 1.4
	# Keep a flatter crown directly beneath the palace footprint
	var crown_flat := 1.0 - smoothstep(28.0, 50.0, cliff_vec.length())
	cliff_plateau = lerpf(cliff_plateau, CLIFF_HEIGHT, crown_flat * 0.94)
	# Dramatic sheer edge curving upward from valley
	var cliff_curve := smoothstep(0.0, 1.0, cliff_mask)
	cliff_curve = cliff_curve * cliff_curve * (3.0 - 2.0 * cliff_curve)
	h = maxf(h, lerpf(h, cliff_plateau, cliff_curve))

	# Adjacent rock pillar for the slender watchtower minaret & arched bridge
	var min_d := p.distance_to(MINARET_POS) + _n_detail.get_noise_2d(x * 2.1, z * 2.1) * 4.5
	var min_mask := 1.0 - smoothstep(10.0, 25.0, min_d)
	var min_curve := min_mask * min_mask * (3.0 - 2.0 * min_mask)
	h = maxf(h, lerpf(h, MINARET_HEIGHT, min_curve))

	# Secondary rocky ridge spur extending behind the palace (+X, -Z)
	var spur_d := p.distance_to(CLIFF_CENTER + Vector2(92.0, -56.0)) + _n_detail.get_noise_2d(x * 1.1, z * 1.1) * 18.0
	var spur_mask := 1.0 - smoothstep(42.0, 118.0, spur_d)
	h = maxf(h, lerpf(h, 42.0 + n1 * 8.0, spur_mask * 0.92))

	return h


func is_water_at(x: float, z: float) -> bool:
	_ensure_noise()
	var p := Vector2(x, z)
	if p.distance_to(MAIN_LAKE_CENTER) <= MAIN_LAKE_RADIUS * 1.02:
		return terrain_height_at(x, z) < WATER_Y + 0.15
	if _river_distance(x, z) <= _river_half_width(z) * 1.05:
		return terrain_height_at(x, z) < WATER_Y + 0.15
	return terrain_height_at(x, z) < WATER_Y - 0.1


func get_avoidance_offset(pos: Vector3) -> Vector3:
	var out := Vector3.ZERO
	for o in obstacles:
		var op: Vector3 = o["pos"]
		var r: float = float(o["radius"])
		var dvec := pos - op
		var dist := dvec.length()
		var danger := r + 15.0
		if dist < danger and dist > 0.01:
			out += (dvec / dist) * ((danger - dist) / danger) * 2.4
	return out


func update_world(delta: float, player_pos: Vector3 = Vector3.ZERO) -> void:
	_world_time += delta
	# Drift sunlit cloud sheets gently across the sky
	for i in _cloud_layers.size():
		var info: Dictionary = _cloud_layers[i]
		var mat: ShaderMaterial = info["mat"]
		mat.set_shader_parameter("time_sec", _world_time * float(info["speed"]))
	if _water_mat:
		_water_mat.set_shader_parameter("time_sec", _world_time)
	if _waterfall_mat:
		_waterfall_mat.set_shader_parameter("time_sec", _world_time)
	if _motes:
		_motes.global_position = Vector3(player_pos.x, maxf(player_pos.y, 16.0), player_pos.z)
	# Serene Naboo Royal Cruisers gliding high over the horizon
	for c in _royal_cruisers:
		var node: Node3D = c["node"]
		var ang: float = float(c["phase"]) + _world_time * float(c["speed"])
		var center: Vector2 = c["center"]
		var rx: float = float(c["rx"])
		var rz: float = float(c["rz"])
		var base_y: float = float(c["y"])
		var pos := Vector3(center.x + cos(ang) * rx, base_y + sin(ang * 2.0) * 3.5, center.y + sin(ang) * rz)
		var next_a := ang + 0.04
		var next_pos := Vector3(center.x + cos(next_a) * rx, base_y + sin(next_a * 2.0) * 3.5, center.y + sin(next_a) * rz)
		node.position = pos
		node.look_at(next_pos, Vector3.UP)
		node.rotate_object_local(Vector3.FORWARD, deg_to_rad(sin(ang * 2.0) * 4.5))
	# Sunlit Naboo lake skiffs gently cruising across the turquoise lake
	for s in _lake_skiffs:
		var snode: Node3D = s["node"]
		var sang: float = float(s["phase"]) + _world_time * float(s["speed"])
		var sr: float = float(s["radius"])
		var dir_sign: float = float(s["dir"])
		var sp := Vector3(
			MAIN_LAKE_CENTER.x + cos(sang * dir_sign) * sr,
			WATER_Y + 0.08 + sin(_world_time * 1.9 + float(s["phase"])) * 0.09,
			MAIN_LAKE_CENTER.y + sin(sang * dir_sign) * (sr * 0.78)
		)
		var nsa := sang + 0.06
		var nsp := Vector3(
			MAIN_LAKE_CENTER.x + cos(nsa * dir_sign) * sr,
			sp.y,
			MAIN_LAKE_CENTER.y + sin(nsa * dir_sign) * (sr * 0.78)
		)
		snode.position = sp
		snode.look_at(nsp, Vector3.UP)
		snode.rotate_object_local(Vector3.FORWARD, sin(_world_time * 1.3 + float(s["phase"])) * 0.06)
	# Fluttering crimson & gold royal banners at Theed Palace
	for b in _palace_banners:
		var bcloth: Node3D = b["cloth"]
		var bphase: float = float(b["phase"])
		bcloth.rotation.x = sin(_world_time * 2.8 + bphase) * 0.14 + 0.08
		bcloth.rotation.z = cos(_world_time * 2.1 + bphase * 1.3) * 0.07


# ============================================================ noise & hydrology
func _ensure_noise() -> void:
	if _n_main != null:
		return
	_n_main = FastNoiseLite.new()
	_n_main.seed = 1999
	_n_main.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n_main.frequency = 0.0042
	_n_main.fractal_octaves = 4
	_n_main.fractal_lacunarity = 2.05
	_n_main.fractal_gain = 0.52

	_n_ridge = FastNoiseLite.new()
	_n_ridge.seed = 2049
	_n_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n_ridge.frequency = 0.0017
	_n_ridge.fractal_octaves = 3

	_n_detail = FastNoiseLite.new()
	_n_detail.seed = 8081
	_n_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n_detail.frequency = 0.014
	_n_detail.fractal_octaves = 3

	_n_color = FastNoiseLite.new()
	_n_color.seed = 4242
	_n_color.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n_color.frequency = 0.018
	_n_color.fractal_octaves = 2


func _river_center_x(z: float) -> float:
	# Passes directly through MAIN_LAKE_CENTER (-40, -120) and curves to the left
	# of the spawn valley corridor (+Z) while winding past the mountains (-Z).
	var dz := z + 120.0
	return -40.0 - sin(dz * 0.0072) * 86.0 - sin(dz * 0.0160) * 22.0


func _river_distance(x: float, z: float) -> float:
	return absf(x - _river_center_x(z))


func _river_half_width(z: float) -> float:
	var widen := 1.0 - smoothstep(60.0, 260.0, absf(z + 120.0))
	return lerpf(19.0, 34.0, widen)


# ============================================================ shared assets
func _std_mat(col: Color, rough: float = 0.6, metallic: float = 0.0, emission_col: Color = Color.BLACK, emission_energy: float = 0.0, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col, alpha) if alpha < 1.0 else col
	m.roughness = rough
	m.metallic = metallic
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = emission_col
		m.emission_energy_multiplier = emission_energy
	return m


func _init_shared_assets() -> void:
	_mat_sandstone = _std_mat(Color(0.72, 0.56, 0.36), 0.80, 0.02)
	_mat_limestone = _std_mat(Color(0.82, 0.73, 0.56), 0.72, 0.02)
	_mat_terracotta = _std_mat(Color(0.62, 0.40, 0.27), 0.84, 0.0)
	_mat_copper_dome = _std_mat(Color(0.14, 0.44, 0.44), 0.38, 0.42)
	_mat_copper_dark = _std_mat(Color(0.10, 0.33, 0.35), 0.44, 0.45)
	_mat_gold_finial = _std_mat(Color(0.74, 0.57, 0.28), 0.34, 0.72)
	_mat_window = _std_mat(Color(0.96, 0.80, 0.48), 0.25, 0.1, Color(1.0, 0.80, 0.44), 0.35)
	_mat_hedge = _std_mat(Color(0.10, 0.28, 0.10), 0.94, 0.0)
	_mat_plaza = _std_mat(Color(0.68, 0.61, 0.47), 0.78, 0.0)
	_mat_cliff_foundation = _std_mat(Color(0.36, 0.31, 0.25), 0.92, 0.0)

	_ribbed_dome_mesh = _build_dome_mesh(1.0, 1.05, 24, 10, 0.055)
	_wide_dome_mesh = _build_dome_mesh(1.0, 0.56, 28, 10, 0.032)


func _build_dome_mesh(radius: float, height: float, radial_segs: int, rings: int, rib_amp: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for r in rings + 1:
		var t := float(r) / float(rings)
		var phi := t * (PI * 0.5)
		var y := sin(phi) * height
		var cr := cos(phi) * radius
		for s in radial_segs + 1:
			var theta := TAU * float(s) / float(radial_segs)
			var rib := 1.0 + sin(theta * float(radial_segs) * 0.5) * rib_amp * (1.0 - t * 0.7)
			var x := cos(theta) * cr * rib
			var z := sin(theta) * cr * rib
			verts.append(Vector3(x, y, z))
			var n := Vector3(cos(theta) * cos(phi), sin(phi) * (radius / maxf(height, 0.1)), sin(theta) * cos(phi)).normalized()
			normals.append(n)
	var stride := radial_segs + 1
	for r in rings:
		for s in radial_segs:
			var a := r * stride + s
			var b := a + 1
			var c := a + stride
			var d := c + 1
			indices.append_array([a, b, c, b, d, c])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# ============================================================ atmosphere & sky
func _build_environment() -> void:
	var we := WorldEnvironment.new()
	we.name = "NabooEnvironment"
	var env := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.14, 0.40, 0.72)
	sky_mat.sky_horizon_color = Color(0.62, 0.80, 0.84)
	sky_mat.sky_curve = 0.14
	sky_mat.sky_energy_multiplier = 0.96
	sky_mat.ground_bottom_color = Color(0.10, 0.20, 0.14)
	sky_mat.ground_horizon_color = Color(0.48, 0.66, 0.64)
	sky_mat.ground_curve = 0.10
	sky_mat.sun_angle_max = 22.0
	sky_mat.sun_curve = 0.07
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.background_energy_multiplier = 0.98
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.56
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.90
	env.glow_enabled = true
	env.glow_intensity = 0.24
	env.glow_strength = 0.72
	env.glow_bloom = 0.03
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT

	# Painterly atmospheric perspective — clear lush foreground & valley, soft haze on distant mountains
	env.fog_enabled = true
	env.fog_light_color = Color(0.56, 0.74, 0.80)
	env.fog_light_energy = 0.55
	env.fog_sun_scatter = 0.16
	env.fog_density = 0.00024
	env.fog_sky_affect = 0.18
	env.fog_height = 18.0
	env.fog_height_density = 0.0006

	env.adjustment_enabled = true
	env.adjustment_brightness = 1.00
	env.adjustment_contrast = 1.09
	env.adjustment_saturation = 1.16
	env.ssao_enabled = true
	we.environment = env
	add_child(we)


func _build_lights() -> void:
	# Warm golden Naboo sunlight casting crisp dramatic shadows across cliffs & domes
	var sun := DirectionalLight3D.new()
	sun.name = "NabooSun"
	sun.light_color = Color(1.0, 0.88, 0.68)
	sun.light_energy = 1.38
	sun.rotation_degrees = Vector3(-34.0, -52.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 860.0
	sun.shadow_opacity = 0.58
	add_child(sun)

	# Cool sky-blue fill from opposite side so shaded sandstone glows warmly in contrast
	var fill := DirectionalLight3D.new()
	fill.name = "SkyFill"
	fill.light_color = Color(0.46, 0.72, 0.96)
	fill.light_energy = 0.34
	fill.rotation_degrees = Vector3(-22.0, 128.0, 0.0)
	fill.shadow_enabled = false
	add_child(fill)

	# Subtle warm meadow/sandstone bounce light upward onto overhangs & domes
	var bounce := DirectionalLight3D.new()
	bounce.name = "GroundBounce"
	bounce.light_color = Color(0.84, 0.72, 0.52)
	bounce.light_energy = 0.16
	bounce.rotation_degrees = Vector3(26.0, 42.0, 0.0)
	bounce.shadow_enabled = false
	add_child(bounce)


func _build_clouds() -> void:
	# Soft translucent multi-puff sunlit clouds using procedural fBm sky sheets
	# (airy painterly clouds with warm sunlit rims — never dark solid discs)
	var cloud_shader_code := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform float time_sec = 0.0;
uniform float density : hint_range(0.0, 1.0) = 0.56;
uniform vec2 wind_dir = vec2(0.012, 0.005);
uniform vec2 uv_scale = vec2(4.2, 4.2);
uniform vec2 seed_offset = vec2(0.0, 0.0);
uniform vec3 lit_color : source_color = vec3(0.99, 0.97, 0.93);
uniform vec3 shade_color : source_color = vec3(0.73, 0.84, 0.90);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash(i + vec2(0.0, 0.0)), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.52;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p = rot * p * 2.03 + vec2(17.1, 9.2);
		a *= 0.50;
	}
	return v;
}

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float edge_fade = 1.0 - smoothstep(0.28, 0.49, length(centered));
	vec2 uv = UV * uv_scale + seed_offset + wind_dir * time_sec;
	float n = fbm(uv);
	float n_sun = fbm(uv + vec2(-0.22, -0.14));
	float mask = smoothstep(1.0 - density, 1.0 - density + 0.34, n);
	float alpha = mask * edge_fade * 0.72;
	float shade = clamp((n - n_sun) * 2.1 + 0.58, 0.0, 1.0);
	ALBEDO = mix(shade_color, lit_color, shade);
	ALPHA = alpha;
}
"""
	var sh := Shader.new()
	sh.code = cloud_shader_code

	var configs := [
		{"y": 245.0, "size": Vector2(2800.0, 2800.0), "density": 0.52, "scale": Vector2(4.6, 4.6), "speed": 0.75, "seed": Vector2(0.0, 0.0), "lit": Color(1.0, 0.98, 0.93), "shade": Color(0.75, 0.86, 0.92)},
		{"y": 292.0, "size": Vector2(3200.0, 3200.0), "density": 0.46, "scale": Vector2(3.4, 3.4), "speed": 0.48, "seed": Vector2(11.4, 5.7), "lit": Color(0.99, 0.95, 0.89), "shade": Color(0.70, 0.83, 0.91)},
		{"y": 338.0, "size": Vector2(3600.0, 3600.0), "density": 0.40, "scale": Vector2(6.2, 6.2), "speed": 0.32, "seed": Vector2(-7.2, 14.3), "lit": Color(0.98, 0.99, 1.0), "shade": Color(0.78, 0.89, 0.95)},
	]

	for i in configs.size():
		var cfg: Dictionary = configs[i]
		var pm := PlaneMesh.new()
		pm.size = cfg["size"]
		pm.subdivide_width = 8
		pm.subdivide_depth = 8
		var mat := ShaderMaterial.new()
		mat.shader = sh
		mat.set_shader_parameter("density", cfg["density"])
		mat.set_shader_parameter("uv_scale", cfg["scale"])
		mat.set_shader_parameter("seed_offset", cfg["seed"])
		mat.set_shader_parameter("lit_color", cfg["lit"])
		mat.set_shader_parameter("shade_color", cfg["shade"])
		var mi := MeshInstance3D.new()
		mi.name = "NabooCloudLayer_%d" % i
		mi.mesh = pm
		mi.position = Vector3(0.0, float(cfg["y"]), -80.0)
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_cloud_layers.append({"node": mi, "mat": mat, "speed": float(cfg["speed"])})
		_cloud_mats.append(mat)


# ============================================================ terrain & water
func _build_terrain() -> void:
	var seg := TERRAIN_SEG
	var size := TERRAIN_SIZE
	var step := size / float(seg)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var e := 6.0

	var vert_count := (seg + 1) * (seg + 1)
	verts.resize(vert_count)
	normals.resize(vert_count)
	colors.resize(vert_count)

	var idx := 0
	for iz in seg + 1:
		var z := -size * 0.5 + float(iz) * step
		for ix in seg + 1:
			var x := -size * 0.5 + float(ix) * step
			var h := terrain_height_at(x, z)
			verts[idx] = Vector3(x, h, z)

			var dhx := (terrain_height_at(x + e, z) - terrain_height_at(x - e, z)) / (2.0 * e)
			var dhz := (terrain_height_at(x, z + e) - terrain_height_at(x, z - e)) / (2.0 * e)
			var n := Vector3(-dhx, 1.0, -dhz).normalized()
			normals[idx] = n

			var slope := 1.0 - n.y
			var cn := _n_color.get_noise_2d(x, z) * 0.5 + 0.5

			# Lush Earth-like emerald & olive meadow base (deep natural tones under ACES)
			var grass_lush := Color(0.09, 0.25, 0.09)
			var grass_olive := Color(0.16, 0.29, 0.10)
			var grass_sun := Color(0.24, 0.36, 0.12)
			var col := grass_lush.lerp(grass_olive, cn)
			col = col.lerp(grass_sun, smoothstep(0.52, 0.90, cn) * 0.60)

			# Deeper forest moss on rolling mid-hills
			col = col.lerp(Color(0.07, 0.19, 0.08), smoothstep(14.0, 38.0, h) * 0.60)

			# Steep rocky striated cliff faces (dramatic dark grey-ochre limestone)
			var rock_base := Color(0.22, 0.20, 0.17)
			var rock_ochre := Color(0.38, 0.31, 0.23)
			var rock_col := rock_base.lerp(rock_ochre, smoothstep(0.25, 0.78, sin(h * 0.52) * 0.5 + 0.5))
			col = col.lerp(rock_col, smoothstep(0.15, 0.42, slope) * 0.96)

			# High mountain ridges & soft misty peaks
			col = col.lerp(Color(0.26, 0.34, 0.38), smoothstep(66.0, 108.0, h) * 0.72)
			col = col.lerp(Color(0.58, 0.68, 0.72), smoothstep(104.0, 138.0, h) * 0.56)

			# Warm riverbanks / lakebed sand near water surface
			if h < WATER_Y + 2.4:
				var sand_f := 1.0 - smoothstep(WATER_Y - 0.5, WATER_Y + 2.4, h)
				col = col.lerp(Color(0.46, 0.40, 0.29), sand_f * 0.75)
			if h < WATER_Y - 0.3:
				col = col.lerp(Color(0.08, 0.22, 0.22), smoothstep(WATER_Y - 0.3, WATER_Y - 2.6, h) * 0.80)

			colors[idx] = col
			idx += 1

	indices.resize(seg * seg * 6)
	var ii := 0
	for iz in seg:
		for ix in seg:
			var a := iz * (seg + 1) + ix
			var b := a + 1
			var c := a + seg + 1
			var d := c + 1
			indices[ii] = a; indices[ii + 1] = b; indices[ii + 2] = c
			indices[ii + 3] = b; indices[ii + 4] = d; indices[ii + 5] = c
			ii += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 col = COLOR.rgb;
	float slope = 1.0 - clamp(v_world_nrm.y, 0.0, 1.0);
	float det1 = vnoise(v_world_pos.xz * 0.14);
	float det2 = vnoise(v_world_pos.xz * 0.48);
	// Grass & meadow micro-variation
	float meadow_var = (det1 * 0.65 + det2 * 0.35 - 0.5) * 0.24;
	col *= 1.0 + meadow_var * (1.0 - smoothstep(0.18, 0.48, slope));
	// Sedimentary rock striations on steep Naboo cliffs
	float strata = sin(v_world_pos.y * 0.95 + det1 * 4.2) * 0.5 + 0.5;
	float rock_mask = smoothstep(0.18, 0.42, slope);
	col *= mix(1.0, 0.66 + strata * 0.48, rock_mask);
	ALBEDO = col;
	ROUGHNESS = mix(0.92, 0.84, rock_mask);
	METALLIC = 0.0;
}
"""
	mat.shader = sh

	var mi := MeshInstance3D.new()
	mi.name = "NabooTerrain"
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)


func _build_water() -> void:
	# High-resolution water sheet at WATER_Y covering the lake + winding river.
	# Vertex COLOR.r stores water depth so shoreline blending & foam are exact and fast.
	var sx := 640.0
	var sz := 1480.0
	var seg_x := 80
	var seg_z := 120
	var cx := -40.0
	var cz := -80.0
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	var vert_count := (seg_x + 1) * (seg_z + 1)
	verts.resize(vert_count)
	normals.resize(vert_count)
	colors.resize(vert_count)

	var idx := 0
	for iz in seg_z + 1:
		var z := cz - sz * 0.5 + sz * float(iz) / float(seg_z)
		for ix in seg_x + 1:
			var x := cx - sx * 0.5 + sx * float(ix) / float(seg_x)
			var th := terrain_height_at(x, z)
			var depth := clampf((WATER_Y - th) / 4.2, 0.0, 1.0)
			verts[idx] = Vector3(x, WATER_Y, z)
			normals[idx] = Vector3.UP
			colors[idx] = Color(depth, 0.0, 0.0, 1.0)
			idx += 1

	indices.resize(seg_x * seg_z * 6)
	var ii := 0
	for iz in seg_z:
		for ix in seg_x:
			var a := iz * (seg_x + 1) + ix
			var b := a + 1
			var c := a + seg_x + 1
			var d := c + 1
			indices[ii] = a; indices[ii + 1] = b; indices[ii + 2] = c
			indices[ii + 3] = b; indices[ii + 4] = d; indices[ii + 5] = c
			ii += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform float time_sec = 0.0;
uniform vec3 shallow_color : source_color = vec3(0.24, 0.69, 0.68);
uniform vec3 deep_color : source_color = vec3(0.08, 0.36, 0.45);
uniform vec3 sky_tint : source_color = vec3(0.76, 0.89, 0.94);

varying vec3 v_world_pos;
varying float v_depth;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_depth = COLOR.r;
}

void fragment() {
	vec2 p = v_world_pos.xz;
	float w1 = sin(p.x * 0.24 + time_sec * 1.15 + p.y * 0.11);
	float w2 = cos(p.y * 0.31 - time_sec * 0.92 + p.x * 0.08);
	float w3 = sin((p.x + p.y) * 0.52 + time_sec * 1.75);
	vec3 n = normalize(vec3((w1 + w3 * 0.4) * 0.06, 1.0, (w2 - w3 * 0.4) * 0.06));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	float fresnel = pow(1.0 - max(dot(normalize(NORMAL), normalize(VIEW)), 0.0), 3.0);
	vec3 water_col = mix(shallow_color, deep_color, smoothstep(0.05, 0.72, v_depth));
	water_col = mix(water_col, sky_tint, fresnel * 0.68);

	// Delicate shoreline ripple foam
	float foam = (1.0 - smoothstep(0.01, 0.14, v_depth)) * smoothstep(0.0, 0.03, v_depth);
	foam *= 0.55 + 0.45 * sin(p.x * 0.4 + p.y * 0.35 + time_sec * 2.1);
	water_col = mix(water_col, vec3(0.92, 0.97, 0.98), clamp(foam * 0.65, 0.0, 0.65));

	ALBEDO = water_col;
	ROUGHNESS = mix(0.09, 0.18, foam);
	METALLIC = 0.12;
	ALPHA = smoothstep(0.0, 0.09, v_depth) * 0.94;
}
"""
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = sh

	var mi := MeshInstance3D.new()
	mi.name = "NabooWater"
	mi.mesh = mesh
	mi.material_override = _water_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_waterfall() -> void:
	# Cascading waterfall spilling off the western cliff rim of the Theed plateau
	var top := Vector3(122.0, CLIFF_HEIGHT - 1.5, -158.0)
	var bot := Vector3(88.0, WATER_Y, -152.0)
	var dir := bot - top
	var length := dir.length()
	var mid := (top + bot) * 0.5

	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform float time_sec = 0.0;

void fragment() {
	float edge = smoothstep(0.0, 0.18, UV.x) * smoothstep(1.0, 0.82, UV.x);
	float s1 = sin(UV.x * 26.0 + sin(UV.y * 8.0 - time_sec * 4.2) * 1.4) * 0.5 + 0.5;
	float s2 = sin(UV.x * 48.0 - UV.y * 12.0 + time_sec * 6.4) * 0.5 + 0.5;
	float flow = sin(UV.y * 14.0 - time_sec * 7.5) * 0.5 + 0.5;
	float foam = clamp(s1 * 0.55 + s2 * 0.35 + flow * 0.35, 0.0, 1.0);
	vec3 col = mix(vec3(0.45, 0.78, 0.84), vec3(0.95, 0.98, 1.0), foam);
	float mist_end = smoothstep(0.0, 0.12, UV.y) * smoothstep(1.0, 0.84, UV.y);
	ALBEDO = col;
	ALPHA = edge * (0.48 + 0.42 * foam) * (0.35 + 0.65 * mist_end);
}
"""
	_waterfall_mat = ShaderMaterial.new()
	_waterfall_mat.shader = sh

	var pm := PlaneMesh.new()
	pm.size = Vector2(16.0, length)
	pm.subdivide_width = 8
	pm.subdivide_depth = 16

	var mi := MeshInstance3D.new()
	mi.name = "CliffWaterfall"
	mi.mesh = pm
	mi.material_override = _waterfall_mat
	mi.position = mid
	add_child(mi)
	# Orient plane facing roughly toward the central lake (-X / +Z)
	mi.look_at_from_position(mid, mid + Vector3(-1.0, 0.35, 0.2).normalized(), dir.normalized())
	mi.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Soft particle mist cloud at waterfall base (replaces hard disc)
	var mist := CPUParticles3D.new()
	mist.name = "WaterfallMist"
	mist.amount = 36
	mist.lifetime = 2.6
	mist.local_coords = false
	mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	mist.emission_box_extents = Vector3(8.5, 1.8, 7.5)
	mist.direction = Vector3(-0.35, 1.0, 0.15)
	mist.spread = 48.0
	mist.gravity = Vector3(0.0, 0.8, 0.0)
	mist.initial_velocity_min = 1.6
	mist.initial_velocity_max = 3.8
	mist.scale_amount_min = 1.8
	mist.scale_amount_max = 4.2
	var m_sh := Shader.new()
	m_sh.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
void vertex() {
	float sc = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0] * sc,
		INV_VIEW_MATRIX[1] * sc,
		INV_VIEW_MATRIX[2] * sc,
		MODEL_MATRIX[3]
	);
}
void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float a = pow(clamp(1.0 - d, 0.0, 1.0), 1.8) * 0.24;
	ALBEDO = vec3(0.84, 0.93, 0.96);
	ALPHA = a;
}
"""
	var m_mat := ShaderMaterial.new()
	m_mat.shader = m_sh
	var m_quad := QuadMesh.new()
	m_quad.size = Vector2(3.4, 3.4)
	m_quad.material = m_mat
	mist.mesh = m_quad
	mist.position = bot + Vector3(-1.5, 2.2, 0.0)
	add_child(mist)


# ============================================================ Naboo / Theed habitats
func _build_habitats() -> void:
	habitat_anchors.clear()
	_build_theed_cliff_palace()
	_build_lakeside_estate()
	_build_village_outpost(EAST_VILLAGE_POS, "EastNabooVillage", 0.35)
	_build_village_outpost(WEST_VILLAGE_POS, "WestNabooVillage", -0.65)


func _add_domed_tower(parent: Node3D, local_pos: Vector3, radius: float, wall_h: float, dome_scale_y: float = 1.0, use_wide_dome: bool = false, finial_h: float = 4.2, with_foundation: float = 10.0, add_windows: bool = true) -> void:
	var g := Node3D.new()
	g.position = local_pos
	parent.add_child(g)

	# Stone cliff foundation below tower
	if with_foundation > 0.1:
		var base := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = radius * 1.08
		bm.bottom_radius = radius * 1.24
		bm.height = with_foundation
		bm.radial_segments = 18
		base.mesh = bm
		base.position.y = -with_foundation * 0.5 + 0.5
		base.material_override = _mat_cliff_foundation
		g.add_child(base)

	# Main sandstone cylinder wall
	var wall := MeshInstance3D.new()
	var wm := CylinderMesh.new()
	wm.top_radius = radius
	wm.bottom_radius = radius * 1.03
	wm.height = wall_h
	wm.radial_segments = 20
	wall.mesh = wm
	wall.position.y = wall_h * 0.5
	wall.material_override = _mat_sandstone
	g.add_child(wall)

	# Limestone cornice ring
	var cornice := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius * 1.09
	cm.bottom_radius = radius * 1.04
	cm.height = maxf(0.9, radius * 0.14)
	cm.radial_segments = 20
	cornice.mesh = cm
	cornice.position.y = wall_h - cm.height * 0.25
	cornice.material_override = _mat_limestone
	g.add_child(cornice)

	# Colonnade arched windows band
	if add_windows and wall_h >= 6.0:
		var win_count := clampi(int(roundf(radius * 1.35)), 6, 16)
		var win_mesh := BoxMesh.new()
		win_mesh.size = Vector3(radius * 0.26, clampf(wall_h * 0.34, 1.8, 4.4), 0.45)
		for i in win_count:
			var a := TAU * float(i) / float(win_count)
			var wmi := MeshInstance3D.new()
			wmi.mesh = win_mesh
			wmi.position = Vector3(cos(a) * (radius + 0.04), wall_h * 0.62, sin(a) * (radius + 0.04))
			wmi.rotation.y = -a + PI * 0.5
			wmi.material_override = _mat_window
			wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			g.add_child(wmi)

	# Iconic verdigris turquoise-teal copper dome
	var dome := MeshInstance3D.new()
	dome.mesh = _wide_dome_mesh if use_wide_dome else _ribbed_dome_mesh
	dome.position.y = wall_h + 0.1
	dome.scale = Vector3(radius * 1.04, radius * dome_scale_y, radius * 1.04)
	dome.material_override = _mat_copper_dark if use_wide_dome else _mat_copper_dome
	g.add_child(dome)

	# Cupola + bronze spire finial
	if finial_h > 0.2:
		var dome_top_y := wall_h + radius * dome_scale_y * (0.56 if use_wide_dome else 1.05)
		var cup := MeshInstance3D.new()
		var cpm := CylinderMesh.new()
		cpm.top_radius = maxf(0.45, radius * 0.12)
		cpm.bottom_radius = maxf(0.65, radius * 0.17)
		cpm.height = maxf(1.2, finial_h * 0.38)
		cpm.radial_segments = 10
		cup.mesh = cpm
		cup.position.y = dome_top_y + cpm.height * 0.25
		cup.material_override = _mat_limestone
		g.add_child(cup)

		var spire := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.08
		sm.bottom_radius = maxf(0.22, radius * 0.05)
		sm.height = finial_h
		sm.radial_segments = 8
		spire.mesh = sm
		spire.position.y = dome_top_y + cpm.height * 0.5 + finial_h * 0.45
		spire.material_override = _mat_gold_finial
		g.add_child(spire)


func _add_colonnade_arc(parent: Node3D, radius: float, height: float, count: int, start_a: float, end_a: float) -> void:
	var pil_mesh := CylinderMesh.new()
	pil_mesh.top_radius = 0.48
	pil_mesh.bottom_radius = 0.56
	pil_mesh.height = height
	pil_mesh.radial_segments = 8
	for i in count:
		var t := float(i) / maxf(1.0, float(count - 1))
		var a := lerpf(start_a, end_a, t)
		var pil := MeshInstance3D.new()
		pil.mesh = pil_mesh
		pil.position = Vector3(cos(a) * radius, height * 0.5, sin(a) * radius)
		pil.material_override = _mat_limestone
		parent.add_child(pil)


func _add_stone_bridge(parent: Node3D, a: Vector3, b: Vector3, width: float) -> void:
	var diff := b - a
	var flat_len := Vector2(diff.x, diff.z).length()
	var bridge := Node3D.new()
	parent.add_child(bridge)
	bridge.global_position = (a + b) * 0.5
	bridge.look_at_from_position((a + b) * 0.5, b, Vector3.UP)

	# Bridge roadway deck
	var deck := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(width, 2.2, flat_len + 2.0)
	deck.mesh = dm
	deck.material_override = _mat_limestone
	bridge.add_child(deck)

	# Side parapets
	for side in [-1.0, 1.0]:
		var wall := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.7, 1.5, flat_len + 2.0)
		wall.mesh = pm
		wall.position = Vector3(side * (width * 0.5 - 0.35), 1.6, 0.0)
		wall.material_override = _mat_sandstone
		bridge.add_child(wall)

	# Graceful curved arch ribs underneath the bridge (matching reference image!)
	var arch_segs := 10
	var seg_mesh := BoxMesh.new()
	seg_mesh.size = Vector3(width * 0.88, 2.0, flat_len / float(arch_segs) + 0.6)
	for i in arch_segs:
		var t := (float(i) + 0.5) / float(arch_segs)
		var z_off := (t - 0.5) * flat_len
		var u := (t - 0.5) * 2.0
		var arch_y := -10.5 * (u * u) - 1.4
		var rib := MeshInstance3D.new()
		rib.mesh = seg_mesh
		rib.position = Vector3(0.0, arch_y, z_off)
		rib.rotation.x = atan2(-21.0 * u / maxf(flat_len * 0.5, 1.0), 1.0)
		rib.material_override = _mat_sandstone
		bridge.add_child(rib)

	# Supporting bridge piers anchoring deep into the cliff slopes
	for end_s in [-0.42, 0.42]:
		var pier := MeshInstance3D.new()
		var pim := BoxMesh.new()
		pim.size = Vector3(width * 1.1, 28.0, 3.6)
		pier.mesh = pim
		pier.position = Vector3(0.0, -14.0, end_s * flat_len)
		pier.material_override = _mat_cliff_foundation
		bridge.add_child(pier)

	# Warm golden lantern posts lining the arched stone cliff bridge
	var lantern_post_mesh := CylinderMesh.new()
	lantern_post_mesh.top_radius = 0.14
	lantern_post_mesh.bottom_radius = 0.22
	lantern_post_mesh.height = 2.6
	lantern_post_mesh.radial_segments = 6
	var lantern_bulb_mesh := SphereMesh.new()
	lantern_bulb_mesh.radius = 0.42
	lantern_bulb_mesh.height = 0.84
	lantern_bulb_mesh.radial_segments = 8
	lantern_bulb_mesh.rings = 5
	var lantern_glow_mat := _std_mat(Color(1.0, 0.88, 0.54), 0.2, 0.0, Color(1.0, 0.78, 0.36), 1.65)
	for li in 4:
		var lt := lerpf(-0.38, 0.38, float(li) / 3.0)
		var lz := lt * flat_len
		for side in [-1.0, 1.0]:
			var lx := float(side) * (width * 0.5 - 0.35)
			var post := MeshInstance3D.new()
			post.mesh = lantern_post_mesh
			post.position = Vector3(lx, 3.4, lz)
			post.material_override = _mat_gold_finial
			bridge.add_child(post)
			var bulb := MeshInstance3D.new()
			bulb.mesh = lantern_bulb_mesh
			bulb.position = Vector3(lx, 4.9, lz)
			bulb.material_override = lantern_glow_mat
			bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bridge.add_child(bulb)
	for lpos_z in [-0.20 * flat_len, 0.20 * flat_len]:
		var warm_l := OmniLight3D.new()
		warm_l.light_color = Color(1.0, 0.80, 0.46)
		warm_l.light_energy = 1.8
		warm_l.omni_range = 24.0
		warm_l.shadow_enabled = false
		warm_l.position = Vector3(0.0, 5.2, lpos_z)
		bridge.add_child(warm_l)


func _build_theed_cliff_palace() -> void:
	var base_y := terrain_height_at(CLIFF_CENTER.x, CLIFF_CENTER.y)
	var root := Node3D.new()
	root.name = "TheedCliffPalace"
	root.position = Vector3(CLIFF_CENTER.x, base_y, CLIFF_CENTER.y)
	# Orient slightly toward the central valley/lake so opening view matches reference!
	root.rotation.y = deg_to_rad(-28.0)
	add_child(root)
	habitat_anchors.append(Vector3(CLIFF_CENTER.x, base_y, CLIFF_CENTER.y))

	# Grand stepped sandstone terrace anchored deep into the cliff rock
	var terrace := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 44.0
	tm.bottom_radius = 52.0
	tm.height = 18.0
	tm.radial_segments = 24
	terrace.mesh = tm
	terrace.position.y = -8.5
	terrace.material_override = _mat_cliff_foundation
	root.add_child(terrace)

	var plaza := MeshInstance3D.new()
	var plm := CylinderMesh.new()
	plm.top_radius = 42.0
	plm.bottom_radius = 42.0
	plm.height = 0.8
	plm.radial_segments = 24
	plaza.mesh = plm
	plaza.position.y = 0.3
	plaza.material_override = _mat_plaza
	root.add_child(plaza)

	# 1. Central Iconic Rotunda with Tall Ribbed Verdigris Copper Dome
	_add_domed_tower(root, Vector3(-6.0, 0.0, 4.0), 13.5, 19.0, 1.06, false, 6.2, 16.0, true)
	# Upper drum colonnade ring around central rotunda
	_add_colonnade_arc(root, 14.8, 7.5, 14, 0.0, TAU * 0.92)
	var lower_drum := MeshInstance3D.new()
	var ldm := CylinderMesh.new()
	ldm.top_radius = 15.6; ldm.bottom_radius = 16.2; ldm.height = 8.4; ldm.radial_segments = 20
	lower_drum.mesh = ldm
	lower_drum.position = Vector3(-6.0, 4.2, 4.0)
	lower_drum.material_override = _mat_limestone
	root.add_child(lower_drum)

	# 2. Grand Hall Wing (wide flattened turquoise-teal dome to the right)
	_add_domed_tower(root, Vector3(21.0, 0.0, -5.0), 18.5, 14.5, 1.12, true, 3.6, 20.0, true)

	# 3. Tall slender golden/terracotta bell tower between central & grand domes
	var bell := MeshInstance3D.new()
	var blm := CylinderMesh.new()
	blm.top_radius = 1.6; blm.bottom_radius = 2.3; blm.height = 28.0; blm.radial_segments = 12
	bell.mesh = blm
	bell.position = Vector3(6.5, 14.0, -2.5)
	bell.material_override = _mat_terracotta
	root.add_child(bell)
	var bell_cap := MeshInstance3D.new()
	var bcm := CylinderMesh.new()
	bcm.top_radius = 0.25; bcm.bottom_radius = 1.85; bcm.height = 4.5; bcm.radial_segments = 10
	bell_cap.mesh = bcm
	bell_cap.position = Vector3(6.5, 30.0, -2.5)
	bell_cap.material_override = _mat_copper_dark
	root.add_child(bell_cap)

	# 4. Flanking Domed Towers & Terraced Side Wings
	_add_domed_tower(root, Vector3(-22.5, 0.0, 12.0), 6.2, 16.5, 1.0, false, 3.4, 22.0, true)
	_add_domed_tower(root, Vector3(36.0, 0.0, 8.0), 7.8, 13.0, 0.96, false, 2.8, 22.0, true)
	_add_domed_tower(root, Vector3(41.0, 0.0, -14.0), 6.0, 10.5, 0.92, false, 2.2, 22.0, true)
	_add_domed_tower(root, Vector3(-16.0, 0.0, -15.0), 7.2, 15.0, 1.0, false, 3.8, 18.0, true)

	# Connecting sandstone gallery wing block
	var wing := MeshInstance3D.new()
	var wgm := BoxMesh.new()
	wgm.size = Vector3(24.0, 11.5, 12.0)
	wing.mesh = wgm
	wing.position = Vector3(7.0, 5.75, 2.0)
	wing.material_override = _mat_sandstone
	root.add_child(wing)

	# Tall slender needle spire rising behind the central palace
	var needle := MeshInstance3D.new()
	var nm := CylinderMesh.new()
	nm.top_radius = 0.14; nm.bottom_radius = 0.72; nm.height = 24.0; nm.radial_segments = 8
	needle.mesh = nm
	needle.position = Vector3(-18.0, 26.0, -9.0)
	needle.material_override = _mat_gold_finial
	root.add_child(needle)

	# Manicured Naboo garden hedges along the front terrace edge
	for i in 5:
		var hdg := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(4.8, 1.6, 1.8)
		hdg.mesh = hm
		hdg.position = Vector3(-12.0 + float(i) * 7.2, 1.2, 24.0)
		hdg.material_override = _mat_hedge
		root.add_child(hdg)

	# 6 fluttering crimson & gold Naboo royal banners along terrace & bridge entrance
	var mat_banner_crimson := _std_mat(Color(0.68, 0.12, 0.16), 0.72, 0.05)
	mat_banner_crimson.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.11; pole_mesh.bottom_radius = 0.16; pole_mesh.height = 11.5; pole_mesh.radial_segments = 6
	var cloth_mesh := BoxMesh.new()
	cloth_mesh.size = Vector3(1.9, 5.6, 0.14)
	var trim_mesh := BoxMesh.new()
	trim_mesh.size = Vector3(2.05, 0.45, 0.18)
	var banner_spots := [
		Vector3(-25.0, 0.8, 18.0),
		Vector3(-15.5, 0.8, 25.5),
		Vector3(-4.5, 0.8, 26.8),
		Vector3(6.5, 0.8, 26.8),
		Vector3(17.5, 0.8, 25.0),
		Vector3(28.0, 0.8, 18.5),
	]
	for bi in banner_spots.size():
		var bpos: Vector3 = banner_spots[bi]
		var bpole := MeshInstance3D.new()
		bpole.mesh = pole_mesh
		bpole.position = bpos + Vector3(0.0, 5.75, 0.0)
		bpole.material_override = _mat_gold_finial
		root.add_child(bpole)
		var pivot := Node3D.new()
		pivot.position = bpos + Vector3(0.0, 10.6, 0.35)
		root.add_child(pivot)
		var bcloth := MeshInstance3D.new()
		bcloth.mesh = cloth_mesh
		bcloth.position = Vector3(0.0, -2.8, 0.0)
		bcloth.material_override = mat_banner_crimson
		bcloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(bcloth)
		var btrim := MeshInstance3D.new()
		btrim.mesh = trim_mesh
		btrim.position = Vector3(0.0, -5.3, 0.0)
		btrim.material_override = _mat_gold_finial
		pivot.add_child(btrim)
		_palace_banners.append({"cloth": pivot, "phase": float(bi) * 1.15})

	# 5. Iconic Watchtower Minaret perched on rock pillar + Arched Stone Cliff Bridge
	var min_y := terrain_height_at(MINARET_POS.x, MINARET_POS.y)
	var min_root := Node3D.new()
	min_root.name = "TheedMinaretWatchtower"
	min_root.position = Vector3(MINARET_POS.x, min_y, MINARET_POS.y)
	add_child(min_root)
	_add_domed_tower(min_root, Vector3.ZERO, 3.8, 22.0, 1.25, false, 6.8, 26.0, true)

	# Graceful arched bridge connecting the cliffside palace terrace to the minaret pillar
	var bridge_a := Vector3(CLIFF_CENTER.x - 29.0, base_y + 4.5, CLIFF_CENTER.y + 18.0)
	var bridge_b := Vector3(MINARET_POS.x + 2.5, min_y + 11.5, MINARET_POS.y - 2.0)
	_add_stone_bridge(self, bridge_a, bridge_b, 4.4)

	# Register generous collision spheres (fly over & around cleanly!)
	obstacles.append({"pos": Vector3(CLIFF_CENTER.x, base_y + 16.0, CLIFF_CENTER.y), "radius": 24.0})
	obstacles.append({"pos": Vector3(MINARET_POS.x, min_y + 14.0, MINARET_POS.y), "radius": 6.5})


func _build_lakeside_estate() -> void:
	var base_y := terrain_height_at(VILLA_POS.x, VILLA_POS.y)
	var root := Node3D.new()
	root.name = "LakesideTheedEstate"
	root.position = Vector3(VILLA_POS.x, base_y, VILLA_POS.y)
	root.rotation.y = deg_to_rad(52.0)
	add_child(root)
	habitat_anchors.append(Vector3(VILLA_POS.x, base_y, VILLA_POS.y))

	var terrace := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(36.0, 10.0, 26.0)
	terrace.mesh = tm
	terrace.position.y = -4.6
	terrace.material_override = _mat_cliff_foundation
	root.add_child(terrace)

	_add_domed_tower(root, Vector3(0.0, 0.0, 0.0), 8.2, 11.0, 1.0, false, 3.8, 10.0, true)
	_add_domed_tower(root, Vector3(-12.5, 0.0, 5.0), 4.8, 8.8, 0.96, false, 2.2, 10.0, true)
	_add_domed_tower(root, Vector3(12.5, 0.0, -4.5), 5.2, 9.6, 0.96, false, 2.4, 10.0, true)

	# Arched boathouse colonnade facing the lake
	_add_colonnade_arc(root, 12.2, 5.8, 9, -PI * 0.45, PI * 0.45)

	obstacles.append({"pos": Vector3(VILLA_POS.x, base_y + 9.0, VILLA_POS.y), "radius": 13.0})


func _build_village_outpost(pos2d: Vector2, node_name: String, yaw: float) -> void:
	var base_y := terrain_height_at(pos2d.x, pos2d.y)
	var root := Node3D.new()
	root.name = node_name
	root.position = Vector3(pos2d.x, base_y, pos2d.y)
	root.rotation.y = yaw
	add_child(root)
	habitat_anchors.append(Vector3(pos2d.x, base_y, pos2d.y))

	# Circular sandstone plaza
	var plaza := MeshInstance3D.new()
	var plm := CylinderMesh.new()
	plm.top_radius = 24.0; plm.bottom_radius = 25.5; plm.height = 1.4; plm.radial_segments = 20
	plaza.mesh = plm
	plaza.position.y = -0.3
	plaza.material_override = _mat_plaza
	root.add_child(plaza)

	# Cluster of classical domed Naboo villas
	_add_domed_tower(root, Vector3(0.0, 0.0, 0.0), 6.2, 9.5, 1.0, false, 3.0, 8.0, true)
	_add_domed_tower(root, Vector3(-13.0, 0.0, 6.0), 4.6, 7.2, 0.92, true, 1.8, 8.0, true)
	_add_domed_tower(root, Vector3(12.0, 0.0, 8.5), 4.2, 6.8, 0.96, false, 1.6, 8.0, true)
	_add_domed_tower(root, Vector3(8.5, 0.0, -11.5), 5.0, 12.0, 1.05, false, 2.8, 8.0, true)

	obstacles.append({"pos": Vector3(pos2d.x, base_y + 7.5, pos2d.y), "radius": 10.5})


# ============================================================ lush forests (MultiMesh)
func _build_canopy_cluster_mesh() -> ArrayMesh:
	# Multi-lobe organic oak/Naboo canopy baked into one vertex-colored mesh
	var lobes := [
		{"pos": Vector3(0.0, 5.4, 0.0), "r": 2.45, "sy": 0.78},
		{"pos": Vector3(1.45, 4.9, 0.65), "r": 1.65, "sy": 0.74},
		{"pos": Vector3(-1.35, 5.0, 0.75), "r": 1.70, "sy": 0.72},
		{"pos": Vector3(0.45, 4.85, -1.45), "r": 1.62, "sy": 0.76},
		{"pos": Vector3(-0.75, 5.95, -0.35), "r": 1.55, "sy": 0.76},
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for l in lobes:
		var sm := SphereMesh.new()
		sm.radius = float(l["r"])
		sm.height = float(l["r"]) * 2.0 * float(l["sy"])
		sm.radial_segments = 9
		sm.rings = 5
		var arrays := sm.get_mesh_arrays()
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var ind: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var off: Vector3 = l["pos"]
		for i in ind.size():
			var vi := ind[i]
			var p := v[vi] + off
			var norm := n[vi]
			var top_f := clampf((p.y - 3.6) / 3.8, 0.0, 1.0)
			var col := Color(0.06, 0.19, 0.07).lerp(Color(0.18, 0.38, 0.12), top_f)
			st.set_color(col)
			st.set_normal(norm)
			st.add_vertex(p)
	return st.commit()


func _build_cypress_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tiers := [
		{"y": 3.2, "br": 1.55, "tr": 0.75, "h": 3.6, "c": Color(0.05, 0.18, 0.08)},
		{"y": 6.0, "br": 1.25, "tr": 0.45, "h": 3.8, "c": Color(0.08, 0.24, 0.10)},
		{"y": 8.9, "br": 0.82, "tr": 0.12, "h": 3.6, "c": Color(0.12, 0.31, 0.12)},
	]
	for t in tiers:
		var cm := CylinderMesh.new()
		cm.bottom_radius = float(t["br"])
		cm.top_radius = float(t["tr"])
		cm.height = float(t["h"])
		cm.radial_segments = 8
		var arrays := cm.get_mesh_arrays()
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var ind: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var off := Vector3(0.0, float(t["y"]), 0.0)
		var col: Color = t["c"]
		for i in ind.size():
			var vi := ind[i]
			st.set_color(col)
			st.set_normal(n[vi])
			st.add_vertex(v[vi] + off)
	return st.commit()


func _is_clear_for_tree(x: float, z: float, min_dist_from_habitat: float) -> bool:
	var p := Vector2(x, z)
	# Keep spawn flight corridor open
	if absf(x) < 38.0 and z > -220.0 and z < 190.0:
		return false
	# Keep river & lake clear
	if p.distance_to(MAIN_LAKE_CENTER) < MAIN_LAKE_RADIUS + 8.0:
		return false
	if _river_distance(x, z) < _river_half_width(z) + 9.0:
		return false
	# Keep waterfall chute & plunge pool completely clear of trees/bushes
	if p.distance_to(Vector2(122.0, -158.0)) < 20.0:
		return false
	if p.distance_to(Vector2(105.0, -155.0)) < 20.0:
		return false
	if p.distance_to(Vector2(88.0, -152.0)) < 20.0:
		return false
	# Keep buildings/plazas clear
	if p.distance_to(CLIFF_CENTER) < 38.0:
		return false
	if p.distance_to(MINARET_POS) < 11.0:
		return false
	if p.distance_to(VILLA_POS) < min_dist_from_habitat:
		return false
	if p.distance_to(EAST_VILLAGE_POS) < min_dist_from_habitat:
		return false
	if p.distance_to(WEST_VILLAGE_POS) < min_dist_from_habitat:
		return false
	return true


func _build_forests() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9001

	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.22
	trunk_mesh.bottom_radius = 0.44
	trunk_mesh.height = 4.6
	trunk_mesh.radial_segments = 6

	var canopy_mesh := _build_canopy_cluster_mesh()
	var cypress_mesh := _build_cypress_mesh()

	var trunk_mat := _std_mat(Color(0.32, 0.23, 0.16), 0.94)
	var canopy_mat := StandardMaterial3D.new()
	canopy_mat.vertex_color_use_as_albedo = true
	canopy_mat.roughness = 0.86

	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 1.6
	bush_mesh.height = 2.0
	bush_mesh.radial_segments = 8
	bush_mesh.rings = 4
	var bush_mat := _std_mat(Color(0.24, 0.47, 0.20), 0.92)

	var oak_transforms: Array[Transform3D] = []
	var oak_colors: Array[Color] = []
	var cypress_transforms: Array[Transform3D] = []
	var bush_transforms: Array[Transform3D] = []

	# 1. Lush broadleaf groves carpeting the valleys, foothills & cliff edges
	var target_oaks := 620
	var tries := 0
	while oak_transforms.size() < target_oaks and tries < 9000:
		tries += 1
		var a := rng.randf_range(0.0, TAU)
		var d := rng.randf_range(68.0, 620.0)
		var x := cos(a) * d
		var z := sin(a) * d
		if not _is_clear_for_tree(x, z, 28.0):
			continue
		var h := terrain_height_at(x, z)
		if h < WATER_Y + 1.4 or h > 72.0:
			continue
		var slope := absf(terrain_height_at(x + 6.0, z) - h) + absf(terrain_height_at(x, z + 6.0) - h)
		if slope > 8.5:
			continue
		var sc := rng.randf_range(0.85, 1.85)
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc, sc * rng.randf_range(0.9, 1.2), sc))
		oak_transforms.append(Transform3D(b, Vector3(x, h - 0.35, z)))
		var tint := rng.randf_range(0.84, 1.15)
		oak_colors.append(Color(tint, clampf(tint * rng.randf_range(0.95, 1.08), 0.7, 1.2), tint * 0.92))

	# 2. Ring of lush trees hugging the outer rim of the grand palace cliff plateau
	for i in 48:
		var a := TAU * float(i) / 48.0 + rng.randf_range(-0.08, 0.08)
		var r := rng.randf_range(40.0, 60.0)
		var x := CLIFF_CENTER.x + cos(a) * r
		var z := CLIFF_CENTER.y + sin(a) * r
		# Keep the waterfall lip clear
		if Vector2(x, z).distance_to(Vector2(122.0, -158.0)) < 16.0:
			continue
		var h := terrain_height_at(x, z)
		if h < 18.0:
			continue
		var sc := rng.randf_range(0.95, 1.55)
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * sc)
		oak_transforms.append(Transform3D(b, Vector3(x, h - 0.4, z)))
		oak_colors.append(Color(0.96, 1.06, 0.88))

	# 3. Slender cypress trees framing habitats, villas, and valley roads
	var target_cypress := 240
	tries = 0
	while cypress_transforms.size() < target_cypress and tries < 5000:
		tries += 1
		var x := 0.0
		var z := 0.0
		if cypress_transforms.size() < 64:
			# Place near habitat gardens
			var anchor: Vector3 = habitat_anchors[rng.randi_range(0, habitat_anchors.size() - 1)]
			var aa := rng.randf_range(0.0, TAU)
			var rr := rng.randf_range(24.0, 56.0)
			x = anchor.x + cos(aa) * rr
			z = anchor.z + sin(aa) * rr
		else:
			var aa := rng.randf_range(0.0, TAU)
			var rr := rng.randf_range(80.0, 520.0)
			x = cos(aa) * rr
			z = sin(aa) * rr
		if not _is_clear_for_tree(x, z, 24.0):
			continue
		var h := terrain_height_at(x, z)
		if h < WATER_Y + 1.5 or h > 76.0:
			continue
		var slope := absf(terrain_height_at(x + 6.0, z) - h) + absf(terrain_height_at(x, z + 6.0) - h)
		if slope > 9.5:
			continue
		var sc := rng.randf_range(0.85, 1.55)
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc, sc * rng.randf_range(0.95, 1.35), sc))
		cypress_transforms.append(Transform3D(b, Vector3(x, h - 0.3, z)))

	# 4. Meadow shrubs & bushes
	var target_bushes := 210
	tries = 0
	while bush_transforms.size() < target_bushes and tries < 4000:
		tries += 1
		var a := rng.randf_range(0.0, TAU)
		var d := rng.randf_range(55.0, 480.0)
		var x := cos(a) * d
		var z := sin(a) * d
		if not _is_clear_for_tree(x, z, 22.0):
			continue
		var h := terrain_height_at(x, z)
		if h < WATER_Y + 0.8 or h > 56.0:
			continue
		var sc := rng.randf_range(0.65, 1.55)
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc * 1.25, sc * 0.72, sc))
		bush_transforms.append(Transform3D(b, Vector3(x, h + 0.1, z)))

	_spawn_multimesh("OakTrunks", trunk_mesh, trunk_mat, oak_transforms, [], Vector3(0.0, 2.3, 0.0), false)
	_spawn_multimesh("OakCanopies", canopy_mesh, canopy_mat, oak_transforms, oak_colors, Vector3.ZERO, true)
	_spawn_multimesh("CypressTrunks", trunk_mesh, trunk_mat, cypress_transforms, [], Vector3(0.0, 1.8, 0.0), false)
	_spawn_multimesh("CypressFoliage", cypress_mesh, canopy_mat, cypress_transforms, [], Vector3.ZERO, true)
	_spawn_multimesh("MeadowBushes", bush_mesh, bush_mat, bush_transforms, [], Vector3.ZERO, false)


func _spawn_multimesh(node_name: String, mesh: Mesh, mat: Material, transforms: Array[Transform3D], colors: Array[Color], local_offset: Vector3, cast_shadows: bool) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		var tf: Transform3D = transforms[i]
		if local_offset != Vector3.ZERO:
			tf.origin += tf.basis * local_offset
		mm.set_instance_transform(i, tf)
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# ============================================================ living world traffic
func _build_royal_cruisers() -> void:
	# Sleek chrome-silver & gold Naboo Nubian-style cruisers gliding high over the horizon
	var mat_chrome := _std_mat(Color(0.84, 0.87, 0.90), 0.16, 0.92)
	var mat_canopy := _std_mat(Color(0.10, 0.16, 0.24), 0.12, 0.55)
	var mat_engine := _std_mat(Color(0.45, 0.90, 1.0), 0.15, 0.0, Color(0.35, 0.85, 1.0), 2.4)

	var body_mesh := CylinderMesh.new()
	body_mesh.top_radius = 0.35; body_mesh.bottom_radius = 2.2; body_mesh.height = 24.0; body_mesh.radial_segments = 14
	var tail_mesh := CylinderMesh.new()
	tail_mesh.top_radius = 2.2; tail_mesh.bottom_radius = 0.6; tail_mesh.height = 10.0; tail_mesh.radial_segments = 14
	var wing_mesh := BoxMesh.new()
	wing_mesh.size = Vector3(20.0, 0.55, 5.2)
	var trim_mesh := BoxMesh.new()
	trim_mesh.size = Vector3(19.0, 0.64, 0.95)
	var canopy_mesh := SphereMesh.new()
	canopy_mesh.radius = 1.6; canopy_mesh.height = 1.4; canopy_mesh.radial_segments = 12; canopy_mesh.rings = 6
	var nacelle_mesh := CylinderMesh.new()
	nacelle_mesh.top_radius = 0.9; nacelle_mesh.bottom_radius = 0.9; nacelle_mesh.height = 8.4; nacelle_mesh.radial_segments = 10
	var glow_mesh := SphereMesh.new()
	glow_mesh.radius = 0.72; glow_mesh.height = 1.44; glow_mesh.radial_segments = 8; glow_mesh.rings = 4

	var routes := [
		{"center": Vector2(40.0, -180.0), "rx": 350.0, "rz": 260.0, "y": 146.0, "speed": 0.055, "phase": 0.4, "scale": 1.25},
		{"center": Vector2(90.0, -140.0), "rx": 420.0, "rz": 330.0, "y": 164.0, "speed": -0.042, "phase": 2.3, "scale": 1.05},
		{"center": Vector2(-60.0, -210.0), "rx": 380.0, "rz": 280.0, "y": 176.0, "speed": 0.036, "phase": 4.4, "scale": 0.95},
	]
	for i in routes.size():
		var r: Dictionary = routes[i]
		var ship := Node3D.new()
		ship.name = "NabooRoyalCruiser_%d" % i
		ship.scale = Vector3.ONE * float(r["scale"])
		var body := MeshInstance3D.new()
		body.mesh = body_mesh
		body.rotation_degrees.x = -90.0
		body.position = Vector3(0.0, 0.0, -7.0)
		body.material_override = mat_chrome
		ship.add_child(body)
		var tail := MeshInstance3D.new()
		tail.mesh = tail_mesh
		tail.rotation_degrees.x = -90.0
		tail.position = Vector3(0.0, 0.0, 10.0)
		tail.material_override = mat_chrome
		ship.add_child(tail)
		var wings := MeshInstance3D.new()
		wings.mesh = wing_mesh
		wings.position = Vector3(0.0, -0.25, 2.5)
		wings.material_override = mat_chrome
		ship.add_child(wings)
		var trim := MeshInstance3D.new()
		trim.mesh = trim_mesh
		trim.position = Vector3(0.0, -0.22, 0.4)
		trim.material_override = _mat_gold_finial
		ship.add_child(trim)
		var canopy := MeshInstance3D.new()
		canopy.mesh = canopy_mesh
		canopy.scale = Vector3(0.95, 0.75, 2.3)
		canopy.position = Vector3(0.0, 1.35, -3.6)
		canopy.material_override = mat_canopy
		ship.add_child(canopy)
		for side in [-1.0, 1.0]:
			var nac := MeshInstance3D.new()
			nac.mesh = nacelle_mesh
			nac.rotation_degrees.x = -90.0
			nac.position = Vector3(float(side) * 7.8, -0.45, 3.8)
			nac.material_override = mat_chrome
			ship.add_child(nac)
			var eng := MeshInstance3D.new()
			eng.mesh = glow_mesh
			eng.position = Vector3(float(side) * 7.8, -0.45, 8.2)
			eng.material_override = mat_engine
			eng.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ship.add_child(eng)
		add_child(ship)
		_royal_cruisers.append({
			"node": ship,
			"center": r["center"],
			"rx": r["rx"],
			"rz": r["rz"],
			"y": r["y"],
			"speed": r["speed"],
			"phase": r["phase"],
		})


func _build_lake_skiffs() -> void:
	# Graceful cream-and-gold Naboo sailboats gliding across the central turquoise lake
	var mat_hull := _std_mat(Color(0.93, 0.87, 0.74), 0.58, 0.08)
	var mat_sail := _std_mat(Color(0.99, 0.96, 0.88), 0.76, 0.0)
	mat_sail.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mat_wake := _std_mat(Color(0.88, 0.96, 0.98), 0.4, 0.0, Color.BLACK, 0.0, 0.36)
	mat_wake.cull_mode = BaseMaterial3D.CULL_DISABLED

	var hull_mesh := CylinderMesh.new()
	hull_mesh.top_radius = 1.05; hull_mesh.bottom_radius = 0.72; hull_mesh.height = 6.2; hull_mesh.radial_segments = 8
	var bow_mesh := CylinderMesh.new()
	bow_mesh.top_radius = 0.1; bow_mesh.bottom_radius = 1.0; bow_mesh.height = 2.4; bow_mesh.radial_segments = 8
	var mast_mesh := CylinderMesh.new()
	mast_mesh.top_radius = 0.08; mast_mesh.bottom_radius = 0.12; mast_mesh.height = 6.8; mast_mesh.radial_segments = 6
	var sail_mesh := PrismMesh.new()
	sail_mesh.size = Vector3(3.6, 5.4, 0.14)
	var wake_mesh := PlaneMesh.new()
	wake_mesh.size = Vector2(2.6, 7.5)

	var configs := [
		{"radius": 24.0, "speed": 0.14, "phase": 0.2, "dir": 1.0, "scale": 1.05},
		{"radius": 38.0, "speed": 0.11, "phase": 1.9, "dir": -1.0, "scale": 0.92},
		{"radius": 52.0, "speed": 0.09, "phase": 3.4, "dir": 1.0, "scale": 1.15},
		{"radius": 31.0, "speed": 0.125, "phase": 4.8, "dir": -1.0, "scale": 0.88},
		{"radius": 60.0, "speed": 0.075, "phase": 5.9, "dir": 1.0, "scale": 1.0},
	]
	for i in configs.size():
		var cfg: Dictionary = configs[i]
		var boat := Node3D.new()
		boat.name = "NabooLakeSkiff_%d" % i
		boat.scale = Vector3.ONE * float(cfg["scale"])
		var hull := MeshInstance3D.new()
		hull.mesh = hull_mesh
		hull.rotation_degrees.x = -90.0
		hull.scale = Vector3(1.15, 1.0, 0.52)
		hull.position = Vector3(0.0, 0.35, 0.0)
		hull.material_override = mat_hull
		boat.add_child(hull)
		var bow := MeshInstance3D.new()
		bow.mesh = bow_mesh
		bow.rotation_degrees.x = -90.0
		bow.scale = Vector3(1.1, 1.0, 0.45)
		bow.position = Vector3(0.0, 0.45, -4.2)
		bow.material_override = _mat_gold_finial
		boat.add_child(bow)
		var mast := MeshInstance3D.new()
		mast.mesh = mast_mesh
		mast.position = Vector3(0.0, 3.6, -0.4)
		mast.material_override = _mat_gold_finial
		boat.add_child(mast)
		var sail := MeshInstance3D.new()
		sail.mesh = sail_mesh
		sail.rotation_degrees.y = 76.0
		sail.position = Vector3(0.35, 3.9, 0.25)
		sail.material_override = mat_sail
		sail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		boat.add_child(sail)
		var wake := MeshInstance3D.new()
		wake.mesh = wake_mesh
		wake.position = Vector3(0.0, 0.04, 5.4)
		wake.material_override = mat_wake
		wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		boat.add_child(wake)
		add_child(boat)
		_lake_skiffs.append({
			"node": boat,
			"radius": cfg["radius"],
			"speed": cfg["speed"],
			"phase": cfg["phase"],
			"dir": cfg["dir"],
		})


# ============================================================ atmospheric motes
func _build_motes() -> void:
	_motes = CPUParticles3D.new()
	_motes.name = "SunlitPollen"
	_motes.amount = 110
	_motes.lifetime = 8.0
	_motes.local_coords = false
	_motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_motes.emission_box_extents = Vector3(110.0, 42.0, 110.0)
	_motes.direction = Vector3(0.4, 0.25, 0.2)
	_motes.spread = 180.0
	_motes.gravity = Vector3(0.0, 0.12, 0.0)
	_motes.initial_velocity_min = 0.35
	_motes.initial_velocity_max = 1.25
	var sm := SphereMesh.new()
	sm.radius = 0.18
	sm.height = 0.36
	sm.radial_segments = 4
	sm.rings = 2
	sm.material = _std_mat(Color(1.0, 0.96, 0.78), 1.0, 0.0, Color(1.0, 0.95, 0.72), 1.25, 0.72)
	_motes.mesh = sm
	_motes.position = Vector3(SPAWN_CENTER.x, 22.0, SPAWN_CENTER.y)
	add_child(_motes)
