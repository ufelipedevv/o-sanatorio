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
var quality := 0  # 0 auto 1 alto 2 médio 3 baixo
var hud_scale := 1.0

const BTN := 92.0

func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_vignette()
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
	add_child(fade_rect)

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
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(340, 64)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.08, 0.09, 0.10, 0.88)
	normal.border_color = Color(0.55, 0.12, 0.10)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(8)
	normal.content_margin_top = 10
	normal.content_margin_bottom = 10
	var hover := normal.duplicate()
	hover.bg_color = Color(0.22, 0.06, 0.05, 0.95)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_color_override("font_color", Color(0.93, 0.91, 0.86))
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

func set_danger(v: float) -> void:
	var sm := vignette.material as ShaderMaterial
	sm.set_shader_parameter("danger", clampf(v, 0.0, 1.0))
	sm.set_shader_parameter("time_v", Time.get_ticks_msec() / 1000.0)

func _build_game_hud() -> void:
	objective_label = _label("", 27, Color(1.0, 0.92, 0.72))
	objective_label.position = Vector2(24, 16)
	add_child(objective_label)
	arrow_label = _label("➤", 34, Color(1.0, 0.8, 0.3))
	arrow_label.position = Vector2(24, 52)
	add_child(arrow_label)
	items_label = _label("", 25)
	items_label.position = Vector2(24, 96)
	add_child(items_label)
	fps_label = _label("", 20, Color(0.6, 1.0, 0.6))
	fps_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	fps_label.position = Vector2(-130, 14)
	add_child(fps_label)
	crosshair = _label("·", 44, Color(1, 1, 1, 0.75))
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.position = Vector2(-8, -30)
	add_child(crosshair)
	prompt_label = _label("", 30, Color(1.0, 0.95, 0.8))
	prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_label.position = Vector2(-260, -190)
	prompt_label.size = Vector2(520, 44)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(prompt_label)
	subtitle_label = _label("", 34, Color(1, 1, 1))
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
	# barras
	battery_bar = _bar(Vector2(24, -64), Color(1.0, 0.8, 0.3))
	stamina_bar = _bar(Vector2(24, -38), Color(0.45, 0.85, 0.5))
	battery_label = _label("Lanterna", 20)
	var bl := battery_label
	bl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl.position = Vector2(24, -98)
	add_child(bl)
	skip_button = _button("Pular ▸▸", 26)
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
	bar.custom_minimum_size = Vector2(220, 16)
	bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bar.position = pos
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	bg.set_corner_radius_all(5)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(5)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	add_child(bar)
	return bar

func _touch_button(text: String, anchor: int, pos: Vector2) -> Button:
	var b := _button(text, 30 if text.length() <= 2 else 19)
	b.custom_minimum_size = Vector2(BTN, BTN)
	b.size = Vector2(BTN, BTN)
	b.set_anchors_preset(anchor)
	b.position = pos
	var sb := b.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
	sb.set_corner_radius_all(46)
	sb.bg_color = Color(0.05, 0.05, 0.06, 0.45)
	b.add_theme_stylebox_override("normal", sb)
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
	var base_draw := ColorRect.new()
	base_draw.color = Color(1, 1, 1, 0.07)
	base_draw.size = Vector2(190, 190)
	joy_base.add_child(base_draw)
	joy_knob = ColorRect.new()
	(joy_knob as ColorRect).color = Color(1, 1, 1, 0.22)
	joy_knob.size = Vector2(84, 84)
	joy_knob.position = Vector2(53, 53)
	joy_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	joy_base.add_child(joy_knob)
	touch_layer.add_child(joy_base)
	var btn_interact := _touch_button("MÃO", Control.PRESET_BOTTOM_RIGHT, Vector2(-150, -300))
	btn_interact.pressed.connect(func() -> void: interact_pressed.emit())
	btn_run = _touch_button("CORRER", Control.PRESET_BOTTOM_RIGHT, Vector2(-262, -196))
	btn_crouch = _touch_button("AGACHAR", Control.PRESET_BOTTOM_RIGHT, Vector2(-172, -180))
	var btn_light := _touch_button("LUZ", Control.PRESET_TOP_RIGHT, Vector2(-130, 64))
	btn_light.pressed.connect(func() -> void: flashlight_pressed.emit())
	var btn_pause := _touch_button("⏸", Control.PRESET_TOP_RIGHT, Vector2(-130, 170))
	btn_pause.pressed.connect(func() -> void: set_pause(true))
	touch_layer.visible = false
	btn_run.toggle_mode = true
	btn_crouch.toggle_mode = true

func _panel() -> VBoxContainer:
	var dim := ColorRect.new()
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

# Tela cheia de verdade no navegador (esconde a barra de pesquisa) + trava a
# orientação em horizontal quando o navegador permite. Precisa ser chamado a
# partir do toque do usuário (JOGAR / botão Tela cheia), senão o navegador recusa.
# Se o lock de orientação falhar, o fullscreen já esconde a barra e o Felipe
# vira o celular — falha silenciosa, sem travar o jogo.
func _entrar_tela_cheia_horizontal() -> void:
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("""
			(function () {
				var travar = function () {
					try {
						if (screen.orientation && screen.orientation.lock) {
							var p = screen.orientation.lock('landscape');
							if (p && p.catch) p.catch(function () {});
						}
					} catch (e) {}
				};
				travar();
				document.addEventListener('fullscreenchange', function () {
					travar();
					setTimeout(travar, 300);
				});
				setTimeout(travar, 500);
				setTimeout(travar, 1200);
			})();
		""")

func _sair_tela_cheia() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("""
			try { if (screen.orientation && screen.orientation.unlock) screen.orientation.unlock(); } catch (e) {}
		""")
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)

func _build_menu() -> void:
	var box := _panel()
	menu_panel = box.get_parent()
	(menu_panel as ColorRect).color = Color(0, 0, 0, 0.25)
	var title := _label("O SANATÓRIO", 84, Color(0.96, 0.94, 0.90))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := _label("— Não Olhe Para Trás —", 34, Color(0.85, 0.35, 0.30))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	var hint := _label("Ele congela quando você olha.\nEle corre quando você vira as costas.", 24, Color(0.8, 0.8, 0.78))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	var play := _button("▶  JOGAR", 36)
	play.pressed.connect(func() -> void:
		_entrar_tela_cheia_horizontal()
		play_pressed.emit())
	box.add_child(play)
	var q := _button("Qualidade: Automático", 26)
	q.pressed.connect(func() -> void:
		quality = (quality + 1) % 4
		q.text = "Qualidade: " + ["Automático", "Alto", "Médio", "Baixo"][quality]
		quality_changed.emit(quality))
	box.add_child(q)
	var fs := _button("Tela cheia", 26)
	fs.pressed.connect(func() -> void:
		if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
			_sair_tela_cheia()
		else:
			_entrar_tela_cheia_horizontal())
	box.add_child(fs)
	var version := _label("v0.3.3 — só horizontal: em pé, o jogo gira 90° e preenche a tela deitado", 26, Color(1.0, 0.85, 0.35))
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(version)
	var controls := _label("Celular: joystick + arrastar pra olhar\nPC: WASD + mouse · Shift corre · C agacha · E interage · F lanterna", 21, Color(0.72, 0.72, 0.7))
	controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(controls)

func _build_death() -> void:
	var box := _panel()
	death_panel = box.get_parent()
	var t := _label("ELE TE PEGOU", 72, Color(0.9, 0.15, 0.12))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var s := _label("Não olhe para trás... mas também não tire os olhos dele.", 25)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(s)
	var b := _button("Continuar do checkpoint", 30)
	b.pressed.connect(func() -> void:
		death_panel.visible = false
		continue_pressed.emit())
	box.add_child(b)

func _build_pause() -> void:
	var box := _panel()
	pause_panel = box.get_parent()
	var t := _label("PAUSADO", 54)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var resume := _button("Continuar", 30)
	resume.pressed.connect(func() -> void: set_pause(false))
	box.add_child(resume)
	var q := _button("Qualidade: Automático", 26)
	q.pressed.connect(func() -> void:
		quality = (quality + 1) % 4
		q.text = "Qualidade: " + ["Automático", "Alto", "Médio", "Baixo"][quality]
		quality_changed.emit(quality))
	box.add_child(q)
	var fps := _button("Mostrar FPS: Não", 26)
	fps.pressed.connect(func() -> void:
		show_fps = not show_fps
		fps.text = "Mostrar FPS: " + ("Sim" if show_fps else "Não"))
	box.add_child(fps)

func _build_end() -> void:
	var box := _panel()
	end_panel = box.get_parent()
	var t := _label("VOCÊ ESCAPOU", 68, Color(0.95, 0.93, 0.88))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var s := _label("O elevador desce. Atrás da porta, algo arranha o metal...\nObrigado por jogar O SANATÓRIO — Capítulo 1.", 26)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(s)
	var b := _button("Jogar de novo", 30)
	b.pressed.connect(func() -> void:
		end_panel.visible = false
		_entrar_tela_cheia_horizontal()
		play_pressed.emit())
	box.add_child(b)

# ---------------------------------------------------------------- API
func show_menu(v: bool) -> void:
	menu_panel.visible = v

func show_touch(v: bool) -> void:
	touch_layer.visible = v

func set_objective(text: String, pos: Vector3) -> void:
	objective_label.text = "Objetivo: " + text
	objective_pos = pos
	has_objective = true

func set_items(text: String) -> void:
	items_label.text = text

func set_prompt(text: String) -> void:
	prompt_label.text = text

func set_subtitle(text: String) -> void:
	subtitle_label.text = text

func show_act_card(text: String) -> void:
	act_card.text = text
	var tw := create_tween()
	act_card.modulate.a = 0.0
	tw.tween_property(act_card, "modulate:a", 1.0, 0.8)
	tw.tween_interval(1.8)
	tw.tween_property(act_card, "modulate:a", 0.0, 0.9)

func fade(to_alpha: float, dur: float) -> void:
	var tw := create_tween()
	tw.tween_property(fade_rect, "color:a", to_alpha, dur)

func set_fade(a: float) -> void:
	fade_rect.color.a = a

func _process(_delta: float) -> void:
	if player_ref:
		battery_bar.value = player_ref.battery
		stamina_bar.value = player_ref.stamina
		if has_objective:
			var to: Vector3 = objective_pos - player_ref.global_position
			var dist := Vector2(to.x, to.z).length()
			var ang: float = atan2(-to.x, -to.z) - player_ref.yaw
			arrow_label.rotation = -ang + PI / 2.0
			arrow_label.text = "➤  %dm" % int(dist)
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
	if _game_controls.is_empty():
		_game_controls = [objective_label, arrow_label, items_label, crosshair,
			battery_bar, stamina_bar, battery_label]
	for c in _game_controls:
		c.visible = v

func set_pause(v: bool) -> void:
	pause_panel.visible = v
	if v:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause_changed.emit(v)
