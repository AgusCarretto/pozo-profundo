-- Pozo Profundo · ranking (v0.8).
-- Pegalo entero en Supabase > SQL Editor y ejecutalo. Se puede correr de nuevo sin romper nada (no borra filas).
--
-- Desde el juego (rol anon) NO se puede leer ni escribir la tabla: solo llamar a dos funciones.
--   submit_score    guarda los números de un jugador (con su clave) y devuelve sus puestos.
--   leaderboard_top devuelve los primeros de una tabla y el puesto de quien pregunta.
-- Cada jugador tiene un id y una clave al azar que genera el juego (core/leaderboard.gd); acá solo queda el hash de la
-- clave. No se guarda nada personal: el nombre lo elige el jugador (o queda "Minero 1234").
--
-- Puntos de Leyenda = metros récord × 1 + reliquias × 10 + logros × 20. Son los mismos pesos que la sección `legend`
-- de data/balance.json: si se cambian allá, cambiarlos acá (función legend_points) y volver a correr esto.
-- La semana va de lunes a domingo en hora de Montevideo.
--
-- Contra trampas (el juego es web y la key es pública: alguien puede mandar números inventados):
--   * topes absolutos (profundidad, reliquias, logros) y nombres con letras, números y . _ - (3 a 16) sin palabrotas;
--   * lo que sube de una vez a otra no puede pasar de lo que se puede jugar en ese tiempo (se recorta);
--   * no más de un envío cada 10 s por jugador;
--   * el nombre se elige una sola vez: pasado "Minero 1234" » el elegido, otro cambio se ignora (v0.8.1).
-- Los canales separan el juego publicado ("live") de la build de prueba ("test").

create table if not exists public.leaderboard (
	player_id uuid primary key,
	secret_hash text not null,
	name text not null,
	channel text not null default 'live',
	record_depth real not null default 0,
	relics integer not null default 0,
	achievements integer not null default 0,
	legend_points integer not null default 0,
	week_start date not null default '2000-01-03',
	week_depth real not null default 0,
	app_version text not null default '',
	created_at timestamptz not null default now(),
	updated_at timestamptz not null default now(),
	constraint leaderboard_channel check (channel in ('live', 'test')),
	constraint leaderboard_name check (char_length(name) between 3 and 16)
);

-- v0.8.1: cuántas veces cambió el nombre (se permite una).
alter table public.leaderboard add column if not exists name_changes smallint not null default 0;

create index if not exists leaderboard_legend on public.leaderboard (channel, legend_points desc, updated_at);
create index if not exists leaderboard_week on public.leaderboard (channel, week_start, week_depth desc, updated_at);

alter table public.leaderboard enable row level security;
revoke all on table public.leaderboard from anon, authenticated, public;

-- Los pesos de los Puntos de Leyenda (los mismos que data/balance.json > legend).
create or replace function public.legend_points(p_depth real, p_relics integer, p_achievements integer)
returns integer
language sql immutable
as $$
	select (floor(greatest(p_depth, 0)) * 1 + greatest(p_relics, 0) * 10 + greatest(p_achievements, 0) * 20)::integer;
$$;

create or replace function public.leaderboard_week_start()
returns date
language sql stable
as $$
	select date_trunc('week', now() at time zone 'America/Montevideo')::date;
$$;

create or replace function public.leaderboard_name_ok(p_name text)
returns boolean
language sql immutable
as $$
	select char_length(p_name) between 3 and 16
		and p_name ~ '^[A-Za-z0-9ÁÉÍÓÚÜÑáéíóúüñ][A-Za-z0-9ÁÉÍÓÚÜÑáéíóúüñ ._-]*$'
		and regexp_replace(lower(p_name), '[ ._-]', '', 'g') !~ '(puta|puto|pija|concha|verga|nazi|hitler|forro|mierda|culo)';
$$;

create or replace function public.submit_score(
	p_player uuid,
	p_secret text,
	p_name text,
	p_channel text,
	p_depth real,
	p_week_start text,
	p_week_depth real,
	p_relics integer,
	p_achievements integer,
	p_version text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
	v_hash text;
	v_row public.leaderboard;
	v_week date := public.leaderboard_week_start();
	v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
	v_hours real;
	v_depth real;
	v_relics integer;
	v_achievements integer;
	v_week_depth real;
	v_points integer;
	v_changes smallint;
begin
	if p_player is null or coalesce(p_secret, '') !~ '^[0-9a-f]{64}$' or p_channel not in ('live', 'test') then
		raise exception 'datos inválidos';
	end if;
	if not public.leaderboard_name_ok(v_name) then
		raise exception 'nombre inválido';
	end if;
	v_hash := encode(sha256(convert_to(p_secret, 'UTF8')), 'hex');

	-- Topes absolutos.
	v_depth := least(greatest(coalesce(p_depth, 0), 0), 2000);
	v_relics := least(greatest(coalesce(p_relics, 0), 0), 5000);
	v_achievements := least(greatest(coalesce(p_achievements, 0), 0), 300);
	v_week_depth := least(greatest(coalesce(p_week_depth, 0), 0), v_depth);
	if p_week_start is distinct from v_week::text then
		v_week_depth := 0;
	end if;

	select * into v_row from public.leaderboard where player_id = p_player for update;
	if found then
		if v_row.secret_hash <> v_hash then
			raise exception 'clave incorrecta';
		end if;
		if v_row.updated_at > now() - interval '10 seconds' then
			v_points := v_row.legend_points;
		else
			-- Lo que puede subir desde la última vez (generoso: horas de juego o de ausencia).
			v_hours := greatest(extract(epoch from (now() - v_row.updated_at)) / 3600.0, 0);
			v_depth := least(v_depth, v_row.record_depth + 150 + 300 * v_hours);
			v_relics := least(v_relics, v_row.relics + 60 + 120 * v_hours::integer);
			v_achievements := least(v_achievements, v_row.achievements + 40 + 20 * v_hours::integer);
			-- Nunca bajan (borrar la partida no te saca del ranking).
			v_depth := greatest(v_depth, v_row.record_depth);
			v_relics := greatest(v_relics, v_row.relics);
			v_achievements := greatest(v_achievements, v_row.achievements);
			if v_row.week_start = v_week then
				v_week_depth := greatest(least(v_week_depth, v_depth), v_row.week_depth);
			end if;
			v_points := public.legend_points(v_depth, v_relics, v_achievements);
			-- Un solo cambio de nombre: después se queda el que eligió.
			v_changes := v_row.name_changes;
			if v_name <> v_row.name then
				if v_row.name_changes >= 1 then
					v_name := v_row.name;
				else
					v_changes := v_row.name_changes + 1;
				end if;
			end if;
			update public.leaderboard set
				name = v_name, name_changes = v_changes, record_depth = v_depth, relics = v_relics, achievements = v_achievements,
				legend_points = v_points, week_start = v_week, week_depth = v_week_depth,
				app_version = left(coalesce(p_version, ''), 20), updated_at = now()
			where player_id = p_player;
		end if;
	else
		-- Primera vez: se aceptan partidas que ya venían jugando, con los topes de arriba.
		v_points := public.legend_points(v_depth, v_relics, v_achievements);
		insert into public.leaderboard (player_id, secret_hash, name, channel, record_depth, relics, achievements,
			legend_points, week_start, week_depth, app_version)
		values (p_player, v_hash, v_name, p_channel, v_depth, v_relics, v_achievements, v_points, v_week, v_week_depth,
			left(coalesce(p_version, ''), 20));
	end if;

	select * into v_row from public.leaderboard where player_id = p_player;
	return jsonb_build_object(
		'legend_points', v_row.legend_points,
		'week_depth', case when v_row.week_start = v_week then v_row.week_depth else 0 end,
		'rank_legend', (select count(*) + 1 from public.leaderboard l
			where l.channel = v_row.channel and l.legend_points > v_row.legend_points),
		'rank_week', case when v_row.week_start = v_week and v_row.week_depth > 0 then
			(select count(*) + 1 from public.leaderboard l
				where l.channel = v_row.channel and l.week_start = v_week and l.week_depth > v_row.week_depth)
			else null end,
		'players', (select count(*) from public.leaderboard l where l.channel = v_row.channel)
	);
end;
$$;

create or replace function public.leaderboard_top(p_board text, p_channel text, p_player uuid, p_limit integer default 50)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
stable
as $$
declare
	v_week date := public.leaderboard_week_start();
	v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
	v_top jsonb;
	v_me jsonb;
	v_total integer;
begin
	if p_board not in ('week', 'legend') or p_channel not in ('live', 'test') then
		raise exception 'tabla inválida';
	end if;
	with ranked as (
		select l.player_id, l.name, l.legend_points, l.week_depth, l.record_depth,
			case when p_board = 'week' then l.week_depth::double precision else l.legend_points::double precision end as value,
			rank() over (order by case when p_board = 'week' then l.week_depth::double precision else l.legend_points::double precision end desc) as position,
			row_number() over (order by case when p_board = 'week' then l.week_depth::double precision else l.legend_points::double precision end desc, l.updated_at) as line
		from public.leaderboard l
		where l.channel = p_channel
			and (p_board = 'legend' or (l.week_start = v_week and l.week_depth > 0))
	)
	select
		coalesce((select jsonb_agg(jsonb_build_object('rank', r.position, 'name', r.name, 'value', r.value,
			'legend_points', r.legend_points, 'me', r.player_id = p_player) order by r.line)
			from ranked r where r.line <= v_limit), '[]'::jsonb),
		(select jsonb_build_object('rank', r.position, 'name', r.name, 'value', r.value, 'legend_points', r.legend_points, 'me', true)
			from ranked r where r.player_id = p_player),
		(select count(*) from ranked)
	into v_top, v_me, v_total;
	return jsonb_build_object('board', p_board, 'week_start', v_week, 'top', v_top, 'me', v_me, 'total', v_total);
end;
$$;

revoke all on function public.submit_score(uuid, text, text, text, real, text, real, integer, integer, text) from public;
revoke all on function public.leaderboard_top(text, text, uuid, integer) from public;
grant execute on function public.submit_score(uuid, text, text, text, real, text, real, integer, integer, text) to anon, authenticated;
grant execute on function public.leaderboard_top(text, text, uuid, integer) to anon, authenticated;
