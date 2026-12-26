extends Node3D
## Áudio 100% sintetizado em código (sem arquivos): ambiente, passos,
## batimento, sustos, interações. Escalável: adicione sons em _make_*.

const SR := 22050
var players: Array[AudioStreamPlayer] = []
var players3d: Array[AudioStreamPlayer3D] = []
var ambient_player: AudioStreamPlayer
var heart_player: AudioStreamPlayer
var music_player: AudioStreamPlayer
var tension_player: AudioStreamPlayer
var music_mode := "menu"
var tension_level := 0.0
var tension_target := 0.0
var heart_timer := 0.0
var heart_interval := 1.0
var streams := {}

func _ready() -> void:
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	for i in 8:
		var p3 := AudioStreamPlayer3D.new()
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p3.unit_size = 2.2
		p3.max_distance = 30.0
		add_child(p3)
		players3d.append(p3)
	ambient_player = AudioStreamPlayer.new()
	add_child(ambient_player)
	heart_player = AudioStreamPlayer.new()
	add_child(heart_player)
	music_player = AudioStreamPlayer.new()
	add_child(music_player)
	tension_player = AudioStreamPlayer.new()
	add_child(tension_player)
	streams["ambient"] = _make_ambient()
	streams["heart"] = _make_heart()
	streams["step"] = _make_noise_burst(0.09, 180.0, 0.5)
	streams["step_run"] = _make_noise_burst(0.08, 240.0, 0.7)
	streams["pickup"] = _make_soft_pickup()
	streams["key"] = _make_clink()
	streams["fuse_in"] = _make_fuse_in()
	streams["power"] = _make_power()
	streams["sting"] = _make_sting()
	streams["scream"] = _make_scream()
	streams["jumpscare"] = _make_jumpscare()
	streams["door"] = _make_door()
	streams["locker"] = _make_noise_burst(0.25, 90.0, 0.8)
	streams["ding"] = _make_tone_seq([1046.0], 0.7, 0.35)
	streams["click"] = _make_noise_burst(0.03, 2000.0, 0.4)
	streams["breath"] = _make_breath()
	streams["whisper"] = _make_whisper()
	# v0.7: caixinha de música da Ala Infantil (ninar desafinada)
	streams["musicbox"] = _make_tone_seq(
		[659.0, 784.0, 1047.0, 784.0, 880.0, 659.0, 587.0, 659.0, 523.0], 0.42, 0.30)
	streams["monster_step"] = _make_monster_step(false)
	streams["monster_step_run"] = _make_monster_step(true)
	streams["monster_breath"] = _make_monster_breath()
	streams["ui"] = _make_tone_seq([880.0, 660.0], 0.07, 0.22)
	# v0.9: cantarolar do Paciente 33 (melodia da caixinha, grave e
	# desafinada, com vibrato de garganta) + nota errada da suspeita
	streams["hum"] = _make_hum(false)
	streams["hum_err"] = _make_hum(true)
	streams["splash"] = _make_noise_burst(0.22, 700.0, 0.55)
	streams["pump"] = _make_power()
	streams["drain"] = _make_noise_burst(2.4, 500.0, 0.5)
	streams["drip"] = _make_tone_seq([1400.0, 900.0], 0.09, 0.16)
	streams["shock"] = _make_noise_burst(0.5, 3200.0, 0.35)
	streams["menu_music"] = _make_menu_music()
	streams["tension"] = _make_tension()
	ambient_player.stream = streams["ambient"]
	ambient_player.volume_db = -16.0
	ambient_player.play()
	music_player.stream = streams["menu_music"]
	music_player.volume_db = -13.0
	music_player.play()
	tension_player.stream = streams["tension"]
	tension_player.volume_db = -60.0
	tension_player.play()

func play(name: String, volume_db := 0.0, pitch := 1.0) -> void:
	if not streams.has(name):
		return
	for p in players:
		if not p.playing:
			p.stream = streams[name]
			p.volume_db = volume_db
			p.pitch_scale = pitch * randf_range(0.96, 1.04)
			p.play()
			return

func stop_all() -> void:
	# corta efeitos disparados (Pular cutscene); ambiente continua
	for p in players:
		p.stop()
	for p3 in players3d:
		p3.stop()
	heart_player.stop()
	heart_interval = 0.0

func jumpscare_cut() -> void:
	# silêncio seco antes do rosto: tensão, coração e ambiente CORTAM
	# na hora (sem fade) — o susto vem do nada, sem música por baixo
	tension_target = 0.0
	tension_level = 0.0
	tension_player.volume_db = -60.0
	heart_player.stop()
	heart_interval = 0.0
	ambient_player.volume_db = -42.0

func jumpscare_restore() -> void:
	ambient_player.volume_db = -16.0

func set_volume_percent(pct: float) -> void:
	var v := clampf(pct, 0.0, 100.0) / 100.0
	AudioServer.set_bus_mute(0, v <= 0.001)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(v, 0.001)))

func play_at(sname: String, pos: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	# som posicional: volume/direção vêm da distância até a câmera
	if not streams.has(sname):
		return
	for p3 in players3d:
		if not p3.playing:
			p3.global_position = pos
			p3.stream = streams[sname]
			p3.volume_db = volume_db
			p3.pitch_scale = pitch * randf_range(0.94, 1.06)
			p3.play()
			return

func monster_step(pos: Vector3, hunting: bool, speed_ratio: float) -> void:
	play_at("monster_step_run" if hunting else "monster_step", pos,
		lerpf(-7.0, 1.0, clampf(speed_ratio, 0.0, 1.0)),
		lerpf(0.82, 1.12, clampf(speed_ratio, 0.0, 1.0)))

func monster_breath(pos: Vector3, intensity: float) -> void:
	play_at("monster_breath", pos, lerpf(-13.0, -3.0, clampf(intensity, 0.0, 1.0)),
		lerpf(0.85, 1.18, clampf(intensity, 0.0, 1.0)))

func set_heart_rate(dist: float) -> void:
	# dist < 0 desliga. Quanto mais perto o monstro, mais rápido/forte.
	if dist < 0.0 or dist > 16.0:
		heart_interval = 0.0
		return
	heart_interval = lerpf(0.42, 1.05, clampf(dist / 16.0, 0.0, 1.0))

func _process(delta: float) -> void:
	if heart_interval > 0.0:
		heart_timer -= delta
		if heart_timer <= 0.0:
			heart_timer = heart_interval
			heart_player.stream = streams["heart"]
			heart_player.volume_db = lerpf(-4.0, -18.0, clampf(heart_interval, 0.0, 1.0))
			heart_player.play()
	# crossfade música de menu / tensão conforme o estado do jogo
	tension_level = lerpf(tension_level, tension_target, 1.0 - exp(-1.8 * delta))
	var music_db := -13.0 if music_mode == "menu" else -60.0
	music_player.volume_db = lerpf(music_player.volume_db, music_db, 1.0 - exp(-2.0 * delta))
	var tension_db := lerpf(-60.0, -11.0, tension_level) if music_mode == "game" else -60.0
	tension_player.volume_db = lerpf(tension_player.volume_db, tension_db, 1.0 - exp(-2.5 * delta))

func _wav(samples: PackedByteArray, loop := false) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SR
	w.stereo = false
	w.data = samples
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size() / 2
	return w

func _pack(fn: Callable, seconds: float) -> PackedByteArray:
	var n := int(SR * seconds)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / SR
		var v: float = clampf(fn.call(t, float(i) / n), -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 32767.0))
	return data

func _make_ambient() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	var brown := 0.0
	var fn := func(t: float, _u: float) -> float:
		brown = brown * 0.998 + rng.randf_range(-1.0, 1.0) * 0.02
		var drone := sin(TAU * 55.0 * t) * 0.16 + sin(TAU * 55.7 * t) * 0.12
		var swell := 0.7 + 0.3 * sin(TAU * t / 8.0)
		return (drone + brown * 1.6) * swell
	return _wav(_pack(fn, 8.0), true)

func _make_heart() -> AudioStreamWAV:
	var fn := func(t: float, _u: float) -> float:
		var a := exp(-t * 28.0) * sin(TAU * 58.0 * t)
		var b := 0.0
		if t > 0.16:
			b = 0.7 * exp(-(t - 0.16) * 30.0) * sin(TAU * 52.0 * (t - 0.16))
		return (a + b) * 0.95
	return _wav(_pack(fn, 0.45))

func _make_noise_burst(seconds: float, cutoff: float, amp: float) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(cutoff)
	var lp := 0.0
	var k := clampf(cutoff / SR * 6.0, 0.02, 1.0)
	var fn := func(_t: float, u: float) -> float:
		lp += k * (rng.randf_range(-1.0, 1.0) - lp)
		return lp * amp * (1.0 - u) * 2.2
	return _wav(_pack(fn, seconds))

func _make_tone_seq(freqs: Array, each: float, amp: float) -> AudioStreamWAV:
	var fn := func(t: float, _u: float) -> float:
		var idx := mini(int(t / each), freqs.size() - 1)
		var lt := t - idx * each
		var f: float = freqs[idx]
		return (sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.0 * t)) * amp * exp(-lt * 6.0)
	return _wav(_pack(fn, each * freqs.size() + 0.25))

func _make_power() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var fn := func(t: float, u: float) -> float:
		var hum := sin(TAU * 120.0 * t) * 0.25 * u
		var spark := 0.0
		if rng.randf() > 0.997:
			spark = rng.randf_range(-0.7, 0.7)
		var rise := sin(TAU * lerpf(60.0, 240.0, u) * t) * 0.3 * u
		return hum + rise + spark * (1.0 - u)
	return _wav(_pack(fn, 1.6))

func _make_sting() -> AudioStreamWAV:
	var fn := func(t: float, _u: float) -> float:
		var v := 0.0
		for f in [233.0, 246.0, 466.0, 493.0, 932.0]:
			v += sin(TAU * f * t + sin(TAU * 13.0 * t) * 2.0) * 0.16
		return v * exp(-t * 2.2)
	return _wav(_pack(fn, 1.4))

func _make_scream() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var lp := 0.0
	var phase := 0.0
	var fn := func(t: float, u: float) -> float:
		# altura despenca de ~1150 pra ~380Hz com vibrato áspero
		var f := lerpf(1150.0, 380.0, pow(u, 0.7)) * (1.0 + 0.06 * sin(TAU * 27.0 * t))
		phase += f / SR
		var v := sin(TAU * phase) * 0.5
		v += sin(TAU * phase * 2.02) * 0.22
		v += sin(TAU * phase * 0.5) * 0.3  # sub-grave do peito
		# raspagem de garganta: ruído filtrado modulado
		lp += 0.32 * (rng.randf_range(-1.0, 1.0) - lp)
		v += lp * 0.55 * (0.6 + 0.4 * sin(TAU * 31.0 * t))
		# baque inicial sincronizado com o rosto chegando
		if t < 0.22:
			v += exp(-t * 22.0) * sin(TAU * 62.0 * t) * 0.9
		var env := clampf(u * 14.0, 0.0, 1.0) * pow(1.0 - u, 0.65)
		return v * env
	return _wav(_pack(fn, 1.15))

func _make_door() -> AudioStreamWAV:
	var fn := func(t: float, u: float) -> float:
		var creak := sin(TAU * (90.0 + 60.0 * sin(TAU * 2.0 * t)) * t) * 0.22
		var thud := 0.0
		if t > 0.55:
			thud = exp(-(t - 0.55) * 25.0) * sin(TAU * 70.0 * (t - 0.55)) * 0.8
		return creak * sin(PI * u) + thud
	return _wav(_pack(fn, 0.8))

func _make_breath() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var lp := 0.0
	var fn := func(_t: float, u: float) -> float:
		lp += 0.08 * (rng.randf_range(-1.0, 1.0) - lp)
		return lp * 1.4 * sin(PI * u)
	return _wav(_pack(fn, 1.1))

func _make_whisper() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	var lp := 0.0
	var fn := func(t: float, u: float) -> float:
		lp += 0.35 * (rng.randf_range(-1.0, 1.0) - lp)
		var mod := 0.5 + 0.5 * sin(TAU * 3.7 * t) * sin(TAU * 1.3 * t)
		return lp * mod * sin(PI * u) * 0.9
	return _wav(_pack(fn, 1.8))

func _make_monster_step(running: bool) -> AudioStreamWAV:
	# pisada pesada descalça + arrasto: baque grave, nada de bipe
	var rng := RandomNumberGenerator.new()
	rng.seed = 41 if running else 42
	var lp := 0.0
	var fn := func(t: float, u: float) -> float:
		var thump := exp(-t * (16.0 if running else 11.0)) * sin(TAU * (52.0 if running else 46.0) * t) * 0.95
		lp += 0.10 * (rng.randf_range(-1.0, 1.0) - lp)
		var drag := lp * 1.1 * sin(PI * clampf(u * 1.25, 0.0, 1.0))
		var creak := sin(TAU * (74.0 + 30.0 * u) * t) * 0.05 * (1.0 - u)
		return thump + drag + creak
	return _wav(_pack(fn, 0.42 if running else 0.55))

func _make_monster_breath() -> AudioStreamWAV:
	# respiração rasposa: entra chiando, sai tremendo
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var lp := 0.0
	var fn := func(t: float, u: float) -> float:
		lp += 0.16 * (rng.randf_range(-1.0, 1.0) - lp)
		var wheeze := sin(TAU * lerpf(720.0, 480.0, u) * t) * 0.035
		var tremor := 0.75 + 0.25 * sin(TAU * 9.0 * t)
		var env := sin(PI * pow(u, 0.8))
		return (lp * 1.7 + wheeze) * env * tremor
	return _wav(_pack(fn, 1.5))

func _make_soft_pickup() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var lp := 0.0
	var fn := func(t: float, _u: float) -> float:
		lp += 0.25 * (rng.randf_range(-1.0, 1.0) - lp)
		var cloth := lp * exp(-t * 14.0) * 0.8
		var body := exp(-t * 18.0) * sin(TAU * 150.0 * t) * 0.35
		return cloth + body
	return _wav(_pack(fn, 0.3))

func _make_clink() -> AudioStreamWAV:
	# chave de metal: parciais inarmônicos decaindo, sem melodia de arcade
	var fn := func(t: float, _u: float) -> float:
		var v := 0.0
		for f in [2630.0, 3910.0, 5270.0]:
			v += sin(TAU * f * t) * 0.14 * exp(-t * 26.0)
		if t > 0.09:
			v += sin(TAU * 3310.0 * (t - 0.09)) * 0.10 * exp(-(t - 0.09) * 30.0)
		return v
	return _wav(_pack(fn, 0.45))

func _make_fuse_in() -> AudioStreamWAV:
	# fusível encaixando: clique metálico + baque + zumbido curto
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var fn := func(t: float, _u: float) -> float:
		var click := rng.randf_range(-0.5, 0.5) * exp(-t * 90.0)
		var clunk := exp(-t * 20.0) * sin(TAU * 110.0 * t) * 0.6
		var hum := 0.0
		if t > 0.12:
			hum = sin(TAU * 120.0 * t) * 0.16 * clampf((t - 0.12) * 6.0, 0.0, 1.0) * exp(-(t - 0.12) * 3.0)
		return click + clunk + hum
	return _wav(_pack(fn, 0.7))

# ---------------------------------------------------------------- v0.8
# Música e tensão 100% sintetizadas (sem arquivos, sem licença de
# terceiros): drone grave em lá menor + notas esparsas de caixinha
# desafinada no menu; pulso de cordas graves que sobe com o perigo.
func set_music_mode(mode: String) -> void:
	music_mode = mode

func set_tension(v: float) -> void:
	tension_target = clampf(v, 0.0, 1.0)

func _make_menu_music() -> AudioStreamWAV:
	var notes := [440.0, 523.25, 659.25, 523.25, 587.33, 440.0, 392.0, 440.0]
	var fn := func(t: float, _u: float) -> float:
		var drone := sin(TAU * 55.0 * t) * 0.30 + sin(TAU * 110.0 * t) * 0.16
		drone += sin(TAU * 164.81 * t) * 0.07 * (0.6 + 0.4 * sin(TAU * 0.05 * t))
		var idx := int(t / 2.0) % notes.size()
		var lt: float = t - floor(t / 2.0) * 2.0
		var f: float = notes[idx] * 1.003  # desafinada de propósito
		var bell := (sin(TAU * f * t) + 0.35 * sin(TAU * f * 2.76 * t)) * 0.16 * exp(-lt * 1.6)
		var wind := sin(TAU * 0.07 * t) * sin(TAU * 220.0 * t) * 0.02
		return drone + bell + wind
	return _wav(_pack(fn, 16.0), true)

func _make_tension() -> AudioStreamWAV:
	var fn := func(t: float, _u: float) -> float:
		var pulse := pow(0.5 + 0.5 * sin(TAU * 1.6 * t), 3.0)
		var v := (sin(TAU * 110.0 * t) + sin(TAU * 116.54 * t)) * 0.16 * pulse
		v += sin(TAU * 220.0 * t) * 0.05 * pulse
		var idx := int(t / 0.5) % 4
		var arp: float = [440.0, 523.25, 466.16, 587.33][idx]
		var lt: float = t - floor(t / 0.5) * 0.5
		v += sin(TAU * arp * t) * 0.05 * exp(-lt * 7.0)
		return v
	return _wav(_pack(fn, 8.0), true)

func _make_hum(err: bool) -> AudioStreamWAV:
	# ele canta a melodia da caixinha pra si: senos graves com vibrato,
	# cada nota escorrega um pouco (desafinado de propósito). Na suspeita
	# a última nota quebra pra baixo — o sinal sonoro de "ele percebeu".
	var notes := [329.6, 392.0, 523.3, 392.0, 440.0, 329.6]
	if err:
		notes = [329.6, 392.0, 311.0]
	var each := 0.52
	var fn := func(t: float, _u: float) -> float:
		var idx := mini(int(t / each), notes.size() - 1)
		var lt := t - idx * each
		var f: float = notes[idx] * (1.0 + sin(TAU * 5.2 * t) * 0.012)
		var env := sin(PI * clampf(lt / each, 0.0, 1.0))
		var v := sin(TAU * f * t) + 0.35 * sin(TAU * f * 2.0 * t) \
			+ 0.12 * sin(TAU * f * 3.01 * t)
		return v * 0.30 * env
	return _wav(_pack(fn, each * notes.size() + 0.2))

func _make_jumpscare() -> AudioStreamWAV:
	# CRU, sem música: impacto seco + grito distorcido que já entra no
	# talo (sem fade-in) e CORTA de repente no fim. Waveshape duro
	# (clamp) = garganta rasgando, não seno limpinho de jogo.
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	var lp := 0.0
	var phase := 0.0
	var fn := func(t: float, u: float) -> float:
		# impacto: baque grave + estalo de ruído no primeiro instante
		var impact := exp(-t * 26.0) * sin(TAU * 54.0 * t) * 1.1
		if t < 0.03:
			impact += rng.randf_range(-0.9, 0.9) * (1.0 - t / 0.03)
		# grito: altura despenca 1500->420Hz com vibrato áspero e
		# parciais inarmônicos, tudo esmagado pelo clamp
		var f := lerpf(1500.0, 420.0, pow(u, 0.65)) * (1.0 + 0.09 * sin(TAU * 34.0 * t))
		phase += f / SR
		var v := sin(TAU * phase) * 0.85
		v += sin(TAU * phase * 2.03) * 0.45
		v += sin(TAU * phase * 2.97) * 0.28
		v += sin(TAU * phase * 0.5) * 0.5  # sub do peito
		lp += 0.38 * (rng.randf_range(-1.0, 1.0) - lp)
		v += lp * 0.8 * (0.55 + 0.45 * sin(TAU * 41.0 * t))  # raspagem
		v = clampf(v * 1.7, -1.0, 1.0)  # distorção dura
		# envelope: ataque instantâneo, sustenta, corte seco no fim
		var env := 1.0
		if u > 0.86:
			env = maxf(0.0, 1.0 - (u - 0.86) / 0.05)
		return clampf(impact + v * 0.92 * env, -1.0, 1.0)
	return _wav(_pack(fn, 0.95))
