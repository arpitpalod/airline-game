// Local migration test: runs every migration in an in-memory Postgres, then the checks.
// Usage: node run.mjs ../../supabase/migrations [--perf]
import { PGlite } from '@electric-sql/pglite';
import fs from 'fs';
import { checks2a } from './checks_2a.mjs';
import { checks2b } from './checks_2b.mjs';
import { checks2c } from './checks_2c.mjs';
import { checks2d } from './checks_2d.mjs';
import { checks3 } from './checks_3.mjs';
import { checks4 } from './checks_4.mjs';
import { checks5 } from './checks_5.mjs';
import { checks6 } from './checks_6.mjs';
import { checks7 } from './checks_7.mjs';
import { checks8 } from './checks_8.mjs';
import { checks9 } from './checks_9.mjs';
import { checks10 } from './checks_10.mjs';
import { checks11 } from './checks_11.mjs';
import { checks12 } from './checks_12.mjs';
import { checks13 } from './checks_13.mjs';
import { checks14 } from './checks_14.mjs';
import { checks15 } from './checks_15.mjs';
import { checks16 } from './checks_16.mjs';
import { checks17 } from './checks_17.mjs';
import { checks18 } from './checks_18.mjs';
import { checks19 } from './checks_19.mjs';
import { checks20 } from './checks_20.mjs';
import { checks21 } from './checks_21.mjs';
import { checks22 } from './checks_22.mjs';
import { checks23 } from './checks_23.mjs';
import { checks24 } from './checks_24.mjs';
import { checks25 } from './checks_25.mjs';
import { checks26 } from './checks_26.mjs';
import { checks27 } from './checks_27.mjs';
import { checks28 } from './checks_28.mjs';
import { checks29 } from './checks_29.mjs';
import { checks30 } from './checks_30.mjs';
import { checks31 } from './checks_31.mjs';
import { checks32 } from './checks_32.mjs';
import { checks33 } from './checks_33.mjs';
import { checks34 } from './checks_34.mjs';
import { checks35 } from './checks_35.mjs';
import { checks36 } from './checks_36.mjs';
import { checks37 } from './checks_37.mjs';
import { checks38 } from './checks_38.mjs';
import { checks39 } from './checks_39.mjs';
import { checks40 } from './checks_40.mjs';
import { checks41 } from './checks_41.mjs';
import { checks42 } from './checks_42.mjs';
import { checks43 } from './checks_43.mjs';
import { checks44 } from './checks_44.mjs';
import { checks45 } from './checks_45.mjs';
import { checks46 } from './checks_46.mjs';
import { checks47 } from './checks_47.mjs';
import { checks48 } from './checks_48.mjs';
import { checks49 } from './checks_49.mjs';
import { checks50 } from './checks_50.mjs';
import { checks51 } from './checks_51.mjs';
import { checks52 } from './checks_52.mjs';
import { checks53 } from './checks_53.mjs';
import { checks54 } from './checks_54.mjs';
import { checks55 } from './checks_55.mjs';
import { checks56 } from './checks_56.mjs';
import { checks57 } from './checks_57.mjs';
import { checks58 } from './checks_58.mjs';
import { checks59 } from './checks_59.mjs';
import { checks60 } from './checks_60.mjs';
import { checks65 } from './checks_65.mjs';
import { checks61 } from './checks_61.mjs';
import { checks62 } from './checks_62.mjs';
import { checks63 } from './checks_63.mjs';
import { checks64 } from './checks_64.mjs';
import { checks66 } from './checks_66.mjs';

const dir = process.argv[2];
const db = new PGlite();
// Stand-ins for Supabase's roles and auth schema. auth.uid() reads the request claims, as Supabase's does.
await db.exec(`
  create role anon; create role authenticated; create role service_role;
  create schema auth;
  create table auth.users (id uuid primary key);
  create function auth.uid() returns uuid language sql stable as $$
    select (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid $$;
  grant usage on schema auth to authenticated, anon;
`);
for (const f of fs.readdirSync(dir).filter((x) => x.endsWith('.sql')).sort()) {
  const t0 = Date.now();
  try { await db.exec(fs.readFileSync(`${dir}/${f}`, 'utf8')); console.log('ok', f, Date.now() - t0, 'ms'); }
  catch (e) { console.log('FAIL', f, e.message); process.exit(1); }
}

// Migration 0018 opens a fresh Test World. The older checks expect World 1 alone: note what 0018 made, then remove it.
const freshTestWorld = (await db.query(`select w.status, w.speed::float, w.prelaunch_weeks, w.pilots, w.max_airlines, s.invite_code
  from public.worlds w join public.world_secrets s on s.world_id = w.id where w.name = 'Test World'`)).rows[0];
await db.exec(`delete from public.worlds where name = 'Test World'`);
// The checks written before migration 0013 expect the flat pilot cost per aircraft: their worlds run without pilots.
await db.exec(`update public.worlds set pilots = false; alter table public.worlds alter column pilots set default false;`);
// The checks written before migration 0018 run without a pre-launch: airlines fly from day 1.
await db.exec(`update public.worlds set prelaunch_weeks = 0; alter table public.worlds alter column prelaunch_weeks set default 0;
  update public.airlines set first_flight_day = 1;`);
// and with the game values they were written for; checks_8 puts back the values 0018 set
const weekParams = (await db.query(`select key, num::float from public.game_params where key in ('wet_lead_days', 'season_start_month', 'tick_max_days')`)).rows;
await db.exec(`update public.game_params set num = case key when 'wet_lead_days' then 13 when 'season_start_month' then 4 else 30 end
  where key in ('wet_lead_days', 'season_start_month', 'tick_max_days');
  alter table public.airlines disable trigger airlines_first_flight; alter table public.aircraft disable trigger aircraft_week_start;`);
// The checks written before migration 0019 run in worlds with daily fares (no selling ahead); checks_9 makes its own.
await db.exec(`update public.worlds set selling = false; alter table public.worlds alter column selling set default false;`);
// ... and with computer-run airlines that neither fight nor explore (0021); checks_11 switches them on
await db.exec(`update public.bot_airlines set aggression = 0; update public.game_params set num = 0 where key = 'bot_explore_prob';
  create table public.bot_strategy_mix_0021 as select * from public.bot_strategy_mix;
  delete from public.bot_strategy_mix;
  insert into public.bot_strategy_mix select code, case code when 'SRW' then 'top' when 'KOL' then 'fill' when 'BLB' then 'follow' else 'balanced' end, 1
    from public.bot_airlines;`);   // one way each, as in 0020
// The checks written before migration 0022 run with one growth rate, no festivals or events, and a world start that leaves
// the first week to the scheduler; checks_12 puts them back.
await db.exec(`update public.game_params set num = case key when 'growth_year_intl' then (select num from public.game_params where key = 'growth_year') else 0 end
    where key in ('growth_year_intl', 'start_first_week');
  create table public.demand_events_0022 as select * from public.demand_events;
  delete from public.demand_events;`);
// The checks written before migration 0025 run with currency swings as before and fights at the 0024 fares; checks_15 puts
// the 0025 values back.
const z5Params = (await db.query(`select key, num::float from public.game_params where key in ('event_fx_prob_day', 'bot_fight_random')`)).rows;
await db.exec(`update public.game_params set num = case key when 'event_fx_prob_day' then 0.003 else 0 end
  where key in ('event_fx_prob_day', 'bot_fight_random');`);
// The checks written before migration 0024 run with the old disruption rates, computer-run airlines with no cost floor and
// fights that fill every seat, and fares that ignore fuel; checks_14 puts the 0024 values back. (Since 0042 they plan with
// the current planner: the old one-route-per-aircraft planner is gone.)
const y1Params = (await db.query(`select key, num::float from public.game_params where key in ('ground_prob_day', 'event_fuel_prob_day',
  'event_engine_prob_day', 'bot_drop_min_days', 'bot_sell_floor_lf', 'bot_fight_follow', 'fuel_pass')`)).rows;
await db.exec(`update public.game_params set num = case key when 'ground_prob_day' then 0.004 when 'event_fuel_prob_day' then 0.004
    when 'event_engine_prob_day' then 0.002 when 'bot_drop_min_days' then 364 else 0 end
  where key in ('ground_prob_day', 'event_fuel_prob_day', 'event_engine_prob_day', 'bot_drop_min_days',
                'bot_sell_floor_lf', 'bot_fight_follow', 'fuel_pass');`);

// The checks written before migration 0041 run without gems (hidden demand); checks_29 switches them on.
await db.exec(`update public.game_params set num = 0 where key = 'gems_on'`);

// The checks written before migration 0028 run without the newer shocks (airport and airspace closures, late deliveries)
// and without seat limits between countries; checks_18 puts the 0028 values back.
const w8Params = (await db.query(`select key, num::float from public.game_params where key in ('event_airport_prob_day',
  'event_airspace_prob_day', 'late_delivery_prob', 'seat_limit_mult')`)).rows;
await db.exec(`update public.game_params set num = 0 where key in ('event_airport_prob_day', 'event_airspace_prob_day',
  'late_delivery_prob', 'seat_limit_mult');`);

// The checks written before migration 0029 run with the full head office for every airline and the computer-run airlines
// of 0028 (thinning routes, fighting anywhere); checks_19 puts the 0029 values back.
const w9Params = (await db.query(`select key, num::float from public.game_params where key in ('overhead_min_share',
  'bot_concentrate', 'bot_defend_share')`)).rows;
await db.exec(`update public.game_params set num = case key when 'overhead_min_share' then 1 else 0 end
  where key in ('overhead_min_share', 'bot_concentrate', 'bot_defend_share');`);

// 0033: every action priced, region rules. Checks written before it run with the old prices: no compensation for an
// airline's own cancellations, no interest on cash, insurance or tax, leases broken for the deposit, free launches and
// ferry flights, unlimited wet leases at the full rate, hedges at today's price, computer-run airlines as before.
const W10 = { cancel_comp_1_inr: 0, cancel_comp_2_inr: 0, cancel_comp_3_inr: 0, cancel_fare_share: 0, cash_interest_year: 0,
  insurance_year: 0, tax_rate: 0, restart_score_mult: 0, lease_break_months: 3, route_launch_inr: 0, ferry_on: 0,
  wet_per_place: 999, wet_min_weeks: 0, wet_starter_mult: 2.2, hedge_expected: 0, bot_from_pool: 0, bot_equal_rules: 0 };
const w10Params = (await db.query(`select key, num::float from public.game_params where key = any($1)`, [Object.keys(W10)])).rows;
for (const [k, v] of Object.entries(W10)) await db.query(`update public.game_params set num = $1 where key = $2`, [v, k]);
await db.query(`delete from public.world_params where key = any($1)`, [Object.keys(W10).concat(['cash_interest_year', 'tax_rate'])]);

// 0047: the checks written before it run without delay costs and missed connections, and with one brand speed (the
// old brand_drift); checks_33 puts the 0047 values back.
const W11 = { delays_on: 0, brand_drift_up: 0.02, brand_drift_down: 0.02, brand_long_k: 0, brand_miss_k: 0, brand_target_smooth: 1 };
const w11Params = (await db.query(`select key, num::float from public.game_params where key = any($1)`, [Object.keys(W11)])).rows;
for (const [k, v] of Object.entries(W11)) await db.query(`update public.game_params set num = $1 where key = $2`, [v, k]);

// 0052: the checks written before it run the first RM engine (one fare a flight week, moved weekly) and sell 26 weeks
// ahead; checks_38 runs the second engine in worlds of its own.
await db.exec(`update public.worlds set rm = 'v1'; alter table public.worlds alter column rm set default 'v1';
  update public.game_params set num = 26 where key = 'sale_weeks';`);

// 0057: the checks written before it run with an autopilot that knows the market as the engine does and every market at
// the region's price sensitivity (the game before 0057); checks_43 sets its own values.
// 0064 switches that knowledge on: what the migrations ship is kept for checks_50, and the older checks stay as they were
// written (knowledge off unless a check sets it; price tests started by hand, ptest_auto 0, as 0063 built them).
const shipped64 = Object.fromEntries((await db.query(`select key, num::float from public.game_params
  where key in ('autopilot_skill', 'bot_skill', 'ps_market_sd', 'ptest_auto')`)).rows.map((r) => [r.key, r.num]));
await db.exec(`update public.game_params set num = case key when 'ps_market_sd' then 0 else 1 end
  where key in ('autopilot_skill', 'bot_skill', 'ps_market_sd')`);
await db.exec(`update public.game_params set num = 0 where key = 'ptest_auto'`);
// 0080: the older checks ask for the consultant's one-off report, as players did before firms; checks_63 hires them
await db.exec(`update public.game_params set num = 0 where key = 'consultant_needs_hire'`);

// 0058: the airlines of the checks written before it start as airlines did then: on autopilot, with standard
// overbooking and Saver closing 7 days out; checks_44 founds its own on the price list.
await db.exec(`alter table public.airline_rm alter column pricing set default 'autopilot', alter column overbook set default 'standard',
  alter column saver_days set default 7;
  update public.airline_rm set pricing = 'autopilot', overbook = 'standard', saver_days = 7;`);

let failed = 0;
const t = {
  db, freshTestWorld, weekParams, y1Params, z5Params, w8Params, w9Params, w10Params, w11Params, shipped64,
  q: async (s, p) => (await db.query(s, p)).rows,
  one: async (s, p) => Object.values((await db.query(s, p)).rows[0])[0],
  ok(name, cond, detail = '') { if (!cond) failed++; console.log(cond ? '  pass' : '  FAIL', name, detail); },
  async fails(name, sql, re) {
    try { await db.query(sql); failed++; console.log('  FAIL', name, '(no error)'); }
    catch (e) { const hit = re.test(e.message); if (!hit) failed++; console.log(hit ? '  pass' : '  FAIL', name, hit ? '' : e.message); }
  },
  as: (uid) => db.query(`select set_config('request.jwt.claims', $1, false)`,
    [uid ? JSON.stringify({ sub: uid, role: 'authenticated' }) : '']),
};

// --only 38[,37]: only those check files (after the setup above), for a quick loop while building
const only = process.argv.indexOf('--only');
if (only > 0) {
  for (const n of process.argv[only + 1].split(',')) await Object.values(await import(`./checks_${n}.mjs`))[0](t);
  console.log(failed ? `\n${failed} CHECK(S) FAILED` : '\nall checks passed');
  process.exit(failed ? 1 : 0);
}
await checks2a(t);
await checks2b(t, process.argv.includes('--perf'));
await checks2c(t);
await checks2d(t);
await checks30(t);   // 0044, in the same quiet setting as checks_2d (no pre-launch, no selling ahead)
await checks3(t);
await checks4(t);
await checks5(t);
await checks6(t);
await checks7(t);
await checks8(t);
await checks9(t);
await checks10(t);
await checks11(t);
await checks12(t);
await checks13(t);
await checks14(t);
await checks15(t);
await checks16(t);
await checks17(t);
await checks18(t);
await checks19(t);
await checks20(t);
await checks21(t);
await checks22(t);
await checks23(t);
await checks24(t);
await checks25(t);
await checks26(t);
await checks27(t);
await checks28(t);
await checks29(t);
await checks31(t);
await checks32(t);
await checks33(t);
await checks34(t);
await checks35(t);
await checks36(t);
await checks37(t);
await checks38(t);
await checks39(t);   // 0053, the data bank: reads only
await checks40(t);   // 0054, every flight week kept and its week-by-week history
await checks41(t);   // 0055, old week-by-week detail moves to files
await checks42(t);   // 0056, the score
await checks43(t);   // 0057, autopilot prices from what it has learned
await checks44(t);   // 0058, a new airline starts on a price list
await checks45(t);   // 0059, studies feed autopilot; markets as autopilot sees them
await checks46(t);   // 0060, the CEO's chair: capacity, score and why
await checks47(t);   // 0061, the CEO's chair: flight weeks, the picture and the forecast call
await checks48(t);   // 0062, a fresh Test World
await checks49(t);   // 0063, the price test
await checks50(t);   // 0064, autopilot's learning switched on
await checks51(t);   // 0065, the register of what a player can do, read by the consultant
await checks52(t);   // 0066, autopilot on a route, with its health
await checks53(t);   // 0067, the old selling screens and their functions go
await checks54(t);   // 0068, the result of a forecast set by hand
await checks55(t);   // 0069, connections: each setting's money before it is chosen
await checks56(t);   // 0070, connections where nobody flies direct
await checks57(t);   // 0072, the connections data bank
await checks58(t);   // 0074, the consultant's list
await checks59(t);   // 0075, the consultant's door and passes
await checks60(t);   // 0076, week-by-week sales for connections, city pairs and the world
await checks65(t);   // 0082, which fare sold how many seats (it runs here, beside the books it adds to)
await checks61(t);   // 0078, the consultant's brief and the AI bill
await checks62(t);   // 0079, bands of models for the consultant
await checks63(t);   // 0080, consultant firms and hiring
await checks64(t);   // 0081, each firm's knowledge bank
await checks66(t);   // 0083, reports with no clock and the consultant exam
console.log(failed ? `\n${failed} CHECK(S) FAILED` : '\nall checks passed');
process.exit(failed ? 1 : 0);
