extends RefCounted
## Misiones diarias: cada día salen `per_day` misiones de la lista, las mismas para todos los jugadores (se eligen con
## el número del día como semilla), así se puede charlar "¿hiciste la de hoy?". Cada misión mira un contador histórico
## (los mismos de los logros) y cuenta lo que subió desde que empezó el día. Al cumplirla se reclama y da fragmentos de
## reliquia; las tres del día dan además un bonus. Completar todas varios días seguidos hace una racha.
##
## Código reutilizable entre juegos: no depende de nada de res://game/ ni de Economy. No entrega premios: claim() dice
## cuántos fragmentos vale.
##
## Formato: {per_day, reward_fragments, all_done_bonus, pool: [{id, stat, target, text, requires?}]}. `requires`
## ({contador: mínimo}) deja afuera una misión a quien todavía no puede hacerla (por ejemplo volver a la superficie el
## primer día): le toca la siguiente de la lista del día.

var last_error: String = ""

## El día que se está jugando (días desde 1970 en la hora del aparato); -1 = todavía ninguno.
var day: int = -1
## La racha de días seguidos con todas las misiones reclamadas, y la mejor.
var streak: int = 0
var best_streak: int = 0
## El último día en que se reclamaron todas.
var last_full_day: int = -1

var _per_day: int = 3
var _reward: int = 0
var _bonus: int = 0
var _pool: Array[Dictionary] = []
## Las de hoy: {id, stat, target, text, base, claimed}.
var _today: Array[Dictionary] = []
var _bonus_claimed: bool = false


func load_data(data: Dictionary) -> bool:
	var raw: Variant = data.get("pool")
	if not (raw is Array):
		return _fail("falta pool")
	var pool: Array[Dictionary] = []
	var ids: Dictionary = {}
	for entry: Variant in raw:
		if not (entry is Dictionary):
			return _fail("una misión no es un objeto")
		var id: String = str(entry.get("id", ""))
		if id == "" or ids.has(id):
			return _fail("cada misión necesita un id propio ('%s')" % id)
		if str(entry.get("stat", "")) == "" or float(entry.get("target", 0.0)) <= 0.0 or str(entry.get("text", "")) == "":
			return _fail("'%s' necesita stat, target > 0 y text" % id)
		ids[id] = true
		pool.append(entry.duplicate())
	var per_day: int = int(data.get("per_day", 0))
	if per_day <= 0 or per_day > pool.size():
		return _fail("per_day tiene que estar entre 1 y la cantidad de misiones")
	var reward: int = int(data.get("reward_fragments", -1))
	var bonus: int = int(data.get("all_done_bonus", -1))
	if reward < 0 or bonus < 0:
		return _fail("reward_fragments y all_done_bonus tienen que ser >= 0")
	_pool = pool
	_per_day = per_day
	_reward = reward
	_bonus = bonus
	last_error = ""
	clear()
	return true


func clear() -> void:
	day = -1
	streak = 0
	best_streak = 0
	last_full_day = -1
	_today = []
	_bonus_claimed = false


func per_day() -> int:
	return _per_day


func reward_fragments() -> int:
	return _reward


func all_done_bonus() -> int:
	return _bonus


## Los ids de las misiones de ese día (siempre los mismos para el mismo día y quien cumpla lo mismo de `requires`).
func pick_for(day_number: int, values: Dictionary = {}) -> Array[String]:
	var order: Array[int] = []
	for index: int in range(_pool.size()):
		order.append(index)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash("misiones-%d" % day_number)
	# Fisher-Yates con la semilla del día; no se repite el mismo contador dos veces en un día.
	for index: int in range(order.size() - 1, 0, -1):
		var other: int = rng.randi_range(0, index)
		var swap: int = order[index]
		order[index] = order[other]
		order[other] = swap
	var chosen: Array[String] = []
	var stats: Dictionary = {}
	for index: int in order:
		var stat: String = str(_pool[index]["stat"])
		if stats.has(stat) or not _meets(_pool[index], values):
			continue
		stats[stat] = true
		chosen.append(str(_pool[index]["id"]))
		if chosen.size() == _per_day:
			break
	return chosen


## Se llama seguido con el día de hoy y los valores actuales de los contadores. Si cambió el día, salen las misiones
## nuevas y arrancan a contar desde ahora. Devuelve true si cambió el día.
func update(today: int, values: Dictionary) -> bool:
	if today == day and not _today.is_empty():
		return false
	day = today
	_today = []
	_bonus_claimed = false
	for id: String in pick_for(today, values):
		var data: Dictionary = _entry(id)
		var stat: String = str(data["stat"])
		_today.append({ "id": id, "stat": stat, "target": float(data["target"]), "text": str(data["text"]),
			"base": float(values.get(stat, 0.0)), "claimed": false })
	# Si ayer no se completaron todas, la racha se corta (se ve en 0 hasta completar las de hoy).
	if last_full_day < today - 1:
		streak = 0
	return true


func count() -> int:
	return _today.size()


## {id, stat, target, text, progress, done, claimed} de la misión `index` de hoy.
func mission(index: int, values: Dictionary) -> Dictionary:
	if index < 0 or index >= _today.size():
		return {}
	var data: Dictionary = _today[index]
	var progress: float = clampf(float(values.get(data["stat"], 0.0)) - float(data["base"]), 0.0, float(data["target"]))
	return { "id": data["id"], "stat": data["stat"], "target": data["target"], "text": data["text"],
		"progress": progress, "done": progress >= float(data["target"]), "claimed": data["claimed"] }


## Cuántas se pueden reclamar ahora (cumplidas y sin reclamar).
func claimable(values: Dictionary) -> int:
	var total: int = 0
	for index: int in range(_today.size()):
		var data: Dictionary = mission(index, values)
		total += int(data["done"] and not data["claimed"])
	return total


func claimed_count() -> int:
	return _today.filter(func(data: Dictionary) -> bool: return data["claimed"]).size()


func all_claimed() -> bool:
	return not _today.is_empty() and claimed_count() == _today.size()


## Reclama la misión `index` si está cumplida. Devuelve los fragmentos que vale (con el bonus si era la última del día);
## 0 si no se podía.
func claim(index: int, values: Dictionary) -> int:
	var data: Dictionary = mission(index, values)
	if data.is_empty() or not data["done"] or data["claimed"]:
		return 0
	_today[index]["claimed"] = true
	var total: int = _reward
	if all_claimed() and not _bonus_claimed:
		_bonus_claimed = true
		total += _bonus
		streak = streak + 1 if last_full_day == day - 1 else 1
		best_streak = maxi(best_streak, streak)
		last_full_day = day
	return total


## La racha que se ve hoy: la de ayer sigue viva hasta que termine hoy.
func visible_streak() -> int:
	return streak if last_full_day >= day - 1 else 0


func to_dict() -> Dictionary:
	var today: Array = []
	for data: Dictionary in _today:
		today.append({ "id": data["id"], "base": data["base"], "claimed": data["claimed"] })
	return { "day": day, "today": today, "bonus": _bonus_claimed, "streak": streak, "best_streak": best_streak,
		"last_full_day": last_full_day }


## Tolera datos de otra versión: si una misión guardada ya no existe, el día se vuelve a armar.
func from_dict(data: Dictionary) -> void:
	clear()
	streak = maxi(int(_number(data.get("streak"))), 0)
	best_streak = maxi(int(_number(data.get("best_streak"))), streak)
	last_full_day = int(_number(data.get("last_full_day"), -1.0))
	var saved: Variant = data.get("today")
	var saved_day: int = int(_number(data.get("day"), -1.0))
	if not (saved is Array) or saved_day < 0:
		return
	var today: Array[Dictionary] = []
	for entry: Variant in saved:
		if not (entry is Dictionary):
			return
		var pool_entry: Dictionary = _entry(str(entry.get("id", "")))
		if pool_entry.is_empty():
			return
		today.append({ "id": pool_entry["id"], "stat": str(pool_entry["stat"]), "target": float(pool_entry["target"]),
			"text": str(pool_entry["text"]), "base": maxf(_number(entry.get("base")), 0.0), "claimed": bool(entry.get("claimed", false)) })
	day = saved_day
	_today = today
	_bonus_claimed = bool(data.get("bonus", false))


## Días desde 1970 para una fecha {year, month, day} (la del aparato).
static func day_number(date: Dictionary) -> int:
	var noon: Dictionary = { "year": int(date["year"]), "month": int(date["month"]), "day": int(date["day"]), "hour": 12, "minute": 0, "second": 0 }
	return int(floorf(Time.get_unix_time_from_datetime_dict(noon) / 86400.0))


func _meets(data: Dictionary, values: Dictionary) -> bool:
	var requires: Variant = data.get("requires", {})
	if not (requires is Dictionary):
		return true
	for stat: Variant in requires:
		if float(values.get(str(stat), 0.0)) < float(requires[stat]):
			return false
	return true


func _entry(id: String) -> Dictionary:
	for data: Dictionary in _pool:
		if str(data["id"]) == id:
			return data
	return {}


static func _number(value: Variant, fallback: float = 0.0) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return float(value)
	return fallback


func _fail(message: String) -> bool:
	last_error = message
	return false
