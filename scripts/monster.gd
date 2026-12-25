extends CharacterBody3D
## Monstro v0.8.1: asset com RIG "Skeleton Zombie" (Winged Relay Asset
## Studio, licença livre p/ jogos comerciais) — esqueleto pálido curvado
## de roupas rasgadas, animações ZombieWalk/Run/Swipe/Bite por estado.
## O Felipe rejeitou o Demon estilizado da v0.8 ("que monstro feio");
## Demon e Meshy ficaram guardados em assets/modelos/reserva/.
## Animação procedural por código continua como camada de peso/tremor e
## (delta time + interpolação) e IA clássica do jogo:
## v0.9 MECÂNICA NOVA (pedido do Felipe: olhar NÃO congela mais):
## ele caça por LUZ e SOM. Lanterna acesa chama de longe, correr chama,
## escuro + devagar/agachado + quebrar a visão faz ele perder o rastro.
## Patrula cantarolando; suspeita = para e erra a nota; caça = SILÊNCIO
## (só respiração/passo); busca = cantarolar volta e ele se afasta.

signal caught_player

const MODEL_PATH := "res://assets/modelos/monstro-esqueleto.glb"
const HEIGHT := 2.25

enum State { IDLE, PATROL, HUNT, FROZEN, SEARCH, SCRIPTED, JUMPSCARE, SUSPECT }
var state: State = State.IDLE
var active := false
var world: Node = null
var player: Node = null
var audio: Node = null

var model_root: Node3D
var model_inner: Node3D
var eye_glow: OmniLight3D
var path: Array[Vector3] = []
var target_pos := Vector3.ZERO
var last_seen := Vector3.ZERO
var has_last_seen := false
var search_timer := 0.0
var repath_timer := 0.0
var anim_phase := 0.0
var speed_smooth := 0.0
var lean := 0.0
var frozen_blend := 0.0
var scripted_target := Vector3.ZERO
var scripted_speed := 1.0
var facing_yaw := 0.0
var rng := RandomNumberGenerator.new()
var anim_player: AnimationPlayer = null  # se o GLB vier riggado (Meshy/Tripo)
var anim_state := ""
var prev_pos := Vector3.ZERO
var step_index := 0
var grace_timer := 0.0  # graça ao sair do armário: não captura instantâneo
var breath_timer := 1.0
var head_yaw := 0.0
var shader_mats: Array[ShaderMaterial] = []
var sway_smooth := 0.0
var accel_lean := 0.0
var prev_speed := 0.0
var introduced := false  # só caça depois da cutscene de apresentação
var anim_suspended := false  # jumpscare/menu: _animate não sobrescreve
var heard_close_timer := 0.0  # ouviu de perto: pode capturar em patrulha/busca
var stuck_timer := 0.0
var stuck_anchor := Vector3.ZERO
var detour_timer := 0.0
var detour_side := 1.0
var stuck_count := 0
var suspicion := 0.0  # 0 calmo .. 1 caça (luz/som alimentam, escuro drena)
var stimulus_pos := Vector3.ZERO
var hum_timer := 3.0
var lose_timer := 0.0  # tempo sem estímulo na caça antes de desistir

func _ready() -> void:
	# v0.8.3: monstro na camada 2, colidindo só com o cenário (camada 1):
	# nunca vira parede viva numa porta. Ver player.gd.
	collision_layer = 2
	collision_mask = 1
	rng.seed = 33
	var capsule := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.36
	cap.height = 2.1
	capsule.shape = cap
	capsule.position.y = 1.05
	add_child(capsule)
	model_root = Node3D.new()
	add_child(model_root)
	var packed: PackedScene = load(MODEL_PATH)
	if packed:
		model_inner = packed.instantiate()
		# Skeleton Zombie: 1,85m de altura, origem nos pés. Ele encara
		# +Z no Godot (conferido em captura: sem girar, anda de costas),
		# então gira 180° pra encarar -Z como o resto do jogo espera.
		# Escala pra 2,25m e afina um pouco: silhueta alta e magra.
		var s := HEIGHT / 1.85
		model_inner.scale = Vector3(s * 0.92, s, s * 0.92)
		model_inner.rotation.y = PI
		model_inner.position.y = 0.0
		model_root.add_child(model_inner)
		_darken_materials(model_inner)
		anim_player = model_inner.find_child("AnimationPlayer", true, false)
		if anim_player:
			# loops ligados no código (o GLB vem com loop desligado)
			for a_name in ["ZombieWalk", "ZombieRun"]:
				if anim_player.has_animation(a_name):
					anim_player.get_animation(a_name).loop_mode = Animation.LOOP_LINEAR
			anim_player.play("ZombieWalk")
			anim_state = "ZombieWalk"
			print("Monstro riggado detectado, animações: ", anim_player.get_animation_list())
		else:
			_apply_coat_shader(model_inner)  # shader só no modelo sem rig
	else:
		push_error("Modelo do monstro não carregou: " + MODEL_PATH)
	eye_glow = OmniLight3D.new()
	eye_glow.light_color = Color(0.75, 0.85, 1.0)
	eye_glow.light_energy = 0.0
	eye_glow.omni_range = 1.6
	eye_glow.position = Vector3(0, HEIGHT - 0.28, -0.25)
	model_root.add_child(eye_glow)

func _darken_materials(node: Node) -> void:
	# escurece/dessatura o esqueleto (roupa marrom vira trapo sujo
	# acinzentado, osso pálido continua) pro clima do sanatório
	for child in node.get_children():
		_darken_materials(child)
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var orig := mi.mesh.surface_get_material(i)
			if orig is StandardMaterial3D:
				var m := (orig as StandardMaterial3D).duplicate() as StandardMaterial3D
				m.albedo_color = Color(0.62, 0.66, 0.62)
				m.roughness = 0.9
				mi.set_surface_override_material(i, m)

func _apply_coat_shader(node: Node) -> void:
	# ondulação leve nas pontas do jaleco/dedos via vertex shader
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform float sway = 1.0;
uniform float breath = 0.0;
uniform float hunt = 0.0;
void vertex() {
	float low = pow(clamp(1.0 - (VERTEX.y + 0.95) / 1.9, 0.0, 1.0), 2.0);
	VERTEX.x += sin(TIME * 2.1 + VERTEX.y * 4.0) * 0.014 * low * sway;
	VERTEX.z += cos(TIME * 1.7 + VERTEX.x * 5.0) * 0.011 * low * sway;
	// respiração: peito (y ~0.15..0.65 no espaço do GLB) expande de leve
	float chest = smoothstep(0.05, 0.35, VERTEX.y) * (1.0 - smoothstep(0.55, 0.85, VERTEX.y));
	VERTEX.x *= 1.0 + breath * 0.018 * chest;
	VERTEX.z *= 1.0 + breath * 0.022 * chest;
	// cabeça/ombros atrasam um tiquinho atrás do corpo ao caçar (peso)
	float top = smoothstep(0.45, 0.95, VERTEX.y);
	VERTEX.z += hunt * 0.02 * top;
	VERTEX.x += sin(TIME * 1.3) * 0.006 * top * sway;
}
void fragment() {
	ALBEDO = texture(albedo_tex, UV).rgb;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	ROUGHNESS = 0.82;
	SPECULAR = 0.35;
}
"""
	for child in node.get_children():
		_apply_coat_shader(child)
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var orig := mi.mesh.surface_get_material(i)
			if orig is StandardMaterial3D:
				var sm := ShaderMaterial.new()
				sm.shader = shader
				if orig.albedo_texture:
					sm.set_shader_parameter("albedo_tex", orig.albedo_texture)
				if orig.normal_texture:
					sm.set_shader_parameter("normal_tex", orig.normal_texture)
				mi.set_surface_override_material(i, sm)
				shader_mats.append(sm)

func setup(w: Node, p: Node, a: Node) -> void:
	world = w
	player = p
	audio = a

func teleport(pos: Vector3, yaw: float) -> void:
	global_position = pos
	prev_pos = pos
	facing_yaw = yaw
	rotation.y = yaw
	velocity = Vector3.ZERO
	path.clear()

func start_patrol() -> void:
	# patrulhar = já apresentado: visível, caçando, animação procedural on
	introduced = true
	anim_suspended = false
	visible = true
	active = true
	state = State.PATROL
	suspicion = 0.0
	lose_timer = 0.0
	stuck_timer = 0.0
	stuck_anchor = global_position
	_pick_patrol_target()

func set_dormant() -> void:
	# antes da apresentação: inativo e oculto, sem caçar nem capturar
	introduced = false
	active = false
	state = State.IDLE
	velocity = Vector3.ZERO
	visible = false

func stop() -> void:
	active = false
	state = State.IDLE
	velocity = Vector3.ZERO

func scripted_walk_to(pos: Vector3, speed: float) -> void:
	state = State.SCRIPTED
	scripted_target = pos
	scripted_speed = speed
	active = true

func hear_noise(pos: Vector3, level: float) -> void:
	if not introduced or not active or state in [State.SCRIPTED, State.JUMPSCARE]:
		return
	var dist := global_position.distance_to(pos)
	# ruído com alcance e erro: correr ouve longe, agachado quase nada.
	# Ele vai pra REGIÃO do barulho, nunca pra posição exata (sem telepatia).
	var heard := (level >= 0.9 and dist < 14.0) or (level >= 0.4 and dist < 6.5) \
		or (level >= 0.1 and dist < 2.6)
	if not heard:
		return
	if dist < 5.0:
		heard_close_timer = 2.5
	var err := clampf((dist - 3.0) * 0.38, 0.0, 3.6)
	var approx := pos + Vector3(rng.randf_range(-err, err), 0, rng.randf_range(-err, err))
	var bx := 100.0 if global_position.x > 50.0 else 0.0
	approx.x = clampf(approx.x, bx - 19.3, bx + 19.3)
	approx.z = clampf(approx.z, -7.3, 7.3)
	stimulus_pos = approx
	last_seen = approx
	has_last_seen = true
	if level >= 0.9 and dist < 7.0:
		_enter_hunt()
	elif state != State.HUNT:
		suspicion = maxf(suspicion, 0.55)
		_enter_suspect()
	repath_timer = 0.0

func _enter_suspect() -> void:
	if state != State.SUSPECT and state != State.HUNT:
		state = State.SUSPECT
		search_timer = 2.6
		if audio:  # erra a nota: o cantarolar quebra = ele percebeu algo
			audio.play_at("hum_err", global_position + Vector3(0, 1.8, 0), -6.0)

func _enter_hunt() -> void:
	if state != State.HUNT:
		state = State.HUNT
		lose_timer = 0.0
		if audio:  # silêncio calculado: o cantarolar CORTA na caça
			audio.play_at("sting", global_position + Vector3(0, 1.8, 0), -14.0)
	suspicion = 1.0

func _pick_patrol_target() -> void:
	if world == null:
		return
	var nodes: Array = world.nav_nodes.filter(
		func(n): return (n.x > 50.0) == (global_position.x > 50.0))
	target_pos = nodes[rng.randi() % nodes.size()]
	path = world.find_path(global_position, target_pos)

func _player_visible() -> Dictionary:
	# retorna {seen, stared, dist}
	var result := {"seen": false, "stared": false, "dist": 999.0, "los": false, "lit": false}
	if player == null:
		return result
	var eye: Vector3 = player.eye_pos()
	var chest := global_position + Vector3(0, 1.5, 0)
	var dist := eye.distance_to(chest)
	result.dist = dist
	if player.hidden:
		return result
	var to_monster := (chest - eye).normalized()
	var look: Vector3 = player.look_dir()
	var dot := look.dot(to_monster)
	# linha de visão
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(eye, chest)
	query.exclude = [player.get_rid(), get_rid()]
	var hit := space.intersect_ray(query)
	var los := hit.is_empty()
	# jogador encarando o monstro com a lanterna acesa
	# v0.9: encarar com a lanterna NÃO congela — é o estímulo mais forte.
	# "stared" agora só alimenta suspeita/caça e o piscar da lanterna.
	var lit_range: float = player.flashlight_range() if player.has_method("flashlight_range") else 18.0
	if los and dot > 0.7 and dist < lit_range and player.is_lit():
		result.stared = true
	result.los = los
	result.lit = player.is_lit()
	# detecção direta: luz acesa entrega de longe; escuro+agachado esconde
	var detect_range := 15.0 if player.is_lit() else 4.0
	if player.crouching:
		detect_range = 9.0 if player.is_lit() else 2.3
	var facing := -global_transform.basis.z
	var to_player := (eye - chest).normalized()
	var in_fov := facing.dot(to_player) > 0.15 or dist < 3.2
	if introduced and los and dist < detect_range and in_fov:
		result.seen = true
	return result

func _physics_process(delta: float) -> void:
	if player == null:
		return
	grace_timer = maxf(0.0, grace_timer - delta)
	heard_close_timer = maxf(0.0, heard_close_timer - delta)
	detour_timer = maxf(0.0, detour_timer - delta)
	if not introduced and state in [State.PATROL, State.HUNT, State.SEARCH, State.FROZEN]:
		state = State.IDLE
	var vis := _player_visible()
	var desired_speed := 0.0
	var move_dir := Vector3.ZERO
	if active:
		# --- estímulo de luz: lanterna acesa com linha de visão alimenta
		# a suspeita (de longe ele só SUSPEITA; perto vira caça). Apagada,
		# a suspeita drena: escuro + quieto = ele perde o rastro.
		if introduced and state in [State.PATROL, State.SUSPECT, State.SEARCH, State.HUNT]:
			if vis.lit and vis.los and vis.dist < 22.0 and not player.hidden:
				var rate := lerpf(1.5, 0.22, clampf(vis.dist / 22.0, 0.0, 1.0))
				if vis.stared:
					rate *= 1.7  # luz na cara dele: ele vem pra luz
				suspicion = minf(1.0, suspicion + rate * delta)
				stimulus_pos = player.global_position
				last_seen = player.global_position
				has_last_seen = true
				lose_timer = 0.0
			else:
				suspicion = maxf(0.0, suspicion - delta * 0.16)
			if suspicion >= 1.0 and state != State.HUNT:
				_enter_hunt()
			elif suspicion > 0.35 and state == State.PATROL:
				_enter_suspect()  # SEARCH pos-caca nao volta pra suspeita
		match state:
			State.PATROL:
				desired_speed = 1.35
				if vis.seen:
					_enter_hunt()
					repath_timer = 0.0
				elif detour_timer <= 0.0 and (path.is_empty() or global_position.distance_to(target_pos) < 0.9):
					_pick_patrol_target()
			State.SUSPECT:
				# para, vira a cabeça pro estímulo, fareja o ar. Se o
				# estímulo some (luz apagou, quieto), desiste e patrulha.
				desired_speed = 0.0
				path.clear()
				if vis.seen:
					_enter_hunt()
					repath_timer = 0.0
				elif suspicion > 0.75:
					desired_speed = 1.6  # avança devagar pra fonte
					path = world.find_path(global_position, stimulus_pos)
					if global_position.distance_to(stimulus_pos) < 1.4:
						suspicion = 0.4
						state = State.SEARCH
						search_timer = 5.0
						_pick_patrol_target()
				else:
					search_timer -= delta
					if search_timer <= 0.0 and suspicion <= 0.35:
						suspicion = 0.0
						state = State.PATROL
						_pick_patrol_target()
			State.HUNT:
				# caça em silêncio: sem cantarolar, só passo/respiração.
				# Quebrou a visão + escuro + quieto por ~4s = perde o rastro.
				desired_speed = 3.85 if vis.seen else 3.25
				if vis.seen or (vis.lit and vis.los and vis.dist < 18.0):
					last_seen = player.global_position
					has_last_seen = true
					lose_timer = 0.0
				else:
					lose_timer += delta
				repath_timer -= delta
				if repath_timer <= 0.0 and has_last_seen and detour_timer <= 0.0:
					repath_timer = 0.45
					path = world.find_path(global_position, last_seen)
				if lose_timer > 4.0 or (not vis.seen and has_last_seen \
						and global_position.distance_to(last_seen) < 1.0 and lose_timer > 1.2):
					suspicion = 0.45
					state = State.SEARCH
					search_timer = 6.0
					_pick_patrol_target()
			State.SEARCH:
				desired_speed = 1.9
				if vis.seen:
					_enter_hunt()
					repath_timer = 0.0
				else:
					search_timer -= delta
					if detour_timer <= 0.0 and (path.is_empty() or global_position.distance_to(target_pos) < 0.9):
						_pick_patrol_target()
					if search_timer <= 0.0:
						suspicion = 0.0
						state = State.PATROL
			State.SCRIPTED:
				desired_speed = scripted_speed
				path = [scripted_target]
				if global_position.distance_to(scripted_target) < 0.25:
					desired_speed = 0.0
			_:
				pass
		# segue o caminho
		while not path.is_empty() and global_position.distance_to(
				Vector3(path[0].x, global_position.y, path[0].z)) < 0.55:
			path.pop_front()
		if not path.is_empty() and desired_speed > 0.0:
			var tgt := path[0]
			move_dir = Vector3(tgt.x - global_position.x, 0, tgt.z - global_position.z)
			if move_dir.length() > 0.05:
				move_dir = move_dir.normalized()
		# captura: nunca antes da apresentação; em patrulha/busca só se
		# ele viu o jogador ou ouviu o barulho de perto (não encostou cego)
		var can_capture: bool = introduced and not player.hidden and grace_timer <= 0.0 and \
			(state == State.HUNT or ((state == State.PATROL or state == State.SEARCH or state == State.SUSPECT) \
				and (bool(vis.seen) or heard_close_timer > 0.0)))
		if can_capture:
			if global_position.distance_to(player.global_position) < 1.25:
				state = State.JUMPSCARE
				caught_player.emit()
	# velocidade suave (nada de arranque travado)
	speed_smooth = lerpf(speed_smooth, desired_speed, 1.0 - exp(-3.2 * delta))
	velocity.x = move_dir.x * speed_smooth
	velocity.z = move_dir.z * speed_smooth
	velocity.y = -4.0
	if active or state == State.SCRIPTED:
		move_and_slide()
	_check_stuck(delta, desired_speed, move_dir)
	# orientação suave na direção do movimento (ou encarando o jogador congelado)
	var want_yaw := facing_yaw
	if move_dir.length() > 0.05 and speed_smooth > 0.15:
		want_yaw = atan2(-move_dir.x, -move_dir.z)
	elif state == State.SUSPECT:
		var d2: Vector3 = stimulus_pos - global_position
		if d2.length() > 0.3:
			want_yaw = atan2(-d2.x, -d2.z)
	elif state == State.FROZEN and player:
		var d: Vector3 = player.global_position - global_position
		want_yaw = atan2(-d.x, -d.z)
	facing_yaw = lerp_angle(facing_yaw, want_yaw, 1.0 - exp(-5.0 * delta))
	rotation.y = facing_yaw
	_animate(delta, vis)

func _check_stuck(delta: float, desired_speed: float, move_dir: Vector3) -> void:
	# anti-travamento: querendo andar e andando <0,3m em 1s = preso em
	# móvel/parede -> desvia por waypoint lateral e repica o caminho
	if not active or desired_speed < 0.5 or state not in [State.PATROL, State.HUNT, State.SEARCH]:
		stuck_timer = 0.0
		stuck_anchor = global_position
		return
	stuck_timer += delta
	if stuck_timer < 1.0:
		return
	var moved := Vector2(global_position.x - stuck_anchor.x,
		global_position.z - stuck_anchor.z).length()
	stuck_timer = 0.0
	stuck_anchor = global_position
	if moved >= 0.3:
		stuck_count = 0
		return
	stuck_count += 1
	detour_side = -detour_side
	detour_timer = 1.4
	var goal: Vector3 = last_seen if (state == State.HUNT and has_last_seen) else target_pos
	var to_goal := Vector3(goal.x - global_position.x, 0, goal.z - global_position.z)
	var fwd := move_dir if move_dir.length() > 0.05 else \
		(to_goal.normalized() if to_goal.length() > 0.05 else -global_transform.basis.z)
	var side := Vector3(-fwd.z, 0, fwd.x) * detour_side
	var waypoint := global_position + side * 1.7 + fwd * 0.5
	var bx2 := 100.0 if global_position.x > 50.0 else 0.0
	waypoint.x = clampf(waypoint.x, bx2 - 19.3, bx2 + 19.3)
	waypoint.z = clampf(waypoint.z, -7.3, 7.3)
	waypoint.y = 0.0
	if stuck_count >= 3 and world:
		# preso de vez: volta pro nó de navegação mais próximo e repica
		# alvo (patrulha/busca) — nunca congelado encostado em móvel
		stuck_count = 0
		var node_pos: Vector3 = world.nav_nodes[world._nearest_nav(global_position)]
		global_position = Vector3(node_pos.x, global_position.y, node_pos.z)
		prev_pos = global_position
		if state != State.HUNT:
			_pick_patrol_target()
			return
	path = [waypoint]
	if world:
		path.append_array(world.find_path(waypoint, goal))
	repath_timer = 0.0

func _play_rigged_anim() -> void:
	# v0.8.1: animações do rig por estado, velocidade casada com o
	# deslocamento real e blend curto entre trocas. O asset não tem
	# Idle: parado/congelado usa o ZombieWalk bem lento (balanço
	# sinistro) + tremor da camada procedural. Velocidades de viagem
	# dos clipes (já na escala 2,25m): Walk ~0,53 m/s, Run ~1,97 m/s.
	if anim_player == null:
		return
	var want := "ZombieWalk"
	var want_speed := 0.14  # menu/cutscene: balanço lento, quase parado
	match state:
		State.JUMPSCARE:
			want = "ZombieSwipe"
			want_speed = 1.7
		State.SUSPECT:
			want = "ZombieWalk"
			want_speed = 0.1  # parado farejando, tremor da camada procedural
		State.HUNT:
			if speed_smooth > 2.0:
				want = "ZombieRun"
				want_speed = clampf(speed_smooth / 1.97, 0.9, 2.2)
			else:
				want = "ZombieWalk"
				want_speed = clampf(speed_smooth / 0.53, 0.8, 2.6)
		_:
			if speed_smooth > 0.25:
				want = "ZombieWalk"
				want_speed = clampf(speed_smooth / 0.53, 0.8, 2.6)
	if not anim_player.has_animation(want):
		return
	if want != anim_state:
		anim_player.play(want, 0.22)
		anim_state = want
	anim_player.speed_scale = lerpf(anim_player.speed_scale, want_speed, 0.18)

func _animate(delta: float, vis: Dictionary) -> void:
	if anim_suspended:
		# jumpscare/menu mandam no model_root (tremor/respiração externos);
		# o rig continua: Punch no jumpscare, Idle no menu/cutscene
		_play_rigged_anim()
		prev_pos = global_position
		return
	_play_rigged_anim()
	var t := Time.get_ticks_msec() / 1000.0
	var speed_ratio := clampf(speed_smooth / 3.4, 0.0, 1.3)
	# FASE POR DISTÂNCIA ANDADA (não por tempo): o passo casa com o
	# deslocamento real, então o corpo não desliza sobre o chão.
	var moved := Vector2(global_position.x - prev_pos.x, global_position.z - prev_pos.z).length()
	prev_pos = global_position
	var stride := lerpf(1.05, 1.75, speed_ratio)  # passada mais longa correndo
	if moved < 1.0:  # ignora teleportes
		anim_phase += moved / stride * PI
	var new_step := int(floor(anim_phase / PI))
	if new_step != step_index:
		step_index = new_step
		if audio and speed_smooth > 0.35 and active:
			audio.monster_step(global_position, state == State.HUNT, speed_ratio)
	frozen_blend = lerpf(frozen_blend, 1.0 if state == State.SUSPECT else 0.0,
		1.0 - exp(-6.0 * delta))
	# respiração: lenta na patrulha, rápida/funda na caça, presa no congelado
	var breath_rate := 1.15
	var breath_depth := 1.0
	if state == State.HUNT:
		breath_rate = 2.6
		breath_depth = 1.7
	elif state == State.SUSPECT:
		breath_rate = 0.7
		breath_depth = 0.45
	var breath := sin(t * breath_rate) * breath_depth
	# balanço com peso: sobe/desce 2x por passada + rola e desloca de lado
	var bob := (-cos(anim_phase * 2.0) * 0.5 + 0.5) * 0.06 * speed_ratio
	var roll := sin(anim_phase) * 0.055 * speed_ratio
	var lateral := sin(anim_phase) * 0.05 * speed_ratio
	model_root.position.y = bob + breath * 0.008 * (1.0 - speed_ratio * 0.6)
	model_root.rotation.z = roll
	# inclinação pra frente ao caçar + tranco de aceleração (arrancada/freada)
	var accel := (speed_smooth - prev_speed) / maxf(delta, 0.001)
	prev_speed = speed_smooth
	accel_lean = lerpf(accel_lean, clampf(accel * 0.012, -0.06, 0.09), 1.0 - exp(-4.0 * delta))
	var want_lean := 0.13 * speed_ratio + (0.13 if state == State.HUNT else 0.0)
	lean = lerpf(lean, want_lean, 1.0 - exp(-3.0 * delta))
	model_root.rotation.x = lean + accel_lean
	# escala sutil de respiração no tronco inteiro (mesh única, sem rig)
	var br := breath * 0.006 * (1.0 - speed_ratio * 0.5)
	model_root.scale = Vector3(1.0 + br, 1.0 + br * 0.6, 1.0 + br * 1.3)
	# tremor contínuo e sutil quando encarado (não teleporte)
	var tremor := frozen_blend
	model_root.position.x = lateral + sin(t * 39.0) * 0.008 * tremor + sin(t * 27.0) * 0.006 * tremor
	# cabeça/corpo seguem o jogador suavemente (offset de yaw limitado)
	var want_head := 0.0
	if player and state in [State.SUSPECT, State.HUNT, State.SEARCH]:
		var d: Vector3 = player.global_position - global_position
		var to_player_yaw := atan2(-d.x, -d.z)
		want_head = clampf(angle_difference(facing_yaw, to_player_yaw), -0.38, 0.38)
		if state == State.SEARCH:
			want_head *= 0.5
	head_yaw = lerpf(head_yaw, want_head, 1.0 - exp(-3.5 * delta))
	model_root.rotation.y = head_yaw + sin(anim_phase) * 0.05 * speed_ratio + sin(t * 31.0) * 0.02 * tremor
	if player and state == State.SUSPECT:
		var dy := clampf((player.eye_pos().y - (HEIGHT - 0.25)) * 0.12, -0.12, 0.12)
		model_root.rotation.x += dy * frozen_blend
	# shader do jaleco: ondula mais correndo, quase para congelado
	var want_sway := lerpf(0.55, 1.9, speed_ratio) * (1.0 - frozen_blend * 0.85)
	sway_smooth = lerpf(sway_smooth, want_sway, 1.0 - exp(-3.0 * delta))
	for sm in shader_mats:
		sm.set_shader_parameter("sway", sway_smooth)
		sm.set_shader_parameter("breath", breath)
		sm.set_shader_parameter("hunt", speed_ratio if state == State.HUNT else speed_ratio * 0.4)
	# olhos refletem a lanterna quando encarado; brilho fraco na caça perto
	var eye_target := 0.0
	if vis.get("stared", false):
		eye_target = 0.9 * frozen_blend
	elif state == State.HUNT and vis.get("dist", 99.0) < 7.0:
		eye_target = 0.28
	eye_glow.light_energy = lerpf(eye_glow.light_energy, eye_target, 1.0 - exp(-8.0 * delta))
	# respiração audível por distância/direção (áudio 3D cuida do resto)
	if audio and active and player:
		breath_timer -= delta
		var dist := global_position.distance_to(player.global_position)
		if breath_timer <= 0.0:
			breath_timer = 1.5 if state == State.HUNT else (2.4 if state == State.FROZEN else 2.9)
			if dist < 20.0 and state in [State.PATROL, State.SEARCH]:
				hum_timer -= 2.9
				if hum_timer <= 0.0:
					hum_timer = rng.randf_range(6.0, 9.0)
					audio.play_at("hum", global_position + Vector3(0, 1.8, 0), -8.0)
			if dist < 17.0 and state != State.JUMPSCARE:
				var intensity := 1.0 if state == State.HUNT else (0.75 if state == State.FROZEN else 0.55)
				audio.monster_breath(global_position + Vector3(0, 1.8, 0), intensity)
