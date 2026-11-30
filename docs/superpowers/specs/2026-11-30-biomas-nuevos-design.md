# Biomas nuevos, roca que explota, AFK más bajo y pico/dinamita más notorios (v0.7.4 o v0.8)

Estado: ideas acordadas el 2026-11-30, pendientes de hacer en otra sesión. Lo marcado **(abierto)** se confirma con Agus antes de construir.

## Por qué
Los testers piden más mapas: pasando los 400 m todo es Abismo, y la partida llega a ~580–635 m. Además el AFK sigue pagando demasiado, y mejorar el pico o la dinamita casi no se nota.

## 1. Dos biomas nuevos (opción B, acordada)
- A los **500 m** y a los **600 m** (`meters_each` sigue en 100). **(abierto)** Los nombres y la temática. Propuestas: "Ruinas" y "Núcleo".
- **Son solo visuales y de música.** El multiplicador de bioma se queda en el del Abismo (`1.5^4`), así no se toca el balance aprobado, la meta del árbol, `tree_parity_test` ni el simulador. Hace falta un tope en `EconomyMath.biome_multiplier`, por ejemplo `mult_max_index: 4` en `balance.json`.
- Opción A descartada por ahora: que los biomas nuevos también multipliquen el oro pediría recalibrar la meta (`tools/tree_sim/calibrate.mjs`) y volver a simular todo.
- Lo que necesita cada bioma: una entrada en `balance.json`, sus colores en `game/biome_palette.gd` (`BY_ID` + `IDS`), y su piso, roca, astillas y runas en `tools/generate_sprites.gd`, que después hay que reimportar. También música en `data/sounds.json`: puede repetir un tema que ya tenemos o ser uno nuevo CC0 registrado en CREDITS.md. Lo exigen `tests/assets_test.gd` y `tests/sounds_test.gd`.
- Revisar los textos que dicen "Abismo" o "más allá de 400 m": los logros de 500 y 550 m (`data/logros.json`, **sin cambiar los `id`**), el CLAUDE.md, `docs/arbol-reliquias.md` y `achievement_book.gd`. También el Gusano ("solo se llega bajando más allá de ~330 m").

## 2. La roca explota al cambiar de bioma
- Al bajar a un bioma más profundo, la roca vieja **explota** con astillas del bioma viejo, destello, sacudida fuerte y sonido, y aparece la roca nueva con el bioma nuevo. Ahora, en cambio, se funden (`show_biome(id, true)`, `biome_blend`, `OldRock`). **Acordado: la roca nueva cae desde arriba.** Al tocar el piso se aplasta (el mismo squash del golpe, más fuerte), levanta polvo con astillas del bioma nuevo, la mina se sacude un poco y suena un golpe seco. Rebota una sola vez, chico, para que se sienta pesada y no como el cofre. Entre la explosión y la caída hay una pausa corta (~0,3 s) con la mina vacía.
- El piso puede seguir fundiéndose. El cartel "Bioma X · ×1.50 de oro" y la música quedan como están. En los biomas nuevos el cartel no debería prometer un ×1.5 más.
- Con "reducir efectos": sin destello ni sacudida, y la mitad de las partículas.
- Al abrir el juego o al volver a la superficie: el cambio sigue siendo inmediato y sin explosión.
- Hay que actualizar `tests/transitions_test.gd` (es un test lento).

## 3. AFK más bajo (acordado)
- `offline.efficiency`: 0.05 → **0.03**.
- Estrella `t_vigilia`: 7/9/12% → **4/5/7%**, en `data/arbol.json` **y** en `tools/tree_sim/arbol_v3.json`. Cambiar también la descripción.
- Hay que actualizar el CLAUDE.md (sección offline) y los tests que miren 0.05. El AFK no entra en la meta del árbol, pero conviene correr la simulación de la campaña para confirmar.

## 4. Que mejorar el pico se note (abierto: cuánto)
- **La dinamita no se toca**: según Agus, ya pega bastante.
- Hoy el pico es `golpe = 2^nivel * mult + 6% del oro/s` y cuesta `150 * 12^nivel`.
- El problema: pasada la primera parte de la partida, el golpe lo domina el 6% del oro/s, así que subir el pico casi no cambia el número.
- Propuesta a confirmar: que el porcentaje suba por nivel (por ejemplo `6% + 3% por nivel`), así cada nivel suma de verdad. Que se vea en la tarjeta ("golpe 1.2K → 2.4K").
- Esto **sí toca el balance**: hay que simular con `tools/simulate_economy.gd` y con el árbol. Hoy la primera bajada tarda ~29 min.
