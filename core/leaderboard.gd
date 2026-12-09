extends Node
## Autoload Leaderboard: el ranking entre jugadores (Supabase, funciones de docs/supabase/ranking.sql).
##
## Código reutilizable entre juegos: no debe depender de nada de res://game/.
## Sin cuentas ni mails: cada partida tiene un id y una clave al azar que se guardan con Save (también viajan en el
## código de respaldo, así quien restaura su partida sigue siendo el mismo en el ranking). El servidor guarda solo el
## hash de la clave: sin ella nadie puede escribir en la fila de otro.
##
## Dos tablas: "week" (la bajada más profunda de la semana, de lunes a domingo en hora de Montevideo) y "legend"
## (Puntos de Leyenda, para siempre). El servidor recalcula los puntos con sus propios pesos y descarta saltos
## imposibles; el juego solo manda lo que tiene.
##
## Manda con un nombre por defecto ("Minero 1234") hasta que el jugador elige el suyo. El nombre se puede elegir una sola
## vez (el primer cambio es gratis; el servidor tampoco acepta un segundo). Los builds de debug juegan en
## otro canal ("test"), así la prueba no ensucia el ranking de verdad. Headless no manda nada (tests).
## Todo falla en silencio: sin red el juego sigue igual y la pantalla del ranking dice que no se pudo cargar.

signal board_loaded(board: String, data: Dictionary)
signal board_failed(board: String)
signal submitted(result: Dictionary)
signal name_changed(new_name: String)

const OnlineConfig := preload("res://core/online_config.gd")

const SAVE_SECTION: String = "leaderboard"
const SUBMIT_PATH: String = "/rest/v1/rpc/submit_score"
const TOP_PATH: String = "/rest/v1/rpc/leaderboard_top"
const BOARDS: Array[String] = ["week", "legend"]
## Cada cuánto se manda solo si algo cambió (s), y lo mínimo entre dos envíos.
const SUBMIT_EVERY: float = 180.0
const MIN_GAP: float = 20.0
const FIRST_SUBMIT_DELAY: float = 4.0
const REQUEST_TIMEOUT: float = 15.0
const TOP_LIMIT: int = 50
const NAME_MIN: int = 3
const NAME_MAX: int = 16
## Letras (con tildes y ñ), números, espacio, punto, guion y guion bajo.
const NAME_PATTERN: String = "^[A-Za-z0-9ÁÉÍÓÚÜÑáéíóúüñ][A-Za-z0-9ÁÉÍÓÚÜÑáéíóúüñ ._-]*$"
const DEFAULT_NAME_PREFIX: String = "Minero "
const UUID_PATTERN: String = "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"
const SECRET_PATTERN: String = "^[0-9a-f]{64}$"
## Unas pocas palabras que no van en un nombre público (el servidor tiene la misma lista).
const BLOCKED_WORDS: Array[String] = ["puta", "puto", "pija", "concha", "verga", "nazi", "hitler", "forro", "mierda", "culo"]

var config: Dictionary = {}
var enabled: bool = false
## "live" o "test" (builds de debug).
var channel: String = "live"
var player_id: String = ""
var secret: String = ""
var player_name: String = ""
## true cuando el nombre lo eligió el jugador (no el de por defecto): ya usó su único cambio.
var named: bool = false
## De dónde salen los números: func() -> {record_depth, run_depth, relics, achievements, legend_points}. Si nadie lo
## asignó, el autoload Economy.
var provider: Callable
## Quién hace el POST: func(url, headers, body, on_done: func(code: int, text: String)). Los tests lo reemplazan.
var sender: Callable
## La última respuesta de cada tabla (para mostrarla mientras llega la nueva).
var cached: Dictionary = {}
## Lo último que devolvió el servidor al mandar: {legend_points, rank_legend, rank_week, players}.
var last_result: Dictionary = {}

## La semana (lunes, "AAAA-MM-DD") y la bajada más profunda de esa semana.
var week_start: String = ""
var week_best: float = 0.0

var _last_sent: Dictionary = {}
var _last_send_time: float = -1.0e9
var _since_auto: float = 0.0
## Un envío forzado que cayó dentro de MIN_GAP (por ejemplo, el nombre nuevo): sale apenas se pueda.
var _pending_force: bool = false
var _economy: Node


func _init() -> void:
	channel = "test" if OS.is_debug_build() else "live"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	config = OnlineConfig.load_file()
	var configured: bool = config.get("supabase_url", "") != "" and config.get("supabase_key", "") != ""
	enabled = configured and DisplayServer.get_name() != "headless"
	_economy = get_node_or_null("/root/Economy")
	if not provider.is_valid() and _economy != null:
		provider = _economy_numbers
	if not sender.is_valid():
		sender = _post
	var save: Node = get_node_or_null("/root/Save")
	if save != null and save.has_method("register_section"):
		save.register_section(SAVE_SECTION, to_dict, from_dict)
	ensure_identity()
	if _economy != null and _economy.has_signal("prestiged"):
		_economy.connect("prestiged", func(_gained: int) -> void: submit.call_deferred(true))
	if enabled:
		get_tree().create_timer(FIRST_SUBMIT_DELAY, true, false, true).timeout.connect(submit.bind(true))


func _process(delta: float) -> void:
	track_week(_week_of_today())
	_since_auto += delta
	if _pending_force and Time.get_ticks_msec() / 1000.0 - _last_send_time >= MIN_GAP:
		submit(true)
	if _since_auto >= SUBMIT_EVERY:
		_since_auto = 0.0
		submit()


## Crea el id y la clave la primera vez (y el nombre por defecto).
func ensure_identity() -> void:
	if player_id == "":
		player_id = new_uuid()
		secret = Crypto.new().generate_random_bytes(32).hex_encode()
	if player_name == "":
		player_name = default_name(player_id)
		named = false


static func default_name(id: String) -> String:
	var digits: String = ""
	for character: String in id:
		if character >= "0" and character <= "9":
			digits += character
		if digits.length() == 4:
			break
	return DEFAULT_NAME_PREFIX + digits.lpad(4, "0")


## "" si el nombre sirve; si no, por qué no.
static func name_problem(candidate: String) -> String:
	var clean: String = clean_name(candidate)
	if clean.length() < NAME_MIN:
		return "Tiene que tener al menos %d letras" % NAME_MIN
	if clean.length() > NAME_MAX:
		return "Hasta %d letras" % NAME_MAX
	if RegEx.create_from_string(NAME_PATTERN).search(clean) == null:
		return "Solo letras, números, espacios y . _ -"
	var lower: String = clean.to_lower().replace(" ", "").replace(".", "").replace("_", "").replace("-", "")
	for word: String in BLOCKED_WORDS:
		if lower.contains(word):
			return "Ese nombre no va"
	return ""


## Sin espacios de más (adelante, atrás ni repetidos).
static func clean_name(candidate: String) -> String:
	var clean: String = candidate.strip_edges()
	while clean.contains("  "):
		clean = clean.replace("  ", " ")
	return clean


## Si todavía puede elegir su nombre (una sola vez; la primera es gratis).
func can_change_name() -> bool:
	return not named


## Cambia el nombre y lo manda. Devuelve "" si se pudo o el problema.
func set_player_name(candidate: String) -> String:
	if not can_change_name():
		return "Ya usaste tu cambio de nombre"
	var problem: String = name_problem(candidate)
	if problem != "":
		return problem
	player_name = clean_name(candidate)
	named = true
	name_changed.emit(player_name)
	_save_soon()
	submit(true)
	return ""


## La semana va de lunes a domingo; si cambió, la mejor bajada vuelve a 0.
func track_week(current_week: String) -> void:
	if current_week != week_start:
		week_start = current_week
		week_best = 0.0
	if provider.is_valid():
		var depth: float = float((provider.call() as Dictionary).get("run_depth", 0.0))
		if is_finite(depth) and depth > week_best:
			week_best = depth


## Lo que se manda al servidor.
func payload() -> Dictionary:
	var numbers: Dictionary = provider.call() if provider.is_valid() else {}
	return {
		"p_player": player_id,
		"p_secret": secret,
		"p_name": player_name,
		"p_channel": channel,
		"p_depth": snappedf(maxf(float(numbers.get("record_depth", 0.0)), 0.0), 0.1),
		"p_week_start": week_start,
		"p_week_depth": snappedf(maxf(week_best, 0.0), 0.1),
		"p_relics": int(numbers.get("relics", 0)),
		"p_achievements": int(numbers.get("achievements", 0)),
		"p_version": str(ProjectSettings.get_setting("application/config/version", "")),
	}


## Manda los números si cambiaron (o siempre con `force`), respetando MIN_GAP entre envíos.
func submit(force: bool = false) -> void:
	if not enabled or not sender.is_valid():
		return
	var body: Dictionary = payload()
	var now: float = Time.get_ticks_msec() / 1000.0
	if now - _last_send_time < MIN_GAP:
		_pending_force = _pending_force or force
		return
	if not force and body == _last_sent:
		return
	_pending_force = false
	_last_sent = body
	_last_send_time = now
	sender.call(_url(SUBMIT_PATH), _headers(), JSON.stringify(body), func(code: int, text: String) -> void:
		var parsed: Variant = JSON.parse_string(text) if code >= 200 and code < 300 else null
		if parsed is Dictionary:
			last_result = parsed
			submitted.emit(last_result)
		else:
			# Que el próximo intento no se saltee por "no cambió nada".
			_last_sent = {}
			print_verbose("Leaderboard: no se pudo mandar (HTTP %d)" % code))


## Pide una tabla ("week" o "legend"). Llega por board_loaded o board_failed.
func fetch(board: String) -> void:
	if not BOARDS.has(board):
		return
	if not enabled or not sender.is_valid():
		board_failed.emit(board)
		return
	var body: Dictionary = { "p_board": board, "p_channel": channel, "p_player": player_id, "p_limit": TOP_LIMIT }
	sender.call(_url(TOP_PATH), _headers(), JSON.stringify(body), func(code: int, text: String) -> void:
		var parsed: Variant = JSON.parse_string(text) if code >= 200 and code < 300 else null
		if parsed is Dictionary and (parsed as Dictionary).get("top") is Array:
			cached[board] = parsed
			board_loaded.emit(board, parsed)
		else:
			board_failed.emit(board))


func to_dict() -> Dictionary:
	return { "player_id": player_id, "secret": secret, "name": player_name, "named": named, "week_start": week_start,
		"week_best": week_best }


func from_dict(data: Dictionary) -> void:
	var saved_id: Variant = data.get("player_id")
	var saved_secret: Variant = data.get("secret")
	if saved_id is String and saved_secret is String and RegEx.create_from_string(UUID_PATTERN).search(saved_id) != null \
			and RegEx.create_from_string(SECRET_PATTERN).search(saved_secret) != null:
		player_id = saved_id
		secret = saved_secret
	var saved_name: Variant = data.get("name")
	if saved_name is String and name_problem(saved_name) == "":
		player_name = clean_name(saved_name)
		named = bool(data.get("named", false))
	var saved_week: Variant = data.get("week_start")
	var saved_best: Variant = data.get("week_best")
	if saved_week is String and (saved_best is float or saved_best is int) and is_finite(float(saved_best)):
		week_start = saved_week
		week_best = maxf(float(saved_best), 0.0)
	ensure_identity()
	_last_sent = {}


## El lunes de la semana de hoy (hora del aparato), "AAAA-MM-DD".
static func week_of(date: Dictionary) -> String:
	var noon: Dictionary = { "year": int(date["year"]), "month": int(date["month"]), "day": int(date["day"]), "hour": 12, "minute": 0, "second": 0 }
	var unix: int = Time.get_unix_time_from_datetime_dict(noon)
	# 1970-01-01 fue jueves: weekday 0 = domingo.
	var weekday: int = int(Time.get_datetime_dict_from_unix_time(unix)["weekday"])
	var back: int = (weekday + 6) % 7
	return Time.get_date_string_from_unix_time(unix - back * 86400)


## UUID versión 4 (al azar).
static func new_uuid() -> String:
	var bytes: PackedByteArray = Crypto.new().generate_random_bytes(16)
	bytes[6] = (bytes[6] & 0x0f) | 0x40
	bytes[8] = (bytes[8] & 0x3f) | 0x80
	var hex: String = bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4), hex.substr(16, 4), hex.substr(20)]


func _week_of_today() -> String:
	return week_of(Time.get_date_dict_from_system())


func _economy_numbers() -> Dictionary:
	var achievements: Variant = _economy.get("achievements")
	return {
		"record_depth": float(_economy.call("record_depth_now")) if _economy.has_method("record_depth_now") else 0.0,
		"run_depth": float(_economy.call("depth")),
		"relics": int(_economy.get("relics")),
		"achievements": 0 if achievements == null else int(achievements.call("unlocked_count")),
		"legend_points": int(_economy.call("legend_points")) if _economy.has_method("legend_points") else 0,
	}


func _url(path: String) -> String:
	return str(config.get("supabase_url", "")) + path


func _headers() -> PackedStringArray:
	var key: String = config.get("supabase_key", "")
	var headers: PackedStringArray = PackedStringArray(["apikey: " + key, "Content-Type: application/json"])
	# La anon key vieja es un JWT y va también en Authorization; la publishable nueva solo en apikey.
	if key.begins_with("eyJ"):
		headers.append("Authorization: Bearer " + key)
	return headers


func _save_soon() -> void:
	if not is_inside_tree():
		return
	var save: Node = get_node_or_null("/root/Save")
	if save != null and save.has_method("save_now"):
		save.save_now()


func _post(url: String, headers: PackedStringArray, body: String, on_done: Callable) -> void:
	var request: HTTPRequest = HTTPRequest.new()
	# En la web el navegador ya descomprime: si Godot lo intenta de nuevo, el pedido falla.
	request.accept_gzip = false
	request.timeout = REQUEST_TIMEOUT
	add_child(request)
	request.request_completed.connect(func(_result: int, code: int, _headers: PackedStringArray, response: PackedByteArray) -> void:
		on_done.call(code, response.get_string_from_utf8())
		request.queue_free())
	if request.request(url, headers, HTTPClient.METHOD_POST, body) != OK:
		request.queue_free()
		on_done.call(0, "")
