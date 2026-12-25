extends CanvasLayer
## HUD completa construída em código: menu, objetivo, legenda de cutscene,
## controles touch (joystick + botões), morte, pausa, qualidade, FPS.

signal play_pressed
signal continue_pressed
signal skip_pressed
signal quality_changed(q: int)
signal interact_pressed
signal flashlight_pressed
signal pause_changed(paused: bool)
signal continue_save_pressed
signal chapter2_pressed
signal restart_pressed
signal menu_pressed
signal volume_changed(pct: float)
signal ui_click

var player_ref: Node = null
var objective_label: Label
var arrow_label: Label
var items_label: Label
var battery_bar: ProgressBar
var battery_label: Label
var stamina_bar: ProgressBar
var prompt_label: Label
var subtitle_label: Label
var act_card: Label
var fps_label: Label
var crosshair: Label
var vignette: ColorRect
var fade_rect: ColorRect
var post_rect: ColorRect  # v0.9: vinheta+grão de filme (leve, adaptativo)
var fade_tween: Tween
var menu_panel: Control
var death_panel: Control
var pause_panel: Control
var end_panel: Control
var touch_layer: Control
var skip_button: Button
var joy_base: Control
var joy_knob: Control
var joy_id := -1
var joy_center := Vector2.ZERO
var look_id := -1
var look_last := Vector2.ZERO
var btn_run: Button
var btn_crouch: Button
var touch_buttons: Array[Button] = []
var objective_pos := Vector3.ZERO
var has_objective := false
var show_fps := false
var arrow_mode := 0  # 0 discreta (padrão) 1 desligada
var locker_overlay: ColorRect
var subtitle_bg: ColorRect
var bar_top: ColorRect
var bar_bottom: ColorRect
var quality := 0  # 0 auto 1 alto 2 médio 3 baixo
var hud_scale := 1.0
var prompt_ttl := 0.0
var objective_ttl := 0.0  # objetivo desbota após alguns segundos
var items_ttl := 0.0  # itens só aparecem ao mudar
var game_visible := true
var volume_pct := 100.0
var menu_quality_btn: Button
var pause_quality_btn: Button
var volume_btn: Button
var continue_save_btn: Button

const BTN := 96.0

func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_post()
	_build_vignette()
	_build_locker_overlay()
	_build_game_hud()
	_build_touch()
	_build_menu()
	_build_death()
	_build_pause()
	_build_end()
	fade_rect = ColorRect.new()
	fade_rect.color = Color(0, 0, 0, 1)
	fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# fade fica ABAIXO dos painéis (menu/morte/pausa/fim): era o bug da
	# tela preta após o jumpscare — fade opaco cobria o "VOCÊ MORREU"
	fade_rect.z_index = 5
	add_child(fade_rect)

func _build_post() -> void:
	# Pós leve de cinema: vinheta suave + grão sutil + aberração mínima
	# nas bordas. Um quad só; a qualidade adaptativa desliga nos degraus
	# baixos (set_post) pra não custar FPS no moto g05.
	post_rect = ColorRect.new()
	post_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	post_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post_rect.z_index = 1
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_nearest;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	vec2 uv = UV;
	vec2 d = uv - vec2(0.5);
	float vig = smoothstep(0.95, 0.45, length(d) * 1.35);
	vec3 col = texture(screen, uv).rgb;
	col *= mix(0.72, 1.0, vig);
	float grain = hash(uv * vec2(1920.0, 1080.0) + fract(TIME) * 7.0) - 0.5;
	col += grain * 0.028 * (1.0 - vig * 0.5);
	COLOR = vec4(col, 1.0);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	post_rect.material = mat
	add_child(post_rect)

func set_post(on: bool) -> void:
	if post_rect:
		post_rect.visible = on

func _label(text: String, size: int, color := Color(0.92, 0.92, 0.88)) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l

func _button(text: String, size := 30) -> Button:
	# v0.8.2 (auditoria de UI): placa esmaltada de hospital — fundo
	# verde-azulejo escuro opaco, borda fina cor de osso, canto quase
	# reto. Sem vidro, sem brilho, sem arredondado de template mobile.
	# Vermelho sangue só no toque (cor de alerta da paleta).
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(340, 64)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.055, 0.09, 0.08, 0.94)
	normal.border_color = Color(0.91, 0.89, 0.82, 0.38)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(6)
	normal.shadow_color = Color(0, 0, 0, 0.55)
	normal.shadow_size = 4
	normal.shadow_offset = Vector2(0, 2)
	normal.content_margin_top = 10
	normal.content_margin_bottom = 10
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.09, 0.13, 0.11, 0.96)
	hover.border_color = Color(0.91, 0.89, 0.82, 0.65)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.35, 0.07, 0.06, 0.96)
	pressed.border_color = Color(0.91, 0.89, 0.82, 0.8)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", Color(0.91, 0.89, 0.82))
	b.add_theme_color_override("font_hover_color", Color(0.95, 0.93, 0.87))
	b.add_theme_color_override("font_pressed_color", Color(0.95, 0.93, 0.87))
	b.pressed.connect(func() -> void: ui_click.emit())
	return b

func _build_vignette() -> void:
	vignette = ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float danger = 0.0;
uniform float time_v = 0.0;
void fragment() {
	vec2 c = UV - vec2(0.5);
	float d = length(c) * 1.45;
	float a = smoothstep(0.55, 1.15, d) * 0.72;
	float pulse = danger * (0.35 + 0.2 * sin(time_v * 6.0)) * smoothstep(0.25, 1.0, d);
	COLOR = vec4(vec3(pulse * 0.55, 0.0, 0.0), clamp(a + pulse, 0.0, 0.92));
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	vignette.material = sm
	add_child(vignette)

func _build_locker_overlay() -> void:
	# visão pelas frestas: faixas escuras com vãos na altura dos olhos,
	# corredor visível entre elas (não é tela preta total)
	locker_overlay = ColorRect.new()
	locker_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	locker_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
void fragment() {
	vec2 uv = UV;
	float slit = smoothstep(0.30, 0.335, uv.y) * (1.0 - smoothstep(0.375, 0.41, uv.y));
	slit += smoothstep(0.44, 0.47, uv.y) * (1.0 - smoothstep(0.50, 0.53, uv.y));
	slit += smoothstep(0.56, 0.585, uv.y) * (1.0 - smoothstep(0.615, 0.645, uv.y));
	vec2 c = uv - vec2(0.5);
	float edge = smoothstep(0.32, 0.72, length(c * vec2(1.15, 1.5)));
	float a = clamp(0.94 - slit * 0.88 + edge * 0.25, 0.0, 0.97);
	COLOR = vec4(vec3(0.0), a);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	locker_overlay.material = sm
	locker_overlay.visible = false
	add_child(locker_overlay)

func set_locker_view(v: bool) -> void:
	if locker_overlay:
		locker_overlay.visible = v

func set_cinematic(v: bool) -> void:
	if bar_top:
		bar_top.visible = v
		bar_bottom.visible = v
	if subtitle_bg:
		subtitle_bg.visible = v and subtitle_label.text != ""

func set_danger(v: float) -> void:
	var sm := vignette.material as ShaderMaterial
	sm.set_shader_parameter("danger", clampf(v, 0.0, 1.0))
	sm.set_shader_parameter("time_v", Time.get_ticks_msec() / 1000.0)

func _build_game_hud() -> void:
	# v0.8.2: HUD contextual — objetivo pequeno cor de osso que desbota,
	# itens só ao mudar, seta discreta. Nada permanente competindo com
	# o cenário (ver AUDITORIA-LEVEL-UI.md).
	objective_label = _label("", 21, Color(0.91, 0.89, 0.82, 0.92))
	objective_label.position = Vector2(24, 16)
	add_child(objective_label)
	arrow_label = _label("➤", 16, Color(0.91, 0.89, 0.82, 0.5))
	arrow_label.position = Vector2(24, 46)
	arrow_label.pivot_offset = Vector2(9, 11)
	add_child(arrow_label)
	items_label = _label("", 20, Color(0.91, 0.89, 0.82, 0.85))
	items_label.position = Vector2(24, 74)
	add_child(items_label)
	fps_label = _label("", 20, Color(0.6, 1.0, 0.6))
	fps_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	fps_label.position = Vector2(-130, 14)
	add_child(fps_label)
	crosshair = _label("·", 30, Color(0.91, 0.89, 0.82, 0.45))
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.position = Vector2(-6, -22)
	add_child(crosshair)
	prompt_label = _label("", 26, Color(0.91, 0.89, 0.82))
	prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_label.position = Vector2(-260, -190)
	prompt_label.size = Vector2(520, 44)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(prompt_label)
	bar_top = ColorRect.new()
	bar_top.color = Color(0, 0, 0, 0.92)
	bar_top.anchor_right = 1.0
	bar_top.offset_bottom = 52
	bar_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_top.visible = false
	add_child(bar_top)
	bar_bottom = ColorRect.new()
	bar_bottom.color = Color(0, 0, 0, 0.92)
	bar_bottom.anchor_left = 0.0
	bar_bottom.anchor_right = 1.0
	bar_bottom.anchor_top = 1.0
	bar_bottom.anchor_bottom = 1.0
	bar_bottom.offset_top = -52
	bar_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_bottom.visible = false
	add_child(bar_bottom)
	subtitle_bg = ColorRect.new()
	subtitle_bg.color = Color(0, 0, 0, 0.62)
	subtitle_bg.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	subtitle_bg.position = Vector2(-580, -140)
	subtitle_bg.size = Vector2(1160, 104)
	subtitle_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitle_bg.visible = false
	add_child(subtitle_bg)
	subtitle_label = _label("", 38, Color(1, 1, 1))
	subtitle_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	subtitle_label.position = Vector2(-560, -130)
	subtitle_label.size = Vector2(1120, 90)
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(subtitle_label)
	act_card = _label("", 58, Color(0.95, 0.93, 0.88))
	act_card.set_anchors_preset(Control.PRESET_CENTER)
	act_card.position = Vector2(-500, -170)
	act_card.size = Vector2(1000, 200)
	act_card.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	act_card.modulate.a = 0.0
	add_child(act_card)
	# barras finas e contextuais (v0.8.2): pilha só abaixo de 45%,
	# fôlego só abaixo de 99% — visibilidade decidida no _process.
	# Sem rótulo "Lanterna": a barra encostada no canto já se explica.
	battery_bar = _bar(Vector2(24, -52), Color(0.85, 0.72, 0.42, 0.9))
	stamina_bar = _bar(Vector2(24, -36), Color(0.91, 0.89, 0.82, 0.75))
	battery_label = _label("", 20)
	var bl := battery_label
	bl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl.position = Vector2(24, -98)
	bl.visible = false
	add_child(bl)
	skip_button = _button("Pular", 24)
	skip_button.custom_minimum_size = Vector2(180, 56)
	skip_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	skip_button.position = Vector2(-210, -86)
	skip_button.visible = false
	skip_button.pressed.connect(func() -> void: skip_pressed.emit())
	add_child(skip_button)

func _bar(pos: Vector2, color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.min_value = 0
	bar.max_value = 100
	bar.value = 100
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(180, 8)
	bar.size = Vector2(180, 8)
	bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bar.position = pos
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.04, 0.04, 0.035, 0.6)
	bg.set_corner_radius_all(2)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(2)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	add_child(bar)
	return bar

func _touch_button(text: String, anchor: int, pos: Vector2, diam := BTN) -> Button:
	# círculo translúcido escuro, borda fina clara, ícone em cima e
	# rótulo embaixo; tocar/ativar acende em vermelho/âmbar bem visível
	var b := _button(text, 30 if text.length() <= 2 else (17 if text.length() > 6 else 21))
	b.custom_minimum_size = Vector2(diam, diam)
	b.size = Vector2(diam, diam)
	b.set_anchors_preset(anchor)
	b.position = pos
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.055, 0.09, 0.08, 0.34)
	normal.border_color = Color(0.91, 0.89, 0.82, 0.42)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(int(diam / 2.0))
	normal.shadow_color = Color(0, 0, 0, 0.4)
	normal.shadow_size = 4
	normal.shadow_offset = Vector2(0, 2)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.09, 0.13, 0.11, 0.5)
	hover.border_color = Color(0.91, 0.89, 0.82, 0.7)
	var pressed := normal.duplicate() as StyleBoxFlat
	# estado ativo em osso, não vermelho: vermelho é só alerta/perigo
	pressed.bg_color = Color(0.91, 0.89, 0.82, 0.30)
	pressed.border_color = Color(0.91, 0.89, 0.82, 0.95)
	pressed.set_border_width_all(3)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	touch_layer.add_child(b)
	touch_buttons.append(b)
	return b

func _on_touch_button(pos: Vector2) -> bool:
	for b in touch_buttons:
		if b.visible and b.get_global_rect().grow(6.0).has_point(pos):
			return true
	return false

func _build_touch() -> void:
	touch_layer = Control.new()
	touch_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(touch_layer)
	joy_base = Control.new()
	joy_base.size = Vector2(190, 190)
	joy_base.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	joy_base.position = Vector2(36, -240)
	joy_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var base_draw := Panel.new()
	var base_sb := StyleBoxFlat.new()
	base_sb.bg_color = Color(0.055, 0.09, 0.08, 0.18)
	base_sb.border_color = Color(0.91, 0.89, 0.82, 0.26)
	base_sb.set_border_width_all(2)
	base_sb.set_corner_radius_all(95)
	base_draw.add_theme_stylebox_override("panel", base_sb)
	base_draw.size = Vector2(190, 190)
	base_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	joy_base.add_child(base_draw)
	# v0.8.2: sem cruzeta — o joystick aparece sob o polegar, não
	# precisa desenhar alvo na tela
	joy_knob = Panel.new()
	var knob_sb := StyleBoxFlat.new()
	knob_sb.bg_color = Color(0.91, 0.89, 0.82, 0.24)
	knob_sb.border_color = Color(0.91, 0.89, 0.82, 0.5)
	knob_sb.set_border_width_all(2)
	knob_sb.set_corner_radius_all(42)
	knob_sb.shadow_color = Color(0, 0, 0, 0.5)
	knob_sb.shadow_size = 6
	knob_sb.shadow_offset = Vector2(0, 3)
	(joy_knob as Panel).add_theme_stylebox_override("panel", knob_sb)
	joy_knob.size = Vector2(84, 84)
	joy_knob.position = Vector2(53, 53)
	joy_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	joy_base.add_child(joy_knob)
	touch_layer.add_child(joy_base)
	# v0.8.2: texto seco, sem ícone de emoji — placa, não aplicativo
	var btn_interact := _touch_button("MÃO", Control.PRESET_BOTTOM_RIGHT, Vector2(-152, -314), 112.0)
	btn_interact.pressed.connect(func() -> void: interact_pressed.emit())
	btn_run = _touch_button("CORRER", Control.PRESET_BOTTOM_RIGHT, Vector2(-286, -190))
	btn_crouch = _touch_button("AGACHAR", Control.PRESET_BOTTOM_RIGHT, Vector2(-180, -178))
	var btn_light := _touch_button("LUZ", Control.PRESET_TOP_RIGHT, Vector2(-118, 60), 86.0)
	btn_light.pressed.connect(func() -> void: flashlight_pressed.emit())
	var btn_pause := _touch_button("❚❚", Control.PRESET_TOP_RIGHT, Vector2(-118, 158), 86.0)
	btn_pause.pressed.connect(func() -> void: set_pause(true))
	btn_light.toggle_mode = true
	btn_light.button_pressed = true
	touch_layer.visible = false
	btn_run.toggle_mode = true
	btn_crouch.toggle_mode = true

func _panel() -> VBoxContainer:
	var dim := ColorRect.new()
	dim.z_index = 10
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-260, -300)
	box.size = Vector2(520, 600)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	dim.add_child(box)
	dim.visible = false
	return box

# Tela cheia de verdade no navegador (esconde a barra de pesquisa).
# Sem trava de orientação (v0.6, pedido do Felipe): se ele virar o
# celular pra em pé, a tela "vire o celular" do shell aparece e o jogo
# pausa; deitado, some sozinha e o jogo continua em tela cheia.
# Precisa ser chamado a partir do toque do usuário (JOGAR / botão
# Tela cheia), senão o navegador recusa o fullscreen.
func _entrar_tela_cheia_horizontal() -> void:
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

func _sair_tela_cheia() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)

func _quality_text() -> String:
	return "Qualidade: " + ["Automático", "Alto", "Médio", "Baixo"][quality]

func set_quality_ui(q: int) -> void:
	quality = clampi(q, 0, 3)
	if menu_quality_btn:
		menu_quality_btn.text = _quality_text()
	if pause_quality_btn:
		pause_quality_btn.text = _quality_text()

func _cycle_quality() -> void:
	set_quality_ui((quality + 1) % 4)
	quality_changed.emit(quality)

func set_volume_ui(pct: float) -> void:
	volume_pct = pct
	if volume_btn:
		volume_btn.text = "Volume: %d%%%s" % [int(pct), " (mudo)" if pct <= 0.0 else ""]  # %% = % literal

func set_continue_available(v: bool) -> void:
	if continue_save_btn:
		continue_save_btn.visible = v

func _build_menu() -> void:
	# v0.8: menu redesenhado — título forte com sombra, fio vermelho,
	# botões grandes do visual novo, como jogar expansível, versão
	# visível. Fundo: corredor com o monstro riggado em Idle, luz
	# piscando de leve (main.gd cuida da atmosfera).
	var box := _panel()
	menu_panel = box.get_parent()
	(menu_panel as ColorRect).color = Color(0, 0, 0, 0.18)
	var title := _label("O SANATÓRIO", 92, Color(0.97, 0.95, 0.91))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_shadow_color", Color(0.45, 0.03, 0.02, 0.95))
	title.add_theme_constant_override("shadow_offset_x", 4)
	title.add_theme_constant_override("shadow_offset_y", 5)
	box.add_child(title)
	var sub := _label("Não Olhe Para Trás", 28, Color(0.91, 0.89, 0.82, 0.75))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	var rule := ColorRect.new()
	rule.color = Color(0.55, 0.11, 0.09, 0.8)
	rule.custom_minimum_size = Vector2(420, 3)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rule_wrap := CenterContainer.new()
	rule_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule_wrap.add_child(rule)
	box.add_child(rule_wrap)
	var hint := _label("A luz chama ele. O silêncio esconde.", 22, Color(0.91, 0.89, 0.82, 0.8))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	var play := _button("Jogar", 36)
	play.pressed.connect(func() -> void:
		_entrar_tela_cheia_horizontal()
		play_pressed.emit())
	box.add_child(play)
	continue_save_btn = _button("Continuar", 28)
	continue_save_btn.visible = false
	continue_save_btn.pressed.connect(func() -> void:
		_entrar_tela_cheia_horizontal()
		continue_save_pressed.emit())
	box.add_child(continue_save_btn)
	var cap2 := _button("Capítulo 2 — O Andar de Baixo", 24)
	cap2.pressed.connect(func() -> void:
		_entrar_tela_cheia_horizontal()
		chapter2_pressed.emit())
	box.add_child(cap2)
	var how := _button("Como jogar", 26)
	var how_text := _label("Celular: joystick anda, arrastar olha, MÃO interage. LUZ apaga a lanterna.\nPC: WASD, mouse, E interage, F lanterna, C agacha.\nEle caça por luz e som: apague, agache, fique quieto.\nSe ele parar de cantarolar... ele está caçando.", 20, Color(0.91, 0.89, 0.82, 0.75))
	how_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	how_text.visible = false
	how.pressed.connect(func() -> void: how_text.visible = not how_text.visible)
	box.add_child(how)
	box.add_child(how_text)
	menu_quality_btn = _button(_quality_text(), 26)
	menu_quality_btn.pressed.connect(_cycle_quality)
	box.add_child(menu_quality_btn)
	var fs := _button("Tela cheia", 26)
	fs.pressed.connect(func() -> void:
		if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
			_sair_tela_cheia()
		else:
			_entrar_tela_cheia_horizontal())
	box.add_child(fs)
	var version := _label("v0.9.0 — Capítulo 2", 20, Color(0.91, 0.89, 0.82, 0.55))
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(version)
	box.add_theme_constant_override("separation", 10)
	for c in box.get_children():
		if c is Button:
			(c as Button).custom_minimum_size.y = 54
			(c as Button).custom_minimum_size.x = 460

func _build_death() -> void:
	var box := _panel()
	death_panel = box.get_parent()
	var t := _label("VOCÊ MORREU", 76, Color(0.9, 0.15, 0.12))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var s := _label("Ele te pegou.\nItens mantidos.", 25)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(s)
	var b := _button("Continuar", 32)
	b.custom_minimum_size = Vector2(460, 68)
	b.pressed.connect(func() -> void:
		death_panel.visible = false
		continue_pressed.emit())
	box.add_child(b)
	var m := _button("Menu", 30)
	m.custom_minimum_size = Vector2(460, 64)
	m.pressed.connect(func() -> void:
		death_panel.visible = false
		menu_pressed.emit())
	box.add_child(m)

func _build_pause() -> void:
	var box := _panel()
	pause_panel = box.get_parent()
	var t := _label("Pausa", 48)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var resume := _button("Continuar", 30)
	resume.pressed.connect(func() -> void: set_pause(false))
	box.add_child(resume)
	pause_quality_btn = _button(_quality_text(), 26)
	pause_quality_btn.pressed.connect(_cycle_quality)
	box.add_child(pause_quality_btn)
	volume_btn = _button("Volume: 100%", 26)
	volume_btn.pressed.connect(func() -> void:
		var steps := [100.0, 70.0, 40.0, 0.0]
		var idx := steps.find(volume_pct)
		set_volume_ui(steps[(idx + 1) % steps.size()] if idx >= 0 else 100.0)
		volume_changed.emit(volume_pct))
	box.add_child(volume_btn)
	var restart := _button("Reiniciar", 26)
	restart.pressed.connect(func() -> void: restart_pressed.emit())
	box.add_child(restart)
	var to_menu := _button("Menu", 26)
	to_menu.pressed.connect(func() -> void: menu_pressed.emit())
	box.add_child(to_menu)
	var arrow_btn := _button("Seta: Discreta", 26)
	arrow_btn.pressed.connect(func() -> void:
		arrow_mode = (arrow_mode + 1) % 2
		arrow_btn.text = "Seta: " + ["Discreta", "Desligada"][arrow_mode])
	box.add_child(arrow_btn)
	var fps := _button("FPS: Não", 26)
	fps.pressed.connect(func() -> void:
		show_fps = not show_fps
		fps.text = "FPS: " + ("Sim" if show_fps else "Não"))
	box.add_child(fps)
	box.add_theme_constant_override("separation", 10)
	for c in box.get_children():
		if c is Button:
			(c as Button).custom_minimum_size.y = 52

func _build_end() -> void:
	var box := _panel()
	end_panel = box.get_parent()
	var t := _label("VOCÊ ESCAPOU", 68, Color(0.95, 0.93, 0.88))
	t.name = "EndTitle"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var s := _label("Capítulo 2 concluído.", 26)
	s.name = "EndSub"
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(s)
	var b := _button("Jogar de novo", 30)
	b.pressed.connect(func() -> void:
		end_panel.visible = false
		_entrar_tela_cheia_horizontal()
		play_pressed.emit())
	box.add_child(b)
	var m := _button("Menu", 28)
	m.custom_minimum_size = Vector2(460, 60)
	m.pressed.connect(func() -> void:
		end_panel.visible = false
		menu_pressed.emit())
	box.add_child(m)

func set_end_text(title: String, sub: String) -> void:
	var t := end_panel.find_child("EndTitle", true, false) as Label
	var s := end_panel.find_child("EndSub", true, false) as Label
	if t:
		t.text = title
	if s:
		s.text = sub

# ---------------------------------------------------------------- API
func show_menu(v: bool) -> void:
	menu_panel.visible = v

func show_touch(v: bool) -> void:
	touch_layer.visible = v

func set_objective(text: String, pos: Vector3) -> void:
	# sem prefixo "Objetivo:" e desbotando com o tempo (v0.8.2)
	if objective_label.text != text:
		objective_ttl = 6.0
	objective_label.text = text
	objective_pos = pos
	has_objective = true

func set_items(text: String) -> void:
	if items_label.text != text:
		items_ttl = 5.0
	items_label.text = text

func set_prompt(text: String) -> void:
	prompt_label.text = text
	prompt_ttl = 3.5 if text != "" else 0.0

func set_subtitle(text: String) -> void:
	subtitle_label.text = text
	if subtitle_bg:
		subtitle_bg.visible = text != "" and bar_top != null and bar_top.visible

func show_act_card(text: String) -> void:
	act_card.text = text
	var tw := create_tween()
	act_card.modulate.a = 0.0
	tw.tween_property(act_card, "modulate:a", 1.0, 0.8)
	tw.tween_interval(1.8)
	tw.tween_property(act_card, "modulate:a", 0.0, 0.9)

func fade(to_alpha: float, dur: float) -> void:
	# v0.8.3: um fade novo mata o anterior. Sem isso, pular a cutscene
	# acelerava o fim da cena, o main zerava o fade — e o tween antigo
	# (fade pra preto do encerramento) continuava rodando por cima e
	# deixava a tela preta pra sempre.
	if fade_tween and fade_tween.is_valid():
		fade_tween.kill()
	fade_tween = create_tween()
	fade_tween.tween_property(fade_rect, "color:a", to_alpha, dur)

func set_fade(a: float) -> void:
	if fade_tween and fade_tween.is_valid():
		fade_tween.kill()
	fade_tween = null
	fade_rect.color.a = a

func _process(delta: float) -> void:
	if prompt_ttl > 0.0:
		prompt_ttl -= delta
		if prompt_ttl <= 0.0:
			prompt_label.text = ""
	# HUD contextual: objetivo desbota pra 35%, itens somem, barras só
	# quando importam (a lógica por trás continua igual)
	objective_ttl = maxf(0.0, objective_ttl - delta)
	objective_label.modulate.a = lerpf(objective_label.modulate.a,
		1.0 if objective_ttl > 0.0 else 0.35, clampf(delta * 2.0, 0.0, 1.0))
	items_ttl = maxf(0.0, items_ttl - delta)
	items_label.modulate.a = lerpf(items_label.modulate.a,
		1.0 if items_ttl > 0.0 else 0.0, clampf(delta * 2.0, 0.0, 1.0))
	if player_ref:
		battery_bar.value = player_ref.battery
		stamina_bar.value = player_ref.stamina
		battery_bar.visible = game_visible and player_ref.battery < 45.0
		stamina_bar.visible = game_visible and player_ref.stamina < 99.0
		if has_objective and arrow_label.visible:
			var to: Vector3 = objective_pos - player_ref.global_position
			var dist := Vector2(to.x, to.z).length()
			var ang: float = atan2(-to.x, -to.z) - player_ref.yaw
			arrow_label.rotation = -ang + PI / 2.0
			arrow_label.text = "➤"
			# discreta: desvanece chegando perto, some a menos de 6m —
			# perto do alvo quem guia é o cenário, não a seta
			var a := clampf((dist - 6.0) / 6.0, 0.0, 1.0) * 0.45
			if arrow_mode == 1:
				a = 0.0
			arrow_label.modulate.a = a
	if show_fps:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	else:
		fps_label.text = ""

func _input(event: InputEvent) -> void:
	if not touch_layer.visible:
		return
	var vp := get_viewport().get_visible_rect().size
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			if _on_touch_button(e.position):
				pass  # toque é do botão; não vira joystick nem olhar
			elif e.position.x < vp.x * 0.42 and e.position.y > vp.y * 0.35 and joy_id == -1:
				joy_id = e.index
				joy_center = e.position
				joy_base.global_position = e.position - Vector2(95, 95)
			elif e.position.x > vp.x * 0.42 and look_id == -1:
				look_id = e.index
				look_last = e.position
		else:
			if e.index == joy_id:
				joy_id = -1
				if player_ref:
					player_ref.touch_move = Vector2.ZERO
				joy_knob.position = Vector2(53, 53)
			if e.index == look_id:
				look_id = -1
	elif event is InputEventScreenDrag:
		var e := event as InputEventScreenDrag
		if e.index == joy_id and player_ref:
			var d := (e.position - joy_center) / 70.0
			d = d.limit_length(1.0)
			player_ref.touch_move = d
			joy_knob.position = Vector2(53, 53) + d * 48.0
		elif e.index == look_id and player_ref:
			player_ref.look_delta(e.position - look_last)
			look_last = e.position
	if player_ref:
		player_ref.touch_run = btn_run.button_pressed
		player_ref.touch_crouch = btn_crouch.button_pressed

var _game_controls: Array = []
func set_game_visible(v: bool) -> void:
	game_visible = v
	if _game_controls.is_empty():
		_game_controls = [objective_label, arrow_label, items_label, crosshair,
			battery_bar, stamina_bar, battery_label]
	for c in _game_controls:
		c.visible = v
	# barras contextuais já no primeiro frame, sem piscar ao entrar
	battery_label.visible = false
	if player_ref:
		battery_bar.visible = v and player_ref.battery < 45.0
		stamina_bar.visible = v and player_ref.stamina < 99.0

func set_pause(v: bool) -> void:
	pause_panel.visible = v
	if v:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause_changed.emit(v)
