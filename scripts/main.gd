extends Node3D
## Starfall over Naboo — X-wing dogfight & energy-ring air race over Naboo.
## Wires NabooWorld, NabooWildlife, RaceCourse, waves of racing drones/TIEs,
## chase camera, scoring, audio and game states.

const PlayerScript = preload("res://scripts/player.gd")
const EnemyScript = preload("res://scripts/enemy.gd")
const ProjectileScript = preload("res://scripts/projectile.gd")
const ExplosionScript = preload("res://scripts/explosion.gd")
const HudScript = preload("res://scripts/hud.gd")
const AudioFactory = preload("res://scripts/audio_factory.gd")
const NabooWorldScript = preload("res://scripts/naboo_world.gd")
const NabooWildlifeScript = preload("res://scripts/naboo_wildlife.gd")
const RaceCourseScript = preload("res://scripts/race_course.gd")

var state := "menu"            # menu | playing | paused | gameover
var score := 0
var high_score := 0
var is_new_high_score := false
var kills := 0
var wave := 0
var combo := 0
var ring_chain := 0
var enemies_remaining := 0
var target_markers: Array = []
var next_gate_marker: Dictionary = {}
var obstacles: Array = []      # {pos:Vector3, radius:float} synced from naboo_world
var enemies: Array = []
var active_boss = null
var last_damage_dir := Vector2.ZERO
var last_damage_t := 0.0
var _last_locked_target = null
var _fov_kick := 0.0
const HIGHSCORE_PATH := "user://highscore.cfg"

var naboo_world = null
var naboo_wildlife = null
var race_course = null

var player = null
var hud = null
var camera: Camera3D
var _xwing_scene: PackedScene
var _tie_scene: PackedScene
var _drone_scene: PackedScene

var _spawn_queue: Array = []
var _spawn_t := 0.0
var _wave_break_t := 0.0
var _between_waves := false
var _victory_shown := false
var _combo_t := 0.0
var _trauma := 0.0
var _menu_angle := 0.8
var _death_pos := Vector3.ZERO
var _gameover_t := 0.0
var _death_panel := false
var _muted := false
var _muzzle_light: OmniLight3D
var _muzzle_light_t := 0.0

var _sfx: Dictionary = {}
var _sfx_pool: Array = []
var _sfx3d_pool: Array = []
var _engine_player: AudioStreamPlayer
var _music_player: AudioStreamPlayer

const SPAWN_CENTER := Vector2(0, 90)

# ============================================================ lifecycle
func _exit_tree() -> void:
	if _engine_player: _engine_player.stop()
	if _music_player: _music_player.stop()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	seed(20261212)
	_load_high_score()
	_load_models()
	_build_audio()
	_build_naboo_world()
	_create_player()
	_create_camera()
	_create_hud()
	_to_menu(true)
	print("STARFALL OVER NABOO READY — state=", state)

func _build_naboo_world() -> void:
	naboo_world = NabooWorldScript.new()
	naboo_world.name = "NabooWorld"
	add_child(naboo_world)
	naboo_world.build_world()
	obstacles = naboo_world.obstacles

	naboo_wildlife = NabooWildlifeScript.new()
	naboo_wildlife.name = "NabooWildlife"
	add_child(naboo_wildlife)
	naboo_wildlife.setup(naboo_world)

	race_course = RaceCourseScript.new()
	race_course.name = "RaceCourse"
	add_child(race_course)
	race_course.build_course(naboo_world)
	race_course.gate_passed.connect(_on_gate_passed)

func _load_models() -> void:
	_xwing_scene = load("res://models/xwing.glb") as PackedScene
	_tie_scene = load("res://models/tie_fighter.glb") as PackedScene
	_drone_scene = load("res://models/drone.glb") as PackedScene
	if not _xwing_scene: push_warning("xwing.glb missing — fallback model in use")
	if not _tie_scene: push_warning("tie_fighter.glb missing — fallback model in use")
	if not _drone_scene: push_warning("drone.glb missing — fallback model in use")

func _create_player() -> void:
	player = PlayerScript.new()
	add_child(player)
	player.setup(_xwing_scene, self)
	player.fire_laser.connect(_on_player_fire)
	player.fire_torpedo.connect(_on_player_torpedo)
	player.damaged.connect(_on_player_damaged)
	player.bumped.connect(_on_player_bumped)
	player.died.connect(_on_player_died)
	player.sfoils_changed.connect(_on_sfoils_changed)
	player.barrel_rolled.connect(_on_player_barrel_roll)
	_muzzle_light = OmniLight3D.new()
	_muzzle_light.light_color = Color(1.0, 0.30, 0.20)
	_muzzle_light.light_energy = 0.0
	_muzzle_light.omni_range = 22.0
	_muzzle_light.shadow_enabled = false
	add_child(_muzzle_light)

func _create_camera() -> void:
	camera = Camera3D.new()
	camera.far = 7000.0
	camera.near = 0.1
	camera.fov = 69.0
	add_child(camera)
	camera.current = true

func _create_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = HudScript.new()
	layer.add_child(hud)
	hud.setup(self, player)
	hud.launch_pressed.connect(_on_launch)
	hud.resume_pressed.connect(_on_resume)
	hud.restart_pressed.connect(_on_restart)
	hud.menu_pressed.connect(_on_menu_button)

func terrain_height_at(x: float, z: float) -> float:
	if naboo_world:
		return float(naboo_world.terrain_height_at(x, z))
	return 2.0

func get_avoidance_offset(pos: Vector3) -> Vector3:
	if naboo_world:
		return naboo_world.get_avoidance_offset(pos)
	return Vector3.ZERO

# ============================================================ audio
func _build_audio() -> void:
	_sfx["laser_player"] = AudioFactory.laser(true)
	_sfx["laser_enemy"] = AudioFactory.laser(false)
	_sfx["explosion"] = AudioFactory.explosion()
	_sfx["hit"] = AudioFactory.hit()
	_sfx["torpedo"] = AudioFactory.torpedo()
	_sfx["click"] = AudioFactory.ui_click()
	_sfx["ring_chime"] = AudioFactory.ring_chime()
	_sfx["barrel_roll"] = AudioFactory.barrel_roll()
	_sfx["deflect"] = AudioFactory.deflect()
	_sfx["lock_tone"] = AudioFactory.lock_tone()
	_sfx["kill_confirm"] = AudioFactory.kill_confirm()
	_sfx["boss_alarm"] = AudioFactory.boss_alarm()
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_sfx_pool.append(p)
	for i in 8:
		var p3 := AudioStreamPlayer3D.new()
		p3.max_distance = 950.0
		p3.unit_size = 10.0
		add_child(p3)
		_sfx3d_pool.append(p3)
	_engine_player = AudioStreamPlayer.new()
	_engine_player.stream = AudioFactory.engine_loop()
	_engine_player.volume_db = -30.0
	add_child(_engine_player)
	_music_player = AudioStreamPlayer.new()
	_music_player.stream = AudioFactory.music_pad()
	_music_player.volume_db = -27.0
	add_child(_music_player)

func _play_sfx(stream: AudioStream, vol_db: float = -6.0, pitch: float = 1.0) -> void:
	for p in _sfx_pool:
		if not p.playing:
			p.stream = stream; p.volume_db = vol_db; p.pitch_scale = pitch
			p.play()
			return

func _play_sfx_3d(stream: AudioStream, pos: Vector3, vol_db: float = -4.0, pitch: float = 1.0) -> void:
	if not player or not is_instance_valid(player):
		return
	if player.global_position.distance_to(pos) > 850.0:
		return
	for p in _sfx3d_pool:
		if not p.playing:
			p.stream = stream; p.volume_db = vol_db; p.pitch_scale = pitch
			p.global_position = pos
			p.play()
			return

# ============================================================ game flow
func _spawn_pos() -> Vector3:
	if race_course and float(race_course.total_length) > 10.0:
		var wp0: Vector3 = race_course.sample_pos(0.0)
		var tan0: Vector3 = race_course.sample_tangent(0.0)
		var p := wp0 - tan0 * 24.0
		p.y = maxf(p.y, terrain_height_at(p.x, p.z) + 22.0)
		return p
	return Vector3(SPAWN_CENTER.x, terrain_height_at(SPAWN_CENTER.x, SPAWN_CENTER.y) + 46.0, SPAWN_CENTER.y)

func _spawn_yaw_deg(from_pos: Vector3) -> float:
	if race_course and float(race_course.total_length) > 10.0:
		var d: float = race_course.find_closest_dist(from_pos)
		var fwd: Vector3 = race_course.sample_tangent(d)
		if fwd.length_squared() > 0.001:
			return rad_to_deg(atan2(-fwd.x, -fwd.z))
	return 0.0

func _to_menu(snap: bool = false) -> void:
	state = "menu"
	get_tree().paused = false
	_clear_entities()
	var sp := _spawn_pos()
	player.reset_ship(sp, _spawn_yaw_deg(sp))
	player.autopilot = true
	player.active = false
	player.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if hud: hud.show_menu()
	_menu_angle = 0.8
	if snap and camera:
		_snap_menu_camera()
	if _engine_player:
		if not _engine_player.playing: _engine_player.play()
		_engine_player.stream_paused = false
		_engine_player.volume_db = -30.0
	if _music_player and not _music_player.playing:
		_music_player.play()

func _snap_menu_camera() -> void:
	var off := Vector3(sin(_menu_angle) * 17.0, 4.5, cos(_menu_angle) * 17.0)
	camera.global_position = player.global_position + off
	camera.look_at(player.global_position + Vector3(0, 0.5, 0), Vector3.UP)

func _on_launch() -> void:
	_play_sfx(_sfx["click"], -8.0)
	_start_game()

func _load_high_score() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(HIGHSCORE_PATH) == OK:
		high_score = int(cfg.get_value("records", "high_score", 0))

func _save_high_score() -> void:
	if score > high_score:
		high_score = score
		is_new_high_score = true
		var cfg := ConfigFile.new()
		cfg.set_value("records", "high_score", high_score)
		cfg.save(HIGHSCORE_PATH)

func _add_score(pts: int) -> void:
	score += pts
	if score > high_score:
		high_score = score
		is_new_high_score = true

func _start_game() -> void:
	get_tree().paused = false
	_clear_entities()
	score = 0; kills = 0; wave = 0; combo = 0; ring_chain = 0; _combo_t = 0.0
	is_new_high_score = false; active_boss = null; _last_locked_target = null
	last_damage_t = 0.0; _fov_kick = 0.0
	_victory_shown = false; _between_waves = false; _wave_break_t = 0.25
	_trauma = 0.0; _death_panel = false
	var sp := _spawn_pos()
	var yaw := _spawn_yaw_deg(sp)
	player.reset_ship(sp, yaw)
	player.autopilot = false
	player.active = true
	player.visible = true
	if race_course:
		race_course.reset_progress(player.global_position)
	state = "playing"
	if hud: hud.hide_panels()
	_snap_chase_camera()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if _engine_player:
		_engine_player.stream_paused = false
		if not _engine_player.playing: _engine_player.play()
	hud.show_banner("DEFEND NABOO", "Chase Imperial drones through the energy rings!", Color(1.0, 0.85, 0.35), 3.4)
	hud.add_feed("Rogue Squadron launch — lock on through the Naboo rings!")

func _on_gate_passed(_gate_index: int, boost_bonus: float, score_bonus: int, chain_count: int = 1) -> void:
	ring_chain = maxi(1, chain_count)
	_add_score(score_bonus)
	if player and is_instance_valid(player):
		player.boost_energy = minf(100.0, float(player.boost_energy) + boost_bonus)
		if ring_chain >= 2:
			player.heat = maxf(0.0, float(player.heat) - 25.0)
			player.overheated = false
	var pitch := clampf(1.0 + float(ring_chain - 1) * 0.11, 1.0, 1.85)
	_play_sfx(_sfx.get("ring_chime", _sfx["click"]), -6.0, pitch)
	if hud:
		if ring_chain >= 2:
			hud.add_feed("✦ RING CHAIN x%d +%d · WEAPONS OVERDRIVE!" % [ring_chain, score_bonus])
			hud.add_popup(Vector2(640, 210), "CHAIN x%d  +%d" % [ring_chain, score_bonus], Color(1.0, 0.88, 0.28))
		else:
			hud.add_feed("✦ RING GATE +%d · +BOOST" % score_bonus)
			hud.add_popup(Vector2(640, 210), "+%d  RING GATE" % score_bonus, Color(0.35, 0.96, 1.0))

func _on_resume() -> void:
	_play_sfx(_sfx["click"], -8.0)
	_set_paused(false)

func _on_restart() -> void:
	_play_sfx(_sfx["click"], -8.0)
	_start_game()

func _on_menu_button() -> void:
	_play_sfx(_sfx["click"], -8.0)
	_to_menu()

func _set_paused(on: bool) -> void:
	if on and state == "playing":
		state = "paused"
		get_tree().paused = true
		hud.show_pause(true)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if _engine_player: _engine_player.stream_paused = true
	elif not on and state == "paused":
		state = "playing"
		get_tree().paused = false
		hud.show_pause(false)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if _engine_player: _engine_player.stream_paused = false

func _clear_entities() -> void:
	for e in enemies.duplicate():
		if is_instance_valid(e):
			e.queue_free()
	enemies.clear()
	for n in get_tree().get_nodes_in_group("projectiles"):
		n.queue_free()
	for n in get_tree().get_nodes_in_group("explosions"):
		n.queue_free()
	_spawn_queue.clear()
	target_markers.clear()
	next_gate_marker.clear()
	active_boss = null
	enemies_remaining = 0

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_P, KEY_ESCAPE:
				if state == "playing": _set_paused(true)
				elif state == "paused": _set_paused(false)
			KEY_R:
				if state == "paused" or state == "gameover":
					_on_restart()
			KEY_ENTER, KEY_KP_ENTER:
				if state == "menu": _on_launch()
			KEY_M:
				_muted = not _muted
				AudioServer.set_bus_mute(0, _muted)
				if hud: hud.add_feed("AUDIO " + ("MUTED" if _muted else "ON"))
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if state == "playing" and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# ============================================================ waves & spawning
func _wave_comp(n: int) -> Array:
	var list: Array = []
	var drones := 0; var ties := 0; var elites := 0
	match n:
		1: drones = 5
		2: drones = 4; ties = 2
		3: drones = 3; ties = 3; list.append("boss")
		4: drones = 4; ties = 3; elites = 1
		5: drones = 5; ties = 4; elites = 1; list.append("boss")
		_:
			drones = mini(4 + n, 11); ties = mini(3 + int(n / 2), 9); elites = mini(1 + int((n - 4) / 2), 4)
			if n >= 5:
				list.append("boss")
	for i in drones: list.append("drone")
	for i in ties: list.append("tie")
	for i in elites: list.append("elite")
	list.shuffle()
	return list

func _start_wave(n: int) -> void:
	wave = n
	_between_waves = false
	_spawn_queue = _wave_comp(n)
	# Spawn first 2-3 enemies right away so racing action is immediate on launch
	var instant := mini(3 if n == 1 else 2, _spawn_queue.size())
	for i in instant:
		_spawn_enemy(_spawn_queue.pop_front())
	_spawn_t = 0.4
	var comp := _wave_comp(n)
	var nd := comp.count("drone"); var nt := comp.count("tie"); var ne := comp.count("elite")
	var sub := "%d drones  ·  %d TIE fighters" % [nd, nt]
	if ne > 0: sub += "  ·  %d ELITE interceptor" % ne
	hud.show_banner("WAVE %d" % n, sub, Color(1.0, 0.80, 0.32), 3.0)
	_play_sfx(_sfx["click"], -10.0, 0.7)

func _spawn_enemy(kind: String) -> void:
	var pos := Vector3.ZERO
	var tan_dir: Vector3 = -player.global_transform.basis.z if player else Vector3.FORWARD
	var spawn_dist := 0.0
	if race_course and float(race_course.total_length) > 10.0 and player:
		var lead := randf_range(50.0, 105.0) if kind == "drone" else randf_range(65.0, 120.0)
		var p_dist: float = race_course.find_closest_dist(player.global_position)
		spawn_dist = fposmod(p_dist + lead, float(race_course.total_length))
		var base_pos: Vector3 = race_course.sample_pos(spawn_dist)
		tan_dir = race_course.sample_tangent(spawn_dist)
		var right: Vector3 = tan_dir.cross(Vector3.UP)
		if right.length_squared() < 0.001:
			right = Vector3.RIGHT
		else:
			right = right.normalized()
		var up: Vector3 = right.cross(tan_dir).normalized()
		pos = base_pos + right * randf_range(-9.0, 9.0) + up * randf_range(-6.0, 7.0)
	else:
		var ang := randf() * TAU
		var dist := randf_range(75.0, 120.0)
		pos = player.global_position + Vector3(cos(ang) * dist, randf_range(-15.0, 25.0), sin(ang) * dist)
	pos.y = clampf(pos.y, terrain_height_at(pos.x, pos.z) + 18.0, 215.0)
	var scene: PackedScene = _drone_scene if kind == "drone" else _tie_scene
	var scl := 1.15 if kind == "drone" else (1.85 if kind == "boss" else (1.55 if kind == "elite" else 1.4))
	var e = EnemyScript.new()
	add_child(e)
	e.global_position = pos
	e.setup(kind, scene, scl, player, self)
	if race_course and float(race_course.total_length) > 10.0:
		e.track_dist = spawn_dist
		if tan_dir.length_squared() > 0.001:
			e.global_transform.basis = Basis.looking_at(tan_dir.normalized(), Vector3.UP)
	e.fire_requested.connect(_on_enemy_fire)
	e.died.connect(_on_enemy_died)
	e.kamikaze.connect(_on_enemy_kamikaze)
	enemies.append(e)
	if kind == "boss":
		active_boss = e
		hud.show_banner("⚠ IMPERIAL ACE INBOUND", "BLACK LEADER — Shielded Tie Interceptor!", Color(1.0, 0.30, 0.25), 3.6)
		hud.add_feed("⚠ BLACK LEADER has entered the Naboo raceway!")
		_play_sfx(_sfx.get("boss_alarm", _sfx["click"]), -4.0, 1.0)
	elif kind == "elite":
		hud.add_feed("⚠ ELITE INTERCEPTOR ahead — heavy hull!")
		_play_sfx(_sfx["click"], -6.0, 0.55)

func _update_spawning(delta: float) -> void:
	if not _spawn_queue.is_empty():
		_spawn_t -= delta
		if _spawn_t <= 0.0:
			_spawn_t = randf_range(0.45, 0.9)
			_spawn_enemy(_spawn_queue.pop_front())

func _update_wave_state(delta: float) -> void:
	if not player.get("alive"):
		return
	if not _spawn_queue.is_empty() or not enemies.is_empty():
		return
	if wave == 0:
		_wave_break_t -= delta
		if _wave_break_t <= 0.0:
			_start_wave(1)
		return
	if not _between_waves:
		_between_waves = true
		_wave_break_t = 3.6
		var repaired := 0.0
		if float(player.get("hull")) < 98.0:
			var before: float = player.get("hull")
			player.set("hull", minf(float(player.get("max_hull")), before + 25.0))
			repaired = float(player.get("hull")) - before
		player.set("torpedoes", int(player.get("max_torpedoes")))
		if wave == 5 and not _victory_shown:
			_victory_shown = true
			score += 2000
			hud.show_banner("NABOO SKIES CLEARED!", "Theed is safe — endless air race continues (+2000)", Color(0.55, 1.0, 0.75), 4.5)
			_play_sfx(_sfx["click"], -6.0, 1.4)
		else:
			hud.show_banner("WAVE %d CLEAR" % wave, ("R2 repaired +%d hull · torpedoes restocked" % int(repaired)) if repaired > 0.5 else "Torpedoes restocked — next squadron inbound", Color(0.55, 1.0, 0.75), 3.2)
			_play_sfx(_sfx["click"], -8.0, 1.25)
	else:
		_wave_break_t -= delta
		if _wave_break_t <= 0.0:
			_start_wave(wave + 1)

# ============================================================ combat wiring
func _spawn_projectile(from_pos: Vector3, dir: Vector3, from_player: bool, dmg: float, torpedo: bool, target) -> void:
	var p = ProjectileScript.new()
	p.world_ref = self
	add_child(p)
	p.add_to_group("projectiles")
	p.global_position = from_pos
	p.struck.connect(_on_projectile_struck)
	p.world_hit.connect(_on_projectile_world_hit)
	if p.has_signal("deflected"):
		p.deflected.connect(_on_projectile_deflected)
	p.setup(from_pos, dir, dmg, from_player, torpedo, target)

func _on_projectile_deflected(at_pos: Vector3) -> void:
	_add_score(50)
	_play_sfx(_sfx.get("deflect", _sfx["hit"]), -6.0, randf_range(0.96, 1.12))
	_spawn_explosion(at_pos, 0.25, Color(0.30, 0.92, 1.0))
	if hud:
		hud.add_feed("✦ LASER DEFLECTED! +50")
		if camera and not camera.is_position_behind(at_pos):
			hud.add_popup(camera.unproject_position(at_pos), "DEFLECTED! +50", Color(0.35, 0.95, 1.0))

func _on_player_barrel_roll() -> void:
	_play_sfx(_sfx.get("barrel_roll", _sfx["click"]), -6.0, randf_range(0.96, 1.08))
	_fov_kick = minf(_fov_kick + 4.0, 8.0)

func _spawn_explosion(pos: Vector3, intensity: float, hot: Color = Color(1.0, 0.45, 0.12), ship_kind: String = "generic") -> void:
	var ex = ExplosionScript.new()
	add_child(ex)
	ex.add_to_group("explosions")
	ex.global_position = pos
	ex.setup(intensity, hot, ship_kind)

func _on_player_fire(from_pos: Vector3, dir: Vector3, dmg: float) -> void:
	if state != "playing":
		return
	_spawn_projectile(from_pos, dir, true, dmg, false, null)
	_muzzle_light.global_position = from_pos
	_muzzle_light_t = 0.07
	_play_sfx(_sfx["laser_player"], -11.0, randf_range(0.95, 1.07))

func _on_player_torpedo(from_pos: Vector3, dir: Vector3, target) -> void:
	if state != "playing":
		return
	_spawn_projectile(from_pos, dir, true, 58.0, true, target)
	_play_sfx_3d(_sfx["torpedo"], from_pos, -4.0)
	hud.add_feed("TORPEDO AWAY" + (" — tracking target" if target else " — dumbfire"))

func _on_enemy_fire(_enemy, from_pos: Vector3, dir: Vector3) -> void:
	if state != "playing":
		return
	_spawn_projectile(from_pos, dir, false, 6.5, false, null)
	_play_sfx_3d(_sfx["laser_enemy"], from_pos, -9.0, randf_range(0.92, 1.05))

func _on_projectile_struck(target, dmg: float, at_pos: Vector3, is_torp: bool) -> void:
	if not is_instance_valid(target):
		return
	target.call("take_damage", dmg, at_pos)
	if target.is_in_group("player"):
		_spawn_explosion(at_pos, 0.22, Color(0.45, 0.80, 1.0))
		if camera:
			var local_hit: Vector3 = camera.global_transform.basis.inverse() * (at_pos - player.global_position)
			var hd := Vector2(local_hit.x, -local_hit.y)
			last_damage_dir = hd.normalized() if hd.length_squared() > 0.01 else Vector2.UP
			last_damage_t = 0.75
	elif target.is_in_group("enemies"):
		hud.show_hitmarker()
		_play_sfx_3d(_sfx["hit"], at_pos, -7.0, randf_range(0.95, 1.15))
		if is_torp:
			_spawn_explosion(at_pos, 0.95, Color(1.0, 0.45, 0.12), String(target.get("kind")))
			var splash := enemies.duplicate()
			for e in splash:
				if e == target or not is_instance_valid(e) or not e.get("alive"):
					continue
				var dd: float = e.global_position.distance_to(at_pos)
				if dd < 22.0:
					e.call("take_damage", 46.0 * (1.0 - dd / 22.0), at_pos)
		else:
			_spawn_explosion(at_pos, 0.20, Color(1.0, 0.65, 0.25))

func _on_projectile_world_hit(at_pos: Vector3, is_torp: bool) -> void:
	if is_torp:
		_spawn_explosion(at_pos, 0.8)
		_play_sfx_3d(_sfx["explosion"], at_pos, -6.0, 1.2)
		if player and is_instance_valid(player) and player.global_position.distance_to(at_pos) < 20.0:
			player.call("take_damage", 16.0, at_pos)
	else:
		_spawn_explosion(at_pos, 0.16, Color(1.0, 0.70, 0.35))

func _remove_enemy(e) -> bool:
	if enemies.has(e):
		enemies.erase(e)
		return true
	return false

func _on_enemy_died(e) -> void:
	if not _remove_enemy(e):
		return
	var pos: Vector3 = e.global_position
	var kind: String = e.get("kind")
	if e == active_boss:
		active_boss = null
	var scl := 1.15 if kind == "drone" else (2.4 if kind == "boss" else (2.0 if kind == "elite" else 1.55))
	_spawn_explosion(pos, scl, Color(1.0, 0.48, 0.14), kind)
	_play_sfx_3d(_sfx["explosion"], pos, -1.0 if kind == "boss" else -2.0, randf_range(0.88, 1.08))
	_play_sfx(_sfx.get("kill_confirm", _sfx["click"]), -7.0, 1.05 if kind != "boss" else 0.85)
	_trauma = minf(1.0, _trauma + (0.65 if kind == "boss" else 0.25))
	_fov_kick = minf(_fov_kick + (7.0 if kind == "boss" else 3.2), 9.0)
	kills += 1
	combo = mini(combo + 1, 8) if _combo_t > 0.0 else 1
	_combo_t = 4.0
	var gained := int(int(e.get("score_value")) * (1.0 + 0.25 * float(combo - 1)))
	_add_score(gained)
	var label := "DRONE" if kind == "drone" else ("BLACK LEADER" if kind == "boss" else ("ELITE" if kind == "elite" else "TIE FIGHTER"))
	hud.add_feed("+%d  %s SHATTERED%s" % [gained, label, ("  x%d" % combo) if combo > 1 else ""])
	if camera and not camera.is_position_behind(pos):
		hud.add_popup(camera.unproject_position(pos), "+%d  %s" % [gained, label], Color(1.0, 0.82, 0.28) if kind == "boss" else Color(1.0, 0.65, 0.25))
	if kind == "boss":
		hud.show_banner("ACE DEFEATED!", "BLACK LEADER destroyed — +%d" % gained, Color(1.0, 0.85, 0.30), 3.6)
	e.queue_free()

func _on_enemy_kamikaze(e) -> void:
	if not _remove_enemy(e):
		return
	var pos: Vector3 = e.global_position
	_spawn_explosion(pos, 1.15, Color(1.0, 0.30, 0.55), "drone")
	_play_sfx_3d(_sfx["explosion"], pos, -3.0)
	if player and player.get("alive"):
		var dd: float = player.global_position.distance_to(pos)
		var dmg := lerpf(26.0, 5.0, clampf(dd / 32.0, 0.0, 1.0))
		player.call("take_damage", dmg, pos)
	hud.add_feed("💥 DRONE KAMIKAZE!")
	e.queue_free()

func _on_player_damaged(amount: float) -> void:
	_trauma = minf(1.0, _trauma + clampf(amount / 26.0, 0.05, 0.45))
	_play_sfx(_sfx["hit"], -6.0, 0.8)

func _on_player_bumped() -> void:
	_trauma = minf(1.0, _trauma + 0.4)
	hud.add_feed("⚠ COLLISION!")

func _on_sfoils_changed(open: bool) -> void:
	_play_sfx(_sfx["click"], -8.0, 1.3 if open else 0.9)
	if state == "playing":
		hud.add_feed("S-FOILS " + ("OPEN — attack formation!" if open else "CLOSED"))

func _on_player_died() -> void:
	_save_high_score()
	_death_pos = player.global_position
	_spawn_explosion(_death_pos, 2.3, Color(1.0, 0.45, 0.12), "generic")
	_play_sfx_3d(_sfx["explosion"], _death_pos, 2.0, 0.75)
	player.visible = false
	_trauma = 1.0
	_gameover_t = 1.7
	_death_panel = false
	hud.show_banner("X-WING DOWN", "STARFALL has fallen over Naboo…", Color(1.0, 0.30, 0.25), 2.5)
	if _engine_player:
		_engine_player.volume_db = -34.0

# ============================================================ camera & per-frame
func _snap_chase_camera() -> void:
	if not player or not camera:
		return
	var fwd: Vector3 = -player.global_transform.basis.z
	var up_hint: Vector3 = player.global_transform.basis.y.lerp(Vector3.UP, 0.62).normalized()
	camera.global_transform.basis = Basis.looking_at(fwd, up_hint)
	var desired: Vector3 = player.global_position + camera.global_transform.basis * Vector3(0, 3.1, 11.0)
	camera.global_position = desired
	camera.fov = 69.0
	camera.h_offset = 0.0; camera.v_offset = 0.0

func _update_camera(delta: float) -> void:
	if not player.get("alive"):
		_menu_angle += delta * 0.25
		var off := Vector3(sin(_menu_angle) * 26.0, 9.0, cos(_menu_angle) * 26.0)
		var want := _death_pos + off
		camera.global_position = camera.global_position.lerp(want, clampf(delta * 1.6, 0.0, 1.0))
		if camera.global_position.distance_to(_death_pos) > 1.0:
			camera.look_at(_death_pos, Vector3.UP)
		camera.fov = lerpf(camera.fov, 62.0, clampf(delta * 2.0, 0.0, 1.0))
		return
	_trauma = maxf(0.0, _trauma - delta * 1.35)
	var pb: Basis = player.global_transform.basis
	var fwd: Vector3 = -pb.z
	var up_hint: Vector3 = pb.y.lerp(Vector3.UP, 0.62)
	if up_hint.length() < 0.05 or absf(up_hint.normalized().dot(fwd)) > 0.95:
		up_hint = Vector3.UP
	var target_basis := Basis.looking_at(fwd, up_hint.normalized())
	var q := camera.global_transform.basis.get_rotation_quaternion().slerp(target_basis.get_rotation_quaternion(), 1.0 - exp(-7.0 * delta))
	camera.global_transform.basis = Basis(q)
	var spd: float = player.get("speed")
	var boost_f := clampf((spd - 38.0) / 34.0, 0.0, 1.0)
	var offset := Vector3(0, 3.1 + boost_f * 0.5, 11.0 + boost_f * 2.2)
	var desired: Vector3 = player.global_position + camera.global_transform.basis * offset
	camera.global_position = camera.global_position.lerp(desired, 1.0 - exp(-11.0 * delta))
	var th := terrain_height_at(camera.global_position.x, camera.global_position.z)
	if camera.global_position.y < th + 2.4:
		camera.global_position.y = th + 2.4
	_fov_kick = maxf(0.0, _fov_kick - delta * 18.0)
	camera.fov = lerpf(camera.fov, 69.0 + boost_f * 13.0 + _fov_kick, clampf(delta * 4.5, 0.0, 1.0))
	var sh := _trauma * _trauma
	camera.h_offset = randf_range(-1.0, 1.0) * sh * 0.4
	camera.v_offset = randf_range(-1.0, 1.0) * sh * 0.4

func _update_markers() -> void:
	target_markers.clear()
	next_gate_marker.clear()
	if state != "playing" or not camera or not player or not player.get("alive"):
		return
	var rect: Rect2 = get_viewport().get_visible_rect()
	var center: Vector2 = rect.size * 0.5
	var cam_basis: Basis = camera.global_transform.basis
	var locked = player.get("locked_target")
	if locked != null and locked != _last_locked_target:
		_play_sfx(_sfx.get("lock_tone", _sfx["click"]), -10.0, 1.0)
	_last_locked_target = locked
	for e in enemies:
		if not is_instance_valid(e) or not e.get("alive"):
			continue
		var wp: Vector3 = e.global_position
		var dist_to_e: float = player.global_position.distance_to(wp)
		var sp: Vector2 = camera.unproject_position(wp)
		var behind := camera.is_position_behind(wp)
		var local_cam: Vector3 = cam_basis.inverse() * (wp - camera.global_position)
		var onscreen: bool = (not behind) and sp.x >= -30.0 and sp.x <= rect.size.x + 30.0 and sp.y >= -30.0 and sp.y <= rect.size.y + 30.0
		var edge := Vector2(clampf(sp.x, 30.0, rect.size.x - 30.0), clampf(sp.y, 56.0, rect.size.y - 30.0))
		var edir: Vector2 = Vector2(local_cam.x, -local_cam.y) if behind else (sp - center)
		if edir.length() < 0.01:
			edir = Vector2.UP
		var is_locked_e: bool = (locked != null and e == locked)
		var lead_sp := sp
		var lead_on := false
		var lead_aligned := false
		if is_locked_e:
			var e_vel := Vector3(e.get("velocity"))
			var lead_wp := wp + e_vel * clampf(dist_to_e / 520.0, 0.0, 0.85)
			lead_on = not camera.is_position_behind(lead_wp)
			if lead_on:
				lead_sp = camera.unproject_position(lead_wp)
				lead_aligned = lead_sp.distance_to(center) < 34.0
		target_markers.append({
			"screen": sp, "edge": edge, "edge_dir": edir.normalized(),
			"world": wp, "dist": dist_to_e,
			"hp_frac": float(e.get("hp")) / maxf(float(e.get("max_hp")), 1.0),
			"is_drone": e.get("kind") == "drone", "is_elite": e.get("kind") == "elite",
			"is_boss": e.get("kind") == "boss",
			"is_locked": is_locked_e,
			"lead_screen": lead_sp, "lead_onscreen": lead_on, "lead_aligned": lead_aligned,
			"onscreen": onscreen,
		})
	if race_course and float(race_course.total_length) > 10.0:
		var info: Dictionary = race_course.get_next_gate_info()
		var gp: Vector3 = info["pos"]
		var gsp: Vector2 = camera.unproject_position(gp)
		var gbehind := camera.is_position_behind(gp)
		var glocal: Vector3 = cam_basis.inverse() * (gp - camera.global_position)
		var gonscreen: bool = (not gbehind) and gsp.x >= 0.0 and gsp.x <= rect.size.x and gsp.y >= 0.0 and gsp.y <= rect.size.y
		var gedge := Vector2(clampf(gsp.x, 36.0, rect.size.x - 36.0), clampf(gsp.y, 64.0, rect.size.y - 36.0))
		var gedir: Vector2 = Vector2(glocal.x, -glocal.y) if gbehind else (gsp - center)
		if gedir.length() < 0.01:
			gedir = Vector2.UP
		next_gate_marker = {
			"screen": gsp, "edge": gedge, "edge_dir": gedir.normalized(),
			"world": gp, "dist": player.global_position.distance_to(gp),
			"index": int(info["index"]), "onscreen": gonscreen,
		}

func _process(delta: float) -> void:
	if _muzzle_light_t > 0.0:
		_muzzle_light_t -= delta
		_muzzle_light.light_energy = 2.2 if _muzzle_light_t > 0.0 else 0.0
	if state == "paused":
		return
	if naboo_world and player and is_instance_valid(player):
		naboo_world.update_world(delta, player.global_position)
	if naboo_wildlife:
		naboo_wildlife.update_wildlife(delta)
	if state == "menu":
		_menu_angle += delta * 0.14
		var off := Vector3(sin(_menu_angle) * 17.0, 4.5, cos(_menu_angle) * 17.0)
		var want: Vector3 = player.global_position + off
		camera.global_position = camera.global_position.lerp(want, clampf(delta * 2.5, 0.0, 1.0))
		if camera.global_position.distance_to(player.global_position) > 1.0:
			camera.look_at(player.global_position + Vector3(0, 0.5, 0), Vector3.UP)
		if _engine_player and _engine_player.playing:
			_engine_player.pitch_scale = 0.8
			_engine_player.volume_db = lerpf(_engine_player.volume_db, -31.0, clampf(delta * 2.0, 0.0, 1.0))
		return
	if state == "gameover":
		_menu_angle += delta * 0.2
		var goff := Vector3(sin(_menu_angle) * 30.0, 11.0, cos(_menu_angle) * 30.0)
		camera.global_position = camera.global_position.lerp(_death_pos + goff, clampf(delta * 1.4, 0.0, 1.0))
		if camera.global_position.distance_to(_death_pos) > 1.0:
			camera.look_at(_death_pos, Vector3.UP)
		return
	if last_damage_t > 0.0:
		last_damage_t = maxf(0.0, last_damage_t - delta)
	if race_course:
		ring_chain = int(race_course.get("ring_chain"))
	if active_boss != null and (not is_instance_valid(active_boss) or not bool(active_boss.get("alive"))):
		active_boss = null
	# playing
	if player.get("alive"):
		if race_course:
			race_course.update_course(delta, player.global_position)
		_update_camera(delta)
		_update_spawning(delta)
		_update_wave_state(delta)
	else:
		_update_camera(delta)
		if not _death_panel:
			_gameover_t -= delta
			if _gameover_t <= 0.0:
				_death_panel = true
				state = "gameover"
				_save_high_score()
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				var rec := "\n★ NEW HIGH SCORE ★" if is_new_high_score else ("\nBEST SCORE  %d" % high_score)
				hud.show_game_over("WAVE REACHED  %d\nCONFIRMED KILLS  %d\nFINAL SCORE  %d%s" % [wave, kills, score, rec])
	if _combo_t > 0.0:
		_combo_t -= delta
		if _combo_t <= 0.0:
			combo = 0
	enemies_remaining = enemies.size() + _spawn_queue.size()
	_update_markers()
	if _engine_player and _engine_player.playing and player.get("alive"):
		var spd: float = player.get("speed")
		var sf := clampf((spd - 20.0) / 55.0, 0.0, 1.0)
		_engine_player.pitch_scale = lerpf(_engine_player.pitch_scale, 0.82 + sf * 0.75, clampf(delta * 3.0, 0.0, 1.0))
		_engine_player.volume_db = lerpf(_engine_player.volume_db, -19.0 + sf * 3.0, clampf(delta * 3.0, 0.0, 1.0))
	for i in range(enemies.size() - 1, -1, -1):
		if not is_instance_valid(enemies[i]):
			enemies.remove_at(i)
