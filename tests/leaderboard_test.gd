extends "res://tests/test_base.gd"
## core/leaderboard.gd: identidad, nombres, semana, lo que se manda y cómo se leen las respuestas. Nada sale a la red:
## cada Leaderboard de prueba va fuera del árbol con un `sender` de mentira. El autoload real está apagado en headless.

const LeaderboardScript := preload("res://core/leaderboard.gd")
const UUID_PATTERN: String = "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"

var _nodes: Array[Node] = []
var _sent: Array[Dictionary] = []
var _reply: Dictionary = { "code": 200, "text": "{}" }
var _numbers: Dictionary = { "record_depth": 312.46, "run_depth": 120.0, "relics": 7, "achievements": 12, "legend_points": 622 }


func _initialize() -> void:
	await process_frame
	_test_identity()
	_test_names()
	_test_week()
	_test_submit()
	_test_fetch()
	_test_save()
	_test_real_autoload()
	for node: Node in _nodes:
		node.free()
	_finish()


func _make() -> Node:
	var board: Node = LeaderboardScript.new()
	_nodes.append(board)
	board.config = { "supabase_url": "https://abc.supabase.co", "supabase_key": "sb_publishable_x", "feedback_url": "" }
	board.enabled = true
	board.provider = func() -> Dictionary: return _numbers
	board.sender = func(url: String, headers: PackedStringArray, body: String, on_done: Callable) -> void:
		_sent.append({ "url": url, "headers": headers, "body": JSON.parse_string(body) })
		on_done.call(int(_reply["code"]), str(_reply["text"]))
	board.ensure_identity()
	return board


func _test_identity() -> void:
	_section("Identidad")
	var board: Node = _make()
	_check(RegEx.create_from_string(UUID_PATTERN).search(board.player_id) != null, "id al azar (%s)" % board.player_id)
	_check_eq(board.secret.length(), 64, "clave de 64 hex")
	_check(board.player_name.begins_with("Minero ") and board.player_name.length() == 11, "nombre por defecto (%s)" % board.player_name)
	_check(not board.named, "todavía no lo eligió")
	var other: Node = _make()
	_check(other.player_id != board.player_id and other.secret != board.secret, "cada uno el suyo")


func _test_names() -> void:
	_section("Nombres")
	for good: String in ["Agus", "La Mina 3000", "ñandú_07", "Peñarol.Campeón"]:
		_check_eq(LeaderboardScript.name_problem(good), "", "'%s' sirve" % good)
	for bad: String in ["ab", "un nombre demasiado largo", "<script>", " .punto", "PUT A", "hola\nchau"]:
		_check(LeaderboardScript.name_problem(bad) != "", "'%s' no sirve" % bad.c_escape())
	_check_eq(LeaderboardScript.clean_name("  Agus   el   Minero "), "Agus el Minero", "se limpian los espacios")
	var board: Node = _make()
	var names: Array[String] = []
	board.name_changed.connect(func(new_name: String) -> void: names.append(new_name))
	_check(board.set_player_name("ab") != "", "uno inválido no se pone")
	_check_eq(board.player_name.begins_with("Minero "), true, "sigue el de antes")
	_sent.clear()
	_check_eq(board.set_player_name("  Agus "), "", "uno bueno sí")
	_check_eq(board.player_name, "Agus", "limpio")
	_check(board.named, "elegido")
	_check_eq(names, ["Agus"] as Array[String], "avisa")
	_check_eq(_sent.size(), 1, "y se manda enseguida")
	_check(not board.can_change_name(), "el cambio es uno solo")
	_check(board.set_player_name("Otro Nombre") != "", "un segundo cambio no se acepta")
	_check_eq(board.player_name, "Agus", "queda el elegido")
	# El nombre nuevo sale aunque haya habido un envío hace poco (MIN_GAP): queda pendiente.
	var quick: Node = _make()
	quick.submit(true)
	_sent.clear()
	quick.set_player_name("Rapido")
	_check_eq(_sent.size(), 0, "dentro de MIN_GAP no sale enseguida")
	quick._last_send_time = -1.0e9
	quick._process(0.016)
	_check_eq(_sent.size(), 1, "pero sale apenas se puede")
	_check_eq(_sent[0]["body"]["p_name"], "Rapido", "con el nombre nuevo")


func _test_week() -> void:
	_section("Semana")
	_check_eq(LeaderboardScript.week_of({ "year": 2026, "month": 12, "day": 9 }), "2026-12-07", "un miércoles: el lunes de esa semana")
	_check_eq(LeaderboardScript.week_of({ "year": 2026, "month": 12, "day": 7 }), "2026-12-07", "un lunes: ese mismo")
	_check_eq(LeaderboardScript.week_of({ "year": 2026, "month": 12, "day": 13 }), "2026-12-07", "el domingo todavía es esa semana")
	_check_eq(LeaderboardScript.week_of({ "year": 2027, "month": 1, "day": 1 }), "2026-12-28", "cruza el año")
	var board: Node = _make()
	board.track_week("2026-12-07")
	_check_eq(board.week_best, 120.0, "la bajada de ahora")
	_numbers["run_depth"] = 80.0
	board.track_week("2026-12-07")
	_check_eq(board.week_best, 120.0, "se queda con la mejor (volver a la superficie no la baja)")
	board.track_week("2026-12-14")
	_check_eq(board.week_best, 80.0, "semana nueva: arranca de nuevo")
	_numbers["run_depth"] = 120.0


func _test_submit() -> void:
	_section("Mandar")
	var board: Node = _make()
	board.track_week("2026-12-07")
	_sent.clear()
	_reply = { "code": 200, "text": JSON.stringify({ "legend_points": 622, "rank_legend": 3, "rank_week": 1, "players": 9 }) }
	var results: Array[Dictionary] = []
	board.submitted.connect(func(result: Dictionary) -> void: results.append(result))
	board.submit(true)
	_check_eq(_sent.size(), 1, "un pedido")
	var sent: Dictionary = _sent[0]
	_check_eq(sent["url"], "https://abc.supabase.co/rest/v1/rpc/submit_score", "a la función del ranking")
	_check(Array(sent["headers"]).has("apikey: sb_publishable_x"), "con la key")
	var body: Dictionary = sent["body"]
	_check_eq(body["p_player"], board.player_id, "el id")
	_check_eq(body["p_secret"], board.secret, "la clave")
	_check_eq(body["p_depth"], 312.5, "la profundidad récord (redondeada)")
	_check_eq(body["p_week_depth"], 120.0, "la mejor de la semana")
	_check_eq(body["p_week_start"], "2026-12-07", "qué semana")
	_check_eq(int(body["p_relics"]), 7, "las reliquias")
	_check_eq(int(body["p_achievements"]), 12, "los logros")
	_check_eq(body["p_channel"], "test", "los tests corren como build de debug: canal de prueba")
	_check_eq(results.size(), 1, "avisa la respuesta")
	_check_eq(int(board.last_result["rank_legend"]), 3, "y la guarda")
	board.submit(true)
	_check_eq(_sent.size(), 1, "dos seguidos no: espera MIN_GAP")
	board._last_send_time = -1.0e9
	board.submit()
	_check_eq(_sent.size(), 1, "sin cambios no se manda")
	_numbers["relics"] = 8
	board.submit()
	_check_eq(_sent.size(), 2, "con un cambio sí")
	_numbers["relics"] = 7
	# Un error del servidor no rompe nada y el próximo intento no se saltea.
	board._last_send_time = -1.0e9
	_reply = { "code": 400, "text": "{\"message\":\"nombre inválido\"}" }
	board.submit(true)
	_check_eq(results.size(), 2, "el error no avisa como respuesta")
	board._last_send_time = -1.0e9
	board.submit()
	_check_eq(_sent.size(), 4, "y se vuelve a intentar")
	var off: Node = _make()
	off.enabled = false
	_sent.clear()
	off.submit(true)
	_check_eq(_sent.size(), 0, "sin configuración no manda nada")


func _test_fetch() -> void:
	_section("Pedir una tabla")
	var board: Node = _make()
	var loaded: Array[String] = []
	var failed: Array[String] = []
	board.board_loaded.connect(func(name: String, _data: Dictionary) -> void: loaded.append(name))
	board.board_failed.connect(func(name: String) -> void: failed.append(name))
	_sent.clear()
	_reply = { "code": 200, "text": JSON.stringify({ "board": "legend", "top": [{ "rank": 1, "name": "Agus", "value": 900, "me": true }], "me": null, "total": 1 }) }
	board.fetch("legend")
	_check_eq(_sent[0]["url"], "https://abc.supabase.co/rest/v1/rpc/leaderboard_top", "a la función de la tabla")
	_check_eq(_sent[0]["body"]["p_board"], "legend", "cuál")
	_check_eq(loaded, ["legend"] as Array[String], "llega")
	_check_eq(board.cached["legend"]["top"][0]["name"], "Agus", "y queda guardada")
	_reply = { "code": 500, "text": "" }
	board.fetch("week")
	_check_eq(failed, ["week"] as Array[String], "si falla, avisa")
	board.fetch("inventada")
	_check_eq(_sent.size(), 2, "una tabla que no existe no se pide")


func _test_save() -> void:
	_section("Guardado")
	var board: Node = _make()
	board.set_player_name("Agus")
	board.week_start = "2026-12-07"
	board.week_best = 345.0
	var copy: Node = _make()
	copy.from_dict(JSON.parse_string(JSON.stringify(board.to_dict())))
	_check_eq(copy.player_id, board.player_id, "el id")
	_check_eq(copy.secret, board.secret, "la clave")
	_check_eq(copy.player_name, "Agus", "el nombre")
	_check(copy.named, "elegido")
	_check_eq(copy.week_best, 345.0, "la mejor de la semana")
	var broken: Node = _make()
	var before: String = broken.player_id
	broken.from_dict({ "player_id": "nada", "secret": 5, "name": "<x>", "week_best": NAN })
	_check_eq(broken.player_id, before, "datos rotos no pisan la identidad")
	_check(broken.player_name.begins_with("Minero "), "ni el nombre")


func _test_real_autoload() -> void:
	_section("El autoload real")
	var real: Node = root.get_node_or_null("Leaderboard")
	_check(real != null, "existe")
	if real != null:
		_check(not real.enabled, "en headless no manda nada")
		_check(RegEx.create_from_string(UUID_PATTERN).search(real.player_id) != null, "tiene identidad")
