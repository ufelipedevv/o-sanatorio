extends Node
## Cutscenes dirigidas por dados: cada plano tem câmera estável e bem
## enquadrada, legenda sincronizada e tempo de ler. História SÓ aqui,
## sem bilhetes. Para capítulo novo: adicione uma função _cena_*.

signal finished

var cam: Camera3D
var hud: Node
var audio: Node
var monster: Node
var world: Node
var player: Node
var playing := false
var skip_requested := false
var current_tween: Tween

func setup(c: Camera3D, h: Node, a: Node, m: Node, w: Node, p: Node) -> void:
	cam = c
	hud = h
	audio = a
	monster = m
	world = w
	player = p

func _sfx(sname: String, vol := 0.0) -> void:
	if not skip_requested and audio:
		audio.play(sname, vol)

func skip() -> void:
	skip_requested = true
	if audio and audio.has_method("stop_all"):
		audio.stop_all()  # Pular corta os áudios já disparados
	if current_tween and current_tween.is_valid():
		# NÃO matar o tween: quem espera o sinal finished ficaria preso.
		current_tween.set_speed_scale(60.0)

func _shot(from: Vector3, to: Vector3, look_from: Vector3, look_to: Vector3,
		dur: float, subtitle: String) -> void:
	if skip_requested:
		return
	# ~30% mais curto que antes, ainda legível: len/20 + 0,9s
	dur = clampf(subtitle.length() / 20.0 + 0.9, 2.3, 5.0)
	hud.set_subtitle(subtitle)
	cam.global_position = from
	cam.look_at(look_from, _safe_up(from, look_from))
	var state := {"t": 0.0}
	current_tween = create_tween()
	current_tween.tween_method(func(v: float) -> void:
		var e := v * v * (3.0 - 2.0 * v)  # smoothstep: câmera sem tranco
		cam.global_position = from.lerp(to, e)
		var target := look_from.lerp(look_to, e)
		if cam.global_position.distance_squared_to(target) > 0.001:
			cam.look_at(target, _safe_up(cam.global_position, target))
	, 0.0, 1.0, dur)
	await current_tween.finished

func _safe_up(from: Vector3, target: Vector3) -> Vector3:
	# olhar direto pro teto/chão: up paralelo quebra o look_at
	var dir := (target - from).normalized()
	return Vector3(0, 0, -1) if absf(dir.dot(Vector3.UP)) > 0.92 else Vector3.UP

func _wait(sec: float) -> void:
	if skip_requested:
		return
	current_tween = create_tween()
	current_tween.tween_interval(sec)
	await current_tween.finished

func _begin() -> void:
	playing = true
	skip_requested = false
	cam.current = true
	hud.set_cinematic(true)
	hud.skip_button.visible = true
	hud.show_touch(false)
	hud.set_prompt("")

func _end() -> void:
	playing = false
	hud.set_subtitle("")
	hud.set_cinematic(false)
	hud.skip_button.visible = false
	finished.emit()

# ------------------------------------------------------------------ cenas
func abertura() -> void:
	_begin()
	monster.set_dormant()
	monster.teleport(Vector3(-19.5, 0, 0), -PI / 2)
	hud.set_fade(1.0)
	hud.fade(0.0, 1.6)
	# plano 1: teto do quarto, acordando
	await _shot(Vector3(-18.6, 1.05, -6.6), Vector3(-18.6, 1.35, -6.6),
		Vector3(-18.6, 3.4, -6.6), Vector3(-17.8, 2.2, -5.4), 3.6,
		"Você acorda no Quarto 101. A cabeça dói. Você não lembra como chegou aqui.")
	# plano 2: o quarto inteiro, cama ao lado, porta ao fundo
	await _shot(Vector3(-19.4, 1.9, -3.4), Vector3(-19.0, 1.8, -3.8),
		Vector3(-15.5, 1.0, -6.8), Vector3(-15.8, 1.0, -5.6), 4.2,
		"O sanatório está abandonado há anos. Mas alguém deixou uma lanterna na sua cama.")
	# plano 3: corredor escuro pela porta, luz de emergência
	_sfx("whisper", -6.0)
	await _shot(Vector3(-16.0, 1.6, -3.4), Vector3(-16.0, 1.6, -2.2),
		Vector3(-16.0, 1.4, 2.0), Vector3(-10.0, 1.4, 0.0), 4.4,
		"Sem energia, o elevador não funciona. Você precisa de 3 fusíveis para religar o prédio.")
	hud.fade(1.0, 0.5)
	await _wait(0.55)
	_end()

func apresentacao_monstro() -> void:
	_begin()
	# monstro parado no fim do corredor, bem enquadrado e iluminado
	monster.stop()
	monster.visible = true
	monster.anim_suspended = false
	monster.teleport(Vector3(14.5, 0, 0), PI / 2)
	monster.active = true
	monster.state = monster.State.IDLE
	_sfx("sting", -2.0)
	hud.set_fade(0.0)
	await _shot(Vector3(7.5, 1.65, 0), Vector3(8.6, 1.65, 0),
		Vector3(14.5, 1.6, 0), Vector3(14.5, 1.7, 0), 4.6,
		"Então você vê. Alto demais. Magro demais. De jaleco rasgado, olhando para você.")
	monster.scripted_walk_to(Vector3(11.5, 0, 0), 0.85)
	_sfx("breath", -4.0)
	await _shot(Vector3(8.6, 1.65, 0.9), Vector3(8.4, 1.6, 1.1),
		Vector3(13.0, 1.7, 0), Vector3(11.5, 1.75, 0), 4.8,
		"Ele só se move quando você não está olhando. Não tire os olhos dele. Nunca vire as costas.")
	monster.stop()
	hud.fade(1.0, 0.5)
	await _wait(0.55)
	_end()

func energia_restaurada() -> void:
	_begin()
	monster.stop()
	_sfx("power", 0.0)
	await _shot(Vector3(-17.6, 1.7, 3.4), Vector3(-17.2, 1.7, 3.8),
		Vector3(-19.7, 1.5, 5.0), Vector3(-19.7, 1.6, 5.0), 3.4,
		"O painel acende. Em algum lugar do prédio, máquinas velhas voltam a respirar.")
	world.set_power(true)
	_sfx("ding", -8.0)
	await _shot(Vector3(-16.0, 1.65, 1.2), Vector3(-16.0, 1.65, -0.6),
		Vector3(-6.0, 1.5, 0), Vector3(4.0, 1.5, 0), 4.6,
		"As luzes voltaram. O elevador também... mas ele precisa da chave, que fica na Enfermaria.")
	_sfx("whisper", -4.0)
	hud.fade(1.0, 0.5)
	await _wait(0.55)
	_end()

func flashback() -> void:
	_begin()
	monster.stop()
	monster.visible = true
	monster.anim_suspended = false
	monster.teleport(Vector3(-6.6, 0, 6.2), PI)
	monster.active = true
	monster.state = monster.State.IDLE
	hud.set_fade(1.0)
	hud.fade(0.0, 1.2)
	_sfx("whisper", -2.0)
	await _shot(Vector3(-6.6, 1.7, 3.0), Vector3(-6.6, 1.65, 3.9),
		Vector3(-6.6, 1.6, 6.2), Vector3(-6.6, 1.75, 6.2), 5.0,
		"Flashback: Quarto 102. O Paciente 33 nunca dormia. Ele ficava em pé, encarando a porta.")
	monster.scripted_walk_to(Vector3(-6.6, 0, 4.6), 0.55)
	await _shot(Vector3(-8.6, 1.6, 4.4), Vector3(-8.4, 1.6, 4.6),
		Vector3(-6.6, 1.7, 5.6), Vector3(-6.6, 1.75, 4.6), 5.0,
		"Os médicos diziam: 'não olhem para ele'. Uma noite, um enfermeiro olhou. E depois virou as costas.")
	_sfx("sting", -4.0)
	await _shot(Vector3(-6.6, 1.6, 3.2), Vector3(-6.6, 1.6, 3.5),
		Vector3(-6.6, 1.85, 4.6), Vector3(-6.6, 1.9, 4.6), 3.8,
		"Você entende agora: o Paciente 33 ainda está aqui. E ele sabe que você acordou.")
	monster.stop()
	hud.fade(1.0, 0.6)
	await _wait(0.65)
	_end()

func final_elevador() -> void:
	_begin()
	monster.stop()
	monster.visible = true
	monster.anim_suspended = false
	monster.teleport(Vector3(12.0, 0, 0), -PI / 2)
	monster.active = true
	monster.state = monster.State.IDLE
	hud.set_fade(0.0)
	await _shot(Vector3(21.4, 1.65, 0.9), Vector3(21.6, 1.65, 0.7),
		Vector3(17.0, 1.5, 0), Vector3(15.0, 1.6, 0), 3.8,
		"Você entra no elevador e aperta o botão. Lá fora, no corredor, algo se levanta.")
	monster.scripted_walk_to(Vector3(18.6, 0, 0), 2.6)
	_sfx("scream", -6.0)
	await _shot(Vector3(21.6, 1.65, 0.4), Vector3(21.8, 1.65, 0.2),
		Vector3(16.0, 1.7, 0), Vector3(18.6, 1.8, 0), 3.2,
		"Ele corre. As portas começam a fechar. Não olhe para trás. NÃO OLHE PARA TRÁS.")
	# portas fecham (main anima via world.open_elevator no _process da cena)
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: world.open_elevator(1.0 - v), 0.0, 1.0, 1.6)
	current_tween = tw
	if skip_requested:
		tw.set_speed_scale(60.0)
	await tw.finished
	_sfx("locker", -2.0)
	hud.set_subtitle("As portas fecham no último instante. O elevador desce.")
	await _wait(2.6)
	monster.stop()
	hud.fade(1.0, 1.4)
	await _wait(1.5)
	_end()
