extends SceneTree
## Headless gameplay smoke test for Starfall over Naboo.
## Run: godot --headless --path . --script res://tools/test_gameplay.gd

var main = null
var t := 0.0
var did_naboo := false
var did_start := false
var did_direct_kill := false
var did_projectile_kill := false
var did_torpedo := false
var did_sfoils := false
var did_pause := false
var did_death := false
var failures := 0

func _check(cond: bool, label: String) -> void:
	if cond:
		print("[t=%.2f] PASS: %s" % [t, label])
	else:
		failures += 1
		print("[t=%.2f] FAIL: %s" % [t, label])

func _process(delta: float) -> bool:
	t += delta
	if main == null:
		var scene: PackedScene = load("res://scenes/main.tscn")
		main = scene.instantiate()
		root.add_child(main)
		return false
	if not did_naboo and t > 0.15:
		did_naboo = true
		var nw = main.get("naboo_world")
		_check(nw != null, "naboo_world present")
		if nw:
			var anchors: Array = nw.get("habitat_anchors")
			_check(anchors.size() >= 3, "naboo_world habitat_anchors >= 3 (got %d)" % anchors.size())
		var wild = main.get("naboo_wildlife")
		_check(wild != null, "naboo_wildlife present")
		if wild:
			var counts: Dictionary = wild.call("get_counts")
			var g_cnt: int = int(counts.get("ground", 0))
			var p_cnt: int = int(counts.get("pterodactyls", 0))
			_check(g_cnt >= 30, "naboo_wildlife ground >= 30 (got %d)" % g_cnt)
			_check(p_cnt >= 15, "naboo_wildlife pterodactyls >= 15 (got %d)" % p_cnt)
		var rc = main.get("race_course")
		_check(rc != null, "race_course present")
		if rc:
			var total_len: float = float(rc.get("total_length"))
			_check(total_len > 500.0, "race_course total_length > 500 (got %.1f)" % total_len)
		return false
	if not did_start and t > 0.3:
		did_start = true
		main.call("_start_game")
		_check(String(main.get("state")) == "playing", "game starts in playing state")
		return false
	if not did_direct_kill and t > 0.5:
		var enemies: Array = main.get("enemies")
		if enemies.is_empty():
			if t > 9.0:
				_check(false, "wave spawned enemies")
				return true
			return false
		_check(true, "wave spawned enemies (count=%d)" % enemies.size())
		var e0 = enemies[0]
		var pl_pos: Vector3 = main.get("player").global_position
		var dist0: float = pl_pos.distance_to(e0.global_position)
		_check(dist0 < 160.0, "spawned enemy starts close/visible (dist=%.1f)" % dist0)
		var score0: int = int(main.get("score"))
		e0.call("take_damage", 9999.0, e0.global_position)
		did_direct_kill = true
		_check(int(main.get("score")) > score0, "direct kill awards score")
		_check(int(main.get("kills")) == 1, "kill counter increments")
		return false
	if not did_projectile_kill and t > 0.6:
		var enemies2: Array = main.get("enemies")
		var live: Array = []
		for e in enemies2:
			if is_instance_valid(e) and bool(e.get("alive")):
				live.append(e)
		if live.is_empty():
			if t > 10.0:
				_check(false, "second enemy available for projectile kill")
				return true
			return false
		var e1 = live[0]
		var pp: Vector3 = main.get("player").global_position
		var fwd: Vector3 = -main.get("player").global_transform.basis.z
		e1.global_position = pp + fwd * 35.0
		var score1: int = int(main.get("score"))
		main.call("_spawn_projectile", pp, fwd, true, 9999.0, false, null)
		did_projectile_kill = true
		await_ticks_then_projectile_check(score1)
		return false
	if not did_torpedo and t > 0.7:
		did_torpedo = true
		var pp2: Vector3 = main.get("player").global_position
		var fwd2: Vector3 = -main.get("player").global_transform.basis.z
		var before: int = get_nodes_in_group("projectiles").size()
		main.call("_on_player_torpedo", pp2, fwd2, null)
		_check(get_nodes_in_group("projectiles").size() > before, "torpedo launches")
		return false
	if not did_sfoils and t > 0.8:
		did_sfoils = true
		var pl = main.get("player")
		pl.call("toggle_sfoils")
		_check(bool(pl.get("sfoils_open")), "S-foils toggle open")
		var wings: Array = pl.get("_wings")
		print("INFO: wing nodes found = ", wings.size())
		for w in wings:
			var node: Node3D = w["node"]
			print("INFO: wing ", node.name, " base_z=", rad_to_deg(float(w["base_z"])), " now_z=", rad_to_deg(node.rotation.z))
		pl.call("take_damage", 12.0, pl.global_position)
		_check(float(pl.get("shield")) < 100.0 or float(pl.get("hull")) < 100.0, "player takes damage (shield/hull drop)")
		return false
	if not did_pause and t > 0.9:
		did_pause = true
		main.call("_set_paused", true)
		_check(paused and String(main.get("state")) == "paused", "pause engages tree + state")
		main.call("_set_paused", false)
		_check(not paused and String(main.get("state")) == "playing", "resume restores play")
		return false
	if not did_death and did_pause and main.get("player").get("alive"):
		main.get("player").call("take_damage", 99999.0, main.get("player").global_position)
		did_death = true
		_check(not bool(main.get("player").get("alive")), "player death triggers")
		return false
	if did_death and String(main.get("state")) == "gameover":
		_check(true, "game-over state reached")
		print("AUTOTEST ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
		print("FINAL score=%d kills=%d wave=%d" % [int(main.get("score")), int(main.get("kills")), int(main.get("wave"))])
		return true
	if t > 14.0:
		_check(false, "game-over state reached (timeout, state=%s alive=%s go_t=%s panel=%s)" % [String(main.get("state")), str(main.get("player").get("alive")), str(main.get("_gameover_t")), str(main.get("_death_panel"))])
		print("AUTOTEST FAIL")
		return true
	return false

func await_ticks_then_projectile_check(score_before: int) -> void:
	await create_timer(0.45).timeout
	_check(int(main.get("score")) > score_before, "laser projectile kill awards score")
