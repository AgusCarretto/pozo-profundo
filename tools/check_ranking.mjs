// Comprueba contra tu proyecto de Supabase el ranking (docs/supabase/ranking.sql): que las funciones existen, que la
// tabla NO se puede leer ni escribir directo, que la clave protege la fila y que el nombre se cambia una sola vez.
// Tarda ~25 s (respeta el límite de un envío cada 10 s).
// Usa la URL y la key de data/online.json. Sin dependencias.
//
//   node tools/check_ranking.mjs
//
// Juega en el canal "test" (el de la build de prueba): deja una o dos filas "Prueba ..." ahí, nunca en "live".
import { readFile } from "node:fs/promises";
import { randomUUID, randomBytes } from "node:crypto";

const config = JSON.parse((await readFile(new URL("../data/online.json", import.meta.url), "utf8")).replace(/^\uFEFF/, ""));
const base = String(config.supabase_url ?? "").trim().replace(/\/+$/, "");
const key = String(config.supabase_key ?? "").trim();
if (!base || !key) {
  console.error("Falta supabase_url o supabase_key en data/online.json.");
  process.exit(1);
}
const headers = { apikey: key, "Content-Type": "application/json" };
if (key.startsWith("eyJ")) headers.Authorization = `Bearer ${key}`;
let failed = 0;

function report(label, ok, detail = "") {
  if (!ok) failed++;
  console.log(`${ok ? "ok   " : "MAL  "} ${label}${detail ? ` (${detail})` : ""}`);
}

async function rpc(name, body) {
  const response = await fetch(`${base}/rest/v1/rpc/${name}`, { method: "POST", headers, body: JSON.stringify(body) });
  const text = await response.text();
  let json = null;
  try { json = JSON.parse(text); } catch { /* no es JSON */ }
  return { status: response.status, json, text };
}

function mondayMontevideo() {
  const now = new Date(Date.now() - 3 * 3600 * 1000); // UTC-3
  const back = (now.getUTCDay() + 6) % 7;
  return new Date(now.getTime() - back * 86400 * 1000).toISOString().slice(0, 10);
}

const player = randomUUID();
const secret = randomBytes(32).toString("hex");
const week = mondayMontevideo();
const score = { p_player: player, p_secret: secret, p_name: `Prueba ${player.slice(0, 4)}`, p_channel: "test", p_depth: 312.5,
  p_week_start: week, p_week_depth: 312.5, p_relics: 4, p_achievements: 10, p_version: "prueba" };

const first = await rpc("submit_score", score);
report("submit_score existe y guarda", first.status === 200 && first.json?.legend_points === 312 + 40 + 200,
  `HTTP ${first.status}, ${first.text.slice(0, 160)}`);
report("devuelve el puesto de la semana", first.json?.rank_week >= 1, `rank_week ${first.json?.rank_week}`);

const thief = await rpc("submit_score", { ...score, p_secret: randomBytes(32).toString("hex"), p_relics: 999 });
report("con otra clave no se puede tocar la fila", thief.status >= 400, `HTTP ${thief.status}`);

const badName = await rpc("submit_score", { ...score, p_player: randomUUID(), p_name: "<script>" });
report("un nombre raro se rechaza", badName.status >= 400, `HTTP ${badName.status}`);

const top = await rpc("leaderboard_top", { p_board: "legend", p_channel: "test", p_player: player, p_limit: 10 });
report("leaderboard_top devuelve la tabla y tu puesto", top.status === 200 && Array.isArray(top.json?.top) && top.json?.me?.rank >= 1,
  `HTTP ${top.status}, ${top.text.slice(0, 160)}`);
const week_top = await rpc("leaderboard_top", { p_board: "week", p_channel: "test", p_player: player, p_limit: 10 });
report("la tabla semanal también", week_top.status === 200 && week_top.json?.me?.value >= 312, `HTTP ${week_top.status}`);

// El nombre se cambia una sola vez (el servidor ignora el segundo cambio). Cada envío espera el límite de 10 s.
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
async function myName() {
  const board = await rpc("leaderboard_top", { p_board: "legend", p_channel: "test", p_player: player, p_limit: 1 });
  return board.json?.me?.name;
}
await wait(11000);
await rpc("submit_score", { ...score, p_name: "Prueba Nombre" });
report("el primer cambio de nombre se guarda", (await myName()) === "Prueba Nombre");
await wait(11000);
await rpc("submit_score", { ...score, p_name: "Prueba Otro" });
report("el segundo cambio de nombre se ignora", (await myName()) === "Prueba Nombre");

const read = await fetch(`${base}/rest/v1/leaderboard?select=*&limit=1`, { headers });
report("leer la tabla directo está prohibido", [401, 403, 404].includes(read.status), `HTTP ${read.status}`);
const write = await fetch(`${base}/rest/v1/leaderboard`, { method: "POST", headers, body: JSON.stringify({ player_id: randomUUID(), secret_hash: "x", name: "Trampa" }) });
report("escribir la tabla directo está prohibido", [401, 403, 404].includes(write.status), `HTTP ${write.status}`);

console.log(failed === 0 ? "El ranking está bien configurado." : `${failed} comprobación(es) fallaron: revisá docs/supabase/ranking.sql.`);
process.exitCode = failed === 0 ? 0 : 1;
