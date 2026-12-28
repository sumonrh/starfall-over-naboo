extends RefCounted
## Procedural Star Wars-inspired sound effects generated as 44.1 kHz 16-bit WAV data.
## No external audio files required. All static signatures preserved.

const SAMPLE_RATE := 44100


static func _wav(samples: PackedFloat32Array, rate: int = SAMPLE_RATE, loop: bool = false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var v: int = int(clampf(samples[i], -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w


static func _soft_clip(x: float, drive: float = 1.35) -> float:
	return tanh(x * drive) / tanh(drive)


static func _normalize(samples: PackedFloat32Array, peak: float = 0.88) -> PackedFloat32Array:
	var mx := 0.0001
	for i in samples.size():
		var a := absf(samples[i])
		if a > mx:
			mx = a
	var g := peak / mx
	for i in samples.size():
		samples[i] *= g
	return samples


static func _apply_edge_fade(samples: PackedFloat32Array, fade_in_n: int, fade_out_n: int) -> void:
	var n := samples.size()
	var fi := mini(fade_in_n, n)
	var fo := mini(fade_out_n, n)
	for i in fi:
		samples[i] *= float(i) / float(maxi(fi, 1))
	for i in fo:
		samples[n - 1 - i] *= float(i) / float(maxi(fo, 1))


static func _loop_crossfade(raw: PackedFloat32Array, target_n: int, fade_n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(target_n)
	for i in target_n:
		out[i] = raw[i]
	# Equal-power crossfade tail back into start for click-free looping
	for i in fade_n:
		var u := float(i) / float(maxi(fade_n, 1))
		var g_head := sin(u * PI * 0.5)
		var g_tail := cos(u * PI * 0.5)
		out[i] = raw[i] * g_head + raw[target_n + i] * g_tail
	return out


static func laser(player_shot: bool) -> AudioStreamWAV:
	var rate := SAMPLE_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 701 if player_shot else 709

	var dur := 0.25 if player_shot else 0.26
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	if player_shot:
		# Iconic X-Wing T-65 blaster "PEW-KSHHH!":
		# sharp plasma crack + rapid exponential FM sweep + spring-wire comb twang + low-mid thump
		var delay_a := int(rate * 0.011) # 11ms slinky-wire echo
		var delay_b := int(rate * 0.019) # 19ms metallic echo
		var phase := 0.0
		var fm_phase := 0.0
		var body_phase := 0.0
		var hp_prev := 0.0
		var hp_out := 0.0
		var buf := PackedFloat32Array()
		buf.resize(n)

		for i in n:
			var t := float(i) / float(rate)
			var u := clampf(t / dur, 0.0, 1.0)
			# Exponential pitch sweep 2600 -> 210 Hz
			var f_base := 210.0 + (2600.0 - 210.0) * pow(1.0 - u, 3.1)
			fm_phase += TAU * (f_base * 1.48) / float(rate)
			var fm_mod := sin(fm_phase) * (0.85 * exp(-t * 15.0) + 0.14)
			phase += TAU * f_base / float(rate)

			# Multi-harmonic plasma wave
			var wave := sin(phase + fm_mod) * 0.62
			wave += sin(phase * 2.0 + fm_mod * 0.5) * 0.26
			wave += sin(phase * 3.0) * 0.14 * exp(-t * 18.0)

			# Low-mid punchy body thump (200 -> 88 Hz)
			var f_body := 88.0 + 112.0 * exp(-t * 28.0)
			body_phase += TAU * f_body / float(rate)
			var body := sin(body_phase) * exp(-t * 24.0) * 0.55

			# Sharp initial transient plasma crack
			var white := rng.randf_range(-1.0, 1.0)
			hp_out = 0.80 * (hp_out + white - hp_prev)
			hp_prev = white
			var crack := hp_out * exp(-t * 95.0) * 0.75 + hp_out * exp(-t * 18.0) * 0.14

			var env := (1.0 - exp(-t * 900.0)) * exp(-t * 14.5)
			var dry := (wave * 0.72 + crack) * env + body
			buf[i] = dry

			var echo_a := buf[i - delay_a] * 0.30 if i >= delay_a else 0.0
			var echo_b := buf[i - delay_b] * 0.18 if i >= delay_b else 0.0
			sm[i] = _soft_clip(dry + echo_a + echo_b, 1.55)
	else:
		# Menacing Imperial TIE/Drone laser shriek-bolt:
		# twin detuned gritty saw/FM sweep (1750 -> 170 Hz) + ring modulation + snappy tail
		var phase1 := 0.0
		var phase2 := 0.0
		var rm_phase := 0.0
		var hp_prev := 0.0
		var hp_out := 0.0

		for i in n:
			var t := float(i) / float(rate)
			var u := clampf(t / dur, 0.0, 1.0)
			var f := 170.0 + (1750.0 - 170.0) * pow(1.0 - u, 2.5)
			phase1 += TAU * f / float(rate)
			phase2 += TAU * (f * 1.045) / float(rate)
			rm_phase += TAU * 310.0 / float(rate)

			var saw1 := fmod(phase1 / TAU, 1.0) * 2.0 - 1.0
			var saw2 := fmod(phase2 / TAU, 1.0) * 2.0 - 1.0
			var grit := (saw1 * 0.52 + saw2 * 0.42) * (0.78 + 0.22 * sin(rm_phase))

			var white := rng.randf_range(-1.0, 1.0)
			hp_out = 0.78 * (hp_out + white - hp_prev)
			hp_prev = white
			var attack := hp_out * exp(-t * 72.0) * 0.55

			var env := (1.0 - exp(-t * 750.0)) * exp(-t * 13.5)
			sm[i] = _soft_clip((grit * 0.75 + attack) * env, 1.65)

	_apply_edge_fade(sm, 32, int(rate * 0.02))
	return _wav(_normalize(sm, 0.85), rate)


static func explosion() -> AudioStreamWAV:
	var rate := SAMPLE_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 9901

	var dur := 1.5
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	# Secondary shattering debris mini-pops
	var pop_times: Array[float] = [0.06, 0.13, 0.22, 0.34, 0.49, 0.68, 0.88, 1.10]
	var sub_phase := 0.0
	var lp1 := 0.0
	var lp2 := 0.0
	var bp_low := 0.0
	var bp_band := 0.0

	for i in n:
		var t := float(i) / float(rate)
		var u := clampf(t / dur, 0.0, 1.0)

		# Deep sub-bass shockwave boom 110 -> 22 Hz
		var f_sub := 22.0 + (110.0 - 22.0) * pow(1.0 - u, 3.0)
		sub_phase += TAU * f_sub / float(rate)
		var sub_env := (1.0 - exp(-t * 180.0)) * exp(-t * 2.7)
		var sub := sin(sub_phase) * sub_env * 0.85

		# Initial shockwave transient snap
		var white := rng.randf_range(-1.0, 1.0)
		var snap := white * exp(-t * 58.0) * 0.90

		# Rich low-pass fireball roar
		var lp_alpha := lerpf(0.24, 0.055, u)
		lp1 += (white - lp1) * lp_alpha
		lp2 += (lp1 - lp2) * (lp_alpha * 1.15)
		var roar_env := (1.0 - exp(-t * 45.0)) * exp(-t * 2.45)
		var roar := lp2 * roar_env * 2.2

		# Band-pass crackling mid-debris rumble
		var f_bp := lerpf(850.0, 220.0, u)
		var f_coef := clampf(2.0 * sin(PI * f_bp / float(rate)), 0.02, 0.7)
		bp_low += f_coef * bp_band
		var bp_high := white - bp_low - 0.55 * bp_band
		bp_band += f_coef * bp_high
		var crackle_mod := 0.65 + 0.35 * sin(t * 42.0 + sin(t * 11.0) * 2.0)
		var crackle := bp_band * exp(-t * 3.1) * crackle_mod * 0.72

		# Secondary mini-pops for shattering aircraft pieces
		var pops := 0.0
		for pt in pop_times:
			var dt_p := t - pt
			if dt_p >= 0.0 and dt_p < 0.09:
				pops += white * exp(-dt_p * 52.0) * 0.42

		# Sizzling metallic debris decay tail
		var sizzle := white * exp(-t * 4.2) * 0.14

		sm[i] = _soft_clip(sub + snap + roar + crackle + pops + sizzle, 1.85)

	_apply_edge_fade(sm, 16, int(rate * 0.08))
	return _wav(_normalize(sm, 0.92), rate)


static func hit() -> AudioStreamWAV:
	var rate := SAMPLE_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 307

	var dur := 0.24
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	var p1 := 0.0
	var p2 := 0.0
	var hp_prev := 0.0
	var hp_out := 0.0

	for i in n:
		var t := float(i) / float(rate)
		var u := clampf(t / dur, 0.0, 1.0)

		# Metallic shield/hull ricochet ping
		var f1 := lerpf(1480.0, 920.0, pow(u, 0.6))
		var f2 := lerpf(2160.0, 1240.0, pow(u, 0.7))
		p1 += TAU * f1 / float(rate)
		p2 += TAU * f2 / float(rate)
		var ping := (sin(p1) * 0.55 + sin(p2) * 0.32) * exp(-t * 24.0)

		# High-energy plasma sizzle spark burst
		var white := rng.randf_range(-1.0, 1.0)
		hp_out = 0.84 * (hp_out + white - hp_prev)
		hp_prev = white
		var spark := hp_out * exp(-t * 28.0) * 0.62

		# Subtle hull thud
		var thud := sin(TAU * 135.0 * t) * exp(-t * 36.0) * 0.42

		sm[i] = _soft_clip(ping + spark + thud, 1.45)

	_apply_edge_fade(sm, 12, int(rate * 0.02))
	return _wav(_normalize(sm, 0.84), rate)


static func torpedo() -> AudioStreamWAV:
	var rate := SAMPLE_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 503

	var dur := 0.95
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	var thump_p := 0.0
	var warble_p := 0.0
	var bp_low := 0.0
	var bp_band := 0.0

	for i in n:
		var t := float(i) / float(rate)
		var u := clampf(t / dur, 0.0, 1.0)

		# Pneumatic launch tube thump
		var f_th := 48.0 + 112.0 * exp(-t * 26.0)
		thump_p += TAU * f_th / float(rate)
		var thump := sin(thump_p) * exp(-t * 16.0) * 0.72

		# Rocket motor ignition crackle + roaring swept bandpass jet-whoosh
		var white := rng.randf_range(-1.0, 1.0)
		var f_bp := 420.0 + sin(minf(u * 1.45, 1.0) * PI * 0.5) * 1050.0 - u * 480.0
		var f_coef := clampf(2.0 * sin(PI * clampf(f_bp, 220.0, 2600.0) / float(rate)), 0.04, 0.75)
		bp_low += f_coef * bp_band
		var bp_high := white - bp_low - 0.48 * bp_band
		bp_band += f_coef * bp_high

		var ign_crackle := white * exp(-t * 14.0) * 0.55
		var whoosh_env := (1.0 - exp(-t * 28.0)) * exp(-t * 2.15)
		var whoosh := (bp_band * 1.85 + ign_crackle) * whoosh_env

		# Iconic Star Wars proton-torpedo lock-on warble (~780 Hz pulsing)
		var lfo := sin(TAU * 18.0 * t)
		warble_p += TAU * (780.0 + lfo * 34.0) / float(rate)
		var warble_env := (1.0 - exp(-t * 22.0)) * exp(-t * 2.8) * (0.62 + 0.38 * lfo)
		var warble := (sin(warble_p) * 0.24 + sin(warble_p * 2.0) * 0.09) * warble_env

		sm[i] = _soft_clip(thump + whoosh + warble, 1.45)

	_apply_edge_fade(sm, 16, int(rate * 0.06))
	return _wav(_normalize(sm, 0.88), rate)


static func engine_loop() -> AudioStreamWAV:
	var rate := SAMPLE_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 1103

	var dur := 2.4
	var n := int(rate * dur)
	var fade_n := int(rate * 0.16)
	var noise_raw := PackedFloat32Array()
	noise_raw.resize(n + fade_n)

	# Bandpass-filtered warm jet rumble noise with overlap crossfade
	var lp := 0.0
	var hp_prev := 0.0
	var hp := 0.0
	for i in noise_raw.size():
		var w := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.90 + w * 0.10
		hp = 0.96 * (hp + lp - hp_prev)
		hp_prev = lp
		noise_raw[i] = hp
	var noise_loop := _loop_crossfade(noise_raw, n, fade_n)

	var sm := PackedFloat32Array()
	sm.resize(n)
	# All tonal partials use exact integer cycles over 2.4s for zero-click seamless loop
	for i in n:
		var t := float(i) / float(rate)
		var mod := 0.86 + 0.14 * sin(TAU * 1.0 * t / dur)
		# Warm twin-ion / fusial turbine harmonic stack
		var rumble := sin(TAU * 55.0 * t) * 0.36 + sin(TAU * 110.0 * t) * 0.24
		var fifth := sin(TAU * 165.0 * t) * 0.12 + sin(TAU * 220.0 * t) * 0.08
		# Subtle beating detuned turbine whine (exact 2 beats per 2.4s)
		var whine := (sin(TAU * 440.0 * t) + sin(TAU * (440.0 + 2.0 / dur) * t)) * 0.042
		var jet := noise_loop[i] * 1.45
		sm[i] = _soft_clip((rumble + fifth + whine + jet) * mod * 0.72, 1.25)

	return _wav(_normalize(sm, 0.78), rate, true)


static func music_pad() -> AudioStreamWAV:
	var rate := SAMPLE_RATE
	var dur := 6.0
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	# Warm Naboo heroic orchestral chord (A2, E3, A3, C4, E4, B4) — exact integer cycles over 6.0s
	var base_freqs: Array[float] = [110.0, 165.0, 220.0, 262.0, 330.0, 495.0]
	var gains: Array[float] = [0.28, 0.22, 0.18, 0.14, 0.12, 0.05]
	var lp := 0.0

	for i in n:
		var t := float(i) / float(rate)
		var swell := 0.68 + 0.32 * sin(TAU * t / dur - PI * 0.5)
		var vib := sin(TAU * 2.0 * t / dur) * 0.0028
		var s := 0.0
		for k in base_freqs.size():
			var f := base_freqs[k]
			var ph := TAU * f * t + float(k) * 0.8 + vib * f * 0.4
			var ph_det := TAU * (f + 1.0 / dur) * t + float(k) * 1.7
			# Warm brass/string blend (fundamental + soft 2nd & 3rd harmonics)
			var voice := sin(ph) * 0.68 + sin(ph * 2.0) * 0.22 + sin(ph * 3.0) * 0.08
			voice = (voice + sin(ph_det) * 0.32) * gains[k]
			s += voice
		# Gentle warm low-pass smoothing
		lp = lp * 0.78 + s * 0.22
		sm[i] = _soft_clip(lp * swell * 0.88, 1.15)

	return _wav(_normalize(sm, 0.70), rate, true)


static func ui_click() -> AudioStreamWAV:
	var rate := SAMPLE_RATE
	var dur := 0.16
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	var p1 := 0.0
	var p2 := 0.0
	for i in n:
		var t := float(i) / float(rate)
		p1 += TAU * 1046.5 / float(rate)  # C6
		p2 += TAU * 1567.98 / float(rate) # G6 crystalline fifth
		var tone1 := sin(p1) * exp(-t * 30.0) * 0.55
		var dt2 := maxf(0.0, t - 0.022)
		var tone2 := (sin(p2) * exp(-dt2 * 24.0) * 0.45) if t >= 0.022 else 0.0
		sm[i] = (tone1 + tone2) * (1.0 - exp(-t * 900.0))

	_apply_edge_fade(sm, 12, int(rate * 0.02))
	return _wav(_normalize(sm, 0.72), rate)


static func ring_chime() -> AudioStreamWAV:
	# Euphoric ascending crystalline harmonic synth-bell chord (0.28s)
	var rate := SAMPLE_RATE
	var dur := 0.28
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	# Major triad + octave shimmer (C6, E6, G6, C7) staggered slightly for harp-like sparkle
	var notes: Array[float] = [1046.50, 1318.51, 1567.98, 2093.00]
	var offsets: Array[float] = [0.000, 0.022, 0.044, 0.068]
	var amps: Array[float] = [0.42, 0.34, 0.32, 0.26]

	for i in n:
		var t := float(i) / float(rate)
		var s := 0.0
		for k in notes.size():
			var dt := t - offsets[k]
			if dt >= 0.0:
				var f := notes[k]
				var atk := 1.0 - exp(-dt * 950.0)
				var dec := exp(-dt * (12.0 + float(k) * 1.5))
				var bell := sin(TAU * f * dt) * 0.72 + sin(TAU * f * 2.0 * dt) * 0.20 + sin(TAU * f * 3.0 * dt) * 0.08 * exp(-dt * 24.0)
				s += bell * atk * dec * amps[k]
		sm[i] = _soft_clip(s, 1.25)

	_apply_edge_fade(sm, 12, int(rate * 0.04))
	return _wav(_normalize(sm, 0.80), rate)


static func barrel_roll() -> AudioStreamWAV:
	# Snappy aerodynamic whoosh + shimmering deflector-shield FM hum (0.42s)
	var rate := SAMPLE_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 4201
	var dur := 0.42
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	var bp_low := 0.0
	var bp_band := 0.0
	var car_p := 0.0
	var mod_p := 0.0

	for i in n:
		var t := float(i) / float(rate)
		var u := clampf(t / dur, 0.0, 1.0)
		var arc := sin(PI * u)

		# Swept bandpass aerodynamic air whoosh (280 -> 1850 -> 420 Hz)
		var white := rng.randf_range(-1.0, 1.0)
		var f_bp := 280.0 + sin(PI * u) * 1570.0
		var f_coef := clampf(2.0 * sin(PI * clampf(f_bp, 180.0, 3200.0) / float(rate)), 0.03, 0.75)
		bp_low += f_coef * bp_band
		var bp_high := white - bp_low - 0.50 * bp_band
		bp_band += f_coef * bp_high
		var whoosh := bp_band * arc * 1.95

		# Shimmering deflector-shield FM swell
		var f_car := 220.0 + arc * 140.0
		mod_p += TAU * (f_car * 1.505) / float(rate)
		var fm := sin(mod_p) * (0.45 + 0.55 * arc)
		car_p += TAU * f_car / float(rate)
		var shield := (sin(car_p + fm * 1.2) * 0.55 + sin(car_p * 2.008) * 0.28) * pow(arc, 1.2) * 0.48

		sm[i] = _soft_clip(whoosh + shield, 1.35)

	_apply_edge_fade(sm, 24, int(rate * 0.03))
	return _wav(_normalize(sm, 0.82), rate)


static func deflect() -> AudioStreamWAV:
	# Classic Star Wars laser-deflection ricochet twang (0.22s): 1800 -> 3200 -> 900 Hz + spark
	var rate := SAMPLE_RATE
	var rng := RandomNumberGenerator.new()
	rng.seed = 6101
	var dur := 0.22
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	var p1 := 0.0
	var p2 := 0.0
	var hp_prev := 0.0
	var hp_out := 0.0

	for i in n:
		var t := float(i) / float(rate)
		var u := clampf(t / dur, 0.0, 1.0)
		var f: float
		if u < 0.22:
			f = lerpf(1800.0, 3200.0, u / 0.22)
		else:
			f = lerpf(3200.0, 900.0, pow((u - 0.22) / 0.78, 0.75))

		p1 += TAU * f / float(rate)
		p2 += TAU * (f * 1.49) / float(rate)
		var twang := (sin(p1) * 0.65 + sin(p2) * 0.30 + sin(p1 * 2.0) * 0.14)

		var white := rng.randf_range(-1.0, 1.0)
		hp_out = 0.86 * (hp_out + white - hp_prev)
		hp_prev = white
		var spark := hp_out * exp(-t * 48.0) * 0.68

		var env := (1.0 - exp(-t * 1100.0)) * exp(-t * 16.5)
		sm[i] = _soft_clip((twang * 0.80 + spark) * env, 1.45)

	_apply_edge_fade(sm, 10, int(rate * 0.02))
	return _wav(_normalize(sm, 0.82), rate)


static func lock_tone() -> AudioStreamWAV:
	# Crisp targeting computer double-chirp lock confirmation (0.14s): 1320 Hz -> 1760 Hz
	var rate := SAMPLE_RATE
	var dur := 0.14
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	var p1 := 0.0
	var p2 := 0.0
	for i in n:
		var t := float(i) / float(rate)
		var s := 0.0
		if t < 0.058:
			p1 += TAU * 1320.0 / float(rate)
			var e1 := (1.0 - exp(-t * 1200.0)) * exp(-t * 28.0)
			s = (sin(p1) * 0.75 + sin(p1 * 2.0) * 0.18) * e1
		elif t >= 0.064:
			var dt := t - 0.064
			p2 += TAU * 1760.0 / float(rate)
			var e2 := (1.0 - exp(-dt * 1200.0)) * exp(-dt * 26.0)
			s = (sin(p2) * 0.78 + sin(p2 * 2.0) * 0.20) * e2
		sm[i] = s

	_apply_edge_fade(sm, 8, int(rate * 0.015))
	return _wav(_normalize(sm, 0.78), rate)


static func kill_confirm() -> AudioStreamWAV:
	# Satisfying punchy tactical kill-confirm (0.22s): tight low-end thump + bright harmonic chime ping
	var rate := SAMPLE_RATE
	var dur := 0.22
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	var th_p := 0.0
	var ch1_p := 0.0
	var ch2_p := 0.0
	for i in n:
		var t := float(i) / float(rate)
		var f_th := 62.0 + 118.0 * exp(-t * 36.0)
		th_p += TAU * f_th / float(rate)
		var thump := sin(th_p) * (1.0 - exp(-t * 800.0)) * exp(-t * 22.0) * 0.78

		ch1_p += TAU * 1174.66 / float(rate) # D6
		ch2_p += TAU * 1760.00 / float(rate) # A6
		var c1 := sin(ch1_p) * (1.0 - exp(-t * 1000.0)) * exp(-t * 18.0) * 0.45
		var dt2 := maxf(0.0, t - 0.028)
		var c2 := (sin(ch2_p) * (1.0 - exp(-dt2 * 1000.0)) * exp(-dt2 * 17.0) * 0.42) if t >= 0.028 else 0.0

		sm[i] = _soft_clip(thump + c1 + c2, 1.35)

	_apply_edge_fade(sm, 10, int(rate * 0.025))
	return _wav(_normalize(sm, 0.84), rate)


static func boss_alarm() -> AudioStreamWAV:
	# Dramatic Star Wars Imperial klaxon warning (0.85s): two-pulse resonant brassy siren sweep
	var rate := SAMPLE_RATE
	var dur := 0.85
	var n := int(rate * dur)
	var sm := PackedFloat32Array()
	sm.resize(n)

	var p1 := 0.0
	var p2 := 0.0
	var lp := 0.0
	var pulse_len := 0.38
	var gap_start := 0.44

	for i in n:
		var t := float(i) / float(rate)
		var active := false
		var local_t := 0.0
		if t < pulse_len:
			active = true
			local_t = t
		elif t >= gap_start and t < gap_start + pulse_len:
			active = true
			local_t = t - gap_start

		var s := 0.0
		if active:
			var u := clampf(local_t / pulse_len, 0.0, 1.0)
			# Brassy rising-to-falling Imperial klaxon contour
			var f := 390.0 + sin(u * PI) * 185.0
			p1 += TAU * f / float(rate)
			p2 += TAU * (f * 1.018) / float(rate)
			var saw1 := fmod(p1 / TAU, 1.0) * 2.0 - 1.0
			var saw2 := fmod(p2 / TAU, 1.0) * 2.0 - 1.0
			var sub := sin(p1 * 0.5) * 0.42
			var env := (1.0 - exp(-local_t * 65.0)) * (1.0 - pow(maxf(0.0, (u - 0.72) / 0.28), 2.0))
			s = (saw1 * 0.45 + saw2 * 0.42 + sub) * env
		lp = lp * 0.62 + s * 0.38
		sm[i] = _soft_clip(lp * 1.15, 1.65)

	_apply_edge_fade(sm, 16, int(rate * 0.04))
	return _wav(_normalize(sm, 0.86), rate)
