extends Node
## Áudio 100% sintetizado em código (sem arquivos): ambiente, passos,
## batimento, sustos, interações. Escalável: adicione sons em _make_*.

const SR := 22050
var players: Array[AudioStreamPlayer] = []
var ambient_player: AudioStreamPlayer
var heart_player: AudioStreamPlayer
var heart_timer := 0.0
var heart_interval := 1.0
var streams := {}

func _ready() -> void:
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	ambient_player = AudioStreamPlayer.new()
	add_child(ambient_player)
	heart_player = AudioStreamPlayer.new()
	add_child(heart_player)
	streams["ambient"] = _make_ambient()
	streams["heart"] = _make_heart()
	streams["step"] = _make_noise_burst(0.09, 180.0, 0.5)
	streams["step_run"] = _make_noise_burst(0.08, 240.0, 0.7)
	streams["pickup"] = _make_tone_seq([660.0, 990.0], 0.09, 0.35)
	streams["key"] = _make_tone_seq([1320.0, 1760.0, 1320.0], 0.07, 0.3)
	streams["fuse_in"] = _make_tone_seq([220.0, 440.0, 880.0], 0.12, 0.4)
	streams["power"] = _make_power()
	streams["sting"] = _make_sting()
	streams["scream"] = _make_scream()
	streams["door"] = _make_door()
	streams["locker"] = _make_noise_burst(0.25, 90.0, 0.8)
	streams["ding"] = _make_tone_seq([1046.0], 0.7, 0.35)
	streams["click"] = _make_noise_burst(0.03, 2000.0, 0.4)
	streams["breath"] = _make_breath()
	streams["whisper"] = _make_whisper()
	ambient_player.stream = streams["ambient"]
	ambient_player.volume_db = -16.0
	ambient_player.play()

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
	var fn := func(t: float, u: float) -> float:
		var f := lerpf(1400.0, 500.0, u) + sin(TAU * 30.0 * t) * 220.0
		var v := sin(TAU * f * t) * 0.55 + sin(TAU * f * 1.5 * t) * 0.3
		v += rng.randf_range(-0.25, 0.25)
		var env := sin(PI * clampf(u * 1.15, 0.0, 1.0))
		return v * env
	return _wav(_pack(fn, 0.9))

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
