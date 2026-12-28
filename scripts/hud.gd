extends Control
## All 2D UI: flight HUD bars, crosshair, target brackets, radar,
## wave banners/killfeed and the menu / pause / game-over panels.

signal launch_pressed
signal resume_pressed
signal restart_pressed
signal menu_pressed

var player = null
var main_ref = null

var _hull_bar: ProgressBar
var _shield_bar: ProgressBar
var _heat_bar: ProgressBar
var _boost_bar: ProgressBar
var _speed_lbl: Label
var _alt_lbl: Label
var _score_lbl: Label
var _kills_lbl: Label
var _wave_lbl: Label
var _objective_lbl: Label
var _weapons_lbl: Label
var _banner: Label
var _banner_sub: Label
var _banner_box: VBoxContainer
var _feed_lbl: Label
var _warn_lbl: Label
var _combo_lbl: Label

var _menu_panel: PanelContainer
var _pause_panel: PanelContainer
var _over_panel: PanelContainer
var _over_stats: Label
var _over_title: Label

var _banner_t := 0.0
var _banner_dur := 3.0
var _hitmarker_t := 0.0
var _feed_lines: Array = []  # {text, t}
var _popups: Array = []      # {pos, text, col, t, dur}
var _time := 0.0
var _menu_best_lbl: Label
var _invert_btn_menu: Button
var _invert_btn_pause: Button

const CYAN := Color(0.22, 0.92, 0.98)
const GOLD := Color(1.0, 0.82, 0.30)
const ORANGE := Color(1.0, 0.65, 0.24)
const RED := Color(1.0, 0.25, 0.22)
const PALE := Color(0.95, 0.97, 0.92)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.0; anchor_top = 0.0; anchor_right = 1.0; anchor_bottom = 1.0
	offset_left = 0.0; offset_top = 0.0; offset_right = 0.0; offset_bottom = 0.0
	_build_bars()
	_build_labels()
	_build_crosshair_area()
	_build_panels()
	_banner_t = 0.0

func setup(p_main, p_player) -> void:
	main_ref = p_main
	player = p_player

# ------------------------------------------------------------ construction
func _panel_style(col: Color, alpha: float = 0.72) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.03, 0.07, 0.11, alpha)
	s.border_color = Color(col, 0.88)
	s.set_border_width_all(2)
	s.set_corner_radius_all(10)
	s.content_margin_left = 14; s.content_margin_right = 14
	s.content_margin_top = 10; s.content_margin_bottom = 10
	s.shadow_color = Color(0, 0, 0, 0.4); s.shadow_size = 6
	return s

func _bar(fill: Color, h: float) -> ProgressBar:
	var b := ProgressBar.new()
	b.min_value = 0; b.max_value = 100; b.value = 100
	b.show_percentage = false
	b.custom_minimum_size = Vector2(230, h)
	var bg := StyleBoxFlat.new(); bg.bg_color = Color(0.05, 0.06, 0.10, 0.85); bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new(); fg.bg_color = fill; fg.set_corner_radius_all(4)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	return b

func _lbl(text: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _build_bars() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style(GOLD, 0.64))
	panel.position = Vector2(16, 14)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	var name_lbl := _lbl("T-65 X-WING  «STARFALL»", 15, CYAN)
	v.add_child(name_lbl)
	v.add_child(_lbl("SHIELD", 11, Color(0.5, 0.8, 1.0)))
	_shield_bar = _bar(Color(0.35, 0.75, 1.0), 13)
	v.add_child(_shield_bar)
	v.add_child(_lbl("HULL", 11, Color(0.6, 1.0, 0.7)))
	_hull_bar = _bar(Color(0.35, 0.95, 0.5), 15)
	v.add_child(_hull_bar)
	v.add_child(_lbl("BLASTER HEAT", 11, ORANGE))
	_heat_bar = _bar(ORANGE, 9)
	v.add_child(_heat_bar)
	v.add_child(_lbl("BOOST", 11, CYAN))
	_boost_bar = _bar(CYAN, 9)
	v.add_child(_boost_bar)
	panel.add_child(v)
	add_child(panel)

func _build_labels() -> void:
	# top-right score block
	var tr := VBoxContainer.new()
	tr.add_theme_constant_override("separation", 1)
	_wave_lbl = _lbl("WAVE 1", 26, ORANGE, HORIZONTAL_ALIGNMENT_RIGHT)
	_score_lbl = _lbl("SCORE 0", 20, PALE, HORIZONTAL_ALIGNMENT_RIGHT)
	_kills_lbl = _lbl("KILLS 0", 15, CYAN, HORIZONTAL_ALIGNMENT_RIGHT)
	_combo_lbl = _lbl("", 16, GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	tr.add_child(_wave_lbl); tr.add_child(_score_lbl); tr.add_child(_kills_lbl); tr.add_child(_combo_lbl)
	add_child(tr)
	tr.anchor_left = 1.0; tr.anchor_top = 0.0; tr.anchor_right = 1.0; tr.anchor_bottom = 0.0
	tr.offset_left = -262; tr.offset_right = -16; tr.offset_top = 14; tr.offset_bottom = 120
	# bottom-left flight data
	var bl := VBoxContainer.new()
	_speed_lbl = _lbl("SPD 0", 20, PALE)
	_alt_lbl = _lbl("ALT 0 m", 16, CYAN)
	bl.add_child(_speed_lbl); bl.add_child(_alt_lbl)
	add_child(bl)
	_bl_anchor_fix(bl)
	# bottom-right weapons
	var br := VBoxContainer.new()
	br.add_theme_constant_override("separation", 2)
	_weapons_lbl = _lbl("", 17, PALE, HORIZONTAL_ALIGNMENT_RIGHT)
	br.add_child(_weapons_lbl)
	add_child(br)
	br.anchor_left = 1.0; br.anchor_top = 1.0; br.anchor_right = 1.0; br.anchor_bottom = 1.0
	br.offset_left = -284; br.offset_right = -16; br.offset_top = -84; br.offset_bottom = -14
	# objective under top-center
	_objective_lbl = _lbl("", 17, ORANGE, HORIZONTAL_ALIGNMENT_CENTER)
	add_child(_objective_lbl)
	_objective_lbl.anchor_left = 0.5; _objective_lbl.anchor_top = 0.0; _objective_lbl.anchor_right = 0.5; _objective_lbl.anchor_bottom = 0.0
	_objective_lbl.offset_left = -260; _objective_lbl.offset_top = 12; _objective_lbl.offset_right = 260; _objective_lbl.offset_bottom = 40
	# kill feed
	_feed_lbl = _lbl("", 15, Color(0.75, 0.95, 1.0, 0.95), HORIZONTAL_ALIGNMENT_CENTER)
	add_child(_feed_lbl)
	_feed_lbl.anchor_left = 0.5; _feed_lbl.anchor_top = 0.0; _feed_lbl.anchor_right = 0.5; _feed_lbl.anchor_bottom = 0.0
	_feed_lbl.offset_left = -300; _feed_lbl.offset_top = 66; _feed_lbl.offset_right = 300; _feed_lbl.offset_bottom = 156
	# warning
	_warn_lbl = _lbl("", 21, RED, HORIZONTAL_ALIGNMENT_CENTER)
	add_child(_warn_lbl)
	_warn_lbl.anchor_left = 0.5; _warn_lbl.anchor_top = 1.0; _warn_lbl.anchor_right = 0.5; _warn_lbl.anchor_bottom = 1.0
	_warn_lbl.offset_left = -320; _warn_lbl.offset_top = -196; _warn_lbl.offset_right = 320; _warn_lbl.offset_bottom = -164

func _bl_anchor_fix(c: Control) -> void:
	c.anchor_top = 1.0; c.anchor_bottom = 1.0; c.anchor_left = 0.0; c.anchor_right = 0.0
	c.offset_left = 16; c.offset_top = -92; c.offset_right = 340; c.offset_bottom = -14

func _build_crosshair_area() -> void:
	_banner_box = VBoxContainer.new()
	_banner_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner = _lbl("", 46, PALE, HORIZONTAL_ALIGNMENT_CENTER)
	_banner.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_banner_sub = _lbl("", 20, CYAN, HORIZONTAL_ALIGNMENT_CENTER)
	_banner_box.add_child(_banner); _banner_box.add_child(_banner_sub)
	_banner_box.modulate.a = 0.0
	add_child(_banner_box)
	_banner_box.anchor_left = 0.5; _banner_box.anchor_top = 0.0; _banner_box.anchor_right = 0.5; _banner_box.anchor_bottom = 0.0
	_banner_box.offset_left = -430; _banner_box.offset_top = 104; _banner_box.offset_right = 430; _banner_box.offset_bottom = 220

func _styled_button(text: String, accent: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_color_override("font_color", Color(0.05, 0.06, 0.10))
	b.add_theme_color_override("font_hover_color", Color(0.05, 0.06, 0.10))
	var n := StyleBoxFlat.new(); n.bg_color = accent; n.set_corner_radius_all(10)
	n.content_margin_left = 26; n.content_margin_right = 26; n.content_margin_top = 10; n.content_margin_bottom = 12
	var hov := n.duplicate() as StyleBoxFlat; hov.bg_color = accent.lightened(0.25)
	var pr := n.duplicate() as StyleBoxFlat; pr.bg_color = accent.darkened(0.15)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", pr)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	return b

func _build_panels() -> void:
	# ---- main menu
	_menu_panel = _center_panel(680)
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 10)
	var title := _lbl("STARFALL OVER NABOO", 44, PALE, HORIZONTAL_ALIGNMENT_CENTER)
	var sub := _lbl("✦  X-WING DOGFIGHT & AIR RACE  ✦", 19, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	mv.add_child(title); mv.add_child(sub)
	var lore := _lbl("Imperial drone swarms and TIE squadrons are tearing through the energy-ring raceway above Naboo's forests, emerald lakes, and cliffside habitats. Open your S-foils, thread the glowing rings for boost, and shatter them before their rear turrets clip you!", 16, Color(0.88, 0.94, 0.96), HORIZONTAL_ALIGNMENT_CENTER)
	lore.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mv.add_child(lore)
	var controls := _lbl("↑/↓  dive / climb      ←/→  yaw      A/D or Q/E  roll      W/S  climb / dive\nSHIFT  boost      C / RMB  barrel roll (deflect!)      F  homing missile\nSPACE / CLICK  quad lasers      X  S-foils      P  pause      M  mute", 13, Color(0.65, 0.96, 0.92), HORIZONTAL_ALIGNMENT_CENTER)
	mv.add_child(controls)
	_menu_best_lbl = _lbl("BEST SCORE: 0", 14, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	mv.add_child(_menu_best_lbl)
	var launch := _styled_button("🚀  LAUNCH  —  DEFEND NABOO", GOLD)
	launch.pressed.connect(func() -> void: launch_pressed.emit())
	_invert_btn_menu = _styled_button("Y-AXIS: NORMAL", CYAN)
	_invert_btn_menu.add_theme_font_size_override("font_size", 14)
	_invert_btn_menu.pressed.connect(_toggle_invert_y)
	var lc := HBoxContainer.new(); lc.alignment = BoxContainer.ALIGNMENT_CENTER; lc.add_theme_constant_override("separation", 12)
	lc.add_child(launch); lc.add_child(_invert_btn_menu)
	mv.add_child(lc)
	var tip := _lbl("Tip: thread the golden energy ring to refill boost! Watch out — racing drones fire rear bursts when you tail them.", 13, Color(1.0, 0.88, 0.55), HORIZONTAL_ALIGNMENT_CENTER)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mv.add_child(tip)
	_menu_panel.add_child(mv)
	add_child(_menu_panel)
	_place_center(_menu_panel, 680)
	# ---- pause
	_pause_panel = _center_panel(440)
	var pv := VBoxContainer.new(); pv.add_theme_constant_override("separation", 12)
	pv.add_child(_lbl("PAUSED", 36, PALE, HORIZONTAL_ALIGNMENT_CENTER))
	var resume := _styled_button("▶  RESUME FLIGHT", CYAN)
	resume.pressed.connect(func() -> void: resume_pressed.emit())
	var restart := _styled_button("↻  RESTART MISSION", ORANGE)
	restart.pressed.connect(func() -> void: restart_pressed.emit())
	var menu_b := _styled_button("⌂  MAIN MENU", GOLD)
	menu_b.pressed.connect(func() -> void: menu_pressed.emit())
	_invert_btn_pause = _styled_button("Y-AXIS: NORMAL", CYAN)
	_invert_btn_pause.add_theme_font_size_override("font_size", 16)
	_invert_btn_pause.pressed.connect(_toggle_invert_y)
	var pc := VBoxContainer.new(); pc.alignment = BoxContainer.ALIGNMENT_CENTER; pc.add_theme_constant_override("separation", 10)
	pc.add_child(resume); pc.add_child(restart); pc.add_child(_invert_btn_pause); pc.add_child(menu_b)
	pv.add_child(pc)
	_pause_panel.add_child(pv)
	add_child(_pause_panel)
	_place_center(_pause_panel, 440)
	_pause_panel.visible = false
	# ---- game over
	_over_panel = _center_panel(560)
	var ov := VBoxContainer.new(); ov.add_theme_constant_override("separation", 10)
	_over_title = _lbl("X-WING DOWN", 40, RED, HORIZONTAL_ALIGNMENT_CENTER)
	ov.add_child(_over_title)
	_over_stats = _lbl("", 19, PALE, HORIZONTAL_ALIGNMENT_CENTER)
	ov.add_child(_over_stats)
	var again := _styled_button("↻  FLY AGAIN  (R)", ORANGE)
	again.pressed.connect(func() -> void: restart_pressed.emit())
	var ob := HBoxContainer.new(); ob.alignment = BoxContainer.ALIGNMENT_CENTER; ob.add_theme_constant_override("separation", 12)
	ob.add_child(again)
	var menu2 := _styled_button("⌂  MAIN MENU", CYAN)
	menu2.pressed.connect(func() -> void: menu_pressed.emit())
	ob.add_child(menu2)
	ov.add_child(ob)
	_over_panel.add_child(ov)
	add_child(_over_panel)
	_place_center(_over_panel, 560)
	_over_panel.visible = false

func _center_panel(width: int) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _panel_style(GOLD, 0.80))
	p.custom_minimum_size = Vector2(width, 0)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	return p

func _place_center(p: PanelContainer, width: int) -> void:
	p.anchor_left = 0.5; p.anchor_top = 0.5; p.anchor_right = 0.5; p.anchor_bottom = 0.5
	p.offset_left = -float(width) * 0.5; p.offset_right = float(width) * 0.5
	p.offset_top = -215; p.offset_bottom = 215

# ------------------------------------------------------------ public API
func show_menu() -> void:
	_menu_panel.visible = true; _pause_panel.visible = false; _over_panel.visible = false

func show_pause(on: bool) -> void:
	_pause_panel.visible = on
	if on:
		_menu_panel.visible = false; _over_panel.visible = false

func show_game_over(stats_text: String) -> void:
	_over_stats.text = stats_text
	_over_panel.visible = true; _menu_panel.visible = false; _pause_panel.visible = false

func hide_panels() -> void:
	_menu_panel.visible = false; _pause_panel.visible = false; _over_panel.visible = false

func show_banner(main_text: String, sub_text: String, col: Color = PALE, dur: float = 3.2) -> void:
	_banner.text = main_text
	_banner_sub.text = sub_text
	_banner.add_theme_color_override("font_color", col)
	_banner_t = dur
	_banner_dur = dur
	_banner_box.modulate.a = 1.0

func add_feed(text: String) -> void:
	_feed_lines.append({"text": text, "t": 3.2})
	while _feed_lines.size() > 4:
		_feed_lines.pop_front()

func show_hitmarker() -> void:
	_hitmarker_t = 0.16

func add_popup(screen_pos: Vector2, text: String, col: Color = GOLD) -> void:
	_popups.append({"pos": screen_pos, "text": text, "col": col, "t": 1.15, "dur": 1.15})
	while _popups.size() > 8:
		_popups.pop_front()

func _toggle_invert_y() -> void:
	if not player or not is_instance_valid(player):
		return
	var inv := not bool(player.get("invert_y"))
	player.set("invert_y", inv)
	var txt := "Y-AXIS: INVERTED" if inv else "Y-AXIS: NORMAL"
	if _invert_btn_menu: _invert_btn_menu.text = txt
	if _invert_btn_pause: _invert_btn_pause.text = txt

# ------------------------------------------------------------ per-frame
func _process(delta: float) -> void:
	_time += delta
	_hitmarker_t = maxf(0.0, _hitmarker_t - delta)
	if _banner_t > 0.0:
		_banner_t -= delta
		var remain := _banner_t / maxf(_banner_dur, 0.001)
		_banner_box.modulate.a = clampf(minf(remain * 3.0, (1.0 if _banner_t > _banner_dur - 0.3 else 1.0)), 0.0, 1.0) if remain < 0.35 else 1.0
	else:
		_banner_box.modulate.a = 0.0
	var lines: Array = []
	var kept: Array = []
	for f in _feed_lines:
		f["t"] = float(f["t"]) - delta
		if float(f["t"]) > 0.0:
			lines.append(f["text"])
			kept.append(f)
	_feed_lines = kept
	var feed_text := "\n".join(lines)
	if _feed_lbl and _feed_lbl.text != feed_text:
		_feed_lbl.text = feed_text
	var kept_pop: Array = []
	for pp in _popups:
		pp["t"] = float(pp["t"]) - delta
		pp["pos"] = (pp["pos"] as Vector2) + Vector2(0, -34.0 * delta)
		if float(pp["t"]) > 0.0:
			kept_pop.append(pp)
	_popups = kept_pop
	_update_bars()
	queue_redraw()

func _update_bars() -> void:
	if not player or not is_instance_valid(player):
		return
	var st: String = main_ref.get("state") if main_ref else "menu"
	_shield_bar.value = player.get("shield")
	_hull_bar.value = player.get("hull")
	_heat_bar.value = player.get("heat")
	_boost_bar.value = player.get("boost_energy")
	var spd: float = player.get("velocity").length()
	_speed_lbl.text = "SPD  %d  m/s   (%d km/h)" % [int(spd), int(spd * 3.6)]
	_alt_lbl.text = "ALT  %d m" % int(player.global_position.y)
	if main_ref:
		_score_lbl.text = "SCORE  %d" % int(main_ref.get("score"))
		_kills_lbl.text = "CONFIRMED KILLS  %d" % int(main_ref.get("kills"))
		_wave_lbl.text = "WAVE %d" % int(main_ref.get("wave"))
		var combo: int = int(main_ref.get("combo"))
		var rchain: int = int(main_ref.get("ring_chain"))
		var ctxt := ""
		if combo > 1:
			ctxt += "🔥 x%d COMBO" % combo
		if rchain >= 2:
			ctxt += ("  ·  " if ctxt != "" else "") + "✦ CHAIN x%d" % rchain
		_combo_lbl.text = ctxt
		if _menu_best_lbl:
			_menu_best_lbl.text = "BEST SCORE: %d" % int(main_ref.get("high_score"))
		var remaining: int = int(main_ref.get("enemies_remaining"))
		_objective_lbl.text = ("HOSTILES REMAINING: %d" % remaining) if st == "playing" and remaining > 0 else ("✦ SECTOR CLEAR — NEXT WAVE INBOUND ✦" if st == "playing" else "")
	var torps: int = int(player.get("torpedoes"))
	var pips := ""
	for i in 6:
		pips += "●" if i < torps else "○"
	var foil := "OPEN  ✦ ATTACK" if player.get("sfoils_open") else "CLOSED"
	var heat_warn := "  ⚠ OVERHEATED" if player.get("overheated") else ""
	var rcd: float = float(player.get("barrel_roll_cd"))
	var roll_txt := "ROLL [C/RMB]: READY" if rcd <= 0.01 else ("ROLL: %.1fs" % rcd)
	_weapons_lbl.text = "HOMING MISSILES %s\n%s\nS-FOILS: %s%s" % [pips, roll_txt, foil, heat_warn]
	# hull warning
	var warn := ""
	if st == "playing":
		if player.get("hull") <= 0.0:
			warn = ""
		elif player.get("hull") < 28.0:
			warn = "⚠ HULL CRITICAL ⚠" if int(_time * 2.0) % 2 == 0 else ""
		elif player.get("overheated"):
			warn = "⚠ BLASTERS OVERHEATED — VENTING ⚠"
		elif torps == 0:
			warn = "MISSILES EMPTY — RECHARGING"
	_warn_lbl.text = warn
	# retint hull bar when low
	var fg := _hull_bar.get_theme_stylebox("fill") as StyleBoxFlat
	if fg:
		fg.bg_color = RED if player.get("hull") < 28.0 else Color(0.35, 0.95, 0.5)

func _draw() -> void:
	if not main_ref:
		return
	var rect := get_viewport_rect()
	var center := rect.size * 0.5
	var st: String = main_ref.get("state")
	# damage flashes
	if player and is_instance_valid(player):
		var sf: float = float(player.get("shield_flash"))
		var hf: float = float(player.get("hull_flash"))
		if sf > 0.0:
			draw_rect(rect, Color(0.3, 0.6, 1.0, sf * 0.55), false, 26.0)
		if hf > 0.0:
			draw_rect(rect, Color(1.0, 0.12, 0.08, hf * 0.6), false, 34.0)
		var low := float(player.get("hull")) < 28.0 and st == "playing"
		if low:
			var a := 0.10 + 0.08 * sin(_time * 6.0)
			draw_rect(rect, Color(1.0, 0.05, 0.05, a), false, 70.0)
	if st != "playing":
		return
	# radial speed lines when boosting or on ring chain overdrive
	var spd_now: float = float(player.get("speed")) if player else 40.0
	var rchain_draw: int = int(main_ref.get("ring_chain"))
	if spd_now > 52.0 or rchain_draw >= 2:
		var strength := clampf((spd_now - 48.0) / 22.0, 0.0, 1.0)
		if rchain_draw >= 2:
			strength = maxf(strength, 0.55)
		var lcol := Color(0.88, 0.98, 1.0, strength * 0.28)
		for i in 18:
			var ang := float(i) * (TAU / 18.0) + fmod(_time * 1.4, TAU / 18.0)
			var dirv := Vector2(cos(ang), sin(ang))
			var inner_r := rect.size.x * 0.36 + sin(_time * 14.0 + float(i) * 2.1) * 28.0
			var outer_r := rect.size.x * 0.62
			draw_line(center + dirv * inner_r, center + dirv * outer_r, lcol, 1.6)
	# directional damage indicator arc
	var dmg_t: float = float(main_ref.get("last_damage_t"))
	if dmg_t > 0.0:
		var dmg_dir: Vector2 = main_ref.get("last_damage_dir")
		var dang := dmg_dir.angle()
		draw_arc(center, 62.0, dang - 0.55, dang + 0.55, 16, Color(1.0, 0.22, 0.18, clampf(dmg_t * 1.3, 0.0, 0.85)), 4.5)
	# boss health & shield bar at top center
	var boss = main_ref.get("active_boss")
	if boss != null and is_instance_valid(boss) and bool(boss.get("alive")):
		_draw_boss_bar(boss, rect)
	# crosshair (player nose at screen centre in chase cam)
	var gap := 12.0
	var len_c := 16.0
	var col := Color(0.5, 1.0, 0.7, 0.95)
	draw_circle(center, 2.2, col)
	draw_line(center + Vector2(-gap - len_c, 0), center + Vector2(-gap, 0), col, 2.0)
	draw_line(center + Vector2(gap, 0), center + Vector2(gap + len_c, 0), col, 2.0)
	draw_line(center + Vector2(0, -gap - len_c), center + Vector2(0, -gap), col, 2.0)
	draw_line(center + Vector2(0, gap), center + Vector2(0, gap + len_c), col, 2.0)
	draw_arc(center, gap - 3.0, 0, TAU, 40, Color(col, 0.6), 1.2)
	if _hitmarker_t > 0.0:
		var hc := Color(1.0, 0.75, 0.3, clampf(_hitmarker_t * 6.0, 0.0, 1.0))
		for d in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			draw_line(center + d * 7.0, center + d * 15.0, hc, 3.0)
	var gate_m: Dictionary = main_ref.get("next_gate_marker")
	if gate_m and not gate_m.is_empty():
		_draw_gate_marker(gate_m)
	# target markers (sort farthest first so closest labels stay readable; only label closest 3)
	var markers: Array = main_ref.get("target_markers").duplicate()
	markers.sort_custom(func(a, b): return float(a["dist"]) < float(b["dist"]))
	for i in markers.size():
		_draw_marker(markers[i], rect, i < 3)
	_draw_radar(rect)
	# floating score popups
	var pfont := get_theme_default_font()
	for pp in _popups:
		var palpha := clampf(float(pp["t"]) / maxf(float(pp["dur"]) * 0.45, 0.01), 0.0, 1.0)
		var pcol: Color = pp["col"]
		var ppos: Vector2 = pp["pos"]
		var ptxt: String = String(pp["text"])
		draw_string(pfont, ppos + Vector2(-42, 1), ptxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0, 0, 0, palpha * 0.85))
		draw_string(pfont, ppos + Vector2(-43, 0), ptxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(pcol, palpha))

func _draw_boss_bar(boss, rect: Rect2) -> void:
	var w := 420.0
	var x := (rect.size.x - w) * 0.5
	var y := 42.0
	var hp_f := clampf(float(boss.get("hp")) / maxf(float(boss.get("max_hp")), 1.0), 0.0, 1.0)
	var sh_max := maxf(float(boss.get("max_shield")), 1.0)
	var sh_f := clampf(float(boss.get("shield")) / sh_max, 0.0, 1.0)
	draw_rect(Rect2(x - 6, y - 22, w + 12, 46), Color(0.03, 0.05, 0.09, 0.72))
	draw_rect(Rect2(x - 6, y - 22, w + 12, 46), Color(1.0, 0.30, 0.25, 0.85), false, 1.8)
	draw_string(get_theme_default_font(), Vector2(x, y - 6), "⚠ IMPERIAL ACE — BLACK LEADER", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.85, 0.32))
	draw_rect(Rect2(x, y, w, 7), Color(0.08, 0.12, 0.18, 0.9))
	draw_rect(Rect2(x, y, w * sh_f, 7), Color(0.28, 0.82, 1.0))
	draw_rect(Rect2(x, y + 10, w, 10), Color(0.14, 0.05, 0.05, 0.9))
	draw_rect(Rect2(x, y + 10, w * hp_f, 10), Color(1.0, 0.24, 0.18))

func _draw_gate_marker(m: Dictionary) -> void:
	var dist: float = float(m["dist"])
	var c := Color(GOLD, 0.90)
	var font := get_theme_default_font()
	if bool(m["onscreen"]):
		var sp: Vector2 = m["screen"]
		var d := 10.0
		var diamond := PackedVector2Array([sp + Vector2(0, -d), sp + Vector2(d, 0), sp + Vector2(0, d), sp + Vector2(-d, 0), sp + Vector2(0, -d)])
		draw_polyline(diamond, c, 1.8)
		var gtxt := "GATE %dm" % int(dist)
		draw_string(font, sp + Vector2(-24, -d - 6), gtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0, 0, 0, 0.85))
		draw_string(font, sp + Vector2(-25, -d - 7), gtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, c)
	else:
		var ep: Vector2 = m["edge"]
		var dirv: Vector2 = m["edge_dir"]
		var ang := dirv.angle()
		var tip := ep + Vector2(cos(ang), sin(ang)) * 12.0
		var p1 := ep + Vector2(cos(ang + 2.4), sin(ang + 2.4)) * 8.0
		var p2 := ep + Vector2(cos(ang - 2.4), sin(ang - 2.4)) * 8.0
		draw_colored_polygon(PackedVector2Array([tip, p1, p2]), c)
		var gtxt2 := "GATE %dm" % int(dist)
		draw_string(font, ep + Vector2(-18, -14), gtxt2, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, c)

func _draw_marker(m: Dictionary, _rect: Rect2, show_label: bool = true) -> void:
	var sp: Vector2 = m["screen"]
	var dist: float = m["dist"]
	var is_drone: bool = m["is_drone"]
	var is_locked: bool = bool(m.get("is_locked", false))
	var col := ORANGE if is_drone else RED
	var font := get_theme_default_font()
	if m["onscreen"]:
		var s := clampf(1500.0 / maxf(dist, 1.0), 12.0, 34.0)
		var c := Color(col, 0.90)
		var L := s * 0.36
		var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
		for sgn in corners:
			var corner := sp + Vector2(sgn.x * s, sgn.y * s)
			draw_line(corner, corner + Vector2(-sgn.x * L, 0), c, 1.8)
			draw_line(corner, corner + Vector2(0, -sgn.y * L), c, 1.8)
		if is_locked:
			var pulse := 0.5 + 0.5 * sin(_time * 10.0)
			var lock_col := Color(1.0, 0.25 + pulse * 0.55, 0.12, 0.95)
			var ld := s + 7.0 + pulse * 3.0
			var ldia := PackedVector2Array([sp + Vector2(0, -ld), sp + Vector2(ld, 0), sp + Vector2(0, ld), sp + Vector2(-ld, 0), sp + Vector2(0, -ld)])
			draw_polyline(ldia, lock_col, 2.2)
			draw_string(font, sp + Vector2(-15, -ld - 4), "LOCK", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0, 0, 0, 0.85))
			draw_string(font, sp + Vector2(-16, -ld - 5), "LOCK", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, lock_col)
			# Ballistic lead pip connected to locked target
			if bool(m.get("lead_onscreen", false)):
				var lsp: Vector2 = m.get("lead_screen", sp)
				var aligned: bool = bool(m.get("lead_aligned", false))
				var pcol := Color(0.42, 1.0, 0.45, 0.95) if aligned else Color(1.0, 0.88, 0.28, 0.78)
				draw_line(sp, lsp, Color(pcol, 0.38), 1.3)
				draw_arc(lsp, 8.5 if aligned else 7.0, 0, TAU, 20, pcol, 2.0 if aligned else 1.5)
				draw_circle(lsp, 2.0, pcol)
		var hp_frac: float = clampf(float(m["hp_frac"]), 0.0, 1.0)
		var bw := s * 1.8
		draw_rect(Rect2(sp + Vector2(-bw * 0.5, -s - 8), Vector2(bw, 3)), Color(0, 0, 0, 0.65))
		draw_rect(Rect2(sp + Vector2(-bw * 0.5, -s - 8), Vector2(bw * hp_frac, 3)), Color(1.0, 0.45, 0.25))
		if show_label or is_locked:
			var name_str := "DRONE" if is_drone else ("BLACK LEADER" if bool(m.get("is_boss", false)) else ("ELITE" if m["is_elite"] else "TIE"))
			var label := "%s %dm" % [name_str, int(dist)]
			draw_string(font, sp + Vector2(-s + 1, s + 14), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0, 0, 0, 0.85))
			draw_string(font, sp + Vector2(-s, s + 13), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, c)
	else:
		var ep: Vector2 = m["edge"]
		var dirv: Vector2 = m["edge_dir"]
		var ang := dirv.angle()
		var tip := ep + Vector2(cos(ang), sin(ang)) * 12.0
		var p1 := ep + Vector2(cos(ang + 2.5), sin(ang + 2.5)) * 9.0
		var p2 := ep + Vector2(cos(ang - 2.5), sin(ang - 2.5)) * 9.0
		draw_colored_polygon(PackedVector2Array([tip, p1, p2]), Color(col, 0.88))
		draw_string(font, ep + Vector2(-15, -14), "%dm" % int(dist), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(col, 0.88))

func _draw_radar(rect: Rect2) -> void:
	if not player or not is_instance_valid(player):
		return
	var r := 58.0
	var c := Vector2(rect.size.x - r - 24.0, rect.size.y - r - 96.0)
	draw_circle(c, r, Color(0.02, 0.06, 0.10, 0.62))
	draw_arc(c, r, 0, TAU, 64, Color(CYAN, 0.85), 1.8)
	draw_arc(c, r * 0.62, 0, TAU, 48, Color(CYAN, 0.32), 1.0)
	draw_arc(c, r * 0.32, 0, TAU, 40, Color(CYAN, 0.32), 1.0)
	draw_line(c + Vector2(-r, 0), c + Vector2(r, 0), Color(CYAN, 0.18), 1.0)
	draw_line(c + Vector2(0, -r), c + Vector2(0, r), Color(CYAN, 0.18), 1.0)
	var sweep := _time * 1.8
	draw_line(c, c + Vector2(cos(sweep), sin(sweep)) * r, Color(CYAN, 0.45), 1.8)
	# player wedge (nose up = -z local -> up on radar)
	var wedge := PackedVector2Array([c + Vector2(0, -8), c + Vector2(5, 6), c + Vector2(-5, 6)])
	draw_colored_polygon(wedge, Color(0.5, 1.0, 0.7))
	# enemies relative in player local space
	var inv: Basis = player.global_transform.basis.inverse()
	var gate_m: Dictionary = main_ref.get("next_gate_marker")
	if gate_m and not gate_m.is_empty():
		var gpos: Vector3 = gate_m["world"]
		var glocal: Vector3 = inv * (gpos - player.global_position)
		var gp := Vector2(glocal.x, glocal.z) * (r / 420.0)
		if gp.length() > r - 5.0:
			gp = gp.normalized() * (r - 5.0)
		draw_circle(c + gp, 4.0, Color(GOLD, 0.82))
	var markers: Array = main_ref.get("target_markers")
	for m in markers:
		var epos: Vector3 = m["world"]
		var local: Vector3 = inv * (epos - player.global_position)
		var p := Vector2(local.x, local.z) * (r / 420.0)
		if p.length() > r - 5.0:
			p = p.normalized() * (r - 5.0)
		var col := ORANGE if bool(m["is_drone"]) else RED
		draw_circle(c + p, 3.2 if m["is_drone"] else 4.2, Color(col, 0.95))
	draw_string(get_theme_default_font(), c + Vector2(-26, r + 15), "TACTICAL", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(CYAN, 0.85))
