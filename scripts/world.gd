extends Node3D
## Constrói o sanatório inteiro por código (paredes, salas, props, luzes,
## itens, armários, elevador) e expõe pontos de interesse + grafo de navegação.
## Escalável: novas salas/props entram aqui ou em cenas filhas.

const WALL_H := 3.4
var mats := {}
var interactables: Array = []  # {id, kind, node, pos, label, taken}
var flicker_lights: Array = []
var ceiling_lights: Array = []
var nav_nodes: Array[Vector3] = []
var nav_edges: Array = []
var elevator_doors: Array[MeshInstance3D] = []
var power_on := false
var rng := RandomNumberGenerator.new()
var mm_queues := {}  # chave -> {mesh, mat, xfs, shadow} p/ MultiMesh
var bulb_mmi: MultiMeshInstance3D = null
var _unit_box: BoxMesh = null
var _unit_cyl: CylinderMesh = null

const ROOMS := {
	"quarto101": {"rect": Rect2(-20, -8, 8, 6), "door_x": -16.0, "side": -1, "name": "Quarto 101"},
	"energia": {"rect": Rect2(-20, 2, 8, 6), "door_x": -16.0, "side": 1, "name": "Sala de Energia"},
	"quarto102": {"rect": Rect2(-10, 2, 7, 6), "door_x": -6.5, "side": 1, "name": "Quarto 102"},
	"quarto103": {"rect": Rect2(-3, -8, 7, 6), "door_x": 0.5, "side": -1, "name": "Quarto 103"},
	"enfermaria": {"rect": Rect2(6, 2, 8, 6), "door_x": 10.0, "side": 1, "name": "Enfermaria"},
	"morgue": {"rect": Rect2(6, -8, 8, 6), "door_x": 10.0, "side": -1, "name": "Morgue"},
}

func _ready() -> void:
	rng.seed = 10133
	_make_materials()
	_build_shell()
	_build_rooms()
	_build_props()
	_build_lights()
	_build_items()
	_build_nav()
	_flush_multimesh()

# ---------------------------------------------------------------- materiais
func _noise_texture(base: Color, stain: Color, scale := 6.0, contrast := 0.5) -> ImageTexture:
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.045 * scale
	var noise2 := FastNoiseLite.new()
	noise2.seed = rng.randi()
	noise2.frequency = 0.35
	for y in size:
		for x in size:
			var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var g := noise2.get_noise_2d(x, y) * 0.5 + 0.5
			var c := base.lerp(stain, clampf(n * contrast + (g - 0.5) * 0.18, 0.0, 1.0))
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

func _mat(name: String, base: Color, stain: Color, rough := 0.92, metallic := 0.0, uv := 3.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _noise_texture(base, stain)
	m.roughness = rough
	m.metallic = metallic
	m.uv1_scale = Vector3(uv, uv, uv)
	mats[name] = m
	return m

func _flat(name: String, color: Color, rough := 0.85, metallic := 0.0, emission := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metallic
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	mats[name] = m
	return m

func _make_materials() -> void:
	_mat("wall", Color(0.42, 0.44, 0.40), Color(0.16, 0.18, 0.15))
	_mat("wall_low", Color(0.20, 0.30, 0.27), Color(0.08, 0.13, 0.11))
	_mat("floor", Color(0.23, 0.23, 0.24), Color(0.08, 0.08, 0.09), 0.7, 0.0, 5.0)
	_mat("ceil", Color(0.30, 0.30, 0.29), Color(0.12, 0.12, 0.11))
	_mat("metal", Color(0.38, 0.40, 0.42), Color(0.18, 0.19, 0.20), 0.45, 0.75, 1.5)
	_mat("rust", Color(0.36, 0.22, 0.14), Color(0.16, 0.09, 0.05), 0.9, 0.2, 2.0)
	_mat("bed", Color(0.55, 0.54, 0.48), Color(0.30, 0.28, 0.22), 0.95)
	_mat("sheet", Color(0.62, 0.62, 0.58), Color(0.34, 0.30, 0.26), 0.98)
	_mat("wood", Color(0.34, 0.24, 0.15), Color(0.18, 0.12, 0.07), 0.9, 0.0, 2.0)
	_flat("dark", Color(0.05, 0.05, 0.06))
	_flat("blood", Color(0.28, 0.03, 0.03), 0.35)
	_flat("fuse_glow", Color(1.0, 0.75, 0.25), 0.4, 0.0, 2.2)
	_flat("key_glow", Color(1.0, 0.85, 0.3), 0.3, 0.6, 1.6)
	_flat("battery", Color(0.15, 0.55, 0.25), 0.5, 0.0, 0.7)
	_flat("lamp_off", Color(0.25, 0.25, 0.23), 0.6)
	_flat("lamp_on", Color(1.0, 0.95, 0.8), 0.4, 0.0, 3.0)
	_flat("red_light", Color(1.0, 0.12, 0.08), 0.4, 0.0, 2.5)
	_flat("paper", Color(0.72, 0.70, 0.62), 0.95)
	mats.blood.albedo_color.a = 0.92
	mats.blood.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats.blood.cull_mode = BaseMaterial3D.CULL_DISABLED
	mats.paper.cull_mode = BaseMaterial3D.CULL_DISABLED

# ---------------------------------------------------------------- primitivas
func box(parent: Node, pos: Vector3, size: Vector3, mat: Material, collide := true, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	if collide:
		# corpo FILHO do mesh: acompanha posição/rotação do mesh e do grupo.
		# (Antes era irmão: porta do elevador abria e a colisão ficava
		# bloqueando o vão; prop girado colidia sem girar.)
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		shape.shape = bs
		body.add_child(shape)
		mi.add_child(body)
	return mi

func cyl(parent: Node, pos: Vector3, radius: float, height: float, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

# ---------------------------------------------------------- MultiMesh
# Geometria repetida (grades, frestas, gavetas, papéis, manchas, faixas)
# vira 1 draw call por grupo em vez de dezenas de MeshInstance3D.
func _queue_mm(key: String, mesh: Mesh, mat: Material, xf: Transform3D, shadow := false) -> void:
	if not mm_queues.has(key):
		mm_queues[key] = {"mesh": mesh, "mat": mat, "xfs": [], "shadow": shadow}
	mm_queues[key].xfs.append(xf)

func _queue_box(mat: Material, pos: Vector3, size: Vector3, rot_y := 0.0) -> void:
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	var basis := Basis(Vector3.UP, rot_y) * Basis.from_scale(size)
	_queue_mm("box_" + str(mat.get_instance_id()), _unit_box, mat, Transform3D(basis, pos))

func _queue_cyl(mat: Material, xf: Transform3D) -> void:
	if _unit_cyl == null:
		_unit_cyl = CylinderMesh.new()
		_unit_cyl.top_radius = 1.0
		_unit_cyl.bottom_radius = 1.0
		_unit_cyl.height = 1.0
		_unit_cyl.radial_segments = 8
	_queue_mm("cyl_" + str(mat.get_instance_id()), _unit_cyl, mat, xf)

func _local_xf(origin: Vector3, rot_y: float, local_pos: Vector3, local_basis: Basis) -> Transform3D:
	var rot := Basis(Vector3.UP, rot_y)
	return Transform3D(rot * local_basis, origin + rot * local_pos)

func _flush_multimesh() -> void:
	for key in mm_queues:
		var q: Dictionary = mm_queues[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = q.mesh
		mm.instance_count = q.xfs.size()
		for i in q.xfs.size():
			mm.set_instance_transform(i, q.xfs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = q.mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if q.shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		if key == "bulb":
			bulb_mmi = mmi
	mm_queues.clear()

func _disc_mesh(seed_val: int, jitter: float) -> ArrayMesh:
	# disco de borda irregular (mancha/papel), não retângulo perfeito
	var r := RandomNumberGenerator.new()
	r.seed = seed_val
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var n := 11
	var radii: Array[float] = []
	for i in n:
		radii.append(1.0 - r.randf() * jitter)
	for i in n:
		var a0 := TAU * float(i) / n
		var a1 := TAU * float(i + 1) / n
		var p0 := Vector3(cos(a0) * radii[i], 0, sin(a0) * radii[i])
		var p1 := Vector3(cos(a1) * radii[(i + 1) % n], 0, sin(a1) * radii[(i + 1) % n])
		for v in [Vector3.ZERO, p1, p0]:
			verts.append(v)
			normals.append(Vector3.UP)
			uvs.append(Vector2(v.x * 0.5 + 0.5, v.z * 0.5 + 0.5))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func wall_x(x0: float, x1: float, z: float, door_x := INF) -> void:
	# parede ao longo de X em z fixo, com vão de porta opcional (largura 1.3)
	if door_x == INF:
		box(self, Vector3((x0 + x1) / 2, WALL_H / 2, z), Vector3(x1 - x0, WALL_H, 0.25), mats.wall)
	else:
		var d0 := door_x - 0.65
		var d1 := door_x + 0.65
		if d0 > x0:
			box(self, Vector3((x0 + d0) / 2, WALL_H / 2, z), Vector3(d0 - x0, WALL_H, 0.25), mats.wall)
		if x1 > d1:
			box(self, Vector3((d1 + x1) / 2, WALL_H / 2, z), Vector3(x1 - d1, WALL_H, 0.25), mats.wall)
		box(self, Vector3(door_x, (WALL_H + 2.25) / 2, z), Vector3(1.3, WALL_H - 2.25, 0.25), mats.wall)
		# batente
		_queue_box(mats.wood, Vector3(d0, 1.12, z), Vector3(0.08, 2.25, 0.32))
		_queue_box(mats.wood, Vector3(d1, 1.12, z), Vector3(0.08, 2.25, 0.32))
		# faixa inferior dividida: não atravessa o vão da porta
		if d0 > x0:
			_queue_box(mats.wall_low, Vector3((x0 + d0) / 2, 0.55, z), Vector3(d0 - x0, 1.1, 0.27))
		if x1 > d1:
			_queue_box(mats.wall_low, Vector3((d1 + x1) / 2, 0.55, z), Vector3(x1 - d1, 1.1, 0.27))
		return
	# faixa inferior verde-hospital
	_queue_box(mats.wall_low, Vector3((x0 + x1) / 2, 0.55, z), Vector3(x1 - x0, 1.1, 0.27))

func wall_z(z0: float, z1: float, x: float) -> void:
	box(self, Vector3(x, WALL_H / 2, (z0 + z1) / 2), Vector3(0.25, WALL_H, z1 - z0), mats.wall)
	_queue_box(mats.wall_low, Vector3(x, 0.55, (z0 + z1) / 2), Vector3(0.27, 1.1, z1 - z0))

# ---------------------------------------------------------------- estrutura
func _build_shell() -> void:
	# chão e teto de tudo
	box(self, Vector3(0, -0.1, 0), Vector3(41, 0.2, 17), mats.floor)
	box(self, Vector3(0, WALL_H + 0.1, 0), Vector3(41, 0.2, 17), mats.ceil, false, false)
	# paredes externas
	wall_z(-8, 8, -20)
	wall_x(-20, 20, 8)
	wall_x(-20, 20, -8)
	# parede leste com vão do elevador (z -1..1)
	box(self, Vector3(20, WALL_H / 2, -4.5), Vector3(0.25, WALL_H, 7), mats.wall)
	box(self, Vector3(20, WALL_H / 2, 4.5), Vector3(0.25, WALL_H, 7), mats.wall)
	box(self, Vector3(20, (WALL_H + 2.4) / 2, 0), Vector3(0.25, WALL_H - 2.4, 2.0), mats.wall)
	# cabine do elevador
	box(self, Vector3(21.6, -0.1, 0), Vector3(3.2, 0.2, 2.6), mats.metal)
	box(self, Vector3(23.1, WALL_H / 2, 0), Vector3(0.25, WALL_H, 2.6), mats.metal)
	box(self, Vector3(21.6, WALL_H / 2, -1.3), Vector3(3.2, WALL_H, 0.25), mats.metal)
	box(self, Vector3(21.6, WALL_H / 2, 1.3), Vector3(3.2, WALL_H, 0.25), mats.metal)
	box(self, Vector3(21.6, WALL_H + 0.1, 0), Vector3(3.2, 0.2, 2.6), mats.metal, false, false)
	for s in [-1, 1]:
		var d := box(self, Vector3(20.05, 1.2, s * 0.5), Vector3(0.12, 2.4, 1.0), mats.metal)
		elevator_doors.append(d)
	# moldura + luz do elevador
	box(self, Vector3(19.9, 2.55, 0), Vector3(0.15, 0.3, 2.4), mats.rust, false)
	var el := box(self, Vector3(19.85, 2.55, 0), Vector3(0.06, 0.14, 0.5), mats.red_light, false, false)
	el.name = "ElevatorLight"
	# paredes do corredor (com portas das salas)
	# norte z=2: portas energia(-16), quarto102(-6.5), enfermaria(10)
	_wall_corridor(2.0, [-16.0, -6.5, 10.0])
	# sul z=-2: portas quarto101(-16), quarto103(0.5), morgue(10)
	_wall_corridor(-2.0, [-16.0, 0.5, 10.0])
	# divisórias entre salas
	wall_z(2, 8, -12)   # energia | (vão norte meio-oeste vira parede cega)
	wall_z(2, 8, -10)
	wall_z(2, 8, -3)
	wall_z(2, 8, 6)
	wall_z(2, 8, 14)
	wall_z(-8, -2, -12)
	wall_z(-8, -2, -3)
	wall_z(-8, -2, 4)
	wall_z(-8, -2, 6)
	wall_z(-8, -2, 14)
	# fecha bolsões sem porta (norte x[-12,-10],[-3,6],[14,20]; sul x[-12,-3],[4,6],[14,20])
	for seg in [[-12.0, -10.0], [-3.0, 6.0], [14.0, 20.0]]:
		box(self, Vector3((seg[0] + seg[1]) / 2, WALL_H / 2, 5), Vector3(seg[1] - seg[0], WALL_H, 0.25), mats.dark, false, false)
	for seg in [[-12.0, -3.0], [4.0, 6.0], [14.0, 20.0]]:
		box(self, Vector3((seg[0] + seg[1]) / 2, WALL_H / 2, -5), Vector3(seg[1] - seg[0], WALL_H, 0.25), mats.dark, false, false)
	# tubulação no teto do corredor
	for zz in [-1.7, 1.7]:
		cyl(self, Vector3(0, 3.15, zz), 0.09, 39.0, mats.rust, Vector3(0, 0, PI / 2))
		cyl(self, Vector3(0, 2.92, zz), 0.05, 39.0, mats.metal, Vector3(0, 0, PI / 2))
	# placas das salas
	for id in ROOMS:
		var r: Dictionary = ROOMS[id]
		_sign(r.name, Vector3(r.door_x, 2.45, r.side * 1.82), r.side)
	_sign("ELEVADOR", Vector3(19.8, 2.9, 0), -1)

func _wall_corridor(z: float, doors: Array) -> void:
	var cuts: Array = [-20.0]
	for d in doors:
		cuts.append(d - 0.65)
		cuts.append(d + 0.65)
	cuts.append(20.0)
	var i := 0
	while i < cuts.size() - 1:
		var x0: float = cuts[i]
		var x1: float = cuts[i + 1]
		if i % 2 == 0:
			box(self, Vector3((x0 + x1) / 2, WALL_H / 2, z), Vector3(x1 - x0, WALL_H, 0.25), mats.wall)
		else:
			box(self, Vector3((x0 + x1) / 2, (WALL_H + 2.25) / 2, z), Vector3(x1 - x0, WALL_H - 2.25, 0.25), mats.wall)
			_queue_box(mats.wood, Vector3(x0, 1.12, z), Vector3(0.08, 2.25, 0.32))
			_queue_box(mats.wood, Vector3(x1, 1.12, z), Vector3(0.08, 2.25, 0.32))
		i += 1
	# faixa verde só nos trechos de parede, nunca cruzando as portas
	i = 0
	while i < cuts.size() - 1:
		if i % 2 == 0:
			var sx0: float = cuts[i]
			var sx1: float = cuts[i + 1]
			_queue_box(mats.wall_low, Vector3((sx0 + sx1) / 2, 0.55, z), Vector3(sx1 - sx0, 1.1, 0.27))
		i += 1

func _sign(text: String, pos: Vector3, side: int) -> void:
	_queue_box(mats.dark, pos, Vector3(1.7, 0.34, 0.05))
	var label := Label3D.new()
	label.text = text
	label.font_size = 64
	label.pixel_size = 0.0035
	label.modulate = Color(0.85, 0.88, 0.82)
	label.position = pos + Vector3(0, 0, -side * 0.045)
	label.rotation.y = 0.0 if side < 0 else PI
	add_child(label)

# ---------------------------------------------------------------- salas/props
# Props substituíveis: se existir assets/modelos/<nome>.glb (gerado pelo
# Felipe no Meshy/Tripo a partir das imagens de referência), ele entra no
# lugar do prop procedural, escalado pra altura alvo. Sem o arquivo, usa o
# procedural. Troca = só colocar o GLB na pasta e reexportar.
const PROP_GLB := {
	"cama": 1.17,          # modelo do Felipe: 2,10m comp. x 1,17 cabec.
	"cadeira_rodas": 1.05, # cadeira-de-rodas.png
	"gavetas_morgue": 0.80, # modelo do Felipe: armario baixo de gavetas
	"mesa_cirurgia": 0.95,  # modelo do Felipe: mesa de autopsia c/ saco
}
func _try_prop_glb(name: String, pos: Vector3, rot_y: float) -> bool:
	var path := "res://assets/modelos/" + name + ".glb"
	if not ResourceLoader.exists(path):
		return false
	var packed: PackedScene = load(path)
	if packed == null:
		return false
	var inst := packed.instantiate()
	inst.position = pos
	inst.rotation.y = rot_y
	add_child(inst)
	# normaliza pela altura alvo usando o AABB das meshes
	var aabb := AABB()
	var first := true
	var stack: Array = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var local: AABB = (n as MeshInstance3D).get_aabb()
			var xf: Transform3D = (n as MeshInstance3D).global_transform
			var world_aabb := xf * local
			aabb = world_aabb if first else aabb.merge(world_aabb)
			first = false
	if not first and aabb.size.y > 0.01:
		var k: float = PROP_GLB[name] / aabb.size.y
		inst.scale = Vector3.ONE * k
		inst.position.y = pos.y - aabb.position.y * k
	print("Prop GLB carregado: ", name)
	return true

func _prop_collision(pos: Vector3, rot_y: float, size: Vector3, kind: String) -> StaticBody3D:
	# corpo NA posição/rotação do prop, forma LOCAL (antes a forma levava a
	# posição do mundo e a rotação girava em torno da origem do mapa)
	var body := StaticBody3D.new()
	body.name = "PropCollision_" + kind
	body.set_meta("prop_kind", kind)
	body.position = pos
	body.rotation.y = rot_y
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	shape.position = Vector3(0, size.y / 2.0, 0)
	body.add_child(shape)
	add_child(body)
	return body

func _bed(pos: Vector3, rot_y: float, bloody := false) -> void:
	if _try_prop_glb("cama", pos, rot_y):
		_prop_collision(pos, rot_y, Vector3(2.1, 0.9, 0.95), "cama")
		return
	var g := Node3D.new()
	g.position = pos
	g.rotation.y = rot_y
	add_child(g)
	box(g, Vector3(0, 0.55, 0), Vector3(2.1, 0.18, 0.95), mats.bed)
	box(g, Vector3(-0.15, 0.68, 0), Vector3(1.7, 0.1, 0.9), mats.blood if bloody else mats.sheet, false)
	box(g, Vector3(-0.85, 0.72, 0), Vector3(0.45, 0.12, 0.6), mats.sheet, false)
	for sx in [-1.0, 1.0]:
		for sz in [-0.42, 0.42]:
			_queue_cyl(mats.metal, _local_xf(pos, rot_y, Vector3(sx, 0.3, sz),
				Basis.from_scale(Vector3(0.03, 0.6, 0.03))))
		# grades da cabeceira/peseira
		for k in 5:
			_queue_cyl(mats.metal, _local_xf(pos, rot_y, Vector3(sx, 0.85, -0.4 + k * 0.2),
				Basis.from_scale(Vector3(0.018, 0.65, 0.018))))
		_queue_cyl(mats.metal, _local_xf(pos, rot_y, Vector3(sx, 1.16, 0),
			Basis.from_euler(Vector3(PI / 2, 0, 0)) * Basis.from_scale(Vector3(0.025, 0.9, 0.025))))
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(2.1, 0.9, 0.95)
	shape.shape = bs
	shape.position.y = 0.45
	body.add_child(shape)
	body.name = "PropCollision_cama"
	body.set_meta("prop_kind", "cama")
	g.add_child(body)

func _locker(pos: Vector3, rot_y: float) -> void:
	var g := Node3D.new()
	g.position = pos
	g.rotation.y = rot_y
	add_child(g)
	box(g, Vector3(0, 1.0, 0), Vector3(0.85, 2.0, 0.5), mats.metal)
	box(g, Vector3(0, 1.0, 0.27), Vector3(0.72, 1.86, 0.04), mats.wall_low, false)
	for k in 4:
		_queue_box(mats.dark, pos + Basis(Vector3.UP, rot_y) * Vector3(0, 1.72 - k * 0.09, 0.3),
			Vector3(0.45, 0.035, 0.02), rot_y)
	_queue_box(mats.dark, pos + Basis(Vector3.UP, rot_y) * Vector3(0.28, 1.0, 0.31),
		Vector3(0.05, 0.22, 0.04), rot_y)
	interactables.append({"id": "locker_%d" % interactables.size(), "kind": "locker",
		"node": g, "pos": pos + Vector3(0, 1.0, 0), "label": "Esconder no armário", "taken": false,
		"rot_y": rot_y, "base": pos})

func _table(pos: Vector3, rot_y: float, mat: Material) -> void:
	var g := Node3D.new()
	g.position = pos
	g.rotation.y = rot_y
	add_child(g)
	box(g, Vector3(0, 0.78, 0), Vector3(1.8, 0.07, 0.8), mat)
	for sx in [-0.82, 0.82]:
		for sz in [-0.32, 0.32]:
			box(g, Vector3(sx, 0.38, sz), Vector3(0.06, 0.76, 0.06), mats.metal, false)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.8, 0.85, 0.8)
	shape.shape = bs
	shape.position.y = 0.42
	body.add_child(shape)
	g.add_child(body)

func _build_rooms() -> void:
	# Quarto 101 (início)
	_bed(Vector3(-18.6, 0, -6.6), 0.0)
	_bed(Vector3(-14.2, 0, -6.6), 0.12, true)
	_table(Vector3(-16, 0, -7.4), 0, mats.wood)
	_locker(Vector3(-19.4, 0, -3.2), PI / 2)
	# Quarto 102
	_bed(Vector3(-8.8, 0, 6.6), PI)
	_bed(Vector3(-4.6, 0, 6.6), PI - 0.2)
	_bed(Vector3(-6.6, 0, 3.4), PI / 2)
	# Quarto 103
	_bed(Vector3(-1.8, 0, -6.6), 0.0, true)
	_bed(Vector3(2.6, 0, -6.8), -0.15)
	_locker(Vector3(3.4, 0, -3.0), PI)
	_table(Vector3(0.5, 0, -7.4), 0, mats.wood)
	# Enfermaria
	_bed(Vector3(7.6, 0, 6.6), PI)
	_bed(Vector3(12.4, 0, 6.6), PI, true)
	_table(Vector3(10, 0, 7.3), 0, mats.metal)
	_table(Vector3(7.2, 0, 3.2), PI / 2, mats.metal)
	for k in 4:
		box(self, Vector3(13.6, 0.5 + k * 0.55, 4.2), Vector3(0.7, 0.5, 1.6), mats.metal)
	# Morgue: parede de gavetas procedural (o GLB do Felipe e um armario
	# baixo de gavetinhas, entra como movel extra) + mesas de autopsia
	if _try_prop_glb("gavetas_morgue", Vector3(13.55, 0, -5.6), -PI / 2):
		_prop_collision(Vector3(13.55, 0, -5.6), -PI / 2, Vector3(1.5, 0.8, 0.6), "gavetas_morgue")
	var morgue_glb := false
	if not morgue_glb:
		# banco de gavetas: visual em MultiMesh, colisão única
		var bank := StaticBody3D.new()
		var bank_shape := CollisionShape3D.new()
		var bank_box := BoxShape3D.new()
		bank_box.size = Vector3(6.9, 2.7, 0.9)
		bank_shape.shape = bank_box
		bank_shape.position = Vector3(9.9, 1.35, -7.55)
		bank.add_child(bank_shape)
		add_child(bank)
		var open_shape := CollisionShape3D.new()
		var open_box := BoxShape3D.new()
		open_box.size = Vector3(1.05, 0.68, 0.6)
		open_shape.shape = open_box
		open_shape.position = Vector3(9.3, 1.2, -6.85)
		bank.add_child(open_shape)
	for k in (0 if morgue_glb else 6):
		for row in 3:
			var open_amt := 0.55 if (k == 2 and row == 1) else 0.0
			_queue_box(mats.metal, Vector3(7.0 + k * 1.15, 0.45 + row * 0.75, -7.55 + open_amt),
				Vector3(1.05, 0.68, 0.85))
			_queue_box(mats.dark, Vector3(7.0 + k * 1.15, 0.45 + row * 0.75, -7.1 + open_amt),
				Vector3(0.4, 0.05, 0.05))
	if _try_prop_glb("mesa_cirurgia", Vector3(9.0, 0, -4.6), 0.0):
		_prop_collision(Vector3(9.0, 0, -4.6), 0.0, Vector3(2.0, 0.95, 0.85), "mesa_cirurgia")
	else:
		_table(Vector3(9.0, 0, -4.6), 0, mats.metal)
		box(self, Vector3(9.0, 0.92, -4.6), Vector3(1.7, 0.16, 0.6), mats.sheet, false)
	_table(Vector3(12.2, 0, -4.6), 0.1, mats.metal)
	# Sala de energia: painel de fusíveis + geradores
	var panel := box(self, Vector3(-19.7, 1.5, 5), Vector3(0.35, 1.7, 1.6), mats.rust)
	panel.name = "FusePanel"
	for k in 3:
		var slot := box(self, Vector3(-19.5, 1.85 - k * 0.38, 5), Vector3(0.08, 0.24, 0.5), mats.dark, false, false)
		slot.name = "FuseSlot%d" % k
	interactables.append({"id": "panel", "kind": "panel", "node": panel,
		"pos": Vector3(-19.3, 1.4, 5), "label": "Painel de fusíveis", "taken": false})
	for k in 2:
		box(self, Vector3(-15.5 + k * 2.6, 0.65, 7.0), Vector3(2.2, 1.3, 1.4), mats.metal)
		cyl(self, Vector3(-15.5 + k * 2.6, 1.55, 7.0), 0.28, 0.5, mats.rust)
	# armários no corredor
	_locker(Vector3(-9, 0, 1.62), PI)
	_locker(Vector3(3, 0, 1.62), PI)
	_locker(Vector3(15, 0, -1.62), 0.0)
	_locker(Vector3(-13.5, 0, -1.62), 0.0)
	_wheelchair(Vector3(-5.5, 0, 1.25), 0.5)
	_wheelchair(Vector3(17.5, 0, 1.2), -0.9)
	# macas no corredor
	_table(Vector3(-2, 0, -1.3), 0.05, mats.metal)
	_table(Vector3(12.5, 0, 1.3), -0.04, mats.metal)
	# papéis e manchas de sangue: discos de borda irregular em MultiMesh
	var paper_meshes := [_disc_mesh(11, 0.35), _disc_mesh(12, 0.45), _disc_mesh(13, 0.3)]
	var blood_meshes := [_disc_mesh(21, 0.55), _disc_mesh(22, 0.65), _disc_mesh(23, 0.5)]
	for i in 30:
		var px := rng.randf_range(-19, 19)
		var pz := rng.randf_range(-1.6, 1.6)
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(
			Vector3(rng.randf_range(0.14, 0.2), 1.0, rng.randf_range(0.18, 0.26)))
		_queue_mm("paper%d" % (i % 3), paper_meshes[i % 3], mats.paper,
			Transform3D(basis, Vector3(px, 0.012 + (i % 5) * 0.0007, pz)))
	for i in 12:
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(
			Vector3(rng.randf_range(0.3, 0.75), 1.0, rng.randf_range(0.22, 0.5)))
		_queue_mm("blood%d" % (i % 3), blood_meshes[i % 3], mats.blood,
			Transform3D(basis, Vector3(rng.randf_range(-18, 18), 0.01 + (i % 4) * 0.0007,
				rng.randf_range(-1.5, 1.5))))
	# janelas gradeadas (fundo escuro) nas salas
	for wx in [-16.0, -6.5, 10.0]:
		_window(Vector3(wx, 2.0, 7.85), 0)
	for wx in [-16.0, 0.5, 10.0]:
		_window(Vector3(wx, 2.0, -7.85), PI)

func _window(pos: Vector3, rot_y: float) -> void:
	var g := Node3D.new()
	g.position = pos
	g.rotation.y = rot_y
	add_child(g)
	box(g, Vector3.ZERO, Vector3(1.6, 1.5, 0.06), mats.dark, false, false)
	for k in 5:
		_queue_cyl(mats.rust, _local_xf(pos, rot_y, Vector3(-0.64 + k * 0.32, 0, 0.06),
			Basis.from_scale(Vector3(0.02, 1.5, 0.02))))
	_queue_box(mats.wood, pos + Basis(Vector3.UP, rot_y) * Vector3(0, 0.78, 0.05),
		Vector3(1.7, 0.08, 0.1), rot_y)
	_queue_box(mats.wood, pos + Basis(Vector3.UP, rot_y) * Vector3(0, -0.78, 0.05),
		Vector3(1.7, 0.08, 0.1), rot_y)

func _wheelchair(pos: Vector3, rot_y: float) -> void:
	if _try_prop_glb("cadeira_rodas", pos, rot_y):
		_prop_collision(pos, rot_y, Vector3(0.8, 1.0, 0.65), "cadeira_rodas")
		return
	var g := Node3D.new()
	g.position = pos
	g.rotation.y = rot_y
	add_child(g)
	box(g, Vector3(0, 0.48, 0), Vector3(0.55, 0.06, 0.5), mats.dark)
	box(g, Vector3(-0.28, 0.85, 0), Vector3(0.06, 0.75, 0.5), mats.dark)
	for sz in [-0.3, 0.3]:
		var wheel := cyl(g, Vector3(-0.12, 0.34, sz), 0.34, 0.04, mats.rust, Vector3(PI / 2, 0, 0))
		wheel.scale = Vector3(1, 1, 1)
		cyl(g, Vector3(0.32, 0.11, sz * 0.8), 0.11, 0.04, mats.metal, Vector3(PI / 2, 0, 0))
		box(g, Vector3(0.05, 0.68, sz), Vector3(0.55, 0.04, 0.05), mats.metal, false)
	box(g, Vector3(0.42, 0.16, 0), Vector3(0.25, 0.04, 0.45), mats.metal, false)

func _build_props() -> void:
	pass

# ---------------------------------------------------------------- luzes
func _ceiling_light(pos: Vector3, flicker: bool, energy := 0.85) -> void:
	_queue_box(mats.metal, pos + Vector3(0, 0.12, 0), Vector3(1.3, 0.09, 0.35))
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	_queue_mm("bulb", _unit_box, mats.lamp_off,
		Transform3D(Basis.from_scale(Vector3(1.2, 0.05, 0.26)), pos))
	var omni := OmniLight3D.new()
	omni.position = pos + Vector3(0, -0.25, 0)
	omni.light_color = Color(0.85, 0.92, 0.85)
	omni.light_energy = 0.0
	omni.omni_range = 9.0
	omni.omni_attenuation = 1.15
	omni.shadow_enabled = false
	omni.visible = false  # desligada não custa nada no Compatibility
	omni.distance_fade_enabled = true
	omni.distance_fade_begin = 13.0
	omni.distance_fade_length = 6.0
	add_child(omni)
	var entry := {"light": omni, "flicker": flicker, "energy": energy, "seed": rng.randf() * 100.0}
	ceiling_lights.append(entry)
	if flicker:
		flicker_lights.append(entry)

func _build_lights() -> void:
	for x in [-16.0, -8.0, 0.0, 8.0, 16.0]:
		_ceiling_light(Vector3(x, WALL_H - 0.15, 0), x == -8.0 or x == 8.0, 0.95)
	for id in ROOMS:
		var r: Dictionary = ROOMS[id]
		var rect: Rect2 = r.rect
		_ceiling_light(Vector3(rect.get_center().x, WALL_H - 0.15, rect.get_center().y), id == "morgue", 0.8)
	# luz vermelha de emergência no corredor (sempre acesa, fraca)
	for x in [-19.0, 19.0]:
		var red := OmniLight3D.new()
		red.position = Vector3(x, 2.9, 0)
		red.light_color = Color(1.0, 0.15, 0.1)
		red.light_energy = 0.55
		red.omni_range = 7.0
		red.distance_fade_enabled = true
		red.distance_fade_begin = 12.0
		red.distance_fade_length = 6.0
		add_child(red)
		box(self, Vector3(x, 3.0, 0), Vector3(0.18, 0.12, 0.18), mats.red_light, false, false)

func set_power(on: bool) -> void:
	power_on = on
	for e in ceiling_lights:
		e.light.light_energy = e.energy * 0.78 if on else 0.0
		e.light.visible = on
	if bulb_mmi:
		bulb_mmi.material_override = mats.lamp_on if on else mats.lamp_off
	var el := get_node_or_null("ElevatorLight")
	if el:
		el.mesh.material = mats.lamp_on if on else mats.red_light

func _process(_delta: float) -> void:
	if not power_on:
		return
	var t := Time.get_ticks_msec() / 1000.0
	for e in flicker_lights:
		var n := sin(t * 47.0 + e.seed) * sin(t * 31.0 + e.seed * 2.0)
		var drop := 0.25 if n > 0.86 else 1.0
		e.light.light_energy = e.energy * 0.78 * drop * (0.92 + 0.08 * sin(t * 90.0 + e.seed))

# ---------------------------------------------------------------- itens
func _item(id: String, kind: String, pos: Vector3, label: String, build: Callable) -> void:
	var g := Node3D.new()
	g.position = pos
	add_child(g)
	build.call(g)
	# sem luz própria por item: material emissivo já chama atenção e
	# economiza luzes simultâneas no celular fraco
	interactables.append({"id": id, "kind": kind, "node": g, "pos": pos,
		"label": label, "taken": false, "base_y": pos.y, "phase": rng.randf() * TAU})

func _build_items() -> void:
	var fuse_build := func(g: Node3D) -> void:
		cyl(g, Vector3.ZERO, 0.055, 0.34, mats.fuse_glow, Vector3(0, 0, PI / 2))
		cyl(g, Vector3(-0.19, 0, 0), 0.07, 0.06, mats.metal, Vector3(0, 0, PI / 2))
		cyl(g, Vector3(0.19, 0, 0), 0.07, 0.06, mats.metal, Vector3(0, 0, PI / 2))
	_item("fuse1", "fuse", Vector3(9.0, 1.15, -4.6), "Pegar fusível (Morgue)", fuse_build)
	_item("fuse2", "fuse", Vector3(0.5, 1.0, -7.4), "Pegar fusível (Quarto 103)", fuse_build)
	_item("fuse3", "fuse", Vector3(-6.6, 0.95, 3.4), "Pegar fusível (Quarto 102)", fuse_build)
	var key_build := func(g: Node3D) -> void:
		cyl(g, Vector3(-0.14, 0, 0), 0.09, 0.03, mats.key_glow, Vector3(PI / 2, 0, 0))
		box(g, Vector3(0.05, 0, 0), Vector3(0.3, 0.045, 0.03), mats.key_glow, false, false)
		box(g, Vector3(0.16, -0.06, 0), Vector3(0.05, 0.1, 0.03), mats.key_glow, false, false)
		box(g, Vector3(0.08, -0.05, 0), Vector3(0.05, 0.08, 0.03), mats.key_glow, false, false)
	_item("key", "key", Vector3(10, 1.05, 7.3), "Pegar chave do elevador", key_build)
	var bat_build := func(g: Node3D) -> void:
		cyl(g, Vector3.ZERO, 0.05, 0.22, mats.battery)
		cyl(g, Vector3(0, 0.13, 0), 0.025, 0.04, mats.metal)
	_item("bat1", "battery", Vector3(-16, 1.0, -7.4), "Pegar pilha", bat_build)
	_item("bat2", "battery", Vector3(12.4, 0.95, 6.6), "Pegar pilha", bat_build)
	_item("bat3", "battery", Vector3(-13.0, 0.35, 1.4), "Pegar pilha", bat_build)
	_item("bat4", "battery", Vector3(16.5, 0.35, -1.4), "Pegar pilha", bat_build)
	_item("bat5", "battery", Vector3(7.2, 1.0, 3.2), "Pegar pilha", bat_build)
	_item("bat6", "battery", Vector3(-15.5, 1.45, 7.0), "Pegar pilha", bat_build)
	# botão do elevador
	interactables.append({"id": "elevator", "kind": "elevator", "node": null,
		"pos": Vector3(19.6, 1.3, 1.6), "label": "Chamar o elevador", "taken": false})
	box(self, Vector3(19.85, 1.3, 1.6), Vector3(0.1, 0.35, 0.22), mats.metal, false)
	box(self, Vector3(19.78, 1.3, 1.6), Vector3(0.05, 0.1, 0.1), mats.red_light, false, false)

func animate_items(t: float) -> void:
	for it in interactables:
		if it.kind in ["fuse", "key", "battery"] and not it.taken and it.node:
			it.node.position.y = it.base_y + sin(t * 2.2 + it.phase) * 0.05
			it.node.rotation.y = t * 1.4 + it.phase

func respawn_batteries() -> int:
	# pilhas voltam com o tempo: lanterna nunca fica sem recurso pra sempre
	var n := 0
	for it in interactables:
		if it.kind == "battery" and it.taken:
			it.taken = false
			if it.node:
				it.node.visible = true
			n += 1
	return n

func open_elevator(amount: float) -> void:
	amount = clampf(amount, 0.0, 1.0)
	# amount 0 fechado, 1 aberto
	elevator_doors[0].position.z = -0.5 - amount * 0.92
	elevator_doors[1].position.z = 0.5 + amount * 0.92

# ---------------------------------------------------------------- navegação
func _build_nav() -> void:
	# nós do corredor
	for x in range(-18, 19, 4):
		_add_nav(Vector3(x, 0, 0))
	_add_nav(Vector3(19, 0, 0))
	# portas e centros das salas
	for id in ROOMS:
		var r: Dictionary = ROOMS[id]
		var rect: Rect2 = r.rect
		var door := _add_nav(Vector3(r.door_x, 0, r.side * 1.2))
		var inside := _add_nav(Vector3(r.door_x, 0, r.side * 3.2))
		var center := _add_nav(Vector3(rect.get_center().x, 0, rect.get_center().y))
		_link(door, inside)
		_link(inside, center)
		_link(door, _nearest_nav(Vector3(r.door_x, 0, 0), door))
	# corredor em cadeia
	var corridor: Array = []
	for i in nav_nodes.size():
		if absf(nav_nodes[i].z) < 0.1:
			corridor.append(i)
	corridor.sort_custom(func(a, b): return nav_nodes[a].x < nav_nodes[b].x)
	for i in corridor.size() - 1:
		_link(corridor[i], corridor[i + 1])

func _add_nav(p: Vector3) -> int:
	nav_nodes.append(p)
	nav_edges.append([])
	return nav_nodes.size() - 1

func _link(a: int, b: int) -> void:
	if a == b:
		return
	if not nav_edges[a].has(b):
		nav_edges[a].append(b)
	if not nav_edges[b].has(a):
		nav_edges[b].append(a)

func _nearest_nav(p: Vector3, exclude := -1) -> int:
	var best := -1
	var bd := INF
	for i in nav_nodes.size():
		if i == exclude:
			continue
		var d := nav_nodes[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	return best

func find_path(from: Vector3, to: Vector3) -> Array[Vector3]:
	var start := _nearest_nav(from)
	var goal := _nearest_nav(to)
	if start == goal:
		return [to]
	var prev := {}
	var queue: Array[int] = [start]
	prev[start] = -1
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		if cur == goal:
			break
		for nb in nav_edges[cur]:
			if not prev.has(nb):
				prev[nb] = cur
				queue.append(nb)
	if not prev.has(goal):
		return [to]
	var path: Array[Vector3] = []
	var cur := goal
	while cur != -1:
		path.push_front(nav_nodes[cur])
		cur = prev[cur]
	path.append(to)
	return path
