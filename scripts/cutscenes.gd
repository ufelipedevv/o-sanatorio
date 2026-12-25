extends Node
## Cutscenes dirigidas por dados: cada plano mostra QUEM/O QUÊ importa
## (monstro, painel, chave, elevador, Paciente 33) de perto e iluminado,
## com legenda sincronizada e tempo de ler. História SÓ aqui, sem bilhetes.
## Para capítulo novo: adicione uma função _cena_* usando _shot/_light/_fill.
##
## _shot(from, to, look_from, look_to, dur, subtitle, opts)
##   dur é só piso (min_dur): a duração real vem do tamanho da legenda,
##   pra leitura confortável sem arrastar.
##   opts: {"fov": Vector2(de, para), "shake": amplitude,
##          "mid_at": 0..1, "mid": Callable executado nesse ponto do plano}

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
var active_tweens: Array[Tween] = []
var cine_light: SpotLight3D
var fill_light: OmniLight3D

const BASE_FOV := 58.0
const BASE_LIGHT_ENERGY := 2.7
const BASE_LIGHT_ANGLE := 50.0
const BASE_LIGHT_COLOR := Color(1.0, 0.96, 0.88)

func setup(c: Camera3D, h: Node, a: Node, m: Node, w: Node, p: Node) -> void:
	cam = c
	hud = h
	audio = a
	monster = m
	world = w
	player = p
	# cine_light é filho da câmera (main.gd); achamos pra ajustar por plano
	for child in cam.get_children():
		if child is SpotLight3D:
			cine_light = child
	# luz de preenchimento própria: modela o assunto de lado/cima,
	# sem depender só do holofote da câmera. Sem sombra = barata no celular.
	fill_light = OmniLight3D.new()
	fill_light.shadow_enabled = false
	fill_light.visible = false
	add_child(fill_light)

func _sfx(sname: String, vol := 0.0) -> void:
	if not skip_requested and audio:
		audio.play(sname, vol)

func skip() -> void:
	skip_requested = true
	if audio and audio.has_method("stop_all"):
		audio.stop_all()  # Pular corta os áudios já disparados
	# NÃO matar os tweens: quem espera o sinal finished ficaria preso.
	# Acelera TODOS (plano + portas), não só o atual.
	for tw in active_tweens:
		if tw and tw.is_valid():
			tw.set_speed_scale(60.0)

func _register(tw: Tween) -> Tween:
	active_tweens.append(tw)
	current_tween = tw
	if skip_requested:
		tw.set_speed_scale(60.0)
	return tw

## Holofote da câmera por plano: assunto longe pede mais energia/ângulo fechado.
func _light(energy: float, angle: float, color := BASE_LIGHT_COLOR) -> void:
	if cine_light:
		cine_light.light_energy = energy
		cine_light.spot_angle = angle
		cine_light.light_color = color

## Preenchimento perto do assunto (posição no mundo, fora de parede/móvel).
func _fill(pos: Vector3, energy: float, range_m: float, color: Color) -> void:
	if fill_light:
		fill_light.global_position = pos
		fill_light.light_energy = energy
		fill_light.omni_range = range_m
		fill_light.light_color = color
		fill_light.visible = playing and energy > 0.0

func _shot(from: Vector3, to: Vector3, look_from: Vector3, look_to: Vector3,
		min_dur: float, subtitle: String, opts := {}) -> void:
	var mid: Callable = opts.get("mid", Callable())
	if skip_requested:
		# estado do mundo não pode depender de assistir: executa o marco
		if mid.is_valid():
			mid.call()
		return
	# leitura ~21 caracteres/s + respiro; piso pelo movimento do plano
	var dur := clampf(maxf(subtitle.length() / 21.0 + 0.85, min_dur), 2.2, 4.8)
	var fov: Vector2 = opts.get("fov", Vector2(BASE_FOV, BASE_FOV))
	var shake: float = opts.get("shake", 0.0)
	var mid_at: float = opts.get("mid_at", 0.5)
	var mid_done := false
	hud.set_subtitle(subtitle)
	cam.fov = fov.x
	cam.global_position = from
	cam.look_at(look_from, _safe_up(from, look_from))
	var tw := create_tween()
	_register(tw)
	tw.tween_method(func(v: float) -> void:
		var e := v * v * (3.0 - 2.0 * v)  # smoothstep: câmera sem tranco
		var pos := from.lerp(to, e)
		if shake > 0.0:  # tremor contido (corrida/portas/descida)
			pos.y += sin(v * 95.0) * shake
			pos.x += cos(v * 83.0) * shake * 0.6
		cam.global_position = pos
		cam.fov = lerpf(fov.x, fov.y, e)
		var target := look_from.lerp(look_to, e)
		if cam.global_position.distance_squared_to(target) > 0.001:
			cam.look_at(target, _safe_up(cam.global_position, target))
		if not mid_done and v >= mid_at:
			mid_done = true
			if mid.is_valid():
				mid.call()
	, 0.0, 1.0, dur)
	await tw.finished
	if not mid_done and mid.is_valid():
		mid.call()

func _safe_up(from: Vector3, target: Vector3) -> Vector3:
	# olhar direto pro teto/chão: up paralelo quebra o look_at
	var dir := (target - from).normalized()
	return Vector3(0, 0, -1) if absf(dir.dot(Vector3.UP)) > 0.92 else Vector3.UP

func _wait(sec: float) -> void:
	if skip_requested:
		return
	var tw := create_tween()
	_register(tw)
	tw.tween_interval(sec)
	await tw.finished

func _begin() -> void:
	playing = true
	skip_requested = false
	active_tweens.clear()
	cam.current = true
	cam.fov = BASE_FOV
	_light(BASE_LIGHT_ENERGY, BASE_LIGHT_ANGLE)
	if fill_light:
		fill_light.visible = false
	hud.set_cinematic(true)
	hud.skip_button.visible = true
	hud.show_touch(false)
	hud.set_prompt("")

func _end() -> void:
	playing = false
	cam.fov = BASE_FOV
	_light(BASE_LIGHT_ENERGY, BASE_LIGHT_ANGLE)
	if fill_light:
		fill_light.visible = false
	hud.set_subtitle("")
	hud.set_fade(0.0)  # v0.8.3: nunca devolver o controle com fade pendente
	hud.set_cinematic(false)
	hud.skip_button.visible = false
	finished.emit()

# ------------------------------------------------------------------ cenas
func abertura() -> void:
	_begin()
	monster.set_dormant()
	monster.teleport(Vector3(-19.5, 0, 0), -PI / 2)
	hud.set_fade(1.0)
	hud.fade(0.0, 1.0)
	_light(2.3, 55.0)
	_fill(Vector3(-17.0, 2.5, -5.0), 0.7, 7.0, Color(1.0, 0.92, 0.8))
	# plano 1: acordando na cama — lençol em primeiro plano, quarto e porta
	# ao fundo (nada de olhar pro teto). Câmera "senta" devagar.
	await _shot(Vector3(-19.35, 1.02, -6.6), Vector3(-19.1, 1.45, -6.5),
		Vector3(-17.2, 0.85, -6.3), Vector3(-15.9, 1.15, -4.4), 3.2,
		"Você acorda no Quarto 101, sem lembrar como chegou aqui.",
		{"fov": Vector2(60, 57)})
	# plano 2: o quarto abandonado inteiro — as duas camas e a janela
	await _shot(Vector3(-18.55, 2.0, -3.05), Vector3(-18.2, 1.9, -3.45),
		Vector3(-14.6, 0.8, -6.5), Vector3(-15.3, 0.9, -5.9), 3.6,
		"O sanatório está abandonado há anos. Só a sua lanterna funciona.")
	# plano 3: já no corredor, olhando pro fundo dele (direção do
	# elevador) — corte limpo, sem parede tampando nem giro de 90°
	_light(2.7, 48.0)
	_fill(Vector3(-12.5, 2.7, 0), 0.8, 8.0, Color(1.0, 0.45, 0.35))
	_sfx("whisper", -8.0)
	await _shot(Vector3(-16.3, 1.6, -1.15), Vector3(-14.6, 1.6, -0.35),
		Vector3(-8.0, 1.35, 0), Vector3(-2.5, 1.3, 0), 3.4,
		"O elevador está sem energia. Você precisa de 3 fusíveis.",
		{"fov": Vector2(58, 62)})
	hud.fade(1.0, 0.45)
	await _wait(0.5)
	_end()

func apresentacao_monstro() -> void:
	_begin()
	# monstro no corredor, perto o bastante pra encher o quadro
	monster.stop()
	monster.visible = true
	monster.anim_suspended = false
	monster.teleport(Vector3(14.5, 0, 0), PI / 2)
	monster.active = true
	monster.state = monster.State.IDLE
	_light(3.3, 44.0)
	_fill(Vector3(13.1, 2.7, -1.45), 1.15, 7.0, Color(0.75, 0.85, 1.0))
	hud.set_fade(0.0)
	_sfx("sting", -2.0)
	await _shot(Vector3(10.1, 1.55, -0.85), Vector3(10.75, 1.6, -0.65),
		Vector3(14.5, 1.45, 0), Vector3(14.5, 1.62, 0), 3.6,
		"Alto demais. Magro demais. Ele ouviu a sua lanterna.",
		{"fov": Vector2(56, 51)})
	# ele avança devagar enquanto a câmera recua em arco: cresce no quadro
	# sem estourar o enquadramento nem cortar a cabeça
	monster.scripted_walk_to(Vector3(12.8, 0, 0), 0.6)
	_sfx("hum_err", -4.0)
	player.flicker_timer = 2.0
	await _shot(Vector3(10.75, 1.6, -0.65), Vector3(10.2, 1.6, 0.7),
		Vector3(14.3, 1.6, 0), Vector3(12.8, 1.7, 0), 3.4,
		"Ele caça por luz e som. Apague, agache, fique quieto.",
		{"fov": Vector2(51, 56)})
	monster.stop()
	hud.fade(1.0, 0.45)
	await _wait(0.5)
	_end()

func energia_restaurada() -> void:
	_begin()
	monster.stop()
	monster.visible = false  # main reposiciona e solta a patrulha depois
	hud.set_fade(0.0)
	_light(2.6, 50.0)
	_fill(Vector3(-18.55, 2.35, 5.0), 1.0, 5.0, Color(1.0, 0.85, 0.6))
	# plano 1: close no painel — a energia volta NO MEIO do plano,
	# junto com a legenda (antes acendia depois, sem ninguém ver)
	await _shot(Vector3(-17.2, 1.48, 3.2), Vector3(-17.7, 1.44, 3.9),
		Vector3(-19.55, 1.52, 5.0), Vector3(-19.55, 1.45, 5.0), 3.2,
		"Os 3 fusíveis encaixam. O painel volta a respirar.",
		{"fov": Vector2(56, 52), "mid_at": 0.3, "mid": func() -> void:
			world.set_power(true)
			_sfx("power", 0.0)})
	world.set_power(true)  # garantia mesmo pulando
	# plano 2: sai da Sala de Energia pro corredor já aceso, fundo a fundo
	_fill(Vector3(-10.0, 2.8, 0), 0.35, 9.0, Color(1.0, 0.95, 0.85))
	_sfx("ding", -10.0)
	await _shot(Vector3(-16.0, 1.65, 3.2), Vector3(-16.0, 1.65, 0.1),
		Vector3(-7.0, 1.4, 0), Vector3(2.0, 1.35, 0), 2.8,
		"As luzes voltaram. O elevador também.",
		{"fov": Vector2(58, 62)})
	# plano 3: mostra o próximo objetivo de verdade — a chave na Enfermaria
	# (se o jogador já pegou a chave antes, mostra as portas do elevador)
	var key_taken := false
	for it in world.interactables:
		if it.kind == "key":
			key_taken = it.taken
	_sfx("whisper", -6.0)
	if key_taken:
		_light(2.8, 48.0)
		_fill(Vector3(18.6, 2.7, 0), 0.8, 7.0, Color(1.0, 0.9, 0.75))
		await _shot(Vector3(16.6, 1.65, -0.5), Vector3(17.5, 1.62, -0.3),
			Vector3(20.0, 1.4, 0), Vector3(20.0, 1.35, 0), 3.2,
			"Você já tem a chave. O elevador fica no fim do corredor.",
			{"fov": Vector2(58, 54)})
	else:
		_light(2.5, 46.0)
		_fill(Vector3(10.0, 2.25, 6.1), 0.95, 4.5, Color(1.0, 0.88, 0.6))
		await _shot(Vector3(9.1, 1.52, 5.7), Vector3(9.55, 1.36, 6.35),
			Vector3(10.0, 1.05, 7.3), Vector3(10.0, 1.05, 7.3), 3.2,
			"Mas ele precisa da chave. Ela está na Enfermaria.",
			{"fov": Vector2(56, 52)})
	hud.fade(1.0, 0.45)
	await _wait(0.5)
	_end()

func flashback() -> void:
	_begin()
	monster.stop()
	monster.visible = true
	monster.anim_suspended = false
	# Paciente 33 em pé no fundo do Quarto 102, de frente pra porta,
	# janela gradeada atrás dele (silhueta + preenchimento frio)
	monster.teleport(Vector3(-6.6, 0, 6.15), 0.0)  # yaw 0 = encarando a porta
	monster.active = true
	monster.state = monster.State.IDLE
	hud.set_fade(1.0)
	hud.fade(0.0, 0.8)
	_light(2.5, 50.0, Color(0.82, 0.88, 1.0))
	_fill(Vector3(-6.6, 2.8, 7.35), 1.3, 6.0, Color(0.7, 0.8, 1.0))
	_sfx("whisper", -2.0)
	await _shot(Vector3(-5.15, 1.62, 2.75), Vector3(-5.35, 1.6, 3.15),
		Vector3(-6.6, 1.5, 6.15), Vector3(-6.6, 1.62, 6.15), 3.6,
		"Flashback — Quarto 102. Diziam: nunca olhem para o Paciente 33.",
		{"fov": Vector2(57, 54)})
	# ele vem em direção à porta/câmera, devagar, sem atravessar a cama
	monster.scripted_walk_to(Vector3(-6.6, 0, 4.95), 0.42)
	await _shot(Vector3(-5.35, 1.6, 3.15), Vector3(-4.95, 1.58, 3.55),
		Vector3(-6.6, 1.62, 5.9), Vector3(-6.6, 1.7, 4.95), 3.4,
		"Um enfermeiro olhou para ele — e depois virou as costas.")
	_sfx("sting", -4.0)
	# close de cabeça/ombros pro twist, sem colar na cara dele
	await _shot(Vector3(-5.45, 1.66, 3.3), Vector3(-5.72, 1.7, 3.58),
		Vector3(-6.6, 1.78, 4.95), Vector3(-6.6, 1.86, 4.95), 3.6,
		"O Paciente 33 ainda está aqui. E ele sabe que você acordou.",
		{"fov": Vector2(53, 49)})
	monster.stop()
	hud.fade(1.0, 0.5)
	await _wait(0.55)
	_end()

func final_elevador() -> void:
	_begin()
	monster.stop()
	monster.visible = true
	monster.anim_suspended = false
	monster.teleport(Vector3(14.8, 0, 0), -PI / 2)
	monster.active = true
	monster.state = monster.State.IDLE
	world.open_elevator(1.0)  # portas abertas: você acabou de entrar
	hud.set_fade(0.0)
	_light(2.5, 52.0)
	_fill(Vector3(18.7, 2.7, 0), 0.75, 8.0, Color(1.0, 0.5, 0.38))
	# plano 1: de dentro da cabine — moldura das portas abertas em volta,
	# corredor e monstro vindo ao fundo. Fica claro onde você está.
	monster.scripted_walk_to(Vector3(16.4, 0, 0), 0.38)
	await _shot(Vector3(22.45, 1.66, 0.55), Vector3(22.3, 1.64, 0.35),
		Vector3(15.5, 1.45, 0), Vector3(15.9, 1.55, 0), 3.4,
		"Você entrou e aperta o botão. No corredor, ele vem vindo.",
		{"fov": Vector2(60, 57)})
	# plano 2: ele corre e as portas fecham AO MESMO TEMPO — ele chega
	# na fresta e fica do lado de fora, não esperando na porta aberta
	monster.scripted_walk_to(Vector3(18.85, 0, 0), 2.3)
	_sfx("scream", -6.0)
	await _shot(Vector3(22.3, 1.64, 0.35), Vector3(22.05, 1.62, 0.1),
		Vector3(17.2, 1.6, 0), Vector3(19.4, 1.55, 0), 3.6,
		"Ele corre — mas as portas fecham. Ele fica do lado de fora.",
		{"fov": Vector2(57, 54), "shake": 0.01, "mid_at": 0.16,
			"mid": func() -> void: _close_doors()})
	world.open_elevator(0.0)  # garantia mesmo pulando no meio
	monster.stop()
	# plano 3: portas fechadas ocupando o quadro; câmera afunda de leve
	# e a moldura sobe na tela = elevador descendo, com tremor contido
	_light(1.7, 55.0)
	_fill(Vector3(21.6, 2.75, 0), 1.05, 4.0, Color(1.0, 0.92, 0.78))
	_sfx("ding", -12.0)
	await _shot(Vector3(22.05, 1.62, 0.1), Vector3(22.38, 1.34, 0.32),
		Vector3(20.05, 1.4, 0), Vector3(20.05, 1.62, 0), 3.6,
		"Fechou. O elevador desce... e você escapou do Paciente 33.",
		{"fov": Vector2(56, 56), "shake": 0.008})
	hud.fade(1.0, 0.6)
	await _wait(0.65)
	_end()

func caixinha_musica() -> void:
	# v0.7 (segredo opcional): a caixinha toca e a Ala Infantil conta
	# por que foi fechada. Função: recompensa de história + avisar que
	# o som chama ele (o main solta o monstro na porta depois).
	_begin()
	monster.stop()
	monster.visible = true
	monster.anim_suspended = false
	monster.teleport(Vector3(-1.0, 0, 1.1), PI)  # na porta da ala, de costas
	monster.active = true
	monster.state = monster.State.IDLE
	hud.set_fade(0.0)
	_light(2.4, 50.0, Color(0.85, 0.90, 1.0))
	_fill(Vector3(3.4, 2.5, 4.6), 0.9, 6.0, Color(0.72, 0.80, 0.95))
	_sfx("musicbox", -4.0)
	# plano 1: as caminhas vazias, desenhos na parede ao fundo
	await _shot(Vector3(-2.3, 1.55, 3.4), Vector3(-1.4, 1.5, 3.9),
		Vector3(1.6, 0.75, 6.9), Vector3(2.6, 0.8, 6.9), 3.6,
		"A Ala Infantil foi fechada numa noite só. As caminhas ficaram feitas.",
		{"fov": Vector2(58, 55)})
	# plano 2: cavalinho de balanço balançando sozinho (câmera em arco)
	await _shot(Vector3(2.2, 1.25, 3.9), Vector3(2.7, 1.2, 4.35),
		Vector3(3.6, 0.7, 5.2), Vector3(3.6, 0.75, 5.2), 3.4,
		"Diziam que o Paciente 33 cantava para as crianças dormirem.",
		{"fov": Vector2(56, 53)})
	# plano 3: ele na porta da ala, ouvindo a caixinha — vira pra câmera
	monster.scripted_walk_to(Vector3(-1.0, 0, 2.9), 0.5)
	_sfx("sting", -6.0)
	await _shot(Vector3(1.8, 1.6, 4.6), Vector3(1.35, 1.58, 4.35),
		Vector3(-1.0, 1.55, 2.2), Vector3(-1.0, 1.65, 2.9), 3.6,
		"A caixinha ainda toca a música dele. E ele ainda vem ouvir.",
		{"fov": Vector2(55, 51)})
	monster.stop()
	hud.fade(1.0, 0.45)
	await _wait(0.5)
	_end()

func _close_doors() -> void:
	if skip_requested:
		world.open_elevator(0.0)
		return
	_sfx("door", -4.0)
	var tw := create_tween()
	_register(tw)
	tw.tween_method(func(v: float) -> void:
		world.open_elevator(1.0 - v), 0.0, 1.0, 1.9)
	tw.tween_callback(func() -> void: _sfx("locker", -2.0))

# ---------------------------------------------------------------- v0.9
# CAPÍTULO 2 — O Andar de Baixo (subsolo em BX+100). Câmera de cinema:
# dolly lento, assunto iluminado, legenda curta. Pular executa marcos.
const BX := 100.0

func _bp(x: float, y: float, z: float) -> Vector3:
	return Vector3(BX + x, y, z)

func descida() -> void:
	_begin()
	monster.set_dormant()
	world.open_elevator(1.0)
	hud.set_fade(0.0)
	_light(2.2, 52.0)
	_fill(Vector3(21.6, 2.75, 0), 0.9, 4.0, Color(1.0, 0.92, 0.78))
	_sfx("ding", -8.0)
	await _shot(Vector3(22.4, 1.66, 0.4), Vector3(22.25, 1.62, 0.15),
		Vector3(19.0, 1.45, 0), Vector3(19.6, 1.4, 0), 3.2,
		"Você aperta o térreo. O elevador desce... e não para.",
		{"shake": 0.01, "mid_at": 0.15, "mid": func() -> void: _close_doors()})
	world.open_elevator(0.0)
	_light(0.7, 55.0, Color(0.8, 0.85, 1.0))
	_fill(Vector3(21.6, 2.6, 0), 0.25, 3.5, Color(0.7, 0.8, 1.0))
	_sfx("musicbox", -6.0)
	await _shot(Vector3(22.25, 1.62, 0.15), Vector3(22.45, 1.3, 0.45),
		Vector3(20.05, 1.4, 0), Vector3(20.05, 1.7, 0), 3.6,
		"A luz morre. E a caixinha de música toca sozinha.",
		{"shake": 0.02})
	hud.fade(1.0, 0.5)
	await _wait(0.6)
	# acorda no saguão do subsolo, de frente pras portas mortas
	_light(2.0, 52.0, Color(0.9, 0.85, 0.8))
	_fill(_bp(-17.0, 2.6, -5), 0.8, 7.0, Color(1.0, 0.5, 0.4))
	hud.fade(0.0, 0.9)
	_sfx("drip", -6.0)
	await _shot(_bp(-16.2, 1.05, -5), _bp(-16.6, 1.55, -5),
		_bp(-19.8, 1.3, -5), _bp(-19.8, 1.5, -5), 3.4,
		"Um andar que não existe no painel. O subsolo de tratamento.")
	await _shot(_bp(-16.6, 1.55, -5), _bp(-16.0, 1.6, -3.4),
		_bp(-14.0, 1.3, -2.0), _bp(-8.0, 1.3, 0), 3.2,
		"A única saída é a escada de serviço. Do outro lado do andar.",
		{"fov": Vector2(58, 62)})
	hud.fade(1.0, 0.45)
	await _wait(0.5)
	_end()

func primeira_aparicao() -> void:
	# tutorial da regra nova sem texto explicativo: ele passa ao fundo,
	# a lanterna pisca, ele olha pra luz — e o cantarolar para.
	_begin()
	monster.stop()
	monster.visible = true
	monster.anim_suspended = false
	monster.teleport(_bp(-1.0, 0, 0), -PI / 2)
	monster.active = true
	monster.state = monster.State.IDLE
	hud.set_fade(0.0)
	_light(2.6, 46.0)
	_fill(_bp(-6.0, 2.7, 0), 0.6, 9.0, Color(1.0, 0.45, 0.35))
	_sfx("hum", -10.0)
	monster.scripted_walk_to(_bp(4.5, 0, 0), 0.85)
	await _shot(_bp(-11.5, 1.6, -0.7), _bp(-10.8, 1.58, -0.4),
		_bp(-1.0, 1.5, 0), _bp(2.5, 1.5, 0), 3.8,
		"Ele passa ao fundo, cantarolando a música da caixinha.",
		{"fov": Vector2(56, 52), "mid_at": 0.55, "mid": func() -> void:
			player.flicker_timer = 2.5
			_sfx("click", -8.0)})
	monster.stop()
	monster.teleport(_bp(4.5, 0, 0), PI / 2)  # vira pra luz da câmera
	_sfx("hum_err", -4.0)
	await _shot(_bp(-10.8, 1.58, -0.4), _bp(-10.4, 1.56, -0.2),
		_bp(4.5, 1.6, 0), _bp(4.5, 1.7, 0), 3.6,
		"A lanterna pisca. Ele olhou pra luz. O cantarolar parou.",
		{"fov": Vector2(52, 50)})
	monster.scripted_walk_to(_bp(9.0, 0, 0), 1.1)
	_sfx("hum", -12.0)
	await _shot(_bp(-10.4, 1.56, -0.2), _bp(-10.9, 1.6, 0.5),
		_bp(5.5, 1.55, 0), _bp(8.5, 1.5, 0), 3.4,
		"Apague. Agache. Fique quieto — e ouça ele se afastar.")
	monster.stop()
	hud.fade(1.0, 0.45)
	await _wait(0.5)
	_end()

func bomba() -> void:
	_begin()
	monster.stop()
	monster.visible = false
	hud.set_fade(0.0)
	_light(2.4, 50.0, Color(0.85, 0.92, 1.0))
	_fill(_bp(4.2, 2.5, 4.2), 0.9, 6.0, Color(0.7, 0.85, 0.95))
	_sfx("pump", -4.0)
	await _shot(_bp(3.6, 1.5, 2.9), _bp(4.1, 1.42, 3.1),
		_bp(5.2, 1.15, 3.2), _bp(5.2, 1.3, 3.2), 3.2,
		"A bomba da lavanderia acorda tossindo ferrugem.",
		{"mid_at": 0.4, "mid": func() -> void:
			world.set_drained(true)
			_sfx("drain", -4.0)})
	world.set_drained(true)  # garantia mesmo pulando
	_light(2.5, 50.0)
	_fill(_bp(12.0, 2.7, 0), 0.7, 8.0, Color(1.0, 0.5, 0.4))
	await _shot(_bp(10.6, 1.6, -0.8), _bp(11.6, 1.55, -0.4),
		_bp(15.5, 0.5, 0), _bp(17.0, 0.9, -1.0), 3.6,
		"O corredor drena. O caminho pro Quarto 33 está aberto.",
		{"fov": Vector2(58, 54)})
	hud.fade(1.0, 0.45)
	await _wait(0.5)
	_end()

func flashback_tratamento() -> void:
	_begin()
	monster.stop()
	monster.visible = true
	monster.anim_suspended = false
	monster.teleport(_bp(-17.8, 0, 6.6), 0.0)
	monster.active = true
	monster.state = monster.State.IDLE
	hud.set_fade(1.0)
	hud.fade(0.0, 0.8)
	_light(2.3, 50.0, Color(0.82, 0.9, 1.0))
	_fill(_bp(-17.8, 2.8, 5.4), 1.1, 6.0, Color(0.75, 0.9, 0.85))
	_sfx("shock", -16.0)
	await _shot(_bp(-15.6, 1.6, 3.6), _bp(-16.1, 1.58, 4.1),
		_bp(-17.8, 1.1, 5.6), _bp(-17.8, 1.35, 6.2), 3.8,
		"Flashback. Aqui, o Paciente 33 era só um homem com medo.")
	_sfx("hum", -5.0)
	await _shot(_bp(-16.1, 1.58, 4.1), _bp(-16.5, 1.62, 4.6),
		_bp(-17.8, 1.6, 6.6), _bp(-17.8, 1.75, 6.6), 3.8,
		"Ele cantava a música da caixinha pra aguentar o tratamento.",
		{"fov": Vector2(56, 51)})
	_sfx("shock", -8.0)
	await _shot(_bp(-16.5, 1.62, 4.6), _bp(-16.35, 1.6, 4.35),
		_bp(-17.8, 1.75, 6.6), _bp(-18.6, 1.2, 5.2), 3.4,
		"Um dia, ele parou de cantar. E ninguém mais entrou aqui.")
	monster.stop()
	hud.fade(1.0, 0.5)
	await _wait(0.55)
	_end()

func quarto33() -> void:
	# susto em 4 tempos: silêncio, melodia, respiração atrás, corte
	_begin()
	monster.stop()
	monster.visible = false
	hud.set_fade(0.0)
	audio.set_tension(0.0)
	_light(1.9, 50.0, Color(0.92, 0.85, 0.8))
	_fill(_bp(16.8, 2.5, -5.2), 0.7, 6.0, Color(1.0, 0.65, 0.5))
	cam.global_position = _bp(15.0, 1.6, -3.4)
	cam.look_at(_bp(16.8, 0.95, -6.6), Vector3.UP)
	await _wait(1.1)  # 1: silêncio calculado
	await _shot(_bp(15.0, 1.6, -3.4), _bp(15.6, 1.55, -4.2),
		_bp(16.8, 0.95, -6.6), _bp(16.8, 1.0, -6.6), 3.2,
		"A cela dele. A cama com correias. A caixinha original.")
	_sfx("musicbox", -5.0)  # 2: melodia
	await _shot(_bp(15.6, 1.55, -4.2), _bp(16.0, 1.45, -5.0),
		_bp(16.8, 1.0, -6.6), _bp(16.8, 1.05, -6.6), 3.4,
		"Ela ainda toca. Como se ele tivesse acabado de dar corda.",
		{"fov": Vector2(56, 51)})
	_sfx("breath", -2.0)  # 3: respiração atrás
	monster.visible = true
	monster.anim_suspended = false
	monster.teleport(_bp(17.0, 0, -2.9), 0.0)
	monster.active = true
	monster.state = monster.State.IDLE
	await _shot(_bp(16.0, 1.45, -5.0), _bp(16.1, 1.5, -5.15),
		_bp(16.8, 1.05, -6.6), _bp(17.0, 1.6, -2.9), 2.6,
		"Respiração. Atrás de você.", {"shake": 0.012})
	_sfx("sting", -3.0)  # 4: corte
	hud.fade(1.0, 0.18)
	await _wait(0.45)
	hud.fade(0.0, 0.4)
	await _shot(_bp(15.2, 1.6, -4.6), _bp(15.0, 1.58, -4.3),
		_bp(17.0, 1.6, -2.9), _bp(17.0, 1.7, -2.9), 3.2,
		"Ele sabe que você entrou no quarto dele. Pegue a chave e saia.",
		{"fov": Vector2(55, 52)})
	monster.stop()
	hud.fade(1.0, 0.45)
	await _wait(0.5)
	_end()

func final_fuga() -> void:
	_begin()
	monster.stop()
	monster.visible = true
	monster.anim_suspended = false
	monster.teleport(_bp(15.4, 0, 5.0), -PI / 2)
	monster.active = true
	monster.state = monster.State.IDLE
	hud.set_fade(0.0)
	_light(2.4, 50.0)
	_fill(_bp(18.0, 3.0, 5.0), 0.9, 7.0, Color(0.8, 0.95, 0.85))
	_sfx("door", -5.0)
	await _shot(_bp(18.6, 2.5, 5.0), _bp(19.2, 2.75, 5.0),
		_bp(15.4, 1.4, 5.0), _bp(15.4, 1.6, 5.0), 3.6,
		"A chave gira. Você sobe sem olhar pra trás.")
	_sfx("hum", -7.0)
	await _shot(_bp(19.2, 2.75, 5.0), _bp(19.45, 2.9, 5.2),
		_bp(16.5, 1.2, 5.0), _bp(15.4, 1.5, 5.0), 3.6,
		"Lá embaixo, a melodia começa a subir a escada atrás de você.",
		{"fov": Vector2(56, 52)})
	hud.fade(1.0, 0.6)
	await _wait(0.65)
	_end()

func final_libertacao() -> void:
	_begin()
	monster.stop()
	monster.visible = true
	monster.anim_suspended = false
	world.show_placed_musicbox()
	monster.teleport(_bp(18.3, 0, -5.6), PI / 2)
	monster.active = true
	monster.state = monster.State.IDLE
	hud.set_fade(0.0)
	_light(2.0, 50.0, Color(0.92, 0.88, 0.82))
	_fill(_bp(16.8, 2.5, -5.4), 0.8, 6.0, Color(1.0, 0.8, 0.65))
	_sfx("musicbox", -6.0)
	await _shot(_bp(15.2, 1.55, -4.4), _bp(15.7, 1.5, -4.9),
		_bp(16.8, 1.0, -6.6), _bp(17.4, 1.3, -6.2), 3.8,
		"A caixinha toca na cama dele. Ele escuta. E não vem.")
	await _shot(_bp(18.6, 2.5, 5.0), _bp(19.2, 2.75, 5.0),
		_bp(15.5, 1.2, 5.0), _bp(19.6, 2.2, 5.0), 3.6,
		"Você sobe em silêncio. Pela primeira vez, silêncio de verdade.")
	_light(1.8, 48.0)
	await _shot(_bp(19.2, 2.75, 5.0), _bp(19.45, 2.85, 4.8),
		_bp(19.8, 2.0, 3.95), _bp(19.8, 2.0, 3.95), 3.6,
		"Na parede da escada, um nome riscado. É o seu.",
		{"fov": Vector2(54, 50)})
	hud.fade(1.0, 0.6)
	await _wait(0.65)
	_end()
