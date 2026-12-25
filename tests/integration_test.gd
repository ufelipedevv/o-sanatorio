extends SceneTree
## Teste de integração headless (não entra no gameplay):
## godot --headless --path . --script res://tests/integration_test.gd
## Cobre elevador/win, colisão das camas/props, monstro pré-apresentação,
## audição, linha de visão, reserva de pilha, anti-travamento,
## save/carregar e jumpscare orientado. Sai com código != 0 se falhar.

var failures := 0
var main: Node

func check(name: String, ok: bool, detail := "") -> void:
	if ok:
		print("PASS ", name, " ", detail)
	else:
		failures += 1
		print("FAIL ", name, " ", detail)

func _init() -> void:
	_run.call_deferred()

func _collect(node: Node, kind: String, out: Array) -> void:
	if node.has_meta("prop_kind") and node.get_meta("prop_kind") == kind:
		out.append(node)
	for c in node.get_children():
		_collect(c, kind, out)

func _run() -> void:
	# preserva save real do usuário de teste
	var save_backup := ""
	var had_save := FileAccess.file_exists("user://sanatorio_save.json")
	if had_save:
		save_backup = FileAccess.open("user://sanatorio_save.json", FileAccess.READ).get_as_text()
	var packed: PackedScene = load("res://scenes/main.tscn")
	main = packed.instantiate()
	root.add_child(main)
	for i in 6:
		await physics_frame
	var world: Node = main.world
	var player: Node = main.player
	var monster: Node = main.monster

	check("cine_light invisivel no menu", not main.cine_light.visible)

	# --- colisão das 9 camas nas posições certas
	var beds: Array = []
	_collect(world, "cama", beds)
	check("9 camas com colisao", beds.size() == 9, "n=%d" % beds.size())
	var expected := [Vector3(-18.6, 0, -6.6), Vector3(-14.2, 0, -6.6),
		Vector3(-8.8, 0, 6.6), Vector3(-4.6, 0, 6.6), Vector3(-4.15, 0, 3.55),
		Vector3(-1.9, 0, -3.35), Vector3(2.6, 0, -6.8),
		Vector3(7.6, 0, 6.6), Vector3(12.4, 0, 6.6)]
	var beds_ok := beds.size() == 9
	for e in expected:
		var found := false
		for b in beds:
			if Vector2(b.global_position.x - e.x, b.global_position.z - e.z).length() < 0.05:
				found = true
		beds_ok = beds_ok and found
	check("camas colidem onde estao (sem parede invisivel)", beds_ok)
	for kind in ["mesa_cirurgia", "gavetas_morgue", "cadeira_rodas"]:
		var arr: Array = []
		_collect(world, kind, arr)
		check("colisao prop " + kind, arr.size() >= 1, "n=%d" % arr.size())

	# --- monstro antes da apresentação: não caça, não captura, não ouve
	main.mode = 2  # PLAY
	main.act = 1
	player.hidden = false
	player.active = false
	player.global_position = Vector3(0, 0.1, 0)
	monster.set_dormant()
	monster.teleport(Vector3(0.8, 0, 0), PI / 2)
	monster.hear_noise(player.global_position, 1.0)
	await create_timer(0.6).timeout
	check("pre-apresentacao nao captura", main.mode == 2 and not monster.introduced
		and not monster.visible and monster.state == monster.State.IDLE)

	# --- audição: corrida longe não entrega posição exata nem vira HUNT
	monster.start_patrol()
	monster.teleport(Vector3(0, 0, 0), 0)
	monster.state = monster.State.PATROL
	monster.hear_noise(Vector3(18, 0, 0), 1.0)
	check("corrida a 18m nao ouve", monster.state == monster.State.PATROL)
	monster.hear_noise(Vector3(10, 0, 0), 1.0)
	check("corrida a 10m vira suspeita aproximada", monster.state == monster.State.SUSPECT,
		"alvo=%s" % str(monster.last_seen))

	# --- interação com linha de visão (armário através da parede, não)
	monster.set_dormant()
	player.global_position = Vector3(-9, 0.1, 3.0)
	player.set_view(0.0, 0.0)  # olhando -Z, armário do corredor atrás da parede z=2
	await physics_frame
	await physics_frame
	var near: Dictionary = main._nearest_interactable()
	check("sem interacao atraves da parede", near.is_empty() or near.kind != "locker",
		"near=%s" % str(near.get("kind", "-")))
	player.global_position = Vector3(-9, 0.1, 0.6)
	player.set_view(PI, 0.0)  # olhando +Z pro armário
	await physics_frame
	await physics_frame
	near = main._nearest_interactable()
	check("interacao com visao livre funciona", not near.is_empty() and near.kind == "locker")

	# --- pilha: reserva fraca congela de perto + respawn de pilhas
	player.hidden = false
	player.battery = 0.0
	player.flashlight_on = true
	check("reserva fraca ainda e luz (atrai) de alcance curto",
		player.is_lit() and player.flashlight_range() < 8.0,
		"range=%.1f" % player.flashlight_range())
	for it in world.interactables:
		if it.kind == "battery":
			it.taken = true
			it.node.visible = false
	check("pilhas respawnam", world.respawn_batteries() >= 4)

	# --- anti-travamento: alvo direto atrás da cama da enfermaria
	player.hidden = true
	player.global_position = Vector3(-17, 0.1, -5)
	monster.start_patrol()
	monster.teleport(Vector3(7.6, 0, 5.1), PI)
	monster.state = monster.State.HUNT
	monster.last_seen = Vector3(7.6, 0, 7.3)
	monster.has_last_seen = true
	monster.search_timer = 30.0
	monster.repath_timer = 30.0
	monster.path = Array([Vector3(7.6, 0, 7.3)], TYPE_VECTOR3, "", null)
	var start_pos: Vector3 = monster.global_position
	var waited := 0.0
	while waited < 8.0 and monster.global_position.distance_to(start_pos) < 1.6:
		await create_timer(0.25).timeout
		waited += 0.25
	check("monstro nao congela encostado na cama",
		monster.global_position.distance_to(start_pos) >= 1.6,
		"pos=%s apos %.1fs" % [str(monster.global_position), waited])

	# --- save / carregar
	main.act = 2
	main.fuses = 3
	main.fuses_inserted = 3
	main.has_key = true
	main.monster_introduced = true
	main.flashback_done = true
	main.checkpoint = {"act": 2, "pos": Vector3(10, 0.1, 5.6), "yaw": PI}
	for it in world.interactables:
		if it.kind in ["fuse", "key"]:
			it.taken = true
			it.node.visible = false
	world.set_power(true)
	main._save_game()
	check("save gravado", main._has_save())
	main.act = 1
	main.fuses = 0
	main.fuses_inserted = 0
	main.has_key = false
	for it in world.interactables:
		it.taken = false
		if it.node:
			it.node.visible = true
	main._continue_saved_game()
	await physics_frame
	check("continuar restaura ato/itens/checkpoint",
		main.act == 2 and main.fuses == 3 and main.has_key and world.power_on
		and player.global_position.distance_to(Vector3(10, 0.1, 5.6)) < 0.3,
		"act=%d fuses=%d key=%s pos=%s" % [main.act, main.fuses, str(main.has_key),
			str(player.global_position)])

	# --- ponta a ponta simulado: abertura -> 3 fusíveis -> apresentação
	# -> painel/energia -> chave (checkpoint) -> elevador -> vitória
	main._start_game()
	await create_timer(0.3).timeout
	main.cutscenes.skip()
	waited = 0.0
	while waited < 5.0 and main.mode != 2:
		await create_timer(0.2).timeout
		waited += 0.2
	check("ato 1 comeca sem monstro cacando", main.mode == 2 and main.act == 1
		and not monster.introduced and not monster.visible)
	for fid in ["fuse1", "fuse2", "fuse3"]:
		for it in world.interactables:
			if it.id == fid:
				player.global_position = it.pos + Vector3(0, -0.9, 0.8)
				main.near_item = it
				main._try_interact()
		if fid == "fuse3":
			await create_timer(0.3).timeout
			check("apresentacao dispara no 3o fusivel e mostra o monstro",
				main.mode == 1 and monster.visible and main.monster_introduced)
			main.cutscenes.skip()
			waited = 0.0
			while waited < 5.0 and main.mode != 2:
				await create_timer(0.2).timeout
				waited += 0.2
	check("3 fusives -> ato 2, monstro patrulhando",
		main.fuses == 3 and main.act == 2 and monster.introduced and monster.active)
	for it in world.interactables:
		if it.id == "panel":
			player.global_position = Vector3(-18.4, 0.1, 5)
			main.near_item = it
			main._try_interact()
	await create_timer(0.3).timeout
	main.cutscenes.skip()
	waited = 0.0
	while waited < 5.0 and main.mode != 2:
		await create_timer(0.2).timeout
		waited += 0.2
	check("painel religa a energia", world.power_on and main.fuses_inserted == 3)
	for it in world.interactables:
		if it.id == "key":
			player.global_position = it.pos + Vector3(0, -0.9, -0.8)
			main.near_item = it
			main._try_interact()
	await create_timer(0.3).timeout
	main.cutscenes.skip()
	waited = 0.0
	while waited < 5.0 and main.mode != 2:
		await create_timer(0.2).timeout
		waited += 0.2
	check("chave pega com checkpoint + save", main.has_key and main._has_save()
		and Vector2(main.checkpoint.pos.x - 10.0, main.checkpoint.pos.z - 5.6).length() < 0.1)
	# fluxo do elevador como no celular: chega olhando pra porta (não
	# pro botão lateral), prompt aparece, toca MÃO (sinal do HUD),
	# "Aguarde…" -> abre -> "Entre!" sem o prompt voltar a "chamar"
	player.global_position = Vector3(17.8, 0.1, 0)
	player.set_view(-PI / 2, 0.0)  # olhando +X, pra porta
	await physics_frame
	await physics_frame
	main.near_item = main._nearest_interactable()
	check("prompt do elevador aparece olhando pra porta",
		not main.near_item.is_empty() and main.near_item.kind == "elevator",
		"near=%s" % str(main.near_item.get("kind", "-")))
	main.hud.interact_pressed.emit()  # toque no botão MÃO
	check("chamar entra em aguardando (ato 3)",
		main.act == 3 and main.elevator_state == 1
		and "Aguarde" in main.hud.prompt_label.text,
		"prompt=%s" % main.hud.prompt_label.text)
	await create_timer(0.4).timeout
	check("prompt nao volta pra chamar enquanto aguarda",
		"chamar" not in main.hud.prompt_label.text.to_lower(),
		"prompt=%s" % main.hud.prompt_label.text)
	waited = 0.0
	while waited < 5.0 and main.elevator_state != 2:
		await create_timer(0.2).timeout
		waited += 0.2
	check("elevador abre e prompt manda entrar",
		main.elevator_state == 2 and main.elevator_target == 1.0
		and "Entre" in main.hud.prompt_label.text,
		"prompt=%s" % main.hud.prompt_label.text)
	# qualidade automatica reage antes de 30 e nao pisca
	main.quality_mode = 0
	main.mode = 2
	main._apply_quality(3)
	main.fps_ema = 60.0
	main.quality_cooldown = 0.0
	for i in 4:
		main.fps_frames = 34  # ~28 FPS na janela de 1,2s
		main._auto_quality(1.21)
	check("auto desce degrau com FPS baixo simulado", main.quality_level == 4,
		"nivel=%d ema=%.1f" % [main.quality_level, main.fps_ema])
	waited = 0.0
	while waited < 5.0 and main.elevator_open_amount < 0.95:
		await create_timer(0.2).timeout
		waited += 0.2
	var doors_ok := true
	for d in world.elevator_doors:
		var bodies: Array = d.find_children("", "StaticBody3D", true, false)
		doors_ok = doors_ok and bodies.size() == 1 \
			and absf(bodies[0].global_position.z) > 1.3
	check("portas abertas levam a colisao junto", doors_ok)
	monster.set_dormant()  # isola a entrada da captura
	player.hidden = false
	player.global_position = Vector3(18.6, 0.1, 0)
	player.set_view(-PI / 2, 0.0)
	player.touch_move = Vector2(0, -1)
	main.mode = 2
	player.active = true
	waited = 0.0
	while waited < 5.0 and player.global_position.x <= 20.7:
		await create_timer(0.2).timeout
		waited += 0.2
	player.touch_move = Vector2.ZERO
	await create_timer(0.3).timeout
	main.cutscenes.skip()  # pula A Descida -> acorda no subsolo (cap.2)
	waited = 0.0
	while waited < 5.0 and main.mode != 2:
		await create_timer(0.2).timeout
		waited += 0.2
	check("elevador leva ao capitulo 2 (ponta a ponta)",
		main.chapter == 2 and main.act == 1 and main.mode == 2
		and player.global_position.x > 80.0,
		"chapter=%d pos=%s mode=%d" % [main.chapter,
		str(player.global_position), main.mode])
	check("checkpoint do cap2 salvo", main._has_save())
	# volta pro cap.1 pro resto do teste (morte/jumpscare/ala)
	main.chapter = 1
	main.act = 2
	main.appearance_done = false

	# --- game over: monstro pega quem anda de costas -> tela VOCÊ MORREU
	main.mode = 2
	main.act = 2
	player.active = true
	player.hidden = false
	player.global_position = Vector3(0, 0.1, 0)
	player.set_view(-PI / 2, 0.0)  # olhando +X, de costas pro monstro
	player.touch_run = false
	player.touch_move = Vector2(0, -1)  # andando (sem correr) pra longe
	monster.start_patrol()
	monster.teleport(Vector3(-4.5, 0, 0), -PI / 2)
	monster.state = monster.State.HUNT
	monster.last_seen = player.global_position
	monster.has_last_seen = true
	waited = 0.0
	while waited < 8.0 and main.mode != 3:
		await create_timer(0.2).timeout
		waited += 0.2
	player.touch_move = Vector2.ZERO
	check("monstro pega jogador de costas andando", main.mode == 3,
		"mode=%d apos %.1fs jogador=%s monstro=%s estado=%d" % [main.mode, waited,
		str(player.global_position), str(monster.global_position), monster.state])
	await create_timer(1.8).timeout
	var death_texts: Array = []
	for c in main.hud.death_panel.find_children("", "Label", true, false):
		death_texts.append(c.text)
	var death_buttons: Array = main.hud.death_panel.find_children("", "Button", true, false)
	check("tela de game over clara com Continuar e Menu",
		main.hud.death_panel.visible
		and death_texts.any(func(t): return "VOCÊ MORREU" in t)
		and death_buttons.size() >= 2,
		"textos=%s botoes=%d" % [str(death_texts), death_buttons.size()])
	check("fade nao cobre o painel de morte (bug da tela preta)",
		main.hud.fade_rect.z_index < main.hud.death_panel.z_index)
	# Continuar de verdade: volta ao checkpoint sem tela preta
	for b in death_buttons:
		if "Continuar" in b.text:
			b.pressed.emit()
	await create_timer(0.3).timeout
	check("continuar volta a jogar sem tela preta",
		main.mode == 2 and main.hud.fade_rect.color.a < 0.05
		and not main.hud.death_panel.visible,
		"mode=%d fade=%.2f" % [main.mode, main.hud.fade_rect.color.a])
	# morrer de novo -> game over de novo -> menu sem tela preta
	main._on_caught()
	await create_timer(1.8).timeout
	check("morrer de novo mostra game over de novo",
		main.mode == 3 and main.hud.death_panel.visible)
	for b in main.hud.death_panel.find_children("", "Button", true, false):
		if "menu" in b.text.to_lower():
			b.pressed.emit()
	await create_timer(0.3).timeout
	check("voltar ao menu sem tela preta",
		main.mode == 0 and main.hud.fade_rect.color.a < 0.05,
		"mode=%d fade=%.2f" % [main.mode, main.hud.fade_rect.color.a])

	# --- jumpscare orientado pra câmera, animação suspensa
	main.mode = 2
	player.active = true
	player.hidden = false
	player.global_position = Vector3(2, 0.1, 0)
	player.set_view(-PI / 2, 0.0)
	monster.start_patrol()
	monster.teleport(Vector3(2, 0, 2.6), 0.0)  # de lado pro jogador
	main._on_caught()
	await create_timer(0.55).timeout
	var fwd: Vector3 = -monster.global_transform.basis.z
	var to_eye: Vector3 = (player.eye_pos() - monster.global_position)
	to_eye.y = 0
	var dot := fwd.normalized().dot(to_eye.normalized())
	check("jumpscare encara a camera (nunca costas)", dot > 0.85, "dot=%.2f" % dot)
	check("animacao procedural suspensa no jumpscare", monster.anim_suspended)

	await create_timer(1.0).timeout  # tween da morte anterior termina
	main.hud.death_panel.visible = false
	main.hud.set_fade(0.0)
	# --- v0.8.3: pular QUALQUER cutscene nunca deixa tela preta
	# (bug do Felipe: o tween de fade do encerramento continuava rodando
	# depois do pulo e cobria a tela pra sempre)
	for cname in ["abertura", "apresentacao_monstro", "energia_restaurada",
			"flashback", "caixinha_musica", "final_elevador"]:
		main.cutscenes.call(cname)
		await create_timer(0.35).timeout
		main.cutscenes.skip()
		waited = 0.0
		while waited < 5.0 and main.cutscenes.playing:
			await create_timer(0.1).timeout
			waited += 0.1
		await create_timer(0.8).timeout  # tempo do fade antigo terminar
		check("pular " + cname + " sem tela preta",
			not main.cutscenes.playing and main.hud.fade_rect.color.a < 0.05
			and not main.hud.bar_top.visible,
			"fade=%.2f" % main.hud.fade_rect.color.a)
	monster.set_dormant()
	world.open_elevator(0.0)
	main.hud.set_fade(0.0)

	# --- v0.7 expansão: Ala Infantil acessível + segredo da caixinha
	var relic: Dictionary = {}
	for it in world.interactables:
		if it.id == "relic_musicbox":
			relic = it
	check("caixinha de musica existe na Ala Infantil", not relic.is_empty())
	check("ala infantil no grafo de navegacao (monstro entra)",
		world.find_path(Vector3(0, 0, 0), Vector3(1.5, 0, 5)).size() >= 3,
		"path=%s" % str(world.find_path(Vector3(0, 0, 0), Vector3(1.5, 0, 5))))
	main.mode = 2
	main.act = 2
	main.monster_introduced = true
	player.active = true
	player.hidden = false
	player.global_position = Vector3(-1.0, 0.1, 3.4)  # dentro da ala, pela porta
	player.set_view(PI, 0.0)
	await physics_frame
	await physics_frame
	check("jogador entra na Ala Infantil pela porta nova",
		player.global_position.z > 2.4)
	player.global_position = relic.pos + Vector3(-0.7, -0.75, 0)
	player.battery = 30.0
	main.near_item = relic
	main._try_interact()
	await create_timer(0.3).timeout
	check("pegar a caixinha dispara a cutscene extra",
		main.mode == 1 and main.relic_found)
	main.cutscenes.skip()
	waited = 0.0
	while waited < 5.0 and main.mode != 2:
		await create_timer(0.2).timeout
		waited += 0.2
	check("segredo: pilha cheia e monstro chamado pra ala",
		main.mode == 2 and player.battery >= 99.0
		and monster.global_position.distance_to(Vector3(-1, 0, 0.6)) < 4.0,
		"bat=%.0f monstro=%s" % [player.battery, str(monster.global_position)])
	check("pular a caixinha sem tela preta",
		main.hud.fade_rect.color.a < 0.05,
		"fade=%.2f" % main.hud.fade_rect.color.a)
	# v0.8.3 bug do Felipe preso: monstro parado NA porta da ala
	# não pode bloquear a saída — jogador anda pra fora atravessando
	monster.teleport(Vector3(-1.0, 0, 2.0), 0.0)
	monster.state = monster.State.SUSPECT
	monster.grace_timer = 10.0
	player.global_position = Vector3(-1.0, 0.1, 3.8)
	player.set_view(0.0, 0.0)  # olhando -Z, pra porta/corredor
	player.touch_move = Vector2(0, -1)
	waited = 0.0
	while waited < 5.0 and player.global_position.z > 1.0:
		await create_timer(0.2).timeout
		waited += 0.2
	player.touch_move = Vector2.ZERO
	check("sai da Ala Infantil mesmo com monstro na porta",
		player.global_position.z <= 1.0,
		"pos=%s apos %.1fs" % [str(player.global_position), waited])
	monster.set_dormant()
	main._save_game()
	main.relic_found = false
	main._continue_saved_game()
	await physics_frame
	check("save guarda o segredo encontrado", main.relic_found)

	# restaura save anterior ao teste
	if had_save:
		var f := FileAccess.open("user://sanatorio_save.json", FileAccess.WRITE)
		f.store_string(save_backup)
		f.close()
	elif FileAccess.file_exists("user://sanatorio_save.json"):
		DirAccess.remove_absolute("user://sanatorio_save.json")
	print("INTEGRATION ", "OK" if failures == 0 else "FAILURES=%d" % failures)
	quit(failures)
