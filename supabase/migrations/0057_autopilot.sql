-- Migration 0057 (spec 14.45; the pricing rebuild of section 21, stage 2, first merge): autopilot can price from what
-- it has learned. SWITCHED OFF as it arrives: with the values below nothing changes for any airline (the 200-day
-- fingerprint is unchanged). An admin switches it on with one value, autopilot_skill, on the Admin screen.
--
-- Until now the engine priced every flight week from the truth: the market's expected travellers, the travellers'
-- real price sensitivity and the rivals' fares of that morning. Switched on, it prices from what the airline knows:
--   1. Forecast: autopilot's travellers for a flight week are the market's expected ones times its error. A new
--      route starts from a rough guess (ap_prior_sd; a study will narrow it in the next merge) and every flown week
--      counts for more (ap_obs_sd); each flight week also has its own error, which runs in blocks of four weeks
--      (ap_fc_week_sd).
--   2. Rivals: in the last weeks before departure, priced daily, autopilot sees its rivals' fares as they stood
--      when the week's selling began (ap_rival_lag).
--   3. Price sensitivity: each city pair in each world can have its own (hidden), a multiple of the region's
--      (ps_market_sd, 0 as it arrives: every market at the region's). The fare at the reference level attracts as
--      before; the slope around it differs. Autopilot starts from the region's and moves toward the market's own as
--      weeks fly, part of the way (ap_ps_weeks, ap_ps_floor).
-- One admin value sets how far all this is from the truth: autopilot_skill, the share of what a market short of
-- seats could earn that autopilot reaches about three months after a route starts. At ap_skill_top or above it knows
-- the market as the engine does: the game before this migration, and the value it arrives with (1). The error sizes
-- are measured for 0.84 (spec 14.45). The computer-run airlines sell on the same autopilot at their own level
-- (bot_skill), meant to sit between autopilot left alone and the top.
-- The yardstick (game.rm_oracle, 0056) keeps the truth, so the score shows the gap; game.rm_price estimates the money
-- lost to the price estimate, to rivals seen late and to the selling way and hand limits, and game.rm_score records
-- them, with the rest of the gap as the forecast's (everything about who was still to come).
-- Not in this merge: studies feeding autopilot, the app no longer reading the route's truth (next merge), and the
-- network cause (with its lever, stage 3).

insert into public.game_params (key, num, note) values
('autopilot_skill', 1, 'autopilot''s skill: the share of what a market short of seats could earn that autopilot reaches about three months after a route starts (Admin screen). At ap_skill_top or above it knows the market as the engine does: 1 = switched off, as before 0057; the sizes below are measured for 0.84'),
('bot_skill', 1, 'the computer-run airlines'' skill on the same scale: they stay level with active players, between autopilot left alone and the top (measured with 0.87 beside 0.84; 1 = switched off)'),
('ap_skill_top', 0.90, 'what autopilot earns of what a market short of seats could when it knows the market as the engine does (measured; a skill at or above it means no error)'),
('ap_skill_ref', 0.84, 'the skill at which the ap_ error sizes below are measured; the errors grow with the square root of the distance below ap_skill_top'),
('ap_fc_week_sd', 0.50, 'autopilot''s forecast error for one flight week (log sd) at ap_skill_ref; half of it runs in blocks of four weeks'),
('ap_prior_sd', 0.60, 'how far off a new route''s first guess of its travellers can be with no study (log sd)'),
('ap_obs_sd', 0.60, 'how much one flown week tells autopilot about a route''s travellers (log sd): smaller learns faster'),
('ap_ps_weeks', 6, 'flown weeks after which autopilot has learned half of what its own fares can tell it about a market''s price sensitivity'),
('ap_ps_floor', 0.7, 'share of the distance between the region''s price sensitivity and the market''s own that autopilot never closes by itself'),
('ap_rival_lag', 1, 'share of the rivals'' fare moves inside a selling week that autopilot sees only the week after, at ap_skill_ref or below'),
('ps_market_sd', 0, 'spread of each city pair''s own price sensitivity around the region''s (log sd; 0 = every market the same, as before 0057; measured with 0.5)')
on conflict (key) do nothing;

-- what autopilot knows about a route (an airline on a sector). Hidden: the two chairs will show it.
create table game.route_knowledge (
  route_id   uuid primary key references public.routes on delete cascade,
  since_week int not null,                 -- the week this record began
  flown      int not null default 0,       -- flight weeks flown
  prior_src  text not null default 'none' check (prior_src in ('none', 'quick', 'full')),   -- where its first guess came from
  prior_err  float8 not null,              -- that guess against the truth (log)
  prior_sd   float8 not null,              -- and how unsure it was (log sd)
  obs_sum    float8 not null default 0     -- flown weeks' travellers against the market's expected ones (sum of logs)
);
revoke all on game.route_knowledge from public, anon, authenticated;

alter table game.route_week_oracle add column lp float8 not null default 0, add column lr float8 not null default 0,
                                   add column lo float8 not null default 0;   -- running estimates of money lost, by cause
alter table public.route_week_scores add column c_fc real, add column c_ps real, add column c_rv real, add column c_ot real,
                                     add column flown smallint;
comment on column public.route_week_scores.c_fc is 'of could - earned: lost to the forecast (who was still to come); the rest once the three below are taken';
comment on column public.route_week_scores.c_ps is 'lost to autopilot''s price estimate against the market''s own price sensitivity (estimate)';
comment on column public.route_week_scores.c_rv is 'lost to rivals'' fares seen late (estimate)';
comment on column public.route_week_scores.c_ot is 'lost to the selling way and hand limits on fares (estimate)';
comment on column public.route_week_scores.flown is 'flight weeks the route had flown before this one';

-- how far autopilot is from the truth: 0 at ap_skill_top or above, 1 at ap_skill_ref
create or replace function game.ap_z(p_skill float8, p_top float8, p_ref float8) returns float8 language sql immutable as $$
  select case when p_skill is null or p_top is null or p_ref is null or p_skill >= p_top then 0::float8
              else sqrt((p_top - p_skill) / greatest(0.01, p_top - p_ref)) end $$;

-- a city pair's own price sensitivity in a world, as a multiple of the region's (the truth)
create or replace function game.market_psx(p_world uuid, p_a text, p_b text, p_sd float8) returns float8 language sql immutable as $$
  select case when coalesce(p_sd, 0) > 0
              then least(2.5, greatest(0.4, exp(p_sd * game.hash_normal('ps:' || p_world::text || p_a || p_b) - p_sd ^ 2 / 2)))
              else 1 end::float8 $$;
create or replace function game.market_ps(p_world uuid, p_a text, p_b text) returns float8 language sql stable set search_path to '' as $$
  select game.market_psx(p_world, least(p_a, p_b), greatest(p_a, p_b), (game.params_for(p_world) ->> 'ps_market_sd')::float8) $$;

-- autopilot's view of a route's travellers against the truth (log): its first guess and its flown weeks, each by how
-- sure it is
create or replace function game.ap_lvl(p_zc float8, p_obs_sd float8, p_flown int, p_prior_err float8, p_prior_sd float8, p_obs_sum float8)
returns float8 language sql immutable as $$
  select p_zc * (w.w * p_prior_err + (1 - w.w) * case when p_flown > 0 then p_obs_sum / p_flown else 0 end)
    from (select case when p_flown <= 0 then 1 when coalesce(p_obs_sd, 0) <= 0 or p_prior_sd <= 0 then 0
                      else 1 / (1 + p_flown * (p_prior_sd / p_obs_sd) ^ 2) end::float8 as w) w $$;
-- its error on one flight week (log): half in blocks of four weeks, half the week's own; no bias in the travellers
create or replace function game.ap_eps(p_z float8, p_sd float8, p_route uuid, p_week int) returns float8 language sql immutable as $$
  select p_z * p_sd * (sqrt(0.5) * game.hash_normal('fb:' || p_route::text || ':' || (p_week / 4)::text)
                       + sqrt(0.5) * game.hash_normal('fc:' || p_route::text || ':' || p_week::text)) - (p_z * p_sd) ^ 2 / 2 $$;
-- its price estimate, as a multiple of the region's sensitivity: from the region's toward the market's own as weeks
-- fly, but only part of the way (p_floor of the distance stays: its own fare moves tell it only so much)
create or replace function game.ap_psb(p_zc float8, p_weeks float8, p_floor float8, p_flown int, p_psx float8) returns float8 language sql immutable as $$
  select p_psx * exp(-p_zc * ln(p_psx) * (f.f + (1 - f.f) / (1 + p_flown / greatest(0.01, coalesce(p_weeks, 6)))))
    from (select least(1, greatest(0, coalesce(p_floor, 0)))::float8 as f) f $$;

-- what autopilot believes about a route and a flight week now (the data bank and the checks; the engine works the
-- same out for every flight week at once in game.rm_setup)
create or replace function game.ap_belief(p_route uuid, p_week int, out flown int, out prior_src text, out psx float8, out psb float8,
                                          out lvl float8, out eps float8, out fcm float8)
language sql stable set search_path to '' as $$
  select coalesce(k.flown, 0), coalesce(k.prior_src, 'none'), t.psx, game.ap_psb(z.zc, v.pw, v.pfl, coalesce(k.flown, 0), t.psx),
         l.lvl, e.eps, case when z.z > 0 then exp(greatest(-3, least(3, l.lvl + e.eps))) else 1 end
    from public.routes r
    join public.airlines al on al.id = r.airline_id
    left join game.route_knowledge k on k.route_id = r.id
    cross join lateral (select game.params_for(r.world_id) as j) pj
    cross join lateral (select (pj.j ->> 'ap_ps_weeks')::float8 as pw, (pj.j ->> 'ap_ps_floor')::float8 as pfl, (pj.j ->> 'ap_obs_sd')::float8 as so, (pj.j ->> 'ap_fc_week_sd')::float8 as fsd,
                               game.ap_z(case when al.is_ai then coalesce((pj.j ->> 'bot_skill')::float8, (pj.j ->> 'autopilot_skill')::float8) else (pj.j ->> 'autopilot_skill')::float8 end,
                                         (pj.j ->> 'ap_skill_top')::float8, (pj.j ->> 'ap_skill_ref')::float8) as z0) v
    cross join lateral (select v.z0 as z, least(1, v.z0) as zc) z
    cross join lateral (select game.market_psx(r.world_id, least(r.origin, r.dest), greatest(r.origin, r.dest), (pj.j ->> 'ps_market_sd')::float8) as psx) t
    cross join lateral (select game.ap_lvl(z.zc, v.so, coalesce(k.flown, 0), coalesce(k.prior_err, 0), coalesce(k.prior_sd, 0), coalesce(k.obs_sum, 0)) as lvl) l
    cross join lateral (select game.ap_eps(z.z, v.fsd, r.id, p_week) as eps) e
   where r.id = p_route $$;
revoke all on function game.ap_belief(uuid, int) from public, anon, authenticated;

-- a record for every route of the world that has none: a rough first guess, and the weeks it has flown already
create or replace function game.rm_know(p_world uuid, p_day int) returns void language plpgsql set search_path to '' as $$
declare v_w int := game.week_of(p_day); v_sd float8 := coalesce((game.params_for(p_world) ->> 'ap_prior_sd')::float8, 0);
begin
  insert into game.route_knowledge (route_id, since_week, flown, prior_src, prior_err, prior_sd)
  select r.id, v_w, greatest(0, v_w - game.week_of(r.first_flight_day)), 'none', v_sd * game.hash_normal('lv:' || r.id::text), v_sd
    from public.routes r
   where r.world_id = p_world and not exists (select 1 from game.route_knowledge k where k.route_id = r.id);
end $$;
revoke all on function game.rm_know(uuid, int) from public, anon, authenticated;

-- the flight week now flying has sold its last seat: autopilot counts it, with its travellers against the expected
create or replace function game.rm_learn(p_world uuid, p_day int) returns void language plpgsql set search_path to '' as $$
begin
  update game.route_knowledge k set flown = k.flown + 1, obs_sum = k.obs_sum + ln(greatest(0.2, least(5, t.ratio)))
    from (select r.route_id, coalesce((q.tb * q.gb + q.tl * q.gl + q.tu * q.gu) * q.nz / nullif(q.tb + q.tl + q.tu, 0), 1) as ratio
            from pg_temp._r2 r join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
           where r.n = 0 and r.se + r.sb > 0) t
   where t.route_id = k.route_id;
end $$;
revoke all on function game.rm_learn(uuid, int) from public, anon, authenticated;

-- game.sell_g
CREATE OR REPLACE FUNCTION game.sell_g(p_world uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  drop table if exists pg_temp._g;   -- 0043: the stages read the game values from here
  create temp table _g on commit drop as select * from jsonb_to_record(game.params_for(p_world)) as x(   -- 0027: the world's own values (growth)
    seg_biz_a float8, seg_biz_price float8, seg_biz_freq float8, seg_biz_comfort float8, seg_biz_brand float8,
    seg_lei_a float8, seg_lei_price float8, seg_lei_freq float8, seg_lei_comfort float8, seg_lei_brand float8,
    seg_bud_a float8, seg_bud_price float8, seg_bud_freq float8, seg_bud_comfort float8, seg_bud_brand float8,
    biz_fare_mult float8, nest_lambda float8, biz_downgrade_share float8, seg_biz_cabin_a float8,
    growth_year float8, growth_year_intl float8, season_start_month float8, demand_noise_sd float8,
    book_shape_biz float8, book_scale_biz float8, book_shape_lei float8, book_scale_lei float8,
    book_shape_bud float8, book_scale_bud float8, fare_ramp_power float8,
    noshow_biz float8, noshow_lei float8, noshow_bud float8, noshow_market_sd float8, noshow_week_sd float8,
    denied_comp_inr float8, rm_history_weeks float8, watch_ahead_weeks float8,
    news_fare_move float8, news_flights_move float8, insight_min_routes float8,
    cancel_notice_days float8, denied_fare_mult float8,   -- 0033
    conn_stop_biz float8, conn_stop_lei float8, conn_stop_bud float8, conn_detour_biz float8, conn_detour_lei float8,
    conn_detour_bud float8, conn_calc_detour float8, outside_on float8, outside_freq float8, outside_fare float8,
    outside_comfort float8, outside_brand float8, outside_nonstop_km float8, conn_recapture float8, conn_min_leg_km float8,   -- 0039
    autopilot_skill float8, ap_skill_top float8, ap_skill_ref float8, ap_fc_week_sd float8, ap_obs_sd float8, ap_ps_weeks float8, ap_ps_floor float8,
    ap_rival_lag float8, ps_market_sd float8, bot_skill float8);   -- 0057
end $function$;

-- game.rm_setup
CREATE OR REPLACE FUNCTION game.rm_setup(p_world uuid, p_day integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare
  rw public.worlds%rowtype;
  g record;
  v_w int := game.week_of(p_day);
  v_h int := game.param('sale_weeks')::int;
  v_near int := game.param('rm_near_weeks')::int;
  v_es float8 := greatest(1, game.param('rm_early_scale'))::float8;
  v_ed float8 := game.param('rm_early_dom')::float8;
  v_ei float8 := game.param('rm_early_intl')::float8;
  v_ee float8 := game.param('rm_early_event')::float8;
  v_fp float8 := game.param('rm_flexi_premium')::float8;
  v_region text := game.world_region(p_world);
  v_z float8; v_zb float8;   -- 0057
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._g;
  -- 0057: how far autopilot is from the truth (0: it knows the market as the engine does), and each market's own
  -- price sensitivity in this world against the region's (hidden; the truth)
  v_z := game.ap_z(g.autopilot_skill, g.ap_skill_top, g.ap_skill_ref);
  v_zb := game.ap_z(coalesce(g.bot_skill, g.autopilot_skill), g.ap_skill_top, g.ap_skill_ref);   -- the computer-run airlines' own level
  drop table if exists pg_temp._ps;
  create temp table _ps on commit drop as
  select q.a, q.b, game.market_psx(p_world, q.a, q.b, g.ps_market_sd) as psx from (select distinct a, b from pg_temp._cap) q;

  -- booking curves over the whole sale, n weeks before the flight week: business, leisure, visiting friends, and the
  -- early tail; p* = the share already decided before week n; band = week n's time band for the bid price
  drop table if exists pg_temp._c2;
  create temp table _c2 on commit drop as
  with k as (select n, (n + 0.5)::float8 as x from generate_series(0, v_h - 1) n),
  raw as (select n, x ^ g.book_shape_biz * exp(greatest(-300, least(300, -x / g.book_scale_biz))) as b, x ^ g.book_shape_lei * exp(greatest(-300, least(300, -x / g.book_scale_lei))) as l,
                 x ^ g.book_shape_bud * exp(greatest(-300, least(300, -x / g.book_scale_bud))) as u, x * exp(greatest(-300, least(300, -x / v_es))) as e from k),
  nrm as (select n, b / sum(b) over () as b, l / sum(l) over () as l, u / sum(u) over () as u, e / sum(e) over () as e from raw)
  select n, b, l, u, e,
         coalesce(sum(b) over w, 0) as pb, coalesce(sum(l) over w, 0) as pl, coalesce(sum(u) over w, 0) as pu,
         coalesce(sum(e) over w, 0) as pe,
         case when n <= 1 then 0 when n <= 4 then 1 when n <= 12 then 2 else 3 end as band
    from nrm window w as (order by n desc rows between unbounded preceding and 1 preceding);

  -- festivals and events by market and flight week (as the first engine), for demand, the early tail and the
  -- computer-run airlines' Top fares weeks
  drop table if exists pg_temp._ev2;
  create temp table _ev2 on commit drop as
  select q.a, q.b, q.week,
         (1 + sum(e.biz - 1) / 7.0)::float8 as fb, (1 + sum(e.lei - 1) / 7.0)::float8 as fl, (1 + sum(e.bud - 1) / 7.0)::float8 as fu
    from (select distinct c.a, c.b, c.week, m.intl from pg_temp._cap c join public.markets m on m.a = c.a and m.b = c.b) q
    join public.airports pa on pa.iata = q.a
    join public.airports pb on pb.iata = q.b
    cross join generate_series(0, 6) dd
    join public.demand_events e
      on (((q.week - 1) * 7 + dd) % 364 + 1 - e.start_doy + 364) % 364 < e.days
     and e.region = v_region
     and (e.domestic is null or e.domestic = not q.intl)
     and (e.airports is null or q.a = any (e.airports) or q.b = any (e.airports))
     and (e.regions is null or pa.region = any (e.regions) or pb.region = any (e.regions))
   group by q.a, q.b, q.week;

  -- each flight week on sale: its seats, what is sold, its levers (week, then route, then network), and the parts of
  -- travellers' choice that do not depend on its fares
  drop table if exists pg_temp._r2;
  create temp table _r2 on commit drop as
  with ax as materialized (
    select q.airline_id, t.d_biz, t.d_lei, t.d_bud
      from (select distinct airline_id from pg_temp._cap) q cross join lateral game.anc_terms(q.airline_id) t)
  select x.route_id, x.week, x.week - v_w as n, x.airline_id, c.a, c.b, m.intl, m.km::float8 as km,
         m.ref_fare::float8 as ref, m.ref_fare::float8 * coalesce(rw.fare_index, 1)::float8 as rp,
         case when m.intl then 1 + coalesce(po.usd_share, 0) * (rw.fx_inr_usd / game.wparam(p_world, 'fx_ref_inr_usd') - 1) else 1 end::float8 as fxm,
         c.seats_e as se, c.seats_b as sb,
         p.network as nw, p.conn_pct::float8 as cpct, p.conn_share::float8 as cshare,
         lv.policy, s.bp_mult::float8 as bpm, s.markup_mult::float8 as mkm, s.lo2::float8 as lo, s.hi2::float8 as hi,
         s.follow_gap::float8 as gap, lv.ob, lv.saver_days, lv.fare_min::float8 as fmin, lv.fare_max::float8 as fmax, lv.infl,
         c.seats_e * (1 + lv.ob * ns.e) as cap_e, c.seats_b * (1 + lv.ob * ns.b) as cap_b,
         ns.e as nse, ns.b as nsb,   -- no-shows expected (share of bookings), economy and business
         (x.bk_be + x.bk_l + x.bk_u)::float8 as s_e, x.bk_b::float8 as s_b, x.bk_cx::float8 as s_cx, x.listed,
         -- utilities apart from the fare (as the first engine's), per traveller type
         g.seg_biz_a - g.seg_biz_price * ax.d_biz + g.seg_biz_freq * ln(1 + c.trips / 7) + g.seg_biz_comfort * c.comf_e * sqrt(c.block_h)
           + g.seg_biz_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as ube,
         g.seg_biz_a + g.seg_biz_cabin_a + g.seg_biz_freq * ln(1 + c.trips / 7) + g.seg_biz_comfort * c.comf_b * sqrt(c.block_h)
           + g.seg_biz_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as ubb,
         g.seg_lei_a - g.seg_lei_price * ax.d_lei + g.seg_lei_freq * ln(1 + c.trips / 7) + g.seg_lei_comfort * c.comf_e * sqrt(c.block_h)
           + g.seg_lei_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as ule,
         g.seg_bud_a - g.seg_bud_price * ax.d_bud + g.seg_bud_freq * ln(1 + c.trips / 7) + g.seg_bud_comfort * c.comf_e * sqrt(c.block_h)
           + g.seg_bud_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as uue,
         -- fares and bid prices carried from last week (a new flight week starts at the reference fare)
         coalesce(x.price_e, round(m.ref_fare * coalesce(rw.fare_index, 1)))::float8 as ps,
         coalesce(x.price_f, round(m.ref_fare * coalesce(rw.fare_index, 1) * (1 + v_fp)))::float8 as pf,
         coalesce(x.price_b, round(m.ref_fare * coalesce(rw.fare_index, 1) * g.biz_fare_mult))::float8 as pb,
         0::float8 as bpe, 0::float8 as bpb, true as sopen,
         greatest(0, c.seats_e * (1 + lv.ob * ns.e) - (x.bk_be + x.bk_l + x.bk_u))::float8 as re,
         greatest(0, c.seats_b * (1 + lv.ob * ns.b) - x.bk_b)::float8 as rb,
         0::float8 as xbs, 0::float8 as xbf, 0::float8 as xbb, 0::float8 as xls, 0::float8 as xlf, 0::float8 as xus, 0::float8 as xuf,
         -- this week's bookings and money, by traveller type and product (cxb, cxl, cxu: connections)
         0::float8 as g_bs, 0::float8 as g_bf, 0::float8 as g_bb, 0::float8 as g_ls, 0::float8 as g_lf, 0::float8 as g_us, 0::float8 as g_uf,
         0::float8 as g_cxb, 0::float8 as g_cxl, 0::float8 as g_cxu,
         0::float8 as rev_e, 0::float8 as rev_f, 0::float8 as rev_b, 0::float8 as rev_cx, 0::float8 as lost, 0::float8 as exp_e,
         -- far flight weeks sell all of this week's travellers on its first day (1 = a day's seventh, 7 = the whole week)
         case when x.week - v_w >= v_near then 7 else 1 end::float8 as dw,
         -- 0057: the market's own price sensitivity (truth), autopilot's estimate of it, and its forecast against the
         -- market's expected travellers (1: it knows them)
         tp.psx, game.ap_psb(zz.zc, g.ap_ps_weeks, g.ap_ps_floor, coalesce(kn.flown, 0), tp.psx) as psb,
         case when zz.z > 0 then exp(greatest(-3, least(3,
                game.ap_lvl(zz.zc, g.ap_obs_sd, coalesce(kn.flown, 0), coalesce(kn.prior_err, 0), coalesce(kn.prior_sd, 0), coalesce(kn.obs_sum, 0))
                + game.ap_eps(zz.z, g.ap_fc_week_sd, x.route_id, x.week)))) else 1 end::float8 as fcm,
         zz.zc * least(1, greatest(0, coalesce(g.ap_rival_lag, 0))) as lagw,   -- the share of rivals' moves in a week it sees late
         null::float8 as xb0, null::float8 as xl0, null::float8 as xu0,   -- its own offer when the week's selling began
         0::float8 as l_ps, 0::float8 as l_rv, 0::float8 as l_ot          -- money lost this week, by cause (game.rm_price)
    from public.route_weeks x
    join pg_temp._cap c on c.route_id = x.route_id and c.week = x.week
    join public.route_plans p on p.route_id = x.route_id
    join public.markets m on m.a = c.a and m.b = c.b
    join public.airlines al on al.id = x.airline_id
    join ax on ax.airline_id = x.airline_id
    left join public.pos_options po on po.key = p.sell_where and m.intl
    left join public.airline_rm net on net.airline_id = x.airline_id
    left join public.route_week_plans wp on wp.route_id = x.route_id and wp.week = x.week
    left join public.bot_airlines ba on al.is_ai and ba.code = al.code
    left join pg_temp._ev2 ev on ev.a = c.a and ev.b = c.b and ev.week = c.week
    join pg_temp._ps tp on tp.a = c.a and tp.b = c.b
    left join game.route_knowledge kn on kn.route_id = x.route_id
    cross join lateral (select case when al.is_ai then v_zb else v_z end as z, least(1, case when al.is_ai then v_zb else v_z end) as zc) zz
    cross join lateral (select exp(greatest(-300, least(300, g.noshow_market_sd * game.hash_normal('ns:' || m.a || m.b) - g.noshow_market_sd ^ 2 / 2))) as v) mf
    cross join lateral (select
        coalesce(wp.policy,
                 case when al.is_ai and ev.a is not null and greatest(ev.fb, ev.fl, ev.fu) > 1.05 then 'top' end,   -- festival weeks
                 p.strategy) as policy,
        game.param('rm_ob_' || coalesce(wp.overbook, p.overbook, net.overbook, 'standard'))::float8 as ob,
        coalesce(wp.saver_days, p.saver_days, net.saver_days, case when ba.style ilike 'full service%' then 14 else 7 end) as saver_days,
        wp.fare_min, wp.fare_max, 1 + coalesce(wp.demand_pct, 0) / 100.0 as infl) lv
    join public.rm_strategies s on s.key = lv.policy
    cross join lateral (select
        (m.n_biz * g.noshow_biz + m.n_lei * g.noshow_lei + m.n_bud * g.noshow_bud) / nullif(m.n_biz + m.n_lei + m.n_bud, 0) * mf.v as e,
        g.noshow_biz * mf.v as b) ns
   where x.world_id = p_world and x.week >= v_w and x.flown_e is null;
  create index on pg_temp._r2 (route_id, week);
  create index on pg_temp._r2 (a, b, week);

  -- each market and flight week: this week's travellers by type (with the week's swing, gems and the early tail), the
  -- whole week's travellers the airlines expect (season, growth and festivals; not the swing or gems), and the outside
  -- airlines on markets beyond the home region
  drop table if exists pg_temp._m2;
  create temp table _m2 on commit drop as
  with mk as (
    select r.a, r.b, r.week, min(r.n) as n, bool_or(r.intl) as intl, min(r.listed) = v_w as opening
      from pg_temp._r2 r group by r.a, r.b, r.week),
  sf as (
    select mk.a, mk.b, mk.week, mk.n, mk.intl, mk.opening, m.n_biz::float8 as nb, m.n_lei::float8 as nl, m.n_bud::float8 as nu,
           m.km::float8 as km, s.biz, s.lei, s.bud,
           power(1 + case when mk.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end, ((mk.week - 1) * 7 + 3) / 364.0)
             * rw.demand_scale as grow
      from mk join public.markets m on m.a = mk.a and m.b = mk.b
      join public.season_factors s
        on s.month = ((g.season_start_month::int - 1 + ((((mk.week - 1) * 7 + 4 - 1) % 364) * 12) / 364) % 12) + 1)
  select sf.a, sf.b, sf.week, sf.n, sf.intl, sf.opening, sf.km,
         7 * sf.nb * sf.biz * coalesce(ev.fb, 1) * sf.grow as tb,
         7 * sf.nl * sf.lei * coalesce(ev.fl, 1) * sf.grow as tl,
         7 * sf.nu * sf.bud * coalesce(ev.fu, 1) * sf.grow as tu,
         least(0.9, case when sf.intl then v_ei else v_ed end + case when ev.a is not null then v_ee else 0 end) as th,
         coalesce(gm.fb, 1) as gb, coalesce(gm.fl, 1) as gl, coalesce(gm.fu, 1) as gu,
         exp(greatest(-300, least(300, g.demand_noise_sd / sqrt(7) * game.hash_normal(p_world::text || sf.a || sf.b || sf.week) - g.demand_noise_sd ^ 2 / 14))) as nz,
         0::float8 as ab, 0::float8 as al, 0::float8 as au,
         0::float8 as ob_, 0::float8 as ol, 0::float8 as ou,   -- outside airlines' attraction (fixed for the week)
         0::float8 as cb_, 0::float8 as cl, 0::float8 as cu,   -- connections' attraction (set each day)
         0::float8 as sbt, 0::float8 as slt, 0::float8 as sut, -- everything's attraction on the market this day
         tps.psx, null::float8 as sbt0, null::float8 as slt0, null::float8 as sut0   -- 0057: and when the week's selling began
    from sf
    join pg_temp._ps tps on tps.a = sf.a and tps.b = sf.b
    left join pg_temp._ev2 ev on ev.a = sf.a and ev.b = sf.b and ev.week = sf.week
    left join (
      select q.a, q.b, r.week,
             exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_biz)))))) as fb, exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_lei)))))) as fl,
             exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_bud)))))) as fu
        from (select distinct a, b from pg_temp._r2) q
        join public.airports pa on pa.iata = q.a
        join public.airports pb on pb.iata = q.b
        join game.gem_rows(p_world, v_w, v_w + v_h - 1) r
          on (r.scope = 'airport' and r.a in (q.a, q.b)) or (r.scope = 'pair' and r.a = q.a and r.b = q.b)
          or (r.scope = 'country' and ((pa.country = r.country and pb.home = v_region) or (pb.country = r.country and pa.home = v_region)))
       group by q.a, q.b, r.week) gm on gm.a = sf.a and gm.b = sf.b and gm.week = sf.week;
  create index on pg_temp._m2 (a, b, week);
  -- airlines outside the world (as the first engine): every seat they need
  update pg_temp._m2 q set
    ob_ = game.sell_x(g.seg_biz_a - g.seg_biz_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case when q.km > g.outside_nonstop_km then g.conn_stop_biz else 0 end)
            + g.seg_biz_freq * ln(1 + g.outside_freq) + g.seg_biz_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_biz_brand * (g.outside_brand - 50) / 50, g.nest_lambda),
    ol = game.sell_x(g.seg_lei_a - g.seg_lei_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case when q.km > g.outside_nonstop_km then g.conn_stop_lei else 0 end)
            + g.seg_lei_freq * ln(1 + g.outside_freq) + g.seg_lei_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_lei_brand * (g.outside_brand - 50) / 50, g.nest_lambda),
    ou = game.sell_x(g.seg_bud_a - g.seg_bud_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case when q.km > g.outside_nonstop_km then g.conn_stop_bud else 0 end)
            + g.seg_bud_freq * ln(1 + g.outside_freq) + g.seg_bud_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_bud_brand * (g.outside_brand - 50) / 50, g.nest_lambda)
    from public.airports pa, public.airports pb
   where pa.iata = q.a and pb.iata = q.b and g.outside_on > 0
     and pa.home is distinct from v_region and pb.home is distinct from v_region;

end $function$;

-- game.rm_bands
CREATE OR REPLACE FUNCTION game.rm_bands()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
begin
  -- the travellers each flight week still expects in the weeks after this one, by time band: the airline's own forecast
  -- (the market's expected week, the share of each type still to decide, and the player's demand influence)
  drop table if exists pg_temp._b2;
  create temp table _b2 on commit drop as
  select r.route_id, r.week, bd.band,
         coalesce(sum(q.tb * c.b), 0) * r.infl * r.fcm as rb,   -- 0057: as autopilot believes them
         coalesce(sum(q.tl * ((1 - q.th) * c.l + q.th * c.e)), 0) * r.infl * r.fcm as rl,
         coalesce(sum(q.tu * ((1 - q.th) * c.u + q.th * c.e)), 0) * r.infl * r.fcm as ru,
         0::float8 as e, 0::float8 as k, 0::float8 as eb, 0::float8 as kb, 0::float8 as ce, 0::float8 as cbz
    from pg_temp._r2 r
    join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
    cross join generate_series(0, 3) bd(band)
    left join pg_temp._c2 c on c.n < r.n and c.band = bd.band
   where bd.band <= (select c0.band from pg_temp._c2 c0 where c0.n = r.n)
   group by r.route_id, r.week, bd.band, r.infl, r.fcm;
  create index on pg_temp._b2 (route_id, week);

end $function$;

-- game.rm_attract
CREATE OR REPLACE FUNCTION game.rm_attract()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare
  g record;
  v_fxb float8 := game.param('rm_flex_biz')::float8;
  v_fxl float8 := game.param('rm_flex_lei')::float8;
  v_fxu float8 := game.param('rm_flex_bud')::float8;
  v_mu float8 := greatest(0.01, game.param('rm_fare_nest'))::float8;
begin
  select * into g from pg_temp._g;
  update pg_temp._r2 r set
    xbs = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.bs, u.bf, r.sopen, v_mu), g.nest_lambda) * (1 - game.rm_fshare(u.bs, u.bf, r.sopen, v_mu)) else 0 end,
    xbf = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.bs, u.bf, r.sopen, v_mu), g.nest_lambda) * game.rm_fshare(u.bs, u.bf, r.sopen, v_mu) else 0 end,
    xbb = case when r.sb > 0 and r.rb > 0.5 then game.sell_x(r.ubb - (g.seg_biz_price * r.pb / (r.ref * g.biz_fare_mult) * r.psx + g.seg_biz_price * (1 - r.psx)), g.nest_lambda) else 0 end,
    xls = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.ls, u.lf, r.sopen, v_mu), g.nest_lambda) * (1 - game.rm_fshare(u.ls, u.lf, r.sopen, v_mu)) else 0 end,
    xlf = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.ls, u.lf, r.sopen, v_mu), g.nest_lambda) * game.rm_fshare(u.ls, u.lf, r.sopen, v_mu) else 0 end,
    xus = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.us, u.uf, r.sopen, v_mu), g.nest_lambda) * (1 - game.rm_fshare(u.us, u.uf, r.sopen, v_mu)) else 0 end,
    xuf = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.us, u.uf, r.sopen, v_mu), g.nest_lambda) * game.rm_fshare(u.us, u.uf, r.sopen, v_mu) else 0 end
    from (select route_id, week,
                 -- 0057: with the market's own price sensitivity
                 ube - (g.seg_biz_price * ps / ref * psx + g.seg_biz_price * (1 - psx)) as bs, ube - g.seg_biz_price * (pf / ref * psx + (1 - psx) - v_fxb) as bf,
                 ule - (g.seg_lei_price * ps / ref * psx + g.seg_lei_price * (1 - psx)) as ls, ule - g.seg_lei_price * (pf / ref * psx + (1 - psx) - v_fxl) as lf,
                 uue - (g.seg_bud_price * ps / ref * psx + g.seg_bud_price * (1 - psx)) as us, uue - g.seg_bud_price * (pf / ref * psx + (1 - psx) - v_fxu) as uf
            from pg_temp._r2) u
   where u.route_id = r.route_id and u.week = r.week;
  update pg_temp._m2 q set sbt = s.xb + q.cb_ + q.ob_, slt = s.xl + q.cl + q.ol, sut = s.xu + q.cu + q.ou
    from (select a, b, week, sum(xbs + xbf + xbb) as xb, sum(xls + xlf) as xl, sum(xus + xuf) as xu from pg_temp._r2 group by a, b, week) s
   where s.a = q.a and s.b = q.b and s.week = q.week;
  -- 0057: the offers as the week's selling began (autopilot sees its rivals' later moves the week after)
  update pg_temp._r2 set xb0 = xbs + xbf + xbb, xl0 = xls + xlf, xu0 = xus + xuf where xb0 is null;
  update pg_temp._m2 set sbt0 = sbt, slt0 = slt, sut0 = sut where sbt0 is null;
end $function$;

-- game.rm_price
CREATE OR REPLACE FUNCTION game.rm_price(p_t integer, p_all boolean, p_wide boolean DEFAULT NULL::boolean)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare
  g record;
  v_pc float8 := game.param('rm_pax_cost')::float8;
  v_fp float8 := game.param('rm_flexi_premium')::float8;
  v_lag float8 := 0;   -- 0057
begin
  select * into g from pg_temp._g;
  -- 0057: on the days after a week's first, autopilot sees a share of its rivals' offers (r.lagw) as they stood
  -- when the week's selling began
  if not p_all then v_lag := 1; end if;
  -- the state of each flight week now: the rest of this week's travellers, the chance to fly, its shares, the price
  -- sensitivity of each traveller type, and the lowest rival economy fare that week
  drop table if exists pg_temp._st;
  create temp table _st on commit drop as
  select r.route_id, r.week, c.band as cb, r.ref, r.ps, r.pb, r.re, r.rb,
         -- (a flight week opening on its market also has everyone who would have booked by now: the airlines know it)
         (1 - p_t / 7.0) * q.tb * (c.b + case when q.opening then c.pb else 0 end) * r.infl * r.fcm as nb,   -- 0057: as autopilot believes them
         (1 - p_t / 7.0) * q.tl * ((1 - q.th) * (c.l + case when q.opening then c.pl else 0 end)
                                   + q.th * (c.e + case when q.opening then c.pe else 0 end)) * r.infl * r.fcm as nl,
         (1 - p_t / 7.0) * q.tu * ((1 - q.th) * (c.u + case when q.opening then c.pu else 0 end)
                                   + q.th * (c.e + case when q.opening then c.pe else 0 end)) * r.infl * r.fcm as nu,
         y.pb as fb, y.pl as fl, y.pu as fu, y.sb, y.sbb, y.sl, y.su, lo.lo,
         -- 0057: the market as autopilot sees it, and the same figures with the rivals as they are this morning
         v.sbt, v.slt, v.sut, yn.pb as fbn, yn.pl as fln, yn.pu as fun, yn.sb as sbn, yn.sl as sln, yn.su as sun,
         g.seg_biz_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.sb * (1 - g.nest_lambda * (1 - yn.pb))) as kbn,
         g.seg_lei_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.sl * (1 - g.nest_lambda * (1 - yn.pl))) as kln,
         g.seg_bud_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.su * (1 - g.nest_lambda * (1 - yn.pu))) as kun,
         g.seg_biz_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.sb * (1 - g.nest_lambda * (1 - y.pb))) as kb,
         g.seg_lei_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.sl * (1 - g.nest_lambda * (1 - y.pl))) as kl,
         g.seg_bud_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.su * (1 - g.nest_lambda * (1 - y.pu))) as ku,
         g.seg_biz_price * r.psb / (g.nest_lambda * r.ref * g.biz_fare_mult) * (1 - y.sbb * (1 - g.nest_lambda * (1 - y.pb))) as kbb
    from pg_temp._r2 r
    join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
    join pg_temp._c2 c on c.n = r.n
    -- 0057: the market as autopilot sees it: its own offer now, its rivals' partly as the week began
    cross join lateral (select
        case when v_lag * r.lagw > 0 and q.sbt0 is not null then greatest(0, q.sbt + v_lag * r.lagw * ((q.sbt0 - r.xb0) - (q.sbt - (r.xbs + r.xbf + r.xbb)))) else q.sbt end as sbt,
        case when v_lag * r.lagw > 0 and q.slt0 is not null then greatest(0, q.slt + v_lag * r.lagw * ((q.slt0 - r.xl0) - (q.slt - (r.xls + r.xlf)))) else q.slt end as slt,
        case when v_lag * r.lagw > 0 and q.sut0 is not null then greatest(0, q.sut + v_lag * r.lagw * ((q.sut0 - r.xu0) - (q.sut - (r.xus + r.xuf)))) else q.sut end as sut) v
    cross join lateral (select
        coalesce(power(v.sbt, g.nest_lambda) / (1 + power(v.sbt, g.nest_lambda)), 0) as pb,
        coalesce(power(v.slt, g.nest_lambda) / (1 + power(v.slt, g.nest_lambda)), 0) as pl,
        coalesce(power(v.sut, g.nest_lambda) / (1 + power(v.sut, g.nest_lambda)), 0) as pu,
        coalesce((r.xbs + r.xbf) / nullif(v.sbt, 0), 0) as sb, coalesce(r.xbb / nullif(v.sbt, 0), 0) as sbb,
        coalesce((r.xls + r.xlf) / nullif(v.slt, 0), 0) as sl, coalesce((r.xus + r.xuf) / nullif(v.sut, 0), 0) as su) y
    cross join lateral (select
        coalesce(power(q.sbt, g.nest_lambda) / (1 + power(q.sbt, g.nest_lambda)), 0) as pb,
        coalesce(power(q.slt, g.nest_lambda) / (1 + power(q.slt, g.nest_lambda)), 0) as pl,
        coalesce(power(q.sut, g.nest_lambda) / (1 + power(q.sut, g.nest_lambda)), 0) as pu,
        coalesce((r.xbs + r.xbf) / nullif(q.sbt, 0), 0) as sb,
        coalesce((r.xls + r.xlf) / nullif(q.slt, 0), 0) as sl, coalesce((r.xus + r.xuf) / nullif(q.sut, 0), 0) as su) yn
    cross join lateral (select min(case when o.sopen then o.ps else o.pf end) as lo from pg_temp._r2 o
                         where o.a = r.a and o.b = r.b and o.week = r.week and o.airline_id <> r.airline_id) lo
   where p_all or r.dw = 1;
  create index on pg_temp._st (route_id, week);

  -- each band's expected bookings at today's fares, how fast they fall with the fare, and c = its demand at cost plus
  -- its markup before the bid price
  update pg_temp._b2 b set e = z.e, k = z.k, eb = z.eb, kb = z.kb,
         ce = case when z.k > 0 then z.e * exp(greatest(-300, least(300, -z.k * (v_pc * z.ref + 1 / z.k - z.ps)))) else 0 end,
         cbz = case when z.kb > 0 then z.eb * exp(greatest(-300, least(300, -z.kb * (v_pc * z.ref * g.biz_fare_mult + 1 / z.kb - z.pb)))) else 0 end
    from (select y.route_id, y.week, y.band, y.ref, y.ps, y.pb, y.e, case when y.e > 1e-9 then y.ke / y.e else 0 end as k,
                 y.eb, case when y.eb > 1e-9 then y.kz / y.eb else 0 end as kb
            from (select b0.route_id, b0.week, b0.band, s.ref, s.ps, s.pb,
                         v.rb * s.fb * s.sb + v.rl * s.fl * s.sl + v.ru * s.fu * s.su as e,
                         v.rb * s.fb * s.sb * s.kb + v.rl * s.fl * s.sl * s.kl + v.ru * s.fu * s.su * s.ku as ke,
                         v.rb * s.fb * s.sbb as eb, v.rb * s.fb * s.sbb * s.kbb as kz
                    from pg_temp._b2 b0 join pg_temp._st s on s.route_id = b0.route_id and s.week = b0.week
                    cross join lateral (select b0.rb + case when s.cb = b0.band then s.nb else 0 end as rb,
                                               b0.rl + case when s.cb = b0.band then s.nl else 0 end as rl,
                                               b0.ru + case when s.cb = b0.band then s.nu else 0 end as ru) v) y) z
   where z.route_id = b.route_id and z.week = b.week and z.band = b.band;

  -- the bid prices: a one-band estimate, then two Newton steps (zero while the demand fits the seats left)
  drop table if exists pg_temp._bp;
  create temp table _bp on commit drop as
  select s.route_id, s.week, s.re, s.rb,
         case when z.ce > s.re + 0.5 and z.ke > 0 then ln(z.ce / greatest(s.re, 0.5)) / (z.ke / z.ce) else 0 end as bpe,
         case when z.cb > s.rb + 0.5 and z.kb > 0 then ln(z.cb / greatest(s.rb, 0.5)) / (z.kb / z.cb) else 0 end as bpb
    from pg_temp._st s
    join (select route_id, week, sum(ce) as ce, sum(k * ce) as ke, sum(cbz) as cb, sum(kb * cbz) as kb
            from pg_temp._b2 group by route_id, week) z on z.route_id = s.route_id and z.week = s.week;
  for i in 1..2 loop
    drop table if exists pg_temp._bq;
    create temp table _bq on commit drop as
    select p.route_id, p.week, p.re, p.rb,
           greatest(0, case when z.de < 0 and (p.bpe > 0 or z.fe > p.re + 0.5) then p.bpe - (z.fe - p.re) / z.de else p.bpe end) as bpe,
           greatest(0, case when z.db < 0 and (p.bpb > 0 or z.fb > p.rb + 0.5) then p.bpb - (z.fb - p.rb) / z.db else p.bpb end) as bpb
      from pg_temp._bp p
      join (select b.route_id, b.week, sum(b.ce * exp(greatest(-300, least(300, -b.k * p0.bpe)))) as fe, -sum(b.k * b.ce * exp(greatest(-300, least(300, -b.k * p0.bpe)))) as de,
                   sum(b.cbz * exp(greatest(-300, least(300, -b.kb * p0.bpb)))) as fb, -sum(b.kb * b.cbz * exp(greatest(-300, least(300, -b.kb * p0.bpb)))) as db
              from pg_temp._b2 b join pg_temp._bp p0 on p0.route_id = b.route_id and p0.week = b.week
             group by b.route_id, b.week) z on z.route_id = p.route_id and z.week = p.week;
    drop table pg_temp._bp;
    alter table pg_temp._bq rename to _bp;
  end loop;

  -- the fare that earns most from this week's travellers, given the bid price: (fare - cost - policy x bid price) x the
  -- travellers it sells to, by the nested logit with the airline's own fare moved and the rivals' held (Saver and Flexi
  -- move together; business cabin apart). A coarse grid, then a fine one around the best. Solving it this way, rather
  -- than taking 1 / sensitivity at today's share, keeps a fare from swinging between the policy's bounds day to day.
  drop table if exists pg_temp._g0;
  create temp table _g0 on commit drop as
    select r.route_id, r.week, r.ref / r.psb as ref, r.rp, r.ps as p0, r.pb as q0,   -- 0057: ref here only scales the sensitivity
           v_pc * r.ref + r.bpm * p.bpe as c0, v_pc * r.ref * g.biz_fare_mult + r.bpm * p.bpb as d0,
           s.nb, s.nl, s.nu, r.xbs + r.xbf as xb, r.xls + r.xlf as xl, r.xus + r.xuf as xu, r.xbb as xz, s.sbt, s.slt, s.sut
      from pg_temp._r2 r
      join pg_temp._st s on s.route_id = r.route_id and s.week = r.week
      join pg_temp._bp p on p.route_id = r.route_id and p.week = r.week
      join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
     where s.nb + s.nl + s.nu > 1e-9;
  create index on pg_temp._g0 (route_id, week);
  analyze pg_temp._g0;
  -- economy: fares from 0.25 to 3.25 times the reference on a week's first day, within 25% of the fare on the days after
  -- (business cabin: the same on its own fare), then 0.02 steps around the best
  drop table if exists pg_temp._g1;
  create temp table _g1 on commit drop as
  select e.route_id, e.week, e.m, z.m as mz
    from (select distinct on (route_id, week) b0.route_id, b0.week, k.m
            from pg_temp._g0 b0 cross join lateral (select case when coalesce(p_wide, p_all) then 0.25 + 0.1 * i else b0.p0 / b0.rp * (0.75 + 0.05 * i) end::float8 as m
                                                     from generate_series(0, case when coalesce(p_wide, p_all) then 30 else 10 end) i) k
            cross join lateral (select b0.xb * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as b,
                                 b0.xl * exp(greatest(-300, least(300, -g.seg_lei_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as l,
                                 b0.xu * exp(greatest(-300, least(300, -g.seg_bud_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as u) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xb + x1.b) as b, greatest(1e-12, b0.slt - b0.xl + x1.l) as l,
                                 greatest(1e-12, b0.sut - b0.xu + x1.u) as u) i1
      cross join lateral (select b0.nb * (x1.b / i1.b) * (power(i1.b, g.nest_lambda) / (1 + power(i1.b, g.nest_lambda)))
                               + b0.nl * (x1.l / i1.l) * (power(i1.l, g.nest_lambda) / (1 + power(i1.l, g.nest_lambda)))
                               + b0.nu * (x1.u / i1.u) * (power(i1.u, g.nest_lambda) / (1 + power(i1.u, g.nest_lambda))) as d) t
           where b0.xb + b0.xl + b0.xu > 0
           order by b0.route_id, b0.week, (k.m * b0.rp - b0.c0) * t.d desc) e
    full join (select distinct on (route_id, week) b0.route_id, b0.week, k.m
            from pg_temp._g0 b0 cross join lateral (select case when coalesce(p_wide, p_all) then 0.25 + 0.1 * i else b0.q0 / (b0.rp * g.biz_fare_mult) * (0.75 + 0.05 * i) end::float8 as m
                                                     from generate_series(0, case when coalesce(p_wide, p_all) then 30 else 10 end) i) k
            cross join lateral (select b0.xz * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp * g.biz_fare_mult - b0.q0)
                                                                     / (g.nest_lambda * b0.ref * g.biz_fare_mult)))) as z) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xz + x1.z) as z) i1
      cross join lateral (select b0.nb * (x1.z / i1.z) * (power(i1.z, g.nest_lambda) / (1 + power(i1.z, g.nest_lambda))) as d) t
           where b0.xz > 0
           order by b0.route_id, b0.week, (k.m * b0.rp * g.biz_fare_mult - b0.d0) * t.d desc) z on z.route_id = e.route_id and z.week = e.week;
  create index on pg_temp._g1 (route_id, week);
  analyze pg_temp._g1;
  drop table if exists pg_temp._gm;
  create temp table _gm on commit drop as
  select b0.route_id, b0.week, e.m, e.gain, z.m as mz, z.gain as gz
    from pg_temp._g0 b0
    left join lateral (select k.m, (k.m * b0.rp - b0.c0) * t.d as gain
                         from pg_temp._g1 g1 cross join lateral (select greatest(0.05, g1.m + 0.02 * (i - 5))::float8 as m from generate_series(0, 10) i) k
                         cross join lateral (select b0.xb * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as b,
                                 b0.xl * exp(greatest(-300, least(300, -g.seg_lei_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as l,
                                 b0.xu * exp(greatest(-300, least(300, -g.seg_bud_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as u) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xb + x1.b) as b, greatest(1e-12, b0.slt - b0.xl + x1.l) as l,
                                 greatest(1e-12, b0.sut - b0.xu + x1.u) as u) i1
      cross join lateral (select b0.nb * (x1.b / i1.b) * (power(i1.b, g.nest_lambda) / (1 + power(i1.b, g.nest_lambda)))
                               + b0.nl * (x1.l / i1.l) * (power(i1.l, g.nest_lambda) / (1 + power(i1.l, g.nest_lambda)))
                               + b0.nu * (x1.u / i1.u) * (power(i1.u, g.nest_lambda) / (1 + power(i1.u, g.nest_lambda))) as d) t
                        where g1.route_id = b0.route_id and g1.week = b0.week and g1.m is not null
                        order by 2 desc limit 1) e on true
    left join lateral (select k.m, (k.m * b0.rp * g.biz_fare_mult - b0.d0) * t.d as gain
                         from pg_temp._g1 g1 cross join lateral (select greatest(0.05, g1.mz + 0.02 * (i - 5))::float8 as m from generate_series(0, 10) i) k
                         cross join lateral (select b0.xz * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp * g.biz_fare_mult - b0.q0)
                                                                     / (g.nest_lambda * b0.ref * g.biz_fare_mult)))) as z) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xz + x1.z) as z) i1
      cross join lateral (select b0.nb * (x1.z / i1.z) * (power(i1.z, g.nest_lambda) / (1 + power(i1.z, g.nest_lambda))) as d) t
                        where g1.route_id = b0.route_id and g1.week = b0.week and g1.mz is not null
                        order by 2 desc limit 1) z on true;
  create index on pg_temp._gm (route_id, week);

  -- fares now: the fare that earns most (the last fare's own markup when nobody is expected), scaled by the policy
  drop table if exists pg_temp._np;
  create temp table _np on commit drop as
  select r.route_id, r.week, p.bpe, p.bpb, f.ps, round((f.ps + v_fp * r.rp) / 10) * 10 as pf,
         round(least(r.hi * r.rp * g.biz_fare_mult, greatest(r.lo * r.rp * g.biz_fare_mult,
           v_pc * r.ref * g.biz_fare_mult + r.bpm * p.bpb
             + r.mkm * case when gm.gz > 0 then greatest(0, gm.mz * r.rp * g.biz_fare_mult - (v_pc * r.ref * g.biz_fare_mult + r.bpm * p.bpb))
                            else greatest(0, r.pb - v_pc * r.ref * g.biz_fare_mult - r.bpm * p.bpb) end)) / 10) * 10 as pb
    from pg_temp._r2 r
    join pg_temp._st s on s.route_id = r.route_id and s.week = r.week
    join pg_temp._b2 cb on cb.route_id = r.route_id and cb.week = r.week and cb.band = s.cb
    join pg_temp._bp p on p.route_id = r.route_id and p.week = r.week
    left join pg_temp._gm gm on gm.route_id = r.route_id and gm.week = r.week
    -- within the policy's bounds; the week's own floor and ceiling (the player's) over them (a floor counts up to 10x the
    -- reference fare)
    cross join lateral (select round(least(coalesce(r.fmax, 1e12), greatest(least(coalesce(r.fmin, 0), 10 * r.rp), least(r.hi * r.rp, greatest(r.lo * r.rp,
                    case when r.policy = 'follow' and s.lo is not null
                         then greatest(v_pc * r.ref + p.bpe, s.lo * (1 + r.gap))
                         else v_pc * r.ref + r.bpm * p.bpe + r.mkm * case when gm.gain > 0 then greatest(0, gm.m * r.rp - (v_pc * r.ref + r.bpm * p.bpe))
                                                                         else greatest(0, r.ps - v_pc * r.ref - r.bpm * p.bpe) end end)))) / 10) * 10 as ps) f;
  update pg_temp._r2 r set bpe = n.bpe, bpb = n.bpb, ps = n.ps, pf = n.pf, pb = n.pb
    from pg_temp._np n where n.route_id = r.route_id and n.week = r.week;

  -- 0057: the money this fare leaves behind, by cause, for the score (economy). Against the fare the same rule would
  -- set with the market's own price sensitivity (dp), the rivals' offers of this morning (dr), and no selling way
  -- or hand limit (dx). The loss is about half the fare error squared, times how fast travellers fall away, times
  -- the travellers the step sells to; it is shared between the causes by how far each moved the fare.
  update pg_temp._r2 r set l_ps = r.l_ps + c.loss * abs(c.dp) / c.tot, l_rv = r.l_rv + c.loss * abs(c.dr) / c.tot,
         l_ot = r.l_ot + c.loss * abs(c.dx) / c.tot
    from (select s.route_id, s.week, d.dp, d.dr, d.dx, abs(d.dp) + abs(d.dr) + abs(d.dx) as tot,
                 0.5 * (e.kes / e.es) * (r0.psx / r0.psb) * (e.es / r0.fcm) * case when r0.dw = 1 then 1.0 / greatest(1, 7 - p_t) else 1 end
                   * (d.dp + d.dr + d.dx) ^ 2 * r0.fxm as loss
            from pg_temp._st s
            join pg_temp._r2 r0 on r0.route_id = s.route_id and r0.week = s.week
            join pg_temp._bp p on p.route_id = s.route_id and p.week = s.week
            join pg_temp._gm gm on gm.route_id = s.route_id and gm.week = s.week
            cross join lateral (select
                s.nb * s.fb * s.sb + s.nl * s.fl * s.sl + s.nu * s.fu * s.su as es,
                s.nb * s.fb * s.sb * s.kb + s.nl * s.fl * s.sl * s.kl + s.nu * s.fu * s.su * s.ku as kes,
                s.nb * s.fbn * s.sbn + s.nl * s.fln * s.sln + s.nu * s.fun * s.sun as en,
                s.nb * s.fbn * s.sbn * s.kbn + s.nl * s.fln * s.sln * s.kln + s.nu * s.fun * s.sun * s.kun as ken,
                greatest(0, gm.m * r0.rp - (v_pc * r0.ref + r0.bpm * p.bpe)) as mk) e
            cross join lateral (select
                e.mk * (1 - r0.psb / r0.psx) as dp,
                case when e.en > 1e-9 and e.ken > 0 and e.es > 1e-9 then e.mk * (1 - (e.kes / e.es) / (e.ken / e.en)) else 0 end as dr,
                r0.ps - (gm.m * r0.rp + (1 - r0.bpm) * p.bpe) as dx) d
           where gm.gain > 0 and e.es > 1e-9 and e.kes > 0) c
   where c.route_id = r.route_id and c.week = r.week and c.tot > 0;
end $function$;

-- game.rm_sell
CREATE OR REPLACE FUNCTION game.rm_sell(p_world uuid, p_day integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare
  rw public.worlds%rowtype;
  g record;
  v_w int := game.week_of(p_day);
  v_h int := game.param('sale_weeks')::int;
  v_near int := game.param('rm_near_weeks')::int;
  v_es float8 := greatest(1, game.param('rm_early_scale'))::float8;
  v_ed float8 := game.param('rm_early_dom')::float8;
  v_ei float8 := game.param('rm_early_intl')::float8;
  v_ee float8 := game.param('rm_early_event')::float8;
  v_fp float8 := game.param('rm_flexi_premium')::float8;
  v_region text := game.world_region(p_world);
  t int;
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._g;
  perform game.rm_know(p_world, p_day);    -- 0057: what autopilot knows of each route
  perform game.rm_setup(p_world, p_day);
  perform game.rm_arrivals(true);
  perform game.rm_bands();

  -- connections (as the first engine's network selling): each a pair of the airline's routes through one airport
  drop table if exists pg_temp._cn2;
  create temp table _cn2 on commit drop as
  with legs as (
    select s.route_id, s.airline_id, s.week, s.a, s.b, s.km, h.hub, case when s.a = h.hub then s.b else s.a end as far
      from pg_temp._r2 s cross join lateral (values (s.a), (s.b)) h(hub)
     where s.nw and s.km >= g.conn_min_leg_km)
  select l1.airline_id, l1.week, l1.route_id as r1, l2.route_id as r2, m.a, m.b, m.ref_fare::float8 as ref,
         (l1.km + l2.km) / m.km as det, q.psx, 0::float8 as p1, 0::float8 as p2, false as open_,
         0::float8 as xb, 0::float8 as xl, 0::float8 as xu, 0::float8 as db, 0::float8 as dl, 0::float8 as du, 0::float8 as f
    from legs l1
    join legs l2 on l2.airline_id = l1.airline_id and l2.week = l1.week and l2.hub = l1.hub and l1.far < l2.far
    join public.markets m on m.a = l1.far and m.b = l2.far
    join pg_temp._m2 q on q.a = m.a and q.b = m.b and q.week = l1.week
   where l1.km + l2.km <= g.conn_calc_detour * m.km;

  -- ---------- seven days of selling ----------
  -- day one: every flight week is priced; far ones (rm_near_weeks or more out) sell the whole week's travellers, near
  -- ones a seventh; connections sell the whole week's on this day, at their routes' fares and bid prices then
  update pg_temp._r2 set sopen = (week - 1) * 7 + 1 - p_day >= saver_days;
  perform game.rm_attract();
  perform game.rm_price(0, true);
  update pg_temp._cn2 c set p1 = r1.cpct * r1.ps, p2 = r2.cpct * r2.ps,
         open_ = r1.cpct * r1.ps >= r1.bpe and r2.cpct * r2.ps >= r2.bpe
           and least(r1.cap_e - r1.s_e, r1.cshare * r1.cap_e - r1.s_cx) > 0.5
           and least(r2.cap_e - r2.s_e, r2.cshare * r2.cap_e - r2.s_cx) > 0.5
    from pg_temp._r2 r1, pg_temp._r2 r2
   where r1.route_id = c.r1 and r1.week = c.week and r2.route_id = c.r2 and r2.week = c.week;
  update pg_temp._cn2 c set
    xb = case when c.open_ then game.sell_x(g.seg_biz_a - g.seg_biz_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_biz + g.conn_detour_biz * (c.det - 1)), g.nest_lambda) else 0 end,
    xl = case when c.open_ then game.sell_x(g.seg_lei_a - g.seg_lei_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_lei + g.conn_detour_lei * (c.det - 1)), g.nest_lambda) else 0 end,
    xu = case when c.open_ then game.sell_x(g.seg_bud_a - g.seg_bud_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_bud + g.conn_detour_bud * (c.det - 1)), g.nest_lambda) else 0 end;
  update pg_temp._m2 q set cb_ = s.xb, cl = s.xl, cu = s.xu
    from (select a, b, week, sum(xb) as xb, sum(xl) as xl, sum(xu) as xu from pg_temp._cn2 group by a, b, week) s
   where s.a = q.a and s.b = q.b and s.week = q.week;
  perform game.rm_attract();
  perform game.rm_oracle(0);   -- 0056: what each seat worth would bring this step (reads only)
  perform game.rm_connect();
  perform game.rm_book();

  -- far flight weeks are done for the week: set them aside
  drop table if exists pg_temp._r2f;
  create temp table _r2f on commit drop as select * from pg_temp._r2 where dw > 1;
  delete from pg_temp._r2 where dw > 1;
  drop table if exists pg_temp._b2f;
  create temp table _b2f on commit drop as select b.* from pg_temp._b2 b join pg_temp._r2f f on f.route_id = b.route_id and f.week = b.week;
  delete from pg_temp._b2 b using pg_temp._r2f f where f.route_id = b.route_id and f.week = b.week;
  delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
  update pg_temp._m2 set cb_ = 0, cl = 0, cu = 0;   -- connections sold on day one

  -- days two to seven: near flight weeks only, priced each morning
  for t in 1..6 loop
    update pg_temp._r2 set sopen = (week - 1) * 7 + 1 - (p_day + t) >= saver_days;
    perform game.rm_attract();
    perform game.rm_price(t, false);
    perform game.rm_attract();
    perform game.rm_oracle(t);   -- 0056
    perform game.rm_book();
  end loop;
  insert into pg_temp._r2 select * from pg_temp._r2f;
  insert into pg_temp._b2 select * from pg_temp._b2f;

  perform game.rm_finish(p_world, p_day);
  perform game.rm_history(p_world, p_day);   -- 0054: the week's row for every flight week on sale; reads only what the engine left
  perform game.rm_score(p_world, p_day);     -- 0056: the running best paths, and the score of the flight week now flying
  perform game.rm_learn(p_world, p_day);     -- 0057: autopilot counts the flight week now flying
end $function$;

-- game.rm_oracle
CREATE OR REPLACE FUNCTION game.rm_oracle(p_t integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
 SET enable_memoize TO 'off'
AS $function$
declare
  g record;
  v_daily int := 3;   -- flight weeks this many weeks out or nearer are worked every day; the rest once a week, on day one
  v_pc float8 := game.param('rm_pax_cost')::float8;
  v_fp float8 := game.param('rm_flexi_premium')::float8;
  v_fxb float8 := game.param('rm_flex_biz')::float8;
  v_fxl float8 := game.param('rm_flex_lei')::float8;
  v_fxu float8 := game.param('rm_flex_bud')::float8;
  v_mu float8 := greatest(0.01, game.param('rm_fare_nest'))::float8;
begin
  select * into g from pg_temp._g;
  create temp table if not exists _or (route_id uuid, week int, qe float8[], re float8[], qb float8[], rb float8[],
                                       primary key (route_id, week)) on commit drop;
  insert into pg_temp._or as o (route_id, week, qe, re, qb, rb)
  with base as materialized (
    select r.route_id, r.week, r.ref, r.rp, r.ps, r.pb, r.fxm, r.sb > 0 as hasb, r.psx,
           case when r.dw > 1 then 15 else 30 end as npts,   -- a far flight week, with few travellers yet, on every other fare
           q.ab * w.w as ab, q.al * w.w as al, q.au * w.w as au,   -- this step's travellers, as they really came
           -- what the airline's economy offer is worth to each traveller type at the fares on sale, seats left or not
           game.sell_x(game.rm_iv(u.bs, u.bf, r.sopen, v_mu), g.nest_lambda) as xb,
           game.sell_x(game.rm_iv(u.ls, u.lf, r.sopen, v_mu), g.nest_lambda) as xl,
           game.sell_x(game.rm_iv(u.us, u.uf, r.sopen, v_mu), g.nest_lambda) as xu,
           game.rm_fshare(u.bs, u.bf, r.sopen, v_mu) as fb, game.rm_fshare(u.ls, u.lf, r.sopen, v_mu) as fl,
           game.rm_fshare(u.us, u.uf, r.sopen, v_mu) as fu,
           case when r.sb > 0 then game.sell_x(r.ubb - (g.seg_biz_price * r.pb / (r.ref * g.biz_fare_mult) * r.psx + g.seg_biz_price * (1 - r.psx)), g.nest_lambda) else 0 end as xz,
           -- everyone else in the market as they were: rivals with seats, connections, airlines outside the world
           greatest(0, q.sbt - (r.xbs + r.xbf)) as ob, greatest(0, q.slt - (r.xls + r.xlf)) as ol,
           greatest(0, q.sut - (r.xus + r.xuf)) as ou, greatest(0, q.sbt - r.xbb) as oz
      from pg_temp._r2 r
      join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
      cross join lateral (select r.ube - (g.seg_biz_price * r.ps / r.ref * r.psx + g.seg_biz_price * (1 - r.psx)) as bs, r.ube - g.seg_biz_price * (r.pf / r.ref * r.psx + (1 - r.psx) - v_fxb) as bf,
                                 r.ule - (g.seg_lei_price * r.ps / r.ref * r.psx + g.seg_lei_price * (1 - r.psx)) as ls, r.ule - g.seg_lei_price * (r.pf / r.ref * r.psx + (1 - r.psx) - v_fxl) as lf,
                                 r.uue - (g.seg_bud_price * r.ps / r.ref * r.psx + g.seg_bud_price * (1 - r.psx)) as us, r.uue - g.seg_bud_price * (r.pf / r.ref * r.psx + (1 - r.psx) - v_fxu) as uf) u
      -- the share of the week's travellers this step stands for: a far flight week sells its whole week on day one
      -- (as in the engine); a near one a seventh a day, worked daily in its last weeks and in one go before that
      cross join lateral (select case when r.dw > 1 or (r.n > v_daily and p_t = 0) then 1.0 when r.n <= v_daily then 1 / 7.0 end::float8 as w) w
     where w.w is not null and q.ab + q.al + q.au > 1e-9),
  fare as materialized (   -- fares from 0.3 to 3.2 times the reference: the travellers and the money each brings
    select b.route_id, b.week, b.ref, m.j, m.m * b.rp as f, m.m * b.rp * g.biz_fare_mult as fz,
           dd.db + dd.dl + dd.du as d,
           (dd.db * (m.m * b.rp + b.fb * v_fp * b.ref) + dd.dl * (m.m * b.rp + b.fl * v_fp * b.ref)
            + dd.du * (m.m * b.rp + b.fu * v_fp * b.ref)) * b.fxm as rev,
           dd.dz, dd.dz * m.m * b.rp * g.biz_fare_mult * b.fxm as revz
      from base b
      cross join lateral (select i as j, (0.3 + 2.9 * i / (b.npts - 1))::float8 as m from generate_series(0, b.npts - 1) i) m
      -- (each step below ends in "offset 0" so that it is worked out once per fare: without it the planner folds the
      -- steps into one expression and repeats every exp() many times over)
      cross join lateral (select
          b.xb * exp(greatest(-300, least(300, -g.seg_biz_price * b.psx * (m.m * b.rp - b.ps) / (g.nest_lambda * b.ref)))) as xb,
          b.xl * exp(greatest(-300, least(300, -g.seg_lei_price * b.psx * (m.m * b.rp - b.ps) / (g.nest_lambda * b.ref)))) as xl,
          b.xu * exp(greatest(-300, least(300, -g.seg_bud_price * b.psx * (m.m * b.rp - b.ps) / (g.nest_lambda * b.ref)))) as xu,
          case when b.hasb then b.xz * exp(greatest(-300, least(300, -g.seg_biz_price * b.psx * (m.m * b.rp * g.biz_fare_mult - b.pb)
                                                 / (g.nest_lambda * b.ref * g.biz_fare_mult)))) else 0 end as xz offset 0) x1
      cross join lateral (select
          b.ab * x1.xb * game.sell_k(greatest(1e-12, b.ob + x1.xb), g.nest_lambda) as db,
          b.al * x1.xl * game.sell_k(greatest(1e-12, b.ol + x1.xl), g.nest_lambda) as dl,
          b.au * x1.xu * game.sell_k(greatest(1e-12, b.ou + x1.xu), g.nest_lambda) as du,
          case when b.hasb then b.ab * x1.xz * game.sell_k(greatest(1e-12, b.oz + x1.xz), g.nest_lambda) else 0 end as dz offset 0) dd)
  -- for each seat worth, the fare that earns most above cost and that worth: its travellers and its money
  select y.route_id, y.week, array[y.da[(y.e0 & 31)::int + 1], y.da[(y.e1 & 31)::int + 1], y.da[(y.e2 & 31)::int + 1], y.da[(y.e3 & 31)::int + 1], y.da[(y.e4 & 31)::int + 1], y.da[(y.e5 & 31)::int + 1], y.da[(y.e6 & 31)::int + 1], y.da[(y.e7 & 31)::int + 1], y.da[(y.e8 & 31)::int + 1], y.da[(y.e9 & 31)::int + 1]],
         array[y.ra[(y.e0 & 31)::int + 1], y.ra[(y.e1 & 31)::int + 1], y.ra[(y.e2 & 31)::int + 1], y.ra[(y.e3 & 31)::int + 1], y.ra[(y.e4 & 31)::int + 1], y.ra[(y.e5 & 31)::int + 1], y.ra[(y.e6 & 31)::int + 1], y.ra[(y.e7 & 31)::int + 1], y.ra[(y.e8 & 31)::int + 1], y.ra[(y.e9 & 31)::int + 1]],
         array[y.dza[(y.z0 & 31)::int + 1], y.dza[(y.z1 & 31)::int + 1], y.dza[(y.z2 & 31)::int + 1], y.dza[(y.z3 & 31)::int + 1], y.dza[(y.z4 & 31)::int + 1], y.dza[(y.z5 & 31)::int + 1], y.dza[(y.z6 & 31)::int + 1], y.dza[(y.z7 & 31)::int + 1], y.dza[(y.z8 & 31)::int + 1], y.dza[(y.z9 & 31)::int + 1]],
         array[y.rza[(y.z0 & 31)::int + 1], y.rza[(y.z1 & 31)::int + 1], y.rza[(y.z2 & 31)::int + 1], y.rza[(y.z3 & 31)::int + 1], y.rza[(y.z4 & 31)::int + 1], y.rza[(y.z5 & 31)::int + 1], y.rza[(y.z6 & 31)::int + 1], y.rza[(y.z7 & 31)::int + 1], y.rza[(y.z8 & 31)::int + 1], y.rza[(y.z9 & 31)::int + 1]]
    from (select f.route_id, f.week,
                 array_agg(f.d order by f.j) as da, array_agg(f.rev order by f.j) as ra,
                 array_agg(f.dz order by f.j) as dza, array_agg(f.revz order by f.j) as rza,
                 max((round((f.f - (v_pc + 0) * f.ref) * f.d)::bigint << 5) + f.j) as e0,
                 max((round((f.f - (v_pc + 0.1) * f.ref) * f.d)::bigint << 5) + f.j) as e1,
                 max((round((f.f - (v_pc + 0.2) * f.ref) * f.d)::bigint << 5) + f.j) as e2,
                 max((round((f.f - (v_pc + 0.35) * f.ref) * f.d)::bigint << 5) + f.j) as e3,
                 max((round((f.f - (v_pc + 0.5) * f.ref) * f.d)::bigint << 5) + f.j) as e4,
                 max((round((f.f - (v_pc + 0.7) * f.ref) * f.d)::bigint << 5) + f.j) as e5,
                 max((round((f.f - (v_pc + 0.95) * f.ref) * f.d)::bigint << 5) + f.j) as e6,
                 max((round((f.f - (v_pc + 1.25) * f.ref) * f.d)::bigint << 5) + f.j) as e7,
                 max((round((f.f - (v_pc + 1.6) * f.ref) * f.d)::bigint << 5) + f.j) as e8,
                 max((round((f.f - (v_pc + 2.1) * f.ref) * f.d)::bigint << 5) + f.j) as e9,
                 max((round((f.fz - (v_pc + 0) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z0,
                 max((round((f.fz - (v_pc + 0.1) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z1,
                 max((round((f.fz - (v_pc + 0.2) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z2,
                 max((round((f.fz - (v_pc + 0.35) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z3,
                 max((round((f.fz - (v_pc + 0.5) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z4,
                 max((round((f.fz - (v_pc + 0.7) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z5,
                 max((round((f.fz - (v_pc + 0.95) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z6,
                 max((round((f.fz - (v_pc + 1.25) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z7,
                 max((round((f.fz - (v_pc + 1.6) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z8,
                 max((round((f.fz - (v_pc + 2.1) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z9
            from fare f group by f.route_id, f.week) y
  on conflict (route_id, week) do update
    set qe = game.vadd(o.qe, excluded.qe), re = game.vadd(o.re, excluded.re), qb = game.vadd(o.qb, excluded.qb), rb = game.vadd(o.rb, excluded.rb);
end $function$;

-- game.rm_score
CREATE OR REPLACE FUNCTION game.rm_score(p_world uuid, p_day integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare
  g record;
  v_w int := game.week_of(p_day);
  v_l float8[] := game.oracle_grid();
begin
  if to_regclass('pg_temp._or') is null then return; end if;
  select * into g from pg_temp._g;
  insert into game.route_week_oracle as o (route_id, week, from_week, sold0_e, sold0_b, rev0_e, rev0_b, qe, re, qb, rb, lp, lr, lo)
  select a.route_id, a.week, v_w, greatest(0, z.s_e - z.s_cx), z.s_b,
         (x.rev_e - coalesce(x.rev_cx, 0)) - (z.rev_e - z.rev_cx) * z.fxm, x.rev_b - z.rev_b * z.fxm,
         a.qe, a.re, a.qb, a.rb, z.l_ps, z.l_rv, z.l_ot   -- 0057: the week's estimates of money lost, by cause
    from pg_temp._or a
    join pg_temp._r2 z on z.route_id = a.route_id and z.week = a.week
    join public.route_weeks x on x.route_id = a.route_id and x.week = a.week
  on conflict (route_id, week) do update
    set qe = game.vadd(o.qe, excluded.qe), re = game.vadd(o.re, excluded.re),
        qb = game.vadd(o.qb, excluded.qb), rb = game.vadd(o.rb, excluded.rb),
        lp = o.lp + excluded.lp, lr = o.lr + excluded.lr, lo = o.lo + excluded.lo;

  -- the flight week now flying has sold its last seat: score it
  insert into public.route_week_scores (route_id, week, from_week, whole, ask, earned, could, best_path, pax_cost, could_free, spoil, spill,
    q_e, q_could_e, q_free_e, cap_e, q_b, q_could_b, q_free_b, cap_b, seat_e, seat_b, c_fc, c_ps, c_rv, c_ot, flown)
  select s.route_id, s.week, s.from_week, s.sold0_e + s.sold0_b < 0.5, s.ask,
         s.earned, s.could, s.or_e + s.or_b + s.cx, s.pax_cost, greatest(s.could, s.free_e + s.free_b + s.cx), sp.spoil, s.could - s.earned - sp.spoil,
         s.q_e, s.oq_e, s.fq_e, s.cap_e, s.q_b, s.oq_b, s.fq_b, s.cap_b, s.seat_e, s.seat_b,
         -- 0057: the gap by cause. The three estimates, cut to fit the gap; the rest is the forecast's
         (s.could - s.earned) - (s.lp + s.lr + s.lo) * cs.f, s.lp * cs.f, s.lr * cs.f, s.lo * cs.f,
         (select k.flown from game.route_knowledge k where k.route_id = s.route_id)
    from (
      select t.*, t.e_e + t.e_b + t.cx as earned,
             -- never less than what was earned (travellers a rival turned away, who then came, are not in the sums)
             greatest(t.e_e, t.or_e) + greatest(t.e_b, t.or_b) + t.cx as could
        from (
          select o.route_id, o.week, o.from_week, o.sold0_e, o.sold0_b, o.lp, o.lr, o.lo,
                 ((x.seats_e + x.seats_b) * z.km)::float8 as ask,
                 game.param('rm_pax_cost')::float8 * z.ref as pax_cost,
                 (x.rev_e - coalesce(x.rev_cx, 0)) - o.rev0_e as e_e, x.rev_b - o.rev0_b as e_b, coalesce(x.rev_cx, 0)::float8 as cx,
                 (x.bk_be + x.bk_l + x.bk_u - coalesce(x.bk_cx, 0)) - o.sold0_e as q_e, x.bk_b - o.sold0_b as q_b,
                 ce.cap as cap_e, cb.cap as cap_b,
                 pe.q as oq_e, pe.r as or_e, pe.w * z.ref as seat_e, o.qe[1] as fq_e, o.re[1] as free_e,
                 pb.q as oq_b, pb.r as or_b, pb.w * z.ref * z.bm as seat_b, o.qb[1] as fq_b, o.rb[1] as free_b
            from game.route_week_oracle o
            join (select r.route_id, r.week, r.km, r.ref, r.cap_e, r.cap_b, g.biz_fare_mult::float8 as bm
                    from pg_temp._r2 r) z on z.route_id = o.route_id and z.week = o.week
            join public.route_weeks x on x.route_id = o.route_id and x.week = o.week
            -- the seats local travellers had in those weeks: the cabin, less connections, less what was sold before
            cross join lateral (select greatest(0, z.cap_e - coalesce(x.bk_cx, 0) - o.sold0_e)::float8 as cap) ce
            cross join lateral (select greatest(0, z.cap_b - o.sold0_b)::float8 as cap) cb
            cross join lateral game.oracle_pick(o.qe, o.re, v_l, ce.cap) pe
            cross join lateral game.oracle_pick(o.qb, o.rb, v_l, cb.cap) pb
           where o.week = v_w and exists (select 1 from public.routes rt where rt.id = o.route_id and rt.world_id = p_world)) t) s
    cross join lateral (select least(s.could - s.earned,
                                     greatest(0, s.oq_e - s.q_e) * coalesce(s.or_e / nullif(s.oq_e, 0), 0)
                                     + greatest(0, s.oq_b - s.q_b) * coalesce(s.or_b / nullif(s.oq_b, 0), 0)) as spoil) sp
    cross join lateral (select case when s.lp + s.lr + s.lo > 0 then least(1, (s.could - s.earned) / (s.lp + s.lr + s.lo)) else 0 end as f) cs
  on conflict (route_id, week) do nothing;
  delete from game.route_week_oracle o using public.routes rt where rt.id = o.route_id and rt.world_id = p_world and o.week <= v_w;
end $function$;

-- game.truth_route
CREATE OR REPLACE FUNCTION game.truth_route(p_world uuid, p_a text, p_b text, p_week integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rw public.worlds%rowtype; m public.markets%rowtype; pa public.airports%rowtype; pb public.airports%rowtype;
  g record;
  v_region text; v_now int; v_ref float8; v_lam float8; v_psx float8;
  v_sb float8; v_sl float8; v_su float8; v_grow float8;
  v_fb float8; v_fl float8; v_fu float8; v_events jsonb; v_has_ev boolean; v_th float8;
  v_gb float8; v_gl float8; v_gu float8; v_gems jsonb;
  v_nz float8; v_eb float8; v_el float8; v_eu float8; v_tb float8; v_tl float8; v_tu float8;
  v_ub float8; v_ul float8; v_uu float8; v_pb0 float8; v_pl0 float8; v_pu0 float8; v_pb1 float8; v_pl1 float8; v_pu1 float8;
  v_curve jsonb; v_bands jsonb; v_fares jsonb; v_year jsonb; v_feed jsonb; v_air jsonb;
  v_mf float8; v_fly numeric; v_turn numeric; v_seats numeric; v_days int; v_study jsonb; v_country text;
  v_s0b float8; v_s0l float8; v_s0u float8; v_grow0 float8;
begin
  select * into rw from public.worlds where id = p_world;
  if not found then raise exception 'There is no such world'; end if;
  if p_week is null or p_week < 1 then raise exception 'A flight week is 1 or later'; end if;
  select * into m from public.markets where a = least(upper(p_a), upper(p_b)) and b = greatest(upper(p_a), upper(p_b));
  if not found then raise exception 'There is no market between % and %', p_a, p_b; end if;
  select * into pa from public.airports where iata = m.a;
  select * into pb from public.airports where iata = m.b;
  v_region := game.world_region(p_world);
  v_now := game.week_of(rw.game_day + 1);
  select * into g from jsonb_to_record(game.params_for(p_world)) as x(
    seg_biz_a float8, seg_biz_price float8, seg_biz_freq float8, seg_biz_comfort float8,
    seg_lei_a float8, seg_lei_price float8, seg_lei_freq float8, seg_lei_comfort float8,
    seg_bud_a float8, seg_bud_price float8, seg_bud_freq float8, seg_bud_comfort float8,
    biz_fare_mult float8, nest_lambda float8, growth_year float8, growth_year_intl float8, season_start_month float8,
    demand_noise_sd float8, noshow_biz float8, noshow_lei float8, noshow_bud float8, noshow_market_sd float8,
    conn_stop_biz float8, conn_stop_lei float8, conn_stop_bud float8, conn_detour_biz float8, conn_detour_lei float8,
    conn_detour_bud float8, conn_calc_detour float8, conn_recapture float8, conn_min_leg_km float8);
  -- 0054: a week of selling already played has its own fare level on record; later weeks use today's
  v_ref := m.ref_fare::float8 * coalesce((select ww.fare_index from public.world_weeks ww
                                           where ww.world_id = p_world and ww.week = p_week), rw.fare_index, 1)::float8;
  v_lam := g.nest_lambda;

  -- the week's travellers, exactly as game.rm_setup: season, growth and the world's size, festivals and events
  select s.biz, s.lei, s.bud into v_sb, v_sl, v_su from public.season_factors s
   where s.month = ((g.season_start_month::int - 1 + ((((p_week - 1) * 7 + 4 - 1) % 364) * 12) / 364) % 12) + 1;
  v_grow := power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end,
                  ((p_week - 1) * 7 + 3) / 364.0) * rw.demand_scale;
  select (1 + coalesce(sum(e.biz - 1), 0) / 7.0)::float8, (1 + coalesce(sum(e.lei - 1), 0) / 7.0)::float8,
         (1 + coalesce(sum(e.bud - 1), 0) / 7.0)::float8, coalesce(jsonb_agg(distinct e.name), '[]'::jsonb), count(*) > 0
    into v_fb, v_fl, v_fu, v_events, v_has_ev
    from generate_series(0, 6) dd
    join public.demand_events e
      on (((p_week - 1) * 7 + dd) % 364 + 1 - e.start_doy + 364) % 364 < e.days
     and e.region = v_region
     and (e.domestic is null or e.domestic = not m.intl)
     and (e.airports is null or m.a = any (e.airports) or m.b = any (e.airports))
     and (e.regions is null or pa.region = any (e.regions) or pb.region = any (e.regions));
  v_th := least(0.9, case when m.intl then game.param('rm_early_intl') else game.param('rm_early_dom') end::float8
                     + case when v_has_ev then game.param('rm_early_event')::float8 else 0 end);
  -- hidden demand (gems) and the week's swing: what the airlines do not expect
  -- (greatest and least skip a null, so a week with no gem must give 0 before them, not the 300 limit)
  select exp(greatest(-300, least(300, coalesce(sum(ln(x.fb)), 0)))), exp(greatest(-300, least(300, coalesce(sum(ln(x.fl)), 0)))),
         exp(greatest(-300, least(300, coalesce(sum(ln(x.fu)), 0)))),
         coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'factor', round(x.m::numeric, 2)) order by x.kind), '[]'::jsonb)
    into v_gb, v_gl, v_gu, v_gems
    from game.gem_market(p_world, m.a, m.b, p_week, p_week) x;
  v_nz := exp(greatest(-300, least(300, g.demand_noise_sd / sqrt(7) * game.hash_normal(p_world::text || m.a || m.b || p_week)
                                        - g.demand_noise_sd ^ 2 / 14)));
  v_eb := 7 * m.n_biz * v_sb * v_fb * v_grow; v_el := 7 * m.n_lei * v_sl * v_fl * v_grow; v_eu := 7 * m.n_bud * v_su * v_fu * v_grow;
  v_tb := v_eb * v_gb * v_nz; v_tl := v_el * v_gl * v_nz; v_tu := v_eu * v_gu * v_nz;

  -- the booking curve: the share who have come to book by each week out (51 weeks out first, departure last), and
  -- the mix of travellers arriving in each stretch of the sale
  select jsonb_build_object(
           'weeks_out', jsonb_agg(c.n order by c.n desc),
           'business', jsonb_agg(round(c.cb::numeric, 4) order by c.n desc),
           'leisure', jsonb_agg(round(c.cl::numeric, 4) order by c.n desc),
           'budget', jsonb_agg(round(c.cu::numeric, 4) order by c.n desc),
           'all', jsonb_agg(round(((c.cb * v_tb + c.cl * v_tl + c.cu * v_tu) / nullif(v_tb + v_tl + v_tu, 0))::numeric, 4) order by c.n desc))
    into v_curve
    from (select t.n, sum(t.b) over w as cb, sum(t.l) over w as cl, sum(t.u) over w as cu
            from game.truth_curve(p_world, v_th) t window w as (order by t.n desc)) c;

  -- one airline alone, two round trips a day, a standard cabin (as public.route_study): P(fly) = e^U / (1 + e^U)
  v_psx := game.market_ps(p_world, m.a, m.b);   -- 0057
  v_ub := g.seg_biz_a + g.seg_biz_freq * ln(3) + g.seg_biz_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  v_ul := g.seg_lei_a + g.seg_lei_freq * ln(3) + g.seg_lei_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  v_uu := g.seg_bud_a + g.seg_bud_freq * ln(3) + g.seg_bud_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  select jsonb_agg(jsonb_build_object('pct', f.pct, 'fare', round(v_ref * f.pct / 100.0),
           'business', round(v_tb * q.pb), 'leisure', round(v_tl * q.pl), 'budget', round(v_tu * q.pu),
           'all', round(v_tb * q.pb + v_tl * q.pl + v_tu * q.pu)) order by f.pct)
    into v_fares
    from generate_series(50, 200, 10) f(pct)
    cross join lateral (select 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price * (f.pct / 100.0 * v_psx + (1 - v_psx))))))) as pb,
                               1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price * (f.pct / 100.0 * v_psx + (1 - v_psx))))))) as pl,
                               1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price * (f.pct / 100.0 * v_psx + (1 - v_psx))))))) as pu) q;
  v_pb0 := 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price)))));
  v_pl0 := 1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price)))));
  v_pu0 := 1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price)))));
  v_pb1 := 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price * (1 + 0.1 * v_psx))))));
  v_pl1 := 1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price * (1 + 0.1 * v_psx))))));
  v_pu1 := 1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price * (1 + 0.1 * v_psx))))));
  -- bookings lost to a fare 10% up, by the mix of travellers who book in each stretch of the sale
  select jsonb_agg(jsonb_build_object('weeks_out', b.label,
           'fall_pct', round((100 * (1 - (b.wb * v_pb1 + b.wl * v_pl1 + b.wu * v_pu1) / nullif(b.wb * v_pb0 + b.wl * v_pl0 + b.wu * v_pu0, 0)))::numeric, 1),
           'business_share', round((b.wb / nullif(b.wb + b.wl + b.wu, 0))::numeric, 3)) order by b.band)
    into v_bands
    from (select case when t.n <= 1 then 0 when t.n <= 4 then 1 when t.n <= 12 then 2 else 3 end as band,
                 case when t.n <= 1 then '0 to 1' when t.n <= 4 then '2 to 4' when t.n <= 12 then '5 to 12' else '13 or more' end as label,
                 sum(t.b) * v_tb as wb, sum(t.l) * v_tl as wl, sum(t.u) * v_tu as wu
            from game.truth_curve(p_world, v_th) t group by 1, 2) b;

  -- the coming year, week by week: what airlines expect, and the truth with hidden demand and each week's swing
  select jsonb_agg(jsonb_build_object('week', w.week, 'expected', round(t.e), 'truth', round(t.t),
           'festival', ev.names, 'hidden', gm.week is not null) order by w.week)
    into v_year
    from generate_series(v_now, v_now + game.param('sale_weeks')::int - 1) w(week)
    join public.season_factors s
      on s.month = ((g.season_start_month::int - 1 + ((((w.week - 1) * 7 + 4 - 1) % 364) * 12) / 364) % 12) + 1
    cross join lateral (
      select (1 + coalesce(sum(e.biz - 1), 0) / 7.0)::float8 as fb, (1 + coalesce(sum(e.lei - 1), 0) / 7.0)::float8 as fl,
             (1 + coalesce(sum(e.bud - 1), 0) / 7.0)::float8 as fu, coalesce(jsonb_agg(distinct e.name), '[]'::jsonb) as names
        from generate_series(0, 6) dd
        join public.demand_events e
          on (((w.week - 1) * 7 + dd) % 364 + 1 - e.start_doy + 364) % 364 < e.days
         and e.region = v_region
         and (e.domestic is null or e.domestic = not m.intl)
         and (e.airports is null or m.a = any (e.airports) or m.b = any (e.airports))
         and (e.regions is null or pa.region = any (e.regions) or pb.region = any (e.regions))) ev
    left join (select x.week, exp(greatest(-300, least(300, sum(ln(x.fb))))) as fb, exp(greatest(-300, least(300, sum(ln(x.fl))))) as fl,
                      exp(greatest(-300, least(300, sum(ln(x.fu))))) as fu
                 from game.gem_market(p_world, m.a, m.b, v_now, v_now + game.param('sale_weeks')::int - 1) x
                where abs(x.m - 1) > 0.0001 group by x.week) gm on gm.week = w.week
    cross join lateral (
      select 7 * power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end,
                       ((w.week - 1) * 7 + 3) / 364.0) * rw.demand_scale as k,
             exp(greatest(-300, least(300, g.demand_noise_sd / sqrt(7) * game.hash_normal(p_world::text || m.a || m.b || w.week)
                                           - g.demand_noise_sd ^ 2 / 14))) as nz) f
    cross join lateral (
      select f.k * (m.n_biz * s.biz * ev.fb + m.n_lei * s.lei * ev.fl + m.n_bud * s.bud * ev.fu) as e,
             f.k * f.nz * (m.n_biz * s.biz * ev.fb * coalesce(gm.fb, 1) + m.n_lei * s.lei * ev.fl * coalesce(gm.fl, 1)
                           + m.n_bud * s.bud * ev.fu * coalesce(gm.fu, 1)) as t) t;

  -- the city pairs that could flow over this route: travellers between X and one end who could change at the other
  -- (the engine's limits: each leg conn_min_leg_km or longer, the way round at most conn_calc_detour times direct)
  select coalesce(jsonb_agg(to_jsonb(q) order by q.travellers desc, q.pair), '[]'::jsonb) into v_feed
    from (
      select x.other || ' – ' || x.far as pair, x.via as change_at, least(x.other, x.via) || ' – ' || greatest(x.other, x.via) as other_sector,
             round(x.t) as travellers, round(((x.detour - 1) * 100)::numeric) as detour_pct
        from (
          select h.via, h.far, case when mk.a = h.far then mk.b else mk.a end as other,
                 (7 * (mk.n_biz + mk.n_lei + mk.n_bud) * rw.demand_scale)::float8 as t,
                 (lg.km + m.km)::float8 / nullif(mk.km, 0) as detour, lg.km as leg_km
            from (values (m.a, m.b), (m.b, m.a)) h(via, far)
            join public.markets mk on (mk.a = h.far or mk.b = h.far) and h.via not in (mk.a, mk.b)
            join public.markets lg on lg.a = least(h.via, case when mk.a = h.far then mk.b else mk.a end)
                                  and lg.b = greatest(h.via, case when mk.a = h.far then mk.b else mk.a end)) x
        join public.airports ap on ap.iata = x.other and (ap.home = v_region or v_region = any (ap.seen_in))
       where x.detour <= g.conn_calc_detour and x.leg_km >= g.conn_min_leg_km and m.km >= g.conn_min_leg_km
       order by x.t desc limit 12) q;

  -- what a study would report today, before its own error (public.route_study)
  select sum(d.pax_econ + d.pax_biz), sum(d.spill), sum(d.seats_econ + d.seats_biz), count(distinct d.game_day)
    into v_fly, v_turn, v_seats, v_days
    from public.routes r join public.route_daily d on d.route_id = r.id and d.game_day > rw.game_day - 28
   where r.world_id = p_world and least(r.origin, r.dest) = m.a and greatest(r.origin, r.dest) = m.b;
  if coalesce(v_fly, 0) > 0 then
    v_study := jsonb_build_object('flown', true, 'flying_day', round(v_fly / v_days / 2), 'turned_away_day', round(v_turn / v_days / 2),
                                  'load', round(least(1, v_fly / nullif(v_seats, 0)), 3));
  else
    select s.biz, s.lei, s.bud into v_s0b, v_s0l, v_s0u from public.season_factors s
     where s.month = ((g.season_start_month::int - 1 + ((((rw.game_day + 1) - 1) % 364) * 12) / 364) % 12) + 1;
    v_grow0 := power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end, rw.game_day / 364.0) * rw.demand_scale;
    v_study := jsonb_build_object('flown', false,
      'untapped_day', round(((m.n_biz * v_s0b * v_pb0 + m.n_lei * v_s0l * v_pl0 + m.n_bud * v_s0u * v_pu0) * v_grow0)::numeric));
  end if;
  v_study := v_study || jsonb_build_object(
    'quick_width', game.param('study_quick_width'), 'full_width', game.param('study_full_width'),
    'next_quarter', round(game.season_mix(rw.game_day + 1 + 91, m.n_biz, m.n_lei, m.n_bud) / game.season_mix(rw.game_day + 1, m.n_biz, m.n_lei, m.n_bud)
                          * power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end, 91 / 364.0)::numeric, 2));

  -- the airlines flying it that week
  select coalesce(jsonb_agg(jsonb_build_object(
           'code', al.code, 'name', al.name, 'computer', al.is_ai,
           'flights', x.trips, 'seats_economy', x.seats_e, 'seats_business', x.seats_b, 'seat_km', round((x.seats_e + x.seats_b) * m.km),
           'booked', jsonb_build_object('business_in_economy', round(x.bk_be), 'leisure', round(x.bk_l), 'budget', round(x.bk_u),
                                        'business_cabin', round(x.bk_b), 'flexi', round(x.bk_f),
                                        'connecting', round(coalesce(x.bk_cx, 0) + coalesce(x.bk_cxb, 0))),
           'fares', jsonb_build_object('saver', x.price_e, 'flexi', x.price_f, 'business', x.price_b, 'saver_open', x.saver_open),
           'seat_value', jsonb_build_object('economy', round(x.bid_e), 'business', round(x.bid_b)),
           'revenue', round(x.rev_e + x.rev_b), 'connecting_revenue', round(coalesce(x.rev_cx, 0)),
           'expected_economy', round(x.exp_e), 'turned_away', round(x.spill),
           'flown', case when x.flown_e is not null then jsonb_build_object(
                      'economy', round(x.flown_e), 'business', round(x.flown_b), 'revenue', round(x.rev_flown_e + x.rev_flown_b),
                      'no_shows', round(x.noshow), 'denied', round(x.denied), 'empty', round(x.spoil)) end,
           'curve', jsonb_build_object('sold', to_jsonb(x.sold_n), 'fare', to_jsonb(x.price_n), 'seat_value', to_jsonb(x.bid_n)),
           'by_hand', (select to_jsonb(wp) - 'route_id' - 'week' - 'set_day' from public.route_week_plans wp
                        where wp.route_id = x.route_id and wp.week = x.week),
           'selling_way', x.strategy,
           -- 0057: what autopilot believes: its forecast against the market's expected travellers, its price estimate
           'autopilot', (select jsonb_build_object('flown_weeks', bl.flown, 'first_guess', bl.prior_src,
                           'forecast_pct', round((100 * (bl.fcm - 1))::numeric, 1), 'route_pct', round((100 * (exp(bl.lvl) - 1))::numeric, 1),
                           'price_estimate', round(bl.psb::numeric, 3), 'price_truth', round(bl.psx::numeric, 3))
                           from game.ap_belief(x.route_id, x.week) bl),
           -- 0056: what the flight week earned of what it could have
           'score', (select jsonb_build_object('earned', round(sc.earned::float8::numeric), 'could', round(sc.could::float8::numeric),
                       'share', round((sc.earned / nullif(sc.could, 0))::float8::numeric, 3), 'spoil', round(sc.spoil::float8::numeric), 'spill', round(sc.spill::float8::numeric),
                       'more_seats', round((sc.could_free - sc.could)::float8::numeric), 'seat_worth', round(sc.seat_e::float8::numeric),
                       'rask', round((sc.earned / nullif(sc.ask, 0))::float8::numeric, 2), 'rask_could', round((sc.could / nullif(sc.ask, 0))::float8::numeric, 2),
                       'carried', round(sc.q_e::float8::numeric), 'could_carry', round(sc.q_could_e::float8::numeric), 'wanted', round(sc.q_free_e::float8::numeric),
                       'seats', round(sc.cap_e::float8::numeric), 'since_week', sc.from_week, 'whole', sc.whole,
                       'flown_weeks', sc.flown, 'causes', case when sc.c_fc is not null then jsonb_build_object(
                         'forecast', round(sc.c_fc::float8::numeric), 'price_sensitivity', round(sc.c_ps::float8::numeric),
                         'rival_fares', round(sc.c_rv::float8::numeric), 'selling_way', round(sc.c_ot::float8::numeric)) end)
                       from public.route_week_scores sc where sc.route_id = x.route_id and sc.week = x.week),
           -- 0054: the flight week, week of selling by week of selling (nearest first)
           'history', (select coalesce(jsonb_agg(jsonb_build_object(
                         'weeks_out', h.week - h.sell_week,
                         'business', round((h.b_bs + h.b_bf + h.b_cb)::numeric, 1), 'leisure', round((h.b_ls + h.b_lf + h.b_cl)::numeric, 1),
                         'budget', round((h.b_us + h.b_uf + h.b_cu)::numeric, 1), 'business_cabin', round(h.b_bb::numeric, 1),
                         'flexi', round((h.b_bf + h.b_lf + h.b_uf)::numeric, 1), 'connecting', round((h.b_cb + h.b_cl + h.b_cu)::numeric, 1),
                         'saver', h.price_s, 'flexi_fare', h.price_f, 'business_fare', h.price_b, 'saver_open', h.saver_open,
                         'seat_value', round(h.bid_e::numeric), 'rival_low', h.rival_low, 'turned_away', round(h.lost::numeric, 1),
                         'taken', round((h.rev_e + h.rev_b)::float8::numeric), 'still_expected', round((h.fc_b + h.fc_l + h.fc_u)::numeric),
                         'by_hand', h.by_hand) order by h.sell_week desc), '[]'::jsonb)
                         from public.route_week_history h where h.route_id = x.route_id and h.week = x.week)) order by al.code), '[]'::jsonb)
    into v_air
    from public.route_weeks x
    join public.routes r on r.id = x.route_id
    join public.airlines al on al.id = x.airline_id
   where x.world_id = p_world and x.week = p_week and least(r.origin, r.dest) = m.a and greatest(r.origin, r.dest) = m.b;

  v_mf := exp(greatest(-300, least(300, g.noshow_market_sd * game.hash_normal('ns:' || m.a || m.b) - g.noshow_market_sd ^ 2 / 2)));
  v_country := case when pa.home is distinct from v_region then pa.country when pb.home is distinct from v_region then pb.country end;

  return jsonb_build_object(
    'pair', jsonb_build_object('a', m.a, 'b', m.b, 'city_a', pa.city, 'city_b', pb.city, 'km', m.km, 'international', m.intl,
                               'week', p_week, 'week_now', v_now, 'flown', p_week < v_now),
    'travellers', jsonb_build_object(
      'expected', jsonb_build_object('business', round(v_eb), 'leisure', round(v_el), 'budget', round(v_eu), 'all', round(v_eb + v_el + v_eu)),
      'truth', jsonb_build_object('business', round(v_tb), 'leisure', round(v_tl), 'budget', round(v_tu), 'all', round(v_tb + v_tl + v_tu)),
      'share', jsonb_build_object('business', round((v_tb / nullif(v_tb + v_tl + v_tu, 0))::numeric, 3),
                                  'leisure', round((v_tl / nullif(v_tb + v_tl + v_tu, 0))::numeric, 3),
                                  'budget', round((v_tu / nullif(v_tb + v_tl + v_tu, 0))::numeric, 3)),
      'parts', jsonb_build_object(
        'ordinary_week', jsonb_build_object('business', round(7 * m.n_biz * rw.demand_scale), 'leisure', round(7 * m.n_lei * rw.demand_scale),
                                            'budget', round(7 * m.n_bud * rw.demand_scale)),
        'season', jsonb_build_object('business', v_sb, 'leisure', v_sl, 'budget', v_su),
        'growth', round((v_grow / nullif(rw.demand_scale, 0))::numeric, 3),
        'festival', jsonb_build_object('business', round(v_fb::numeric, 3), 'leisure', round(v_fl::numeric, 3), 'budget', round(v_fu::numeric, 3)),
        'hidden', jsonb_build_object('business', round(v_gb::numeric, 3), 'leisure', round(v_gl::numeric, 3), 'budget', round(v_gu::numeric, 3)),
        'swing', round(v_nz::numeric, 3)),
      'festivals', v_events, 'hidden_demand', v_gems),
    'booking_curve', v_curve,
    'fares', jsonb_build_object('reference', round(v_ref), 'business_cabin', round(v_ref * g.biz_fare_mult), 'at_fare', v_fares),
    'sensitivity', jsonb_build_object(
      'market_factor', round(v_psx::numeric, 3),   -- 0057: this market against the region
      'fall_pct', jsonb_build_object('business', round((100 * (1 - v_pb1 / nullif(v_pb0, 0)))::numeric, 1),
                                     'leisure', round((100 * (1 - v_pl1 / nullif(v_pl0, 0)))::numeric, 1),
                                     'budget', round((100 * (1 - v_pu1 / nullif(v_pu0, 0)))::numeric, 1)),
      'by_weeks_out', v_bands,
      'switch_keep_pct', jsonb_build_object(
        'business', round((100 / (1 + exp(greatest(-300, least(300, g.seg_biz_price * v_psx * 0.1 / v_lam)))))::numeric, 1),
        'leisure', round((100 / (1 + exp(greatest(-300, least(300, g.seg_lei_price * v_psx * 0.1 / v_lam)))))::numeric, 1),
        'budget', round((100 / (1 + exp(greatest(-300, least(300, g.seg_bud_price * v_psx * 0.1 / v_lam)))))::numeric, 1))),
    'connections', jsonb_build_object(
      'stop_pct_of_fare', jsonb_build_object('business', round((100 * g.conn_stop_biz)::numeric), 'leisure', round((100 * g.conn_stop_lei)::numeric),
                                             'budget', round((100 * g.conn_stop_bud)::numeric)),
      'detour_pct_of_fare', jsonb_build_object('business', round((100 * g.conn_detour_biz)::numeric), 'leisure', round((100 * g.conn_detour_lei)::numeric),
                                               'budget', round((100 * g.conn_detour_bud)::numeric)),
      'turned_away_try_a_connection', g.conn_recapture > 0, 'could_flow', v_feed),
    'no_shows_pct', jsonb_build_object('business', round((100 * g.noshow_biz * v_mf)::numeric, 1), 'leisure', round((100 * g.noshow_lei * v_mf)::numeric, 1),
                                       'budget', round((100 * g.noshow_bud * v_mf)::numeric, 1)),
    'limits', jsonb_build_object(
      'airports', jsonb_build_array(
        jsonb_build_object('iata', pa.iata, 'runway_class', pa.runway_class, 'slots_a_day', pa.slot_cap),
        jsonb_build_object('iata', pb.iata, 'runway_class', pb.runway_class, 'slots_a_day', pb.slot_cap)),
      'seats_between_countries', case when m.intl and v_country is not null then jsonb_build_object(
        'country', v_country, 'allowed', game.seat_limit(p_world, v_country), 'used', game.seats_used(p_world, v_country)) end),
    'study', v_study,
    'year', v_year,
    'airlines', v_air);
end $function$;

-- worlds already running: a record for every route now, so the first week sold after this has them (old routes are
-- taken as flown every week since their first flight)
do $$ declare w record; begin
  for w in select id, game_day from public.worlds where status in ('running', 'paused') and rm = 'v2' loop
    perform game.rm_know(w.id, w.game_day + 1);
  end loop;
end $$;
