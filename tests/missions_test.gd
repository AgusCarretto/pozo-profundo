extends "res://tests/test_base.gd"
## Misiones diarias (core/daily_missions.gd) y Puntos de Leyenda (core/legend.gd), solos y dentro de Economy con el
## balance real.

const DailyMissions := preload("res://core/daily_missions.gd")
const Legend := preload("res://core/legend.gd")
const EconomyScript := preload("res://core/economy.gd")
const DATA: String = "res://data/misiones.json"
const DAY: int = 20500

var _nodes: Array[Node] = []


func _initialize() -> void:
	_test_data()
	_test_same_missions_for_everyone()
	_test_progress_and_claim()
	_test_streak()
	_test_requires()
	_test_save_roundtrip()
	_test_legend()
	_test_economy()
	for node: Node in _nodes:
		node.free()
	_finish()


func _make() -> DailyMissions:
	var missions: DailyMissions = DailyMissions.new()
	_check(missions.load_data(JSON.parse_string(FileAccess.get_file_as_string(DATA))), "carga data/misiones.json (%s)" % missions.last_error)
	return missions


## Valores con los que todas las misiones se pueden elegir.
func _veteran() -> Dictionary:
	return { "resets": 5.0, "dynamite": 3.0 }


func _test_data() -> void:
	_section("Datos")
	var missions: DailyMissions = _make()
	_check_eq(missions.per_day(), 3, "3 por día")
	_check_eq(missions.reward_fragments() * 3 + missions.all_done_bonus(), 20, "las tres del día dan 20 fragmentos: una reliquia")
	for text: String in ["", "{}"]:
		var broken: DailyMissions = DailyMissions.new()
		_check(not broken.load_data({} if text == "" else { "pool": [], "per_day": 1 }), "datos rotos se rechazan")
	var repeated: DailyMissions = DailyMissions.new()
	_check(not repeated.load_data({ "per_day": 1, "reward_fragments": 1, "all_done_bonus": 0,
		"pool": [{ "id": "a", "stat": "hits", "target": 1, "text": "x" }, { "id": "a", "stat": "hits", "target": 1, "text": "x" }] }), "ids repetidos no")


func _test_same_missions_for_everyone() -> void:
	_section("Las mismas para todos, distintas cada día")
	var one: DailyMissions = _make()
	var other: DailyMissions = _make()
	var today: Array[String] = one.pick_for(DAY, _veteran())
	_check_eq(today.size(), 3, "tres misiones")
	_check_eq(other.pick_for(DAY, _veteran()), today, "otro jugador el mismo día: las mismas")
	var stats: Dictionary = {}
	var pool: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	for id: String in today:
		for entry: Dictionary in pool["pool"]:
			if entry["id"] == id:
				stats[entry["stat"]] = true
	_check_eq(stats.size(), 3, "no se repite el contador")
	var changes: int = 0
	for offset: int in range(1, 8):
		changes += int(one.pick_for(DAY + offset, _veteran()) != today)
	_check(changes >= 5, "cambian casi todos los días (%d de 7)" % changes)


func _test_progress_and_claim() -> void:
	_section("Progreso y reclamo")
	var missions: DailyMissions = _make()
	var values: Dictionary = _veteran()
	values["hits"] = 1000.0
	_check(missions.update(DAY, values), "día nuevo")
	_check(not missions.update(DAY, values), "el mismo día no cambia")
	var first: Dictionary = missions.mission(0, values)
	_check_eq(first["progress"], 0.0, "arranca en 0 aunque el contador ya tenga algo")
	_check(not first["done"], "sin cumplir")
	_check_eq(missions.claim(0, values), 0, "sin cumplir no se reclama")
	# Se cumplen todas.
	for index: int in range(missions.count()):
		var data: Dictionary = missions.mission(index, values)
		values[data["stat"]] = float(values.get(data["stat"], 0.0)) + float(data["target"]) + 5.0
	_check_eq(missions.claimable(values), 3, "tres para reclamar")
	var progress: Dictionary = missions.mission(0, values)
	_check_eq(progress["progress"], progress["target"], "el progreso no pasa de la meta")
	_check_eq(missions.claim(0, values), 4, "la primera da 4")
	_check_eq(missions.claim(0, values), 0, "una sola vez")
	_check_eq(missions.claim(1, values), 4, "la segunda da 4")
	_check_eq(missions.claim(2, values), 4 + 8, "la última da además el bonus")
	_check(missions.all_claimed(), "todas reclamadas")
	_check_eq(missions.streak, 1, "racha de 1")
	_check(missions.update(DAY + 1, values), "al otro día, misiones nuevas")
	_check_eq(missions.claimed_count(), 0, "sin reclamar")
	_check_eq(missions.mission(0, values)["progress"], 0.0, "y cuentan desde cero")


func _complete_day(missions: DailyMissions, day: int, values: Dictionary) -> void:
	missions.update(day, values)
	for index: int in range(missions.count()):
		var data: Dictionary = missions.mission(index, values)
		values[data["stat"]] = float(values.get(data["stat"], 0.0)) + float(data["target"])
	for index: int in range(missions.count()):
		missions.claim(index, values)


func _test_streak() -> void:
	_section("Racha")
	var missions: DailyMissions = _make()
	var values: Dictionary = _veteran()
	for day: int in range(DAY, DAY + 4):
		_complete_day(missions, day, values)
	_check_eq(missions.streak, 4, "cuatro días seguidos")
	missions.update(DAY + 4, values)
	_check_eq(missions.visible_streak(), 4, "el día siguiente la racha sigue viva hasta que termine")
	missions.update(DAY + 6, values)
	_check_eq(missions.visible_streak(), 0, "saltear un día la corta")
	_complete_day(missions, DAY + 7, values)
	_check_eq(missions.streak, 1, "y vuelve a empezar")
	_check_eq(missions.best_streak, 4, "la mejor queda")


func _test_requires() -> void:
	_section("Misiones que piden algo antes")
	var missions: DailyMissions = _make()
	for day: int in range(DAY, DAY + 40):
		var ids: Array[String] = missions.pick_for(day, {})
		_check(not ids.has("reset") and not ids.has("stars") and not ids.has("dynamite"), "sin volver nunca a la superficie no toca volver ni el árbol (día %d)" % day)
		_check_eq(ids.size(), 3, "igual son tres (día %d)" % day)
		if ids.size() != 3:
			return


func _test_save_roundtrip() -> void:
	_section("Guardado")
	var missions: DailyMissions = _make()
	var values: Dictionary = _veteran()
	_complete_day(missions, DAY, values)
	missions.update(DAY + 1, values)
	var data: Dictionary = missions.mission(1, values)
	values[data["stat"]] = float(values.get(data["stat"], 0.0)) + float(data["target"])
	missions.claim(1, values)
	var copy: DailyMissions = _make()
	copy.from_dict(JSON.parse_string(JSON.stringify(missions.to_dict())))
	_check_eq(copy.day, DAY + 1, "el día")
	_check_eq(copy.claimed_count(), 1, "lo reclamado")
	_check_eq(copy.mission(1, values)["claimed"], true, "la misma misión")
	_check_eq(copy.mission(0, values)["progress"], missions.mission(0, values)["progress"], "el progreso")
	_check_eq(copy.streak, 1, "la racha")
	_check(not copy.update(DAY + 1, values), "no se vuelve a armar el día")
	var broken: DailyMissions = _make()
	broken.from_dict({ "day": DAY, "today": [{ "id": "inventada" }], "streak": "x" })
	_check_eq(broken.count(), 0, "una misión que ya no existe: se arma el día de nuevo")
	_check(broken.update(DAY, values), "y se arma")


func _test_legend() -> void:
	_section("Puntos de Leyenda")
	var balance: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/balance.json"))
	var legend: Legend = Legend.new()
	_check(legend.load_data(balance["legend"]), "carga la sección legend (%s)" % legend.last_error)
	_check_eq(legend.points(0.0, 0, 0), 0, "de cero, 0")
	_check_eq(legend.points(312.7, 4, 10), 312 + 40 + 200, "metros enteros × 1 + reliquias × 10 + logros × 20")
	_check_eq(legend.points(NAN, -3, -1), 0, "datos raros no suman ni restan")
	_check_eq(legend.rank_name(0), "Aprendiz", "el primer rango")
	_check_eq(legend.rank_name(400), "Picador", "al llegar, el siguiente")
	_check_eq(legend.next_rank(399)["name"], "Picador", "el próximo")
	_check(legend.next_rank(999999).is_empty(), "el último no tiene próximo")
	_check(not Legend.new().load_data({ "per_meter": 1, "per_relic": 1, "per_achievement": 1, "ranks": [{ "min": 10, "name": "x" }] }), "el primer rango arranca en 0")
	# El servidor usa los mismos pesos (docs/supabase/ranking.sql).
	var sql: String = FileAccess.get_file_as_string("res://docs/supabase/ranking.sql")
	var formula: String = "floor(greatest(p_depth, 0)) * %d + greatest(p_relics, 0) * %d + greatest(p_achievements, 0) * %d" % [
		int(legend.per_meter()), int(legend.per_relic()), int(legend.per_achievement())]
	_check(sql.contains(formula), "el SQL del ranking calcula con los mismos pesos")


func _test_economy() -> void:
	_section("Dentro de Economy")
	var economy: Node = EconomyScript.new()
	_nodes.append(economy)
	_check(economy.load_balance_file("res://data/balance.json"), "carga el balance real (%s)" % economy.last_error)
	_check(economy.has_missions() and economy.has_legend(), "con misiones y Puntos de Leyenda")
	var day: Array[int] = [DAY]
	economy.today = func() -> int: return day[0]
	var changed: Array[int] = [0]
	economy.missions_changed.connect(func() -> void: changed[0] += 1)
	economy.check_achievements()
	_check_eq(changed[0], 1, "al mirar por primera vez avisa (día nuevo)")
	_check_eq(economy.missions.count(), 3, "tres misiones")
	economy.check_achievements()
	_check_eq(changed[0], 1, "sin cambios no avisa")
	# Cumplir una a mano con su contador.
	var first: Dictionary = economy.mission(0)
	economy.count(str(first["stat"]), float(first["target"]))
	if str(first["stat"]) == "resets":
		economy.resets += int(first["target"])
	economy.check_achievements()
	_check_eq(changed[0], 2, "una cumplida avisa")
	_check_eq(economy.missions_claimable(), 1, "una para reclamar")
	var relics_before: int = economy.relics
	var fragments_before: int = economy.fragments
	_check_eq(economy.claim_mission(0), 4, "reclamar da 4 fragmentos")
	_check_eq(economy.fragments - fragments_before, 4 + _logro_fragments(economy), "que suman a los fragmentos")
	_check(economy.relics >= relics_before, "las reliquias no bajan")
	_check_eq(economy.stat("missions_done"), 1.0, "cuenta para los logros")
	# Contadores nuevos que miran misiones y logros.
	economy.gold = 1.0e9
	economy.run_gold = 1.0e9
	economy.buy_generator(0, economy.BuyMode.X10)
	_check_eq(economy.stat("bought"), 10.0, "contratar cuenta trabajadores")
	economy.upgrade_pick()
	_check_eq(economy.stat("pick_ups"), 1.0, "mejorar el pico cuenta")
	# Guardado.
	var saved: Dictionary = JSON.parse_string(JSON.stringify(economy.to_dict()))
	var copy: Node = EconomyScript.new()
	_nodes.append(copy)
	copy.load_balance_file("res://data/balance.json")
	copy.today = func() -> int: return day[0]
	copy.from_dict(saved)
	_check_eq(copy.missions.claimed_count(), 1, "lo reclamado se guarda")
	_check_eq(copy.mission(0)["claimed"], true, "la misma misión")
	copy.reset()
	_check_eq(copy.missions.count(), 0, "empezar de cero borra las misiones")
	# Puntos de Leyenda.
	var points: int = economy.legend_points()
	_check_eq(points, int(floorf(economy.record_depth_now())) + economy.relics * 10 + economy.achievements.unlocked_count() * 20, "Puntos de Leyenda de la partida")
	_check_eq(economy.stat("legend_points"), float(points), "los logros los miran")


## Los fragmentos que dieron los logros que salieron en el medio (contratar, etc.): los resta la cuenta de arriba.
func _logro_fragments(_economy: Node) -> int:
	return 0
