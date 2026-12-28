extends SceneTree
## Windowed screenshot capture for visual QA of Starfall over Naboo.
## Run: godot --path . --script res://tools/capture_preview.gd

var main = null
var t := 0.0
var did_menu := false
var did_start := false
var did_game := false
var did_habitat := false
var did_enemies := false

func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img:
		img.save_png(path)
		print("CAPTURED: ", path, " ", img.get_size())
	else:
		print("CAPTURE FAILED (null image): ", path)

func _process(delta: float) -> bool:
	t += delta
	if main == null:
		root.size = Vector2i(1280, 720)
		var scene: PackedScene = load("res://scenes/main.tscn")
		main = scene.instantiate()
		root.add_child(main)
		return false
	# 1) Menu preview: X-Wing orbiting over bright Naboo sky, palace & valley
	if not did_menu and t > 1.2:
		did_menu = true
		_capture("res://assets_preview/menu_preview.png")
		return false
	if not did_start and t > 1.7:
		did_start = true
		main.call("_start_game")
		return false
	# 2) Gameplay preview: chase camera flying toward glowing energy circles & racing drones
	if not did_game and t > 3.2:
		did_game = true
		var pl = main.get("player")
		var rc = main.get("race_course")
		if rc:
			var sp: Vector3 = rc.call("sample_pos", 12.0)
			var tan_d: Vector3 = rc.call("sample_tangent", 12.0)
			pl.global_position = sp
			pl.global_transform.basis = Basis.looking_at(tan_d, Vector3.UP)
			pl.velocity = tan_d * 40.0
		main.call("_snap_chase_camera")
		var fwd: Vector3 = -pl.global_transform.basis.z
		var right: Vector3 = pl.global_transform.basis.x
		var spawned: Array = main.get("enemies")
		for i in mini(spawned.size(), 3):
			var e = spawned[i]
			if is_instance_valid(e) and bool(e.get("alive")):
				var off_x := -7.0 if i == 0 else (7.0 if i == 1 else 0.0)
				var off_y := 2.0 if i == 0 else (-1.5 if i == 1 else 5.0)
				e.global_position = pl.global_position + fwd * (42.0 + float(i) * 18.0) + right * off_x + Vector3(0, off_y, 0)
				e.global_transform.basis = Basis.looking_at(fwd, Vector3.UP)
		_capture("res://assets_preview/gameplay_preview.png")
		return false
	# 3) Naboo habitat preview: low-altitude pass showing Theed Palace, arched bridge, lake, forests, wildlife
	if not did_habitat and t > 4.6:
		did_habitat = true
		var pl_h = main.get("player")
		var cam: Camera3D = main.get("camera")
		var hud = main.get("hud")
		if hud:
			hud.visible = false
		if pl_h:
			pl_h.visible = false
		# Vantage cleanly between lake/meadows and cliffside Theed Palace & bridge (unobstructed by rings)
		cam.global_position = Vector3(52.0, 44.0, -162.0)
		cam.look_at(Vector3(172.0, 48.0, -158.0), Vector3.UP)
		cam.fov = 58.0
		_capture("res://assets_preview/naboo_habitat_preview.png")
		return false
	# 4) Enemies preview: close action shot with TIE fighter, drone, and multi-piece shatter explosion
	if not did_enemies and t > 5.8:
		did_enemies = true
		var hud2 = main.get("hud")
		if hud2:
			hud2.visible = true
		var pl2 = main.get("player")
		pl2.visible = true
		var rc2 = main.get("race_course")
		if rc2:
			var p2: Vector3 = rc2.call("sample_pos", 96.0)
			var t2: Vector3 = rc2.call("sample_tangent", 96.0)
			var r2: Vector3 = t2.cross(Vector3.UP).normalized()
			pl2.global_position = p2 + r2 * 24.0 + Vector3(0, 6.0, 0)
			pl2.global_transform.basis = Basis.looking_at(t2, Vector3.UP)
		main.call("_snap_chase_camera")
		var fwd2: Vector3 = -pl2.global_transform.basis.z
		var right2: Vector3 = pl2.global_transform.basis.x
		main.call("_spawn_enemy", "tie")
		var spawned2: Array = main.get("enemies")
		var tie = spawned2[spawned2.size() - 1]
		tie.global_position = pl2.global_position + fwd2 * 36.0 + right2 * 11.0 + Vector3(0, 1.5, 0)
		tie.global_transform.basis = Basis.looking_at((pl2.global_position - tie.global_position).normalized(), Vector3.UP)
		for e in spawned2:
			if is_instance_valid(e) and bool(e.get("alive")) and e != tie:
				e.global_position = pl2.global_position + fwd2 * 32.0 - right2 * 10.5 + Vector3(0, 2.0, 0)
				e.global_transform.basis = Basis.looking_at((pl2.global_position - e.global_position).normalized(), Vector3.UP)
				break
		# Trigger a multi-piece ship shatter explosion right in frame!
		var ex_pos: Vector3 = pl2.global_position + fwd2 * 52.0 + Vector3(0, 5.5, 0)
		main.call("_spawn_explosion", ex_pos, 1.65, Color(1.0, 0.50, 0.14), "tie")
		_capture("res://assets_preview/enemies_preview.png")
		return false
	if t > 7.2:
		return true
	return false
