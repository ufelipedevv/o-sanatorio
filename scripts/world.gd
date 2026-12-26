extends Node3D
## Constrói o sanatório inteiro por código (paredes, salas, props, luzes,
## itens, armários, elevador) e expõe pontos de interesse + grafo de navegação.
## Escalável: novas salas/props entram aqui ou em cenas filhas.
##
## Passe visual v0.6 (feedback do Felipe: "gráficos estão muito ruins", moto
## g05 a 30->28 FPS): texturas procedurais ricas por superfície (reboco com
## escorrido/descascado, azulejo verde brilhante, piso xadrez gasto, forro
## com infiltração), mipmaps em tudo (sem shimmer), paredes em pedaços de
## ~3,4m via MultiMesh (densidade de textura consistente + 1 draw call),
## rodapé/moldura/corrimão/cartazes/portas abertas e luzes com cor por sala.
## Orçamento: mesmo nº de luzes reais, draw calls MENOR que a v0.5 (mesas,
## armários, tubos e janelas viraram MultiMesh).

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
var bulb_mmis: Array = []  # v0.9.1: bulbs fatiados por região (culling)
# v0.9 capítulo 2: subsolo deslocado +100 em X (mesmo shell, outro andar)
const BX := 100.0
var basement_lights: Array = []
var water_mesh: MeshInstance3D = null
var flood_gate_body: StaticBody3D = null
var drained := false
var placed_musicbox: MeshInstance3D = null
var _unit_box: BoxMesh = null
var _unit_cyl: CylinderMesh = null
# campos de ruído compartilhados (gerados 1x em C++ via get_image e reusados
# por todas as texturas com deslocamentos diferentes: carga mais rápida)
var _f_blotch: PackedByteArray
var _f_grain: PackedByteArray
var _f_stain: PackedByteArray

const ROOMS := {
	"quarto101": {"rect": Rect2(-20, -8, 8, 6), "door_x": -16.0, "side": -1, "name": "Quarto 101"},
	"energia": {"rect": Rect2(-20, 2, 8, 6), "door_x": -16.0, "side": 1, "name": "Sala de Energia"},
	"quarto102": {"rect": Rect2(-10, 2, 7, 6), "door_x": -6.5, "side": 1, "name": "Quarto 102"},
	"quarto103": {"rect": Rect2(-3, -8, 7, 6), "door_x": 0.5, "side": -1, "name": "Quarto 103"},
	"enfermaria": {"rect": Rect2(6, 2, 8, 6), "door_x": 10.0, "side": 1, "name": "Enfermaria"},
	"morgue": {"rect": Rect2(6, -8, 8, 6), "door_x": 10.0, "side": -1, "name": "Morgue"},
	# v0.7 expansão: bolsão norte que era parede cega vira a Ala Infantil
	"ala_infantil": {"rect": Rect2(-3, 2, 9, 6), "door_x": -1.0, "side": 1, "name": "Ala Infantil"},
}

func _ready() -> void:
	rng.seed = 10133
	_make_materials()
	_build_shell()
	_build_rooms()
	_build_props()
	_build_lights()
	_build_items()
	_build_basement()
	_build_nav()
	_flush_multimesh()

# ---------------------------------------------------------------- materiais
# Pintores procedurais: cada superfície tem padrão próprio (não é mais o
# mesmo ruído genérico em tudo). Campos de ruído vêm de FastNoiseLite
# get_image (C++), combinados num loop de bytes; mipmaps ligados pra não
# cintilhar de longe nem estourar o cache de textura do celular.
func _field(size: int, freq: float, octaves := 4) -> PackedByteArray:
	var n := FastNoiseLite.new()
	n.seed = rng.randi()
	n.frequency = freq
	n.fractal_octaves = octaves
	return n.get_image(size, size).get_data()

func _tex(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _img_from(data: PackedByteArray, w: int, h: int) -> Image:
	return Image.create_from_data(w, h, false, Image.FORMAT_RGB8, data)

# Reboco velho: manchas, escorrido do teto, descascado, sujeira embaixo.
# A textura cobre a altura inteira da parede (uv y=1): topo escuro, faixa
# do corrimão, rodapé de sujeira atrás do azulejo. Tileável na horizontal
# por mistura espelhada do campo de manchas.
func _tex_wall() -> ImageTexture:
	var s := 512
	var data := PackedByteArray()
	data.resize(s * s * 3)
	# escorridos: força e comprimento por coluna (com volta p/ tilear)
	var drip_amt := PackedFloat32Array()
	drip_amt.resize(s)
	var drip_len := PackedInt32Array()
	drip_len.resize(s)
	var drip_top := PackedInt32Array()
	drip_top.resize(s)
	for d in 18:
		var cx := rng.randi_range(0, s - 1)
		var w := rng.randi_range(2, 7)
		var amt := rng.randf_range(0.10, 0.30)
		var length := rng.randi_range(90, 400)
		var top := rng.randi_range(0, 60)
		for dx in range(-w, w + 1):
			var x := (cx + dx + s) % s
			var a := amt * (1.0 - absf(dx) / (w + 1.0))
			if a > drip_amt[x]:
				drip_amt[x] = a
				drip_len[x] = length
				drip_top[x] = top
	var stain_x := PackedInt32Array()
	stain_x.resize(s)
	for x in s:
		stain_x[x] = (x + 173) & 511
	var i := 0
	for y in s:
		var vgrad := 0.80 + 0.20 * clampf(y / 70.0, 0.0, 1.0)  # sombra do teto
		if y > 400:
			vgrad *= 1.0 - 0.38 * (y - 400) / 112.0  # sujeira de baixo
		if absi(y - 118) < 2:
			vgrad *= 0.87  # linha da moldura antiga
		elif y == 121:
			vgrad *= 1.07
		var scuff_zone := y >= 328 and y <= 354  # altura do corrimão/maca
		var row := y * s
		var stain_row := ((y + 211) & 511) * s
		for x in s:
			var idx := row + x
			var b := lerpf(_f_blotch[idx], _f_blotch[row + 511 - x], x * 0.001957) * 0.003922
			var g := _f_grain[idx] * 0.003922
			var st := _f_stain[stain_row + stain_x[x]] * 0.003922
			var v := vgrad * (0.86 + (b - 0.5) * 0.34 + (g - 0.5) * 0.13)
			# base creme envelhecido -> mancha verde-acinzentada
			var t := clampf((st - 0.55) * 2.2, 0.0, 1.0) * 0.55
			var r := 172.0 - 60.0 * t
			var gg := 163.0 - 43.0 * t
			var bb := 140.0 - 38.0 * t
			if b > 0.78:  # descascado: aparece o reboco cru
				var p := clampf((b - 0.78) * 5.0, 0.0, 0.7)
				r += (98.0 - r) * p
				gg += (90.0 - gg) * p
				bb += (78.0 - bb) * p
			elif b > 0.758:
				v *= 0.90  # borda do descascado
			var da := drip_amt[x]
			if da > 0.0 and y >= drip_top[x] and y < drip_top[x] + drip_len[x]:
				var f := 1.0 - float(y - drip_top[x]) / drip_len[x]
				v *= 1.0 - da * f
				gg *= 1.0 - da * f * 0.3  # escorrido esverdeado
			if scuff_zone and g > 0.80:
				v *= 0.72  # marcas de maca/cadeira na parede
			data[i] = int(r * v)
			data[i + 1] = int(gg * v)
			data[i + 2] = int(bb * v)
			i += 3
	var img := _img_from(data, s, s)
	# rachaduras: passeios aleatórios descendo
	for c in 6:
		var px := rng.randi_range(20, s - 20)
		var py := rng.randi_range(0, 120)
		var steps := rng.randi_range(70, 200)
		for k in steps:
			if px < 1 or px >= s - 1 or py >= s - 1:
				break
			img.set_pixel(px, py, Color(0.24, 0.23, 0.20))
			img.set_pixel(px, py + 1, Color(0.28, 0.27, 0.24))
			if rng.randf() < 0.35:
				px += rng.randi_range(-1, 1)
			py += 1
	return _tex(img)

# Azulejo verde hospitalar (faixa inferior): rejunte, brilho de esmalte,
# variação por peça, lascas e sujeira de esfregão embaixo.
func _tex_tiles() -> ImageTexture:
	var s := 512
	var data := PackedByteArray()
	data.resize(s * s * 3)
	var tile_var := PackedFloat32Array()
	for k in 32:
		tile_var.append(rng.randf_range(0.86, 1.12))
	var blotch_x := PackedInt32Array()
	blotch_x.resize(s)
	for x in s:
		blotch_x[x] = (x + 301) & 511
	var i := 0
	for y in s:
		var ty := y >> 7  # 4 fileiras de 128px = 1,1m
		var ly := y & 127
		var bottom_grime := 1.0 - 0.32 * clampf((y - 380) / 132.0, 0.0, 1.0)
		var row := y * s
		var blotch_row := ((y + 97) & 511) * s
		var glaze := 1.10 - 0.18 * ly / 128.0
		for x in s:
			var b := _f_blotch[blotch_row + blotch_x[x]] * 0.003922
			var g := _f_grain[row + x] * 0.003922
			var lx := x & 63  # 8 colunas de 64px
			var r: float
			var gg: float
			var bb: float
			if lx < 3 or ly < 3:  # rejunte
				var v := (0.75 + g * 0.5) * bottom_grime
				r = 66.0 * v
				gg = 72.0 * v
				bb = 66.0 * v
			else:
				var v := tile_var[ty * 8 + (x >> 6)] * bottom_grime * glaze
				v *= 0.84 + b * 0.32 + (g - 0.5) * 0.10
				if lx < 7 or ly < 7:
					v *= 1.08  # bisel pegando luz (suave: sem grade de bloco)
				elif lx > 57 or ly > 121:
					v *= 0.88
				r = 52.0 * v
				gg = 78.0 * v
				bb = 70.0 * v
				if g > 0.95 and b > 0.55:  # lasca: cerâmica clara
					r = 148.0
					gg = 150.0
					bb = 138.0
				elif b < 0.28:  # mancha marrom escorrida
					var t := (0.28 - b) * 1.8
					r += (92.0 - r) * t
					gg += (74.0 - gg) * t
					bb += (50.0 - bb) * t
			data[i] = int(r)
			data[i + 1] = int(gg)
			data[i + 2] = int(bb)
			i += 3
	return _tex(_img_from(data, s, s))

# Piso vinílico xadrez gasto (peças de 0,5m): marfim sujo x ardósia
# esverdeada, rejunte encardido, riscos e manchas.
func _tex_floor() -> ImageTexture:
	var s := 512
	var data := PackedByteArray()
	data.resize(s * s * 3)
	var tile_var := PackedFloat32Array()
	for k in 64:
		tile_var.append(rng.randf_range(0.88, 1.08))
	var blotch_x := PackedInt32Array()
	blotch_x.resize(s)
	for x in s:
		blotch_x[x] = (x + 389) & 511
	var edge_f := PackedFloat32Array()
	for d in 64:
		var de := mini(d, 63 - d)
		edge_f.append(0.86 + 0.14 * de / 7.0 if de < 7 else 1.0)
	var i := 0
	for y in s:
		var ty := y >> 6
		var ly := y & 63
		var row := y * s
		var blotch_row := ((y + 53) & 511) * s
		var grain_row := ((y + 171) & 511) * s
		var ef_y := edge_f[ly]
		for x in s:
			var b := _f_blotch[blotch_row + blotch_x[x]] * 0.003922
			var g := _f_grain[grain_row + x] * 0.003922
			var lx := x & 63
			var r: float
			var gg: float
			var bb: float
			if lx < 2 or ly < 2:
				var v := 0.7 + g * 0.6
				r = 74.0 * v
				gg = 74.0 * v
				bb = 68.0 * v
			else:
				var dark := ((x >> 6) + ty) & 1 == 1
				var v := tile_var[ty * 8 + (x >> 6)]
				v *= 0.86 + g * 0.26  # granulado do vinílico
				v *= 0.84 + b * 0.32  # desgaste em manchas
				v *= minf(edge_f[lx], ef_y)  # encardido na borda
				if g < 0.11:
					v *= 0.68  # risco/sujeira pontual
				elif g > 0.94:
					v *= 1.13
				if dark:
					r = 92.0 * v
					gg = 102.0 * v
					bb = 96.0 * v
				else:
					r = 128.0 * v
					gg = 124.0 * v
					bb = 112.0 * v
				var st := _f_stain[row + x] * 0.003922
				var t := clampf((st - 0.62) * 2.5, 0.0, 1.0) * 0.5
				if t > 0.0:  # mancha marrom antiga
					r += (98.0 - r) * t
					gg += (80.0 - gg) * t
					bb += (56.0 - bb) * t
			data[i] = int(r)
			data[i + 1] = int(gg)
			data[i + 2] = int(bb)
			i += 3
	return _tex(_img_from(data, s, s))

# Forro de placas acústicas (0,6m) com perfil metálico e infiltração.
func _tex_ceil() -> ImageTexture:
	var s := 256
	var data := PackedByteArray()
	data.resize(s * s * 3)
	var stains := [[60.0, 70.0, 2025.0], [196.0, 166.0, 3600.0], [151.0, 39.0, 900.0]]
	var i := 0
	for y in s:
		var ly := y & 63
		for x in s:
			var b := _f_blotch[((y * 2 + 271) & 511) * 512 + ((x * 2 + 61) & 511)] / 255.0
			var g := _f_grain[(y * 2) * 512 + x * 2] / 255.0
			var lx := x & 63
			var r: float
			var gg: float
			var bb: float
			if lx < 2 or ly < 2:  # perfil T
				var v := 0.8 + g * 0.4
				r = 104.0 * v
				gg = 104.0 * v
				bb = 98.0 * v
			else:
				var v := 0.82 + b * 0.30 + (g - 0.5) * 0.08
				if g > 0.92:
					v *= 0.78  # furinhos da placa acústica
				r = 150.0 * v
				gg = 148.0 * v
				bb = 140.0 * v
				for stn in stains:
					var dx: float = x - stn[0]
					var dy: float = y - stn[1]
					var q: float = (dx * dx + dy * dy) / stn[2]
					if q < 1.0:
						var t: float = (1.0 - q) * 0.35
						r = lerpf(r, 152.0, t)
						gg = lerpf(gg, 124.0, t)
						bb = lerpf(bb, 86.0, t)
						if q > 0.58 and q < 0.88:  # anel da infiltração
							r *= 0.86
							gg *= 0.85
							bb *= 0.84
			data[i] = int(r)
			data[i + 1] = int(gg)
			data[i + 2] = int(bb)
			i += 3
	return _tex(_img_from(data, s, s))

# Metal escovado com pontos de ferrugem (armários, gavetas, elevador).
func _tex_metal() -> ImageTexture:
	var s := 256
	var data := PackedByteArray()
	data.resize(s * s * 3)
	var i := 0
	for y in s:
		for x in s:
			var b := _f_blotch[(y * 2) * 512 + x * 2] / 255.0
			var brush := _f_grain[x * 2] / 255.0  # fio vertical por coluna
			var g := _f_grain[((y * 2 + 300) & 511) * 512 + x * 2] / 255.0
			var v := 0.86 + brush * 0.22 + (b - 0.5) * 0.22 + (g - 0.5) * 0.08
			var r := 130.0 * v
			var gg := 138.0 * v
			var bb := 144.0 * v
			if b > 0.70:  # ferrugem nascendo
				var t := clampf((b - 0.70) * 2.6, 0.0, 0.55)
				r = lerpf(r, 112.0, t)
				gg = lerpf(gg, 68.0, t)
				bb = lerpf(bb, 42.0, t)
			data[i] = int(r)
			data[i + 1] = int(gg)
			data[i + 2] = int(bb)
			i += 3
	var img := _img_from(data, s, s)
	for k in 9:  # riscos
		var py := rng.randi_range(0, s - 1)
		var px := rng.randi_range(0, s - 60)
		img.fill_rect(Rect2i(px, py, rng.randi_range(14, 42), 1), Color(0.58, 0.61, 0.64))
	return _tex(img)

func _tex_rust() -> ImageTexture:
	var s := 256
	var data := PackedByteArray()
	data.resize(s * s * 3)
	var i := 0
	for y in s:
		for x in s:
			var b := _f_blotch[((y * 2 + 140) & 511) * 512 + ((x * 2 + 220) & 511)] / 255.0
			var g := _f_grain[((y * 2 + 40) & 511) * 512 + x * 2] / 255.0
			var v := 0.78 + g * 0.44
			var r := lerpf(62.0, 130.0, b) * v
			var gg := lerpf(40.0, 74.0, b) * v
			var bb := lerpf(28.0, 42.0, b) * v
			if g < 0.16:
				r *= 0.55
				gg *= 0.55
				bb *= 0.55
			data[i] = int(r)
			data[i + 1] = int(gg)
			data[i + 2] = int(bb)
			i += 3
	return _tex(_img_from(data, s, s))

# Madeira escura envernizada (batentes, portas, corrimão, mesas).
func _tex_wood() -> ImageTexture:
	var s := 256
	var data := PackedByteArray()
	data.resize(s * s * 3)
	var i := 0
	for y in s:
		for x in s:
			var b := _f_blotch[(y * 2) * 512 + ((x * 2 + 90) & 511)] / 255.0
			var g := _f_grain[((y * 2 + 420) & 511) * 512 + x * 2] / 255.0
			var band := sin((x + b * 36.0) * 0.42) * 0.5 + 0.5
			var v := 0.74 + band * 0.34 + (g - 0.5) * 0.10
			if y & 63 < 3:
				v *= 0.55  # emenda das tábuas
			data[i] = int(108.0 * v)
			data[i + 1] = int(76.0 * v)
			data[i + 2] = int(50.0 * v)
			i += 3
	return _tex(_img_from(data, s, s))

# Lençol/cortina: faixa azul de hospital, manchas amareladas.
func _tex_sheet() -> ImageTexture:
	var s := 256
	var data := PackedByteArray()
	data.resize(s * s * 3)
	var i := 0
	for y in s:
		for x in s:
			var b := _f_blotch[((y * 2 + 330) & 511) * 512 + ((x * 2 + 150) & 511)] / 255.0
			var g := _f_grain[(y * 2) * 512 + x * 2] / 255.0
			var v := 0.88 + (b - 0.5) * 0.20 + (g - 0.5) * 0.07
			var r := 182.0 * v
			var gg := 182.0 * v
			var bb := 172.0 * v
			if x & 63 < 10:
				r = 148.0 * v
				gg = 164.0 * v
				bb = 174.0 * v
			var t := clampf((b - 0.64) * 2.4, 0.0, 1.0) * 0.45
			if t > 0.0:
				r = lerpf(r, 168.0, t)
				gg = lerpf(gg, 148.0, t)
				bb = lerpf(bb, 104.0, t)
			data[i] = int(r)
			data[i + 1] = int(gg)
			data[i + 2] = int(bb)
			i += 3
	return _tex(_img_from(data, s, s))

# Colchão com listras finas (cama procedural de reserva).
func _tex_bed() -> ImageTexture:
	var s := 256
	var data := PackedByteArray()
	data.resize(s * s * 3)
	var i := 0
	for y in s:
		for x in s:
			var b := _f_blotch[((y * 2 + 60) & 511) * 512 + ((x * 2 + 400) & 511)] / 255.0
			var v := 0.86 + (b - 0.5) * 0.24
			var r := 164.0 * v
			var gg := 162.0 * v
			var bb := 150.0 * v
			if x & 15 < 3:
				r = 128.0 * v
				gg = 140.0 * v
				bb = 150.0 * v
			data[i] = int(r)
			data[i + 1] = int(gg)
			data[i + 2] = int(bb)
			i += 3
	return _tex(_img_from(data, s, s))

# Papel impresso (folhas no chão, etiquetas das gavetas).
func _tex_paper() -> ImageTexture:
	var img := Image.create(128, 128, false, Image.FORMAT_RGB8)
	img.fill(Color(0.78, 0.75, 0.67))
	img.fill_rect(Rect2i(0, 0, 128, 16), Color(0.30, 0.36, 0.42))
	img.fill_rect(Rect2i(10, 5, 52, 6), Color(0.82, 0.84, 0.82))
	for row in 9:
		var w := rng.randi_range(58, 106)
		img.fill_rect(Rect2i(10, 26 + row * 10, w, 3), Color(0.36, 0.36, 0.35))
	for a in 40:  # carimbo vermelho
		var ang := TAU * a / 40.0
		for rr in [12, 13]:
			img.set_pixel(94 + int(cos(ang) * rr), 100 + int(sin(ang) * rr), Color(0.62, 0.20, 0.17))
	return _tex(img)

# Mancha de sangue com centro escuro e borda mais viva.
func _tex_blood() -> ImageTexture:
	var s := 128
	var data := PackedByteArray()
	data.resize(s * s * 3)
	var i := 0
	for y in s:
		for x in s:
			var dx := x - 64
			var dy := y - 64
			var q := clampf((dx * dx + dy * dy) / 4096.0, 0.0, 1.0)
			var b := _f_blotch[(y * 4) * 512 + x * 4] / 255.0
			var v := 0.8 + b * 0.4
			data[i] = int(lerpf(80.0, 132.0, q) * v)
			data[i + 1] = int(lerpf(10.0, 22.0, q) * v)
			data[i + 2] = int(lerpf(10.0, 20.0, q) * v)
			i += 3
	return _tex(_img_from(data, s, s))

# Faixa zebrada de alerta (gerador, tubulação, painel).
func _tex_hazard() -> ImageTexture:
	var s := 128
	var data := PackedByteArray()
	data.resize(s * s * 3)
	var i := 0
	for y in s:
		for x in s:
			var g := _f_grain[(y * 4) * 512 + x * 4] / 255.0
			var v := 0.82 + g * 0.3
			if (x + y) & 31 < 16:
				data[i] = int(196.0 * v)
				data[i + 1] = int(152.0 * v)
				data[i + 2] = int(42.0 * v)
			else:
				data[i] = int(34.0 * v)
				data[i + 1] = int(33.0 * v)
				data[i + 2] = int(31.0 * v)
			i += 3
	return _tex(_img_from(data, s, s))

# Cartazes de época: cruz vermelha, exame de vista, alerta.
func _tex_poster(kind: String) -> ImageTexture:
	var w := 256
	var h := 384
	var data := PackedByteArray()
	data.resize(w * h * 3)
	var i := 0
	for y in h:
		for x in w:
			var b := _f_blotch[((y + 40) & 511) * 512 + ((x + 210) & 511)] / 255.0
			var g := _f_grain[((y + 300) & 511) * 512 + x] / 255.0
			var v := 0.86 + (b - 0.5) * 0.22 + (g - 0.5) * 0.08
			if x < 8 or x >= w - 8 or y < 8 or y >= h - 8:
				v *= 0.72  # borda encardida
			data[i] = int(192.0 * v)
			data[i + 1] = int(182.0 * v)
			data[i + 2] = int(156.0 * v)
			i += 3
	var img := _img_from(data, w, h)
	var ink := Color(0.16, 0.15, 0.14)
	img.fill_rect(Rect2i(14, 14, w - 28, 3), ink)
	img.fill_rect(Rect2i(14, h - 17, w - 28, 3), ink)
	match kind:
		"cross":
			var red := Color(0.58, 0.14, 0.12)
			img.fill_rect(Rect2i(108, 52, 40, 156), red)
			img.fill_rect(Rect2i(62, 102, 132, 40), red)
			img.fill_rect(Rect2i(34, 230, 188, 22), ink)
			for row in 4:
				img.fill_rect(Rect2i(44, 270 + row * 24, rng.randi_range(120, 168), 10), ink)
		"eye":
			img.fill_rect(Rect2i(32, 28, 192, 20), ink)
			var y := 70
			var size := 36
			while size >= 8 and y < h - 40:
				var x := 128 - size * 2
				for k in 4:
					img.fill_rect(Rect2i(x + k * size, y, size - 6, size - 4), ink)
				y += size + 16
				size = int(size * 0.76)
		"warn":
			img.fill_rect(Rect2i(14, 14, w - 28, 58), Color(0.76, 0.62, 0.20))
			img.fill_rect(Rect2i(48, 32, 160, 20), ink)
			# triângulo de alerta
			for row in 110:
				var half := int(row * 0.62)
				img.fill_rect(Rect2i(128 - half, 104 + row, half * 2, 1), ink)
			for row in 84:
				var half := int(row * 0.62)
				img.fill_rect(Rect2i(128 - half, 122 + row, half * 2, 1), Color(0.76, 0.70, 0.58))
			img.fill_rect(Rect2i(121, 138, 14, 44), ink)
			img.fill_rect(Rect2i(121, 192, 14, 14), ink)
			for row in 3:
				img.fill_rect(Rect2i(44, 246 + row * 26, rng.randi_range(120, 168), 11), ink)
	return _tex(img)

# Relógio de parede parado (ponteiros desenhados).
func _tex_clock() -> ImageTexture:
	var s := 128
	var img := Image.create(s, s, false, Image.FORMAT_RGB8)
	img.fill(Color(0.10, 0.10, 0.10))
	for y in s:
		for x in s:
			var dx := x - 64
			var dy := y - 64
			if dx * dx + dy * dy < 3600:
				img.set_pixel(x, y, Color(0.80, 0.80, 0.76))
	for k in 12:
		var ang := TAU * k / 12.0
		for rr in range(48, 59):
			for off in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)]:
				img.set_pixel(64 + int(cos(ang) * rr) + off.x, 64 + int(sin(ang) * rr) + off.y, Color(0.12, 0.12, 0.12))
	# ponteiros parados às 11h10
	for t in 34:
		for off in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			img.set_pixel(63 + int(cos(-2.62) * t) + off.x, 63 + int(sin(-2.62) * t) + off.y, Color(0.08, 0.08, 0.08))
	for t in 48:
		for off in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)]:
			img.set_pixel(63 + int(cos(-1.05) * t) + off.x, 63 + int(sin(-1.05) * t) + off.y, Color(0.08, 0.08, 0.08))
	img.fill_rect(Rect2i(61, 61, 6, 6), Color(0.62, 0.16, 0.13))
	return _tex(img)

func _mat_tex(name: String, tex: Texture2D, rough: float, metallic: float, uv: Vector3) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = rough
	m.metallic = metallic
	m.uv1_scale = uv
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
	_f_blotch = _field(512, 0.011, 4)
	_f_grain = _field(512, 0.32, 2)
	_f_stain = _field(512, 0.02, 3)
	# uv pensados por superfície: parede cobre a altura toda (y=1) e repete
	# a cada ~3,4m porque as paredes são construídas em pedaços desse tamanho
	_mat_tex("wall", _tex_wall(), 0.94, 0.0, Vector3(1, 1, 1))
	_mat_tex("wall_low", _tex_tiles(), 0.30, 0.0, Vector3(1, 1, 1))
	var floor_mat := _mat_tex("floor", _tex_floor(), 0.48, 0.0, Vector3(10.25, 4.25, 1))
	floor_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mat_tex("ceil", _tex_ceil(), 0.95, 0.0, Vector3(17.08, 7.08, 1))
	_mat_tex("metal", _tex_metal(), 0.42, 0.55, Vector3(1.5, 1.5, 1.5))
	_mat_tex("rust", _tex_rust(), 0.95, 0.15, Vector3(2, 2, 2))
	_mat_tex("bed", _tex_bed(), 0.95, 0.0, Vector3(2, 2, 2))
	_mat_tex("sheet", _tex_sheet(), 0.98, 0.0, Vector3(2, 2, 2))
	_mat_tex("wood", _tex_wood(), 0.78, 0.0, Vector3(1.2, 1.2, 1.2))
	_mat_tex("paper", _tex_paper(), 0.95, 0.0, Vector3.ONE)
	_mat_tex("blood", _tex_blood(), 0.22, 0.0, Vector3.ONE)
	_mat_tex("hazard", _tex_hazard(), 0.8, 0.0, Vector3(2, 1, 1))
	_mat_tex("poster_cross", _tex_poster("cross"), 0.92, 0.0, Vector3.ONE)
	_mat_tex("poster_eye", _tex_poster("eye"), 0.92, 0.0, Vector3.ONE)
	_mat_tex("poster_warn", _tex_poster("warn"), 0.92, 0.0, Vector3.ONE)
	_mat_tex("clock", _tex_clock(), 0.6, 0.0, Vector3.ONE)
	# remendo/mancha: translúcido e sem sombreamento próprio — mistura
	# com a parede em vez de virar disco preto chapado
	_flat("plaster_patch", Color(0.62, 0.58, 0.48, 0.42), 0.97)
	_flat("plaster_dark", Color(0.16, 0.17, 0.15, 0.38), 0.97)
	for pm in [mats.plaster_patch, mats.plaster_dark]:
		pm.cull_mode = BaseMaterial3D.CULL_DISABLED
		pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flat("dark", Color(0.05, 0.05, 0.06))
	_flat("trim", Color(0.07, 0.11, 0.10), 0.45)  # rodapé/moldura verde-escuro
	_flat("red_paint", Color(0.55, 0.08, 0.06), 0.4)
	_flat("window_glow", Color(0.10, 0.17, 0.26), 0.9, 0.0, 0.55)  # noite lá fora
	_flat("exit_green", Color(0.35, 0.55, 0.38), 0.5, 0.0, 0.7)
	_flat("fuse_glow", Color(0.85, 0.62, 0.30), 0.4, 0.0, 0.9)
	_flat("key_glow", Color(0.80, 0.66, 0.34), 0.3, 0.6, 0.7)
	_flat("battery", Color(0.20, 0.42, 0.24), 0.5, 0.0, 0.3)
	_flat("lamp_off", Color(0.42, 0.44, 0.40), 0.6)
	_flat("lamp_on", Color(1.0, 0.93, 0.78), 0.4, 0.0, 2.4)
	_flat("red_light", Color(1.0, 0.12, 0.08), 0.4, 0.0, 2.5)
	_flat("iv_bag", Color(0.78, 0.82, 0.74), 0.35, 0.0, 0.25)
	# v0.9 subsolo: água, vitral, vapor, correia (sem textura nova)
	_flat("water", Color(0.05, 0.11, 0.13, 0.82), 0.12, 0.1)
	mats.water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flat("glass_blue", Color(0.10, 0.17, 0.30), 0.4, 0.0, 0.55)
	_flat("glass_red", Color(0.28, 0.07, 0.08), 0.4, 0.0, 0.45)
	_flat("glass_amber", Color(0.32, 0.22, 0.09), 0.4, 0.0, 0.45)
	_flat("steam", Color(0.75, 0.80, 0.82, 0.16), 1.0)
	mats.steam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats.steam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mats.steam.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flat("strap", Color(0.16, 0.10, 0.07), 0.95)
	mats.blood.albedo_color.a = 0.94
	mats.blood.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mats.blood.cull_mode = BaseMaterial3D.CULL_DISABLED
	mats.paper.cull_mode = BaseMaterial3D.CULL_DISABLED
	mats.iv_bag.albedo_color.a = 0.85
	mats.iv_bag.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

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

func _collide(pos: Vector3, size: Vector3, rot_y := 0.0) -> StaticBody3D:
	# colisão avulsa p/ visual em MultiMesh (parede, armário, mesa...)
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.y = rot_y
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	shape.shape = bs
	body.add_child(shape)
	add_child(body)
	return body

# ---------------------------------------------------------- MultiMesh
# Geometria repetida (paredes em pedaços, grades, gavetas, papéis, manchas,
# molduras, mesas, armários) vira 1 draw call por material em vez de
# dezenas de MeshInstance3D. É o que paga os detalhes novos sem custar FPS.
func _queue_mm(key: String, mesh: Mesh, mat: Material, xf: Transform3D, shadow := false) -> void:
	if not mm_queues.has(key):
		mm_queues[key] = {"mesh": mesh, "mat": mat, "xfs": [], "shadow": shadow}
	elif shadow:
		mm_queues[key].shadow = true
	mm_queues[key].xfs.append(xf)

func _queue_box(mat: Material, pos: Vector3, size: Vector3, rot_y := 0.0, shadow := false) -> void:
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	var basis := Basis(Vector3.UP, rot_y) * Basis.from_scale(size)
	_queue_mm("box_" + str(mat.get_instance_id()), _unit_box, mat, Transform3D(basis, pos), shadow)

# caixa com base livre (chanfro 45°, placa caída, entulho inclinado):
# v0.8.3 anti-bloco — nem tudo no mundo é cubo alinhado aos eixos
func _queue_box_basis(mat: Material, pos: Vector3, size: Vector3, basis: Basis) -> void:
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	_queue_mm("box_" + str(mat.get_instance_id()), _unit_box, mat,
		Transform3D(basis * Basis.from_scale(size), pos))

func _queue_cyl(mat: Material, xf: Transform3D) -> void:
	if _unit_cyl == null:
		_unit_cyl = CylinderMesh.new()
		_unit_cyl.top_radius = 1.0
		_unit_cyl.bottom_radius = 1.0
		_unit_cyl.height = 1.0
		_unit_cyl.radial_segments = 10
	_queue_mm("cyl_" + str(mat.get_instance_id()), _unit_cyl, mat, xf)

# cilindro entre dois pontos (cabos, tubos inclinados)
func _queue_cyl_between(mat: Material, a: Vector3, b: Vector3, radius: float) -> void:
	var dir := b - a
	var len := dir.length()
	if len < 0.01:
		return
	var basis := Basis(Quaternion(Vector3.UP, dir / len)) * Basis.from_scale(Vector3(radius, len, radius))
	_queue_cyl(mat, Transform3D(basis, (a + b) / 2.0))

func _local_xf(origin: Vector3, rot_y: float, local_pos: Vector3, local_basis: Basis) -> Transform3D:
	var rot := Basis(Vector3.UP, rot_y)
	return Transform3D(rot * local_basis, origin + rot * local_pos)

# v0.9.1 culling (pedido do Felipe: "quando você não olha pra coisa ela
# não existe mais"): antes cada material era UM MultiMesh cobrindo os
# dois capítulos (AABB gigante = frustum/occlusion nunca cortavam nada,
# tudo era submetido sempre). Agora as instâncias são fatiadas em
# regiões (capítulo x faixa de ~13m em X x corredor/salas em Z), cada
# região com AABB próprio: fora da tela ou atrás de parede com
# occluder, a região inteira sai do render. Mesmas instâncias, mesmo
# visual; draw calls sobem um pouco no papel, mas só das regiões
# visíveis. visibility_range_end=42 (> maior distância câmera->centro
# de região dentro do capítulo, ~40m) só corta o outro capítulo.
func _flush_multimesh() -> void:
	for key in mm_queues:
		var q: Dictionary = mm_queues[key]
		var cells := {}
		# fila pequena (<40 instâncias): só separa por capítulo, senão o
		# custo de draw call das regiões passa o ganho de culling
		var fine: bool = q.xfs.size() >= 40
		for xf in q.xfs:
			var p: Vector3 = xf.origin
			var chapter := 1 if p.x > 50.0 else 0
			var lx := p.x - BX if chapter == 1 else p.x
			var cx: int = clampi(int(floor((lx + 20.0) / 13.34)), 0, 3) if fine else 0
			var cz: int = (0 if p.z < -2.0 else (2 if p.z > 2.0 else 1)) if fine else 0
			var ck := "%d_%d_%d" % [chapter, cx, cz]
			if not cells.has(ck):
				cells[ck] = []
			cells[ck].append(xf)
		var mesh_aabb: AABB = q.mesh.get_aabb()
		for ck in cells:
			var xfs: Array = cells[ck]
			var aabb := AABB()
			var first := true
			for xf in xfs:
				var wa: AABB = xf * mesh_aabb
				aabb = wa if first else aabb.merge(wa)
				first = false
			var center := aabb.get_center()
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = q.mesh
			mm.instance_count = xfs.size()
			for i in xfs.size():
				mm.set_instance_transform(i,
					Transform3D(xfs[i].basis, xfs[i].origin - center))
			mm.custom_aabb = AABB(aabb.position - center, aabb.size).grow(0.05)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = q.mat
			mmi.position = center
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if q.shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = 42.0
			mmi.visibility_range_end_margin = 3.0
			add_child(mmi)
			if key == "bulb":
				bulb_mmis.append(mmi)
				if bulb_mmi == null:
					bulb_mmi = mmi
	mm_queues.clear()

# Occluder conservador: caixa menor que a parede sólida em todos os
# eixos (recuo de 2-3cm por face), então nunca esconde nada visível —
# só deixa o occlusion culling cortar o que está atrás da parede.
func _occluder(pos: Vector3, size: Vector3) -> void:
	var occ := OccluderInstance3D.new()
	var box := BoxOccluder3D.new()
	box.size = size
	occ.occluder = box
	occ.position = pos
	add_child(occ)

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

# ---------------------------------------------------------- paredes
# Parede construída em pedaços de até 3,4m (azulejo até 2,2m): a textura
# cobre cada pedaço inteiro, então a densidade fica consistente em parede
# curta ou longa — antes a parede de 15m esticava o mesmo ruído da de 2m.
# Visual em MultiMesh (1 draw call p/ todas as paredes), colisão 1 por trecho.
func _chunks(a: float, b: float, max_len: float) -> Array:
	var n := maxi(1, int(ceil((b - a) / max_len)))
	var step := (b - a) / n
	var out: Array = []
	for k in n:
		out.append([a + step * k, a + step * (k + 1)])
	return out

func _trim_run_x(x0: float, x1: float, z: float) -> void:
	var mid := (x0 + x1) / 2.0
	var len := x1 - x0
	_queue_box(mats.trim, Vector3(mid, 0.07, z), Vector3(len, 0.14, 0.30))   # rodapé
	_queue_box(mats.trim, Vector3(mid, 1.13, z), Vector3(len, 0.06, 0.31))   # moldura do azulejo
	_queue_box(mats.trim, Vector3(mid, 3.31, z), Vector3(len, 0.16, 0.31))   # sanca
	# v0.8.3 anti-bloco: chanfros 45° no topo do rodapé, da moldura e da
	# sanca — a luz pega uma diagonal em vez de quina viva de cubo
	var ch := Basis(Vector3.RIGHT, PI / 4)
	_queue_box_basis(mats.trim, Vector3(mid, 0.145, z), Vector3(len, 0.055, 0.055), ch)
	_queue_box_basis(mats.trim, Vector3(mid, 1.165, z), Vector3(len, 0.05, 0.05), ch)
	_queue_box_basis(mats.trim, Vector3(mid, 3.225, z), Vector3(len, 0.07, 0.07), ch)

func _trim_run_z(z0: float, z1: float, x: float) -> void:
	var mid := (z0 + z1) / 2.0
	var len := z1 - z0
	_queue_box(mats.trim, Vector3(x, 0.07, mid), Vector3(0.30, 0.14, len))
	_queue_box(mats.trim, Vector3(x, 1.13, mid), Vector3(0.31, 0.06, len))
	_queue_box(mats.trim, Vector3(x, 3.31, mid), Vector3(0.31, 0.16, len))
	var ch := Basis(Vector3.BACK, PI / 4)
	_queue_box_basis(mats.trim, Vector3(x, 0.145, mid), Vector3(0.055, 0.055, len), ch)
	_queue_box_basis(mats.trim, Vector3(x, 1.165, mid), Vector3(0.05, 0.05, len), ch)
	_queue_box_basis(mats.trim, Vector3(x, 3.225, mid), Vector3(0.07, 0.07, len), ch)

func _wall_run_x(x0: float, x1: float, z: float) -> void:
	for c in _chunks(x0, x1, 3.4):
		_queue_box(mats.wall, Vector3((c[0] + c[1]) / 2, WALL_H / 2, z),
			Vector3(c[1] - c[0], WALL_H, 0.25), 0.0, true)
	for c in _chunks(x0, x1, 2.2):
		_queue_box(mats.wall_low, Vector3((c[0] + c[1]) / 2, 0.55, z),
			Vector3(c[1] - c[0], 1.1, 0.27))
	_trim_run_x(x0, x1, z)
	_collide(Vector3((x0 + x1) / 2, WALL_H / 2, z), Vector3(x1 - x0, WALL_H, 0.25))
	if x1 - x0 >= 2.0:
		_occluder(Vector3((x0 + x1) / 2, WALL_H / 2, z),
			Vector3(x1 - x0 - 0.06, WALL_H - 0.06, 0.19))

func _wall_run_z(z0: float, z1: float, x: float) -> void:
	for c in _chunks(z0, z1, 3.4):
		_queue_box(mats.wall, Vector3(x, WALL_H / 2, (c[0] + c[1]) / 2),
			Vector3(0.25, WALL_H, c[1] - c[0]), 0.0, true)
	for c in _chunks(z0, z1, 2.2):
		_queue_box(mats.wall_low, Vector3(x, 0.55, (c[0] + c[1]) / 2),
			Vector3(0.27, 1.1, c[1] - c[0]))
	_trim_run_z(z0, z1, x)
	_collide(Vector3(x, WALL_H / 2, (z0 + z1) / 2), Vector3(0.25, WALL_H, z1 - z0))
	if z1 - z0 >= 2.0:
		_occluder(Vector3(x, WALL_H / 2, (z0 + z1) / 2),
			Vector3(0.19, WALL_H - 0.06, z1 - z0 - 0.06))

func wall_x(x0: float, x1: float, z: float, door_x := INF) -> void:
	# parede ao longo de X em z fixo, com vão de porta opcional (largura 1.3)
	if door_x == INF:
		_wall_run_x(x0, x1, z)
		return
	var d0 := door_x - 0.65
	var d1 := door_x + 0.65
	if d0 > x0:
		_wall_run_x(x0, d0, z)
	if x1 > d1:
		_wall_run_x(d1, x1, z)
	_queue_box(mats.wall, Vector3(door_x, (WALL_H + 2.25) / 2, z), Vector3(1.3, WALL_H - 2.25, 0.25), 0.0, true)
	_collide(Vector3(door_x, (WALL_H + 2.25) / 2, z), Vector3(1.3, WALL_H - 2.25, 0.25))
	_door_frame(door_x, z)

func wall_z(z0: float, z1: float, x: float) -> void:
	_wall_run_z(z0, z1, x)

func _door_frame(door_x: float, z: float) -> void:
	# batente de madeira + verga + soleira de metal
	_queue_box(mats.wood, Vector3(door_x - 0.65, 1.12, z), Vector3(0.09, 2.25, 0.34), 0.0, true)
	_queue_box(mats.wood, Vector3(door_x + 0.65, 1.12, z), Vector3(0.09, 2.25, 0.34), 0.0, true)
	_queue_box(mats.wood, Vector3(door_x, 2.29, z), Vector3(1.48, 0.09, 0.34), 0.0, true)
	_queue_box(mats.metal, Vector3(door_x, 0.013, z), Vector3(1.34, 0.026, 0.42))
	# v0.8.3: cantos do batente arredondados (meia-cana de madeira)
	for sx in [-0.65, 0.65]:
		_queue_cyl(mats.wood, Transform3D(
			Basis.from_scale(Vector3(0.045, 2.25, 0.045)),
			Vector3(door_x + sx, 1.12, z)))

# folha da porta aberta pra dentro da sala. Sem colisão: não bloqueia
# passagem nem rota. v0.8.2 (auditoria): ângulo varia por sala — porta
# quase fechada no 101, bem aberta no 102 — ângulo de porta vira
# informação e quebra o espelhamento norte/sul do corredor.
func _door_leaf(door_x: float, z: float, side: int, hinge_left: bool) -> void:
	var dir := -1.0 if hinge_left else 1.0
	# abertura por porta (rad): chave = door_x arredondado + lado
	var open_by_door := {
		"-16_-1": 0.10,  # Quarto 101: quase fechada, corredor em fatia
		"-16_1": 0.38,   # Sala de Energia
		"-7_1": 0.52,    # Quarto 102: bem aberta
		"-1_1": 0.30,    # Ala Infantil
		"1_-1": 0.18,    # Quarto 103: entreaberta
		"10_1": 0.44,    # Enfermaria
		"10_-1": 0.24,   # Morgue
	}
	var key := "%d_%d" % [int(round(door_x)), side]
	var open_a: float = open_by_door.get(key, 0.3)
	var theta := -dir * side * open_a  # gira a folha pra dentro da sala
	var rot := Basis(Vector3.UP, theta)
	var hinge := Vector3(door_x + dir * 0.65, 0, z + side * 0.21)
	var center: Vector3 = hinge + rot * Vector3(dir * 0.6, 0, 0)
	var cx := center.x
	var cz := center.z
	_queue_box(mats.wood, Vector3(cx, 1.09, cz), Vector3(1.2, 2.18, 0.055), theta, true)
	# painéis rebaixados + chapa de proteção embaixo (acompanham a folha)
	for panel in [[0.58, 0.78], [1.62, 0.62]]:
		var pp: Vector3 = center + rot * Vector3(0, 0, side * 0.035)
		_queue_box(mats.dark, Vector3(pp.x, panel[0], pp.z),
			Vector3(0.88, panel[1], 0.02), theta)
	var kick: Vector3 = center + rot * Vector3(0, 0, side * 0.04)
	_queue_box(mats.metal, Vector3(kick.x, 0.15, kick.z), Vector3(1.1, 0.24, 0.015), theta)
	# vigia redonda com aro
	var disc := Basis(Vector3.UP, theta) * Basis.from_euler(Vector3(PI / 2, 0, 0))
	var vp: Vector3 = center + rot * Vector3(0, 0, side * 0.04)
	_queue_cyl(mats.metal, Transform3D(disc * Basis.from_scale(Vector3(0.185, 0.02, 0.185)),
		Vector3(vp.x, 1.66, vp.z)))
	var vp2: Vector3 = center + rot * Vector3(0, 0, side * 0.045)
	_queue_cyl(mats.dark, Transform3D(disc * Basis.from_scale(Vector3(0.155, 0.03, 0.155)),
		Vector3(vp2.x, 1.66, vp2.z)))
	# maçaneta no lado oposto à dobradiça
	var hp: Vector3 = center + rot * Vector3(-dir * 0.48, 0, side * 0.08)
	_queue_box(mats.metal, Vector3(hp.x, 1.02, hp.z), Vector3(0.17, 0.035, 0.035), theta)
	var hp2: Vector3 = center + rot * Vector3(-dir * 0.42, 0, side * 0.05)
	_queue_box(mats.metal, Vector3(hp2.x, 1.02, hp2.z), Vector3(0.04, 0.04, 0.07), theta)

# ---------------------------------------------------------------- estrutura
func _build_shell() -> void:
	# chão e teto de tudo (visual MultiMesh + colisão do chão)
	_queue_box(mats.floor, Vector3(0, -0.1, 0), Vector3(41, 0.2, 17))
	_collide(Vector3(0, -0.1, 0), Vector3(41, 0.2, 17))
	_queue_box(mats.ceil, Vector3(0, WALL_H + 0.1, 0), Vector3(41, 0.2, 17))
	# paredes externas
	wall_z(-8, 8, -20)
	wall_x(-20, 20, 8)
	wall_x(-20, 20, -8)
	# parede leste com vão do elevador (z -1..1)
	_wall_run_z(-8, -1, 20)
	_wall_run_z(1, 8, 20)
	_queue_box(mats.wall, Vector3(20, (WALL_H + 2.4) / 2, 0), Vector3(0.25, WALL_H - 2.4, 2.0), 0.0, true)
	_collide(Vector3(20, (WALL_H + 2.4) / 2, 0), Vector3(0.25, WALL_H - 2.4, 2.0))
	# cabine do elevador
	_queue_box(mats.metal, Vector3(21.6, -0.1, 0), Vector3(3.2, 0.2, 2.6))
	_collide(Vector3(21.6, -0.1, 0), Vector3(3.2, 0.2, 2.6))
	_queue_box(mats.metal, Vector3(23.1, WALL_H / 2, 0), Vector3(0.25, WALL_H, 2.6), 0.0, true)
	_collide(Vector3(23.1, WALL_H / 2, 0), Vector3(0.25, WALL_H, 2.6))
	_queue_box(mats.metal, Vector3(21.6, WALL_H / 2, -1.3), Vector3(3.2, WALL_H, 0.25), 0.0, true)
	_collide(Vector3(21.6, WALL_H / 2, -1.3), Vector3(3.2, WALL_H, 0.25))
	_queue_box(mats.metal, Vector3(21.6, WALL_H / 2, 1.3), Vector3(3.2, WALL_H, 0.25), 0.0, true)
	_collide(Vector3(21.6, WALL_H / 2, 1.3), Vector3(3.2, WALL_H, 0.25))
	_queue_box(mats.metal, Vector3(21.6, WALL_H + 0.1, 0), Vector3(3.2, 0.2, 2.6))
	# interior da cabine: painéis, corrimão e luminária
	for sz in [-0.62, 0.62]:
		_queue_box(mats.trim, Vector3(22.95, 1.2, sz), Vector3(0.04, 2.4, 0.07))
	_queue_box(mats.lamp_off, Vector3(21.6, 3.32, 0), Vector3(1.7, 0.06, 1.3))
	_queue_cyl(mats.metal, Transform3D(
		Basis.from_euler(Vector3(PI / 2, 0, 0)) * Basis.from_scale(Vector3(0.025, 2.2, 0.025)),
		Vector3(22.86, 0.95, 0)))
	for s in [-1, 1]:
		var d := box(self, Vector3(20.05, 1.2, s * 0.5), Vector3(0.12, 2.4, 1.0), mats.metal)
		elevator_doors.append(d)
		# friso central + vigia acompanham a folha
		box(d, Vector3(-0.075, 0, -s * 0.47), Vector3(0.03, 2.4, 0.06), mats.trim, false, false)
		box(d, Vector3(-0.075, 0.55, 0), Vector3(0.03, 0.5, 0.22), mats.dark, false, false)
	# moldura + indicador do elevador
	_queue_box(mats.trim, Vector3(19.88, 2.58, 0), Vector3(0.18, 0.36, 2.5))
	_queue_box(mats.trim, Vector3(19.9, 1.25, -1.09), Vector3(0.16, 2.5, 0.18))
	_queue_box(mats.trim, Vector3(19.9, 1.25, 1.09), Vector3(0.16, 2.5, 0.18))
	for sz in [-0.34, 0.34]:
		_queue_box(mats.lamp_off, Vector3(19.78, 2.58, sz), Vector3(0.05, 0.11, 0.16))
	var el := box(self, Vector3(19.78, 2.58, 0), Vector3(0.06, 0.13, 0.3), mats.red_light, false, false)
	el.name = "ElevatorLight"
	# paredes do corredor (com portas das salas)
	# norte z=2: portas energia(-16), quarto102(-6.5), ala infantil(-1), enfermaria(10)
	_wall_corridor(2.0, [-16.0, -6.5, -1.0, 10.0])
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
	for seg in [[-12.0, -10.0], [14.0, 20.0]]:  # x[-3,6] virou a Ala Infantil (v0.7)
		_queue_box(mats.dark, Vector3((seg[0] + seg[1]) / 2, WALL_H / 2, 5), Vector3(seg[1] - seg[0], WALL_H, 0.25))
		_occluder(Vector3((seg[0] + seg[1]) / 2, WALL_H / 2, 5),
			Vector3(seg[1] - seg[0] - 0.06, WALL_H - 0.06, 0.19))
	for seg in [[-12.0, -3.0], [4.0, 6.0], [14.0, 20.0]]:
		_queue_box(mats.dark, Vector3((seg[0] + seg[1]) / 2, WALL_H / 2, -5), Vector3(seg[1] - seg[0], WALL_H, 0.25))
		_occluder(Vector3((seg[0] + seg[1]) / 2, WALL_H / 2, -5),
			Vector3(seg[1] - seg[0] - 0.06, WALL_H - 0.06, 0.19))
	_build_ceiling_corridor()
	# placas das salas + saída
	for id in ROOMS:
		var r: Dictionary = ROOMS[id]
		var rot_y := 0.0 if r.side < 0 else PI
		_sign(r.name, Vector3(r.door_x, 2.45, r.side * 1.84), rot_y)
	_sign("ELEVADOR", Vector3(19.84, 2.92, 0), -PI / 2)
	_sign("SAÍDA", Vector3(-19.84, 2.72, 0), PI / 2, Color(0.72, 0.82, 0.68), 1.15)
	_queue_box(mats.exit_green, Vector3(-19.82, 2.47, 0), Vector3(0.04, 0.07, 0.9))
	_build_wall_decor()
	_build_antiblock_dressing()

# v0.8.3 anti-Minecraft (feedback do Felipe: "tá muito parecido com
# Minecraft"): o cenário lia como grade de cubos — xadrez de alto
# contraste, rejunte duro, quinas vivas e repetição perfeita. Correções
# baratas (tudo MultiMesh, nenhuma luz nova): contraste das grades
# derrubado nas texturas, chanfros nas molduras, cabos caídos em
# curva, placa de forro caída encostada e entulho inclinado.
func _build_antiblock_dressing() -> void:
	# cabos caídos atravessando o teto do corredor em curva (3 trechos)
	for cx in [-11.0, 1.5, 13.0]:
		var a := Vector3(cx, 3.28, -1.85)
		var b := Vector3(cx + 0.35, 2.96, -0.6)
		var c := Vector3(cx - 0.2, 2.90, 0.65)
		var d := Vector3(cx + 0.15, 3.28, 1.85)
		_queue_cyl_between(mats.dark, a, b, 0.018)
		_queue_cyl_between(mats.dark, b, c, 0.018)
		_queue_cyl_between(mats.dark, c, d, 0.018)
	# fio solto pendurado perto da Ala Infantil
	_queue_cyl_between(mats.dark, Vector3(-2.6, 3.3, 1.8), Vector3(-2.35, 2.55, 1.72), 0.014)
	_queue_cyl_between(mats.dark, Vector3(-2.35, 2.55, 1.72), Vector3(-2.5, 2.1, 1.78), 0.014)
	# placas de forro caídas encostadas na parede (inclinadas, não cubo)
	_queue_box_basis(mats.ceil, Vector3(-5.6, 0.52, 1.62), Vector3(1.15, 1.05, 0.035),
		Basis(Vector3.RIGHT, -0.42) * Basis(Vector3.UP, 0.12))
	_queue_box_basis(mats.ceil, Vector3(11.8, 0.48, -1.66), Vector3(1.05, 0.95, 0.035),
		Basis(Vector3.RIGHT, 0.46) * Basis(Vector3.UP, -0.2))
	_queue_box_basis(mats.ceil, Vector3(4.9, 0.5, 7.55), Vector3(1.1, 1.0, 0.035),
		Basis(Vector3.RIGHT, 0.4) * Basis(Vector3.UP, 0.3))
	# entulho: pedaços inclinados e montinhos junto às paredes
	for i in 26:
		var ex := rng.randf_range(-19.0, 19.0)
		var ez := (1.55 if i % 2 == 0 else -1.55) + rng.randf_range(-0.18, 0.18)
		var es := rng.randf_range(0.07, 0.2)
		_queue_box_basis(mats.wood if i % 3 else mats.paper,
			Vector3(ex, es * 0.32, ez), Vector3(es, es * 0.55, es * 0.8),
			Basis.from_euler(Vector3(rng.randf_range(-0.5, 0.5),
				rng.randf() * TAU, rng.randf_range(-0.5, 0.5))))
	for i in 10:  # entulho dentro da Ala Infantil, longe da porta
		var es2 := rng.randf_range(0.08, 0.22)
		_queue_box_basis(mats.paper,
			Vector3(rng.randf_range(-2.4, 5.4), es2 * 0.3, rng.randf_range(5.8, 7.5)),
			Vector3(es2, es2 * 0.5, es2 * 0.85),
			Basis.from_euler(Vector3(rng.randf_range(-0.6, 0.6),
				rng.randf() * TAU, rng.randf_range(-0.6, 0.6))))

func _build_ceiling_corridor() -> void:
	# vigas transversais dão ritmo e escala ao corredor comprido
	for k in 10:
		var x := -18.0 + k * 4.0
		_queue_box(mats.dark, Vector3(x, 3.27, 0), Vector3(0.24, 0.24, 4.0))
	# tubulação no teto do corredor (MultiMesh, com suportes e faixas)
	for zz in [-1.7, 1.7]:
		_queue_cyl_between(mats.rust, Vector3(-19.5, 3.15, zz), Vector3(19.5, 3.15, zz), 0.09)
		_queue_cyl_between(mats.metal, Vector3(-19.5, 2.92, zz), Vector3(19.5, 2.92, zz), 0.05)
		for bx in [-15.0, -9.0, -3.0, 3.0, 9.0, 15.0]:
			_queue_box(mats.trim, Vector3(bx, 3.28, zz), Vector3(0.05, 0.24, 0.05))
		for bx in [-12.0, 0.0, 12.0]:  # faixa zebrada no tubo grosso
			_queue_cyl(mats.hazard, Transform3D(
				Basis.from_euler(Vector3(0, 0, PI / 2)) * Basis.from_scale(Vector3(0.098, 0.22, 0.098)),
				Vector3(bx, 3.15, zz)))
	# conduíte central + caixas de passagem nas luminárias
	_queue_cyl_between(mats.metal, Vector3(-19.5, 3.35, 0), Vector3(19.5, 3.35, 0), 0.03)
	# descidas verticais com registro (válvula vermelha)
	for drop in [[-12.0, 1.78], [4.0, -1.78]]:
		var dx: float = drop[0]
		var dz: float = drop[1]
		_queue_cyl_between(mats.rust, Vector3(dx, 0.25, dz), Vector3(dx, 3.15, dz), 0.06)
		_queue_cyl(mats.red_paint, Transform3D(
			Basis.from_euler(Vector3(PI / 2, 0, 0)) * Basis.from_scale(Vector3(0.13, 0.035, 0.13)),
			Vector3(dx, 1.35, dz - signf(dz) * 0.12)))
		_queue_cyl_between(mats.metal, Vector3(dx, 1.35, dz), Vector3(dx, 1.35, dz - signf(dz) * 0.12), 0.025)

func _wall_corridor(z: float, doors: Array) -> void:
	var cuts: Array = [-20.0]
	for d in doors:
		cuts.append(d - 0.65)
		cuts.append(d + 0.65)
	cuts.append(20.0)
	var segments: Array = []
	var i := 0
	while i < cuts.size() - 1:
		var x0: float = cuts[i]
		var x1: float = cuts[i + 1]
		if i % 2 == 0:
			_wall_run_x(x0, x1, z)
			segments.append([x0, x1])
		else:
			_queue_box(mats.wall, Vector3((x0 + x1) / 2, (WALL_H + 2.25) / 2, z),
				Vector3(x1 - x0, WALL_H - 2.25, 0.25), 0.0, true)
			_collide(Vector3((x0 + x1) / 2, (WALL_H + 2.25) / 2, z),
				Vector3(x1 - x0, WALL_H - 2.25, 0.25))
			_door_frame((x0 + x1) / 2, z)
		i += 1
	# folhas abertas dentro das salas (lado da dobradiça alterna)
	var side := int(signf(z))
	for k in doors.size():
		_door_leaf(doors[k], z, side, k % 2 == 0)
	# corrimão de madeira do corredor (não atravessa portas nem armários)
	var rail_z := z - signf(z) * 0.30
	var lockers_x := [-9.0, 3.0] if z > 0 else [15.0, -13.5]
	for seg in segments:
		var pieces: Array = [seg]
		for lx in lockers_x:
			var next: Array = []
			for p in pieces:
				if lx + 0.58 <= p[0] or lx - 0.58 >= p[1]:
					next.append(p)
				else:
					if lx - 0.58 > p[0]:
						next.append([p[0], lx - 0.58])
					if lx + 0.58 < p[1]:
						next.append([lx + 0.58, p[1]])
			pieces = next
		for p in pieces:
			if p[1] - p[0] < 0.5:
				continue
			_queue_cyl_between(mats.wood, Vector3(p[0] + 0.06, 0.92, rail_z),
				Vector3(p[1] - 0.06, 0.92, rail_z), 0.035)
			var bx: float = p[0] + 0.5
			while bx < p[1] - 0.3:
				_queue_box(mats.metal, Vector3(bx, 0.88, z - signf(z) * 0.21),
					Vector3(0.04, 0.04, 0.20))
				bx += 2.1

func _sign(text: String, pos: Vector3, rot_y: float, color := Color(0.88, 0.90, 0.84), width := 1.7) -> void:
	var facing := Basis(Vector3.UP, rot_y) * Vector3(0, 0, 1)
	_queue_box(mats.metal, pos, Vector3(width, 0.34, 0.05), rot_y)
	_queue_box(mats.trim, pos + Vector3(0, 0.19, 0), Vector3(width + 0.08, 0.05, 0.06), rot_y)
	_queue_box(mats.trim, pos + Vector3(0, -0.19, 0), Vector3(width + 0.08, 0.05, 0.06), rot_y)
	var label := Label3D.new()
	label.text = text
	label.font_size = 64
	label.pixel_size = 0.0035
	label.modulate = color
	label.outline_size = 10
	label.outline_modulate = Color(0.02, 0.02, 0.02)
	label.position = pos + facing * 0.045
	label.rotation.y = rot_y
	add_child(label)

func _poster(mat_name: String, pos: Vector3, rot_y: float, tilt := 0.0) -> void:
	# v0.8.2: cartaz torto na parede (inclinação no plano da parede) —
	# galeria alinhada é cara de cenário gerado
	var facing := Basis(Vector3.UP, rot_y) * Vector3(0, 0, 1)
	if absf(tilt) < 0.001:
		_queue_box(mats.dark, pos - facing * 0.008, Vector3(0.67, 0.98, 0.012), rot_y)
		_queue_box(mats[mat_name], pos, Vector3(0.62, 0.93, 0.02), rot_y)
		return
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	var basis := Basis(Vector3.UP, rot_y) * Basis(Vector3(0, 0, 1), tilt)
	_queue_mm("box_" + str(mats.dark.get_instance_id()), _unit_box, mats.dark, Transform3D(
		basis * Basis.from_scale(Vector3(0.67, 0.98, 0.012)), pos - facing * 0.008))
	_queue_mm("box_" + str(mats[mat_name].get_instance_id()), _unit_box, mats[mat_name], Transform3D(
		basis * Basis.from_scale(Vector3(0.62, 0.93, 0.02)), pos))

func _extinguisher(pos: Vector3, rot_y: float) -> void:
	var facing := Basis(Vector3.UP, rot_y) * Vector3(0, 0, 1)
	_queue_cyl(mats.red_paint, Transform3D(Basis.from_scale(Vector3(0.09, 0.54, 0.09)),
		pos + Vector3(0, 0.30, 0)))
	_queue_cyl(mats.dark, Transform3D(Basis.from_scale(Vector3(0.03, 0.14, 0.03)),
		pos + Vector3(0, 0.63, 0)))
	_queue_box(mats.dark, pos + Vector3(0, 0.72, 0) + facing * 0.07, Vector3(0.05, 0.04, 0.18), rot_y)
	_queue_box(mats.paper, pos + Vector3(0, 0.34, 0) + facing * 0.092, Vector3(0.11, 0.2, 0.012), rot_y)

func _build_wall_decor() -> void:
	# cartazes no corredor (v0.8.2: alturas e inclinações variadas, um
	# removido — parede de hospital não é galeria alinhada nem espelhada)
	_poster("poster_cross", Vector3(-12.5, 1.84, 1.86), PI, 0.03)
	_poster("poster_eye", Vector3(-3.9, 1.66, 1.86), PI, -0.07)
	_poster("poster_warn", Vector3(6.0, 1.78, 1.86), PI)
	_poster("poster_eye", Vector3(-9.5, 1.70, -1.86), 0.0, 0.05)
	_poster("poster_cross", Vector3(4.5, 1.88, -1.86), 0.0)
	_poster("poster_warn", Vector3(16.5, 1.62, -1.86), 0.0, -0.04)
	# cartazes nas salas
	_poster("poster_eye", Vector3(-18.6, 1.78, -7.86), 0.0, -0.05)
	_poster("poster_eye", Vector3(-6.5, 1.92, 7.86), PI)
	_poster("poster_cross", Vector3(0.5, 1.74, -7.86), 0.0, 0.06)
	_poster("poster_cross", Vector3(12.4, 1.85, 7.86), PI)
	_poster("poster_warn", Vector3(-16.0, 1.80, 7.86), PI, -0.03)
	_poster("poster_warn", Vector3(13.86, 1.76, -3.4), -PI / 2, 0.04)
	# relógio parado na parede norte do corredor
	var disc := Basis.from_euler(Vector3(PI / 2, 0, 0))
	_queue_cyl(mats.dark, Transform3D(disc * Basis.from_scale(Vector3(0.28, 0.07, 0.28)),
		Vector3(0, 2.58, 1.84)))
	_queue_cyl(mats.clock, Transform3D(disc * Basis.from_scale(Vector3(0.25, 0.075, 0.25)),
		Vector3(0, 2.58, 1.835)))
	_extinguisher(Vector3(18.7, 0, -1.66), 0.0)
	_extinguisher(Vector3(-18.7, 0, 1.66), PI)
	# cúpulas de emergência só emissivas sobre morgue/energia (sem luz real)
	_queue_box(mats.dark, Vector3(10, 2.82, -1.86), Vector3(0.24, 0.08, 0.1))
	_queue_box(mats.red_light, Vector3(10, 2.76, -1.84), Vector3(0.17, 0.07, 0.09))
	_queue_box(mats.dark, Vector3(-16, 2.82, 1.86), Vector3(0.24, 0.08, 0.1))
	_queue_box(mats.lamp_on, Vector3(-16, 2.76, 1.84), Vector3(0.17, 0.07, 0.09))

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
	# culling: prop de sala não precisa renderizar do outro capítulo nem
	# da ponta oposta do corredor (36m > maior visada possível por porta)
	var stack2: Array = [inst]
	while not stack2.is_empty():
		var n2: Node = stack2.pop_back()
		for c2 in n2.get_children():
			stack2.append(c2)
		if n2 is MeshInstance3D:
			(n2 as MeshInstance3D).visibility_range_end = 36.0
			(n2 as MeshInstance3D).visibility_range_end_margin = 3.0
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
	# visual em MultiMesh (antes 2 MeshInstances por armário); o nó do grupo
	# continua existindo como referência do interagível
	var g := Node3D.new()
	g.position = pos
	g.rotation.y = rot_y
	add_child(g)
	var rot := Basis(Vector3.UP, rot_y)
	_queue_box(mats.metal, pos + Vector3(0, 1.0, 0), Vector3(0.85, 2.0, 0.5), rot_y, true)
	_queue_box(mats.wall_low, pos + rot * Vector3(0, 1.0, 0.27), Vector3(0.72, 1.86, 0.04), rot_y)
	_queue_box(mats.trim, pos + Vector3(0, 2.03, 0), Vector3(0.9, 0.06, 0.55), rot_y)
	_queue_box(mats.paper, pos + rot * Vector3(0, 1.88, 0.30), Vector3(0.18, 0.11, 0.02), rot_y)
	for k in 4:
		_queue_box(mats.dark, pos + rot * Vector3(0, 1.72 - k * 0.09, 0.3),
			Vector3(0.45, 0.035, 0.02), rot_y)
	_queue_box(mats.dark, pos + rot * Vector3(0.28, 1.0, 0.31),
		Vector3(0.05, 0.22, 0.04), rot_y)
	_collide(pos + Vector3(0, 1.0, 0), Vector3(0.85, 2.0, 0.5), rot_y)
	interactables.append({"id": "locker_%d" % interactables.size(), "kind": "locker",
		"node": g, "pos": pos + Vector3(0, 1.0, 0), "label": "Esconder-se", "taken": false,
		"rot_y": rot_y, "base": pos})

func _table(pos: Vector3, rot_y: float, mat: Material, sheet_top := false) -> void:
	# tampo/pernas/prateleira em MultiMesh (antes 5 MeshInstances por mesa)
	var rot := Basis(Vector3.UP, rot_y)
	_queue_box(mat, pos + Vector3(0, 0.78, 0), Vector3(1.8, 0.07, 0.8), rot_y, true)
	_queue_box(mat, pos + Vector3(0, 0.24, 0), Vector3(1.6, 0.04, 0.62), rot_y)
	for sx in [-0.82, 0.82]:
		for sz in [-0.32, 0.32]:
			_queue_box(mats.metal, pos + rot * Vector3(sx, 0.38, sz),
				Vector3(0.06, 0.76, 0.06), rot_y)
	if sheet_top:  # maca com lençol e travesseiro
		_queue_box(mats.sheet, pos + Vector3(0, 0.855, 0), Vector3(1.45, 0.07, 0.58), rot_y)
		_queue_box(mats.sheet, pos + rot * Vector3(-0.62, 0.92, 0), Vector3(0.3, 0.08, 0.4), rot_y)
		_queue_box(mats.dark, pos + rot * Vector3(0.25, 0.9, 0), Vector3(0.09, 0.03, 0.62), rot_y)
	_collide(pos + Vector3(0, 0.42, 0), Vector3(1.8, 0.85, 0.8), rot_y)

func _cabinet(pos: Vector3, rot_y: float) -> void:
	# criado-mudo de madeira ao lado das camas
	var rot := Basis(Vector3.UP, rot_y)
	_queue_box(mats.wood, pos + Vector3(0, 0.31, 0), Vector3(0.5, 0.62, 0.42), rot_y, true)
	_queue_box(mats.trim, pos + Vector3(0, 0.65, 0), Vector3(0.54, 0.05, 0.46), rot_y)
	_queue_box(mats.dark, pos + rot * Vector3(0, 0.47, 0.215), Vector3(0.4, 0.02, 0.012), rot_y)
	_queue_box(mats.metal, pos + rot * Vector3(0, 0.53, 0.23), Vector3(0.14, 0.025, 0.025), rot_y)
	_collide(pos + Vector3(0, 0.31, 0), Vector3(0.5, 0.62, 0.42), rot_y)

func _iv_stand(pos: Vector3) -> void:
	# suporte de soro: base, haste, gancho e bolsa
	_queue_cyl(mats.metal, Transform3D(Basis.from_scale(Vector3(0.26, 0.03, 0.26)),
		pos + Vector3(0, 0.015, 0)))
	_queue_cyl(mats.metal, Transform3D(Basis.from_scale(Vector3(0.018, 1.95, 0.018)),
		pos + Vector3(0, 0.98, 0)))
	_queue_box(mats.metal, pos + Vector3(0, 1.93, 0), Vector3(0.42, 0.025, 0.025))
	_queue_box(mats.iv_bag, pos + Vector3(0.17, 1.72, 0), Vector3(0.16, 0.27, 0.05))
	_queue_cyl(mats.iv_bag, Transform3D(Basis.from_scale(Vector3(0.006, 0.75, 0.006)),
		pos + Vector3(0.17, 1.2, 0)))

func _curtain(x0: float, x1: float, z: float) -> void:
	# cortina de leito com dobras (caixas alternadas) + trilho
	_queue_cyl_between(mats.metal, Vector3(x0 - 0.15, 2.86, z), Vector3(x1 + 0.15, 2.86, z), 0.02)
	var x := x0
	var k := 0
	while x < x1:
		var zz := z + (0.055 if k % 2 == 0 else -0.055)
		_queue_box(mats.sheet, Vector3(x + 0.23, 1.88, zz), Vector3(0.47, 1.94, 0.035))
		x += 0.46
		k += 1

func _build_rooms() -> void:
	# Quarto 101 (início)
	_bed(Vector3(-18.6, 0, -6.6), 0.07)
	_bed(Vector3(-14.2, 0, -6.6), 0.12, true)
	_table(Vector3(-16, 0, -7.4), 0, mats.wood)
	_cabinet(Vector3(-13.1, 0, -7.55), 0.0)
	_locker(Vector3(-19.62, 0, -3.2), PI / 2)
	# Quarto 102
	_bed(Vector3(-8.8, 0, 6.6), PI)
	_bed(Vector3(-4.6, 0, 6.6), PI - 0.2)
	_bed(Vector3(-4.15, 0, 3.55), PI / 2 + 0.17)
	_cabinet(Vector3(-6.7, 0, 7.55), PI)
	_iv_stand(Vector3(-7.7, 0, 5.55))
	# Quarto 103
	_bed(Vector3(2.6, 0, -6.8), -0.15)
	_bed(Vector3(-1.9, 0, -3.35), 0.22, true)
	_locker(Vector3(3.4, 0, -2.4), PI)
	_table(Vector3(0.5, 0, -7.4), 0, mats.wood)
	_cabinet(Vector3(-0.7, 0, -7.55), 0.0)
	_iv_stand(Vector3(3.55, 0, -5.55))
	# Enfermaria
	_bed(Vector3(7.6, 0, 6.6), PI)
	_bed(Vector3(12.4, 0, 6.55), PI - 0.14, true)
	_table(Vector3(10, 0, 7.3), 0, mats.metal)
	_table(Vector3(7.2, 0, 3.2), PI / 2, mats.metal)
	_curtain(8.55, 10.85, 5.15)
	_iv_stand(Vector3(8.85, 0, 5.75))
	# bandeja com frascos na mesa lateral
	_queue_box(mats.metal, Vector3(7.2, 0.84, 3.2), Vector3(0.34, 0.03, 0.5))
	for k in 5:
		var bottle_mat: Material = [mats.battery, mats.paper, mats.red_paint][k % 3]
		_queue_cyl(bottle_mat, Transform3D(Basis.from_scale(Vector3(0.045, 0.2, 0.045)),
			Vector3(7.2, 0.96, 3.02 + k * 0.09)))
	for k in 4:
		_queue_box(mats.metal, Vector3(13.6, 0.5 + k * 0.55, 4.2), Vector3(0.7, 0.5, 1.6), 0.0, true)
	_collide(Vector3(13.6, 1.15, 4.2), Vector3(0.7, 2.3, 1.6))
	_queue_box(mats.wood, Vector3(13.6, 2.55, 3.85), Vector3(0.55, 0.42, 0.55), 0.2)
	_queue_box(mats.paper, Vector3(13.6, 2.5, 4.55), Vector3(0.5, 0.34, 0.5), -0.15)
	# Morgue: parede de gavetas procedural (o GLB do Felipe e um armario
	# baixo de gavetinhas, entra como movel extra) + mesas de autopsia
	if _try_prop_glb("gavetas_morgue", Vector3(13.55, 0, -5.6), -PI / 2):
		_prop_collision(Vector3(13.55, 0, -5.6), -PI / 2, Vector3(1.5, 0.8, 0.6), "gavetas_morgue")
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
	# v0.8.2: gaveta aberta fora do centro (coluna 4, fileira de baixo)
	# + segunda entreaberta na coluna 1 — banco regular demais é vitrine
	open_shape.position = Vector3(11.6, 0.45, -6.85)
	bank.add_child(open_shape)
	for k in 6:
		for row in 3:
			var open_amt := 0.0
			if k == 4 and row == 0:
				open_amt = 0.55
			elif k == 0 and row == 2:
				open_amt = 0.16
			var cx := 7.0 + k * 1.15
			var cy := 0.45 + row * 0.75
			_queue_box(mats.metal, Vector3(cx, cy, -7.55 + open_amt),
				Vector3(1.13, 0.68, 0.85), 0.0, true)
			_queue_box(mats.metal, Vector3(cx, cy - 0.08, -7.09 + open_amt),
				Vector3(0.44, 0.045, 0.045))
			_queue_box(mats.paper, Vector3(cx, cy + 0.17, -7.11 + open_amt),
				Vector3(0.3, 0.13, 0.02))
	# moldura do banco: colunas, cornija, rodapé e lençol na gaveta aberta
	_queue_box(mats.trim, Vector3(6.36, 1.25, -7.55), Vector3(0.18, 2.5, 0.95))
	_queue_box(mats.trim, Vector3(13.44, 1.25, -7.55), Vector3(0.18, 2.5, 0.95))
	_queue_box(mats.trim, Vector3(9.9, 2.44, -7.55), Vector3(7.3, 0.16, 1.0))
	_queue_box(mats.trim, Vector3(9.9, 0.07, -7.5), Vector3(7.3, 0.14, 0.95))
	_queue_box(mats.sheet, Vector3(11.6, 0.72, -6.95), Vector3(0.92, 0.17, 0.66))
	# ralo no piso do morgue, fora do eixo das mesas
	_queue_box(mats.dark, Vector3(11.35, 0.012, -3.35), Vector3(0.52, 0.024, 0.52))
	for k in 5:
		_queue_box(mats.metal, Vector3(11.35, 0.028, -3.53 + k * 0.09), Vector3(0.44, 0.012, 0.035))
	if _try_prop_glb("mesa_cirurgia", Vector3(9.0, 0, -4.6), 0.0):
		_prop_collision(Vector3(9.0, 0, -4.6), 0.0, Vector3(2.0, 0.95, 0.85), "mesa_cirurgia")
	else:
		_table(Vector3(9.0, 0, -4.6), 0, mats.metal)
		_queue_box(mats.sheet, Vector3(9.0, 0.92, -4.6), Vector3(1.7, 0.16, 0.6))
	_table(Vector3(12.25, 0, -4.55), 0.24, mats.metal, true)
	# Sala de energia: painel de fusíveis + geradores
	var panel := box(self, Vector3(-19.7, 1.5, 5), Vector3(0.35, 1.7, 1.6), mats.rust)
	panel.name = "FusePanel"
	_queue_box(mats.trim, Vector3(-19.55, 2.42, 5), Vector3(0.3, 0.1, 1.8))
	_queue_box(mats.hazard, Vector3(-18.95, 0.011, 5), Vector3(0.9, 0.022, 1.9))
	_queue_box(mats.red_light, Vector3(-19.5, 2.18, 4.55), Vector3(0.06, 0.07, 0.07))
	_queue_box(mats.lamp_off, Vector3(-19.5, 2.18, 4.78), Vector3(0.06, 0.07, 0.07))
	for k in 3:
		var slot := box(self, Vector3(-19.5, 1.85 - k * 0.38, 5), Vector3(0.08, 0.24, 0.5), mats.dark, false, false)
		slot.name = "FuseSlot%d" % k
	interactables.append({"id": "panel", "kind": "panel", "node": panel,
		"pos": Vector3(-19.3, 1.4, 5), "label": "Painel", "taken": false})
	for k in 2:
		var gx := -15.5 + k * 2.6
		var gz := 7.0 - (0.3 if k == 1 else 0.0)
		_queue_box(mats.metal, Vector3(gx, 0.65, gz), Vector3(2.2, 1.3, 1.4), 0.05 if k == 1 else 0.0, true)
		_queue_cyl(mats.rust, Transform3D(Basis.from_scale(Vector3(0.28, 0.5, 0.28)),
			Vector3(gx, 1.55, gz)))
		for v in 5:  # venezianas na frente
			_queue_box(mats.dark, Vector3(gx, 0.38 + v * 0.16, gz - 0.72), Vector3(1.7, 0.07, 0.04))
		_queue_box(mats.hazard, Vector3(gx, 0.13, gz - 0.72), Vector3(2.24, 0.18, 0.04))
		_collide(Vector3(gx, 0.65, gz), Vector3(2.2, 1.3, 1.4))
	# cabos grossos dos geradores até o painel
	_queue_cyl_between(mats.dark, Vector3(-15.5, 1.75, 7.2), Vector3(-19.55, 2.3, 5.4), 0.045)
	_queue_cyl_between(mats.dark, Vector3(-12.9, 1.75, 7.2), Vector3(-19.55, 2.15, 4.7), 0.045)
	# armários no corredor
	_locker(Vector3(-9, 0, 1.63), PI)
	_locker(Vector3(3, 0, 1.63), PI)
	_locker(Vector3(15, 0, -1.63), 0.0)
	_locker(Vector3(-13.5, 0, -1.63), 0.0)
	# v0.8.2: pares desfeitos — cadeira leste de frente pra parede,
	# oeste torta perto do 102; maca leste invade a passagem e cria
	# gargalo/ponto cego curto antes do elevador (rota continua livre)
	_wheelchair(Vector3(-5.2, 0, 1.05), 0.95)
	_wheelchair(Vector3(17.6, 0, 1.35), PI + 0.25)
	_table(Vector3(-2.2, 0, -1.42), -0.03, mats.metal, true)
	_table(Vector3(12.5, 0, 1.08), 0.19, mats.metal, true)
	_build_scatter()
	# janelas gradeadas nas salas (noite azulada lá fora)
	for wx in [-16.0, -6.5, 10.0]:
		_window(Vector3(wx, 2.0, 7.85), PI, wx == 10.0)
	_window(Vector3(1.5, 2.0, 7.85), PI, true)  # ala infantil: tábuas pregadas
	_build_ala_infantil()
	for wx in [-16.0, 0.5, 10.0]:
		_window(Vector3(wx, 2.0, -7.85), 0, wx == 0.5)

# ---------------------------------------------------------------- v0.7
# EXPANSÃO: Ala Infantil no bolsão norte x[-3,6] z[2,8] (antes parede
# cega). Tudo MultiMesh/materiais existentes + poucas colisões: o FPS já
# está em 18 no moto g05 e a expansão não pode piorar isso. Uma luz de
# teto fraca e piscante entra pelo loop de salas em _build_lights.
func _build_ala_infantil() -> void:
	# 3 caminhas ao longo da parede do fundo, uma virada
	for k in 3:
		var bx := -1.8 + k * 3.3
		var tilt := 0.16 if k == 1 else 0.0
		_queue_box(mats.metal, Vector3(bx, 0.32, 6.9), Vector3(1.55, 0.14, 0.8), tilt, true)
		_queue_box(mats.sheet if k != 2 else mats.blood, Vector3(bx, 0.44, 6.9),
			Vector3(1.45, 0.1, 0.72), tilt)
		_queue_box(mats.sheet, Vector3(bx - 0.55, 0.53, 6.9), Vector3(0.34, 0.1, 0.5), tilt)
		for sx in [-0.72, 0.72]:
			for sz in [-0.34, 0.34]:
				_queue_cyl(mats.metal, Transform3D(Basis.from_scale(Vector3(0.025, 0.62, 0.025)),
					Vector3(bx + sx, 0.31, 6.9 + sz)))
		for i in 6:  # grades laterais da caminha
			_queue_cyl(mats.metal, Transform3D(Basis.from_scale(Vector3(0.014, 0.5, 0.014)),
				Vector3(bx - 0.65 + i * 0.26, 0.62, 6.52)))
		_collide(Vector3(bx, 0.45, 6.9), Vector3(1.55, 0.9, 0.85), tilt)
	# tapete gasto no meio + blocos de brinquedo espalhados (v0.8.2:
	# cores apagadas de brinquedo velho, sem saturação de loja)
	_queue_box(mats.wood, Vector3(1.4, 0.015, 4.9), Vector3(3.4, 0.03, 2.2))
	var block_mats: Array = [mats.wood, mats.paper, mats.trim, mats.rust]
	for i in 14:
		# v0.8.3: brinquedo velho não é cubo perfeito alinhado — tamanhos
		# irregulares e alguns tombados de lado
		var bs := rng.randf_range(0.13, 0.23)
		_queue_box_basis(block_mats[i % 4],
			Vector3(rng.randf_range(-1.8, 4.6), bs * 0.42, rng.randf_range(3.9, 5.9)),
			Vector3(bs, bs * rng.randf_range(0.7, 1.0), bs * rng.randf_range(0.8, 1.25)),
			Basis.from_euler(Vector3(
				rng.randf_range(-0.35, 0.35) if i % 3 == 0 else 0.0,
				rng.randf() * TAU,
				rng.randf_range(-0.35, 0.35) if i % 4 == 0 else 0.0)))
	# bola esquecida no canto
	var ball := MeshInstance3D.new()
	var ball_mesh := SphereMesh.new()
	ball_mesh.radius = 0.19
	ball_mesh.height = 0.38
	ball_mesh.radial_segments = 12
	ball_mesh.rings = 8
	ball.mesh = ball_mesh
	ball.material_override = mats.red_paint
	ball.position = Vector3(-2.35, 0.19, 7.35)
	add_child(ball)
	# cavalinho de balanço (corpo, cabeça, patas e balancins)
	var horse := Node3D.new()
	horse.position = Vector3(3.6, 0, 5.2)
	horse.rotation.y = -0.6
	add_child(horse)
	box(horse, Vector3(0, 0.62, 0), Vector3(0.85, 0.3, 0.26), mats.wood, false)
	box(horse, Vector3(0.48, 0.88, 0), Vector3(0.34, 0.42, 0.2), mats.wood, false)
	box(horse, Vector3(0.62, 0.78, 0), Vector3(0.3, 0.16, 0.16), mats.wood, false)
	for sx in [-0.3, 0.3]:
		for sz in [-0.16, 0.16]:
			box(horse, Vector3(sx, 0.32, sz), Vector3(0.09, 0.5, 0.09), mats.wood, false)
		box(horse, Vector3(0, 0.07, sx * 0.75), Vector3(1.25, 0.07, 0.09), mats.trim, false)
	_collide(Vector3(3.6, 0.5, 5.2), Vector3(1.1, 1.0, 0.7), -0.6)
	# mesinha baixa onde fica a caixinha de música + cadeirinhas caídas
	_queue_box(mats.wood, Vector3(4.9, 0.55, 3.1), Vector3(1.1, 0.07, 0.8), 0.0, true)
	for sx in [-0.48, 0.48]:
		for sz in [-0.32, 0.32]:
			_queue_box(mats.wood, Vector3(4.9 + sx, 0.26, 3.1 + sz), Vector3(0.07, 0.52, 0.07))
	_collide(Vector3(4.9, 0.35, 3.1), Vector3(1.1, 0.7, 0.8))
	for chair in [[4.0, 3.9, 0.4], [5.5, 4.3, 2.6]]:
		_queue_box(mats.wood, Vector3(chair[0], 0.16, chair[1]),
			Vector3(0.42, 0.05, 0.42), chair[2])
		_queue_box(mats.wood, Vector3(chair[0], 0.42, chair[1]),
			Vector3(0.42, 0.55, 0.05), chair[2])
	# desenhos de criança na parede (papel, sem texto: história é
	# cutscene), alturas irregulares e um caído no chão perto da porta
	var draw_y := [1.52, 1.38, 1.71, 1.44, 1.63, 1.35]
	for i in 6:
		_queue_box(mats.paper, Vector3(-2.2 + i * 1.45, draw_y[i], 7.86),
			Vector3(0.55, 0.42, 0.02), 0.0)
		_queue_box(block_mats[i % 4], Vector3(-2.2 + i * 1.45, draw_y[i], 7.845),
			Vector3(0.16, 0.24, 0.012), 0.0)
	_queue_box(mats.paper, Vector3(-0.35, 0.015, 3.05), Vector3(0.55, 0.02, 0.42), 0.5)
	# armário pra se esconder dentro da ala + criado-mudo com a pilha
	_locker(Vector3(5.55, 0, 2.45), PI)
	_cabinet(Vector3(-2.2, 0, 3.0), 0.0)
	# rastro pequeno de pegadas de sangue saindo da ala pro corredor
	for i in 5:
		_queue_box(mats.blood, Vector3(-1.0 + (0.14 if i % 2 == 0 else -0.14),
			0.012, 4.6 - i * 0.55), Vector3(0.11, 0.02, 0.24))

func _build_scatter() -> void:
	# papéis e manchas: discos de borda irregular em MultiMesh
	var paper_meshes := [_disc_mesh(11, 0.35), _disc_mesh(12, 0.45), _disc_mesh(13, 0.3)]
	var blood_meshes := [_disc_mesh(21, 0.38), _disc_mesh(22, 0.45), _disc_mesh(23, 0.34)]
	# v0.8.2: papel com causa — montes perto de portas e encostados na
	# parede, quase nada no centro da passagem (sorteio uniforme no
	# corredor inteiro era decoração sem motivo)
	var paper_clusters := [
		Vector2(-16.0, -1.45), Vector2(-15.2, 1.5), Vector2(-6.5, 1.45),
		Vector2(0.5, -1.5), Vector2(10.0, 1.45), Vector2(10.8, -1.45),
		Vector2(-18.8, 0.9), Vector2(13.2, 0.75),
	]
	for i in 32:
		var c: Vector2 = paper_clusters[i % paper_clusters.size()]
		var px := c.x + rng.randf_range(-0.85, 0.85)
		var pz := clampf(c.y + rng.randf_range(-0.3, 0.3), -1.65, 1.65)
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(
			Vector3(rng.randf_range(0.13, 0.19), 1.0, rng.randf_range(0.17, 0.25)))
		_queue_mm("paper%d" % (i % 3), paper_meshes[i % 3], mats.paper,
			Transform3D(basis, Vector3(px, 0.012 + (i % 5) * 0.0007, pz)))
	# papéis também dentro das salas
	var room_ids: Array = ROOMS.keys()
	for i in 18:
		var rect: Rect2 = ROOMS[room_ids[i % room_ids.size()]].rect
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(
			Vector3(rng.randf_range(0.14, 0.2), 1.0, rng.randf_range(0.18, 0.26)))
		_queue_mm("paper%d" % (i % 3), paper_meshes[i % 3], mats.paper,
			Transform3D(basis, Vector3(
				rng.randf_range(rect.position.x + 0.7, rect.end.x - 0.7),
				0.012 + (i % 5) * 0.0007,
				rng.randf_range(rect.position.y + 0.7, rect.end.y - 0.7))))
	# manchas no chão: menos, menores e alongadas no sentido do arrasto
	for i in 8:
		var basis := Basis(Vector3.UP, rng.randf_range(-0.4, 0.4)) * Basis.from_scale(
			Vector3(rng.randf_range(0.3, 0.55), 1.0, rng.randf_range(0.12, 0.22)))
		_queue_mm("blood%d" % (i % 3), blood_meshes[i % 3], mats.blood,
			Transform3D(basis, Vector3(rng.randf_range(-18, 18), 0.01 + (i % 4) * 0.0007,
				rng.randf_range(-1.4, 1.4))))
	# rastro de sangue do morgue em direção ao elevador
	for i in 9:
		var t := i / 8.0
		var s := lerpf(0.55, 0.18, t)
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(
			Vector3(s, 1.0, s * 0.75))
		_queue_mm("blood%d" % (i % 3), blood_meshes[i % 3], mats.blood,
			Transform3D(basis, Vector3(10.4 + t * 8.2, 0.014 + i * 0.0006,
				-1.1 + sin(t * 9.0) * 0.35)))
	# respingos nas paredes: alongados na vertical (escorrido), nunca
	# círculo perfeito — mancha redonda é carimbo de cenário gerado
	var splats := [
		[Vector3(-3.0, 1.35, -1.855), Vector3(PI / 2, 0, 0), 0.30],
		[Vector3(8.0, 1.3, 1.855), Vector3(-PI / 2, 0, 0), 0.26],
		[Vector3(13.855, 1.4, -4.1), Vector3(0, 0, PI / 2), 0.34],
		[Vector3(-2.855, 1.3, -5.2), Vector3(0, 0, -PI / 2), 0.24],
		[Vector3(-17.5, 1.25, -7.855), Vector3(PI / 2, 0, 0), 0.28],
		[Vector3(7.2, 1.35, 7.855), Vector3(-PI / 2, 0, 0), 0.25],
	]
	for i in splats.size():
		var sp: Array = splats[i]
		var basis := Basis.from_euler(sp[1]) * Basis.from_scale(
			Vector3(sp[2], 1.0, sp[2] * 2.1))
		_queue_mm("blood%d" % (i % 3), blood_meshes[i % 3], mats.blood,
			Transform3D(basis, sp[0]))
	# cartazes caídos no chão do corredor
	_queue_box(mats.poster_cross, Vector3(-7.8, 0.02, 0.9), Vector3(0.62, 0.025, 0.93), 0.7)
	_queue_box(mats.poster_eye, Vector3(14.8, 0.02, -0.7), Vector3(0.62, 0.025, 0.93), -0.4)
	# entulho encostado nas paredes do corredor
	for i in 26:
		var side := 1.0 if i % 2 == 0 else -1.0
		var sz := rng.randf_range(0.05, 0.16)
		_queue_box(mats.trim if i % 3 == 0 else mats.dark,
			Vector3(rng.randf_range(-19, 19), sz / 2, side * rng.randf_range(1.45, 1.72)),
			Vector3(sz, sz * rng.randf_range(0.5, 1.0), sz), rng.randf() * TAU)

func _window(pos: Vector3, rot_y: float, boarded := false) -> void:
	var rot := Basis(Vector3.UP, rot_y)
	# vidro com a noite azulada + caixilho + travessas
	_queue_box(mats.window_glow, pos, Vector3(1.5, 1.42, 0.04), rot_y)
	_queue_box(mats.trim, pos + rot * Vector3(0, 0.76, 0.03), Vector3(1.66, 0.09, 0.1), rot_y)
	_queue_box(mats.trim, pos + rot * Vector3(0, -0.76, 0.05), Vector3(1.78, 0.08, 0.18), rot_y)
	_queue_box(mats.trim, pos + rot * Vector3(-0.79, 0, 0.03), Vector3(0.09, 1.6, 0.1), rot_y)
	_queue_box(mats.trim, pos + rot * Vector3(0.79, 0, 0.03), Vector3(0.09, 1.6, 0.1), rot_y)
	_queue_box(mats.dark, pos + rot * Vector3(0, 0, 0.04), Vector3(0.05, 1.42, 0.05), rot_y)
	_queue_box(mats.dark, pos + rot * Vector3(0, 0.05, 0.04), Vector3(1.5, 0.05, 0.05), rot_y)
	for k in 5:  # grades enferrujadas
		_queue_cyl(mats.rust, _local_xf(pos, rot_y, Vector3(-0.64 + k * 0.32, 0, 0.09),
			Basis.from_scale(Vector3(0.02, 1.5, 0.02))))
	if boarded:  # tábuas pregadas na diagonal
		for k in 2:
			var board := box(self, pos + rot * Vector3(0, -0.32 + k * 0.62, 0.13),
				Vector3(1.9, 0.24, 0.035), mats.wood, false, false)
			board.rotation.y = rot_y
			board.rotate_object_local(Vector3(0, 0, 1), 0.42 if k == 0 else -0.35)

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
# Mesmo nº de luzes reais da v0.5 (11 de teto + 2 vermelhas): o ganho vem
# de cor/intensidade/falloff por sala e de emissivo, não de luz nova.
# Fade por distância mais curto: menos luzes ativas por objeto no corredor.
func _ceiling_light(pos: Vector3, flicker: bool, energy: float, color: Color, range_m: float) -> void:
	_queue_box(mats.metal, pos + Vector3(0, 0.13, 0), Vector3(1.5, 0.1, 0.42), 0.0, true)
	_queue_box(mats.trim, pos + Vector3(-0.74, 0.13, 0), Vector3(0.06, 0.12, 0.44))
	_queue_box(mats.trim, pos + Vector3(0.74, 0.13, 0), Vector3(0.06, 0.12, 0.44))
	for sx in [-0.55, 0.55]:
		_queue_cyl(mats.metal, Transform3D(Basis.from_scale(Vector3(0.015, 0.2, 0.015)),
			pos + Vector3(sx, 0.27, 0)))
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	_queue_mm("bulb", _unit_box, mats.lamp_off,
		Transform3D(Basis.from_scale(Vector3(1.34, 0.05, 0.3)), pos))
	var omni := OmniLight3D.new()
	omni.position = pos + Vector3(0, -0.25, 0)
	omni.light_color = color
	omni.light_energy = 0.0
	omni.omni_range = range_m
	omni.omni_attenuation = 1.35  # poças de luz com queda forte = contraste
	omni.shadow_enabled = false
	omni.visible = false  # desligada não custa nada no Compatibility
	omni.distance_fade_enabled = true
	omni.distance_fade_begin = 11.0
	omni.distance_fade_length = 5.0
	add_child(omni)
	var entry := {"light": omni, "flicker": flicker, "energy": energy, "seed": rng.randf() * 100.0}
	ceiling_lights.append(entry)
	if flicker:
		flicker_lights.append(entry)

func _build_lights() -> void:
	# corredor: branco esverdeado doente, intensidade variada por trecho
	# (v0.8.2) — centro é o respiro, trechos que piscam são ponto cego
	var corridor_energy := {-16.0: 0.95, -8.0: 1.05, 0.0: 0.92, 8.0: 1.05, 16.0: 0.95}
	for x in [-16.0, -8.0, 0.0, 8.0, 16.0]:
		_ceiling_light(Vector3(x, WALL_H - 0.15, 0), x == -8.0 or x == 8.0,
			corridor_energy[x], Color(0.78, 0.92, 0.82), 10.0)
	# salas com identidade: morgue frio, energia sódio, resto morno
	var room_light := {
		"morgue": [0.85, Color(0.70, 0.84, 0.96)],
		"energia": [0.95, Color(1.0, 0.80, 0.58)],
		"enfermaria": [0.95, Color(0.86, 0.92, 0.90)],
		"ala_infantil": [0.7, Color(0.72, 0.80, 0.95)],  # azul frio, fraca
	}
	for id in ROOMS:
		var r: Dictionary = ROOMS[id]
		var rect: Rect2 = r.rect
		var cfg: Array = room_light.get(id, [0.9, Color(0.94, 0.88, 0.76)])
		_ceiling_light(Vector3(rect.get_center().x, WALL_H - 0.15, rect.get_center().y),
			id == "morgue" or id == "ala_infantil", cfg[0], cfg[1], 8.5)
	# luz vermelha de emergência nas pontas do corredor (sempre acesa)
	for x in [-19.0, 19.0]:
		var red := OmniLight3D.new()
		red.position = Vector3(x, 2.85, 0)
		red.light_color = Color(1.0, 0.14, 0.09)
		red.light_energy = 0.65
		red.omni_range = 8.0
		red.omni_attenuation = 1.2
		red.shadow_enabled = false  # luz secundária sem sombra (só a lanterna projeta)
		red.distance_fade_enabled = true
		red.distance_fade_begin = 11.0
		red.distance_fade_length = 5.0
		add_child(red)
		_queue_box(mats.dark, Vector3(x, 3.02, 0), Vector3(0.26, 0.1, 0.26))
		_queue_box(mats.red_light, Vector3(x, 2.94, 0), Vector3(0.18, 0.09, 0.18))

var _revisit_done := false
func set_power(on: bool) -> void:
	power_on = on
	# v0.8.2, alteração sutil no trecho revisitado: ao religar a
	# energia, a luz do centro do corredor (a do relógio) volta fraca
	# e piscando — o respiro do meio some na volta pra Enfermaria.
	# Mesmo gatilho, mesma luz, nenhum sistema novo.
	if on and not _revisit_done:
		_revisit_done = true
		for e in ceiling_lights:
			var lp: Vector3 = e.light.position
			if absf(lp.x) < 0.1 and absf(lp.z) < 0.1:
				e.energy *= 0.35
				if not e.flicker:
					e.flicker = true
					flicker_lights.append(e)
	elif not on and _revisit_done:
		# jogo novo: centro do corredor volta a ser respiro
		_revisit_done = false
		for e in ceiling_lights:
			var lp: Vector3 = e.light.position
			if absf(lp.x) < 0.1 and absf(lp.z) < 0.1:
				e.energy /= 0.35
				e.flicker = false
				flicker_lights.erase(e)
	for e in ceiling_lights:
		e.light.light_energy = e.energy * 0.78 if on else 0.0
		e.light.visible = on
	for bm in bulb_mmis:
		bm.material_override = mats.lamp_on if on else mats.lamp_off
	var el := get_node_or_null("ElevatorLight")
	if el:
		el.mesh.material = mats.lamp_on if on else mats.red_light

func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for e in basement_lights:
		if e.flicker:
			var n := sin(t * 43.0 + e.seed) * sin(t * 29.0 + e.seed * 2.0)
			var drop := 0.15 if n > 0.86 else 1.0
			e.light.light_energy = e.energy * drop * (0.92 + 0.08 * sin(t * 80.0 + e.seed))
	if not power_on:
		return
	for e in flicker_lights:
		var n := sin(t * 47.0 + e.seed) * sin(t * 31.0 + e.seed * 2.0)
		var n2 := sin(t * 13.0 + e.seed * 3.0)
		var drop := 0.12 if (n > 0.84 or n2 > 0.975) else 1.0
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
	_item("fuse1", "fuse", Vector3(9.0, 1.15, -4.6), "Pegar fusível", fuse_build)
	_item("fuse2", "fuse", Vector3(0.5, 1.0, -7.4), "Pegar fusível", fuse_build)
	_item("fuse3", "fuse", Vector3(-4.15, 0.95, 3.55), "Pegar fusível", fuse_build)
	var key_build := func(g: Node3D) -> void:
		cyl(g, Vector3(-0.14, 0, 0), 0.09, 0.03, mats.key_glow, Vector3(PI / 2, 0, 0))
		box(g, Vector3(0.05, 0, 0), Vector3(0.3, 0.045, 0.03), mats.key_glow, false, false)
		box(g, Vector3(0.16, -0.06, 0), Vector3(0.05, 0.1, 0.03), mats.key_glow, false, false)
		box(g, Vector3(0.08, -0.05, 0), Vector3(0.05, 0.08, 0.03), mats.key_glow, false, false)
	_item("key", "key", Vector3(10, 1.05, 7.3), "Pegar chave", key_build)
	var bat_build := func(g: Node3D) -> void:
		cyl(g, Vector3.ZERO, 0.05, 0.22, mats.battery)
		cyl(g, Vector3(0, 0.13, 0), 0.025, 0.04, mats.metal)
	_item("bat1", "battery", Vector3(-16, 1.0, -7.4), "Pegar pilha", bat_build)
	_item("bat2", "battery", Vector3(12.4, 0.95, 6.6), "Pegar pilha", bat_build)
	_item("bat3", "battery", Vector3(-13.0, 0.35, 1.4), "Pegar pilha", bat_build)
	_item("bat4", "battery", Vector3(16.5, 0.35, -1.4), "Pegar pilha", bat_build)
	_item("bat5", "battery", Vector3(7.2, 1.0, 3.2), "Pegar pilha", bat_build)
	_item("bat6", "battery", Vector3(-15.5, 1.45, 7.0), "Pegar pilha", bat_build)
	# v0.7: segredo da Ala Infantil — caixinha de música (recompensa:
	# cutscene extra + pilha cheia; custo: o monstro ouve e vem)
	var relic_build := func(g: Node3D) -> void:
		box(g, Vector3.ZERO, Vector3(0.34, 0.16, 0.26), mats.wood, false, false)
		box(g, Vector3(0, 0.11, 0), Vector3(0.36, 0.05, 0.28), mats.red_paint, false, false)
		cyl(g, Vector3(0.22, 0, 0), 0.035, 0.1, mats.key_glow, Vector3(0, 0, PI / 2))
		cyl(g, Vector3(0, 0.2, 0), 0.05, 0.12, mats.key_glow)
	_item("relic_musicbox", "relic", Vector3(4.9, 0.85, 3.1),
		"Pegar caixinha", relic_build)
	_item("bat7", "battery", Vector3(-2.2, 0.82, 3.0), "Pegar pilha", bat_build)
	# botão do elevador
	interactables.append({"id": "elevator", "kind": "elevator", "node": null,
		"pos": Vector3(19.6, 1.3, 1.6), "label": "Chamar elevador", "taken": false})
	_queue_box(mats.metal, Vector3(19.85, 1.3, 1.6), Vector3(0.1, 0.35, 0.22))
	_queue_box(mats.red_light, Vector3(19.78, 1.3, 1.6), Vector3(0.05, 0.1, 0.1))

func animate_items(t: float) -> void:
	for it in interactables:
		if it.kind in ["fuse", "key", "battery", "relic", "director_key", "musicbox2", "keyring"] and not it.taken and it.node:
			it.node.position.y = it.base_y + sin(t * 1.1 + it.phase) * 0.015
			it.node.rotation.y = it.phase + sin(t * 0.35 + it.phase) * 0.25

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
	# v0.9: nós do subsolo (componente separado, sem ponte pro cap.1)
	for x in range(-18, 19, 4):
		_add_nav(_bpos(x, 0, 0))
	_add_nav(_bpos(19, 0, 0))
	for room in [[-16.0, -1], [-16.0, 1], [-6.5, 1], [1.5, 1], [10.0, 1],
			[17.0, 1], [17.0, -1]]:
		var door := _add_nav(_bpos(room[0], 0, room[1] * 1.2))
		var inside := _add_nav(_bpos(room[0], 0, room[1] * 3.4))
		_link(door, inside)
		_link(door, _nearest_nav(_bpos(room[0], 0, 0), door))
	# corredor em cadeia, por andar (nunca liga cap.1 <-> subsolo)
	for basement in [false, true]:
		var corridor: Array = []
		for i in nav_nodes.size():
			if absf(nav_nodes[i].z) < 0.1 and (nav_nodes[i].x > 50.0) == basement:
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
	# remove o nó inicial: ele costuma ficar ATRÁS de quem anda e o
	# monstro ficava voltando pra ele a cada repath (caça a ~1m/s)
	if path.size() > 1:
		path.pop_front()
	return path

# ---------------------------------------------------------------- v0.9
# CAPÍTULO 2 — O Andar de Baixo. Subsolo deslocado +100 em X: mesmo
# shell do cap.1 (corredor + salas), materiais/MultiMesh reaproveitados,
# 8 luzes reais fracas (emergência/vitral), escuro de verdade sem tela
# preta. Norte: Tratamento, Arquivo, Lavanderia, Capela, Escada.
# Sul: Saguão (spawn), Quarto 33 (leste, depois do corredor alagado).
func _bpos(x: float, y: float, z: float) -> Vector3:
	return Vector3(BX + x, y, z)

func _basement_light(pos: Vector3, color: Color, energy: float, range_m: float, flicker := false) -> void:
	var omni := OmniLight3D.new()
	omni.position = pos
	omni.light_color = color
	omni.light_energy = energy
	omni.omni_range = range_m
	omni.omni_attenuation = 1.4
	omni.shadow_enabled = false
	omni.distance_fade_enabled = true
	omni.distance_fade_begin = 9.0
	omni.distance_fade_length = 4.0
	add_child(omni)
	basement_lights.append({"light": omni, "flicker": flicker,
		"energy": energy, "seed": rng.randf() * 100.0})

func _gurney(pos: Vector3, rot_y: float, straps := true) -> void:
	_table(pos, rot_y, mats.metal, true)
	if straps:
		var rot := Basis(Vector3.UP, rot_y)
		for lx in [-0.55, 0.05, 0.6]:
			_queue_box(mats.strap, pos + rot * Vector3(lx, 0.92, 0),
				Vector3(0.09, 0.035, 0.66), rot_y)
			_queue_box(mats.metal, pos + rot * Vector3(lx, 0.94, 0.3),
				Vector3(0.07, 0.03, 0.09), rot_y)

func _shelf(pos: Vector3, rot_y: float) -> void:
	var rot := Basis(Vector3.UP, rot_y)
	_queue_box(mats.rust, pos + Vector3(0, 1.15, 0), Vector3(2.6, 2.3, 0.45), rot_y, true)
	for row in 4:
		_queue_box(mats.dark, pos + rot * Vector3(0, 0.35 + row * 0.55, 0.24),
			Vector3(2.45, 0.42, 0.03), rot_y)
		for k in 6:
			if (k + row) % 4 == 3:
				continue  # buraco na prateleira: arquivo saqueado
			var bm: Material = [mats.paper, mats.wood, mats.trim][(k + row) % 3]
			_queue_box(bm, pos + rot * Vector3(-1.05 + k * 0.42, 0.35 + row * 0.55, 0.27),
				Vector3(0.34, 0.4, 0.06), rot_y + rng.randf_range(-0.04, 0.04))
	_collide(pos + Vector3(0, 1.15, 0), Vector3(2.6, 2.3, 0.5), rot_y)

func _pew(pos: Vector3, rot_y: float) -> void:
	var rot := Basis(Vector3.UP, rot_y)
	_queue_box(mats.wood, pos + Vector3(0, 0.46, 0), Vector3(2.4, 0.07, 0.42), rot_y, true)
	_queue_box(mats.wood, pos + rot * Vector3(0, 0.82, -0.24), Vector3(2.4, 0.55, 0.06), rot_y, true)
	for sx in [-1.1, 1.1]:
		_queue_box(mats.wood, pos + rot * Vector3(sx, 0.3, 0), Vector3(0.08, 0.6, 0.5), rot_y)
	_collide(pos + Vector3(0, 0.45, 0), Vector3(2.4, 0.9, 0.55), rot_y)

func _build_basement() -> void:
	# chão/teto/paredes externas (mesma planta, outro andar)
	_queue_box(mats.floor, _bpos(0, -0.1, 0), Vector3(41, 0.2, 17))
	_collide(_bpos(0, -0.1, 0), Vector3(41, 0.2, 17))
	_queue_box(mats.ceil, _bpos(0, WALL_H + 0.1, 0), Vector3(41, 0.2, 17))
	wall_z(-8, 8, BX - 20)
	wall_x(BX - 20, BX + 20, 8)
	wall_x(BX - 20, BX + 20, -8)
	wall_z(-8, 8, BX + 20)
	# corredor: portas norte Tratamento/Arquivo/Lavanderia/Capela/Escada
	_wall_corridor_b(2.0, [-16.0, -6.5, 1.5, 10.0, 17.0])
	# sul: Saguão / Quarto 33
	_wall_corridor_b(-2.0, [-16.0, 17.0])
	# divisórias
	for dx in [-12.0, -10.0, -3.0, 6.0, 14.0]:
		wall_z(2, 8, BX + dx)
	for dx in [-12.0, 14.0]:
		wall_z(-8, -2, BX + dx)
	# bolsões cegos sul x[-12,14] (parede do corredor já fecha; enche o fundo)
	_queue_box(mats.dark, _bpos(1, WALL_H / 2, -5), Vector3(26, WALL_H, 0.25))
	_occluder(_bpos(1, WALL_H / 2, -5), Vector3(25.94, WALL_H - 0.06, 0.19))
	# placas
	_sign("TRATAMENTO", _bpos(-16, 2.45, 1.84), PI)
	_sign("ARQUIVO MORTO", _bpos(-6.5, 2.45, 1.84), PI, Color(0.88, 0.90, 0.84), 2.2)
	_sign("LAVANDERIA", _bpos(1.5, 2.45, 1.84), PI)
	_sign("CAPELA", _bpos(10, 2.45, 1.84), PI)
	_sign("ESCADA", _bpos(17, 2.45, 1.84), PI, Color(0.72, 0.82, 0.68))
	_sign("SUBSOLO", _bpos(-16, 2.45, -1.84), 0.0, Color(0.85, 0.6, 0.5))
	_sign("QUARTO 33", _bpos(17, 2.45, -1.84), 0.0, Color(0.9, 0.75, 0.6))
	# luzes do subsolo: 8 reais, fracas, motivadas (emergência/vitral)
	for ex in [-17.0, -2.0, 12.0]:  # emergência vermelha do corredor
		_basement_light(_bpos(ex, 2.85, 0), Color(1.0, 0.22, 0.14), 0.55, 8.0, ex == -2.0)
		_queue_box(mats.dark, _bpos(ex, 3.02, 0), Vector3(0.26, 0.1, 0.26))
		_queue_box(mats.red_light, _bpos(ex, 2.94, 0), Vector3(0.18, 0.09, 0.18))
	_basement_light(_bpos(-16, 2.9, -5), Color(0.9, 0.75, 0.6), 0.5, 8.0, true)   # saguão
	_basement_light(_bpos(-16, 2.9, 5), Color(0.75, 0.9, 0.85), 0.55, 8.5, true)  # tratamento
	_basement_light(_bpos(1.5, 2.9, 5), Color(0.7, 0.85, 0.9), 0.5, 9.0, true)    # lavanderia
	_basement_light(_bpos(10, 2.4, 6.8), Color(0.35, 0.5, 0.95), 0.85, 9.0)       # vitral
	_basement_light(_bpos(17, 2.2, -5), Color(0.85, 0.6, 0.45), 0.4, 7.0, true)   # quarto 33
	# tubulação do teto + cabos caídos (anti-bloco, igual cap.1)
	for zz in [-1.7, 1.7]:
		_queue_cyl_between(mats.rust, _bpos(-19.5, 3.15, zz), _bpos(19.5, 3.15, zz), 0.09)
	for cx in [-9.0, 5.0, 15.0]:
		_queue_cyl_between(mats.dark, _bpos(cx, 3.28, -1.85), _bpos(cx + 0.3, 2.92, -0.4), 0.018)
		_queue_cyl_between(mats.dark, _bpos(cx + 0.3, 2.92, -0.4), _bpos(cx - 0.15, 3.28, 1.85), 0.018)
	_build_saguao()
	_build_tratamento()
	_build_arquivo()
	_build_lavanderia()
	_build_capela()
	_build_quarto33()
	_build_escada()
	_build_flooded()
	_build_basement_items()

func _wall_corridor_b(z: float, doors: Array) -> void:
	# igual _wall_corridor mas sem corrimão/armários do cap.1 e com BX
	var cuts: Array = [-20.0]
	for d in doors:
		cuts.append(d - 0.65)
		cuts.append(d + 0.65)
	cuts.append(20.0)
	var i := 0
	while i < cuts.size() - 1:
		var x0: float = BX + cuts[i]
		var x1: float = BX + cuts[i + 1]
		if i % 2 == 0:
			_wall_run_x(x0, x1, z)
		else:
			_queue_box(mats.wall, Vector3((x0 + x1) / 2, (WALL_H + 2.25) / 2, z),
				Vector3(x1 - x0, WALL_H - 2.25, 0.25), 0.0, true)
			_collide(Vector3((x0 + x1) / 2, (WALL_H + 2.25) / 2, z),
				Vector3(x1 - x0, WALL_H - 2.25, 0.25))
			_door_frame((x0 + x1) / 2, z)
		i += 1
	var side := int(signf(z))
	for k in doors.size():
		_door_leaf(BX + doors[k], z, side, k % 2 == 1)

func _build_saguao() -> void:
	# portas do elevador quebrado na parede oeste + bancos tortos
	for sz in [-0.5, 0.5]:
		_queue_box(mats.metal, _bpos(-19.82, 1.2, -5 + sz), Vector3(0.14, 2.4, 0.98), 0.0, true)
	_queue_box(mats.trim, _bpos(-19.8, 2.58, -5), Vector3(0.18, 0.36, 2.5))
	_queue_box(mats.red_light, _bpos(-19.7, 2.58, -5), Vector3(0.06, 0.13, 0.3))
	_queue_box(mats.dark, _bpos(-19.78, 1.2, -5), Vector3(0.05, 2.4, 0.07))  # fresta
	for bx in [-17.5, -14.5]:
		_queue_box(mats.wood, _bpos(bx, 0.46, -7.3), Vector3(2.2, 0.07, 0.45), 0.04 if bx < -16 else -0.1, true)
		_queue_box(mats.wood, _bpos(bx, 0.85, -7.55), Vector3(2.2, 0.5, 0.06), 0.0, true)
		_collide(_bpos(bx, 0.45, -7.35), Vector3(2.2, 0.9, 0.55))
	_locker(_bpos(-12.6, 0, -3.0), -PI / 2)
	_poster("poster_warn", _bpos(-16, 1.8, -2.16), PI, 0.06)
	_extinguisher(_bpos(-19.5, 0, -2.6), PI / 2)

func _build_tratamento() -> void:
	_gurney(_bpos(-17.8, 0, 5.2), 0.12)
	_gurney(_bpos(-14.6, 0, 6.4), PI - 0.08)
	_gurney(_bpos(-13.9, 0, 3.7), PI / 2 + 0.2, false)
	# aparelho de choque procedural: caixa, mostradores, cabos, eletrodos
	_queue_box(mats.metal, _bpos(-19.2, 0.85, 5.0), Vector3(0.9, 1.7, 1.5), 0.0, true)
	_collide(_bpos(-19.2, 0.85, 5.0), Vector3(0.9, 1.7, 1.5))
	for k in 3:
		_queue_cyl(mats.paper, Transform3D(
			Basis.from_euler(Vector3(0, 0, PI / 2)) * Basis.from_scale(Vector3(0.14, 0.04, 0.14)),
			_bpos(-18.72, 1.35 - k * 0.38, 4.65)))
		_queue_box(mats.red_light if k == 0 else mats.dark,
			_bpos(-18.72, 1.35 - k * 0.38, 5.15), Vector3(0.05, 0.07, 0.07))
	_queue_box(mats.hazard, _bpos(-18.72, 0.32, 5.0), Vector3(0.05, 0.3, 1.3))
	_queue_cyl_between(mats.dark, _bpos(-18.8, 1.5, 5.4), _bpos(-17.9, 0.95, 5.3), 0.022)
	_queue_cyl_between(mats.dark, _bpos(-18.8, 1.2, 5.6), _bpos(-17.7, 0.92, 5.0), 0.022)
	_queue_box(mats.metal, _bpos(-17.85, 0.95, 5.3), Vector3(0.16, 0.05, 0.16))
	_queue_box(mats.metal, _bpos(-17.65, 0.93, 5.0), Vector3(0.16, 0.05, 0.16))
	_table(_bpos(-13.2, 0, 7.3), 0, mats.metal)
	_iv_stand(_bpos(-18.9, 0, 6.8))
	_locker(_bpos(-12.6, 0, 3.0), -PI / 2)
	_poster("poster_eye", _bpos(-16, 1.85, 7.86), PI, -0.05)

func _build_arquivo() -> void:
	# labirinto curto de estantes com vãos alternados
	_shelf(_bpos(-8.6, 0, 4.2), 0.0)
	_shelf(_bpos(-5.2, 0, 4.2), 0.0)
	_shelf(_bpos(-6.9, 0, 6.6), 0.0)
	_shelf(_bpos(-9.5, 0, 6.6), PI / 2)
	_shelf(_bpos(-3.6, 0, 6.4), PI / 2)
	_table(_bpos(-6.5, 0, 7.35), 0, mats.wood)
	for i in 12:  # papéis caídos entre estantes
		_queue_box_basis(mats.paper, _bpos(rng.randf_range(-9.4, -3.8), 0.03,
			rng.randf_range(2.8, 7.4)), Vector3(0.3, 0.02, 0.42),
			Basis.from_euler(Vector3(0, rng.randf() * TAU, 0)))

func _build_lavanderia() -> void:
	for k in 4:
		var tx := -1.6 + k * 2.1
		_queue_cyl(mats.rust, Transform3D(Basis.from_scale(Vector3(0.85, 1.05, 0.85)),
			_bpos(tx, 0.53, 6.7)))
		_queue_cyl(mats.water, Transform3D(Basis.from_scale(Vector3(0.76, 0.04, 0.76)),
			_bpos(tx, 1.02, 6.7)))
		_queue_cyl_between(mats.metal, _bpos(tx, 1.1, 7.4), _bpos(tx, 2.6, 7.8), 0.045)
		_collide(_bpos(tx, 0.55, 6.7), Vector3(1.6, 1.1, 1.6))
	# varal de lençóis + vapor barato (planos translúcidos inclinados)
	_queue_cyl_between(mats.metal, _bpos(-2.4, 2.5, 4.6), _bpos(5.4, 2.5, 4.6), 0.02)
	for k in 5:
		_queue_box(mats.sheet, _bpos(-1.8 + k * 1.55, 1.85, 4.6 + (0.05 if k % 2 else -0.05)),
			Vector3(1.25, 1.3, 0.03), rng.randf_range(-0.06, 0.06))
	for k in 6:
		_queue_box_basis(mats.steam, _bpos(-1.5 + k * 1.3, 1.7 + (k % 3) * 0.35, 6.2),
			Vector3(1.5, 0.9, 0.02),
			Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.5, 0.5), 0.2)))
	# bomba: motor, tubo grosso pro corredor, válvula vermelha
	_queue_box(mats.rust, _bpos(5.2, 0.55, 3.2), Vector3(1.3, 1.1, 1.0), 0.1, true)
	_queue_cyl(mats.metal, Transform3D(
		Basis.from_euler(Vector3(0, 0, PI / 2)) * Basis.from_scale(Vector3(0.34, 0.9, 0.34)),
		_bpos(5.2, 1.25, 3.2)))
	_queue_cyl_between(mats.rust, _bpos(5.2, 1.3, 3.2), _bpos(5.9, 2.9, 2.4), 0.11)
	_queue_cyl(mats.red_paint, Transform3D(
		Basis.from_euler(Vector3(PI / 2, 0, 0)) * Basis.from_scale(Vector3(0.17, 0.04, 0.17)),
		_bpos(5.2, 1.62, 2.62)))
	_collide(_bpos(5.2, 0.7, 3.2), Vector3(1.4, 1.4, 1.1))
	_locker(_bpos(-2.4, 0, 2.75), PI)

func _build_capela() -> void:
	for row in 3:
		_pew(_bpos(8.3, 0, 4.3 + row * 1.15), PI / 2)
		_pew(_bpos(11.7, 0, 4.3 + row * 1.15), PI / 2)
	# altar + cruz torta
	_queue_box(mats.wood, _bpos(10, 0.55, 7.2), Vector3(2.2, 1.1, 0.7), 0.03, true)
	_queue_box(mats.sheet, _bpos(10, 1.14, 7.2), Vector3(2.3, 0.06, 0.8), 0.03)
	_collide(_bpos(10, 0.55, 7.2), Vector3(2.2, 1.1, 0.7))
	_queue_box_basis(mats.wood, _bpos(10, 2.35, 7.8), Vector3(0.09, 1.3, 0.06),
		Basis(Vector3.BACK, 0.09))
	_queue_box_basis(mats.wood, _bpos(10, 2.55, 7.8), Vector3(0.75, 0.09, 0.06),
		Basis(Vector3.BACK, 0.09))
	# vitral quebrado: grade de vidros coloridos, buracos escuros
	var glass_mats: Array = [mats.glass_blue, mats.glass_red, mats.glass_amber, mats.glass_blue]
	for gx in 5:
		for gy in 4:
			if (gx * 4 + gy) % 5 == 3:
				_queue_box(mats.dark, _bpos(8.9 + gx * 0.55, 1.35 + gy * 0.55, 7.88),
					Vector3(0.48, 0.48, 0.04))
			else:
				_queue_box(glass_mats[(gx + gy) % 4],
					_bpos(8.9 + gx * 0.55, 1.35 + gy * 0.55, 7.88), Vector3(0.48, 0.48, 0.04))
	_queue_box(mats.trim, _bpos(10, 3.32, 7.86), Vector3(3.0, 0.09, 0.08))
	_queue_box(mats.trim, _bpos(10, 1.02, 7.86), Vector3(3.0, 0.09, 0.08))
	_queue_box(mats.trim, _bpos(8.58, 2.17, 7.86), Vector3(0.09, 2.4, 0.08))
	_queue_box(mats.trim, _bpos(11.42, 2.17, 7.86), Vector3(0.09, 2.4, 0.08))
	for k in 4:  # velas apagadas no altar
		_queue_cyl(mats.paper, Transform3D(Basis.from_scale(Vector3(0.035, 0.22, 0.035)),
			_bpos(9.3 + k * 0.45, 1.28, 7.15)))

func _build_quarto33() -> void:
	# cela: grades na parede leste, cama com correias, riscos na parede
	for k in 9:
		_queue_cyl(mats.rust, Transform3D(Basis.from_scale(Vector3(0.025, 2.6, 0.025)),
			_bpos(19.55, 1.3, -7.2 + k * 0.55)))
	_queue_cyl_between(mats.rust, _bpos(19.55, 2.55, -7.4), _bpos(19.55, 2.55, -2.9), 0.03)
	_gurney(_bpos(16.8, 0, -6.6), 0.05)
	_cabinet(_bpos(15.2, 0, -7.5), 0.0)
	_queue_box(mats.dark, _bpos(17.6, 0.012, -4.6), Vector3(0.52, 0.024, 0.52))  # ralo
	for k in 14:  # riscos de contagem na parede (sem texto: só marcas)
		_queue_box_basis(mats.dark, _bpos(14.35, 1.5 - (k / 7) * 0.35, -6.4 + (k % 7) * 0.16),
			Vector3(0.02, 0.24, 0.03), Basis(Vector3.RIGHT, rng.randf_range(-0.15, 0.15)))
	_sign("33", _bpos(16.8, 2.5, -7.84), 0.0, Color(0.75, 0.3, 0.25), 0.8)
	_locker(_bpos(14.6, 0, -2.75), 0.0)

func _build_escada() -> void:
	# escada de serviço subindo pra leste, portão no topo (chave do diretor)
	for k in 8:
		_queue_box(mats.metal, _bpos(15.2 + k * 0.52, 0.14 + k * 0.24, 5.0),
			Vector3(0.55, 0.28 + k * 0.24, 2.2), 0.0, true)
		_collide(_bpos(15.2 + k * 0.52, (0.28 + k * 0.24) / 2, 5.0),
			Vector3(0.55, 0.28 + k * 0.24, 2.2))
	_queue_cyl_between(mats.rust, _bpos(14.9, 1.0, 3.95), _bpos(19.2, 2.9, 3.95), 0.035)
	_queue_cyl_between(mats.rust, _bpos(14.9, 1.0, 6.05), _bpos(19.2, 2.9, 6.05), 0.035)
	# portão de grades no topo + placa de saída
	for k in 7:
		_queue_cyl(mats.metal, Transform3D(Basis.from_scale(Vector3(0.025, 2.2, 0.025)),
			_bpos(19.45, 2.6, 4.05 + k * 0.32)))
	_queue_box(mats.exit_green, _bpos(19.8, 3.15, 5.0), Vector3(0.05, 0.16, 0.9))
	_locker(_bpos(14.6, 0, 2.75), PI)

func _build_flooded() -> void:
	# água no trecho leste do corredor (x 10.5..20): plano translúcido
	water_mesh = box(self, _bpos(15.25, 0.14, 0), Vector3(9.5, 0.28, 3.9),
		mats.water, false, false)
	water_mesh.name = "FloodWater"
	# entulho/grade caída barrando a parte funda até drenar
	for k in 8:
		_queue_cyl(mats.rust, Transform3D(
			Basis.from_euler(Vector3(0, 0, rng.randf_range(-0.12, 0.12))) *
			Basis.from_scale(Vector3(0.03, 1.9, 0.03)),
			_bpos(13.8, 0.95, -1.75 + k * 0.5)))
	_queue_box_basis(mats.metal, _bpos(13.8, 0.5, 0.9), Vector3(0.5, 1.0, 1.6),
		Basis.from_euler(Vector3(0.2, 0.15, 0.35)))
	flood_gate_body = _collide(_bpos(13.8, 1.0, 0), Vector3(0.45, 2.0, 4.0))
	flood_gate_body.name = "FloodGate"
	for i in 8:  # caixas boiando/tombadas na água rasa
		_queue_box_basis(mats.wood, _bpos(rng.randf_range(10.8, 13.2), 0.22,
			rng.randf_range(-1.5, 1.5)), Vector3(0.45, 0.3, 0.45),
			Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, 0.2)))

func set_drained(on: bool) -> void:
	drained = on
	if water_mesh:
		water_mesh.position.y = 0.02 if on else 0.14
		water_mesh.scale.y = 0.25 if on else 1.0
	if flood_gate_body:
		flood_gate_body.collision_layer = 0 if on else 1
		flood_gate_body.collision_mask = 0 if on else 1
	if placed_musicbox:
		placed_musicbox.visible = false

func show_placed_musicbox() -> void:
	if placed_musicbox == null:
		placed_musicbox = box(self, _bpos(16.8, 1.02, -6.6),
			Vector3(0.34, 0.16, 0.26), mats.wood, false, false)
	placed_musicbox.visible = true

func _build_basement_items() -> void:
	var bat_build := func(g: Node3D) -> void:
		cyl(g, Vector3.ZERO, 0.05, 0.22, mats.battery)
		cyl(g, Vector3(0, 0.13, 0), 0.025, 0.04, mats.metal)
	_item("bat8", "battery", _bpos(-6.5, 1.0, 7.35), "Pegar pilha", bat_build)
	_item("bat9", "battery", _bpos(10, 1.35, 7.2), "Pegar pilha", bat_build)
	_item("bat10", "battery", _bpos(-16, 0.75, -7.3), "Pegar pilha", bat_build)
	# chaveiro vazio no Tratamento (decisão: chave foi levada pro Quarto 33)
	var ring_build := func(g: Node3D) -> void:
		cyl(g, Vector3.ZERO, 0.11, 0.025, mats.key_glow, Vector3(PI / 2, 0, 0))
		for k in 3:
			box(g, Vector3(-0.06 + k * 0.06, -0.13, 0), Vector3(0.025, 0.12, 0.02),
				mats.metal, false, false)
	_item("keyring", "keyring", _bpos(-13.2, 1.02, 7.3), "Chaveiro", ring_build)
	interactables.append({"id": "pump", "kind": "pump", "node": null,
		"pos": _bpos(5.2, 1.2, 2.7), "label": "Religar a bomba", "taken": false})
	# Quarto 33: caixinha original na cama + chave do diretor no criado-mudo
	var box_build := func(g: Node3D) -> void:
		box(g, Vector3.ZERO, Vector3(0.34, 0.16, 0.26), mats.wood, false, false)
		box(g, Vector3(0, 0.11, 0), Vector3(0.36, 0.05, 0.28), mats.red_paint, false, false)
		cyl(g, Vector3(0.22, 0, 0), 0.035, 0.1, mats.key_glow, Vector3(0, 0, PI / 2))
	_item("musicbox2", "musicbox2", _bpos(16.8, 1.05, -6.6),
		"Pegar caixinha", box_build)
	var dkey_build := func(g: Node3D) -> void:
		cyl(g, Vector3(-0.16, 0, 0), 0.11, 0.035, mats.key_glow, Vector3(PI / 2, 0, 0))
		box(g, Vector3(0.06, 0, 0), Vector3(0.36, 0.055, 0.035), mats.key_glow, false, false)
		box(g, Vector3(0.19, -0.07, 0), Vector3(0.06, 0.12, 0.035), mats.key_glow, false, false)
	_item("director_key", "director_key", _bpos(15.2, 0.85, -7.5),
		"Chave do diretor", dkey_build)
	interactables.append({"id": "bed33", "kind": "bed33", "node": null,
		"pos": _bpos(16.8, 0.95, -6.0), "label": "Cama do 33", "taken": false})
	interactables.append({"id": "stairs", "kind": "stairs", "node": null,
		"pos": _bpos(18.9, 2.2, 5.0), "label": "Subir a escada", "taken": false})
	_locker(_bpos(-9, 0, 1.63), PI)
	_locker(_bpos(6, 0, -1.63), 0.0)
