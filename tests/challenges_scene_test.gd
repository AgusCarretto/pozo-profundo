extends "res://tests/test_base.gd"
## Desafíos en la escena principal (balance real): el botón de la medalla con su aviso, las misiones que se reclaman,
## los Puntos de Leyenda, el nombre del ranking y las tablas (con un Leaderboard que responde sin salir a la red).

const MAIN_SCENE: String = "res://game/main.tscn"
const TOUCH_MIN: float = 96.0
const DAY: int = 20600

var _economy: Node
var _board: Node
var _scene: Control
var _sent: Array[Dictionary] = []


func _initialize() -> void:
	_economy = root.get_node_or_null("Economy")
	_board = root.get_node_or_null("Leaderboard")
	var save: Node = root.get_node_or_null("Save")
	if save != null:
		save.persistence_enabled = false
	await process_frame
	_check(_economy.load_balance_file("res://data/balance.json"), "carga el balance real (%s)" % _economy.last_error)
	_economy.today = func() -> int: return DAY
	var packed: PackedScene = load(MAIN_SCENE) as PackedScene
	_economy.reset()
	_scene = packed.instantiate() as Control
	root.add_child(_scene)
	await _frames(3)
	await _test_button_and_badge()
	await _test_claim()
	await _test_name()
	await _test_ranking()
	await _test_sizes()
	_scene.queue_free()
	await process_frame
	_economy.reset()
	_finish()


func _frames(count: int = 2) -> void:
	for i: int in range(count):
		await process_frame


func _find(node_name: String) -> Node:
	return _scene.find_child(node_name, true, false)


func _view() -> Control:
	return _find("ChallengesView") as Control


func _test_button_and_badge() -> void:
	_section("Botón de la medalla")
	var button: Button = _find("ChallengesButton") as Button
	_check(button.visible, "se ve")
	_check(button.size.y >= TOUCH_MIN and button.size.x >= TOUCH_MIN, "mide al menos 96 px (%s)" % str(button.size))
	var badge: Control = _find("ChallengesBadge") as Control
	_economy.check_achievements()
	await _frames()
	_check(not badge.visible, "sin misiones cumplidas no hay aviso")
	var first: Dictionary = _economy.mission(0)
	_economy.count(str(first["stat"]), float(first["target"]))
	if str(first["stat"]) == "resets":
		_economy.resets += 1
	_economy.check_achievements()
	await _frames()
	_check(badge.visible, "con una cumplida, aviso")
	_check_eq((badge.get_child(0) as Label).text, "1", "dice cuántas")
	button.pressed.emit()
	await _frames()
	_check(_view().visible, "abre Desafíos")
	_check_eq(_view().call("current_tab"), "missions", "en las misiones (hay una para reclamar)")


func _test_claim() -> void:
	_section("Reclamar")
	var claim: Button = _view().call("claim_button", 0) as Button
	var other: Button = _view().call("claim_button", 1) as Button
	_check(not claim.disabled and claim.theme_type_variation == &"ButtonGreen", "la cumplida: verde")
	_check(other.disabled, "la que falta: apagada")
	var fragments: int = _economy.fragments
	claim.pressed.emit()
	await _frames()
	_check_eq(_economy.fragments - fragments >= 4, true, "da fragmentos")
	_check(claim.disabled and claim.text == "Hecha", "queda hecha")
	_check(not (_find("ChallengesBadge") as Control).visible, "se va el aviso")
	var legend: Label = _find("LegendLabel") as Label
	_check(legend.text.contains("Puntos de Leyenda"), "muestra los Puntos de Leyenda (%s)" % legend.text)


func _test_name() -> void:
	_section("Nombre")
	(_find("Tab_ranking") as Button).pressed.emit()
	await _frames()
	_check_eq(_view().call("current_tab"), "ranking", "pestaña del ranking")
	_check((_find("NameHint") as Label).visible and (_find("NameHint") as Label).text.contains("gratis"), "avisa que el primer cambio es gratis")
	(_find("ChangeName") as Button).pressed.emit()
	await _frames()
	var row: Control = _find("NameRow") as Control
	_check(row.visible, "fuera de la web, un campo para escribir")
	var edit: LineEdit = _find("NameEdit") as LineEdit
	edit.text = "x"
	(_find("SaveName") as Button).pressed.emit()
	await _frames()
	_check(row.visible, "un nombre corto no se acepta")
	edit.text = "Agus Test"
	(_find("SaveName") as Button).pressed.emit()
	await _frames()
	_check(not row.visible, "uno bueno sí")
	_check_eq(_board.player_name, "Agus Test", "queda en el ranking")
	_check((_find("NameLabel") as Label).text.contains("Agus Test"), "y se ve")
	_check(_economy.stat("ranking_named") >= 1.0, "cuenta para el logro")
	_check(not (_find("ChangeName") as Button).visible, "después ya no se puede cambiar")
	_check(not (_find("NameHint") as Label).visible, "ni se ofrece")


func _test_ranking() -> void:
	_section("Tablas")
	var was_enabled: bool = _board.enabled
	var old_sender: Callable = _board.sender
	_board.enabled = true
	_board.sender = func(url: String, _headers: PackedStringArray, body: String, on_done: Callable) -> void:
		_sent.append({ "url": url, "body": JSON.parse_string(body) })
		if not url.ends_with("leaderboard_top"):
			on_done.call(200, "{}")
			return
		var week: bool = str(JSON.parse_string(body)["p_board"]) == "week"
		var top: Array = [
			{ "rank": 1, "name": "Topo Loco", "value": 612.0 if week else 3900.0, "legend_points": 3900, "me": false },
			{ "rank": 2, "name": "Agus Test", "value": 575.0 if week else 2400.0, "legend_points": 2400, "me": true },
		]
		on_done.call(200, JSON.stringify({ "top": top, "me": top[1], "total": 2 }))
	(_find("Board_week") as Button).pressed.emit()
	await _frames()
	var list: Control = _find("RankList") as Control
	_check_eq(list.get_child_count(), 2, "dos filas")
	_check((_find("MeLabel") as Label).text.contains("#2") and (_find("MeLabel") as Label).text.contains("575 m"), "tu puesto, en metros (%s)" % (_find("MeLabel") as Label).text)
	(_find("Board_legend") as Button).pressed.emit()
	await _frames()
	_check((_find("MeLabel") as Label).text.contains("pts"), "en la de Leyenda, puntos (%s)" % (_find("MeLabel") as Label).text)
	_check(_sent.any(func(entry: Dictionary) -> bool: return str(entry["body"].get("p_board", "")) == "legend"), "pidió la tabla de Leyenda")
	_board.sender = func(_url: String, _headers: PackedStringArray, _body: String, on_done: Callable) -> void: on_done.call(0, "")
	(_find("Board_week") as Button).pressed.emit()
	await _frames()
	_check((_find("RankStatus") as Label).text.contains("No se pudo"), "sin red lo dice (%s)" % (_find("RankStatus") as Label).text)
	_board.enabled = was_enabled
	_board.sender = old_sender
	(_find("CloseChallenges") as Button).pressed.emit()
	await _frames()
	_check(not _view().visible, "Cerrar")


func _test_sizes() -> void:
	_section("Lo que se toca mide al menos 96 px")
	_view().call("open", "missions")
	await _frames(3)
	var small: Array[String] = []
	for node: Node in _view().find_children("*", "Button", true, false):
		var button: Button = node as Button
		if button.is_visible_in_tree() and button.size.y < TOUCH_MIN:
			small.append("%s (%s)" % [button.name, str(button.size)])
	_check(small.is_empty(), "todos los botones (%s)" % str(small))
	_view().call("close")
	await _frames()
