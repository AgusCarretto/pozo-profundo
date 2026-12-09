# v0.8 — Ranking, Puntos de Leyenda, misiones diarias (decisiones)

Trabajo del 2026-12-09, rama `v08-ranking`. Agus pidió avanzar solo y dejar anotado lo importante. Todo esto se puede
cambiar; acá está el porqué de cada elección.

## Ranking sin cuentas

- **Sin login ni mail.** Cada partida genera un id (UUID) y una clave al azar de 64 hex (`core/leaderboard.gd`) que se
  guardan con la partida. El servidor guarda solo el hash de la clave: sin ella nadie escribe en la fila de otro.
  - No se usó la auth anónima de Supabase: pide activarla en el panel, renovar tokens y, en iPhone, su token se borra
    igual que la partida. La clave propia hace lo mismo con menos piezas.
  - **El código de respaldo (Opciones » Guardar copia) lleva también la identidad del ranking**: quien restaura su
    partida en otro aparato sigue siendo el mismo jugador. Es la base para el guardado en la nube (v0.8b).
  - Contra: en itch.io en iPhone (almacenamiento efímero) cada vez que se borra aparece un "Minero 1234" nuevo.
- **Nombre por defecto** "Minero 1234" (dígitos del id): todos aparecen en el ranking desde el primer minuto, sin
  tener que escribir nada. Cambiarlo da un logro ("Con nombre propio"). Nombres: 3 a 16, letras/números/espacio/. _ -,
  y una lista corta de palabrotas (en el juego y en el servidor).
- **El nombre se cambia una sola vez** (v0.8.1, pedido del autor): el ranking se lee mejor si la gente no cambia de
  nombre cada día. El juego avisa "¡El primer cambio de nombre es gratis!" y después oculta el botón; el servidor
  cuenta los cambios (`name_changes`) e ignora un segundo cambio aunque llegue. Las filas de antes de 0.8.1 arrancan
  en 0: quien ya se había puesto nombre en 0.8.0 no ve el botón (el juego lo sabe), pero el servidor le aceptaría uno
  más. "Gratis" deja lugar a cambios pagos más adelante (por ejemplo, con monedas del juego). Después vienen los
  **títulos**: un rótulo secundario al lado del nombre (pendiente, no en esta versión).
- **Dos tablas**:
  - *Esta semana*: la bajada más profunda desde el lunes (hora de Montevideo). Se reinicia sola, así un jugador nuevo
    puede pelear arriba. Es la que engancha a volver.
  - *Leyenda*: Puntos de Leyenda (para siempre).
- **Canales**: los builds de debug (la build de prueba `/test/`, el editor) juegan en `test`; el publicado en `live`.
  La prueba no ensucia el ranking de verdad.
- **Contra trampas** (el juego es web y la key es pública): en el servidor, topes absolutos, lo que sube de un envío a
  otro se recorta a lo que se puede jugar en ese tiempo, nada baja y no más de un envío cada 10 s. Para un grupo de
  amigos alcanza; un anti-trampas perfecto en web no existe. Si aparece alguien con números absurdos: borrar su fila
  en Supabase.
- **Cuándo manda**: al abrir (a los 4 s), cada 3 min si algo cambió, al volver a la superficie, al reclamar una misión
  y al abrir el ranking.
- SQL: `docs/supabase/ranking.sql` (ya aplicado en el proyecto real el 2026-12-09). Comprobación:
  `node tools/check_ranking.mjs` (deja filas "Prueba ..." en el canal de prueba).

## Puntos de Leyenda

`metros récord × 1 + reliquias ganadas × 10 + logros × 20` (sección `legend` de `data/balance.json`; el SQL usa los
mismos pesos y `tests/missions_test.gd` verifica que coincidan).

- Nunca se gastan ni bajan. Premian las tres cosas que ya hace el jugador: bajar hondo, volver muchas veces, cazar logros.
- La profundidad pesa al principio (un jugador nuevo con 300 m ya tiene ~400 puntos); con el tiempo pesan más las
  reliquias. Los logros tienen techo (92 × 20 = 1.840).
- **Rangos** (solo título, se ve en el ranking): Aprendiz 0 · Picador 400 · Minero 800 · Capataz 1.400 · Maestro de
  vetas 2.200 · Señor del Abismo 3.500 · Leyenda 5.500.
- Por ahora no dan nada jugable: son estatus. Idea para después: un marco o color de nombre por rango.

## Misiones diarias

- **3 por día, las mismas para todos** (se eligen con el número del día como semilla): da tema de charla ("¿hiciste la
  de hoy?"). Las que piden algo que un jugador nuevo no puede (volver a la superficie, el árbol, la dinamita) llevan
  `requires` y a ese jugador le toca la siguiente de la lista.
- Miran los **mismos contadores que los logros** y cuentan lo que subió desde que empezó el día (hora del aparato).
- **Premio: 4 fragmentos cada una + 8 de bonus por las tres = 20 = una reliquia por día.** Es poco frente a lo que da
  una bajada (no rompe la curva del árbol), pero es un motivo diario para entrar.
- Se **reclaman** con un botón (verde) en vez de cobrarse solas: lleva a abrir Desafíos, donde está el ranking.
- **Racha**: días seguidos completando las tres; logros a 3, 7 y 30 días.
- Datos: `data/misiones.json` (11 misiones). Para ajustar dificultad, cambiar `target`.

## Interfaz

- **Botón de medalla a la derecha de la barra de profundidad** (no en la columna del costado: a 720×1280 no entra un
  quinto botón de 96 px). Le quita ~12 px de alto a la mina; los tests de layout siguen pasando.
- Aviso dorado en el botón con cuántas misiones hay para reclamar, y un cartel en la mina ("¡Misión cumplida!") al
  cumplir una.
- **Desafíos** (`game/challenges_view.gd`, pantalla completa): arriba rango y Puntos de Leyenda con su desglose; dos
  pestañas, Misiones y Ranking. Tu fila del ranking va en dorado.
- En la web el nombre se escribe en un cuadro HTML (como el código de respaldo); fuera de la web, en un campo de Godot.
- Debug: "Cumplir misiones" y "Día siguiente" en la pestaña Logros del panel DBG.

## Logros nuevos (22, total 92; categoría nueva "Leyenda")

Núcleo (600 m), misiones (1/15/60/250), racha (3/7/30), Puntos de Leyenda (500/1.500/3.000/6.000), nombre propio,
horas de juego (1/10/50), trabajadores contratados (1.000/10.000), pico (8/10/12), dinamita al 10.
Dan 197 fragmentos más (~10 reliquias en total a lo largo de mucho juego). Quien ya juega hace mucho puede recibir
varios juntos al actualizar: festejo grande, está bien.

## Zoom del árbol

Pellizco, rueda del mouse y botones + y − (pasos 0,5 a 1,67 que dejan el pixel art parejo); "Centrar" y abrir vuelven a
1. Lo pedían los testers.

## Lo que quedó para después

- **v0.8b guardado en la nube**: la identidad del ranking ya existe; falta guardar la partida en Supabase bajo ese id y
  una forma de recuperarla en otro aparato (el código de respaldo ya sirve de "llave").
- Probar en celulares reales: el cuadro HTML del nombre en iPhone, el botón nuevo del HUD a 360×640.
- Revisar la dificultad de las misiones con datos reales (por ejemplo, "Contratá 100 trabajadores" el primer día).
- Ranking por amigos o "cerca tuyo" (los 5 de arriba y de abajo) cuando haya más jugadores.
- Supabase puede marcar en su Security Advisor las funciones chicas (`legend_points`, etc.) por no fijar
  `search_path`; no es un problema (no leen tablas), pero se puede agregar.
