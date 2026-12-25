extends CharacterBody3D
## Jogador em primeira pessoa: WASD/mouse no desktop, joystick + arrastar
## no celular, lanterna com pilha, agachar, correr com fôlego, esconder.

signal stepped(running: bool)
signal noise_made(level: float)  # 0 silencioso .. 1 correndo

const WALK := 3.1
const RUN := 5.2
const CROUCH_SPEED := 1.6
const GRAVITY := 18.0

var active := false
var hidden := false
var crouching := false
var running := false
var battery := 100.0
var flashlight_on := true
var flicker_timer := 0.0  # v0.9: ele perto/olhando pra luz = lanterna pisca
var stamina := 100.0
var yaw := 0.0
var pitch := 0.0
var touch_move := Vector2.ZERO
var touch_run := false
var touch_crouch := false
var bob_phase := 0.0
var step_accum := 0.0
var flicker_seed := 0.0
var hide_center_yaw := 0.0
var has_hide_center := false

var head: Node3D
var camera: Camera3D
var spot: SpotLight3D
var fill: OmniLight3D
var dust: GPUParticles3D
var capsule: CollisionShape3D

func _ready() -> void:
	# v0.8.3: jogador na camada 4, colidindo só com o cenário (camada 1).
	# O monstro (camada 2) não bloqueia fisicamente a passagem — ele
	# congelado na porta da Ala Infantil prendia o Felipe lá dentro.
	# Captura continua por distância na IA, como sempre foi.
	collision_layer = 4
	collision_mask = 1
	capsule = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.7
	capsule.shape = cap
	capsule.position.y = 0.85
	add_child(capsule)
	head = Node3D.new()
	head.position.y = 1.58
	add_child(head)
	camera = Camera3D.new()
	camera.fov = 72.0
	camera.near = 0.05
	camera.far = 60.0
	head.add_child(camera)
	spot = SpotLight3D.new()
	spot.position = Vector3(0.18, -0.12, 0.0)
	spot.spot_range = 17.0
	spot.spot_angle = 34.0
	spot.spot_attenuation = 1.1
	spot.light_color = Color(1.0, 0.93, 0.78)
	spot.light_energy = 3.2
	spot.shadow_enabled = true
	head.add_child(spot)
	fill = OmniLight3D.new()
	fill.light_color = Color(0.9, 0.85, 0.7)
	fill.light_energy = 0.22
	fill.omni_range = 3.2
	head.add_child(fill)
	# poeira no feixe da lanterna
	dust = GPUParticles3D.new()
	dust.amount = 90
	dust.lifetime = 2.6
	dust.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, -0.25, -1)
	pm.spread = 24.0
	pm.initial_velocity_min = 0.25
	pm.initial_velocity_max = 0.7
	pm.gravity = Vector3(0, -0.05, 0)
	pm.scale_min = 0.004
	pm.scale_max = 0.012
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.4
	dust.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.011, 0.011)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.albedo_color = Color(1, 0.95, 0.85, 0.15)
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	quad.material = qm
	dust.draw_pass_1 = quad
	dust.position = Vector3(0, -0.05, -0.7)
	head.add_child(dust)

func set_view(y: float, p: float) -> void:
	if hidden and has_hide_center:
		# dentro do armário: olhar limitado pelas frestas (±35°)
		y = hide_center_yaw + clampf(angle_difference(hide_center_yaw, y), -0.62, 0.62)
		p = clampf(p, -0.45, 0.45)
	yaw = y
	pitch = clampf(p, -1.35, 1.35)
	rotation.y = yaw
	head.rotation.x = pitch

func look_delta(d: Vector2) -> void:
	set_view(yaw - d.x * 0.0042, pitch - d.y * 0.0042)

func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look_delta(event.relative)

func toggle_flashlight() -> void:
	# mesmo sem pilha dá pra ligar: entra a reserva fraca (ver abaixo)
	flashlight_on = not flashlight_on

func flashlight_range() -> float:
	# alcance da luz (atrai ele!): cheio com pilha, curto na reserva
	if not flashlight_on or hidden:
		return 0.0
	return 18.0 if battery > 0.0 else 6.5

func _physics_process(delta: float) -> void:
	_update_flashlight(delta)
	if not active or hidden:
		velocity = Vector3.ZERO
		return
	var input_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input_dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input_dir.y += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input_dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input_dir.x += 1
	input_dir += touch_move
	input_dir = input_dir.limit_length(1.0)
	crouching = Input.is_key_pressed(KEY_C) or touch_crouch
	var want_run := (Input.is_key_pressed(KEY_SHIFT) or touch_run) and not crouching
	running = want_run and stamina > 1.0 and input_dir.length() > 0.1
	if running:
		stamina = maxf(0.0, stamina - delta * 16.0)
	else:
		stamina = minf(100.0, stamina + delta * 11.0)
	var speed := CROUCH_SPEED if crouching else (RUN if running else WALK)
	var dir := (Basis(Vector3.UP, yaw) * Vector3(input_dir.x, 0, input_dir.y))
	if dir.length() > 0.01:
		dir = dir.normalized() * minf(input_dir.length(), 1.0)
	var target := dir * speed
	velocity.x = lerpf(velocity.x, target.x, 1.0 - exp(-10.0 * delta))
	velocity.z = lerpf(velocity.z, target.z, 1.0 - exp(-10.0 * delta))
	velocity.y = -GRAVITY * delta if not is_on_floor() else -0.5
	move_and_slide()
	# altura da cabeça / agachar suave
	var target_h := 0.95 if crouching else 1.58
	head.position.y = lerpf(head.position.y, target_h, 1.0 - exp(-8.0 * delta))
	(capsule.shape as CapsuleShape3D).height = lerpf(
		(capsule.shape as CapsuleShape3D).height, 1.1 if crouching else 1.7, 1.0 - exp(-8.0 * delta))
	capsule.position.y = (capsule.shape as CapsuleShape3D).height / 2.0
	# balanço da câmera + passos
	var hspeed := Vector2(velocity.x, velocity.z).length()
	if hspeed > 0.4 and is_on_floor():
		bob_phase += delta * hspeed * (2.6 if running else 2.0)
		step_accum += hspeed * delta
		var stride := 2.6 if running else 2.0
		if step_accum > stride:
			step_accum = 0.0
			stepped.emit(running)
			noise_made.emit(1.0 if running else (0.15 if crouching else 0.45))
	camera.position.y = sin(bob_phase * 2.0) * 0.028 * clampf(hspeed / WALK, 0.0, 1.4)
	camera.position.x = sin(bob_phase) * 0.016 * clampf(hspeed / WALK, 0.0, 1.4)
	camera.rotation.z = sin(bob_phase) * 0.006 * clampf(hspeed / WALK, 0.0, 1.4)

func _update_flashlight(delta: float) -> void:
	if flashlight_on and active and not hidden:
		# dreno metade do original (~3min de luz cheia) e, ao zerar, a
		# lanterna NÃO morre: cai pra reserva fraca de alcance curto,
		# que ainda atrai ele de perto (cuidado)
		battery = maxf(0.0, battery - delta * 0.27)
	var t := Time.get_ticks_msec() / 1000.0
	var energy := 0.0
	spot.spot_range = 17.0 if battery > 0.0 else 7.0
	if flashlight_on and not hidden:  # lanterna apagada dentro do armário
		energy = 3.2 if battery > 0.0 else 1.15  # reserva fraca
		# presença dele: a lanterna pisca quando ele está perto
		if flicker_timer > 0.0:
			flicker_timer -= delta
			var fn := sin(t * 61.0) * sin(t * 43.0 + 0.7)
			if fn > 0.55:
				energy *= 0.12
		# falha quando a pilha está fraca
		if battery < 25.0:
			var n := sin(t * 53.0) * sin(t * 37.0 + 1.7)
			if n > 0.82 and battery > 0.0:
				energy *= 0.15
			energy *= lerpf(0.45, 1.0, battery / 25.0)
	spot.light_energy = lerpf(spot.light_energy, energy, 1.0 - exp(-18.0 * delta))
	fill.light_energy = 0.03 if hidden else (0.22 if flashlight_on else 0.05)
	dust.emitting = flashlight_on and active and not hidden

func is_lit() -> bool:
	# reserva fraca conta como luz (alcance curto via flashlight_range)
	return flashlight_on and not hidden

func eye_pos() -> Vector3:
	return head.global_position

func look_dir() -> Vector3:
	return -camera.global_transform.basis.z
