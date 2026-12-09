extends Control
## Desafíos: las misiones del día, los Puntos de Leyenda y el ranking entre jugadores, en una pantalla completa que se
## abre con el botón de la medalla (al lado de la profundidad). El juego sigue atrás. Las reglas están en Economy
## (misiones, puntos) y en el autoload Leaderboard (ranking); acá solo se muestran.
##
## Colores: "Reclamar" es verde (se puede tomar algo), gris si todavía no; el resto es neutro. La fila propia del
## ranking va resaltada en dorado.

signal opened
signal closed

const Legend := preload("res://core/legend.gd")
const NumberFormat := preload("res://core/number_format.gd")
const Palette := preload("res://game/palette.gd")
const Juice := preload("res://game/juice.gd")
const MEDAL: Texture2D = preload("res://assets/ui/game_icons/medal2.png")

const BUTTON_HEIGHT: float = 104.0
const CLOSE_WIDTH: float = 160.0
const CLAIM_WIDTH: float = 200.0
const BAR_HEIGHT: float = 16.0
const MARGIN: int = 16
const ME_COLOR: Color = Palette.GOLD
const TAB_MISSIONS: String = "missions"
const TAB_RANKING: String = "ranking"
## Nombre de cada tabla del ranking y cómo se muestra su número.
const BOARD_TITLES: Dictionary = { "week": "Esta semana", "legend": "Leyenda" }

## Lo que tienen las plataformas web (pedir un texto en HTML); main.gd le pasa la de Opciones. Sin ella, o fuera de la
## web, el nombre se escribe en un campo de Godot.
var platform: Object

var _tab: String = TAB_MISSIONS
var _board: String = "week"
var _summary: Label
var _scroll: ScrollContainer
var _missions_box: VBoxContainer
var _ranking_box: VBoxContainer
var _tab_buttons: Dictionary = {}
var _board_buttons: Dictionary = {}
## Por misión: {panel, text, bar, progress, claim}.
var _mission_rows: Array[Dictionary] = []
var _streak_label: Label
var _reset_label: Label
var _legend_label: Label
var _legend_detail: Label
var _name_label: Label
var _change_button: Button
var _name_hint: Label
var _name_edit: LineEdit
var _name_row: HBoxContainer
var _name_error: Label
var _rank_status: Label
var _rank_list: VBoxContainer
var _me_label: Label


func _init() -> void:
	name = "ChallengesView"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	var sky: ColorRect = ColorRect.new()
	sky.color = Palette.OUTLINE.darkened(0.45)
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(sky)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(column)
	column.add_child(_build_top())
	column.add_child(_build_tabs())
	_scroll = ScrollContainer.new()
	_scroll.name = "ChallengesScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_scroll)
	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	for side: String in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(side, MARGIN)
	_scroll.add_child(margin)
	var pages: VBoxContainer = VBoxContainer.new()
	pages.mouse_filter = Control.MOUSE_FILTER_PASS
	margin.add_child(pages)
	_missions_box = _build_missions()
	pages.add_child(_missions_box)
	_ranking_box = _build_ranking()
	pages.add_child(_ranking_box)
	Economy.missions_changed.connect(func() -> void:
		if visible:
			refresh())
	Leaderboard.board_loaded.connect(_on_board_loaded)
	Leaderboard.board_failed.connect(_on_board_failed)
	Leaderboard.submitted.connect(func(_result: Dictionary) -> void:
		if visible and _tab == TAB_RANKING:
			Leaderboard.fetch(_board))
	_show_tab(TAB_MISSIONS)


func open(tab: String = "") -> void:
	if visible:
		return
	Economy.check_achievements()
	visible = true
	_scroll.scroll_vertical = 0
	_show_tab(tab if tab != "" else (TAB_MISSIONS if Economy.missions_claimable() > 0 or _tab == "" else _tab))
	Audio.play_sfx("tab")
	opened.emit()


func close() -> void:
	if not visible:
		return
	visible = false
	_name_row.visible = false
	Audio.play_sfx("close")
	closed.emit()


func current_tab() -> String:
	return _tab


func current_board() -> String:
	return _board


## El botón de reclamar de la misión `index` (tests).
func claim_button(index: int) -> Button:
	return _mission_rows[index]["claim"] if index < _mission_rows.size() else null


func refresh() -> void:
	_refresh_missions()
	_refresh_legend()
	_refresh_name()


# --- Pestañas ------------------------------------------------------------------

func _show_tab(tab: String) -> void:
	_tab = tab
	_missions_box.visible = tab == TAB_MISSIONS
	_ranking_box.visible = tab == TAB_RANKING
	for key: String in _tab_buttons:
		(_tab_buttons[key] as Button).button_pressed = key == tab
	if tab == TAB_RANKING:
		_show_board(_board)
	refresh()


func _show_board(board: String) -> void:
	_board = board
	for key: String in _board_buttons:
		(_board_buttons[key] as Button).button_pressed = key == board
	if Leaderboard.cached.has(board):
		_fill_board(Leaderboard.cached[board])
	else:
		_clear_board()
	if not Leaderboard.enabled:
		_rank_status.text = "El ranking se ve en el juego publicado (hace falta conexión)."
		return
	_rank_status.text = "Cargando…"
	Leaderboard.submit()
	Leaderboard.fetch(board)


# --- Misiones --------------------------------------------------------------------

func _build_missions() -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Missions"
	box.add_theme_constant_override("separation", 10)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	_streak_label = _label(box, 30)
	_streak_label.name = "StreakLabel"
	_reset_label = _label(box, 22)
	_reset_label.theme_type_variation = &"MutedLabel"
	if Economy.has_missions():
		for index: int in range(Economy.missions.per_day()):
			_mission_rows.append(_build_mission_row(box, index))
	var bonus: Label = _label(box, 22)
	bonus.theme_type_variation = &"MutedLabel"
	if Economy.has_missions():
		bonus.text = "Cada misión da %d fragmentos; las %d del día, %d más de bonus. 20 fragmentos son 1 reliquia." % [
			Economy.missions.reward_fragments(), Economy.missions.per_day(), Economy.missions.all_done_bonus()]
	else:
		bonus.text = "Sin misiones en esta versión."
	return box


func _build_mission_row(list: VBoxContainer, index: int) -> Dictionary:
	var panel: PanelContainer = PanelContainer.new()
	panel.name = "Mission_%d" % index
	panel.theme_type_variation = &"BottomPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	list.add_child(panel)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	var texts: VBoxContainer = VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_theme_constant_override("separation", 4)
	row.add_child(texts)
	var text: Label = _label(texts, 28)
	var bar: ProgressBar = ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, BAR_HEIGHT)
	bar.max_value = 1.0
	bar.step = 0.0
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texts.add_child(bar)
	var progress: Label = _label(texts, 22)
	progress.theme_type_variation = &"MutedLabel"
	var claim: Button = Button.new()
	claim.name = "Claim"
	claim.custom_minimum_size = Vector2(CLAIM_WIDTH, BUTTON_HEIGHT)
	claim.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	claim.focus_mode = Control.FOCUS_NONE
	claim.add_theme_font_size_override("font_size", 26)
	claim.pressed.connect(_on_claim.bind(index))
	row.add_child(claim)
	return { "panel": panel, "text": text, "bar": bar, "progress": progress, "claim": claim }


func _refresh_missions() -> void:
	if not Economy.has_missions():
		_streak_label.text = "Misiones de hoy"
		return
	var streak: int = Economy.missions.visible_streak()
	_streak_label.text = "Misiones de hoy · racha de %d %s" % [streak, "día" if streak == 1 else "días"]
	_reset_label.text = "Nuevas en %s (las mismas para todos los jugadores)." % _until_midnight()
	for index: int in range(_mission_rows.size()):
		var row: Dictionary = _mission_rows[index]
		var data: Dictionary = Economy.mission(index)
		(row["panel"] as Control).visible = not data.is_empty()
		if data.is_empty():
			continue
		var target: float = float(data["target"])
		(row["text"] as Label).text = mission_text(data)
		(row["bar"] as ProgressBar).value = float(data["progress"]) / target
		(row["progress"] as Label).text = "%s / %s" % [_amount(str(data["stat"]), float(data["progress"])), _amount(str(data["stat"]), target)]
		var claim: Button = row["claim"]
		if data["claimed"]:
			claim.text = "Hecha"
			claim.disabled = true
			claim.theme_type_variation = &"ButtonNeutral"
		else:
			var last: bool = Economy.missions.claimed_count() == Economy.missions.count() - 1
			var reward: int = Economy.missions.reward_fragments() + (Economy.missions.all_done_bonus() if last else 0)
			claim.text = "Reclamar\n+%d" % reward
			claim.disabled = not data["done"]
			claim.theme_type_variation = &"ButtonGreen" if data["done"] else &"ButtonNeutral"


## El texto de una misión con su meta ("Dale 1.500 golpes a la roca").
static func mission_text(data: Dictionary) -> String:
	var text: String = str(data["text"])
	if not text.contains("%s"):
		return text
	return text % _amount(str(data["stat"]), float(data["target"]))


static func _amount(stat: String, value: float) -> String:
	if stat == "active_seconds":
		return str(int(floorf(value / 60.0)))
	return _thousands(value)


static func _thousands(value: float) -> String:
	var digits: String = str(int(floorf(value)))
	var out: String = ""
	while digits.length() > 3:
		out = "." + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return digits + out


func _until_midnight() -> String:
	var now: Dictionary = Time.get_time_dict_from_system()
	var left: int = 86400 - (int(now["hour"]) * 3600 + int(now["minute"]) * 60 + int(now["second"]))
	if left >= 3600:
		return "%d h %d min" % [left / 3600, (left % 3600) / 60]
	return "%d min" % maxi(left / 60, 1)


func _on_claim(index: int) -> void:
	var gained: int = Economy.claim_mission(index)
	if gained <= 0:
		return
	Audio.play_sfx("relic" if Economy.missions.all_claimed() else "buy")
	Juice.bounce(_mission_rows[index]["claim"])
	refresh()
	Leaderboard.submit()


# --- Puntos de Leyenda y nombre ----------------------------------------------------

func _build_top() -> Control:
	var panel: PanelContainer = PanelContainer.new()
	panel.theme_type_variation = &"HudPanel"
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	var icon: TextureRect = TextureRect.new()
	icon.texture = MEDAL
	icon.custom_minimum_size = Vector2(64, 64)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var texts: VBoxContainer = VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(texts)
	_legend_label = _label(texts, 32)
	_legend_label.name = "LegendLabel"
	_legend_detail = _label(texts, 22)
	_legend_detail.theme_type_variation = &"MutedLabel"
	var shut: Button = Button.new()
	shut.name = "CloseChallenges"
	shut.theme_type_variation = &"ButtonNeutral"
	shut.text = "Cerrar"
	shut.custom_minimum_size = Vector2(CLOSE_WIDTH, BUTTON_HEIGHT)
	shut.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	shut.focus_mode = Control.FOCUS_NONE
	shut.add_theme_font_size_override("font_size", 26)
	shut.pressed.connect(close)
	row.add_child(shut)
	return panel


func _build_tabs() -> Control:
	var panel: PanelContainer = PanelContainer.new()
	panel.theme_type_variation = &"HudPanel"
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	for tab: String in [TAB_MISSIONS, TAB_RANKING]:
		var button: Button = _toggle(row, "Misiones" if tab == TAB_MISSIONS else "Ranking")
		button.name = "Tab_" + tab
		button.pressed.connect(func() -> void:
			Audio.play_sfx("mode")
			_show_tab(tab))
		_tab_buttons[tab] = button
	return panel


func _refresh_legend() -> void:
	if not Economy.has_legend():
		_legend_label.text = "Desafíos"
		_legend_detail.text = ""
		return
	var points: int = Economy.legend_points()
	_legend_label.text = "%s · %s Puntos de Leyenda" % [Economy.legend.rank_name(points), _thousands(points)]
	var parts: Dictionary = Economy.legend.breakdown(Economy.record_depth_now(), Economy.relics,
		0 if Economy.achievements == null else Economy.achievements.unlocked_count())
	var next: Dictionary = Economy.legend.next_rank(points)
	var detail: String = "Profundidad %s · reliquias %s · logros %s" % [_thousands(parts["depth"]), _thousands(parts["relics"]), _thousands(parts["achievements"])]
	if not next.is_empty():
		detail += "\nPróximo rango: %s a los %s" % [next["name"], _thousands(float(next["min"]))]
	_legend_detail.text = detail


# --- Ranking -----------------------------------------------------------------------

func _build_ranking() -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "Ranking"
	box.add_theme_constant_override("separation", 10)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	var name_line: HBoxContainer = HBoxContainer.new()
	name_line.add_theme_constant_override("separation", 12)
	box.add_child(name_line)
	_name_label = _label(name_line, 26)
	_name_label.name = "NameLabel"
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var change: Button = Button.new()
	_change_button = change
	change.name = "ChangeName"
	change.theme_type_variation = &"ButtonNeutral"
	change.text = "Cambiar"
	change.custom_minimum_size = Vector2(CLOSE_WIDTH, BUTTON_HEIGHT)
	change.focus_mode = Control.FOCUS_NONE
	change.add_theme_font_size_override("font_size", 26)
	change.pressed.connect(_on_change_name)
	name_line.add_child(change)
	_name_hint = _label(box, 22)
	_name_hint.name = "NameHint"
	_name_hint.add_theme_color_override("font_color", Palette.YELLOW)
	_name_row = HBoxContainer.new()
	_name_row.name = "NameRow"
	_name_row.visible = false
	_name_row.add_theme_constant_override("separation", 12)
	box.add_child(_name_row)
	_name_edit = LineEdit.new()
	_name_edit.name = "NameEdit"
	_name_edit.max_length = Leaderboard.NAME_MAX
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.custom_minimum_size = Vector2(0, BUTTON_HEIGHT)
	_name_edit.add_theme_font_size_override("font_size", 30)
	_name_edit.placeholder_text = "Tu nombre"
	_name_edit.text_submitted.connect(func(_text: String) -> void: _save_name(_name_edit.text))
	_name_row.add_child(_name_edit)
	var save: Button = Button.new()
	save.name = "SaveName"
	save.theme_type_variation = &"ButtonNeutral"
	save.text = "Listo"
	save.custom_minimum_size = Vector2(CLOSE_WIDTH, BUTTON_HEIGHT)
	save.focus_mode = Control.FOCUS_NONE
	save.add_theme_font_size_override("font_size", 26)
	save.pressed.connect(func() -> void: _save_name(_name_edit.text))
	_name_row.add_child(save)
	_name_error = _label(box, 22)
	_name_error.add_theme_color_override("font_color", Palette.SALMON)
	_name_error.visible = false
	var boards: HBoxContainer = HBoxContainer.new()
	boards.add_theme_constant_override("separation", 12)
	box.add_child(boards)
	for board: String in Leaderboard.BOARDS:
		var button: Button = _toggle(boards, BOARD_TITLES[board])
		button.name = "Board_" + board
		button.pressed.connect(func() -> void:
			Audio.play_sfx("mode")
			_show_board(board))
		_board_buttons[board] = button
	var hint: Label = _label(box, 22)
	hint.name = "BoardHint"
	hint.theme_type_variation = &"MutedLabel"
	hint.text = "Esta semana: la bajada más profunda desde el lunes. Leyenda: metros récord + 10 por reliquia + 20 por logro."
	_me_label = _label(box, 28)
	_me_label.name = "MeLabel"
	_me_label.add_theme_color_override("font_color", ME_COLOR)
	_rank_status = _label(box, 24)
	_rank_status.name = "RankStatus"
	_rank_list = VBoxContainer.new()
	_rank_list.name = "RankList"
	_rank_list.add_theme_constant_override("separation", 4)
	_rank_list.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(_rank_list)
	return box


func _refresh_name() -> void:
	_name_label.text = "Tu nombre: %s" % Leaderboard.player_name
	var can_change: bool = Leaderboard.can_change_name()
	_change_button.visible = can_change
	_name_hint.visible = can_change
	_name_hint.text = "¡El primer cambio de nombre es gratis! Elegilo bien: es uno solo."
	if not can_change:
		_name_row.visible = false


func _on_change_name() -> void:
	Audio.play_sfx("mode")
	_name_error.visible = false
	if not Leaderboard.can_change_name():
		return
	if platform != null and OS.has_feature("web"):
		platform.call("ask_text", "Tu nombre en el ranking", "De %d a %d letras. Lo ven todos los jugadores. El primer cambio es gratis y es uno solo: elegilo bien." % [Leaderboard.NAME_MIN, Leaderboard.NAME_MAX],
			{ "accept": "Listo", "cancel": "Cancelar" }, func(text: String) -> void: _save_name.call_deferred(text))
		return
	_name_row.visible = not _name_row.visible
	if _name_row.visible:
		_name_edit.text = Leaderboard.player_name if Leaderboard.named else ""
		_name_edit.grab_focus()


func _save_name(text: String) -> void:
	var problem: String = Leaderboard.set_player_name(text)
	_name_error.visible = problem != ""
	_name_error.text = problem
	if problem != "":
		return
	_name_row.visible = false
	Economy.count("ranking_named")
	Audio.play_sfx("buy")
	_refresh_name()


func _on_board_loaded(board: String, data: Dictionary) -> void:
	if board == _board:
		_fill_board(data)


func _on_board_failed(board: String) -> void:
	if board == _board and Leaderboard.enabled:
		_rank_status.text = "No se pudo cargar el ranking. ¿Hay conexión?"


func _clear_board() -> void:
	for child: Node in _rank_list.get_children():
		_rank_list.remove_child(child)
		child.queue_free()
	_me_label.text = ""


func _fill_board(data: Dictionary) -> void:
	_clear_board()
	var top: Array = data.get("top", [])
	var total: int = int(data.get("total", top.size()))
	_rank_status.text = "Todavía nadie esta semana: ¡bajá y sé el primero!" if top.is_empty() else "%d %s" % [total, "jugador" if total == 1 else "jugadores"]
	var me: Variant = data.get("me")
	if me is Dictionary:
		_me_label.text = "Tu puesto: #%d · %s" % [int(me["rank"]), board_value(_board, float(me["value"]))]
	else:
		_me_label.text = "Todavía no estás en esta tabla." if _board == "week" else ""
	for entry: Variant in top:
		if entry is Dictionary:
			_rank_list.add_child(_rank_row(entry))


func _rank_row(entry: Dictionary) -> Control:
	var panel: PanelContainer = PanelContainer.new()
	panel.theme_type_variation = &"BottomPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	var mine: bool = bool(entry.get("me", false))
	var position: Label = _label(row, 28)
	position.autowrap_mode = TextServer.AUTOWRAP_OFF
	position.custom_minimum_size = Vector2(72, 0)
	position.text = "#%d" % int(entry.get("rank", 0))
	var who: VBoxContainer = VBoxContainer.new()
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.add_theme_constant_override("separation", 0)
	row.add_child(who)
	var player: Label = _label(who, 28)
	player.text = str(entry.get("name", "?"))
	var title: Label = _label(who, 20)
	title.theme_type_variation = &"MutedLabel"
	title.text = Economy.legend.rank_name(int(entry.get("legend_points", 0))) if Economy.has_legend() else ""
	var value: Label = _label(row, 28)
	value.autowrap_mode = TextServer.AUTOWRAP_OFF
	value.text = board_value(_board, float(entry.get("value", 0.0)))
	if mine:
		for label: Label in [position, player, value]:
			label.add_theme_color_override("font_color", ME_COLOR)
	return panel


## Cómo se muestra el número de cada tabla: metros en la semanal, puntos en la de Leyenda.
static func board_value(board: String, value: float) -> String:
	return "%d m" % int(floorf(value)) if board == "week" else "%s pts" % _thousands(value)


# --- Comunes -----------------------------------------------------------------------

func _toggle(parent: Node, text: String) -> Button:
	var button: Button = Button.new()
	button.theme_type_variation = &"ButtonNeutral"
	button.toggle_mode = true
	button.text = text
	button.custom_minimum_size = Vector2(0, BUTTON_HEIGHT)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 28)
	parent.add_child(button)
	return button


func _label(parent: Node, font_size: int) -> Label:
	var label: Label = Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label
