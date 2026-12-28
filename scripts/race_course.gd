extends Node3D
## Closed 3D Catmull-Rom aerial race course winding through Naboo vistas.
## Renders glowing energy circle gates, animated holographic inner rims,
## floating anchor emitters, subtle guide ribbons/chevrons, and highlights
## the active next gate in pulsing golden-cyan.

signal gate_passed(gate_index: int, boost_bonus: float, score_bonus: int, chain_count: int)

const GATE_COUNT := 27
const GATE_RADIUS := 21.0
const SAMPLES_PER_SEG := 40
const BOOST_BONUS := 24.0
const SCORE_BONUS := 100
const TERRAIN_CLEARANCE := 16.0

const WAYPOINTS := [
	Vector3(0, 46, 55),
	Vector3(0, 42, -35),
	Vector3(95, 56, -110),
	Vector3(190, 72, -175),   # sweeping past cliffside Theed Palace
	Vector3(215, 58, -265),
	Vector3(95, 26, -305),    # low valley dive over river/animals
	Vector3(-55, 24, -275),   # skimming emerald lake & grazing meadows
	Vector3(-215, 42, -195),  # banking past lakeside villa
	Vector3(-320, 68, -50),
	Vector3(-280, 92, 130),   # high sky pass near pterodactyls
	Vector3(-135, 58, 215),
	Vector3(35, 48, 175),
]

const RING_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform vec4 base_color : source_color = vec4(0.04, 0.72, 0.92, 0.48);
uniform vec4 active_color : source_color = vec4(1.0, 0.72, 0.12, 0.72);
uniform float is_active = 0.0;
uniform float time_sec = 0.0;
uniform float flash = 0.0;
uniform float alpha_scale = 1.0;

void fragment() {
	float angle = UV.x * 6.28318530718;
	float across = UV.y;
	// Crisp rotating energy pulses + subtle chevron flow without daylight blowout
	float pulse = 0.62 + 0.38 * sin(angle * 6.0 - time_sec * (3.0 + is_active * 2.5) + across * 3.14159);
	float chev = smoothstep(0.62, 0.96, sin(angle * 12.0 - time_sec * 4.5 + abs(across - 0.5) * 6.0));
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 1.4);
	vec3 base_rgb = mix(base_color.rgb, active_color.rgb, is_active);
	vec3 highlight = mix(vec3(0.45, 0.96, 1.0), vec3(1.0, 0.92, 0.55), is_active);
	vec3 col = mix(base_rgb, highlight, chev * 0.35 + fres * 0.25 + flash * 0.55);
	float alpha = mix(base_color.a, active_color.a, is_active) * alpha_scale;
	alpha *= (0.58 + 0.32 * pulse + 0.22 * fres);
	alpha = clamp(alpha + flash * 0.28, 0.0, 0.88);
	ALBEDO = col * (0.86 + is_active * 0.16 + flash * 0.32);
	ALPHA = alpha;
}
"""

var current_gate_idx := 0
var gates_passed_total := 0
var ring_chain := 0
var total_length := 1.0

var _samples: PackedVector3Array = PackedVector3Array()
var _cum_len: PackedFloat32Array = PackedFloat32Array()
var _gates: Array = []       # Array of Dictionaries
var _chevrons: Array = []    # Array of {node, base_scale, phase, mat}
var _time := 0.0
var _prev_signed_dist := 0.0
var _has_prev_player := false

var _ring_shader: Shader
var _emitter_mat: StandardMaterial3D
var _emitter_glow_mat: StandardMaterial3D
var _emitter_active_mat: StandardMaterial3D
var _ribbon_mat: StandardMaterial3D
var _chev_mat: StandardMaterial3D
var _chev_active_mat: StandardMaterial3D
var _gates_root: Node3D
var _guides_root: Node3D

func build_course(world_provider: Node) -> void:
	for c in get_children():
		c.queue_free()
	_gates.clear()
	_chevrons.clear()
	_samples.clear()
	_cum_len.clear()
	current_gate_idx = 0
	gates_passed_total = 0
	_has_prev_player = false

	_ring_shader = Shader.new()
	_ring_shader.code = RING_SHADER_CODE

	_emitter_mat = StandardMaterial3D.new()
	_emitter_mat.albedo_color = Color(0.56, 0.66, 0.74)
	_emitter_mat.metallic = 0.82
	_emitter_mat.roughness = 0.26

	_emitter_glow_mat = StandardMaterial3D.new()
	_emitter_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_emitter_glow_mat.albedo_color = Color(0.08, 0.82, 0.98)
	_emitter_glow_mat.emission_enabled = true
	_emitter_glow_mat.emission = Color(0.05, 0.75, 0.95)
	_emitter_glow_mat.emission_energy_multiplier = 1.15

	_emitter_active_mat = StandardMaterial3D.new()
	_emitter_active_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_emitter_active_mat.albedo_color = Color(1.0, 0.76, 0.16)
	_emitter_active_mat.emission_enabled = true
	_emitter_active_mat.emission = Color(1.0, 0.72, 0.12)
	_emitter_active_mat.emission_energy_multiplier = 1.35

	_ribbon_mat = StandardMaterial3D.new()
	_ribbon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ribbon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ribbon_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ribbon_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_ribbon_mat.albedo_color = Color(0.06, 0.74, 0.94, 0.16)

	_chev_mat = StandardMaterial3D.new()
	_chev_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_chev_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_chev_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_chev_mat.albedo_color = Color(0.06, 0.78, 0.96, 0.56)

	_chev_active_mat = StandardMaterial3D.new()
	_chev_active_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_chev_active_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_chev_active_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_chev_active_mat.albedo_color = Color(1.0, 0.74, 0.14, 0.86)

	_build_spline_samples(world_provider)

	_gates_root = Node3D.new()
	_gates_root.name = "EnergyGates"
	add_child(_gates_root)

	_guides_root = Node3D.new()
	_guides_root.name = "CourseGuides"
	add_child(_guides_root)

	_build_gates()
	_build_guide_ribbons()
	_build_guide_chevrons()
	_refresh_active_highlight()

func _catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (
		(2.0 * p1) +
		(-p0 + p2) * t +
		(2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 +
		(-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)

func _build_spline_samples(world_provider: Node) -> void:
	var n := WAYPOINTS.size()
	var has_terrain := world_provider != null and world_provider.has_method("terrain_height_at")
	var acc := 0.0
	for i in n:
		var p0: Vector3 = WAYPOINTS[(i - 1 + n) % n]
		var p1: Vector3 = WAYPOINTS[i]
		var p2: Vector3 = WAYPOINTS[(i + 1) % n]
		var p3: Vector3 = WAYPOINTS[(i + 2) % n]
		for s in SAMPLES_PER_SEG:
			var t := float(s) / float(SAMPLES_PER_SEG)
			var pt := _catmull_rom(p0, p1, p2, p3, t)
			if has_terrain:
				var th := float(world_provider.call("terrain_height_at", pt.x, pt.z))
				pt.y = maxf(pt.y, th + TERRAIN_CLEARANCE)
			if _samples.size() > 0:
				acc += pt.distance_to(_samples[_samples.size() - 1])
			_samples.append(pt)
			_cum_len.append(acc)
	# Close loop length back to sample 0
	if _samples.size() > 1:
		acc += _samples[_samples.size() - 1].distance_to(_samples[0])
	total_length = maxf(acc, 1.0)

func sample_pos(dist: float) -> Vector3:
	var count := _samples.size()
	if count == 0:
		return Vector3.ZERO
	var d := fposmod(dist, total_length)
	# Binary search cumulative length
	var lo := 0
	var hi := count - 1
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if _cum_len[mid] <= d:
			lo = mid
		else:
			hi = mid - 1
	var nxt := (lo + 1) % count
	var d0 := _cum_len[lo]
	var d1 := _cum_len[nxt] if nxt > 0 else total_length
	var seg_len := maxf(d1 - d0, 0.0001)
	var frac := clampf((d - d0) / seg_len, 0.0, 1.0)
	return _samples[lo].lerp(_samples[nxt], frac)

func sample_tangent(dist: float) -> Vector3:
	var a := sample_pos(dist - 2.0)
	var b := sample_pos(dist + 2.0)
	var dir := b - a
	if dir.length_squared() < 0.00001:
		return Vector3.FORWARD
	return dir.normalized()

func find_closest_dist(pos: Vector3) -> float:
	var count := _samples.size()
	if count == 0:
		return 0.0
	var best_idx := 0
	var best_d2 := INF
	for i in count:
		var d2 := pos.distance_squared_to(_samples[i])
		if d2 < best_d2:
			best_d2 = d2
			best_idx = i
	return _cum_len[best_idx]

func get_next_gate_info() -> Dictionary:
	if _gates.is_empty():
		return {"pos": Vector3.ZERO, "index": 0, "tangent": Vector3.FORWARD}
	var g: Dictionary = _gates[current_gate_idx]
	return {
		"pos": g["pos"],
		"index": current_gate_idx,
		"tangent": g["tangent"],
	}

func reset_progress(player_pos: Vector3) -> void:
	gates_passed_total = 0
	ring_chain = 0
	_has_prev_player = false
	if _gates.is_empty():
		current_gate_idx = 0
		return
	var p_dist := find_closest_dist(player_pos)
	# Pick the first gate at least 20m ahead along the spline
	var best_idx := 0
	var best_ahead := INF
	for i in _gates.size():
		var gd: float = _gates[i]["dist"]
		var ahead := fposmod(gd - p_dist, total_length)
		if ahead >= 18.0 and ahead < best_ahead:
			best_ahead = ahead
			best_idx = i
	current_gate_idx = best_idx
	_prev_signed_dist = ((player_pos - (_gates[current_gate_idx]["pos"] as Vector3))
		.dot(_gates[current_gate_idx]["tangent"] as Vector3))
	_has_prev_player = true
	for g in _gates:
		g["flash"] = 0.0
	_refresh_active_highlight()

func _basis_from_tangent(tangent: Vector3) -> Basis:
	var fwd := tangent.normalized()
	var up := Vector3.UP
	if absf(fwd.dot(up)) > 0.96:
		up = Vector3.RIGHT
	return Basis.looking_at(fwd, up)

func _build_gates() -> void:
	var outer_torus := TorusMesh.new()
	outer_torus.inner_radius = GATE_RADIUS - 0.34
	outer_torus.outer_radius = GATE_RADIUS + 0.34
	outer_torus.rings = 56
	outer_torus.ring_segments = 12

	var inner_torus := TorusMesh.new()
	inner_torus.inner_radius = GATE_RADIUS - 1.35
	inner_torus.outer_radius = GATE_RADIUS - 0.30
	inner_torus.rings = 56
	inner_torus.ring_segments = 8

	var pod_mesh := BoxMesh.new()
	pod_mesh.size = Vector3(0.75, 1.4, 1.15)

	var tip_mesh := CylinderMesh.new()
	tip_mesh.top_radius = 0.26
	tip_mesh.bottom_radius = 0.26
	tip_mesh.height = 1.65
	tip_mesh.radial_segments = 10

	var beacon_bar := BoxMesh.new()
	beacon_bar.size = Vector3(0.55, 3.6, 0.55)

	var spacing := total_length / float(GATE_COUNT)
	for i in GATE_COUNT:
		var d := float(i) * spacing
		var pos := sample_pos(d)
		var tan_dir := sample_tangent(d)

		var root := Node3D.new()
		root.position = pos
		root.basis = _basis_from_tangent(tan_dir)
		_gates_root.add_child(root)

		var shader_mat := ShaderMaterial.new()
		shader_mat.shader = _ring_shader
		shader_mat.set_shader_parameter("is_active", 0.0)
		shader_mat.set_shader_parameter("time_sec", 0.0)
		shader_mat.set_shader_parameter("flash", 0.0)
		shader_mat.set_shader_parameter("alpha_scale", 1.0)

		var inner_mat := ShaderMaterial.new()
		inner_mat.shader = _ring_shader
		inner_mat.set_shader_parameter("is_active", 0.0)
		inner_mat.set_shader_parameter("time_sec", 0.0)
		inner_mat.set_shader_parameter("flash", 0.0)
		inner_mat.set_shader_parameter("alpha_scale", 0.38)

		var outer_mi := MeshInstance3D.new()
		outer_mi.mesh = outer_torus
		outer_mi.rotation_degrees.x = 90.0
		outer_mi.material_override = shader_mat
		outer_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(outer_mi)

		var inner_mi := MeshInstance3D.new()
		inner_mi.mesh = inner_torus
		inner_mi.rotation_degrees.x = 90.0
		inner_mi.material_override = inner_mat
		inner_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(inner_mi)

		# 6 sleek metallic collar emitters hugging the ring rim
		var tips: Array = []
		for k in 6:
			var ang := float(k) * (TAU / 6.0)
			var radial := Vector3(cos(ang), sin(ang), 0.0)
			var pod := MeshInstance3D.new()
			pod.mesh = pod_mesh
			pod.position = radial * (GATE_RADIUS + 0.08)
			pod.rotation.z = ang
			pod.material_override = _emitter_mat
			pod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(pod)

			var tip := MeshInstance3D.new()
			tip.mesh = tip_mesh
			tip.position = radial * (GATE_RADIUS - 0.16)
			tip.rotation.z = ang
			tip.material_override = _emitter_glow_mat
			tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(tip)
			tips.append(tip)

		# Animated chevron beacons shown brightly on the next active gate
		var beacon_pivot := Node3D.new()
		beacon_pivot.visible = false
		root.add_child(beacon_pivot)
		for k in 4:
			var ang := float(k) * (TAU / 4.0) + PI * 0.25
			var chev := Node3D.new()
			chev.position = Vector3(cos(ang), sin(ang), 0.0) * (GATE_RADIUS + 4.4)
			chev.rotation.z = ang + PI * 0.5
			var left_b := MeshInstance3D.new()
			left_b.mesh = beacon_bar
			left_b.position = Vector3(-1.35, -0.7, 0.0)
			left_b.rotation_degrees.z = -38.0
			left_b.material_override = _chev_active_mat
			left_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chev.add_child(left_b)
			var right_b := MeshInstance3D.new()
			right_b.mesh = beacon_bar
			right_b.position = Vector3(1.35, -0.7, 0.0)
			right_b.rotation_degrees.z = 38.0
			right_b.material_override = _chev_active_mat
			right_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chev.add_child(right_b)
			beacon_pivot.add_child(chev)

		_gates.append({
			"node": root,
			"pos": pos,
			"dist": d,
			"tangent": tan_dir,
			"mat": shader_mat,
			"inner_mat": inner_mat,
			"tips": tips,
			"beacon_pivot": beacon_pivot,
			"flash": 0.0,
		})

func _build_guide_ribbons() -> void:
	# Two delicate translucent energy rails along the lower edges of the track
	var steps := 160
	var half_w := 0.55
	var edge_x := GATE_RADIUS * 0.62
	var edge_y := -GATE_RADIUS * 0.42
	for side in [-1.0, 1.0]:
		var side_f: float = float(side)
		var im := ImmediateMesh.new()
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _ribbon_mat)
		for i in steps + 1:
			var d := (float(i % steps) / float(steps)) * total_length
			var p := sample_pos(d)
			var t := sample_tangent(d)
			var right := t.cross(Vector3.UP)
			if right.length_squared() < 0.0001:
				right = Vector3.RIGHT
			else:
				right = right.normalized()
			var up := right.cross(t).normalized()
			var center: Vector3 = p + right * (side_f * edge_x) + up * edge_y
			im.surface_add_vertex(center - right * half_w)
			im.surface_add_vertex(center + right * half_w)
		im.surface_end()
		var mi := MeshInstance3D.new()
		mi.mesh = im
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_guides_root.add_child(mi)

func _build_guide_chevrons() -> void:
	var bar := BoxMesh.new()
	bar.size = Vector3(0.45, 0.45, 4.6)
	var spacing := total_length / float(GATE_COUNT)
	var sub_count := 3
	for i in GATE_COUNT:
		var base_d := float(i) * spacing
		for s in range(1, sub_count + 1):
			var d := base_d + spacing * (float(s) / float(sub_count + 1))
			var pos := sample_pos(d)
			var tan_dir := sample_tangent(d)
			var chev := Node3D.new()
			chev.position = pos + Vector3(0, -3.5, 0)
			chev.basis = _basis_from_tangent(tan_dir)
			var lb := MeshInstance3D.new()
			lb.mesh = bar
			lb.position = Vector3(-1.55, 0, 0.9)
			lb.rotation_degrees.y = 38.0
			lb.material_override = _chev_mat
			lb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chev.add_child(lb)
			var rb := MeshInstance3D.new()
			rb.mesh = bar
			rb.position = Vector3(1.55, 0, 0.9)
			rb.rotation_degrees.y = -38.0
			rb.material_override = _chev_mat
			rb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chev.add_child(rb)
			_guides_root.add_child(chev)
			_chevrons.append({
				"node": chev,
				"dist": d,
				"phase": float(i * sub_count + s) * 0.55,
				"gate_idx": i,
				"left": lb,
				"right": rb,
			})

func _refresh_active_highlight() -> void:
	for i in _gates.size():
		var g: Dictionary = _gates[i]
		var active := (i == current_gate_idx)
		var mat: ShaderMaterial = g["mat"]
		mat.set_shader_parameter("is_active", 1.0 if active else 0.0)
		var inner_mat: ShaderMaterial = g["inner_mat"]
		inner_mat.set_shader_parameter("is_active", 1.0 if active else 0.0)
		var bp: Node3D = g["beacon_pivot"]
		bp.visible = active
		var tip_mat := _emitter_active_mat if active else _emitter_glow_mat
		for tip in g["tips"]:
			(tip as MeshInstance3D).material_override = tip_mat
	for ch in _chevrons:
		var is_next: bool = (int(ch["gate_idx"]) == ((current_gate_idx - 1 + _gates.size()) % maxi(_gates.size(), 1)))
		var cm := _chev_active_mat if is_next else _chev_mat
		(ch["left"] as MeshInstance3D).material_override = cm
		(ch["right"] as MeshInstance3D).material_override = cm

func update_course(delta: float, player_pos: Vector3) -> void:
	if _gates.is_empty():
		return
	_time += delta

	# Animate gates
	for i in _gates.size():
		var g: Dictionary = _gates[i]
		var active := (i == current_gate_idx)
		var flash: float = maxf(0.0, float(g["flash"]) - delta * 2.2)
		g["flash"] = flash
		var mat: ShaderMaterial = g["mat"]
		mat.set_shader_parameter("time_sec", _time)
		var chain_boost := minf(float(ring_chain) * 0.04, 0.28) if active else 0.0
		mat.set_shader_parameter("flash", maxf(flash, chain_boost))
		var inner_mat: ShaderMaterial = g["inner_mat"]
		inner_mat.set_shader_parameter("time_sec", _time)
		inner_mat.set_shader_parameter("flash", maxf(flash, chain_boost))
		var root: Node3D = g["node"]
		var target_scale := 1.0 + flash * 0.22
		if active:
			var pulse_speed := 4.5 + float(ring_chain) * 0.75
			var pulse_amp := 0.045 + float(ring_chain) * 0.008
			target_scale += sin(_time * pulse_speed) * pulse_amp
			var bp: Node3D = g["beacon_pivot"]
			bp.rotation.z += delta * (1.15 + float(ring_chain) * 0.18)
		root.scale = Vector3.ONE * target_scale

	# Animate path chevrons with traveling forward wave
	for ch in _chevrons:
		var wave := 0.72 + 0.38 * sin(_time * 5.0 - float(ch["phase"]))
		var node: Node3D = ch["node"]
		node.scale = Vector3.ONE * wave

	# Detect passing through or advancing past the active gate
	var g: Dictionary = _gates[current_gate_idx]
	var g_pos: Vector3 = g["pos"]
	var g_tan: Vector3 = g["tangent"]
	var rel := player_pos - g_pos
	var dist := rel.length()
	var signed_dist := rel.dot(g_tan)

	var passed := false
	if dist <= 34.0:
		passed = true
	elif _has_prev_player and _prev_signed_dist < 0.0 and signed_dist >= 0.0:
		# Plane crossing with generous 34m lateral tolerance
		var lateral := (rel - g_tan * signed_dist).length()
		if lateral <= 34.0:
			passed = true

	if passed:
		var passed_idx := current_gate_idx
		g["flash"] = 1.0
		gates_passed_total += 1
		ring_chain = mini(ring_chain + 1, 8)
		current_gate_idx = (current_gate_idx + 1) % _gates.size()
		_refresh_active_highlight()
		var ng: Dictionary = _gates[current_gate_idx]
		_prev_signed_dist = (player_pos - (ng["pos"] as Vector3)).dot(ng["tangent"] as Vector3)
		gate_passed.emit(passed_idx, BOOST_BONUS, SCORE_BONUS * ring_chain, ring_chain)
	else:
		# If player flew way past the active gate without clipping it, advance & reset chain
		var p_dist := find_closest_dist(player_pos)
		var gd: float = g["dist"]
		var behind := fposmod(p_dist - gd, total_length)
		if behind > 65.0 and behind < total_length * 0.45:
			ring_chain = 0
			current_gate_idx = (current_gate_idx + 1) % _gates.size()
			_refresh_active_highlight()
			var ng2: Dictionary = _gates[current_gate_idx]
			_prev_signed_dist = (player_pos - (ng2["pos"] as Vector3)).dot(ng2["tangent"] as Vector3)
		else:
			_prev_signed_dist = signed_dist
	_has_prev_player = true
