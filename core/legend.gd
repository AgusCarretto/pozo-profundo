extends RefCounted
## Puntos de Leyenda: el puntaje histórico del ranking. Nunca se gastan ni bajan: salen de la profundidad récord, las
## reliquias ganadas en total y los logros conseguidos. Con los puntos se sube de rango (un título que se ve en el
## ranking).
##
## Código reutilizable entre juegos: no depende de nada de res://game/ ni de Economy.
## Formato (sección `legend` del balance): {per_meter, per_relic, per_achievement, ranks: [{min, name}]}, los rangos de
## menor a mayor. El servidor del ranking calcula lo mismo con los mismos pesos (docs/supabase/ranking.sql): si se cambia
## uno, cambiar los dos.

var last_error: String = ""

var _per_meter: float = 0.0
var _per_relic: float = 0.0
var _per_achievement: float = 0.0
var _ranks: Array[Dictionary] = []


func load_data(data: Dictionary) -> bool:
	var weights: Array[float] = []
	for key: String in ["per_meter", "per_relic", "per_achievement"]:
		var value: Variant = data.get(key)
		if not (value is float or value is int) or float(value) < 0.0:
			return _fail("%s tiene que ser un número >= 0" % key)
		weights.append(float(value))
	var raw: Variant = data.get("ranks")
	if not (raw is Array) or (raw as Array).is_empty():
		return _fail("hacen falta rangos")
	var ranks: Array[Dictionary] = []
	var last_min: float = -1.0
	for entry: Variant in raw:
		if not (entry is Dictionary) or str(entry.get("name", "")) == "":
			return _fail("cada rango necesita name y min")
		var at: float = float(entry.get("min", -1.0))
		if at <= last_min:
			return _fail("los rangos van de menor a mayor ('%s')" % entry.get("name"))
		last_min = at
		ranks.append({ "min": at, "name": str(entry["name"]) })
	if ranks[0]["min"] != 0.0:
		return _fail("el primer rango arranca en 0")
	_per_meter = weights[0]
	_per_relic = weights[1]
	_per_achievement = weights[2]
	_ranks = ranks
	last_error = ""
	return true


## Los puntos por profundidad récord (metros enteros), reliquias ganadas y logros conseguidos.
func points(record_depth: float, relics: int, achievements: int) -> int:
	var meters: float = floorf(maxf(record_depth, 0.0)) if is_finite(record_depth) else 0.0
	return int(floorf(meters * _per_meter + maxi(relics, 0) * _per_relic + maxi(achievements, 0) * _per_achievement))


## Cuántos puntos da cada parte: {depth, relics, achievements}.
func breakdown(record_depth: float, relics: int, achievements: int) -> Dictionary:
	var meters: float = floorf(maxf(record_depth, 0.0)) if is_finite(record_depth) else 0.0
	return {
		"depth": int(floorf(meters * _per_meter)),
		"relics": int(floorf(maxi(relics, 0) * _per_relic)),
		"achievements": int(floorf(maxi(achievements, 0) * _per_achievement)),
	}


func per_meter() -> float:
	return _per_meter


func per_relic() -> float:
	return _per_relic


func per_achievement() -> float:
	return _per_achievement


func ranks() -> Array[Dictionary]:
	return _ranks.duplicate(true)


## El índice del rango que corresponde a esos puntos.
func rank_index(value: int) -> int:
	var found: int = 0
	for index: int in range(_ranks.size()):
		if value >= _ranks[index]["min"]:
			found = index
	return found


func rank_name(value: int) -> String:
	return "" if _ranks.is_empty() else str(_ranks[rank_index(value)]["name"])


## El rango siguiente ({min, name}); vacío si ya es el último.
func next_rank(value: int) -> Dictionary:
	var index: int = rank_index(value) + 1
	return {} if index >= _ranks.size() else _ranks[index].duplicate()


func _fail(message: String) -> bool:
	last_error = message
	return false
