extends Control
## La mina, vista desde arriba: un piso por bioma, la roca grande al centro y la cuadrilla parada alrededor.
##
## Es solo presentación: no sabe nada de Economy. main.gd le dice en qué bioma estás (show_biome) y
## qué cuadrilla hay (set_crew). Acá se dibuja el piso, se acomodan los sprites y se elige el arte.
## El pixel art va con filtro Nearest (lo fija la escena) y a escala entera: cada píxel de un sprite es
## un cuadrado de N x N píxeles de pantalla, sin borroneo.
##
## Para que se lea que están parados en el piso: cada sprite tiene una sombra elíptica a los pies
## (shadow_ellipses), los de más abajo se dibujan delante, y cada minero mira hacia la roca.

const Palette := preload("res://game/palette.gd")
const BiomePalette := preload("res://game/biome_palette.gd")
const Juice := preload("res://game/juice.gd")
const WebPlatform := preload("res://core/web_platform.gd")
const GLOW_TEXTURE: Texture2D = preload("res://assets/particles/particle_pack/circle_05.png")
const STAR_TEXTURE: Texture2D = preload("res://assets/particles/particle_pack/star_06.png")

## Explotó un cartucho de dinamita en t (coordenadas de la mina). main.gd le pone el sonido.
signal dynamite_exploded(at: Vector2)
## La roca del bioma anterior explotó (cambio de bioma) y la nueva tocó el piso: main.gd pone los sonidos.
signal biome_rock_exploded
signal biome_rock_landed

const SPRITE_DIR: String = "res://assets/sprites/generated/"
const DEFAULT_BIOME: String = "earth"
## Cuántos mineros caben alrededor de la roca; con más unidades compradas se ven estos.
const MINER_COUNT: int = 7
## Hacia dónde puede mirar un minero (sufijo del archivo: miner_3_left.png).
const GAZES: Array[String] = ["left", "right", "down"]

## Tamaño de pantalla para el que se diseñó el acomodo (px de diseño); con otro tamaño todo escala parejo.
const DESIGN_SIZE: Vector2 = Vector2(720.0, 480.0)
const MIN_UNIT: float = 0.6
const MAX_UNIT: float = 1.4
## A qué altura de la mina queda el centro de la roca (0,5 sería justo en el medio): un poco más abajo.
const ROCK_HEIGHT_SHARE: float = 0.565
## Cuánto se corre a la izquierda todo el conjunto (roca y cuadrilla), a tamaño de diseño: deja libre la
## columna de la derecha para los botones de Botín, Reliquias y modo (ver main.tscn, SideBar).
const COMPOSITION_SHIFT: float = -32.0
## Cuántos píxeles de pantalla mide cada píxel de sprite, a tamaño de diseño.
const ROCK_SCALE: int = 22
const MINER_SCALE: int = 5
const DRILL_SCALE: int = 8
const GOLEM_SCALE: int = 8
const BACKDROP_SCALE: int = 8
## El mosaico del piso se mezcla con el color base a esta fuerza (1 = tal cual): baja el contraste del
## fondo para que la roca y la cuadrilla sean lo que se ve.
const BACKDROP_STRENGTH: float = 0.4
## La zona de toque pasa de la roca por este margen (px de diseño): es más fácil acertar.
const TAP_MARGIN: float = 24.0

## Sombras: ancho (como parte del ancho del sprite) y alto (como parte de su ancho), y color.
const SHADOW_WIDTH: float = 0.4
const ROCK_SHADOW_WIDTH: float = 0.5
const MACHINE_SHADOW_WIDTH: float = 0.44
const SHADOW_FLATNESS: float = 0.3
const SHADOW_COLOR: Color = Color(0.0, 0.0, 0.0, 0.5)

## Golpe: la roca se aplasta contra el piso (más ancha y más baja) y rebota a su tamaño.
const SQUASH_SCALE: Vector2 = Vector2(1.12, 0.86)
const SQUASH_TIME: float = 0.22
## Golpe: sacudida leve de la mina (px de diseño) que se apaga sola.
const SHAKE_STRENGTH: float = 6.0
const SHAKE_TIME: float = 0.16
## Golpe: número flotante que sube y se desvanece. Más de MAX_FLOATERS a la vez no: se va el más viejo.
const MAX_FLOATERS: int = 12
const FLOAT_RISE: float = 120.0
const FLOAT_TIME: float = 0.8
## Carriles por los que salen los números (como parte del ancho de la roca, desde su centro): dos golpes
## seguidos salen por carriles distintos y no se pisan. Encima, un poco de azar.
const FLOAT_LANES: Array[float] = [-0.26, 0.12, -0.08, 0.28, 0.0, -0.3, 0.2]
const FLOAT_JITTER: float = 0.04
## Golpe: vibración corta (solo hace algo en celulares).
const VIBRATION_MS: int = 25
## Crítico: sacude más fuerte, siempre saltan gemas y el número va con su propio estilo (CritLabel).
const CRIT_SHAKE: float = 2.0
## Golpe: astillas de la roca (chips_<bioma>.png, 4 dibujos en 2x2) y, a veces, gemas. Cada golpe usa el
## emisor siguiente de un grupo fijo (así una tanda no corta a la anterior). Con reduce_effects, la mitad.
const CHIP_EMITTERS: int = 4
const CHIP_AMOUNT: int = 10
const CHIP_SCALE: float = 5.0
const CHIP_LIFETIME: float = 0.7
const GEM_EMITTERS: int = 2
const GEM_AMOUNT: int = 3
const GEM_SCALE: float = 2.0
const GEM_CHANCE: float = 0.3

## Dinamita (la habilidad): los dinamiteros tiran un cartucho cada uno, que vuela en arco hasta la roca y explota.
const THROW_TIME: float = 0.45
const THROW_STAGGER: float = 0.12
const THROW_ARC: float = 150.0
const STICK_SCALE: int = 4
const THROW_SHAKE: float = 3.5
const BLAST_SIZE: float = 220.0
const BLAST_TIME: float = 0.35
const BLAST_COLOR: Color = Color(1.0, 0.68, 0.2)
const DYNAMITER_SCALE: int = 5
const DYNAMITER_SLOTS: Array[Vector2] = [Vector2(-130.0, 158.0), Vector2(80.0, 162.0)]

## Excavadoras rúnicas: una runa por excavadora (hasta ORBIT_RUNES_MAX) orbita la roca, con un aura suave del
## color de runa del bioma. La órbita es una elipse chata (la mina se ve desde arriba en perspectiva): las runas de
## atrás se ven más chicas y apagadas, las de adelante enteras.
const ORBIT_RUNES_MAX: int = 6
## Lo que vive en la capa de efectos pero es parte de la escena (las runas): clear_effects no lo saca.
const PERSISTENT_META: StringName = &"persistent"
const ORBIT_SCALE: int = 7
const ORBIT_SPEED: float = 0.7
## Radios de la órbita como parte del tamaño de la roca (horizontal, vertical).
const ORBIT_RADIUS: Vector2 = Vector2(0.62, 0.3)
const ORBIT_BOB: float = 5.0
const ORBIT_BACK_SCALE: float = 0.75
const ORBIT_BACK_ALPHA: float = 0.5
const ORBIT_GLOW_SIZE: float = 2.6
const ORBIT_GLOW_ALPHA: float = 0.75

## Cofre: cae desde arriba de la mina y se apoya sobre la roca con un rebote, con un brillo y estrellas del color
## de su rareza; al rato sube un poco y se desvanece. Más de MAX_CHESTS a la vez no: se va el más viejo. El
## especial (legendario) es más grande y brilla más.
const MAX_CHESTS: int = 3
const CHEST_SCALE: int = 5
const CHEST_FALL_TIME: float = 0.55
const CHEST_STAY_TIME: float = 1.4
const CHEST_FADE_TIME: float = 0.4
const CHEST_GLOW_SIZE: float = 2.6
## Lluvia de monedas de un cofre: caen desde arriba a todo lo ancho (`rain_coins`). Más de MAX_RAINS a la vez no.
const MAX_RAINS: int = 3
const RAIN_META: StringName = &"coin_rain"
const RAIN_LIFETIME: float = 1.3
const RAIN_COIN_SCALE: float = 3.0
## Aviso del cofre: arriba de la mina, entra deslizando, queda TOAST_TIME y se desvanece. Uno solo a la vez.
const TOAST_TIME: float = 2.2
const TOAST_SLIDE_TIME: float = 0.25
const TOAST_TOP: float = 16.0
const TOAST_ICON: float = 48.0
## Aire del aviso: entre su contenido y su borde, y entre el cartel y los costados (px de diseño).
const TOAST_PADDING: float = 16.0
const TOAST_SIDE_GAP: float = 16.0
## Si no entra, la letra se achica hasta este tamaño.
const TOAST_FONT_MIN: int = 22
## Ancho que ocupan arriba a la derecha los botones del costado (main.tscn, SideBar: 100 px más sus márgenes).
const SIDE_COLUMN_WIDTH: float = 116.0

## Cambio de bioma: el piso nuevo se funde sobre el viejo en BIOME_FADE_TIME. La roca vieja explota (astillas
## de su bioma, destello y sacudida fuerte) y, tras BIOME_GAP sin roca, cae la nueva desde BIOME_DROP_HEIGHT
## en BIOME_DROP_TIME, se aplasta contra el piso y rebota una sola vez (BIOME_BOUNCE): pesa. Un cartel
## pasajero (no modal) anuncia el bioma: entra creciendo, queda BANNER_TIME y se desvanece.
const BIOME_FADE_TIME: float = 0.9
const BIOME_GAP: float = 0.3
const BIOME_DROP_HEIGHT: float = 700.0
const BIOME_DROP_TIME: float = 0.32
const BIOME_BOUNCE: float = 18.0
const BIOME_BOUNCE_TIME: float = 0.2
const BIOME_BLAST_AMOUNT: int = 36
const BIOME_BLAST_SHAKE: float = 4.0
const BIOME_LAND_SHAKE: float = 2.0
const BANNER_TIME: float = 1.6
const BANNER_HEIGHT_SHARE: float = 0.3

## Mineros picando: cada uno tiene un pico (pick.png, a escala PICK_SCALE) en la mano del lado de la roca
## y lo usa en loop: lo levanta despacio, lo baja de golpe y vuelve. Cada minero tiene su fase y un período
## apenas distinto: nunca pican todos juntos.
const SWING_PERIOD: float = 1.1
const PICK_SCALE: int = 3
## Ángulos del pico (radianes; positivo = hacia la roca): bien levantado hacia atrás y el golpe.
const SWING_RAISED: float = -0.8
const SWING_STRIKE: float = 1.25
## Partes del ciclo: levantar hasta 60%, bajar de golpe hasta 72%, volver a quieto hasta 100%.
const SWING_RAISE_END: float = 0.6
const SWING_STRIKE_END: float = 0.72
## Dónde agarra el mango (píxel del sprite pick.png) y dónde está la mano del minero (parte de su tamaño).
const PICK_GRIP: Vector2 = Vector2(8.0, 12.5)
const HAND: Vector2 = Vector2(0.8, 0.62)

## Puestos de trabajo, en px de diseño desde el centro de la roca. Los mineros ocupan los costados y una fila arriba
## sin tocarla; arriba a la derecha queda el gusano y abajo el gólem, el taladro, los dinamiteros y el topo.
const MINER_SLOTS: Array[Vector2] = [
	Vector2(-240.0, 25.0), Vector2(240.0, 25.0), Vector2(-240.0, -95.0), Vector2(-225.0, -220.0),
	Vector2(-115.0, -220.0), Vector2(-5.0, -220.0), Vector2(105.0, -220.0),
]
const DRILL_SLOT: Vector2 = Vector2(240.0, 140.0) # por debajo de la columna de botones
const GOLEM_SLOT: Vector2 = Vector2(-256.0, 135.0)
const WORM_SLOT: Vector2 = Vector2(200.0, -150.0)
## El topo cambia de lugar cada vez que se mete bajo tierra.
const MOLE_SPOTS: Array[Vector2] = [Vector2(-20.0, 155.0), Vector2(-155.0, 70.0), Vector2(150.0, 35.0)]
const MOLE_SCALE: int = 6
const WORM_SCALE: int = 7
## Ciclos de animación: [segundos, cuadro]. Topo: 0 bajo tierra, 1 asoma, 2 afuera.
const MOLE_CYCLE: Array = [[0.9, 0], [0.35, 1], [1.9, 2], [0.35, 1], [0.3, 0]]
## Gólem: 0 quieto, 1 levanta el brazo, 2 golpea. Gusano: 0 asoma, 1 erguido, 2 muerde.
const GOLEM_CYCLE: Array = [[0.8, 0], [0.35, 1], [0.25, 2]]
const WORM_CYCLE: Array = [[1.0, 0], [1.2, 1], [0.7, 2], [0.4, 1]]
## Taladro: cuánto tiembla (px de diseño) y cada cuánto sale una nube de vapor.
const DRILL_SHIVER: float = 2.0
const STEAM_PUFFS: int = 6
const STEAM_LIFETIME: float = 1.2

## Bioma que se está mostrando ("earth", "rock"...) y color de fondo de su paleta.
var biome_id: String = ""
var backdrop_color: Color = Color.BLACK
## Cuánto se ve el piso nuevo en un cambio de bioma (1 = del todo; menos = se está fundiendo sobre el viejo).
var biome_blend: float = 1.0
## Los puestos de la cuadrilla; solo se ven los ocupados (set_crew).
var miner_sprites: Array[TextureRect] = []
var drill_sprite: TextureRect
var golem_sprite: TextureRect
var mole_sprite: TextureRect
var worm_sprite: TextureRect

## "Reducir efectos" (lo fija main.gd desde Settings): sin sacudida ni vibración, y la mitad de partículas.
var reduce_effects: bool = false:
	set(value):
		reduce_effects = value
		_apply_particle_amounts()
## Azar de los efectos (si salen gemas). Los tests le fijan la semilla.
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Cuánto está corrida ahora la mina por la sacudida (px de pantalla); cero en reposo. La roca, la
## cuadrilla y el piso se dibujan corridos; la mina en sí (y el HUD) no se mueven.
var shake_offset: Vector2 = Vector2.ZERO:
	set(value):
		shake_offset = value
		_apply_shake()
## Quién hace vibrar (en la web espera al primer toque completo). Los tests lo reemplazan.
var platform: WebPlatform = WebPlatform.new()
## Cuántas veces vibró (para los tests: en la PC vibrar no hace nada visible).
var vibrations: int = 0
## Cuántas tandas de gemas salieron (para los tests).
var gem_bursts: int = 0
## Cuántas veces explotó la dinamita (para los tests).
var explosions: int = 0
## Cuántas veces explotó la roca y cayó la nueva al bajar de bioma (para los tests).
var rock_explosions: int = 0
var rock_landings: int = 0
## Los dos que tiran la dinamita; se ven cuando la habilidad está comprada.
var dynamiter_sprites: Array[TextureRect] = []
## Cuántos cofres cayeron (para los tests).
var chests_dropped: int = 0

var _rock: TextureRect
var _tap_button: Button
var _backdrop_texture: Texture2D
## El piso del bioma anterior mientras dura el fundido.
var _old_backdrop_texture: Texture2D
var _old_backdrop_color: Color = Color.BLACK
var _biome_tween: Tween
## Capa de efectos (números flotantes, partículas...): último hijo, no come toques, recorta lo que se sale.
var _fx: Control
## Escala del acomodo actual (1 = tamaño de diseño).
var _unit: float = 1.0
## Dónde va cada sprite sin sacudida (lo calcula _layout).
var _base_positions: Dictionary = {}
var _squash_tween: Tween
## Cuánto más arriba está la roca mientras cae la de un bioma nuevo (px de pantalla; 0 = apoyada).
var rock_drop: float = 0.0
var _rock_tween: Tween
## Emisor propio de la explosión de la roca: lleva las astillas del bioma viejo aunque los otros ya cambiaron.
var _blast_emitter: CPUParticles2D
var _shake_tween: Tween
var _shake_direction: Vector2 = Vector2.RIGHT
## Fuerza de la sacudida en curso (1 = un golpe normal).
var _shake_force: float = 1.0
var _next_lane: int = 0
## Reloj de las animaciones en loop (picos, runas): segundos de juego desde que arrancó la mina.
var _anim_time: float = 0.0
var _chip_emitters: Array[CPUParticles2D] = []
var _gem_emitters: Array[CPUParticles2D] = []
var _next_chip: int = 0
## Aspecto por nivel de cada uno (0 a 3, según sus hitos): ver set_tiers.
var _tiers: Dictionary = {}
var _steam: CPUParticles2D
var _mole_spot: int = 0
var _mole_clock: float = 0.0
## Excavadoras rúnicas compradas (set_machines).
var _excavator_count: int = 0
## Las runas que orbitan (fijas: se muestran las que hagan falta) y sus auras.
var _orbit_runes: Array[TextureRect] = []
var _orbit_glows: Array[TextureRect] = []
## El pico de cada minero y para qué lado lo usa (1 = la roca está a su derecha, -1 = a su izquierda).
var _picks: Array[TextureRect] = []
var _pick_sides: Array[float] = []
## Ya se mostró la cuadrilla una vez: desde ahora, lo que aparece aparece animado.
var _crew_shown: bool = false
var _next_gem: int = 0


func _ready() -> void:
	_rock = get_node("Rock") as TextureRect
	_tap_button = get_node("TapButton") as Button
	var pick_texture: Texture2D = load(SPRITE_DIR + "pick.png") as Texture2D
	for index: int in range(MINER_COUNT):
		var miner: TextureRect = _make_sprite("miner_%d.png" % (index + 1), "Miner%d" % (index + 1))
		miner_sprites.append(miner)
		var helmet: TextureRect = TextureRect.new()
		helmet.name = "Helmet"
		helmet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		helmet.stretch_mode = TextureRect.STRETCH_SCALE
		helmet.mouse_filter = Control.MOUSE_FILTER_IGNORE
		helmet.visible = false
		miner.add_child(helmet)
		var pick: TextureRect = TextureRect.new()
		pick.name = "Pick"
		pick.texture = pick_texture
		pick.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pick.stretch_mode = TextureRect.STRETCH_SCALE
		pick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		miner.add_child(pick)
		_picks.append(pick)
		_pick_sides.append(1.0)
	drill_sprite = _make_sprite("drill.png", "Drill")
	golem_sprite = _make_sprite("golem.png", "Golem")
	mole_sprite = _make_sprite("mole_hole.png", "Mole")
	worm_sprite = _make_sprite("worm_0_0.png", "Worm")
	for index: int in range(DYNAMITER_SLOTS.size()):
		dynamiter_sprites.append(_make_sprite("dynamiter_idle.png", "Dynamiter%d" % (index + 1)))
	_fx = Control.new()
	_fx.name = "FxLayer"
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.clip_contents = true
	add_child(_fx)
	_fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var gem_texture: Texture2D = load(SPRITE_DIR + "gem.png") as Texture2D
	for index: int in range(CHIP_EMITTERS):
		_chip_emitters.append(_make_emitter("Chips%d" % index, null, true))
	for index: int in range(GEM_EMITTERS):
		_gem_emitters.append(_make_emitter("Gems%d" % index, gem_texture, false))
	_blast_emitter = _make_emitter("BiomeBlast", null, true)
	_blast_emitter.spread = 180.0
	_apply_particle_amounts()
	for index: int in range(ORBIT_RUNES_MAX):
		_make_orbit_rune(index)
	_make_steam()
	show_biome(DEFAULT_BIOME)
	_layout()


# --- Golpe -------------------------------------------------------------------

## Lo que se ve y se siente al golpear: la roca se aplasta, la mina se sacude, sale `text` flotando y el
## celular vibra. Con reduce_effects no hay sacudida ni vibración (el número y el aplastado quedan). Un golpe
## `critical` se nota más: número grande, gemas seguras y más sacudida.
func play_hit(text: String, critical: bool = false) -> void:
	_squash_rock()
	_burst_particles(critical)
	_spawn_floater(text, critical)
	if reduce_effects:
		return
	_shake_force = CRIT_SHAKE if critical else 1.0
	_shake()
	vibrations += 1
	platform.vibrate(VIBRATION_MS)


func _squash_rock() -> void:
	if _squash_tween != null and _squash_tween.is_valid():
		_squash_tween.kill()
	_rock.scale = SQUASH_SCALE
	_squash_tween = create_tween()
	_squash_tween.tween_property(_rock, "scale", Vector2.ONE, SQUASH_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## La sacudida va y viene en una dirección al azar y se apaga en SHAKE_TIME.
func _shake() -> void:
	if _shake_tween != null and _shake_tween.is_valid():
		_shake_tween.kill()
	_shake_direction = Vector2.RIGHT.rotated(randf() * TAU)
	_shake_tween = create_tween()
	_shake_tween.tween_method(_shake_step, 0.0, 1.0, SHAKE_TIME)
	_shake_tween.tween_callback(func() -> void: shake_offset = Vector2.ZERO)
	_shake_step(0.0)


## `progress` de 0 a 1: oscila (tres idas y vueltas) y se achica hasta cero.
func _shake_step(progress: float) -> void:
	var amplitude: float = SHAKE_STRENGTH * _shake_force * _unit * (1.0 - progress)
	shake_offset = (_shake_direction * amplitude * cos(progress * TAU * 3.0)).round()


func _apply_shake() -> void:
	for sprite: Variant in _base_positions:
		(sprite as Control).position = _base_positions[sprite] + shake_offset
	if _base_positions.has(_rock):
		_rock.position.y -= rock_drop
	queue_redraw()


# --- Cambio de bioma ---------------------------------------------------------

## Guarda el piso de ahora para fundirlo con el del bioma nuevo y hace explotar la roca vieja.
func _start_biome_fade() -> void:
	_finish_biome_fade()
	_old_backdrop_texture = _backdrop_texture
	_old_backdrop_color = backdrop_color
	_explode_rock()
	biome_blend = 0.0
	_biome_tween = create_tween()
	_biome_tween.tween_method(_set_biome_blend, 0.0, 1.0, BIOME_FADE_TIME).set_trans(Tween.TRANS_SINE)
	_biome_tween.tween_callback(_finish_biome_fade)


func _set_biome_blend(value: float) -> void:
	biome_blend = value
	queue_redraw()


func _finish_biome_fade() -> void:
	if _biome_tween != null and _biome_tween.is_valid():
		_biome_tween.kill()
	_biome_tween = null
	biome_blend = 1.0
	_old_backdrop_texture = null
	queue_redraw()


## La roca vieja revienta: astillas de su bioma para todos lados, destello y sacudida fuerte; queda invisible
## (se puede seguir golpeando: el botón de la roca no cambia) hasta que cae la nueva (_drop_rock).
func _explode_rock() -> void:
	_stop_rock_drop()
	var rock_rect: Rect2 = Rect2(_base_positions.get(_rock, _rock.position), _rock.size)
	var center: Vector2 = rock_rect.get_center()
	_blast_emitter.texture = load(SPRITE_DIR + "chips_%s.png" % biome_id) as Texture2D
	_blast_emitter.amount = BIOME_BLAST_AMOUNT / 2 if reduce_effects else BIOME_BLAST_AMOUNT
	_fire(_blast_emitter, center, rock_rect.size * 0.3, Vector2.UP)
	_blast_emitter.scale_amount_min = CHIP_SCALE * 1.5 * _unit
	_blast_emitter.scale_amount_max = CHIP_SCALE * 1.5 * _unit
	_rock.modulate.a = 0.0
	rock_explosions += 1
	if not reduce_effects:
		_flash_glow(center)
		_shake_force = BIOME_BLAST_SHAKE
		_shake()
		vibrations += 1
		platform.vibrate(VIBRATION_MS * 3)
	biome_rock_exploded.emit()
	_rock_tween = create_tween()
	_rock_tween.tween_interval(BIOME_GAP)
	_rock_tween.tween_callback(_drop_rock)


## La roca nueva cae desde arriba, se aplasta al tocar el piso (polvo de su bioma, sacudida chica) y rebota una vez.
func _drop_rock() -> void:
	rock_drop = BIOME_DROP_HEIGHT * _unit
	_rock.modulate.a = 1.0
	_apply_shake()
	_rock_tween = create_tween()
	_rock_tween.tween_method(_set_rock_drop, rock_drop, 0.0, BIOME_DROP_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_rock_tween.tween_callback(_land_rock)
	_rock_tween.tween_method(_set_rock_drop, 0.0, BIOME_BOUNCE * _unit, BIOME_BOUNCE_TIME * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_rock_tween.tween_method(_set_rock_drop, BIOME_BOUNCE * _unit, 0.0, BIOME_BOUNCE_TIME * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _land_rock() -> void:
	_squash_rock()
	_burst_particles()
	rock_landings += 1
	if not reduce_effects:
		_shake_force = BIOME_LAND_SHAKE
		_shake()
		vibrations += 1
		platform.vibrate(VIBRATION_MS)
	biome_rock_landed.emit()


func _set_rock_drop(value: float) -> void:
	rock_drop = value
	_apply_shake()


## Deja la roca quieta y visible en su lugar (corta una caída a medias).
func _stop_rock_drop() -> void:
	if _rock_tween != null and _rock_tween.is_valid():
		_rock_tween.kill()
	_rock_tween = null
	rock_drop = 0.0
	if _rock != null:
		_rock.modulate.a = 1.0
		if _base_positions.has(_rock):
			_apply_shake()


## Cartel pasajero (no modal) en el medio de la mina: `title` grande y `subtitle` en `color`. Entra creciendo y
## se va solo; uno nuevo reemplaza al anterior.
func show_banner(title: String, subtitle: String, color: Color) -> void:
	for child: Node in _fx.get_children():
		if str(child.name).begins_with("BiomeBanner"):
			_fx.remove_child(child)
			child.queue_free()
	var banner: VBoxContainer = VBoxContainer.new()
	banner.name = "BiomeBanner"
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_theme_constant_override("separation", 0)
	var title_label: Label = Label.new()
	title_label.theme_type_variation = &"BannerLabel"
	title_label.text = title
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_child(title_label)
	var subtitle_label: Label = Label.new()
	subtitle_label.theme_type_variation = &"HudLabel"
	subtitle_label.text = subtitle
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.add_theme_color_override("font_color", color)
	banner.add_child(subtitle_label)
	_fx.add_child(banner)
	banner.size = banner.get_combined_minimum_size()
	banner.position = Vector2((size.x - banner.size.x) * 0.5, size.y * BANNER_HEIGHT_SHARE - banner.size.y * 0.5).round()
	Juice.pop_in(banner, banner.size * 0.5)
	var tween: Tween = banner.create_tween()
	tween.tween_interval(BANNER_TIME)
	tween.tween_property(banner, "modulate:a", 0.0, CHEST_FADE_TIME)
	tween.tween_callback(banner.queue_free)


# --- Cofre -------------------------------------------------------------------

## Un cofre (`texture`) cae sobre la roca con un brillo y estrellas de `color`. `special` (legendario): más
## grande, más brillo y más estrellas.
func drop_chest(texture: Texture2D, color: Color, special: bool) -> void:
	var alive: Array[Node] = []
	for child: Node in _fx.get_children():
		if child.has_meta(&"chest") and not child.is_queued_for_deletion():
			alive.append(child)
	while alive.size() >= MAX_CHESTS:
		alive.pop_front().queue_free()
	chests_dropped += 1
	var chest: TextureRect = TextureRect.new()
	chest.set_meta(&"chest", true)
	chest.texture = texture
	chest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	chest.stretch_mode = TextureRect.STRETCH_SCALE
	chest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pixel: float = maxf(roundf((CHEST_SCALE + (1 if special else 0)) * _unit), 1.0)
	chest.size = Vector2(16.0, 16.0) * pixel
	var rock_rect: Rect2 = Rect2(_base_positions.get(_rock, _rock.position), _rock.size)
	var x: float = rock_rect.get_center().x + rng.randf_range(-0.15, 0.15) * rock_rect.size.x - chest.size.x * 0.5
	var landing_y: float = rock_rect.position.y - chest.size.y * 0.6
	chest.position = Vector2(x, -chest.size.y).round()
	chest.pivot_offset = chest.size * 0.5
	_add_chest_glow(chest, color, special)
	_add_chest_stars(chest, color, special)
	_fx.add_child(chest)
	var tween: Tween = chest.create_tween()
	tween.tween_property(chest, "position:y", roundf(landing_y), CHEST_FALL_TIME).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tween.tween_interval(CHEST_STAY_TIME)
	tween.tween_property(chest, "position:y", roundf(landing_y - 40.0 * _unit), CHEST_FADE_TIME).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(chest, "modulate:a", 0.0, CHEST_FADE_TIME)
	tween.tween_callback(chest.queue_free)


## `count` monedas (`coin`) caen desde arriba de la mina. Con reduce_effects, la mitad.
func rain_coins(coin: Texture2D, count: int) -> void:
	var alive: Array[Node] = []
	for child: Node in _fx.get_children():
		if child.has_meta(RAIN_META) and not child.is_queued_for_deletion():
			alive.append(child)
	while alive.size() >= MAX_RAINS:
		alive.pop_front().queue_free()
	var rain: CPUParticles2D = CPUParticles2D.new()
	rain.set_meta(RAIN_META, true)
	rain.texture = coin
	rain.amount = maxi(count / 2 if reduce_effects else count, 1)
	rain.lifetime = RAIN_LIFETIME
	rain.one_shot = true
	rain.explosiveness = 0.6 # no todas juntas: es una lluvia
	rain.position = Vector2(size.x * 0.5, -16.0 * RAIN_COIN_SCALE * _unit)
	rain.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	rain.emission_rect_extents = Vector2(size.x * 0.5, 8.0)
	rain.direction = Vector2.DOWN
	rain.spread = 12.0
	rain.gravity = Vector2(0.0, 1300.0 * _unit)
	rain.initial_velocity_min = 60.0 * _unit
	rain.initial_velocity_max = 260.0 * _unit
	rain.angular_velocity_min = -220.0
	rain.angular_velocity_max = 220.0
	rain.scale_amount_min = RAIN_COIN_SCALE * _unit
	rain.scale_amount_max = RAIN_COIN_SCALE * _unit
	_fx.add_child(rain)
	rain.emitting = true
	var tween: Tween = rain.create_tween()
	tween.tween_interval(RAIN_LIFETIME * 2.0)
	tween.tween_callback(rain.queue_free)


func _add_chest_glow(chest: TextureRect, color: Color, special: bool) -> void:
	var glow: TextureRect = TextureRect.new()
	glow.name = "Glow"
	glow.texture = GLOW_TEXTURE
	glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.show_behind_parent = true
	var additive: CanvasItemMaterial = CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow.material = additive
	glow.modulate = Color(color, 0.95 if special else 0.8)
	glow.size = chest.size * (CHEST_GLOW_SIZE * (1.4 if special else 1.0))
	glow.position = (chest.size - glow.size) * 0.5
	glow.pivot_offset = glow.size * 0.5
	chest.add_child(glow)
	# late despacio: el brillo respira
	var pulse: Tween = glow.create_tween().set_loops()
	pulse.tween_property(glow, "scale", Vector2.ONE * 1.12, 0.45).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(glow, "scale", Vector2.ONE * 0.92, 0.45).set_trans(Tween.TRANS_SINE)


func _add_chest_stars(chest: TextureRect, color: Color, special: bool) -> void:
	var stars: CPUParticles2D = CPUParticles2D.new()
	stars.name = "Stars"
	stars.texture = STAR_TEXTURE
	stars.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var additive: CanvasItemMaterial = CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	stars.material = additive
	stars.amount = 16 if special else 8
	if reduce_effects:
		stars.amount = maxi(stars.amount / 2, 1)
	stars.lifetime = 0.9
	stars.position = chest.size * 0.5
	stars.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	stars.emission_sphere_radius = chest.size.x * 0.7
	stars.direction = Vector2.UP
	stars.spread = 40.0
	stars.gravity = Vector2.ZERO
	stars.initial_velocity_min = 20.0 * _unit
	stars.initial_velocity_max = 60.0 * _unit
	var star_size: float = 48.0 * _unit / float(STAR_TEXTURE.get_width())
	stars.scale_amount_min = star_size * 0.5
	stars.scale_amount_max = star_size
	stars.color = Color(color, 1.0)
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.0))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	fade.add_point(0.3, Color.WHITE)
	stars.color_ramp = fade
	stars.emitting = true
	chest.add_child(stars)


## Aviso arriba de la mina, en una línea: `icon`, `title` en `color` y `detail`. Entra deslizando y se va solo;
## uno nuevo reemplaza al anterior.
func show_toast(icon: Texture2D, title: String, detail: String, color: Color) -> void:
	# El anterior sale del árbol ya mismo (no al final del frame): así el nuevo puede llamarse igual.
	for child: Node in _fx.get_children():
		if str(child.name).begins_with("ChestToast"):
			_fx.remove_child(child)
			child.queue_free()
	var toast: PanelContainer = PanelContainer.new()
	toast.name = "ChestToast"
	toast.theme_type_variation = &"CardPanel"
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Primero a la escena: fuera de ella no hereda el tema y devolvería el estilo por defecto, sin relleno.
	_fx.add_child(toast)
	var style: StyleBox = toast.get_theme_stylebox("panel", &"CardPanel")
	if style is StyleBoxFlat:
		var bordered: StyleBoxFlat = (style as StyleBoxFlat).duplicate()
		bordered.border_color = color
		bordered.set_border_width_all(4)
		bordered.content_margin_left = TOAST_PADDING
		bordered.content_margin_right = TOAST_PADDING
		toast.add_theme_stylebox_override("panel", bordered)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.add_child(row)
	var picture: TextureRect = TextureRect.new()
	picture.texture = icon
	picture.custom_minimum_size = Vector2.ONE * TOAST_ICON
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(picture)
	# Una sola línea (ícono, título y bonus): tapa lo menos posible de la mina.
	var texts: HBoxContainer = row
	var title_label: Label = Label.new()
	title_label.theme_type_variation = &"RowNameLabel"
	title_label.text = title
	title_label.add_theme_color_override("font_color", color)
	title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	texts.add_child(title_label)
	var detail_label: Label = Label.new()
	detail_label.theme_type_variation = &"HudLabel"
	detail_label.text = detail
	detail_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	texts.add_child(detail_label)
	# Centrado en lo que queda libre a la izquierda de los botones del costado, con aire de los dos lados: si el
	# texto no entra, se achica la letra de a poco.
	var free_width: float = size.x - SIDE_COLUMN_WIDTH
	var labels: Array[Label] = [title_label, detail_label]
	while toast.get_combined_minimum_size().x > free_width - 2.0 * TOAST_SIDE_GAP and title_label.get_theme_font_size("font_size") > TOAST_FONT_MIN:
		for label: Label in labels:
			label.add_theme_font_size_override("font_size", label.get_theme_font_size("font_size") - 2)
	toast.size = toast.get_combined_minimum_size()
	var target: Vector2 = Vector2((free_width - toast.size.x) * 0.5, TOAST_TOP * _unit).round()
	toast.position = Vector2(target.x, -toast.size.y)
	var tween: Tween = toast.create_tween()
	tween.tween_property(toast, "position:y", target.y, TOAST_SLIDE_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(TOAST_TIME)
	tween.tween_property(toast, "modulate:a", 0.0, CHEST_FADE_TIME)
	tween.tween_callback(toast.queue_free)


## Corta todo lo que está en el aire (números, astillas, gemas, sacudida, aplastado): para un cambio de
## escena (volver a la superficie) o una captura limpia.
func clear_effects() -> void:
	for child: Node in _fx.get_children():
		if child.has_meta(RAIN_META) or (not (child is CPUParticles2D) and not child.has_meta(PERSISTENT_META)):
			child.queue_free()
	for dynamiter: TextureRect in dynamiter_sprites:
		dynamiter.texture = load(SPRITE_DIR + "dynamiter_idle.png") as Texture2D
	# Apagar un emisor no saca las partículas que ya están en el aire: se oculta, y el próximo disparo (_fire) lo
	# reinicia y lo vuelve a mostrar.
	_stop_rock_drop()
	for emitter: CPUParticles2D in _chip_emitters + _gem_emitters + [_blast_emitter]:
		emitter.emitting = false
		emitter.visible = false
	for tween: Tween in [_squash_tween, _shake_tween]:
		if tween != null and tween.is_valid():
			tween.kill()
	_rock.scale = Vector2.ONE
	shake_offset = Vector2.ZERO


## Una tanda de astillas desde la parte de arriba de la roca y, con suerte (GEM_CHANCE) o seguro si
## `sure_gems`, unas gemas.
func _burst_particles(sure_gems: bool = false) -> void:
	var rock_rect: Rect2 = Rect2(_base_positions.get(_rock, _rock.position), _rock.size)
	var origin: Vector2 = Vector2(rock_rect.get_center().x, rock_rect.position.y + rock_rect.size.y * 0.3)
	var chips: CPUParticles2D = _chip_emitters[_next_chip]
	_next_chip = (_next_chip + 1) % _chip_emitters.size()
	var extents: Vector2 = Vector2(rock_rect.size.x * 0.25, rock_rect.size.y * 0.08)
	_fire(chips, origin, extents, Vector2.UP)
	if rng.randf() < GEM_CHANCE or sure_gems:
		var gems: CPUParticles2D = _gem_emitters[_next_gem]
		_next_gem = (_next_gem + 1) % _gem_emitters.size()
		_fire(gems, origin, extents, Vector2.UP)
		gem_bursts += 1


## Larga la tanda de `emitter` desde un rectángulo centrado en `origin` (medio ancho y medio alto
## `extents`) hacia `direction` (abierta 70° para cada lado).
func _fire(emitter: CPUParticles2D, origin: Vector2, extents: Vector2, direction: Vector2) -> void:
	emitter.position = origin.round()
	emitter.emission_rect_extents = extents
	emitter.direction = direction
	var is_chip: bool = _chip_emitters.has(emitter)
	var pixel_scale: float = (CHIP_SCALE if is_chip else GEM_SCALE) * _unit
	emitter.scale_amount_min = pixel_scale
	emitter.scale_amount_max = pixel_scale
	emitter.initial_velocity_min = 260.0 * _unit
	emitter.initial_velocity_max = 520.0 * _unit
	emitter.gravity = Vector2(0.0, 1500.0 * _unit)
	emitter.restart()
	emitter.emitting = true
	emitter.visible = true


## Un emisor de partículas de una sola tanda: salen todas juntas hacia arriba (abiertas), giran y caen.
## Las astillas usan la hoja de 2x2 dibujos (`sheet` = true): a cada una le toca un dibujo al azar.
func _make_emitter(node_name: String, texture: Texture2D, sheet: bool) -> CPUParticles2D:
	var emitter: CPUParticles2D = CPUParticles2D.new()
	emitter.name = node_name
	emitter.texture = texture
	emitter.emitting = false
	emitter.one_shot = true
	emitter.explosiveness = 1.0
	emitter.lifetime = CHIP_LIFETIME if sheet else CHIP_LIFETIME * 1.3
	emitter.local_coords = false
	emitter.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	emitter.direction = Vector2(0.0, -1.0)
	emitter.spread = 70.0
	emitter.angular_velocity_min = -540.0
	emitter.angular_velocity_max = 540.0
	if sheet:
		var material: CanvasItemMaterial = CanvasItemMaterial.new()
		material.particles_animation = true
		material.particles_anim_h_frames = 2
		material.particles_anim_v_frames = 2
		emitter.material = material
		emitter.anim_offset_max = 1.0
	# se apagan al final de su vida en vez de desaparecer de golpe
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	fade.add_point(0.7, Color.WHITE)
	emitter.color_ramp = fade
	_fx.add_child(emitter)
	return emitter


func _apply_particle_amounts() -> void:
	for emitter: CPUParticles2D in _chip_emitters:
		emitter.amount = CHIP_AMOUNT / 2 if reduce_effects else CHIP_AMOUNT
	for emitter: CPUParticles2D in _gem_emitters:
		emitter.amount = maxi(GEM_AMOUNT / 2, 1) if reduce_effects else GEM_AMOUNT


func _spawn_floater(text: String, critical: bool = false) -> void:
	var alive: Array[Node] = []
	for child: Node in _fx.get_children():
		if child is Label and not child.is_queued_for_deletion():
			alive.append(child)
	while alive.size() >= MAX_FLOATERS:
		alive.pop_front().queue_free()
	var label: Label = Label.new()
	label.theme_type_variation = &"CritLabel" if critical else &"FloatLabel"
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.add_child(label)
	label.size = label.get_combined_minimum_size()
	label.pivot_offset = label.size * 0.5
	var rock_rect: Rect2 = Rect2(_base_positions.get(_rock, _rock.position), _rock.size)
	var start: Vector2 = Vector2(
		rock_rect.get_center().x + (FLOAT_LANES[_next_lane] + randf_range(-FLOAT_JITTER, FLOAT_JITTER)) * rock_rect.size.x,
		rock_rect.position.y + rock_rect.size.y * randf_range(0.18, 0.3))
	_next_lane = (_next_lane + 1) % FLOAT_LANES.size()
	label.position = (start - label.size * 0.5).round()
	label.scale = Vector2(0.6, 0.6)
	var tween: Tween = label.create_tween().set_parallel(true)
	tween.tween_property(label, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "position:y", label.position.y - FLOAT_RISE * _unit, FLOAT_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, FLOAT_TIME * 0.6).set_delay(FLOAT_TIME * 0.4)
	tween.chain().tween_callback(label.queue_free)


## Las excavadoras rúnicas no tienen figura propia: hacen orbitar runas.
func set_machines(excavators: int) -> void:
	_excavator_count = maxi(excavators, 0)


func set_dynamiters(shown: bool) -> void:
	for dynamiter: TextureRect in dynamiter_sprites:
		_show_member(dynamiter, shown)
	queue_redraw()


## Cada dinamitero tira un cartucho a la roca; al explotar el primero sale `text` grande, tiembla la mina y se avisa
## con dynamite_exploded (el sonido). Con reduce_effects no hay destello ni sacudida.
func throw_dynamite(text: String) -> void:
	var rock_rect: Rect2 = Rect2(_base_positions.get(_rock, _rock.position), _rock.size)
	var stick_size: Vector2 = Vector2(16.0, 16.0) * maxf(roundf(STICK_SCALE * _unit), 1.0)
	for index: int in range(dynamiter_sprites.size()):
		var thrower: TextureRect = dynamiter_sprites[index]
		thrower.texture = load(SPRITE_DIR + "dynamiter_throw.png") as Texture2D
		var from: Vector2 = _base_positions.get(thrower, thrower.position) + thrower.size * Vector2(0.75, 0.15)
		var to: Vector2 = rock_rect.get_center() + Vector2((index * 2 - 1) * rock_rect.size.x * 0.18, -rock_rect.size.y * 0.12)
		var stick: TextureRect = TextureRect.new()
		stick.set_meta(&"stick", true)
		stick.texture = load(SPRITE_DIR + "stick.png") as Texture2D
		stick.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		stick.stretch_mode = TextureRect.STRETCH_SCALE
		stick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stick.size = stick_size
		stick.pivot_offset = stick_size * 0.5
		stick.position = from - stick_size * 0.5
		_fx.add_child(stick)
		var flight: Tween = stick.create_tween()
		flight.tween_interval(index * THROW_STAGGER)
		flight.tween_method(_fly_stick.bind(stick, from, to), 0.0, 1.0, THROW_TIME)
		flight.tween_callback(_land_stick.bind(stick, to, thrower, text if index == 0 else ""))


## El cartucho en el arco (`progress` de 0 a 1), girando.
func _fly_stick(progress: float, stick: TextureRect, from: Vector2, to: Vector2) -> void:
	var at: Vector2 = from.lerp(to, progress) + Vector2(0.0, -sin(progress * PI) * THROW_ARC * _unit)
	stick.position = at - stick.size * 0.5
	stick.rotation = progress * TAU


func _land_stick(stick: TextureRect, at: Vector2, thrower: TextureRect, text: String) -> void:
	stick.queue_free()
	thrower.texture = load(SPRITE_DIR + "dynamiter_idle.png") as Texture2D
	var rock_center: Vector2 = Rect2(_base_positions.get(_rock, _rock.position), _rock.size).get_center()
	var chips: CPUParticles2D = _chip_emitters[_next_chip]
	_next_chip = (_next_chip + 1) % _chip_emitters.size()
	_fire(chips, at, Vector2(24.0, 24.0) * _unit, (at - rock_center).normalized() + Vector2.UP)
	if not reduce_effects:
		_flash_glow(at)
	if text == "":
		return
	explosions += 1
	_squash_rock()
	_burst_particles(true)
	_spawn_floater(text, true)
	if not reduce_effects:
		_shake_force = THROW_SHAKE
		_shake()
		vibrations += 1
		platform.vibrate(VIBRATION_MS * 3)
	dynamite_exploded.emit(at)


## Destello de la explosión: un brillo suave (Particle Pack) que se abre y se apaga, sumando luz.
func _flash_glow(at: Vector2) -> void:
	var glow: TextureRect = TextureRect.new()
	glow.texture = GLOW_TEXTURE
	glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var additive: CanvasItemMaterial = CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow.material = additive
	glow.modulate = BLAST_COLOR
	glow.size = Vector2.ONE * BLAST_SIZE * _unit
	glow.position = at - glow.size * 0.5
	glow.pivot_offset = glow.size * 0.5
	glow.scale = Vector2(0.3, 0.3)
	_fx.add_child(glow)
	var tween: Tween = glow.create_tween().set_parallel(true)
	tween.tween_property(glow, "scale", Vector2.ONE, BLAST_TIME * 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(glow, "modulate:a", 0.0, BLAST_TIME).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(glow.queue_free)


func _process(delta: float) -> void:
	# Tiempo de juego (respeta Engine.time_scale: la pausa del legendario los frena y los tests los aceleran).
	_anim_time += delta
	_animate_troops(delta)
	var now: float = _anim_time
	_move_orbit_runes(now)
	for index: int in range(_picks.size()):
		if not miner_sprites[index].visible:
			continue
		# Fases repartidas con la razón áurea y períodos apenas distintos: nunca se sincronizan.
		var period: float = SWING_PERIOD * (1.0 + 0.08 * float(index % 3 - 1))
		var progress: float = fposmod(now / period + index * 0.618, 1.0)
		_picks[index].rotation = pick_angle(progress) * _pick_sides[index]


## Una runa de la órbita: un glifo de la hoja runes_<bioma>.png (cuarto index % 4) con un aura detrás.
func _make_orbit_rune(index: int) -> void:
	var rune: TextureRect = TextureRect.new()
	rune.name = "OrbitRune%d" % index
	var atlas: AtlasTexture = AtlasTexture.new()
	atlas.region = Rect2((index % 2) * 8, ((index / 2) % 2) * 8, 8, 8)
	rune.texture = atlas
	rune.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rune.stretch_mode = TextureRect.STRETCH_SCALE
	rune.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rune.visible = false
	rune.set_meta(PERSISTENT_META, true)
	var glow: TextureRect = TextureRect.new()
	glow.name = "Aura"
	glow.texture = GLOW_TEXTURE
	glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.show_behind_parent = true
	var additive: CanvasItemMaterial = CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow.material = additive
	rune.add_child(glow)
	_fx.add_child(rune)
	_orbit_runes.append(rune)
	_orbit_glows.append(glow)


## Muestra una runa por excavadora (hasta el tope), repartidas en la órbita y girando.
func _move_orbit_runes(now: float) -> void:
	var shown: int = mini(_excavator_count, _orbit_runes.size())
	var rock_rect: Rect2 = Rect2(_base_positions.get(_rock, _rock.position), _rock.size)
	var pixel: float = maxf(roundf(ORBIT_SCALE * _unit), 1.0)
	var rune_size: Vector2 = Vector2(8.0, 8.0) * pixel
	for index: int in range(_orbit_runes.size()):
		var rune: TextureRect = _orbit_runes[index]
		rune.visible = index < shown
		if not rune.visible:
			continue
		var angle: float = now * ORBIT_SPEED + index * TAU / shown
		var center: Vector2 = rock_rect.get_center() + Vector2(cos(angle), sin(angle)) * rock_rect.size * ORBIT_RADIUS
		center.y += sin(now * 3.0 + index) * ORBIT_BOB * _unit
		# adelante (abajo en la elipse) = entera; atrás (arriba) = más chica y apagada
		var front: float = (sin(angle) + 1.0) * 0.5
		rune.size = rune_size
		rune.pivot_offset = rune_size * 0.5
		rune.scale = Vector2.ONE * lerpf(ORBIT_BACK_SCALE, 1.0, front)
		rune.modulate.a = lerpf(ORBIT_BACK_ALPHA, 1.0, front)
		rune.position = (center - rune_size * 0.5).round()
		var glow: TextureRect = _orbit_glows[index]
		glow.size = rune_size * ORBIT_GLOW_SIZE
		glow.position = (rune_size - glow.size) * 0.5


## Ángulo del pico (radianes, positivo = hacia la roca) en el momento `progress` (0 a 1) de un golpe.
func pick_angle(progress: float) -> float:
	var p: float = clampf(progress, 0.0, 1.0)
	if p <= SWING_RAISE_END:
		return SWING_RAISED * smoothstep(0.0, 1.0, p / SWING_RAISE_END)
	if p <= SWING_STRIKE_END:
		var t: float = (p - SWING_RAISE_END) / (SWING_STRIKE_END - SWING_RAISE_END)
		return lerpf(SWING_RAISED, SWING_STRIKE, t * t)
	return lerpf(SWING_STRIKE, 0.0, smoothstep(0.0, 1.0, (p - SWING_STRIKE_END) / (1.0 - SWING_STRIKE_END)))


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout()


## Cambia el piso y la roca por los del bioma `id` (uno desconocido usa los de Tierra). Con `animate` (bajar a un
## bioma nuevo), el piso nuevo se funde sobre el viejo, la roca vieja explota y cae la nueva; si no, el cambio es
## inmediato (abrir el juego, volver a la superficie).
func show_biome(id: String, animate: bool = false) -> void:
	var known: String = id if BiomePalette.BY_ID.has(id) else DEFAULT_BIOME
	if known == biome_id:
		return
	var had_biome: bool = biome_id != ""
	if animate and had_biome and _rock != null:
		_start_biome_fade()
	else:
		_finish_biome_fade()
		_stop_rock_drop()
	biome_id = known
	backdrop_color = BiomePalette.of(known)["bg"]
	if _rock != null:
		_rock.texture = load(SPRITE_DIR + "rock_%s.png" % known) as Texture2D
	_backdrop_texture =load(SPRITE_DIR + "bg_%s.png" % known) as Texture2D
	var chips: Texture2D = load(SPRITE_DIR + "chips_%s.png" % known) as Texture2D
	for emitter: CPUParticles2D in _chip_emitters:
		emitter.texture = chips
	var runes: Texture2D = load(SPRITE_DIR + "runes_%s.png" % known) as Texture2D
	var rune_color: Color = BiomePalette.of(known)["rune"]
	for index: int in range(_orbit_runes.size()):
		(_orbit_runes[index].texture as AtlasTexture).atlas = runes
		_orbit_glows[index].modulate = Color(rune_color, ORBIT_GLOW_ALPHA)
	queue_redraw()


## Muestra `miners` mineros (hasta MINER_COUNT) y, si se compraron, el taladro, el gólem, el topo y el gusano.
## Lo que aparece después de la primera vez (una compra) crece desde los pies; la primera vez (abrir el
## juego con una partida guardada) se muestra quieto.
func set_crew(miners: int, has_drill: bool, has_golem: bool, has_mole: bool = false, has_worm: bool = false) -> void:
	for index: int in range(miner_sprites.size()):
		_show_member(miner_sprites[index], index < miners)
	_show_member(drill_sprite, has_drill)
	_show_member(golem_sprite, has_golem)
	_show_member(mole_sprite, has_mole)
	_show_member(worm_sprite, has_worm)
	_steam.emitting = has_drill
	_steam.visible = has_drill
	_crew_shown = true
	queue_redraw()


## El aspecto de cada uno según sus hitos: {id del generador: 0 a 3}. Mineros: 1 = casco con linterna, 2 = además
## pico de oro, 3 = casco dorado y pico de gema. Los demás cambian de figura.
func set_tiers(tiers: Dictionary) -> void:
	_tiers = tiers
	var miner_tier: int = _tier("miner")
	var helmet_file: String = "helmet_gold.png" if miner_tier >= 3 else "helmet_lamp.png"
	var pick_file: String = "pick_gem.png" if miner_tier >= 3 else ("pick_gold.png" if miner_tier >= 2 else "pick.png")
	for index: int in range(miner_sprites.size()):
		var helmet: TextureRect = miner_sprites[index].get_node("Helmet") as TextureRect
		helmet.visible = miner_tier >= 1
		if helmet.visible:
			helmet.texture = load(SPRITE_DIR + helmet_file) as Texture2D
		_picks[index].texture = load(SPRITE_DIR + pick_file) as Texture2D
	var drill_tier: int = _tier("steam_drill")
	drill_sprite.texture = load(SPRITE_DIR + ("drill.png" if drill_tier == 0 else "drill_%d.png" % drill_tier)) as Texture2D
	_animate_troops(0.0)


func _tier(id: String) -> int:
	return clampi(int(_tiers.get(id, 0)), 0, 3)


## El cuadro que toca de `cycle` ([segundos, cuadro]) en el momento `time`.
static func cycle_frame(cycle: Array, time: float) -> int:
	var total: float = 0.0
	for step: Array in cycle:
		total += step[0]
	var at: float = fposmod(time, total)
	for step: Array in cycle:
		if at < step[0]:
			return step[1]
		at -= step[0]
	return cycle.back()[1]


## El gólem golpea, el taladro tiembla y echa vapor, el topo entra y sale (cambiando de lugar) y el gusano muerde.
func _animate_troops(delta: float) -> void:
	if golem_sprite.visible:
		var frame: int = cycle_frame(GOLEM_CYCLE, _anim_time)
		var tier: int = _tier("stone_golem")
		_set_texture(golem_sprite, "golem.png" if tier == 0 and frame == 0 else "golem_%d_%d.png" % [tier, frame])
	if worm_sprite.visible:
		_set_texture(worm_sprite, "worm_%d_%d.png" % [_tier("abyss_worm"), cycle_frame(WORM_CYCLE, _anim_time)])
	if mole_sprite.visible:
		var length: float = 0.0
		for step: Array in MOLE_CYCLE:
			length += step[0]
		_mole_clock += delta
		if _mole_clock >= length:
			_mole_clock = fposmod(_mole_clock, length)
			_mole_spot = (_mole_spot + 1) % MOLE_SPOTS.size()
			_layout()
		var out: int = cycle_frame(MOLE_CYCLE, _mole_clock)
		_set_texture(mole_sprite, "mole_hole.png" if out == 0 else "mole_%d_%d.png" % [_tier("mole"), out])
	if drill_sprite.visible and _base_positions.has(drill_sprite):
		var shiver: Vector2 = Vector2.ZERO
		if not reduce_effects:
			shiver = Vector2(roundf(sin(_anim_time * 55.0) * DRILL_SHIVER * _unit), roundf(sin(_anim_time * 41.0) * DRILL_SHIVER * 0.5 * _unit))
		drill_sprite.position = _base_positions[drill_sprite] + shake_offset + shiver
		_steam.position = drill_sprite.position + drill_sprite.size * Vector2(0.72, 0.1)


func _set_texture(sprite: TextureRect, file_name: String) -> void:
	if not sprite.texture.resource_path.ends_with("/" + file_name):
		sprite.texture = load(SPRITE_DIR + file_name) as Texture2D


## Las nubes de vapor de la chimenea del taladro.
func _make_steam() -> void:
	_steam = CPUParticles2D.new()
	_steam.name = "Steam"
	_steam.texture = load(SPRITE_DIR + "steam.png") as Texture2D
	_steam.amount = STEAM_PUFFS
	_steam.lifetime = STEAM_LIFETIME
	_steam.local_coords = false
	_steam.direction = Vector2.UP
	_steam.spread = 18.0
	_steam.gravity = Vector2(0.0, -30.0)
	_steam.initial_velocity_min = 30.0
	_steam.initial_velocity_max = 60.0
	_steam.scale_amount_min = 1.5
	_steam.scale_amount_max = 3.0
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.85))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	_steam.color_ramp = fade
	_steam.emitting = false
	_steam.visible = false
	_fx.add_child(_steam)


func _show_member(sprite: TextureRect, show: bool) -> void:
	var appears: bool = show and not sprite.visible
	sprite.visible = show
	if appears and _crew_shown:
		Juice.pop_in(sprite, sprite.size * Vector2(0.5, 1.0))


## Las sombras que se dibujan: una elipse ancha y chata a los pies de la roca y de cada sprite que se ve.
## Cada una es {sprite, center, radius} en coordenadas de la mina.
func shadow_ellipses() -> Array[Dictionary]:
	var shadows: Array[Dictionary] = []
	if _rock == null:
		return shadows
	var casters: Array[TextureRect] = [_rock, drill_sprite, golem_sprite]
	casters.append_array(miner_sprites)
	casters.append_array(dynamiter_sprites)
	for sprite: TextureRect in casters:
		if not sprite.visible:
			continue
		var width_share: float = SHADOW_WIDTH
		if sprite == _rock:
			width_share = ROCK_SHADOW_WIDTH
		elif sprite == drill_sprite or sprite == golem_sprite:
			width_share = MACHINE_SHADOW_WIDTH
		var pixel: float = sprite.size.x / 16.0
		var radius_x: float = sprite.size.x * width_share
		shadows.append({
			"sprite": sprite,
			"center": Vector2(sprite.position.x + sprite.size.x * 0.5, sprite.position.y + sprite.size.y - pixel * 0.5),
			"radius": Vector2(radius_x, radius_x * SHADOW_FLATNESS),
		})
	return shadows


func _make_sprite(file_name: String, node_name: String) -> TextureRect:
	var sprite: TextureRect = TextureRect.new()
	sprite.name = node_name
	sprite.texture = load(SPRITE_DIR + file_name) as Texture2D
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.stretch_mode = TextureRect.STRETCH_SCALE
	sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE # los toques pasan a la roca
	sprite.visible = false
	add_child(sprite)
	return sprite


## Acomoda la roca, la cuadrilla y la zona de toque según el tamaño actual de la mina.
func _layout() -> void:
	if _rock == null or drill_sprite == null:
		return
	var unit: float = clampf(minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y), MIN_UNIT, MAX_UNIT)
	_unit = unit
	var center: Vector2 = Vector2(size.x * 0.5 + COMPOSITION_SHIFT * unit, size.y * ROCK_HEIGHT_SHARE)
	_place(_rock, center, Vector2.ZERO, ROCK_SCALE, unit)
	for index: int in range(miner_sprites.size()):
		_place(miner_sprites[index], center, MINER_SLOTS[index], MINER_SCALE, unit)
		_look_at_rock(miner_sprites[index], index)
	_place(drill_sprite, center, DRILL_SLOT, DRILL_SCALE, unit)
	_place(golem_sprite, center, GOLEM_SLOT, GOLEM_SCALE, unit)
	_place(mole_sprite, center, MOLE_SPOTS[_mole_spot], MOLE_SCALE, unit)
	_place(worm_sprite, center, WORM_SLOT, WORM_SCALE, unit, 24)
	for index: int in range(dynamiter_sprites.size()):
		_place(dynamiter_sprites[index], center, DYNAMITER_SLOTS[index], DYNAMITER_SCALE, unit)
	# La roca se aplasta contra el piso: el pivote va abajo al centro.
	_rock.pivot_offset = _rock.size * Vector2(0.5, 1.0)
	var margin: Vector2 = Vector2.ONE * TAP_MARGIN * unit
	_tap_button.position = _rock.position - margin
	_tap_button.size = _rock.size + margin * 2.0
	_base_positions.clear()
	for sprite: TextureRect in [_rock, drill_sprite, golem_sprite, mole_sprite, worm_sprite] + miner_sprites + dynamiter_sprites:
		_base_positions[sprite] = sprite.position
	_apply_shake()
	_sort_by_depth()
	queue_redraw()


## Pone `sprite` con su centro en `center + slot * unit`, a escala entera (cada píxel = N x N en pantalla).
func _place(sprite: TextureRect, center: Vector2, slot: Vector2, pixel_scale: int, unit: float, texels: int = 16) -> void:
	var pixel: int = maxi(roundi(pixel_scale * unit), 1)
	sprite.size = Vector2(texels * pixel, texels * pixel)
	sprite.position = (center + slot * unit - sprite.size * 0.5).round()


## El minero `index` mira hacia la roca: hacia abajo si está arriba de ella (y más lejos en vertical que en
## horizontal) y, si no, hacia el costado donde está la roca.
func _look_at_rock(sprite: TextureRect, index: int) -> void:
	var to_rock: Vector2 = _rock.get_rect().get_center() - sprite.get_rect().get_center()
	var gaze: String = GAZES[2] if (absf(to_rock.y) >= absf(to_rock.x) and to_rock.y > 0.0) else (GAZES[1] if to_rock.x > 0.0 else GAZES[0])
	sprite.texture = load(SPRITE_DIR + "miner_%d_%s.png" % [index + 1, gaze]) as Texture2D
	_hold_pick(index, -1.0 if gaze == GAZES[0] else 1.0)


## Le pone el pico en la mano al minero `index`, del lado de la roca (`side` 1 = a su derecha, -1 = a su
## izquierda: el dibujo se espeja). Gira desde donde lo agarra.
func _hold_pick(index: int, side: float) -> void:
	var miner: TextureRect = miner_sprites[index]
	var pick: TextureRect = _picks[index]
	(miner.get_node("Helmet") as TextureRect).size = miner.size
	_pick_sides[index] = side
	var pixel: float = maxf(roundf(PICK_SCALE * _unit), 1.0)
	pick.size = Vector2(16.0, 16.0) * pixel
	pick.flip_h = side < 0.0
	var grip: Vector2 = Vector2(16.0 - PICK_GRIP.x if side < 0.0 else PICK_GRIP.x, PICK_GRIP.y) * pixel
	var hand: Vector2 = Vector2(HAND.x if side > 0.0 else 1.0 - HAND.x, HAND.y) * miner.size
	pick.pivot_offset = grip
	pick.position = (hand - grip).round()


## Los de más abajo se dibujan delante: parece que hay profundidad. Se ordena por posición de hijo (los
## que vienen después se dibujan encima) y NO con z_index: un z_index alto pondría los sprites por encima
## del cartel modal y del panel de debug, que son hermanos posteriores de esta escena.
func _sort_by_depth() -> void:
	var sprites: Array[TextureRect] = [_rock, drill_sprite, golem_sprite, mole_sprite, worm_sprite]
	sprites.append_array(miner_sprites)
	sprites.append_array(dynamiter_sprites)
	# El gusano muerde la roca por delante: va justo después de ella aunque sus pies estén más arriba.
	var feet: Callable = func(sprite: TextureRect) -> float:
		return _rock.position.y + _rock.size.y + 1.0 if sprite == worm_sprite else sprite.position.y + sprite.size.y
	sprites.sort_custom(func(a: TextureRect, b: TextureRect) -> bool: return feet.call(a) < feet.call(b))
	for index: int in range(sprites.size()):
		move_child(sprites[index], index)


func _draw() -> void:
	# En un cambio de bioma, el piso nuevo se dibuja encima del viejo con opacidad biome_blend.
	if biome_blend < 1.0 and _old_backdrop_texture != null:
		_draw_floor(_old_backdrop_color, _old_backdrop_texture, 1.0)
		_draw_floor(backdrop_color, _backdrop_texture, biome_blend)
	else:
		_draw_floor(backdrop_color, _backdrop_texture, 1.0)
	# sombras a los pies de la roca y de la cuadrilla (se dibujan antes que los sprites: quedan debajo)
	for shadow: Dictionary in shadow_ellipses():
		var radius: Vector2 = shadow["radius"]
		draw_set_transform(shadow["center"], 0.0, Vector2(1.0, radius.y / radius.x))
		draw_circle(Vector2.ZERO, radius.x, SHADOW_COLOR)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## El piso: el color base y encima el mosaico del bioma, mezclado a BACKDROP_STRENGTH, todo con opacidad `alpha`.
## El piso también se sacude: el mosaico se corre con shake_offset (sobra una fila y una columna de cada lado
## para que no se vea el borde).
func _draw_floor(color: Color, texture: Texture2D, alpha: float) -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(color, color.a * alpha))
	if texture == null:
		return
	var tile: int = 16 * BACKDROP_SCALE
	var tint: Color = Color(1.0, 1.0, 1.0, BACKDROP_STRENGTH * alpha)
	for ty: int in range(-1, ceili(size.y / tile) + 1):
		for tx: int in range(-1, ceili(size.x / tile) + 1):
			draw_texture_rect(texture, Rect2(Vector2(tx * tile, ty * tile) + shake_offset, Vector2(tile, tile)), false, tint)
