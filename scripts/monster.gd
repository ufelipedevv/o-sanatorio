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

# === TROCA DE MODELO (um lugar só) =====================================
# Pra pôr um monstro novo: troque MODEL_PATH, ajuste MODEL_NATIVE_HEIGHT
# (altura real do GLB, origem nos pés), MODEL_YAW (0 se ele já encara -Z;
# PI se encara +Z, como o atual) e, se precisar, MODEL_WIDTH_SCALE /
# MODEL_Y_OFFSET. As animações são procuradas pelos nomes candidatos de
# ANIM_CANDIDATES (inclui nomes Mixamo); se um papel não existir no modelo
# novo, cai pra outro clipe ou só pra camada procedural — nunca quebra.
# Ossos idem: BONE_CANDIDATES; sem osso reconhecido, só model_root mexe.
# Atual: "parasite zombie" que o Felipe achou (rig Mixamo, pose estática
# de 1 frame embutida — o passo é 100% procedural nos ossos, ver
# _process). Original 14MB em reserva/scary-monster-original.glb; o do
# jogo é o otimizado (1,2MB). Esqueleto antigo segue em
# assets/modelos/monstro-esqueleto.glb (fora do export).
const MODEL_PATH := "res://assets/modelos/scary-monster.glb"
const MODEL_NATIVE_HEIGHT := 201.0  # unidades do GLB: cm (2,01m)
const HEIGHT := 2.25  # altura final em jogo (m)
const MODEL_YAW := PI  # encara +Z no GLB; PI vira pra -Z do jogo
const MODEL_WIDTH_SCALE := 0.96  # <1 afina a silhueta
const MODEL_Y_OFFSET := 0.0
const ANIM_CANDIDATES := {
	"idle": ["ZombieIdle", "Idle", "idle", "mixamo.com", "mixamo_com"],
	"walk": ["ZombieWalk", "Walk", "walk", "Walking"],
	"run": ["ZombieRun", "Run", "run", "Running", "ZombieWalk", "Walk"],
	"attack": ["ZombieSwipe", "ZombieBite", "Swipe", "Attack", "attack",
		"Bite", "Punch"],
}
# velocidade de viagem (m/s) dos clipes na altura final, pra casar o
# speed_scale com o deslocamento real e não deslizar no chão
const WALK_CLIP_SPEED := 0.53
const RUN_CLIP_SPEED := 1.97
const BONE_CANDIDATES := {
	"head": ["Head", "head", "mixamorig:Head"],
	"neck": ["Neck", "neck", "mixamorig:Neck"],
	"chest": ["Chest", "Spine2", "mixamorig:Spine2", "mixamorig:Spine1"],
	"spine": ["Spine", "mixamorig:Spine"],
	"jaw": ["Jaw", "jaw", "mixamorig:JawDowm", "mixamorig:JawDown", "mixamorig:Jaw"],
	"hips": ["Hips", "mixamorig:Hips"],
	"thigh_l": ["Thigh.L", "LeftUpLeg", "mixamorig:LeftUpLeg"],
	"thigh_r": ["Thigh.R", "RightUpLeg", "mixamorig:RightUpLeg"],
	"shin_l": ["Shin.L", "LeftLeg", "mixamorig:LeftLeg"],
	"shin_r": ["Shin.R", "RightLeg", "mixamorig:RightLeg"],
	"foot_l": ["Foot.L", "LeftFoot", "mixamorig:LeftFoot"],
	"upper_arm_l": ["UpperArm.L", "LeftArm", "mixamorig:LeftArm"],
	"upper_arm_r": ["UpperArm.R", "RightArm", "mixamorig:RightArm"],
	"forearm_l": ["Forearm.L", "LeftForeArm", "mixamorig:LeftForeArm"],
	"forearm_r": ["Forearm.R", "RightForeArm", "mixamorig:RightForeArm"],
	"hand_l": ["Hand.L", "LeftHand", "mixamorig:LeftHand"],
	"hand_r": ["Hand.R", "RightHand", "mixamorig:RightHand"],
	"foot_r": ["Foot.R", "RightFoot", "mixamorig:RightFoot"],
}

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
# camada procedural v0.9.1 (sem Mixamo: login Adobe, sem conta — o rig
# atual ganha vida por código, somando offsets à pose do clipe base)
var skeleton: Skeleton3D = null
var bone_idx := {}  # papel -> índice do osso (ver BONE_CANDIDATES)
var anim_names := {}  # papel -> nome resolvido no modelo ("" = sem clipe)
var head_tilt := 0.0  # cabeça torta atual (snap rápido, segura torta)
var head_tilt_target := 0.0
var head_snap_timer := 2.0
var twitch_timer := 1.0  # espasmo curto e seco de tempos em tempos
var twitch := 0.0
var erratic := 1.0  # fator de velocidade errática do clipe (caça)
var base_pose := {}  # papel -> Quaternion da pose estática (sem clipe
# animado, o offset é absoluto sobre ela e nunca acumula)
var clip_is_locomotion := false  # clipe atual já anda (walk/run real)?

func _ready() -> void:
	# v0.8.3: monstro na camada 2, colidindo só com o cenário (camada 1):
	# nunca vira parede viva numa porta. Ver player.gd.
	collision_layer = 2
	collision_mask = 1
	# a camada de ossos (_process) roda DEPOIS do AnimationPlayer (filho,
	# prioridade 0): ela soma offsets à pose que o clipe acabou de pôr,
	# sem acumular de um frame pro outro
	process_priority = 100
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
		# escala/rotação/offset vêm das constantes do topo (troca fácil)
		var s := HEIGHT / MODEL_NATIVE_HEIGHT
		model_inner.scale = Vector3(s * MODEL_WIDTH_SCALE, s, s * MODEL_WIDTH_SCALE)
		model_inner.rotation.y = MODEL_YAW
		model_inner.position.y = MODEL_Y_OFFSET
		model_root.add_child(model_inner)
		_darken_materials(model_inner)
		anim_player = model_inner.find_child("AnimationPlayer", true, false)
		skeleton = model_inner.find_child("Skeleton3D", true, false)
		if skeleton:
			for role in BONE_CANDIDATES:
				for bone_name in BONE_CANDIDATES[role]:
					var idx := skeleton.find_bone(bone_name)
					if idx < 0:
						# Godot sanitiza ":"/"." pra "_" e o Sketchfab
						# sufixa os ossos: mixamorig:Head vira
						# mixamorig_Head_06 — casa pelo prefixo normalizado
						var want := _norm_name(bone_name)
						for b in skeleton.get_bone_count():
							if _norm_name(skeleton.get_bone_name(b)).begins_with(want):
								idx = b
								break
					if idx >= 0:
						bone_idx[role] = idx
						break
		if anim_player:
			# resolve os papéis pelos candidatos; papel sem clipe fica ""
			# e o _play_rigged_anim cai pra outro clipe ou pro procedural
			for role in ANIM_CANDIDATES:
				anim_names[role] = ""
				for a_name in ANIM_CANDIDATES[role]:
					# idem ossos: "mixamo.com" vira "mixamo_com" no import
					for actual in anim_player.get_animation_list():
						if _norm_name(actual) == _norm_name(a_name):
							anim_names[role] = actual
							break
					if anim_names[role] != "":
						break
			# loops ligados no código (o GLB vem com loop desligado)
			for role in ["idle", "walk", "run"]:
				var a_name: String = anim_names.get(role, "")
				if a_name != "" and anim_player.get_animation(a_name).length > 0.05:
					anim_player.get_animation(a_name).loop_mode = Animation.LOOP_LINEAR
			var first: String = anim_names.get("walk", "")
			if first == "":
				first = anim_names.get("idle", "")
			if first != "":
				anim_player.play(first)
				anim_state = first
				anim_player.advance(0.0)  # aplica a pose já no _ready
			if skeleton:
				for role in bone_idx:
					base_pose[role] = skeleton.get_bone_pose_rotation(bone_idx[role])
			print("Monstro riggado detectado, animações: ", anim_player.get_animation_list(),
				" papéis: ", anim_names, " ossos: ", bone_idx.keys())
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

func _norm_name(s: String) -> String:
	return s.to_lower().replace(":", "_").replace(".", "_").replace(" ", "_")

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
	# Clipe por estado (papéis resolvidos no _ready; sem clipe do papel,
	# cai pra outro ou fica só no procedural). Velocidade casada com o
	# deslocamento, MAS errada de propósito: patrulha lenta e claudicante
	# (um lado da passada rende menos), caça com arranques e engasgos.
	# Sem Idle no asset: parado usa o walk quase congelado + tremor.
	if anim_player == null:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var role := "walk"
	var want_speed := 0.14  # menu/cutscene: balanço lento, quase parado
	match state:
		State.JUMPSCARE:
			role = "attack"
			want_speed = 2.4  # golpe seco; a pose crua vem dos ossos
		State.SUSPECT:
			role = "idle"
			want_speed = 0.07  # parado farejando, cabeça torta (ossos)
		State.HUNT:
			# arranques: acelera em surto, engasga, acelera de novo
			erratic = 0.82 + 0.55 * pow(0.5 + 0.5 * sin(t * 2.3 + sin(t * 0.9) * 1.7), 2.0) \
				+ twitch * 0.5
			if speed_smooth > 2.0:
				role = "run"
				want_speed = clampf(speed_smooth / RUN_CLIP_SPEED, 0.9, 2.2) * erratic
			else:
				role = "walk"
				want_speed = clampf(speed_smooth / WALK_CLIP_SPEED, 0.8, 2.6) * erratic
		_:
			if speed_smooth > 0.25:
				role = "walk"
				# passo quebrado: a metade "ruim" da passada anda mais devagar
				var limp := 1.0 - 0.30 * maxf(sin(anim_phase), 0.0)
				var wrong := 0.88 + 0.16 * sin(t * 0.83 + 1.1)
				want_speed = clampf(speed_smooth / WALK_CLIP_SPEED, 0.8, 2.6) * limp * wrong
			else:
				role = "idle"
	clip_is_locomotion = role in ["walk", "run"] \
		and anim_names.get(role, "") != "" \
		and anim_player.get_animation(anim_names[role]).length > 0.05
	var want: String = anim_names.get(role, "")
	if want == "":
		# fallback em cadeia: idle->walk lento, attack->walk rápido etc.
		for fb in ["walk", "run", "idle", "attack"]:
			want = anim_names.get(fb, "")
			if want != "":
				break
		if want == "":
			return  # modelo sem clipe nenhum: só procedural, sem quebrar
		if role == "idle":
			want_speed = 0.07
		elif role == "attack":
			want_speed = 2.2
	if want != anim_state:
		anim_player.play(want, 0.16)
		anim_state = want
		if state == State.JUMPSCARE:
			# entra já no meio do golpe: nada de wind-up suave no susto
			var clip := anim_player.get_animation(want)
			if clip and clip.length > 0.3:
				anim_player.seek(clip.length * 0.32, true)
	# na caça/susto a velocidade responde na hora (arranque seco);
	# no resto, suaviza pra não ficar robótico
	var blend := 0.55 if state in [State.HUNT, State.JUMPSCARE] else 0.18
	anim_player.speed_scale = lerpf(anim_player.speed_scale, want_speed, blend)

func _bone_offset(role: String, euler: Vector3) -> void:
	# Soma um offset à pose base (nunca substitui o clipe): com clipe
	# animado tocando, ele repõe a pose todo frame e o offset é relativo
	# a ela; com pose estática (modelo atual) ou sem clipe, o offset é
	# absoluto sobre a pose capturada no _ready — nunca acumula.
	if skeleton == null or not bone_idx.has(role):
		return
	var idx: int = bone_idx[role]
	var clip := anim_player.get_animation(anim_state) if anim_player and anim_state != "" else null
	var q: Quaternion
	if clip and clip.length > 0.05 and anim_player.is_playing():
		q = skeleton.get_bone_pose_rotation(idx)
	elif base_pose.has(role):
		q = base_pose[role]
	else:
		return
	skeleton.set_bone_pose_rotation(idx, q * Quaternion.from_euler(euler))

func _process(delta: float) -> void:
	# --- relógios do comportamento errado (cabeça que vira de repente,
	# espasmo seco) — valem pro model_root e pros ossos
	head_snap_timer -= delta
	if head_snap_timer <= 0.0:
		var hunting := state == State.HUNT
		head_snap_timer = rng.randf_range(1.1, 2.6) if hunting else rng.randf_range(2.4, 5.5)
		head_tilt_target = rng.randf_range(-0.34, 0.34) if hunting \
			else rng.randf_range(-0.22, 0.22)
	if state == State.SUSPECT:
		head_tilt_target = 0.38  # cabeça bem torta, escutando/farejando
	elif state == State.JUMPSCARE:
		head_tilt_target = 0.55
	# snap: chega rápido e SEGURA torto (nada de balanço suave de boneco)
	head_tilt = lerpf(head_tilt, head_tilt_target, 1.0 - exp(-16.0 * delta))
	twitch_timer -= delta
	if twitch_timer <= 0.0:
		twitch_timer = rng.randf_range(0.7, 2.2) if state == State.HUNT \
			else rng.randf_range(1.8, 4.5)
		twitch = 1.0
	twitch = maxf(0.0, twitch - delta * 7.0)  # espasmo dura ~0,14s
	# --- camada de ossos (ver _bone_offset: relativo ao clipe animado
	# ou absoluto sobre a pose estática capturada)
	if skeleton == null:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var speed_ratio := clampf(speed_smooth / 3.4, 0.0, 1.3)
	var hunt := 1.0 if state == State.HUNT else 0.0
	var scare := state == State.JUMPSCARE
	# respiração errada: dois ritmos brigando + falha ocasional
	var breath_rate := 2.6 if hunt > 0.0 else 1.15
	var breath := sin(t * breath_rate) + 0.45 * sin(t * breath_rate * 2.7 + 1.3)
	breath *= 0.75 + 0.25 * sin(t * 0.37)
	# micro-tremor contínuo, pior na caça/suspeita
	var tremor_amp := 0.012 + 0.03 * hunt + (0.035 if state == State.SUSPECT else 0.0)
	var tremor := sin(t * 43.0) * tremor_amp + sin(t * 61.0 + 2.0) * tremor_amp * 0.6
	if scare:
		# pose de ataque crua, tremor QUANTIZADO (~12fps, em degraus):
		# cabeça torta pra frente, mandíbula aberta, braços pra câmera
		var step := floorf(t * 12.0)
		var jx := (fposmod(sin(step * 127.1) * 43758.5453, 1.0) - 0.5) * 0.22
		var jz := (fposmod(sin(step * 311.7) * 12543.123, 1.0) - 0.5) * 0.30
		_bone_offset("spine", Vector3(0.16 + jx * 0.4, jx * 0.3, jz * 0.4))
		_bone_offset("chest", Vector3(0.13, jx * 0.5, jz * 0.5))
		_bone_offset("neck", Vector3(0.08, jx, head_tilt * 0.6 + jz))
		_bone_offset("head", Vector3(0.10 + jx * 0.6, jx * 1.2, head_tilt + jz))
		_bone_offset("jaw", Vector3(0.55 + absf(jx) * 0.5, 0.0, 0.0))
		# braços esticados pra câmera, garras abertas (eixos Mixamo:
		# +X abaixa da T-pose, ±Z joga pra frente conforme o lado)
		_bone_offset("upper_arm_l", Vector3(0.72 + jx * 0.4, 0.20, 0.98 + jz))
		_bone_offset("upper_arm_r", Vector3(0.62 - jx * 0.4, -0.20, -0.98 + jz))
		_bone_offset("forearm_l", Vector3(0.10, 0.0, 0.55 + jz))
		_bone_offset("forearm_r", Vector3(0.10, 0.0, -0.65 - jz))
		_bone_offset("hand_l", Vector3(jx * 1.5, 0.0, 0.5 + jz * 1.5))
		_bone_offset("hand_r", Vector3(-jx * 1.5, 0.0, -0.5 - jz * 1.5))
		return
	# tronco curvado que respira errado e torce fora de ritmo com o passo
	var hunch := 0.10 + 0.16 * hunt + 0.05 * speed_ratio
	_bone_offset("spine", Vector3(hunch * 0.6 + breath * 0.02, sin(anim_phase) * 0.05 * speed_ratio, tremor * 0.5))
	_bone_offset("chest", Vector3(hunch * 0.5 + breath * 0.035, sin(anim_phase + 0.6) * 0.07 * speed_ratio, head_tilt * 0.18 + tremor))
	# cabeça caída/torta: snap de tilt + queda pra frente que varia,
	# micro-tremor e o espasmo seco puxando pro lado
	var droop := 0.16 + 0.10 * hunt + 0.05 * sin(t * 0.53)
	_bone_offset("neck", Vector3(droop * 0.55, tremor * 1.4, head_tilt * 0.55))
	_bone_offset("head", Vector3(droop + breath * 0.02 + twitch * 0.10,
		sin(t * 0.71) * 0.08 + tremor * 2.0 + twitch * 0.16,
		head_tilt + tremor * 1.6 - twitch * 0.20))
	_bone_offset("jaw", Vector3(0.10 + 0.06 * maxf(breath, 0.0) + 0.22 * hunt * maxf(sin(t * 1.9), 0.0), 0.0, 0.0))
	# braços arrastando, fora de ritmo um do outro e do passo (eixos
	# Mixamo medidos: +X abaixa da T-pose ~1,2 rad até o lado do corpo,
	# +Z esq./-Z dir. joga pra frente). Esquerdo balança atrasado e
	# alcança; direito quase morto, mais baixo e com cotovelo errado.
	var swing := (0.30 if clip_is_locomotion else 0.42) * speed_ratio + 0.04
	var reach := 0.30 + 0.45 * hunt
	_bone_offset("upper_arm_l", Vector3(1.16 + sin(anim_phase + PI + 0.6) * swing,
		0.0, reach + 0.20 * sin(anim_phase + PI) + tremor))
	_bone_offset("upper_arm_r", Vector3(1.30 + sin(anim_phase + 0.4) * swing * 0.5,
		0.0, -(reach * 0.7 + 0.12 * sin(anim_phase)) - tremor))
	_bone_offset("forearm_l", Vector3(0.08, 0.0,
		0.38 + 0.28 * maxf(sin(anim_phase + PI - 0.5), 0.0) + 0.30 * hunt))
	_bone_offset("forearm_r", Vector3(0.05, 0.0,
		-(0.52 + 0.20 * maxf(sin(anim_phase - 0.5), 0.0) + 0.38 * hunt)))
	_bone_offset("hand_l", Vector3(sin(t * 2.3) * 0.14 + tremor * 2.2, 0.0, 0.34))
	_bone_offset("hand_r", Vector3(sin(t * 1.7 + 2.0) * 0.10 - tremor * 2.2, 0.0, -0.44))
	# PASSO PROCEDURAL: sem clipe de andar (modelo atual, pose estática),
	# as pernas andam por código, claudicando — esquerda passa normal,
	# direita arrasta e mal dobra. Com clipe walk/run real (Mixamo
	# futuro), vira só a assimetria por cima do clipe.
	var gait := (0.22 if clip_is_locomotion else 1.0) * speed_ratio
	var leg_swing := 0.62 * gait
	_bone_offset("thigh_l", Vector3(sin(anim_phase) * leg_swing, 0.0, 0.03))
	_bone_offset("thigh_r", Vector3(sin(anim_phase + PI) * leg_swing * 0.72 - 0.05 * gait, 0.0, -0.05))
	_bone_offset("shin_l", Vector3(-0.55 * gait * maxf(sin(anim_phase - 0.7), 0.0), 0.0, 0.0))
	_bone_offset("shin_r", Vector3(-0.22 * gait * maxf(sin(anim_phase + PI - 0.7), 0.0), 0.0, 0.0))
	_bone_offset("foot_l", Vector3(0.30 * gait * sin(anim_phase + 0.5), 0.0, 0.0))
	# pé ruim arrasta: o direito nunca levanta direito na passada dele
	_bone_offset("foot_r", Vector3(0.22 * maxf(sin(anim_phase), 0.0) * speed_ratio + 0.05, 0.0, 0.06))
	_bone_offset("hips", Vector3(0.06 + breath * 0.015, sin(anim_phase) * 0.08 * gait,
		sin(anim_phase) * 0.05 * gait + head_tilt * 0.10))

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
			# claudicante também no ouvido: pé bom bate, pé ruim arrasta
			var step_ratio := speed_ratio if step_index % 2 == 0 else speed_ratio * 0.55
			audio.monster_step(global_position, state == State.HUNT, step_ratio)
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
	# respiração ERRADA: dois ritmos brigando e uma falha ocasional,
	# nunca o sobe-desce certinho de boneco
	var breath := (sin(t * breath_rate) + 0.45 * sin(t * breath_rate * 2.7 + 1.3)) \
		* breath_depth * (0.75 + 0.25 * sin(t * 0.37))
	# PASSO QUEBRADO: o corpo despenca quando a perna ruim apoia (metade
	# sin>0 da passada) e rola/desloca bem mais pra esse lado
	var bad_side := maxf(sin(anim_phase), 0.0)
	var bob := (-cos(anim_phase * 2.0) * 0.5 + 0.5) * 0.06 * speed_ratio \
		- pow(bad_side, 2.0) * 0.055 * speed_ratio
	var roll := sin(anim_phase) * 0.055 * speed_ratio + bad_side * 0.06 * speed_ratio
	var lateral := sin(anim_phase) * 0.05 * speed_ratio + bad_side * 0.035 * speed_ratio
	model_root.position.y = bob + breath * 0.008 * (1.0 - speed_ratio * 0.6)
	# cabeça torta aparece no corpo todo (snap do _process) + espasmo
	model_root.rotation.z = roll + head_tilt * 0.22 + twitch * 0.05
	# inclinação pra frente ao caçar + tranco de aceleração (arrancada/freada)
	var accel := (speed_smooth - prev_speed) / maxf(delta, 0.001)
	prev_speed = speed_smooth
	accel_lean = lerpf(accel_lean, clampf(accel * 0.012, -0.06, 0.09), 1.0 - exp(-4.0 * delta))
	var want_lean := 0.13 * speed_ratio + (0.20 if state == State.HUNT else 0.04)
	lean = lerpf(lean, want_lean, 1.0 - exp(-3.0 * delta))
	model_root.rotation.x = lean + accel_lean
	# escala sutil de respiração no tronco inteiro (mesh única, sem rig)
	var br := breath * 0.006 * (1.0 - speed_ratio * 0.5)
	model_root.scale = Vector3(1.0 + br, 1.0 + br * 0.6, 1.0 + br * 1.3)
	# micro-tremor contínuo (pior na suspeita/caça) + tranco do espasmo
	var tremor := 0.25 + frozen_blend + (0.6 if state == State.HUNT else 0.0)
	model_root.position.x = lateral + sin(t * 39.0) * 0.006 * tremor \
		+ sin(t * 27.0) * 0.005 * tremor + twitch * 0.02
	# cabeça/corpo seguem o jogador suavemente (offset de yaw limitado)
	var want_head := 0.0
	if player and state in [State.SUSPECT, State.HUNT, State.SEARCH]:
		var d: Vector3 = player.global_position - global_position
		var to_player_yaw := atan2(-d.x, -d.z)
		want_head = clampf(angle_difference(facing_yaw, to_player_yaw), -0.38, 0.38)
		if state == State.SEARCH:
			want_head *= 0.5
	head_yaw = lerpf(head_yaw, want_head, 1.0 - exp(-3.5 * delta))
	model_root.rotation.y = head_yaw + sin(anim_phase + 0.4) * 0.06 * speed_ratio \
		+ bad_side * 0.04 * speed_ratio + sin(t * 31.0) * 0.012 * tremor + twitch * 0.06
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
