extends SceneTree
## Teste v0.9: capítulo 2 ponta a ponta (2 finais), pular as 7 cutscenes,
## mecânica nova (luz/som, sem congelar), morte->checkpoint, save antigo.
## godot --headless --path . --script res://tests/capitulo2_test.gd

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

func _wait_mode(m: int, timeout := 6.0) -> bool:
	var w := 0.0
	while w < timeout and main.mode != m:
		await create_timer(0.15).timeout
		w += 0.15
	return main.mode == m

func _skip_cutscene() -> void:
	await create_timer(0.3).timeout
	main.cutscenes.skip()

func _item(id: String) -> Dictionary:
	for it in main.world.interactables:
		if it.id == id:
			return it
	return {}

func _interact(id: String) -> void:
	main.near_item = _item(id)
	main._try_interact()

func _run() -> void:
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

	# ---------- mecânica nova (cap.1, corredor)
	main.mode = 2
	main.chapter = 1
	main.act = 2
	player.active = true
	player.hidden = false
	# (1) escuro + agachado a 8m: não detecta
	player.global_position = Vector3(8, 0.1, 0)
	player.set_view(PI / 2, 0.0)  # olhando -X, pro monstro
	player.flashlight_on = false
	player.touch_crouch = true
	player.touch_move = Vector2.ZERO
	monster.start_patrol()
	monster.teleport(Vector3(0, 0, 0), -PI / 2)  # encarando +X, pro jogador
	monster.state = monster.State.PATROL
	monster.suspicion = 0.0
	await create_timer(2.0).timeout
	check("escuro+agachado nao detecta a 8m",
		monster.state != monster.State.HUNT and monster.suspicion < 0.35,
		"estado=%d susp=%.2f" % [monster.state, monster.suspicion])
	# (2) correndo com lanterna ligada: detecta e caça
	player.touch_crouch = false
	player.flashlight_on = true
	player.global_position = Vector3(5, 0.1, 0)
	monster.hear_noise(player.global_position, 1.0)
	await create_timer(1.2).timeout
	check("correndo com luz = caca", monster.state == monster.State.HUNT,
		"estado=%d" % monster.state)
	check("olhar NAO congela (sem FROZEN)", monster.state != monster.State.FROZEN)
	# (3) quebra visao + escuro + quieto (armario): perde o rastro
	player.hidden = true
	player.flashlight_on = false
	player.global_position = Vector3(-9, 0.1, 1.63)
	var w := 0.0
	while w < 9.0 and monster.state == monster.State.HUNT:
		await create_timer(0.25).timeout
		w += 0.25
	check("escondido no escuro: ele desiste da caca",
		monster.state != monster.State.HUNT,
		"estado=%d apos %.1fs" % [monster.state, w])
	player.hidden = false
	# (4) transicoes patrulha->suspeita->patrulha sem travar
	monster.start_patrol()
	monster.teleport(Vector3(0, 0, 0), 0)
	player.global_position = Vector3(5, 0.1, 0)
	player.flashlight_on = false
	monster.hear_noise(player.global_position, 0.45)  # passo andando a 5m
	check("passo vira suspeita", monster.state == monster.State.SUSPECT,
		"estado=%d" % monster.state)
	w = 0.0
	while w < 8.0 and monster.state == monster.State.SUSPECT:
		await create_timer(0.25).timeout
		w += 0.25
	check("suspeita sem estimulo volta a patrulhar",
		monster.state == monster.State.PATROL, "estado=%d" % monster.state)
	monster.set_dormant()

	# ---------- capítulo 2 direto pelo menu
	main.hud.chapter2_pressed.emit()
	await _skip_cutscene()
	check("cap2 comeca pelo menu (descida pulavel)",
		await _wait_mode(2) and main.chapter == 2 and main.act == 1
		and player.global_position.x > 80.0
		and main.hud.fade_rect.color.a < 0.05,
		"pos=%s fade=%.2f" % [str(player.global_position), main.hud.fade_rect.color.a])
	# primeira aparição no corredor
	player.global_position = Vector3(90, 0.1, 0)
	await create_timer(0.4).timeout
	check("primeira aparicao dispara", main.mode == 1 and main.appearance_done)
	await _skip_cutscene()
	check("aparicao pulada sem tela preta e monstro patrulha",
		await _wait_mode(2) and monster.introduced
		and main.hud.fade_rect.color.a < 0.05)
	monster.set_dormant()  # isola o fluxo dos itens
	# flashback ao entrar no Tratamento
	player.global_position = Vector3(84, 0.1, 4.0)
	await create_timer(0.4).timeout
	check("flashback do tratamento dispara", main.mode == 1 and main.flashback2_done)
	await _skip_cutscene()
	await _wait_mode(2)
	monster.set_dormant()
	# chaveiro vazio -> objetivo bomba
	player.global_position = Vector3(86.8, 0.1, 6.4)
	_interact("keyring")
	check("chaveiro vazio manda pra bomba",
		main.keyring_seen and main.act == 2
		and "bomba" in main.hud.objective_label.text.to_lower(),
		"obj=%s" % main.hud.objective_label.text)
	# corredor alagado barra antes da bomba
	check("agua alta barra o leste", not world.drained
		and world.flood_gate_body.collision_layer == 1)
	# bomba -> drena
	player.global_position = Vector3(105.2, 0.1, 2.6)
	_interact("pump")
	await create_timer(0.3).timeout
	check("cutscene da bomba dispara", main.mode == 1)
	await _skip_cutscene()
	check("bomba drena e abre caminho",
		await _wait_mode(2) and main.pump_done and world.drained
		and world.flood_gate_body.collision_layer == 0
		and main.hud.fade_rect.color.a < 0.05)
	monster.set_dormant()
	# Quarto 33: cutscene, caixinha, chave
	player.global_position = Vector3(117, 0.1, -3.6)
	await create_timer(0.4).timeout
	check("cutscene Quarto 33 dispara", main.mode == 1 and main.quarto33_done)
	await _skip_cutscene()
	await _wait_mode(2)
	monster.set_dormant()
	_interact("musicbox2")
	_interact("director_key")
	check("caixinha + chave do diretor", main.has_musicbox2
		and main.has_director_key and main.act == 4)
	# escolha: deixar caixinha na cama -> final libertação
	_interact("bed33")
	check("caixinha deixada na cama", main.liberacao and not main.has_musicbox2)
	player.global_position = Vector3(118.9, 2.0, 5.0)
	_interact("stairs")
	await _skip_cutscene()
	await create_timer(0.6).timeout
	check("final libertacao chega ao END sem tela preta",
		main.mode == 4 and main.hud.end_panel.visible
		and main.hud.fade_rect.color.a < 0.05
		and not main._has_save(), "mode=%d" % main.mode)

	# ---------- de novo: final fuga (sem deixar a caixinha)
	main._start_chapter2()
	await _skip_cutscene()
	await _wait_mode(2)
	main.appearance_done = true
	main.flashback2_done = true
	main.quarto33_done = true
	monster.set_dormant()
	_interact("keyring")
	_interact("pump")
	await _skip_cutscene()
	await _wait_mode(2)
	monster.set_dormant()
	_interact("musicbox2")
	_interact("director_key")
	player.global_position = Vector3(118.9, 2.0, 5.0)
	_interact("stairs")  # direto, com a caixinha no bolso
	await _skip_cutscene()
	await create_timer(0.6).timeout
	check("final fuga chega ao END", main.mode == 4 and not main.liberacao)

	# ---------- salas: ninguém fica preso (anda até o corredor)
	main._start_chapter2()
	await _skip_cutscene()
	await _wait_mode(2)
	main.appearance_done = true
	main.flashback2_done = true
	main.quarto33_done = true
	monster.set_dormant()
	player.active = true
	var rooms := [
		["saguao", Vector3(84, 0.1, -5), PI],
		["tratamento", Vector3(84, 0.1, 5), 0.0],
		["arquivo", Vector3(93.5, 0.1, 3.4), 0.0],
		["lavanderia", Vector3(101.5, 0.1, 3.6), 0.0],
		["capela", Vector3(110, 0.1, 3.4), 0.0],
		["quarto33", Vector3(117, 0.1, -3.8), PI],
		["escada", Vector3(117, 0.1, 3.6), 0.0],
	]
	for r in rooms:
		player.global_position = r[1]
		player.set_view(r[2], 0.0)
		player.touch_move = Vector2(0, -1)
		w = 0.0
		while w < 6.0 and absf(player.global_position.z) >= 2.1:
			await create_timer(0.2).timeout
			w += 0.2
		player.touch_move = Vector2.ZERO
		check("sai de " + r[0], absf(player.global_position.z) < 2.1,
			"pos=%s" % str(player.global_position))

	# ---------- morte no cap2 volta ao checkpoint sem tela preta
	main.act = 3
	main.checkpoint = {"act": 3, "pos": Vector3(101.5, 0.1, 3.6), "yaw": 0.0}
	main.mode = 2
	player.active = true
	player.hidden = false
	player.global_position = Vector3(100, 0.1, 0)
	monster.start_patrol()
	monster.teleport(Vector3(100.8, 0, 0), PI / 2)
	main._on_caught()
	await create_timer(1.8).timeout
	check("morte cap2 mostra game over", main.mode == 3 and main.hud.death_panel.visible)
	for b in main.hud.death_panel.find_children("", "Button", true, false):
		if "Continuar" in b.text:
			b.pressed.emit()
	await create_timer(0.4).timeout
	check("respawn cap2 no checkpoint sem tela preta",
		main.mode == 2 and main.chapter == 2
		and player.global_position.distance_to(Vector3(101.5, 0.1, 3.6)) < 0.4
		and main.hud.fade_rect.color.a < 0.05,
		"pos=%s" % str(player.global_position))
	monster.set_dormant()

	# ---------- pular cada uma das 7 cutscenes do cap2
	for cname in ["descida", "primeira_aparicao", "bomba",
			"flashback_tratamento", "quarto33", "final_fuga", "final_libertacao"]:
		main.cutscenes.call(cname)
		await create_timer(0.35).timeout
		main.cutscenes.skip()
		w = 0.0
		while w < 5.0 and main.cutscenes.playing:
			await create_timer(0.1).timeout
			w += 0.1
		await create_timer(0.8).timeout
		check("pular " + cname + " sem tela preta",
			not main.cutscenes.playing and main.hud.fade_rect.color.a < 0.05
			and not main.hud.bar_top.visible,
			"fade=%.2f" % main.hud.fade_rect.color.a)
	monster.set_dormant()
	world.open_elevator(0.0)
	main.hud.set_fade(0.0)

	# ---------- save antigo do cap.1 (v1, sem chapter) carrega
	var old := {"version": 1, "act": 2, "fuses": 3, "fuses_inserted": 3,
		"has_key": true, "monster_introduced": true, "flashback_done": true,
		"relic_found": false, "power_on": true, "battery": 80.0,
		"taken": ["fuse1", "fuse2", "fuse3", "key"],
		"checkpoint": {"act": 2, "pos": [10.0, 0.1, 5.6], "yaw": PI}}
	var f := FileAccess.open("user://sanatorio_save.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(old))
	f.close()
	main._continue_saved_game()
	await physics_frame
	check("save antigo cap1 carrega no cap1",
		main.chapter == 1 and main.act == 2 and main.has_key
		and player.global_position.distance_to(Vector3(10, 0.1, 5.6)) < 0.3,
		"chapter=%d pos=%s" % [main.chapter, str(player.global_position)])
	monster.set_dormant()
	# save do cap2 carrega no subsolo
	main._start_chapter2()
	await _skip_cutscene()
	await _wait_mode(2)
	main.pump_done = true
	world.set_drained(true)
	main._save_game()
	main.chapter = 1
	main._continue_saved_game()
	await physics_frame
	check("save cap2 carrega no subsolo drenado",
		main.chapter == 2 and world.drained
		and player.global_position.x > 80.0,
		"pos=%s" % str(player.global_position))
	monster.set_dormant()

	if had_save:
		var f2 := FileAccess.open("user://sanatorio_save.json", FileAccess.WRITE)
		f2.store_string(save_backup)
		f2.close()
	elif FileAccess.file_exists("user://sanatorio_save.json"):
		DirAccess.remove_absolute("user://sanatorio_save.json")
	print("CAPITULO2 ", "OK" if failures == 0 else "FAILURES=%d" % failures)
	quit(failures)
