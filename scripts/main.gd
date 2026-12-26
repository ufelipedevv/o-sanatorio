extends Node3D
## O SANATÓRIO — Não Olhe Para Trás (Godot, refeito do zero).
## Gerenciador: menu, atos, objetivos, interações, jumpscare, qualidade.
## Estrutura escalável: world/player/monster/hud/cutscenes/audio separados.

const WorldScript := preload("res://scripts/world.gd")
const PlayerScript := preload("res://scripts/player.gd")
const MonsterScript := preload("res://scripts/monster.gd")
const HudScript := preload("res://scripts/hud.gd")
const AudioScript := preload("res://scripts/audio.gd")
const CutscenesScript := preload("res://scripts/cutscenes.gd")

enum Mode { MENU, CUTSCENE, PLAY, DEAD, END }
var mode: Mode = Mode.MENU
var world: Node3D
var player: CharacterBody3D
var monster: CharacterBody3D
var hud: CanvasLayer
var audio: Node
var cutscenes: Node
var menu_cam: Camera3D
var cine_cam: Camera3D
var menu_light: SpotLight3D
var cine_light: SpotLight3D
var env: WorldEnvironment

var act := 0
var chapter := 1
# capítulo 2
var pump_done := false
var has_director_key := false
var has_musicbox2 := false
var liberacao := false
var keyring_seen := false
var appearance_done := false
var flashback2_done := false
var quarto33_done := false
var drip_timer := 4.0
var fuses := 0
var fuses_inserted := 0
var has_key := false
var monster_introduced := false
var flashback_done := false
var relic_found := false  # v0.7: segredo da Ala Infantil
var ala_scare_done := false
var checkpoint := {"act": 1, "pos": Vector3(-17.5, 0.1, -5.2), "yaw": -PI / 2}
var near_item: Dictionary = {}
var hidden_locker: Dictionary = {}
var pre_hide_pos := Vector3.ZERO
var quality_mode := 0
var quality_level := 1  # degrau efetivo 1..5 (auto anda de degrau em degrau)
var fps_ema := 60.0
var quality_cooldown := 0.0
var quality_up_streak := 0
var fps_timer := 0.0
var fps_accum := 0.0
var fps_frames := 0
var elevator_open_amount := 0.0
var elevator_target := 0.0
var elevator_state := 0  # 0 parado 1 chamado/aguardando 2 aberto
var elevator_timer := 0.0
var prompt_lock := 0.0  # mensagem importante não é apagada pelo prompt do item
var menu_t := 0.0
var shot_mode := ""
var battery_respawn_timer := 0.0
var volume_pct := 100.0
var portrait_paused := false
const SAVE_PATH := "user://sanatorio_save.json"
const SETTINGS_PATH := "user://sanatorio_settings.cfg"

func _ready() -> void:
	randomize()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shot_mode = arg.trim_prefix("--shot=")
	_build_environment()
	audio = AudioScript.new()
	add_child(audio)
	world = WorldScript.new()
	add_child(world)
	player = PlayerScript.new()
	player.position = checkpoint.pos
	add_child(player)
	player.set_view(checkpoint.yaw, 0.0)
	monster = MonsterScript.new()
	monster.position = Vector3(15.5, 0, 0)
	add_child(monster)
	monster.setup(world, player, audio)
	monster.caught_player.connect(_on_caught)
	player.stepped.connect(func(running: bool) -> void:
		if _in_flood_water():
			# água denuncia: passo molhado alto chama ele (risco da travessia)
			audio.play("splash", -8.0)
			monster.hear_noise(player.global_position, 1.0)
		else:
			audio.play("step_run" if running else "step", -14.0 if running else -20.0))
	player.noise_made.connect(func(level: float) -> void:
		monster.hear_noise(player.global_position, level))
	menu_cam = Camera3D.new()
	menu_light = SpotLight3D.new()
	menu_light.spot_range = 22.0
	menu_light.spot_angle = 40.0
	menu_light.light_energy = 2.4
	menu_light.light_color = Color(0.9, 0.92, 1.0)
	menu_cam.add_child(menu_light)
	menu_cam.fov = 62.0
	add_child(menu_cam)
	cine_cam = Camera3D.new()
	cine_light = SpotLight3D.new()
	cine_light.spot_range = 22.0
	cine_light.spot_angle = 50.0
	cine_light.light_energy = 2.7
	cine_light.light_color = Color(1.0, 0.96, 0.88)
	cine_cam.add_child(cine_light)
	cine_cam.fov = 58.0
	cine_light.visible = false  # só acende em cutscene, nunca no menu
	add_child(cine_cam)
	hud = HudScript.new()
	add_child(hud)
	hud.player_ref = player
	hud.play_pressed.connect(_start_game)
	hud.chapter2_pressed.connect(_start_chapter2)
	hud.continue_pressed.connect(_respawn)
	hud.skip_pressed.connect(func() -> void: cutscenes.skip())
	hud.quality_changed.connect(func(q: int) -> void:
		_set_quality_mode(q)
		_save_settings())
	hud.interact_pressed.connect(_try_interact)
	hud.pause_changed.connect(func(paused: bool) -> void:
		get_tree().paused = paused and mode == Mode.PLAY
		if not paused and mode == Mode.PLAY and not DisplayServer.is_touchscreen_available():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED)
	hud.continue_save_pressed.connect(_continue_saved_game)
	hud.restart_pressed.connect(func() -> void:
		hud.set_pause(false)
		_start_game())
	hud.menu_pressed.connect(_return_to_menu)
	hud.volume_changed.connect(func(pct: float) -> void:
		volume_pct = pct
		audio.set_volume_percent(pct)
		_save_settings())
	hud.ui_click.connect(func() -> void: audio.play("ui", -12.0))
	hud.flashlight_pressed.connect(func() -> void:
		if mode == Mode.PLAY:
			player.toggle_flashlight()
			audio.play("click", -10.0))
	cutscenes = CutscenesScript.new()
	add_child(cutscenes)
	cutscenes.setup(cine_cam, hud, audio, monster, world, player)
	_apply_quality(3 if DisplayServer.is_touchscreen_available() else 1)
	_load_settings()
	hud.set_continue_available(_has_save())
	hud.show_menu(true)
	audio.set_music_mode("menu")
	hud.set_game_visible(false)
	hud.set_fade(0.0)
	monster.teleport(Vector3(12.0, 0, 0), PI / 2)
	monster.active = true
	monster.state = monster.State.IDLE
	monster.anim_suspended = true  # menu manda na respiração dele
	# v0.6: em pé, o shell mostra "vire o celular" e o jogo pausa sem
	# perder estado; deitado, despausa sozinho (se não estiver no menu
	# de pausa). Timer ALWAYS pra continuar checando com a árvore pausada.
	var portrait_timer := Timer.new()
	portrait_timer.wait_time = 0.25
	portrait_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	portrait_timer.timeout.connect(_check_portrait_pause)
	add_child(portrait_timer)
	portrait_timer.start()
	if shot_mode != "":
		_run_shot_mode()

func _build_environment() -> void:
	env = WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.008, 0.008, 0.012)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# v0.8.3 anti-bloco: ambiente quente e dessaturado + névoa um pouco
	# mais presente — profundidade e gradiente em vez de cor chapada
	e.ambient_light_color = Color(0.36, 0.35, 0.33)
	e.ambient_light_energy = 0.34  # brilho mínimo jogável no aparelho
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 0.94
	e.adjustment_enabled = true
	e.adjustment_saturation = 0.82
	e.adjustment_contrast = 1.06
	e.fog_enabled = true
	e.fog_light_color = Color(0.025, 0.025, 0.028)
	e.fog_density = 0.034
	e.glow_enabled = false
	env.environment = e
	add_child(env)


func _apply_chapter_env() -> void:
	# subsolo: escuro de verdade, mas nunca tela preta (ambiente mínimo
	# + emergência vermelha + fill fraco do jogador)
	var e := env.environment
	if chapter == 2:
		e.ambient_light_energy = 0.15
		e.ambient_light_color = Color(0.30, 0.33, 0.38)
		e.fog_density = 0.045
	else:
		e.ambient_light_energy = 0.34
		e.ambient_light_color = Color(0.36, 0.35, 0.33)
		e.fog_density = 0.034

func _in_flood_water() -> bool:
	if chapter != 2 or world.drained:
		return false
	var p := player.global_position
	return p.x > 110.5 and absf(p.z) < 2.0

func _check_portrait_pause() -> void:
	if not OS.has_feature("web"):
		return
	var portrait := int(JavaScriptBridge.eval(
		"window.__sanatorioPortrait ? 1 : 0")) == 1
	if portrait and mode in [Mode.PLAY, Mode.CUTSCENE] and not get_tree().paused:
		portrait_paused = true
		get_tree().paused = true
	elif not portrait and portrait_paused:
		portrait_paused = false
		if not hud.pause_panel.visible:
			get_tree().paused = false

# ---------------------------------------------------------------- fluxo
func _reset_cap2_flags() -> void:
	pump_done = false
	has_director_key = false
	has_musicbox2 = false
	liberacao = false
	keyring_seen = false
	appearance_done = false
	flashback2_done = false
	quarto33_done = false
	world.set_drained(false)

func _start_game() -> void:
	get_tree().paused = false
	chapter = 1
	_apply_chapter_env()
	_reset_cap2_flags()
	checkpoint = {"act": 1, "pos": Vector3(-17.5, 0.1, -5.2), "yaw": -PI / 2}
	for k in 3:
		var slot := world.get_node_or_null("FuseSlot%d" % k)
		if slot:
			slot.mesh.material = world.mats.dark
	act = 0
	fuses = 0
	fuses_inserted = 0
	has_key = false
	monster_introduced = false
	flashback_done = false
	relic_found = false
	ala_scare_done = false
	world.set_power(false)
	world.open_elevator(0.0)
	elevator_open_amount = 0.0
	elevator_target = 0.0
	elevator_state = 0
	elevator_timer = 0.0
	prompt_lock = 0.0
	for it in world.interactables:
		it.taken = false
		if it.node:
			it.node.visible = true
	player.battery = 100.0
	player.flashlight_on = true
	player.hidden = false
	player.has_hide_center = false
	monster.grace_timer = 0.0
	monster.set_dormant()  # não caça/captura antes da apresentação
	hud.set_locker_view(false)
	player.position = checkpoint.pos
	player.set_view(checkpoint.yaw, 0.0)
	hud.show_menu(false)
	hud.end_panel.visible = false
	hud.set_game_visible(false)
	audio.play("click", -6.0)
	_clear_save()  # jogo novo apaga o save anterior
	_play_cutscene("abertura", func() -> void:
		act = 1
		hud.show_act_card("ATO 1\nO Despertar")
		_update_objective()
		_save_game()
		_enter_play()
		# Ato 1 sem monstro caçando: ele só aparece na apresentação
		# (3º fusível). Até lá, dormante/oculto.
		monster.set_dormant()
		monster.teleport(Vector3(14.5, 0, 0), PI / 2))

func _start_chapter2() -> void:
	# direto pelo menu (teste do Felipe sem zerar o cap.1 de novo)
	get_tree().paused = false
	chapter = 2
	act = 0
	fuses = 3
	fuses_inserted = 3
	has_key = true
	monster_introduced = false
	flashback_done = true
	ala_scare_done = true
	_reset_cap2_flags()
	world.set_power(true)
	world.open_elevator(0.0)
	elevator_state = 0
	elevator_open_amount = 0.0
	elevator_target = 0.0
	for it in world.interactables:
		it.taken = it.kind in ["fuse", "key", "elevator"]
		if it.node:
			it.node.visible = not it.taken
	player.battery = 100.0
	player.flashlight_on = true
	player.hidden = false
	monster.set_dormant()
	hud.show_menu(false)
	hud.end_panel.visible = false
	hud.set_game_visible(false)
	_clear_save()
	_apply_chapter_env()
	_play_cutscene("descida", _enter_basement)

func _enter_basement() -> void:
	chapter = 2
	act = 1
	_apply_chapter_env()
	checkpoint = {"act": 1, "pos": Vector3(83.5, 0.1, -4.4), "yaw": PI}
	player.global_position = checkpoint.pos
	player.set_view(checkpoint.yaw, 0.0)
	player.battery = maxf(player.battery, 70.0)
	player.flashlight_on = true
	monster.set_dormant()
	monster.teleport(Vector3(112, 0, 0), PI / 2)
	hud.show_act_card("CAPÍTULO 2\nO Andar de Baixo")
	_update_objective()
	_save_game()
	_enter_play()

func _finish_chapter2() -> void:
	_clear_save()
	mode = Mode.END
	player.active = false
	hud.show_touch(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var lib := liberacao
	_play_cutscene("final_libertacao" if lib else "final_fuga", func() -> void:
		mode = Mode.END
		hud.set_end_text("VOCÊ SUBIU",
			"Final libertação — ele ficou com a música.\nCapítulo 2 concluído." if lib
			else "Final fuga — a melodia vem atrás.\nCapítulo 2 concluído.")
		hud.end_panel.visible = true
		hud.set_fade(0.0))

func _play_cutscene(name: String, after: Callable) -> void:
	mode = Mode.CUTSCENE
	monster.anim_suspended = false
	player.active = false
	cine_light.visible = true
	menu_light.visible = false
	hud.set_game_visible(false)
	hud.set_prompt("")
	hud.show_touch(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	cutscenes.call(name)
	await cutscenes.finished
	hud.set_fade(0.0)
	after.call()

func _enter_play() -> void:
	mode = Mode.PLAY
	audio.set_music_mode("game")
	monster.anim_suspended = false
	hud.set_game_visible(true)
	menu_light.visible = false
	cine_light.visible = false
	player.active = true
	player.camera.current = true
	hud.show_touch(DisplayServer.is_touchscreen_available())
	if not DisplayServer.is_touchscreen_available():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _update_objective() -> void:
	if chapter == 2:
		match act:
			1:
				hud.set_objective("Chave do diretor: Tratamento",
					Vector3(86.8, 1.0, 7.3))
			2:
				hud.set_objective("Religar a bomba: Lavanderia",
					Vector3(105.2, 1.2, 3.2))
			3:
				hud.set_objective("Quarto 33: pegar a chave",
					Vector3(115.2, 0.9, -7.5))
			4:
				hud.set_objective("Escada — ou a caixinha na cama",
					Vector3(118.9, 2.0, 5.0))
		hud.set_items("%s%s%s" % [
			"Chave do diretor" if has_director_key else "Sem chave",
			" · Caixinha" if has_musicbox2 or liberacao else "",
			" · Bomba ligada" if pump_done else ""])
		return
	match act:
		1:
			hud.set_objective("Achar fusíveis (%d/3)" % fuses, _next_fuse_pos())
		2:
			if fuses_inserted < 3:
				hud.set_objective("Religar o painel",
					Vector3(-19.3, 1.4, 5))
			elif not has_key:
				hud.set_objective("Chave: Enfermaria", Vector3(10, 1, 7.3))
			else:
				hud.set_objective("Elevador: fim do corredor", Vector3(19.6, 1.3, 0))
		3:
			hud.set_objective("Entrar no elevador", Vector3(21.6, 1.2, 0))
	hud.set_items("Fusíveis %d/3%s%s" % [fuses,
		" · Chave" if has_key else "",
		" · Caixinha" if relic_found else ""])

func _next_fuse_pos() -> Vector3:
	for it in world.interactables:
		if it.kind == "fuse" and not it.taken:
			return it.pos
	return Vector3(-19.3, 1.4, 5)

# ---------------------------------------------------------------- interação
func _nearest_interactable() -> Dictionary:
	var best: Dictionary = {}
	var bd := 3.4
	for it in world.interactables:
		if it.taken:
			continue
		# elevador: área generosa pro toque (botão fica na lateral da porta)
		var radius := 3.4 if it.kind == "elevator" else 2.3
		var d: float = player.global_position.distance_to(it.pos)
		if d < bd and d < radius:
			# precisa estar mais ou menos olhando (elevador dispensa:
			# quem chega olhando pra porta não mira no botão lateral)
			var to: Vector3 = (it.pos - player.eye_pos()).normalized()
			if (player.look_dir().dot(to) > 0.25 or d < 1.1 or it.kind == "elevator") and _has_line_of_sight(it.pos, d):
				bd = d
				best = it
	return best

func _has_line_of_sight(target: Vector3, dist: float) -> bool:
	# nada de interagir/esconder através da parede: raycast olho->alvo;
	# tolerância de 0,55m porque o alvo (centro do armário/painel) fica
	# um pouco atrás da própria superfície dele
	var eye: Vector3 = player.eye_pos()
	var query := PhysicsRayQueryParameters3D.create(eye, target)
	query.exclude = [player.get_rid(), monster.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	return eye.distance_to(hit.position) >= dist - 0.55

func _msg(text: String, lock := 2.8) -> void:
	# mensagem com prioridade: o prompt do item próximo NÃO apaga
	# (era o bug do elevador: "Chamar o elevador" reescrito a cada
	# frame escondia "sem energia"/"precisa da chave"/"abriu, entre!")
	prompt_lock = lock
	hud.set_prompt(text)

func _try_interact() -> void:
	if mode != Mode.PLAY:
		return
	if player.hidden:
		_exit_locker()
		return
	if near_item.is_empty():
		return
	var it := near_item
	match it.kind:
		"fuse":
			it.taken = true
			it.node.visible = false
			fuses += 1
			audio.play("pickup", -4.0)
			_save_game()
			_msg("Fusível (%d/3)" % fuses)
			if fuses >= 3 and act == 1:
				act = 2
				checkpoint = {"act": 2, "pos": player.global_position, "yaw": player.yaw}
				monster_introduced = true
				_save_game()
				hud.show_act_card("ATO 2\nA Energia")
				_play_cutscene("apresentacao_monstro", func() -> void:
					monster.teleport(Vector3(14.5, 0, 0), PI / 2)
					monster.start_patrol()
					_update_objective()
					_enter_play())
				return
			_update_objective()
		"battery":
			it.taken = true
			it.node.visible = false
			player.battery = minf(100.0, player.battery + 55.0)
			audio.play("pickup", -8.0)
			_msg("Pilha nova.")
		"key":
			it.taken = true
			it.node.visible = false
			has_key = true
			# checkpoint ao pegar a chave: morrer/fechar não perde a chave
			checkpoint = {"act": 2, "pos": Vector3(10.0, 0.1, 5.6), "yaw": PI}
			audio.play("key", -4.0)
			_save_game()
			_msg("Chave do elevador.")
			if not flashback_done:
				flashback_done = true
				_play_cutscene("flashback", func() -> void:
					monster.teleport(Vector3(-10.0, 0, 0), -PI / 2)
					monster.start_patrol()
					_update_objective()
					_enter_play())
				return
			_update_objective()
		"panel":
			if fuses_inserted >= 3:
				_msg("Painel ligado.")
			elif fuses <= fuses_inserted:
				_msg("Faltam fusíveis (%d/3)." % fuses)
				audio.play("click", -6.0)
			else:
				fuses_inserted = fuses
				audio.play("fuse_in", -2.0)
				for k in fuses_inserted:
					var slot := world.get_node_or_null("FuseSlot%d" % k)
					if slot:
						slot.mesh.material = world.mats.fuse_glow
				if fuses_inserted >= 3:
					_play_cutscene("energia_restaurada", func() -> void:
						checkpoint = {"act": 2, "pos": Vector3(-16, 0.1, 3.6), "yaw": PI}
						_save_game()
						monster.teleport(Vector3(6.0, 0, 0), PI / 2)
						monster.start_patrol()
						_update_objective()
						_enter_play())
					return
				_msg("Fusível encaixado (%d/3)" % fuses_inserted)
				_update_objective()
		"relic":
			# segredo opcional da Ala Infantil: cutscene extra + pilha
			# cheia, mas a música chama o monstro pra porta da ala
			it.taken = true
			it.node.visible = false
			relic_found = true
			player.battery = 100.0
			audio.play("musicbox", -2.0)
			_save_game()
			_play_cutscene("caixinha_musica", func() -> void:
				if monster_introduced:
					# v0.8.3: nasce AO LADO da porta, não nela — a saída
					# da ala nunca fica bloqueada (bug do Felipe preso).
					# Graça curta pra ele conseguir sair antes da caça.
					monster.teleport(Vector3(2.6, 0, 0.4), PI / 2)
					monster.start_patrol()
					monster.grace_timer = 2.5
					monster.hear_noise(player.global_position, 1.0)
				else:
					monster.set_dormant()
				_msg("A música chamou ele.")
				_update_objective()
				_enter_play())
			return
		"keyring":
			it.taken = true
			it.node.visible = false
			keyring_seen = true
			act = 2
			checkpoint = {"act": 2, "pos": Vector3(84.5, 0.1, 4.2), "yaw": PI}
			audio.play("key", -6.0)
			_save_game()
			_msg("Chaveiro vazio. A chave foi levada pro Quarto 33.", 4.0)
			_update_objective()
		"pump":
			if pump_done:
				_msg("A bomba já está ligada.")
			else:
				pump_done = true
				act = 3
				checkpoint = {"act": 3, "pos": Vector3(101.5, 0.1, 3.6), "yaw": 0.0}
				_save_game()
				_play_cutscene("bomba", func() -> void:
					world.set_drained(true)
					monster.teleport(Vector3(94, 0, 0), -PI / 2)
					monster.start_patrol()
					monster.grace_timer = 2.0
					_msg("Corredor drenado. Quarto 33, no fundo leste.", 3.5)
					_update_objective()
					_enter_play())
				return
		"musicbox2":
			it.taken = true
			it.node.visible = false
			has_musicbox2 = true
			audio.play("musicbox", -6.0)
			_save_game()
			_msg("A caixinha original dele.", 3.0)
			_update_objective()
		"director_key":
			it.taken = true
			it.node.visible = false
			has_director_key = true
			act = 4
			checkpoint = {"act": 4, "pos": Vector3(117, 0.1, -3.6), "yaw": 0.0}
			audio.play("key", -4.0)
			_save_game()
			_msg("Chave do diretor. A escada abre — ou devolva a música.", 4.0)
			_update_objective()
		"bed33":
			if liberacao:
				_msg("A caixinha toca pra ele.")
			elif has_musicbox2:
				has_musicbox2 = false
				liberacao = true
				world.show_placed_musicbox()
				audio.play("musicbox", -4.0)
				_save_game()
				_msg("Você deixa a caixinha tocando na cama dele.", 3.5)
				_update_objective()
			else:
				_msg("Cama com correias. Riscos na parede.")
		"stairs":
			if not has_director_key:
				_msg("Portão trancado. Chave do diretor.")
				audio.play("click", -6.0)
			else:
				_finish_chapter2()
		"locker":
			_enter_locker(it)
		"elevator":
			if elevator_state == 1:
				_msg("Aguarde…", 1.2)
			elif elevator_state == 2:
				_msg("Entre no elevador.", 1.5)
			elif not world.power_on:
				_msg("Sem energia.")
				audio.play("click", -6.0)
			elif not has_key:
				_msg("Trancado. Sem chave.")
				audio.play("click", -6.0)
			else:
				act = 3
				checkpoint = {"act": 3, "pos": Vector3(18.4, 0.1, 0), "yaw": -PI / 2}
				elevator_state = 1
				elevator_timer = 1.4
				_save_game()
				audio.play("click", -4.0)
				_msg("Aguarde…", 1.6)
				_update_objective()

func _enter_locker(it: Dictionary) -> void:
	player.hidden = true
	hidden_locker = it
	pre_hide_pos = player.global_position
	# câmera dentro do armário, perto da porta, olhando pra fora pelas
	# frestas (overlay no HUD). Frente do armário = +Z local girado.
	var rot_y: float = it.get("rot_y", 0.0)
	var front := Basis(Vector3.UP, rot_y) * Vector3(0, 0, 1)
	var base_pos: Vector3 = it.get("base", it.pos - Vector3(0, 1.0, 0))
	player.global_position = base_pos + front * 0.10
	player.hide_center_yaw = atan2(-front.x, -front.z)
	player.has_hide_center = true
	player.set_view(player.hide_center_yaw, 0.0)
	hud.set_locker_view(true)
	audio.play("locker", -6.0)
	_msg("Escondido. Mão/E: sair.")

func _exit_locker() -> void:
	player.hidden = false
	player.has_hide_center = false
	player.global_position = pre_hide_pos
	hud.set_locker_view(false)
	monster.grace_timer = 1.2  # 1s+ de graça: sem captura instantânea ao sair
	audio.play("locker", -8.0)
	_msg("")

func _on_caught() -> void:
	if mode != Mode.PLAY:
		return
	mode = Mode.DEAD
	player.active = false
	player.hidden = false
	hud.set_locker_view(false)
	hud.set_prompt("")
	hud.set_game_visible(false)
	hud.show_touch(false)
	hud.set_danger(1.0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# JUMPSCARE CRU (pedido do Felipe: o antigo, aproximação suave, não
	# dava medo). Agora é corte seco: 0,14s de preto e SILÊNCIO (música/
	# tensão/coração/ambiente cortam, lanterna morre), e o rosto JÁ está
	# na cara — perto, torto, preenchendo a tela — com grito distorcido
	# seco, câmera sacudindo em degraus (~12fps) e lanterna piscando/
	# morrendo. Sem ease, sem aproximação: total ~1,05s e corta pro preto.
	var eye: Vector3 = player.eye_pos()
	var look: Vector3 = player.look_dir()
	look.y = 0.0
	look = look.normalized() if look.length() > 0.01 else Vector3(0, 0, -1)
	# rosto a ~0,36m do olho, um pouco acima do centro (ele é mais alto)
	var face_pos: Vector3 = eye + look * 0.58 - Vector3(0, 1.98, 0)
	monster.state = monster.State.JUMPSCARE
	monster.anim_suspended = true  # tremor do jumpscare não é sobrescrito
	monster.model_root.position = Vector3.ZERO
	monster.model_root.rotation = Vector3.ZERO
	monster.model_root.scale = Vector3.ONE
	monster.visible = false  # some no corte: volta já na cara
	hud.set_fade(1.0)  # preto instantâneo, sem fade suave
	player.flashlight_on = false  # a lanterna morre no corte
	player.spot.light_energy = 0.0
	player.fill.light_energy = 0.0
	audio.jumpscare_cut()
	audio.set_heart_rate(-1.0)
	var base_fov: float = player.camera.fov
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)  # morte completa mesmo pausado/em pé
	tw.tween_interval(0.14)  # o silêncio curtíssimo que faz o susto
	tw.tween_callback(func() -> void:
		monster.teleport(face_pos, atan2(-(eye.x - face_pos.x), -(eye.z - face_pos.z)))
		monster.visible = true
		hud.set_fade(0.0)
		player.flashlight_on = true  # volta piscando, não firme
		player.spot.light_energy = 4.5
		player.fill.light_energy = 0.9
		player.camera.fov = base_fov - 14.0  # punch-in seco, rosto gigante
		audio.play("jumpscare", 3.0))
	# sacudida VIOLENTA e quantizada: cada degrau (~1/12s) sorteia uma
	# posição/ângulo e SEGURA — nada de interpolação suave entre eles
	var shake := {"v": 0.0}
	tw.tween_method(func(v: float) -> void:
		var step := int(floor(v * 0.9 * 12.0))
		var r1 := fposmod(sin(float(step) * 127.1) * 43758.5453, 1.0) - 0.5
		var r2 := fposmod(sin(float(step) * 311.7) * 12543.123, 1.0) - 0.5
		var r3 := fposmod(sin(float(step) * 74.7) * 24634.634, 1.0) - 0.5
		var decay := 1.0 - v * 0.35  # continua feio até o corte
		# ele avança em trancos, cada degrau mais perto da cara
		var dist := lerpf(0.58, 0.46, float(step) / 10.0)
		var pos: Vector3 = eye + look * dist - Vector3(0, 1.98, 0)
		pos += Vector3(-look.z, 0, look.x) * r1 * 0.05
		monster.global_position = pos
		var d: Vector3 = eye - monster.global_position
		monster.facing_yaw = atan2(-d.x, -d.z)
		monster.rotation.y = monster.facing_yaw
		# corpo tremendo em degraus; o tilt GRANDE da cabeça é no osso
		# (monster.gd) — aqui girar muito jogaria o rosto pra fora do
		# quadro, porque o pivô do model_root fica nos pés
		monster.model_root.position = Vector3(r1 * 0.04, r2 * 0.03, 0)
		monster.model_root.rotation = Vector3(0.07 + r2 * 0.07, r3 * 0.10, 0.13 + r1 * 0.09)
		# câmera: offsets não são sobrescritos pelo bob do player
		player.camera.h_offset = r2 * 0.09 * decay
		player.camera.v_offset = r3 * 0.09 * decay
		player.head.rotation.z = r1 * 0.16 * decay
		player.camera.fov = base_fov - 14.0 + r3 * 6.0
		# lanterna piscando e morrendo: clarão, quase nada, clarão menor…
		var flick: float = [4.5, 0.7, 4.0, 1.8, 4.5, 0.4, 3.4, 1.3, 2.8, 0.3, 1.8][mini(step, 10)]
		player.spot.light_energy = flick
		player.fill.light_energy = flick * 0.14
	, 0.0, 1.0, 0.9)
	tw.tween_callback(func() -> void:
		# corte seco pro preto e painel de morte (fluxo de sempre)
		hud.set_fade(1.0)
		hud.set_danger(0.0)
		player.camera.h_offset = 0.0
		player.camera.v_offset = 0.0
		player.head.rotation.z = 0.0
		player.camera.fov = base_fov
		player.flashlight_on = false
		player.spot.light_energy = 0.0
		player.fill.light_energy = 0.0
		monster.model_root.position = Vector3.ZERO
		monster.model_root.rotation = Vector3.ZERO
		audio.jumpscare_restore()
		hud.death_panel.visible = true)

func _respawn() -> void:
	get_tree().paused = false
	portrait_paused = false
	hud.set_pause(false)
	hud.death_panel.visible = false
	player.hidden = false
	player.has_hide_center = false
	hud.set_locker_view(false)
	player.global_position = checkpoint.pos
	player.set_view(checkpoint.yaw, 0.0)
	player.battery = maxf(player.battery, 60.0)
	player.flashlight_on = true
	monster.grace_timer = 1.0
	monster.model_root.position = Vector3.ZERO
	monster.model_root.rotation = Vector3.ZERO
	if chapter == 2:
		if appearance_done:
			monster.teleport(Vector3(94.0, 0, 0), -PI / 2)
			monster.start_patrol()
			monster.grace_timer = 2.0
		else:
			monster.set_dormant()
	elif monster_introduced:
		monster.teleport(Vector3(14.0, 0, 0), PI / 2)
		monster.start_patrol()
	else:
		monster.set_dormant()
	hud.set_fade(0.0)
	_update_objective()
	_enter_play()

func _win() -> void:
	# fugiu pelo elevador... e ele erra o andar: capítulo 2
	_reset_cap2_flags()
	chapter = 2
	_apply_chapter_env()
	mode = Mode.CUTSCENE
	player.active = false
	hud.show_touch(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_play_cutscene("descida", _enter_basement)

# ---------------------------------------------------------------- menu/save
func _return_to_menu() -> void:
	if mode == Mode.PLAY:
		_save_game()
	get_tree().paused = false
	hud.pause_panel.visible = false
	mode = Mode.MENU
	audio.set_music_mode("menu")
	audio.set_tension(0.0)
	player.active = false
	player.hidden = false
	hud.set_locker_view(false)
	hud.death_panel.visible = false
	hud.end_panel.visible = false
	hud.set_fade(0.0)
	hud.set_game_visible(false)
	hud.show_touch(false)
	hud.set_prompt("")
	hud.set_danger(0.0)
	audio.set_heart_rate(-1.0)
	chapter = 1
	_apply_chapter_env()
	world.set_power(false)
	world.open_elevator(0.0)
	elevator_open_amount = 0.0
	elevator_target = 0.0
	elevator_state = 0
	elevator_timer = 0.0
	prompt_lock = 0.0
	cine_light.visible = false
	menu_light.visible = true
	monster.stop()
	monster.visible = true
	monster.anim_suspended = true
	monster.model_root.position = Vector3.ZERO
	monster.model_root.rotation = Vector3.ZERO
	monster.teleport(Vector3(12.0, 0, 0), PI / 2)
	hud.set_continue_available(_has_save())
	hud.show_menu(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _save_game() -> void:
	if act <= 0 and fuses == 0 and not has_key and chapter == 1:
		return  # menu inicial sem jogo: não cria save vazio
	var taken: Array = []
	for it in world.interactables:
		if it.taken and it.kind in ["fuse", "key", "relic", "keyring",
				"director_key", "musicbox2"]:
			taken.append(it.id)
	var data := {
		"version": 2, "chapter": chapter, "act": act, "fuses": fuses,
		"pump_done": pump_done, "has_director_key": has_director_key,
		"has_musicbox2": has_musicbox2, "liberacao": liberacao,
		"keyring_seen": keyring_seen, "appearance_done": appearance_done,
		"flashback2_done": flashback2_done, "quarto33_done": quarto33_done,
		"fuses_inserted": fuses_inserted, "has_key": has_key,
		"monster_introduced": monster_introduced,
		"flashback_done": flashback_done, "relic_found": relic_found,
		"power_on": world.power_on, "battery": player.battery,
		"taken": taken,
		"checkpoint": {"act": checkpoint.act,
			"pos": [checkpoint.pos.x, checkpoint.pos.y, checkpoint.pos.z],
			"yaw": checkpoint.yaw},
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))
		f.close()
	if hud:
		hud.set_continue_available(true)

func _has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)

func _clear_save() -> void:
	if _has_save():
		DirAccess.remove_absolute(SAVE_PATH)
	if hud:
		hud.set_continue_available(false)

func _continue_saved_game() -> void:
	if not _has_save():
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	var data: Dictionary = parsed
	get_tree().paused = false
	hud.pause_panel.visible = false
	hud.show_menu(false)
	hud.death_panel.visible = false
	hud.end_panel.visible = false
	chapter = int(data.get("chapter", 1))
	act = int(data.get("act", 1))
	pump_done = bool(data.get("pump_done", false))
	has_director_key = bool(data.get("has_director_key", false))
	has_musicbox2 = bool(data.get("has_musicbox2", false))
	liberacao = bool(data.get("liberacao", false))
	keyring_seen = bool(data.get("keyring_seen", false))
	appearance_done = bool(data.get("appearance_done", false))
	flashback2_done = bool(data.get("flashback2_done", false))
	quarto33_done = bool(data.get("quarto33_done", false))
	_apply_chapter_env()
	world.set_drained(pump_done)
	if liberacao:
		world.show_placed_musicbox()
	fuses = int(data.get("fuses", 0))
	fuses_inserted = int(data.get("fuses_inserted", 0))
	has_key = bool(data.get("has_key", false))
	monster_introduced = bool(data.get("monster_introduced", false))
	flashback_done = bool(data.get("flashback_done", false))
	relic_found = bool(data.get("relic_found", false))
	player.battery = clampf(float(data.get("battery", 100.0)), 25.0, 100.0)
	player.flashlight_on = true
	player.hidden = false
	player.has_hide_center = false
	hud.set_locker_view(false)
	var taken: Array = data.get("taken", [])
	for it in world.interactables:
		it.taken = taken.has(it.id)
		if it.node:
			it.node.visible = not it.taken
	for k in 3:
		var slot := world.get_node_or_null("FuseSlot%d" % k)
		if slot:
			slot.mesh.material = world.mats.fuse_glow if k < fuses_inserted else world.mats.dark
	# painel completo = energia ligada, mesmo se fechou durante a cutscene
	world.set_power(bool(data.get("power_on", false)) or fuses_inserted >= 3)
	if act >= 2 and fuses >= 3:
		monster_introduced = true
	elevator_target = 1.0 if act >= 3 else 0.0
	elevator_open_amount = elevator_target
	elevator_state = 2 if act >= 3 else 0
	if act >= 3:
		for it in world.interactables:
			if it.kind == "elevator":
				it.taken = true
	world.open_elevator(elevator_open_amount)
	var cp: Dictionary = data.get("checkpoint", {})
	var pos_arr: Array = cp.get("pos", [-17.5, 0.1, -5.2])
	checkpoint = {"act": int(cp.get("act", act)),
		"pos": Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2])),
		"yaw": float(cp.get("yaw", -PI / 2))}
	player.global_position = checkpoint.pos
	player.set_view(checkpoint.yaw, 0.0)
	monster.model_root.position = Vector3.ZERO
	monster.model_root.rotation = Vector3.ZERO
	if chapter == 2:
		if appearance_done:
			monster.teleport(Vector3(94.0, 0, 0), -PI / 2)
			monster.start_patrol()
			monster.grace_timer = 2.0
		else:
			monster.set_dormant()
			monster.teleport(Vector3(112, 0, 0), PI / 2)
	elif monster_introduced:
		monster.teleport(Vector3(14.0, 0, 0), PI / 2)
		monster.start_patrol()
	else:
		monster.set_dormant()
	hud.set_fade(0.0)
	_update_objective()
	_enter_play()

func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("prefs", "quality", quality_mode)
	cfg.set_value("prefs", "volume", volume_pct)
	cfg.save(SETTINGS_PATH)

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	volume_pct = clampf(float(cfg.get_value("prefs", "volume", 100.0)), 0.0, 100.0)
	audio.set_volume_percent(volume_pct)
	hud.set_volume_ui(volume_pct)
	var q := clampi(int(cfg.get_value("prefs", "quality", 0)), 0, 3)
	hud.set_quality_ui(q)
	_set_quality_mode(q)

# ---------------------------------------------------------------- qualidade
func _set_quality_mode(q: int) -> void:
	quality_mode = q
	if q > 0:
		_apply_quality([1, 1, 3, 5][q])  # alto/médio/baixo manuais

func _apply_quality(level: int) -> void:
	quality_level = clampi(level, 1, 5)
	var vp := get_viewport()
	# degraus finos: resolução interna desce aos poucos, sombra da
	# lanterna só cai nos degraus finais, poeira/névoa acompanham
	var scales := [1.0, 0.88, 0.76, 0.64, 0.52]
	var dusts := [90, 65, 45, 28, 16]
	var fogs := [0.034, 0.037, 0.040, 0.044, 0.048]
	vp.scaling_3d_scale = scales[quality_level - 1]
	player.spot.shadow_enabled = quality_level <= 3
	player.dust.amount = dusts[quality_level - 1]
	env.environment.fog_density = fogs[quality_level - 1] \
		* (1.3 if chapter == 2 else 1.0)
	if hud:
		hud.set_post(quality_level <= 3)

func _auto_quality(delta: float) -> void:
	# Reage ANTES de cair abaixo de 30: janela curta (1,2s) + média
	# móvel; desce um degrau se a média encostar em 30,5. Pra subir
	# exige folga de verdade (>45) em 3 janelas seguidas e respeita
	# cooldown — sem piscar de qualidade toda hora.
	if quality_mode != 0 or mode != Mode.PLAY:
		return
	quality_cooldown = maxf(0.0, quality_cooldown - delta)
	fps_timer += delta
	fps_accum += delta
	fps_frames += 1
	if fps_timer >= 1.2:
		var fps := fps_frames / maxf(fps_accum, 0.001)
		fps_timer = 0.0
		fps_accum = 0.0
		fps_frames = 0
		fps_ema = fps if fps_ema >= 59.0 else lerpf(fps_ema, fps, 0.55)
		if fps_ema < 30.5 and quality_level < 5 and quality_cooldown <= 0.0:
			_apply_quality(quality_level + 1)
			quality_cooldown = 5.0
			quality_up_streak = 0
		elif fps_ema > 45.0 and quality_level > 1:
			quality_up_streak += 1
			if quality_up_streak >= 3 and quality_cooldown <= 0.0:
				_apply_quality(quality_level - 1)
				quality_cooldown = 12.0
				quality_up_streak = 0
		else:
			quality_up_streak = 0

# ---------------------------------------------------------------- loop
func _process(delta: float) -> void:
	menu_t += delta
	world.animate_items(menu_t)
	if mode == Mode.PLAY:
		battery_respawn_timer += delta
		if battery_respawn_timer >= 75.0:
			battery_respawn_timer = 0.0
			world.respawn_batteries()
	_auto_quality(delta)
	# elevador chamado -> abre depois de um instante (com ding)
	if elevator_state == 1:
		elevator_timer -= delta
		if elevator_timer <= 0.0:
			elevator_state = 2
			elevator_target = 1.0
			audio.play("ding", -4.0)
			for it in world.interactables:
				if it.kind == "elevator":
					it.taken = true  # some o prompt "chamar" pra sempre
			_msg("Entre no elevador.", 3.5)
			_update_objective()
	# elevador abrindo/fechando suave
	if absf(elevator_open_amount - elevator_target) > 0.001:
		elevator_open_amount = move_toward(elevator_open_amount, elevator_target, delta * 0.45)
		world.open_elevator(elevator_open_amount)
	match mode:
		Mode.MENU:
			menu_cam.current = true
			var flick := 2.4 + sin(menu_t * 13.0) * 0.12
			if sin(menu_t * 2.7) > 0.965:
				flick = 1.1  # piscada rara e sutil da luz do menu
			menu_light.light_energy = flick
			var sway := sin(menu_t * 0.22) * 0.7
			menu_cam.global_position = Vector3(5.6 + sway, 1.45, 0.75)
			menu_cam.look_at(Vector3(12.0, 1.72, 0), Vector3.UP)
			monster.model_root.position.y = sin(menu_t * 1.15) * 0.012
		Mode.PLAY:
			near_item = _nearest_interactable()
			prompt_lock = maxf(0.0, prompt_lock - delta)
			if prompt_lock > 0.0:
				pass  # mensagem importante na tela, não sobrescreve
			elif player.hidden:
				hud.set_prompt("Escondido. Mão/E: sair.")
			elif elevator_state == 1:
				hud.set_prompt("Aguarde…")
			elif elevator_state == 2 and act == 3:
				hud.set_prompt("Entre no elevador.")
			elif not near_item.is_empty():
				hud.set_prompt(near_item.label if DisplayServer.is_touchscreen_available() else "[E] " + near_item.label)
			# perigo: vinheta + batimento conforme distância
			var dist := monster.global_position.distance_to(player.global_position)
			var threat: bool = monster.active and monster.introduced and monster.visible
			hud.set_danger(clampf(1.0 - dist / 13.0, 0.0, 1.0) if threat else 0.0)
			audio.set_heart_rate(dist if threat else -1.0)
			# tensão musical: sobe com a caça/proximidade, acalma quando some
			var tension := 0.0
			if threat:
				tension = clampf(1.15 - dist / 13.0, 0.0, 1.0)
				if monster.state == monster.State.HUNT:
					tension = maxf(tension, 0.75)
			audio.set_tension(tension)
			# v0.7: primeira entrada na Ala Infantil — a caixinha toca sozinha
			if not ala_scare_done and not relic_found \
					and player.global_position.x > -3.0 and player.global_position.x < 6.0 \
					and player.global_position.z > 2.4:
				ala_scare_done = true
				audio.play("musicbox", -14.0)
				audio.play("whisper", -10.0)
				_msg("A caixinha tocou sozinha.")
			# presença: lanterna pisca quando ele está perto
			if monster.introduced and monster.active and dist < 8.0 \
					and player.flashlight_on:
				player.flicker_timer = maxf(player.flicker_timer, 0.35)
			if chapter == 2:
				drip_timer -= delta
				if drip_timer <= 0.0:
					drip_timer = randf_range(3.0, 7.0)
					audio.play_at("drip", player.global_position
						+ Vector3(randf_range(-6, 6), 2.2, randf_range(-3, 3)), -12.0)
				var pp := player.global_position
				if not appearance_done and pp.x > 89.0 and absf(pp.z) < 2.0:
					appearance_done = true
					monster_introduced = true
					_save_game()
					_play_cutscene("primeira_aparicao", func() -> void:
						monster.teleport(Vector3(109, 0, 0), PI / 2)
						monster.start_patrol()
						monster.grace_timer = 3.0
						_msg("Ele caça por luz e som. LUZ apaga a lanterna.", 4.0)
						_update_objective()
						_enter_play())
				elif not flashback2_done and pp.x > 80.0 and pp.x < 88.0 and pp.z > 2.4:
					flashback2_done = true
					_save_game()
					_play_cutscene("flashback_tratamento", func() -> void:
						if appearance_done:
							monster.teleport(Vector3(94, 0, 0), -PI / 2)
							monster.start_patrol()
							monster.grace_timer = 2.5
						else:
							monster.set_dormant()
						_update_objective()
						_enter_play())
				elif not quarto33_done and pp.x > 114.0 and pp.z < -2.4:
					quarto33_done = true
					_save_game()
					_play_cutscene("quarto33", func() -> void:
						monster.teleport(Vector3(111, 0, 0), -PI / 2)
						monster.start_patrol()
						monster.grace_timer = 2.5
						_update_objective()
						_enter_play())
			# entrou no elevador?
			if chapter == 1 and act == 3 and elevator_open_amount > 0.8 \
					and player.global_position.x > 20.7:
				_win()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_E:
				_try_interact()
			KEY_F:
				if mode == Mode.PLAY:
					player.toggle_flashlight()
					audio.play("click", -10.0)
			KEY_ESCAPE:
				if mode == Mode.PLAY:
					hud.set_pause(not hud.pause_panel.visible)
	if event is InputEventMouseButton and event.pressed and mode == Mode.PLAY \
			and not DisplayServer.is_touchscreen_available():
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not hud.pause_panel.visible:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# ---------------------------------------------------------------- capturas p/ teste
func _run_shot_mode() -> void:
	await get_tree().create_timer(1.2).timeout
	match shot_mode:
		"menu":
			pass
		"game":
			hud.show_menu(false)
			act = 1
			player.position = Vector3(2.0, 0.1, 0)
			player.set_view(-PI / 2, 0.0)
			monster.teleport(Vector3(7.5, 0, 0), PI / 2)
			monster.start_patrol()
			_update_objective()
			_enter_play()
			hud.show_touch(true)
		"cutscene":
			hud.show_menu(false)
			_play_cutscene("apresentacao_monstro", func() -> void: pass)
			await get_tree().create_timer(2.2).timeout
		"jumpscare":
			hud.show_menu(false)
			act = 1
			player.position = Vector3(2.0, 0.1, 0)
			player.set_view(-PI / 2, 0.0)
			monster.teleport(Vector3(4.2, 0, 0), PI / 2)
			monster.start_patrol()
			_enter_play()
			await get_tree().create_timer(0.4).timeout
			_on_caught()
			await get_tree().create_timer(0.45).timeout
		"ala":  # v0.7: captura da Ala Infantil pra conferência visual
			hud.show_menu(false)
			world.set_power(true)
			act = 2
			player.position = Vector3(-1.0, 0.1, 3.1)
			player.set_view(PI * 0.93, -0.06)
			monster.set_dormant()
			_update_objective()
			_enter_play()
			hud.show_touch(true)
		"cap2_saguao", "cap2_tratamento", "cap2_lavanderia", "cap2_capela", "cap2_quarto33", "cap2_alagado", "cap2_mecanica":
			hud.show_menu(false)
			chapter = 2
			_apply_chapter_env()
			act = 3
			appearance_done = true
			flashback2_done = true
			quarto33_done = true
			var spots := {
				"cap2_saguao": [Vector3(85.5, 0.1, -5), PI / 2],
				"cap2_tratamento": [Vector3(85.2, 0.1, 3.2), PI * 0.82],
				"cap2_lavanderia": [Vector3(100.5, 0.1, 3.4), PI * 0.92],
				"cap2_capela": [Vector3(110, 0.1, 3.0), PI],
				"cap2_quarto33": [Vector3(115.0, 0.1, -3.7), -0.45],
				"cap2_alagado": [Vector3(109.5, 0.1, 0), -PI / 2],
				"cap2_mecanica": [Vector3(94.0, 0.1, 0), -PI / 2],
			}
			var spot: Array = spots[shot_mode]
			player.position = spot[0]
			player.set_view(spot[1], -0.04)
			if shot_mode == "cap2_mecanica":
				# ele olhando pra luz no escuro, lanterna piscando
				monster.teleport(Vector3(101.5, 0, 0), PI / 2)
				monster.start_patrol()
				monster.state = monster.State.SUSPECT
				monster.stimulus_pos = player.global_position
				player.flicker_timer = 5.0
			else:
				monster.set_dormant()
			_update_objective()
			_enter_play()
			hud.show_touch(true)
			await get_tree().create_timer(0.8).timeout
		"cap2_descida":
			hud.show_menu(false)
			chapter = 2
			_apply_chapter_env()
			_play_cutscene("descida", func() -> void: pass)
			await get_tree().create_timer(11.0).timeout
		"room":
			hud.show_menu(false)
			world.set_power(true)
			player.position = Vector3(-16.0, 0.1, -2.6)
			player.set_view(PI, -0.05)
			_enter_play()
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://shot_%s.png" % shot_mode)
	print("SHOT_SAVED ", shot_mode, " ", img.get_size())
	get_tree().quit()
