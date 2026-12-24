// Full-season simulation: the computer-run airlines plus simulated players with different strategies.
// Used to tune Stage 2c. Usage: node season.mjs ../../supabase/migrations [--days 2366] [--scale auto] [--seed snapshot.tgz]
// Players act once a game week through the public action functions, like a person checking the app.
// --region usa runs the season in a region (0037); --bots off without computer-run airlines. --params '{"key": value}' sets game values; --wparams the world's own. --selling off runs the daily fares of section 4 instead of selling 26 weeks ahead. --pilots off runs without pilots (the flat pilot cost per aircraft); --places N overrides places (default: one per player).
import { PGlite } from '@electric-sql/pglite';
import fs from 'fs';

const dir = process.argv[2];
const arg = (k, d) => { const i = process.argv.indexOf(k); return i > 0 ? process.argv[i + 1] : d; };
const DAYS = +arg('--days', 2366);
const SNAP = arg('--seed', null);   // optional snapshot of migrations 0001-0006, to skip the 25 s market build

// strategy: aircraft type and cabin, how aircraft are acquired, fare band, which routes
const STRATS = {
  lcc_trunk:  { type: 'A20N', lay: [0, null, 28], src: 'pool', lo: 0.90, hi: 1.20, start: 0.95, pick: 'trunk', bases: ['DEL', 'BLR'] , rm: 'fill' , net: true },
  niche:      { type: 'A20N', lay: [0, null, 29], src: 'pool', lo: 0.95, hi: 1.80, start: 1.10, pick: 'niche', bases: ['PNQ', 'JAI'] , rm: 'balanced' },
  full_svc:   { type: 'A20N', lay: [3, 38, 30],   src: 'pool', lo: 1.00, hi: 1.50, start: 1.10, pick: 'trunk', bases: ['BOM', 'HYD'], mkt: 40 , rm: 'top' , net: true },
  regional:   { type: 'AT76', lay: [0, null, 28], src: 'pool', lo: 0.95, hi: 1.80, start: 1.10, pick: 'niche', maxkm: 700, bases: ['HYD', 'CCU'] , rm: 'balanced' },
  gulf:       { type: 'A21N', lay: [0, null, 28], src: 'pool', lo: 0.95, hi: 1.50, start: 1.00, pick: 'intl', maxkm: 3500, bases: ['COK', 'HYD'] , rm: 'follow' , net: true },
  long_haul:  { type: 'A359', lay: [9, null, 31], src: 'pool', lo: 1.00, hi: 1.60, start: 1.10, pick: 'intl', minkm: 3500, bases: ['DEL', 'BOM'] , rm: 'balanced' , net: true },
  order_loan: { type: 'A20N', lay: [0, null, 29], src: 'loan', lo: 0.95, hi: 1.80, start: 1.10, pick: 'niche', bases: ['AMD', 'CCU'] , rm: 'balanced' },
  order_cash: { type: 'A20N', lay: [0, null, 29], src: 'cash', lo: 0.95, hi: 1.80, start: 1.10, pick: 'niche', bases: ['MAA', 'GOI'] , rm: 'balanced' },
  wet_only:   { type: 'A20N', lay: [0, null, 29], src: 'wet',  lo: 0.95, hi: 1.80, start: 1.10, pick: 'niche', bases: ['IDR', 'NAG'] , rm: 'fill' },
};
// --allrm <way>: every simulated player sells that way (balanced | follow | fill | top); with --follow-gap x the way
// Follow the market prices at the cheapest rival's fare times (1 + x). Together they measure rule B, the answer to a rival.
if (arg('--allrm', '')) for (const s of Object.values(STRATS)) s.rm = arg('--allrm');
const players = Object.entries(STRATS).flatMap(([k, s]) => s.bases.map((b, i) => ({ strat: k, s, base: b, name: `${k} ${i + 1}` })));
let SCALE = arg('--scale', 'auto') === 'auto' ? players.length / 50 : +arg('--scale');

let db;
if (SNAP) db = new PGlite({ loadDataDir: new Blob([fs.readFileSync(SNAP)]) });
else {
  db = new PGlite();
  await db.exec(`create role anon; create role authenticated; create role service_role; create role studio_reader; create schema auth;
    create table auth.users (id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid $$;`);
}
for (const f of fs.readdirSync(dir).filter((x) => x.endsWith('.sql')).sort()) {
  if (SNAP && f < '0007') continue;
  await db.exec(fs.readFileSync(`${dir}/${f}`, 'utf8'));
}
const q = async (s, p) => (await db.query(s, p)).rows;
const one = async (s, p) => Object.values((await db.query(s, p)).rows[0] ?? {})[0];
const tryq = async (s) => { try { return await q(s); } catch (e) { return null; } };

for (const [k, v] of Object.entries(JSON.parse(arg('--params', '{}')))) await q(`update public.game_params set num = $1 where key = $2`, [v, k]);
// --rseed 0.42: the database's random numbers start from a fixed seed, so a run can be repeated exactly (the refactor's
// before/after test); --fingerprint prints one hash of every flight week's bookings and takings and every airline-day's
// figures, then stops
// --rm v1 runs the first RM engine (0052 kept it for the older checks): one fare per flight week, 26 weeks on sale
if (arg('--rm', 'v2') === 'v1') {
  await q(`update public.worlds set rm = 'v1'`);
  await q(`alter table public.worlds alter column rm set default 'v1'`);
  await q(`update public.game_params set num = 26 where key = 'sale_weeks'`);
}
if (arg('--follow-gap', null) !== null) await q(`update public.rm_strategies set follow_gap = $1 where key = 'follow'`, [+arg('--follow-gap')]);
const RSEED = arg('--rseed', null);
if (RSEED !== null) {
  await q(`select setseed($1)`, [Number(RSEED)]);
  // new rows' ids come from a counter instead of gen_random_uuid(): some choices go in id order
  await db.exec(`create sequence if not exists public._fp_ids;
    create or replace function public._fp_uuid() returns uuid language sql as $$ select lpad(to_hex(nextval('public._fp_ids')), 32, '0')::uuid $$;`);
  for (const c of await q(`select table_schema s, table_name t, column_name c from information_schema.columns
      where column_default like 'gen_random_uuid()%' and table_schema in ('public', 'game')`))
    await db.exec(`alter table ${c.s}.${c.t} alter column ${c.c} set default public._fp_uuid()`);
  // World 1 again with a fixed id: the engine's swings per market and week hash the world's id
  await db.exec(`update public.worlds set name = 'World 1 (old)' where name = 'World 1';
    insert into public.worlds select (jsonb_populate_record(null::public.worlds, to_jsonb(w)
      || jsonb_build_object('id', '00000000-0000-0000-0000-00000000f001', 'name', 'World 1'))).* from public.worlds w where w.name = 'World 1 (old)';
    insert into public.world_secrets (world_id, invite_code) select '00000000-0000-0000-0000-00000000f001', 'fp' || invite_code
      from public.world_secrets x join public.worlds w on w.id = x.world_id where w.name = 'World 1 (old)';
    insert into public.world_params (world_id, key, num) select '00000000-0000-0000-0000-00000000f001', p.key, p.num
      from public.world_params p join public.worlds w on w.id = p.world_id where w.name = 'World 1 (old)';
    delete from public.worlds where name = 'World 1 (old)';`);
}
const W = await one(`select id from public.worlds where name = 'World 1'`);
const code = await one(`select invite_code from public.world_secrets where world_id = $1`, [W]);
const PLACES = +arg('--places', players.length);
await q(`update public.worlds set demand_scale = $1, max_airlines = $3, pilots = $4, prelaunch_weeks = 0, selling = $5 where id = $2`, [SCALE, W, PLACES, arg('--pilots', 'on') !== 'off', arg('--selling', 'on') !== 'off']);
await q(`update public.airlines set first_flight_day = 1 where world_id = $1`, [W]);
// --wparams '{"key": value}': the world's own values (world_params), e.g. to switch off the banks' debt limit
for (const [k, v] of Object.entries(JSON.parse(arg('--wparams', '{}')))) await q(`insert into public.world_params (world_id, key, num) values ($1, $2, $3) on conflict (world_id, key) do update set num = excluded.num`, [W, k, v]);
// --region usa (0037): World 1 is re-homed to the region and takes its values; each player's India base becomes the region's
// airport of the same size rank. --bots off runs without computer-run airlines (they are India's until step 3).
const REGION = arg('--region', 'india');
const NET = arg('--net', 'on') !== 'off';   // 0039: hub players sell network-based
if (arg('--bots', 'on') === 'off') await q(`update public.worlds set bot_scale = 0 where id = $1`, [W]);
if (REGION !== 'india') {
  await q(`update public.worlds set rules = coalesce(rules, '{}'::jsonb) || jsonb_build_object('region', $2::text) where id = $1`, [W, REGION]);
  // --regionset '{"fare_premium": 1.1}': try region values before a migration
  for (const [k, v] of Object.entries(JSON.parse(arg('--regionset', '{}')))) await q(`update public.regions set ${k.replace(/[^a-z_]/g, '')} = $1 where key = $2`, [v, REGION]);
  await q(`select game.refresh_regions()`);
  await q(`select game.apply_region($1)`, [W]);
  SCALE = Number(await one(`select demand_scale from public.worlds where id = $1`, [W]));   // the region's travellers per place
  const ind = (await q(`select iata from public.airports where home = 'india' order by pax_m desc`)).map((r) => r.iata);
  const reg = (await q(`select iata from public.airports where home = $1 and runway_class >= 2 order by pax_m desc`, [REGION])).map((r) => r.iata);
  for (const p of players) p.base = reg[Math.min(ind.indexOf(p.base), reg.length - 1)];
  console.log(`region ${REGION}: demand_scale ${await one(`select demand_scale from public.worlds where id = $1`, [W])}, bases ${[...new Set(players.map((p) => p.base))].join(' ')}`);
}
for (const p of players) p.id = await one(`select public.found_airline($1, $2, $3, $4)`, [code, p.name, 'P' + players.indexOf(p), p.base]);
// 0058: a new airline starts on a price list. The simulated players take the three quick wins at once, as airlines
// sold before it (so the fingerprint holds); --list N keeps them on the price list for their first N weeks of flying.
const LIST = +arg('--list', 0);
const HAS_LIST = await one(`select exists (select 1 from information_schema.columns where table_name = 'airline_rm' and column_name = 'pricing')`);
const quickWins = (ids) => q(`update public.airline_rm set pricing = 'autopilot', overbook = 'standard', saver_days = 7 where airline_id = any($1::uuid[])`, [ids]);
if (HAS_LIST && !LIST) await quickWins(players.map((p) => p.id));
// --saver-days N (a trial, 16 Dec 2026; spec 14.70): every airline's Saver closes N days before the flight (0 = never),
// the computer-run airlines too. They have no airline_rm row (game.rm_setup gives them 7 days, 14 if full service), so
// the trial writes one with the engine's own defaults for the rest (standard overbooking, autopilot's fares).
const SAVER = arg('--saver-days', '');
const saverAll = async (n) => {
  await q(`update public.airline_rm n set saver_days = $2 from public.airlines a where a.id = n.airline_id and a.world_id = $1 and n.saver_days <> $2`, [W, n]);
  await q(`insert into public.airline_rm (airline_id, policy, overbook, saver_days, pricing)
           select a.id, 'balanced', 'standard', $2, 'autopilot' from public.airlines a where a.world_id = $1 and a.is_ai
           on conflict (airline_id) do nothing`, [W, n]);
};
if (SAVER !== '') await saverAll(+SAVER);
// 0057: --forecast splits the simulated players' routes in four, by the route's id, so every player and way of selling
// is in each group: (0) the forecast is never touched; (1) every flight week's forecast is set to the market's
// expected travellers, cancelling autopilot's error; (2) to the travellers that will really come (the week's swing
// and hidden demand too); (3) the route's forecast is nudged 10% a week from its own score: up when its last three
// flown weeks were mostly sold too cheaply, down when they mostly flew empty. Needs autopilot's knowledge switched on.
// 0063: --ptest all | pays: every week, each simulated player starts a price test on every route that can have one (all),
// or only where eight weeks of what its price guesses cost are more than the test (pays, as the computer-run airlines).
// --dump file writes each route's ticket money by week of selling and the tests, to compare two runs route for route.
const PTEST = arg('--ptest', '');
const DUMP = arg('--dump', '');
const FC = process.argv.includes('--forecast');
// --forecast-all expected | truth | nudge: every simulated player's route the same way (to compare whole runs, route for route)
const FCALL = { expected: 1, truth: 2, nudge: 3 }[arg('--forecast-all', '')];
const FCG = FCALL ? `(${FCALL})` : `(abs(hashtext(rt.id::text)) % 4)`;
const setForecasts = (d) => q(`
  with v as (select (p.j ->> 'ap_obs_sd')::float8 as so, (p.j ->> 'ap_fc_week_sd')::float8 as fsd, (p.j ->> 'demand_noise_sd')::float8 as nsd,
                    game.ap_z((p.j ->> 'autopilot_skill')::float8, (p.j ->> 'ap_skill_top')::float8, (p.j ->> 'ap_skill_ref')::float8) as z
               from (select game.params_for($1::uuid) as j) p),
  r as (select rt.id, ${FCG} as grp, least(rt.origin, rt.dest) as a, greatest(rt.origin, rt.dest) as b, k.flown, k.prior_err, k.prior_sd, k.obs_sum,
               m.n_biz::float8 as nb, m.n_lei::float8 as nl, m.n_bud::float8 as nu
          from public.routes rt join game.route_knowledge k on k.route_id = rt.id
          join public.markets m on m.a = least(rt.origin, rt.dest) and m.b = greatest(rt.origin, rt.dest)
         where rt.world_id = $1::uuid and rt.status = 'open' and rt.airline_id = any($2::uuid[]) and ${FCG} in (1, 2)),
  g as (select r.id, x.week, exp(sum(ln(x.fb))) as fb, exp(sum(ln(x.fl))) as fl, exp(sum(ln(x.fu))) as fu
          from r cross join lateral game.gem_market($1::uuid, r.a, r.b, $4::int, $4::int + 51) x group by r.id, x.week)
  insert into public.route_week_plans (route_id, week, demand_pct, set_day)
  select r.id, w.week, greatest(-50, least(100, round(100 * (tg.t / b.fcm - 1))))::int, $3::int
    from r cross join v cross join generate_series($4::int, $4::int + 51) w(week)
    left join g on g.id = r.id and g.week = w.week
    cross join lateral (select exp(greatest(-3, least(3, game.ap_lvl(least(1, v.z), v.so, r.flown, r.prior_err, r.prior_sd, r.obs_sum)
                                                       + game.ap_eps(v.z, v.fsd, r.id, w.week)))) as fcm) b
    cross join lateral (select case when r.grp = 2
        then exp(v.nsd / sqrt(7) * game.hash_normal($1::uuid::text || r.a || r.b || w.week) - v.nsd ^ 2 / 14)
             * (r.nb * coalesce(g.fb, 1) + r.nl * coalesce(g.fl, 1) + r.nu * coalesce(g.fu, 1)) / (r.nb + r.nl + r.nu)
        else 1 end as t) tg
  on conflict (route_id, week) do update set demand_pct = excluded.demand_pct`, [W, players.map((p) => p.id), d, Math.floor(d / 7) + 1]);
// group 3: one level per route, moved by its own score
const nudges = new Map();
async function nudgeForecasts(d) {
  const wk = Math.floor(d / 7) + 1;
  const rows = await q(`select rt.id, x.gap, x.could, x.spoil, x.spill
      from public.routes rt
      cross join lateral (select sum(s.could - s.earned)::float8 as gap, sum(s.could)::float8 as could, sum(s.spoil)::float8 as spoil, sum(s.spill)::float8 as spill
                            from (select * from public.route_week_scores s0 where s0.route_id = rt.id order by s0.week desc limit 3) s) x
     where rt.world_id = $1 and rt.status = 'open' and rt.airline_id = any($2::uuid[]) and ${FCG} = 3 and x.could > 0`, [W, players.map((p) => p.id)]);
  for (const r of rows) {
    let v = nudges.get(r.id) ?? 0;
    if (r.gap > 0.03 * r.could) { if (r.spill > 0.6 * r.gap) v += 10; else if (r.spoil > 0.6 * r.gap) v -= 10; }
    v = Math.max(-50, Math.min(100, v));
    nudges.set(r.id, v);
  }
  const set = [...nudges].filter(([, v]) => v !== 0);
  if (set.length) await q(`insert into public.route_week_plans (route_id, week, demand_pct, set_day)
    select x.id, w.week, x.v, $2::int from jsonb_to_recordset($1::jsonb) as x(id uuid, v int) cross join generate_series($3::int, $3::int + 51) w(week)
    on conflict (route_id, week) do update set demand_pct = excluded.demand_pct`, [JSON.stringify(set.map(([id, v]) => ({ id, v }))), d, wk]);
}
await q(`update public.game_params set num = 0 where key = 'start_first_week'`);   // the season loop plays every week itself
await q(`select public.admin_start_world($1)`, [W]);
console.log(`${players.length} players, demand_scale ${SCALE.toFixed(2)}, ${PLACES} places, pilots ${arg('--pilots', 'on')}, ${DAYS} days`);

// round trips a week that fit 88% of the flying window
async function tripsFor(ac, km) {
  const r = (await q(`select t.cruise_kmh, t.block_offset_h, t.day_window_h, l.min_turn_min, l.range_km from public.aircraft a
    join public.aircraft_types t on t.id = a.type_id, lateral public.layout_calc(a.type_id, a.biz_rows, a.biz_pitch, a.econ_pitch) l where a.id = $1`, [ac]))[0];
  if (km > r.range_km) return 0;
  const rot = 2 * (km / r.cruise_kmh + +r.block_offset_h + r.min_turn_min / 60);
  return Math.min(84, Math.floor((0.88 * 7 * r.day_window_h) / rot));
}

// Give an aircraft's free flying hours to the routes with the most unserved demand from the base,
// each sized to that demand (trunk strategies aim for about 15% of the market instead).
async function fill(p, ac, day) {
  const s = p.s;
  const a = (await q(`select a.seats_econ + a.seats_biz seats, t.cruise_kmh::float cr, t.block_offset_h::float off, t.day_window_h::float win,
      l.min_turn_min::float turn, l.range_km,
      coalesce((select sum(ro.weekly_trips * 2 * (m.km::float / t.cruise_kmh + t.block_offset_h + l.min_turn_min / 60.0))
                  from public.rotations ro join public.routes r on r.id = ro.route_id
                  join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
                 where ro.aircraft_id = a.id), 0)::float used
      from public.aircraft a join public.aircraft_types t on t.id = a.type_id,
      lateral public.layout_calc(a.type_id, a.biz_rows, a.biz_pitch, a.econ_pitch) l where a.id = $1`, [ac]))[0];
  let free = 0.88 * 7 * a.win - a.used;
  const rows = await q(`
    with sup as (select least(r.origin, r.dest) a, greatest(r.origin, r.dest) b, sum(ro.weekly_trips / 7.0 * (x.seats_econ + x.seats_biz)) seats,
                        sum(ro.weekly_trips / 7.0 * (x.seats_econ + x.seats_biz)) filter (where r.airline_id = $1) mine
              from public.routes r join public.rotations ro on ro.route_id = r.id join public.aircraft x on x.id = ro.aircraft_id
             where r.world_id = $2 and r.status = 'open' group by 1, 2)
    select case when m.a = $3 then m.b else m.a end other, m.km, (m.n_biz + m.n_lei + m.n_bud)::float * $4 pot, coalesce(sup.seats, 0)::float seats,
           coalesce(sup.mine, 0)::float mine, m.ref_fare
      from public.markets m
      join public.airports pa on pa.iata = m.a join public.airports pb on pb.iata = m.b
      left join sup on sup.a = m.a and sup.b = m.b
     where (m.a = $3 or m.b = $3) and (case when $11 = 'india' then m.intl else m.zone is distinct from $11 end) = $5 and m.km between $6 and $7   -- 0037: abroad = outside the home region
       and least(pa.runway_class, pb.runway_class) >= (select runway_class from public.aircraft_types where id = $8)
       and pa.opens_day <= $9 and pb.opens_day <= $9
     order by case when $10 = 'trunk' then (m.n_biz + m.n_lei + m.n_bud) * $4 * 0.15 - coalesce(sup.mine, 0) * 0.85
                   else (m.n_biz + m.n_lei + m.n_bud) * $4 * 0.55 - coalesce(sup.seats, 0) * 0.85 end desc
     limit 15`, [p.id, W, p.base, SCALE, s.pick === 'intl', s.minkm ?? 150, Math.min(s.maxkm ?? 20000, a.range_km), s.type, day, s.pick, REGION]);
  for (const r of rows) {
    const rot = 2 * (r.km / a.cr + a.off + a.turn / 60);
    const max = Math.min(84, Math.floor(free / rot));
    if (max < 3) continue;
    const resid = s.pick === 'trunk' ? r.pot * 0.15 - r.mine * 0.85 : r.pot * 0.55 - r.seats * 0.85;
    const want = Math.ceil(resid * 7 / (a.seats * 0.85));
    if (want < 3) continue;
    const trips = Math.min(max, want);
    let route = await one(`select id from public.routes where airline_id = $1 and least(origin, dest) = least($2, $3) and greatest(origin, dest) = greatest($2, $3)`, [p.id, p.base, r.other]);
    if (!route) route = await one(`select public.open_route($1, $2, $3, $4)`, [p.id, p.base, r.other, Math.round(r.ref_fare * s.start)]);
    else await tryq(`select public.open_route('${p.id}', '${p.base}', '${r.other}', ${Math.round(r.ref_fare * s.start)})`);
    if (await tryq(`select public.set_rotation('${p.id}', '${ac}', '${route}', ${trips})`)) { free -= trips * rot; r.mine += trips / 7 * a.seats; }
    if (free < 6) break;
  }
}

async function acquire(p, day) {
  const s = p.s, [br, bp, ep] = s.lay;
  const leased = await one(`select count(*)::int from public.transactions where airline_id = $1 and kind = 'lease'`, [p.id]);
  let src = s.src;
  if ((src === 'loan' || src === 'cash') && leased < 2) src = 'pool';   // two pool aircraft to bridge the order wait
  if (src === 'pool') {
    const ac = await one(`select id from public.aircraft where world_id = $1 and status = 'pool' and type_id = $2
      order by (biz_rows = $3 and econ_pitch = $4) desc, built_day desc limit 1`, [W, s.type, br, ep]);
    if (ac && await tryq(`select public.lease_aircraft('${p.id}', '${ac}', '${p.base}')`)) return 'lease';
    return null;
  }
  if (src === 'wet') return (await tryq(`select public.wet_lease('${p.id}', '${s.type}', '${p.base}')`)) ? 'wet' : null;
  return (await tryq(`select public.order_aircraft('${p.id}', '${s.type}', '${p.base}', ${br}, ${bp ?? 'null'}, ${ep}, '${src}')`)) ? 'order' : null;
}

async function act(p, day) {
  const s = p.s;
  // 1. fares from the last 7 days' load factor, within the strategy's band
  for (const r of await q(`select r.id, r.fare_econ, r.fare_biz, m.ref_fare, sum(d.pax_econ)::float / nullif(sum(d.seats_econ), 0) lf,
      sum(d.pax_biz)::float / nullif(sum(d.seats_biz), 0) lfb
      from public.routes r join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
      join public.route_daily d on d.route_id = r.id and d.game_day > $2 - 7
      where r.airline_id = $1 and r.status = 'open' group by r.id, m.ref_fare`, [p.id, day])) {
    const adj = (f, lf) => lf == null ? f : lf > 0.92 ? f * 1.05 : lf < 0.75 ? f * 0.95 : f;
    const e = Math.round(Math.min(s.hi, Math.max(s.lo, adj(r.fare_econ, r.lf) / r.ref_fare)) * r.ref_fare);
    const b = Math.round(Math.min(s.hi * 3.5, Math.max(s.lo * 3.5, adj(r.fare_biz, r.lfb) / r.ref_fare)) * r.ref_fare);
    if (e !== r.fare_econ || b !== r.fare_biz) await tryq(`select public.set_fares('${p.id}', '${r.id}', ${e}, ${b})`);
  }
  // selling worlds (0019): each route sells by the player's strategy (set_fares above is refused there)
  // (0067: the way of selling is the whole airline's; before it, each route was set)
  if ((await q(`select 1 from public.routes r join public.route_plans pl on pl.route_id = r.id
      where r.airline_id = $1 and r.status = 'open' and pl.strategy <> $2 limit 1`, [p.id, s.rm])).length)
    await tryq(`select public.set_rm_network('${p.id}', '${s.rm}')`);
  // 0039: hub players sell their routes network-based (--net off: nobody does)
  if (s.net && NET) for (const r of await q(`select r.id from public.routes r join public.route_plans pl on pl.route_id = r.id
      where r.airline_id = $1 and r.status = 'open' and not pl.network`, [p.id]))
    await tryq(`select public.set_network('${p.id}', '${r.id}', true)`);
  // 2. once an own aircraft is flying, the wet-leased ones go back; their routes are filled again in step 3
  if (s.src !== 'wet' && await one(`select count(*)::int from public.aircraft a join public.aircraft_terms t on t.aircraft_id = a.id
      where a.airline_id = $1 and a.status = 'active' and t.holding <> 'wet'`, [p.id]) > 0)
    for (const w of await q(`select a.id from public.aircraft a join public.aircraft_terms t on t.aircraft_id = a.id
        where a.airline_id = $1 and t.holding = 'wet'`, [p.id])) await tryq(`select public.return_aircraft('${p.id}', '${w.id}')`);
  // 3. idle aircraft get a route
  for (const a of await q(`select a.id from public.aircraft a where a.airline_id = $1 and a.status in ('active', 'delivering')
      and a.available_day <= $2 + 14 and not exists (select 1 from public.rotations r where r.aircraft_id = a.id)`, [p.id, day])) await fill(p, a.id, day);
  // 4. prune: every quarter, close routes that stay empty at the bottom of the band
  if (day % 91 === 0) for (const r of await q(`select r.id from public.routes r join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
      join public.route_daily d on d.route_id = r.id where r.airline_id = $1 and r.status = 'open' and r.fare_econ <= m.ref_fare * $2 * 1.02
      group by r.id having sum(d.pax_econ)::float / nullif(sum(d.seats_econ), 0) < 0.6`, [p.id, s.lo])) await tryq(`select public.close_route('${p.id}', '${r.id}')`);
  // 5. grow while cash allows and the airline is making money
  const f = (await q(`select cash_inr::float cash, (select count(*)::int from public.aircraft where airline_id = $1) fleet,
      (select sum(rev_ticket + rev_anc - (c_fuel + c_crew + c_maint + c_airport + c_rent + c_slots + c_dist + c_marketing + c_overhead))::float
         from public.airline_daily where airline_id = $1 and game_day > $2 - 28) op28 from public.airline_finance where airline_id = $1`, [p.id, day]))[0];
  if (s.mkt) await tryq(`select public.set_marketing('${p.id}', ${Math.round(s.mkt * 1000 * Math.max(1, f.fleet))})`);
  const idle = await one(`select count(*)::int from public.aircraft a where a.airline_id = $1 and a.status = 'active'
      and not exists (select 1 from public.rotations r where r.aircraft_id = a.id)`, [p.id]);
  if (f.cash > 6e8 && f.fleet < 60 && idle === 0 && (f.fleet <= 2 || f.op28 > 0)) p.got = (p.got ?? 0) + ((await acquire(p, day)) ? 1 : 0);
}

const t0 = Date.now();
for (let d = 1; d <= DAYS; d++) {
  await q(`select game.run_day($1)`, [W]);
  if (d % 7 === 1) for (const p of players) await act(p, d);
  if (d % 7 === 0 && FC) { await setForecasts(d); await nudgeForecasts(d); }   // before the next week's selling
  if (SAVER !== '' && (d % 7 === 0 || d === 1)) await saverAll(+SAVER);        // airlines founded since; before the next week's selling
  if (d % 7 === 0 && PTEST) {
    await q(`select public.start_price_test(al.id, x.route_id)
      from public.airlines al cross join lateral game.ptest_routes(al.id) x
     where al.world_id = $1 and not al.is_ai and al.status = 'active' and x.state = 'open'
       and ($2 = 'all' or x.lost / greatest(1, x.weeks) * 8 > x.cost)`, [W, PTEST]);
  }
  if (d % 7 === 0 && HAS_LIST && LIST) {          // the quick wins, N weeks after an airline's first flights
    const due = (await q(`select a.id from public.airlines a join public.airline_rm n on n.airline_id = a.id
      where a.world_id = $1 and not a.is_ai and n.pricing = 'list' and $2 >= a.first_flight_day + 7 * $3::int`, [W, d, LIST])).map((x) => x.id);
    if (due.length) await quickWins(due);
  }
  if (d % 364 === 0 || d === DAYS) {
    console.log(`\n== day ${d} (${((Date.now() - t0) / 1000).toFixed(0)} s)`);
    console.table(await q(`
      select al.name, (select count(*)::int from public.aircraft x where x.airline_id = al.id) fleet, round(f.cash_inr / 1e7) cash_cr,
             round(sum(d.rev_ticket + d.rev_anc) / 1e7) rev_cr,
             round(1 - sum(d.c_fuel + d.c_crew + d.c_maint + d.c_airport + d.c_rent + d.c_slots + d.c_dist + d.c_marketing + d.c_overhead + d.c_other + d.c_depr)
                       / nullif(sum(d.rev_ticket + d.rev_anc), 0), 3) op_margin,
             round(sum(d.rpk) / nullif(sum(d.ask), 0), 3) lf,
             round(sum(d.rev_ticket + d.rev_anc) / nullif(sum(d.ask), 0), 2) rask,
             round(sum(d.c_fuel + d.c_crew + d.c_maint + d.c_airport + d.c_rent + d.c_slots + d.c_dist + d.c_marketing + d.c_overhead + d.c_other + d.c_depr) / nullif(sum(d.ask), 0), 2) cask,
             round(sum(d.cancelled) / nullif(sum(d.flights + d.cancelled), 0), 3) cxl, round(al.brand) brand, (select round(score / 1e7) from public.quarterly_reports r where r.airline_id = al.id order by quarter desc limit 1) score_cr,
             (select rank from public.quarterly_reports r where r.airline_id = al.id order by quarter desc limit 1) rk, al.administrations adm
        from public.airlines al join public.airline_finance f on f.airline_id = al.id
        left join public.airline_daily d on d.airline_id = al.id and d.game_day > $2 - 364
       where al.world_id = $1 group by al.id, f.cash_inr order by al.is_ai, rk nulls last`, [W, d]));
    console.table(await q(`select pm.family, round(pm.captains) mkt_c, round(pm.fos) mkt_f, pm.pay_index idx,
        (select sum(ap.captains) from public.airline_pilots ap join public.airlines al on al.id = ap.airline_id where al.world_id = $1 and ap.family = pm.family and al.is_ai) bot_c,
        (select sum(ap.captains) from public.airline_pilots ap join public.airlines al on al.id = ap.airline_id where al.world_id = $1 and ap.family = pm.family and not al.is_ai) player_c,
        (select sum(ap.need) from public.airline_pilots ap join public.airlines al on al.id = ap.airline_id where al.world_id = $1 and ap.family = pm.family and not al.is_ai) player_need,
        (select sum(ap.expats) from public.airline_pilots ap join public.airlines al on al.id = ap.airline_id where al.world_id = $1 and ap.family = pm.family) expats,
        (select string_agg(kind || ':' || n, ' ') from (select mv.kind, sum(mv.n) n from public.pilot_moves mv where mv.world_id = $1 and mv.family = pm.family and mv.start_day > $2 - 182 group by 1) k) moves_182d
      from public.pilot_market pm where pm.world_id = $1 order by pm.family`, [W, d]));
    try {   // 0047: what running late cost, players against computer-run airlines, over the year
      console.table(await q(`select case when al.is_ai then 'computer-run' else 'players' end who,
          round(100 * sum(d.c_delay) / nullif(sum(d.rev_ticket + d.rev_anc), 0), 2) delay_pct_rev,
          round(100 * sum(d.late_flights) / nullif(sum(d.flights), 0), 1) late_pct, round(100 * sum(d.long_delays) / nullif(sum(d.flights), 0), 2) over3h_pct,
          round(100 * sum(d.missed_cx) / nullif(sum(d.pax), 0), 2) missed_pct_pax, round(sum(d.c_delay) / 1e7) delay_cr, round(avg(al.otp), 3) otp, round(avg(al.brand)) brand, round(avg(al.brand_target)) target,
          round(100 * sum(d.cancelled) / nullif(sum(d.flights + d.cancelled), 0), 2) cxl_pct
        from public.airlines al join public.airline_daily d on d.airline_id = al.id and d.game_day > $2 - 364
       where al.world_id = $1 group by 1 order by 1`, [W, d]));
    } catch (e) { /* before 0047 */ }
    // 0052: revenue management, flown weeks of the year: load, fare against the reference, spill, spoil, bumped, Flexi
    console.table(await q(`select case when al.is_ai then 'computer-run' else 'players' end who, count(*)::int weeks,
        round(100 * sum(x.flown_e + x.flown_b) / nullif(sum(x.seats_e + x.seats_b), 0), 1) lf,
        round(sum(x.rev_flown_e) / nullif(sum(x.flown_e), 0) / nullif(sum(m.ref_fare * x.flown_e) / nullif(sum(x.flown_e), 0), 0), 2) fare_ref,
        round(100 * sum(x.spill) / nullif(sum(x.seats_e + x.seats_b), 0), 1) spill_pct,
        round(100 * sum(greatest(0, x.seats_e + x.seats_b - x.flown_e - x.flown_b)) / nullif(sum(x.seats_e + x.seats_b), 0), 1) spoil_pct,
        round(1000 * sum(coalesce(x.comp, 0)) / nullif(sum(x.flown_e + x.flown_b), 0), 2) bumped_per_k,
        round(100 * sum(coalesce(x.bk_f, 0)) / nullif(sum(x.bk_be + x.bk_l + x.bk_u), 0), 1) flexi_pct
      from public.route_weeks x join public.airlines al on al.id = x.airline_id join public.routes r on r.id = x.route_id
      join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
     where x.world_id = $1 and x.flown_e is not null and x.seats_e > 0 and x.week > ($2 - 364) / 7 group by 1 order by 1`, [W, d]));
    const ev = await q(`select starts_day from public.events where world_id = $1 and kind = 'duty_rules'`, [W]);
    if (ev.length) console.log('duty-time rules tightened from day', ev[0].starts_day);
  }
}
// 0063: --ptest-trial: from the season's last day, four more weeks sold three ways, each rolled back, with nothing random
// and no simulated player acting, so the only difference is the test: as it is; every player's route that can have a
// price test running one; and every such route already tested. Prints what a test costs and what it brings.
if (process.argv.includes('--ptest-trial')) {
  const nxt = Number(await one(`select (game_day + 6) / 7 + 1 from public.worlds where id = $1`, [W]));
  const can = await q(`select x.route_id, x.cost::float8 as cost, (x.lost / greatest(1, x.weeks))::float8 as lost_week, (x.earned / greatest(1, x.weeks))::float8 as earned_week
    from public.airlines al cross join lateral game.ptest_routes(al.id) x where al.world_id = $1 and not al.is_ai and al.status = 'active' and x.state = 'open'`, [W]);
  const INS = (from, to) => `insert into public.price_tests (world_id, airline_id, route_id, a, b, start_week, end_week)
    select al.world_id, al.id, x.route_id, x.a, x.b, ${from}, ${to}
      from public.airlines al cross join lateral game.ptest_routes(al.id) x
     where al.world_id = '${W}' and not al.is_ai and al.status = 'active' and x.state = 'open'`;
  const arm = async (pre) => {
    await db.exec('begin');
    try {
      await db.exec(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
        'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob');
        delete from public.world_params where world_id = '${W}' and key like 'event_%';`);
      if (pre) await db.exec(pre);
      await db.exec(`select setseed(0.31)`);
      for (let i = 0; i < 28; i++) await q(`select game.run_day($1)`, [W]);
      return await q(`select h.route_id, sum(h.rev_e + h.rev_f + h.rev_b + h.rev_cx)::float8 as rev,
          sum(h.rev_e + h.rev_f + h.rev_b + h.rev_cx) filter (where h.week - h.sell_week < 16)::float8 as near
        from public.route_week_history h join public.routes r on r.id = h.route_id join public.airlines al on al.id = r.airline_id
        where r.world_id = $1 and not al.is_ai and h.sell_week between $2 and $2 + 3 group by 1`, [W, nxt]);
    } finally { await db.exec('rollback'); }
  };
  const base = await arm(null), test = await arm(INS(nxt, nxt + 4)), known = await arm(INS(nxt - 4, nxt));
  const by = (l) => new Map(l.map((x) => [x.route_id, x]));
  const B = by(base), T = by(test), K = by(known);
  const rows = can.filter((c) => B.has(c.route_id) && T.has(c.route_id) && K.has(c.route_id) && B.get(c.route_id).rev > 0)
    .map((c) => ({ ...c, base: B.get(c.route_id).rev, cost4: B.get(c.route_id).rev - T.get(c.route_id).rev, gain4: K.get(c.route_id).rev - B.get(c.route_id).rev }));
  const sum = (l, f) => l.reduce((a, x) => a + f(x), 0), pc = (x) => (100 * x).toFixed(2) + '%';
  const qt = (l, f, p) => { const v = l.map(f).sort((a, b) => a - b); return v[Math.round(p * (v.length - 1))]; };
  const line = (name, l) => {
    if (!l.length) return;
    const b = sum(l, (x) => x.base), c = sum(l, (x) => x.cost4), g = sum(l, (x) => x.gain4);
    console.log(`  ${name}: ${l.length} routes, ticket money ${(b / 4e7).toFixed(1)} cr a week; the test costs ${pc(c / b)} of its four weeks' money (${(c / 1e7).toFixed(2)} cr); `
      + `knowing brings ${pc(g / b)} a week (${(g / 4e7).toFixed(2)} cr); pays back in ${g > 0 ? (c / (g / 4)).toFixed(1) : 'never'} weeks; `
      + `shown before starting: cost ${(sum(l, (x) => x.cost) / 1e7).toFixed(2)} cr, price guesses cost ${(sum(l, (x) => x.lost_week) / 1e7).toFixed(2)} cr a week`);
  };
  console.log(`price test, tried from week ${nxt} on the same four weeks of selling (nothing random, nobody acting):`);
  line('every route that can be tested', rows);
  line('where 8 weeks of the price guesses\' cost beat the cost shown', rows.filter((x) => x.lost_week * 8 > x.cost));
  line('the rest', rows.filter((x) => x.lost_week * 8 <= x.cost));
  if (rows.length) {
    console.log(`  by route, the test's cost as a share of its four weeks: p10 ${pc(qt(rows, (x) => x.cost4 / x.base, 0.1))}, median ${pc(qt(rows, (x) => x.cost4 / x.base, 0.5))}, p90 ${pc(qt(rows, (x) => x.cost4 / x.base, 0.9))}`);
    console.log(`  by route, what knowing brings a week: p10 ${pc(qt(rows, (x) => x.gain4 / x.base, 0.1))}, median ${pc(qt(rows, (x) => x.gain4 / x.base, 0.5))}, p90 ${pc(qt(rows, (x) => x.gain4 / x.base, 0.9))}`);
    const n = rows.length, mx = sum(rows, (x) => x.lost_week / x.earned_week) / n, my = sum(rows, (x) => x.gain4 / x.base) / n;
    const cov = sum(rows, (x) => (x.lost_week / x.earned_week - mx) * (x.gain4 / x.base - my)), vx = sum(rows, (x) => (x.lost_week / x.earned_week - mx) ** 2), vy = sum(rows, (x) => (x.gain4 / x.base - my) ** 2);
    console.log(`  the loss shown and the gain measured move together, by route: correlation ${(cov / Math.sqrt(vx * vy)).toFixed(2)}`);
    const others = base.filter((x) => !rows.some((r) => r.route_id === x.route_id));
    console.log(`  players' other routes (not testable): ${others.length}, their money ${pc(sum(others, (x) => (T.get(x.route_id)?.rev ?? 0) - x.rev) / Math.max(1, sum(others, (x) => x.rev)))} under the tests`);
  }
}
// 0056: the score (earned of what a flight week could have earned), flown weeks scored over their whole sale
if (await one(`select to_regclass('public.route_week_scores') is not null`)) {
  const sc = await q(`select case when al.is_ai then 'computer-run' else 'players' end as who, count(*)::int as weeks,
      round((sum(s.earned) / nullif(sum(s.could), 0))::numeric, 3) as share,
      round((percentile_cont(0.1) within group (order by s.earned / nullif(s.could, 0)))::numeric, 3) as p10,
      round((percentile_cont(0.5) within group (order by s.earned / nullif(s.could, 0)))::numeric, 3) as median,
      round((percentile_cont(0.9) within group (order by s.earned / nullif(s.could, 0)))::numeric, 3) as p90,
      round((sum(s.spoil) / nullif(sum(s.could - s.earned), 0))::numeric, 2) as spoil_share,
      round(avg((s.q_free_e <= s.cap_e)::int)::numeric, 2) as seats_to_spare,
      round(avg((s.earned > s.best_path)::int)::numeric, 3) as over_best_path
    from public.route_week_scores s join public.routes r on r.id = s.route_id join public.airlines al on al.id = r.airline_id
    where r.world_id = $1 and s.whole group by 1 order by 1`, [W]);
  console.log('score: earned of what a flight week could have earned (whole sales only)');
  for (const r of sc) console.log(' ', JSON.stringify(r));
  // 0057: by how long the route had flown, and the gap by cause (shares of what the weeks could have earned)
  if (await one(`select exists (select 1 from information_schema.columns where table_name = 'route_week_scores' and column_name = 'flown')`)) {
    const by = await q(`select case when al.is_ai then 'computer-run' else 'players' end as who,
        case when s.flown < 13 then 'under 13 weeks' else '13 weeks or more' end as flown, count(*)::int as weeks,
        round((sum(s.earned) / nullif(sum(s.could), 0))::numeric, 3) as share,
        round((sum(s.earned) filter (where s.q_free_e <= s.cap_e) / nullif(sum(s.could) filter (where s.q_free_e <= s.cap_e), 0))::numeric, 3) as share_seats_to_spare,
        round((sum(s.earned) filter (where s.q_free_e > s.cap_e) / nullif(sum(s.could) filter (where s.q_free_e > s.cap_e), 0))::numeric, 3) as share_short_of_seats,
        -- what the market would have paid beyond that with seats to spare (the supply cause), against what the flight weeks could earn
        round((sum(s.could_free - s.could) / nullif(sum(s.could), 0))::numeric, 3) as more_seats,
        round((sum(s.could_free - s.could) filter (where s.q_free_e > s.cap_e) / nullif(sum(s.could) filter (where s.q_free_e > s.cap_e), 0))::numeric, 3) as more_seats_where_short,
        round((sum(s.could) filter (where s.q_free_e > s.cap_e) / nullif(sum(s.could), 0))::numeric, 2) as money_short_of_seats,
        round((sum(s.c_fc) / nullif(sum(s.could), 0))::numeric, 3) as forecast, round((sum(s.c_ps) / nullif(sum(s.could), 0))::numeric, 3) as price_estimate,
        round((sum(s.c_rv) / nullif(sum(s.could), 0))::numeric, 3) as rivals, round((sum(s.c_ot) / nullif(sum(s.could), 0))::numeric, 3) as selling_way
      from public.route_week_scores s join public.routes r on r.id = s.route_id join public.airlines al on al.id = r.airline_id
      where r.world_id = $1 and s.whole group by 1, 2 order by 1, 2 desc`, [W]);
    for (const r of by) console.log(' ', JSON.stringify(r));
    const money = await q(`select case when al.is_ai then 'computer-run' else 'players' end as who, round(sum(d.rev_ticket) / 1e7) as tickets_cr,
        round(sum(d.rev_ticket + d.rev_anc - d.c_fuel - d.c_crew - d.c_maint - d.c_airport - d.c_rent - d.c_slots - d.c_dist - d.c_marketing - d.c_overhead - d.c_other - d.c_depr) / 1e7) as operating_cr,
        round((sum(d.rpk) / nullif(sum(d.ask), 0))::numeric, 3) as load
      from public.airline_daily d join public.airlines al on al.id = d.airline_id where al.world_id = $1 and d.game_day > 91 group by 1 order by 1`, [W]);
    if (FC) {   // the four ways with a route's forecast, side by side on the same players' routes
      const names = ['never touched', 'set to the expected travellers', 'set to the travellers that come', 'nudged from its own score'];
      const by = await q(`select ${FCG} as g, count(*)::int as weeks, count(distinct rt.id)::int as routes,
          round((sum(s.earned) / nullif(sum(s.could), 0))::numeric, 3) as share,
          round((sum(s.earned) filter (where s.q_free_e > s.cap_e) / nullif(sum(s.could) filter (where s.q_free_e > s.cap_e), 0))::numeric, 3) as short_of_seats,
          round((sum(s.earned) filter (where s.q_free_e <= s.cap_e) / nullif(sum(s.could) filter (where s.q_free_e <= s.cap_e), 0))::numeric, 3) as seats_to_spare,
          round((sum(s.could) filter (where s.q_free_e > s.cap_e) / nullif(sum(s.could), 0))::numeric, 2) as money_short_of_seats,
          round((sum(s.earned) / nullif(sum(s.ask), 0))::numeric, 3) as rask, round((sum(s.could) / nullif(sum(s.ask), 0))::numeric, 3) as rask_could
        from public.route_week_scores s join public.routes rt on rt.id = s.route_id join public.airlines al on al.id = rt.airline_id
        where rt.world_id = $1 and not al.is_ai and s.whole and s.flown >= 13 group by 1 order by 1`, [W]);
      for (const x of by) console.log(`  forecast ${names[x.g]}: ` + JSON.stringify(x));
      console.log('  nudges in force: ' + JSON.stringify([...nudges.values()].reduce((o, v) => { o[v] = (o[v] ?? 0) + 1; return o; }, {})));
    }
    // 0064: health. For each route and each block of four flown flight weeks: the money lost through not knowing the
    // market (the forecast, the price estimate and rivals' fares seen late) out of what the weeks could have earned
    // with full knowledge; its spread by how long the route had flown, and the share of blocks in each band.
    const hl = await q(`with b as (
        select case when al.is_ai then 'computer-run' else 'players' end as who, s.route_id, s.flown / 4 as blk, min(s.flown) as flown,
               sum(coalesce(s.c_fc, 0) + coalesce(s.c_ps, 0) + coalesce(s.c_rv, 0)) / nullif(sum(s.could), 0) as lost
          from public.route_week_scores s join public.routes r on r.id = s.route_id join public.airlines al on al.id = r.airline_id
         where r.world_id = $1 and s.whole group by 1, 2, 3 having count(*) = 4 and sum(s.could) > 0)
      select who, case when flown < 4 then '1: first 4 weeks' when flown < 8 then '2: weeks 5 to 8' when flown < 13 then '3: weeks 9 to 13'
                       when flown < 26 then '4: weeks 14 to 26' else '5: after 26 weeks' end as flown, count(*)::int as blocks,
             round((100 * avg(lost))::numeric, 1) as mean, round((100 * percentile_cont(0.1) within group (order by lost))::numeric, 1) as p10,
             round((100 * percentile_cont(0.5) within group (order by lost))::numeric, 1) as median,
             round((100 * percentile_cont(0.9) within group (order by lost))::numeric, 1) as p90, round((100 * max(lost))::numeric, 1) as worst,
             round(avg((lost < 0.03)::int)::numeric, 2) as under_3, round(avg((lost >= 0.03 and lost < 0.10)::int)::numeric, 2) as from_3_to_10,
             round(avg((lost >= 0.10 and lost < 0.20)::int)::numeric, 2) as from_10_to_20, round(avg((lost >= 0.20)::int)::numeric, 2) as over_20
        from b group by 1, 2 order by 1, 2`, [W]);
    console.log('health: rupees in every 100 a route lost through not knowing the market, by blocks of four flown weeks');
    for (const r of hl) console.log(' ', JSON.stringify(r));
    console.log('money since the first flights (Rs crore): ' + money.map((r) => `${r.who} tickets ${r.tickets_cr}, operating result ${r.operating_cr}, load ${r.load}`).join('; '));
  }
}
if (await one(`select to_regclass('public.price_tests') is not null`)) {
  const pt = await q(`select case when al.is_ai then 'computer-run' else 'players' end as who, count(*)::int as tests,
      round(sum(t.cost_est) / 1e7, 1) as cost_shown_cr, round(sum(t.lost_week) / 1e7, 2) as lost_a_week_cr
    from public.price_tests t join public.airlines al on al.id = t.airline_id where t.world_id = $1 group by 1 order by 1`, [W]);
  if (pt.length) console.log('price tests: ' + JSON.stringify(pt));
}
if (DUMP) {
  const rev = await q(`select h.route_id, h.sell_week, round(sum(h.rev_e + h.rev_f + h.rev_b + h.rev_cx)::numeric) as rev,
      round(sum(h.rev_e + h.rev_f + h.rev_b + h.rev_cx) filter (where h.week - h.sell_week < 16)::numeric) as rev_near
    from public.route_week_history h join public.routes r on r.id = h.route_id join public.airlines al on al.id = r.airline_id
    where r.world_id = $1 and not al.is_ai group by 1, 2`, [W]);
  const tests = (await one(`select to_regclass('public.price_tests') is not null`))
    ? await q(`select t.route_id, t.start_week, t.end_week, t.cost_est, t.lost_week, al.is_ai from public.price_tests t join public.airlines al on al.id = t.airline_id where t.world_id = $1`, [W]) : [];
  const scores = await q(`select s.route_id, s.week, round(s.earned::numeric) as earned, round(s.could::numeric) as could, round(coalesce(s.c_ps, 0)::numeric) as c_ps
    from public.route_week_scores s join public.routes r on r.id = s.route_id join public.airlines al on al.id = r.airline_id where r.world_id = $1 and not al.is_ai`, [W]);
  (await import('node:fs')).writeFileSync(DUMP, JSON.stringify({ rev, tests, scores }));
  console.log(`dumped ${rev.length} route-weeks of selling, ${tests.length} tests to ${DUMP}`);
}
// 0069: --conn-trial: at the season's end, (1) how many of the connections the airlines offer the engine sells at all
// (it sells one only on a city pair somebody flies nonstop that week) and (2) what the four named connection settings
// would each bring on players' routes that have a partner selling connections (public.connection_quote; changes nothing).
if (process.argv.includes('--conn-trial')) {
  const pairs = (await q(`with g as (select (select num from public.game_params where key = 'conn_min_leg_km') as leg, (select num from public.game_params where key = 'conn_calc_detour') as det),
    legs as (select r.id, r.airline_id, h.hub, case when r.origin = h.hub then r.dest else r.origin end as far, m.km
               from public.routes r join public.route_plans p on p.route_id = r.id and p.network
               join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
               cross join lateral (values (r.origin), (r.dest)) h(hub), g
              where r.world_id = $1 and r.status = 'open' and m.km >= g.leg and exists (select 1 from public.rotations ro where ro.route_id = r.id)),
    cn as (select l1.airline_id, m.a, m.b, (m.n_biz + m.n_lei + m.n_bud)::float8 as trav,
                  exists (select 1 from public.routes x where x.world_id = $1 and x.status = 'open' and least(x.origin, x.dest) = m.a and greatest(x.origin, x.dest) = m.b
                            and exists (select 1 from public.rotations ro where ro.route_id = x.id)) as nonstop
             from legs l1 join legs l2 on l2.airline_id = l1.airline_id and l2.hub = l1.hub and l1.far < l2.far
             join public.markets m on m.a = l1.far and m.b = l2.far, g where l1.km + l2.km <= g.det * m.km)
    select al.is_ai, count(*)::int as offered, count(*) filter (where c.nonstop)::int as sold, round(sum(c.trav)) as trav, round(sum(c.trav) filter (where c.nonstop)) as trav_sold
      from cn c join public.airlines al on al.id = c.airline_id group by al.is_ai order by al.is_ai`, [W]));
  console.log('connections offered (two routes of one airline through an airport, both selling connections) and those the engine sells: the city pair is flown nonstop by somebody');
  console.table(pairs.map((x) => ({ airlines: x.is_ai ? 'computer-run' : 'players', offered: x.offered, sold: x.sold, 'daily travellers on the pairs offered': Number(x.trav), 'on the pairs sold': Number(x.trav_sold) })));
  // what connecting travellers bring in all, over the flown weeks of routes that sell connections
  const share = await q(`select al.is_ai, count(distinct rw.route_id)::int as routes,
      round((100 * sum(coalesce(rw.rev_cx, 0)) / nullif(sum(rw.rev_e + rw.rev_b), 0))::numeric, 2) as money_pct,
      round((100 * sum(coalesce(rw.bk_cx, 0) + coalesce(rw.bk_cxb, 0)) / nullif(sum(rw.bk_be + rw.bk_l + rw.bk_u + rw.bk_b + coalesce(rw.bk_cx, 0) + coalesce(rw.bk_cxb, 0)), 0))::numeric, 2) as travellers_pct
    from public.route_weeks rw join public.route_plans p on p.route_id = rw.route_id and p.network join public.airlines al on al.id = rw.airline_id
   where rw.world_id = $1 and rw.flown_e is not null group by al.is_ai order by al.is_ai`, [W]);
  console.table(share.map((x) => ({ airlines: x.is_ai ? 'computer-run' : 'players', 'routes selling connections': x.routes, 'connecting, % of ticket money': Number(x.money_pct), '% of travellers': Number(x.travellers_pct) })));
  // what a connecting traveller paid against the city pair's reference fare (public.connection_weeks, 0072)
  const paid = await q(`select al.is_ai, count(*)::int as n, round(sum(c.rev1 + c.rev2) / nullif(sum(c.bk_b + c.bk_l + c.bk_u), 0)) as fare,
      round((100 * (1 - sum(c.rev1 + c.rev2) / nullif(sum((c.bk_b + c.bk_l + c.bk_u) * m.ref_fare), 0)))::numeric, 1) as under,
      round((100 * sum(c.bk_b + c.bk_l + c.bk_u) filter (where (c.rev1 + c.rev2) < 0.75 * (c.bk_b + c.bk_l + c.bk_u) * m.ref_fare) / nullif(sum(c.bk_b + c.bk_l + c.bk_u), 0))::numeric, 1) as deep,
      round((100 * sum(c.bk_b + c.bk_l + c.bk_u) filter (where (c.rev1 + c.rev2) > 0.95 * (c.bk_b + c.bk_l + c.bk_u) * m.ref_fare) / nullif(sum(c.bk_b + c.bk_l + c.bk_u), 0))::numeric, 1) as full_
    from public.connection_weeks c join public.markets m on m.a = c.a and m.b = c.b join public.airlines al on al.id = c.airline_id
   where c.world_id = $1 and c.bk_b + c.bk_l + c.bk_u > 0 group by al.is_ai order by al.is_ai`, [W]);
  console.table(paid.map((x) => ({ airlines: x.is_ai ? 'computer-run' : 'players', 'connections sold (pair, airport, week)': x.n, 'average fare paid': Number(x.fare),
    '% under the pair\'s reference fare': Number(x.under), '% of connecting travellers more than 25% under': Number(x.deep), '% within 5% of it or above': Number(x.full_) })));
  // --conn-extra: one more setting for this trial only, a deeper cut than any of the four (half of each route's fare)
  if (process.argv.includes('--conn-extra'))
    await q(`insert into public.conn_options (key, sort, name, line, network, conn_pct, conn_share) values ('deep', 9, 'Deep cut (trial)', 'trial only', true, 0.5, 0.6)`);
  const rts = await q(`select r.id, r.airline_id, r.origin || '-' || r.dest as name from public.routes r join public.airlines al on al.id = r.airline_id
    where r.world_id = $1 and r.status = 'open' and not al.is_ai and al.status = 'active' and exists (select 1 from public.rotations ro where ro.route_id = r.id)
      and exists (select 1 from public.routes o join public.route_plans p on p.route_id = o.id and p.network
                   where o.airline_id = r.airline_id and o.status = 'open' and o.id <> r.id and (r.origin in (o.origin, o.dest) or r.dest in (o.origin, o.dest)))
    order by r.id limit 40`, [W]);
  const res = []; let none = 0, ms = 0;
  for (const r of rts) {
    const t0 = Date.now();
    const x = await one(`select public.connection_quote($1, $2)`, [r.airline_id, r.id]);
    ms = Math.max(ms, Date.now() - t0);
    if (x.none) { none++; continue; }
    const o = Object.fromEntries(x.options.map((y) => [y.key, y]));
    const best = x.options.reduce((a, b) => (Number(b.total) > Number(a.total) ? b : a));
    const worst = x.options.reduce((a, b) => (Number(b.total) < Number(a.total) ? b : a));
    res.push({ route: r.name, now: x.now ?? 'own', best: best.key, 'best over worst %': +(100 * (best.total - worst.total) / Math.max(1, worst.total)).toFixed(2),
      'best over now %': +(100 * (best.total - (o[x.now] ?? o.nonstop).total) / Math.max(1, (o[x.now] ?? o.nonstop).total)).toFixed(2),
      'feed: this route %': +(100 * (o.feed.route - o.nonstop.route) / Math.max(1, o.nonstop.route)).toFixed(2),
      'feed: other routes %': +(100 * (o.feed.others - o.nonstop.others) / Math.max(1, o.nonstop.others)).toFixed(2),
      connecting: Number(o.feed.connecting), 'turned away, feed': Number(o.feed.turned_away), 'nonstop only': Number(o.nonstop.turned_away),
      ...(o.deep ? { 'deep: total %': +(100 * (o.deep.total - o.nonstop.total) / Math.max(1, o.nonstop.total)).toFixed(2), 'deep connecting': Number(o.deep.connecting) } : {}),
      'feed: total %': +(100 * (o.feed.total - o.nonstop.total) / Math.max(1, o.nonstop.total)).toFixed(2), 'balanced: total %': +(100 * (o.balanced.total - o.nonstop.total) / Math.max(1, o.nonstop.total)).toFixed(2), 'locals: total %': +(100 * (o.locals.total - o.nonstop.total) / Math.max(1, o.nonstop.total)).toFixed(2) });
  }
  console.log(`connection settings on ${rts.length} player routes with a partner selling connections: ${none} with no connection to sell; slowest quote ${ms} ms`);
  console.table(res);
  const med = (k) => { const v = res.map((x) => x[k]).sort((a, b) => a - b); return v.length ? v[Math.floor(v.length / 2)] : null; };
  console.log('best setting:', JSON.stringify(res.reduce((m, x) => ({ ...m, [x.best]: (m[x.best] ?? 0) + 1 }), {})),
    '| best over worst, middle route', med('best over worst %'), '%, largest', Math.max(0, ...res.map((x) => x['best over worst %'])), '% of four weeks\' ticket money');
}
// --rival-report <file>: routes by who else flies their city pair, over the whole run and its last 28 days (the answer
// to a rival, closing list item 5). Ticket money, travellers and seats from the score table (every flown flight week,
// local travellers); result and fare paid from the last 28 days of route_daily; a fare against the pair's reference
// fare at the world's fare level; the cost of a seat = flying and aircraft cost over the seats flown.
if (arg('--rival-report', '')) {
  const day = +(await q(`select game_day from public.worlds where id = $1`, [W]))[0].game_day;
  const rows = await q(`with pr as (
      select r.id, al.is_ai, al.code, least(r.origin, r.dest) a, greatest(r.origin, r.dest) b, r.status, r.opened_day
        from public.routes r join public.airlines al on al.id = r.airline_id where r.world_id = $1),
    pairs as (select a, b, count(*) filter (where not is_ai) np, count(*) filter (where is_ai) nb from pr group by a, b),
    sc as (select s.route_id, sum(s.earned) earned, sum(s.could) could, sum(s.q_e + s.q_b) pax, sum(s.cap_e + s.cap_b) seats, count(*) weeks
             from public.route_week_scores s group by s.route_id),
    rd as (select d.route_id, sum(d.revenue_inr - d.var_cost_inr - d.aircraft_cost_inr) res, sum(d.revenue_inr) rev,
                  sum(d.var_cost_inr + d.aircraft_cost_inr) cost, sum(d.seats_econ + d.seats_biz) seats, sum(d.pax_econ + d.pax_biz) pax
             from public.route_daily d where d.game_day > $2 - 28 group by d.route_id)
    select pr.code, pr.a, pr.b, pr.is_ai, pr.status, pr.opened_day, p.np::int np, p.nb::int nb,
           coalesce(sc.earned, 0)::float8 earned, coalesce(sc.could, 0)::float8 could, coalesce(sc.pax, 0)::float8 pax, coalesce(sc.seats, 0)::float8 seats,
           coalesce(sc.weeks, 0)::int weeks, coalesce(rd.res, 0)::float8 res28, coalesce(rd.rev, 0)::float8 rev28, coalesce(rd.cost, 0)::float8 cost28,
           coalesce(rd.seats, 0)::float8 seats28, coalesce(rd.pax, 0)::float8 pax28,
           (select m.ref_fare * w.fare_index from public.markets m, public.worlds w where m.a = pr.a and m.b = pr.b and w.id = $1)::float8 ref
      from pr join pairs p using (a, b) left join sc on sc.route_id = pr.id left join rd on rd.route_id = pr.id`, [W, day]);
  for (const r of rows) r.grp = r.is_ai ? (r.np > 0 ? 'computer-run, a player on its pair' : 'computer-run, no player on its pair')
    : r.nb > 0 ? 'player, against a computer-run airline' : r.np > 1 ? 'player, against another player only' : 'player, alone on its pair';
  fs.writeFileSync(arg('--rival-report'), JSON.stringify({ day, rows }));
  const sum = (v, k) => v.reduce((t, x) => t + x[k], 0);
  const out = [...new Set(rows.map((r) => r.grp))].sort().map((g) => {
    const v = rows.filter((r) => r.grp === g), f = v.filter((r) => r.pax28 > 0);
    return { routes: g, n: v.length, closed: v.filter((r) => r.status === 'closed').length,
      'tickets Rs cr': Math.round(sum(v, 'earned') / 1e7), 'load %': Math.round(100 * sum(v, 'pax') / Math.max(1, sum(v, 'seats'))),
      'of could %': +(100 * sum(v, 'earned') / Math.max(1, sum(v, 'could'))).toFixed(1),
      'fare / reference, 28d': +(sum(f, 'rev28') / Math.max(1, f.reduce((t, x) => t + x.pax28 * x.ref, 0))).toFixed(2),
      'result 28d Rs cr': +(sum(v, 'res28') / 1e7).toFixed(1), 'losing, 28d': v.filter((r) => r.res28 < 0).length,
      'fare under seat cost': f.filter((r) => r.rev28 / r.pax28 < r.cost28 / Math.max(1, r.seats28)).length,
      'under half of it': f.filter((r) => r.rev28 / r.pax28 < 0.5 * r.cost28 / Math.max(1, r.seats28)).length };
  });
  console.log(`routes by who else flies their pair, day ${day} (way ${arg('--allrm', 'each its own')}, follow gap ${arg('--follow-gap', 'as shipped')})`);
  console.table(out);
}
// --sales-levels: the week-by-week rows kept for connections, city pairs and the world (0076): how many a game week
// writes and what they weigh, and the world's travellers by what became of them over the whole run
if (process.argv.includes('--sales-levels') && (await q(`select to_regclass('public.market_week_history') is not null as y`))[0].y) {
  const last = (await q(`select max(sell_week)::int as w from public.world_week_history where world_id = $1`, [W]))[0].w;
  console.log(`week-by-week rows kept (0076), day ${DAYS}; the last week of selling is ${last}`);
  console.table(await q(`
    select t.name, t.rows::int as rows, t.last_week::int as rows_last_week, pg_size_pretty(pg_total_relation_size(('public.' || t.name)::regclass)) as size,
           round(pg_total_relation_size(('public.' || t.name)::regclass)::numeric / nullif(t.rows, 0)) as bytes_a_row
      from (select 'route_week_history' as name, (select count(*) from public.route_week_history) as rows, (select count(*) from public.route_week_history where sell_week = $1) as last_week
            union all select 'connection_week_history', (select count(*) from public.connection_week_history), (select count(*) from public.connection_week_history where sell_week = $1)
            union all select 'market_week_history', (select count(*) from public.market_week_history), (select count(*) from public.market_week_history where sell_week = $1)
            union all select 'world_week_history', (select count(*) from public.world_week_history), (select count(*) from public.world_week_history where sell_week = $1)) t`, [last]));
  console.table(await q(`
    select count(distinct (a, b))::int as pairs, count(distinct (a, b)) filter (where routes = 0)::int as by_connection_only,
           round(sum(look_b + look_l + look_u)) as looked, round(sum(ns_b + ns_l + ns_u)) as nonstop, round(sum(cx_b + cx_l + cx_u)) as connection,
           round(sum(out_b + out_l + out_u)) as outside, round(sum(none_b + none_l + none_u)) as nothing, round(sum(away_b + away_l + away_u)) as no_seat,
           round(sum(extra_b + extra_l + extra_u)) as on_top,
           round((100 * sum(extra_b + extra_l + extra_u) / nullif(sum(look_b + look_l + look_u), 0))::numeric, 2) as on_top_pct_of_looked,
           round((100 * sum(extra_b + extra_l + extra_u) / nullif(sum(case when routes > 0 then ns_b + ns_l + ns_u end), 0))::numeric, 2) as on_top_pct_of_nonstop
      from public.market_week_history where world_id = $1`, [W]));
  console.log('the same on city pairs that have both a nonstop and a connection');
  console.table(await q(`
    select count(distinct (a, b))::int as pairs, round(sum(look_b + look_l + look_u)) as looked, round(sum(ns_b + ns_l + ns_u)) as nonstop,
           round(sum(cx_b + cx_l + cx_u)) as connection, round(sum(extra_b + extra_l + extra_u)) as on_top,
           round((100 * sum(extra_b + extra_l + extra_u) / nullif(sum(look_b + look_l + look_u), 0))::numeric, 2) as on_top_pct_of_looked
      from public.market_week_history m where m.world_id = $1 and m.routes > 0
       and exists (select 1 from public.market_week_history x where x.world_id = m.world_id and x.a = m.a and x.b = m.b and x.cx_b + x.cx_l + x.cx_u > 0)`, [W]));
  // 0082: which fare sold how many seats. How many lines a week of selling leaves, what they weigh, whether each fare
  // times its seats is the ticket money, and how far the fare of a week's first step stands from the fares of its other
  // six (flight weeks less than rm_near_weeks out; Saver fares, weighted by the seats each sold)
  if ((await q(`select to_regclass('public.route_week_fares') is not null as y`))[0].y) {
    console.log('fare-by-fare lines (0082)');
    console.table(await q(`
      select (select count(*) from public.route_week_fares)::int as lines, (select count(*) from public.route_week_fares where sell_week = $1)::int as lines_last_week,
             pg_size_pretty(pg_total_relation_size('public.route_week_fares')) as size,
             round(pg_total_relation_size('public.route_week_fares')::numeric / nullif((select count(*) from public.route_week_fares), 0)) as bytes_a_line`, [last]));
    console.table(await q(`
      with g as (
        select f.route_id, f.week, f.sell_week, count(*)::int as lines, sum(f.steps)::int as steps,
               sum((coalesce(f.fare_s, 0)::float8 * f.n_s + f.fare_f::float8 * f.n_f + coalesce(f.fare_b, 0)::float8 * f.n_b) * f.fxm + f.money_cx) as priced,
               sum(f.n_s + f.n_f + f.n_b + f.n_cx)::float8 as seats
          from public.route_week_fares f group by 1, 2, 3)
      select case when al.is_ai then 'computer-run' else 'players' end as who, case when g.week - g.sell_week < 16 then 'inside 16 weeks' else '16 weeks or more out' end as when_,
             count(*)::int as weeks_of_selling, round(avg(g.lines), 2) as lines_each, round(100.0 * count(*) filter (where g.lines = 1) / count(*), 1) as one_line_pct,
             max(g.lines) as most, round(sum(g.seats)) as seats,
             max(abs(g.priced - (h.rev_e + h.rev_b)) / greatest(1, h.rev_e + h.rev_b)) as money_gap,
             max(abs(g.seats - (h.b_bs + h.b_bf + h.b_ls + h.b_lf + h.b_us + h.b_uf + h.b_bb + h.b_cb + h.b_cl + h.b_cu)) / greatest(1, g.seats)) as seats_gap
        from g join public.route_week_history h on h.route_id = g.route_id and h.week = g.week and h.sell_week = g.sell_week
        join public.routes r on r.id = g.route_id join public.airlines al on al.id = r.airline_id
       where r.world_id = $1 group by 1, 2 order by 1, 2`, [W]));
    console.log('a fare on sale in the first step of a week only, against the fares of its other steps (Saver, where both sold; flight weeks inside 16 weeks)');
    console.table(await q(`
      with g as (
        select f.route_id, f.week, f.sell_week,
               sum(f.fare_s::float8 * f.n_s) filter (where f.step = 1 and f.steps = 1) / nullif(sum(f.n_s) filter (where f.step = 1 and f.steps = 1), 0) as first,
               sum(f.fare_s::float8 * f.n_s) filter (where f.step > 1) / nullif(sum(f.n_s) filter (where f.step > 1), 0) as rest,
               sum(f.n_s)::float8 as n_s, sum(f.n_s) filter (where f.step = 1 and f.steps = 1)::float8 as n_first, count(*)::int as lines
          from public.route_week_fares f where f.week - f.sell_week < 16 and f.fare_s is not null and f.n_s > 0 group by 1, 2, 3)
      select case when al.is_ai then 'computer-run' else 'players' end as who, count(*)::int as weeks_of_selling,
             round(100.0 * count(*) filter (where g.first is null or g.rest is null) / count(*), 1) as nothing_to_compare_pct,
             round(100.0 * count(*) filter (where abs(g.first / g.rest - 1) > 0.05) / count(*), 1) as first_step_5pct_off,
             round(100.0 * count(*) filter (where abs(g.first / g.rest - 1) > 0.10) / count(*), 1) as first_step_10pct_off,
             round(100.0 * count(*) filter (where g.first / g.rest - 1 > 0.10) / count(*), 1) as dearer_by_10pct,
             round(100.0 * count(*) filter (where g.first / g.rest - 1 < -0.10) / count(*), 1) as cheaper_by_10pct,
             round((100 * sum(g.n_first) filter (where abs(g.first / g.rest - 1) > 0.10) / sum(g.n_s))::numeric, 2) as saver_seats_at_such_a_first_step_pct,
             round((100 * (percentile_cont(0.5) within group (order by g.first / g.rest) filter (where g.first is not null and g.rest is not null) - 1))::numeric, 1) as middle_gap_pct
        from g join public.routes r on r.id = g.route_id join public.airlines al on al.id = r.airline_id
       where r.world_id = $1 group by 1 order by 1`, [W]));
  }
  const gaps = (await q(`
    select max(abs(look_b + extra_b - (ns_b + cx_b + out_b + none_b + away_b)) / greatest(1, look_b)) as b,
           max(abs(look_l + extra_l - (ns_l + cx_l + out_l + none_l + away_l)) / greatest(1, look_l)) as l,
           max(abs(look_u + extra_u - (ns_u + cx_u + out_u + none_u + away_u)) / greatest(1, look_u)) as u, min(least(away_b, away_l, away_u)) as away_low
      from public.market_week_history where world_id = $1`, [W]))[0];
  console.log('everyone who looked is accounted for: largest gap by type', gaps);
  const rt = (await q(`
    with r as (select least(ro.origin, ro.dest) as a, greatest(ro.origin, ro.dest) as b, h.week, h.sell_week, sum(h.b_bs + h.b_bf + h.b_bb + h.b_ls + h.b_lf + h.b_us + h.b_uf)::float8 as n,
                      sum(h.b_cb + h.b_cl + h.b_cu)::float8 as cx
                 from public.route_week_history h join public.routes ro on ro.id = h.route_id where ro.world_id = $1 group by 1, 2, 3, 4)
    select count(*)::int as rows, count(m.a)::int as found, max(abs(r.n - (m.ns_b + m.ns_l + m.ns_u)) / greatest(1, r.n)) as largest_gap, sum(r.cx) as cx_on_routes,
           (select 2 * sum(c.bk_b + c.bk_l + c.bk_u) from public.connection_week_history c join public.airlines al on al.id = c.airline_id where al.world_id = $1) as cx_journeys_twice
      from r left join public.market_week_history m on m.world_id = $1 and m.a = r.a and m.b = r.b and m.week = r.week and m.sell_week = r.sell_week`, [W]))[0];
  console.log('routes against city pairs, and journeys against routes', rt);
}
// --saver-trial (16 Dec 2026; spec 14.70): from the season's last day, eight more weeks played twice, each rolled back, with
// nothing random and no simulated player acting, so the only difference is the rule: Saver closing as it is today (players
// 7 days before the flight, computer-run airlines 7, or 14 if full service), and Saver never closing for anybody.
if (process.argv.includes('--saver-trial')) {
  const nxt = Number(await one(`select (game_day + 6) / 7 + 1 from public.worlds where id = $1`, [W]));
  const TODAY = `update public.airline_rm n set saver_days = 7 from public.airlines a where a.id = n.airline_id and a.world_id = '${W}' and not a.is_ai;
    delete from public.airline_rm n using public.airlines a where a.id = n.airline_id and a.world_id = '${W}' and a.is_ai;`;
  const NEVER = `update public.airline_rm n set saver_days = 0 from public.airlines a where a.id = n.airline_id and a.world_id = '${W}';
    insert into public.airline_rm (airline_id, policy, overbook, saver_days, pricing)
      select a.id, 'balanced', 'standard', 0, 'autopilot' from public.airlines a where a.world_id = '${W}' and a.is_ai on conflict (airline_id) do nothing;`;
  const WEEKS = 8;
  const arm = async (pre) => {
    await db.exec('begin');
    try {
      await db.exec(`update public.game_params set num = 0 where key in ('demand_noise_sd', 'event_fuel_prob_day', 'event_fx_prob_day',
        'event_engine_prob_day', 'ground_prob_day', 'event_duty_prob_day', 'event_airport_prob_day', 'event_airspace_prob_day', 'late_delivery_prob');
        delete from public.world_params where world_id = '${W}' and key like 'event_%';`);
      await db.exec(pre);
      await db.exec(`select setseed(0.31)`);
      for (let i = 0; i < 7 * WEEKS; i++) await q(`select game.run_day($1)`, [W]);
      // flight weeks flown inside the trial whose last three weeks of selling were all inside it
      return await q(`
        select h.route_id, al.is_ai, coalesce(ba.style, 'player') as style, h.week::int as week, x.seats_e::float8 as seats, x.flown_e::float8 as flown,
               coalesce(x.spill, 0)::float8 as spill, m.ref_fare::float8 as ref,
               sum(h.rev_e + h.rev_b)::float8 as rev, sum(h.rev_cx)::float8 as rev_cx,
               sum(h.b_bs + h.b_ls + h.b_us)::float8 as n_s, sum(h.b_bf + h.b_lf + h.b_uf)::float8 as n_f,
               sum(h.b_bs + h.b_bf)::float8 as n_biz, sum(h.b_ls + h.b_lf)::float8 as n_lei, sum(h.b_us + h.b_uf)::float8 as n_bud,
               sum(h.b_cb + h.b_cl + h.b_cu)::float8 as n_cx, sum(h.lost)::float8 as lost,
               sum(h.rev_e + h.rev_b) filter (where h.week - h.sell_week <= 1)::float8 as rev_last2,
               sum(h.b_bs + h.b_ls + h.b_us + h.b_bf + h.b_lf + h.b_uf) filter (where h.week - h.sell_week <= 1)::float8 as n_last2,
               sum(h.lost) filter (where h.week - h.sell_week <= 1)::float8 as lost_last2
          from public.route_week_history h join public.routes r on r.id = h.route_id join public.airlines al on al.id = r.airline_id
          left join public.bot_airlines ba on ba.code = al.code and al.is_ai
          join public.route_weeks x on x.route_id = h.route_id and x.week = h.week
          join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
         where r.world_id = $1 and h.sell_week >= $2 and h.week between $2 + 2 and $2 + ${WEEKS - 1} and x.flown_e is not null and x.seats_e > 0
         group by 1, 2, 3, 4, 5, 6, 7, 8`, [W, nxt]);
    } finally { await db.exec('rollback'); }
  };
  const A = await arm(TODAY), B = await arm(NEVER);
  const key = (x) => x.route_id + ':' + x.week, bm = new Map(B.map((x) => [key(x), x]));
  const pairs = A.filter((a) => bm.has(key(a))).map((a) => ({ a, b: bm.get(key(a)) }));
  const sum = (l, f) => l.reduce((t, x) => t + f(x), 0), pc = (x) => (100 * x).toFixed(2) + '%';
  const line = (name, l) => {
    if (!l.length) return;
    const S = (f) => [sum(l, (p) => f(p.a)), sum(l, (p) => f(p.b))];
    const [ra, rb] = S((x) => x.rev + x.rev_cx), [la, lb] = S((x) => x.rev_last2), [na, nb] = S((x) => x.n_last2), [fa, fb] = S((x) => x.flown), [st] = S((x) => x.seats);
    const [sa, sb] = S((x) => x.n_s), [xa, xb] = S((x) => x.n_f), [ta, tb] = S((x) => x.lost_last2), [pa, pb] = S((x) => x.spill);
    const [ba_, bb_] = S((x) => x.n_biz), [ua, ub] = S((x) => x.n_bud);
    const better = l.filter((p) => p.b.rev + p.b.rev_cx > (p.a.rev + p.a.rev_cx) * 1.0005).length, worse = l.filter((p) => p.b.rev + p.b.rev_cx < (p.a.rev + p.a.rev_cx) * 0.9995).length;
    console.log(`  ${name}: ${l.length} flight weeks, ${new Set(l.map((p) => p.a.route_id)).size} routes`);
    console.log(`    ticket money booked in the trial, Rs crore: closing ${(ra / 1e7).toFixed(2)}, never closing ${(rb / 1e7).toFixed(2)} (${pc(rb / ra - 1)}); flight weeks better ${better}, worse ${worse}, same ${l.length - better - worse}`);
    console.log(`    the last two weeks of selling: money ${(la / 1e7).toFixed(2)} against ${(lb / 1e7).toFixed(2)} (${pc(lb / la - 1)}); travellers ${Math.round(na)} against ${Math.round(nb)} (${pc(nb / na - 1)}); `
      + `average fare ${Math.round(la / na)} against ${Math.round(lb / nb)}; turned away ${Math.round(ta)} against ${Math.round(tb)}`);
    console.log(`    seats filled ${pc(fa / st)} against ${pc(fb / st)}; found the flight full ${Math.round(pa)} against ${Math.round(pb)}; Saver seats ${Math.round(sa)} against ${Math.round(sb)}, Flexi ${Math.round(xa)} against ${Math.round(xb)}; `
      + `business travellers ${Math.round(ba_)} against ${Math.round(bb_)}, budget ${Math.round(ua)} against ${Math.round(ub)}`);
  };
  console.log(`Saver closing against never closing, flight weeks ${nxt + 2} to ${nxt + WEEKS - 1}, the same ${WEEKS} weeks played twice (nothing random, nobody acting):`);
  line('players', pairs.filter((p) => !p.a.is_ai));
  line('computer-run, closing 7 days out', pairs.filter((p) => p.a.is_ai && !/^full service/i.test(p.a.style)));
  line('computer-run, full service (closing 14 days out)', pairs.filter((p) => p.a.is_ai && /^full service/i.test(p.a.style)));
  line('everybody', pairs);
  const full = (l) => l.filter((p) => p.a.flown / p.a.seats >= 0.9), thin = (l) => l.filter((p) => p.a.flown / p.a.seats < 0.7);
  line('everybody, flight weeks 90% full or more with closing', full(pairs));
  line('everybody, flight weeks under 70% full with closing', thin(pairs));
  if (arg('--saver-trial-dump', '')) fs.writeFileSync(arg('--saver-trial-dump'), JSON.stringify(pairs));
}
// --fill-dump <file>: every flown flight week and each of its weeks of selling, to see where a flight week fills, or
// stays empty, inside one week of selling (the question of one fare a week against re-pricing inside the week)
if (arg('--fill-dump', '')) {
  const fw = await q(`
    select al.code, al.is_ai, r.origin, r.dest, x.week::int as week, x.seats_e::float8 as seats_e, x.seats_b::float8 as seats_b,
           x.flown_e::float8 as flown_e, x.flown_b::float8 as flown_b, coalesce(x.spill, 0)::float8 as spill, m.ref_fare::float8 as ref_fare
      from public.route_weeks x join public.airlines al on al.id = x.airline_id join public.routes r on r.id = x.route_id
      join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
     where x.world_id = $1 and x.flown_e is not null and x.seats_e > 0`, [W]);
  const hs = await q(`
    select al.code, r.origin, r.dest, h.week::int as week, h.sell_week::int as sell_week, h.price_s, h.price_f, h.seats_e::float8 as seats_e, h.over_e::float8 as over_e,
           (h.b_bs + h.b_ls + h.b_us)::float8 as bk_s, (h.b_bf + h.b_lf + h.b_uf)::float8 as bk_f, h.b_bb::float8 as bk_b, (h.b_cb + h.b_cl + h.b_cu)::float8 as bk_cx,
           (h.t_be + h.t_l + h.t_u + h.t_cx)::float8 as tot_e, (h.rev_e + h.rev_b)::float8 as rev, h.rev_cx::float8 as rev_cx, h.bid_e::float8 as bid_e,
           h.lost::float8 as lost, h.saver_open, h.rival_low
      from public.route_week_history h join public.routes r on r.id = h.route_id join public.airlines al on al.id = r.airline_id
      join public.route_weeks x on x.route_id = h.route_id and x.week = h.week
     where r.world_id = $1 and x.flown_e is not null and x.seats_e > 0`, [W]);
  fs.writeFileSync(arg('--fill-dump'), JSON.stringify({ days: DAYS, fw, hs }));
  console.log(`fill dump: ${fw.length} flown flight weeks, ${hs.length} weeks of selling`);
}
if (process.argv.includes('--fingerprint')) {
  const fp = (await q(`with rw as (
      select al.code || ':' || rt.origin || '-' || rt.dest || ':' || w.week || ':' ||
             (select string_agg(round(j.value::numeric, 2)::text, ',' order by j.key) from jsonb_each_text(to_jsonb(w) - 'route_id' - 'airline_id' - 'world_id') j
               where j.value ~ '^-?[0-9]+(\\.[0-9]+)?(e[-+]?[0-9]+)?$') as x
        from public.route_weeks w join public.routes rt on rt.id = w.route_id join public.airlines al on al.id = w.airline_id where w.world_id = $1
         -- from 0054 flown flight weeks are kept: hash the weeks the old rule kept (13 flown weeks back), so the hash can be compared
         and w.week >= game.week_of((select game_day from public.worlds where id = $1)) - (select num from public.game_params where key = 'rm_history_weeks')::int),
    ad as (
      select al.code || ':' || d.game_day || ':' ||
             (select string_agg(round(j.value::numeric, 0)::text, ',' order by j.key) from jsonb_each_text(to_jsonb(d) - 'airline_id') j
               where j.value ~ '^-?[0-9]+(\\.[0-9]+)?(e[-+]?[0-9]+)?$') as x
        from public.airline_daily d join public.airlines al on al.id = d.airline_id where al.world_id = $1)
    select (select md5(string_agg(x, '|' order by x)) from rw) as weeks, (select count(*) from rw) as nw,
           (select md5(string_agg(x, '|' order by x)) from ad) as days, (select count(*) from ad) as nd`, [W]))[0];
  console.log(`fingerprint weeks ${fp.weeks} (${fp.nw}) days ${fp.days} (${fp.nd})`);
  process.exit(0);
}
console.log('cost per seat-km by component, last 364 days');
console.table(await q(`select al.name, round(sum(d.ask) / nullif(sum(d.flights), 0) / nullif((select avg(x.seats_econ + x.seats_biz) from public.aircraft x where x.airline_id = al.id), 0)) stage_km,
  ${['c_fuel', 'c_rent', 'c_crew', 'c_maint', 'c_airport', 'c_slots', 'c_dist', 'c_overhead', 'c_marketing', 'c_other', 'c_depr'].map((c) => `round(sum(d.${c}) / nullif(sum(d.ask), 0), 2) ${c.slice(2)}`).join(', ')},
  round(sum(d.cancelled) / nullif(sum(d.flights + d.cancelled), 0), 3) cxl
  from public.airlines al join public.airline_daily d on d.airline_id = al.id and d.game_day > ${DAYS} - 364 group by al.id order by al.is_ai, al.name`));
const slots = await q(`with mv as (select z.iata, sum(z.m) moves from (select r.origin iata, ro.weekly_trips * 2 / 7.0 m from public.routes r join public.rotations ro on ro.route_id = r.id where r.status = 'open'
  union all select r.dest, ro.weekly_trips * 2 / 7.0 from public.routes r join public.rotations ro on ro.route_id = r.id where r.status = 'open') z group by 1)
  select ap.iata, round(mv.moves) moves, ap.slot_cap, round(mv.moves / (ap.slot_cap * ${SCALE}), 2) util from mv join public.airports ap on ap.iata = mv.iata where ap.slot_cap is not null order by util desc limit 6`);
console.table(slots);
const fares = await q(`select m.a || '-' || m.b mkt, round(avg(r.fare_econ::numeric / m.ref_fare) filter (where al.is_ai), 2) bots, round(avg(r.fare_econ::numeric / m.ref_fare) filter (where not al.is_ai), 2) players,
  count(*) filter (where not al.is_ai) n_players from public.routes r join public.airlines al on al.id = r.airline_id join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
  where r.status = 'open' and exists (select 1 from public.rotations ro where ro.route_id = r.id) group by 1 order by sum(m.n_biz + m.n_lei + m.n_bud) desc limit 8`);
console.table(fares);
console.log('routes computer-run airlines started and gave up to contest players');
console.table(await q(`select a.name, count(*) filter (where n.body like '%starts flying%')::int started, count(*) filter (where n.body like '%stops flying%')::int gave_up,
  (select count(*)::int from public.routes r where r.airline_id = a.id and r.status = 'open' and game.bot_entered(a.id, r.origin, r.dest)) open_now
  from public.airlines a left join public.news n on n.airline_id = a.id and n.kind = 'route' and not n.private
  where a.is_ai group by a.id, a.name order by a.name`));
console.log('engine log:', await q(`select game_day, message from game.engine_log limit 5`));
if (arg('--save', null)) { const b = await db.dumpDataDir('gzip'); fs.writeFileSync(arg('--save'), Buffer.from(await b.arrayBuffer())); }
process.exit(0);
