# Migration 0057: autopilot prices from what it has learned. Built with tools/fnpatch.py.
HEAD = r"""-- Migration 0057 (spec 14.45; the pricing rebuild of section 21, stage 2, first merge): autopilot can price from what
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
"""

# a fare's pull on a traveller, with the market's own price sensitivity: the same at the reference fare, steeper or
# flatter around it (written so that a market at the region's sensitivity gives the old figures to the last bit)
def SAVER(seg, u, p='ps', ref='ref', x='psx'):
    return f"{u} - (g.seg_{seg}_price * {p} / {ref} * {x} + g.seg_{seg}_price * (1 - {x}))"
def FLEXI(seg, u, fx, p='pf', ref='ref', x='psx'):
    return f"{u} - g.seg_{seg}_price * ({p} / {ref} * {x} + (1 - {x}) - {fx})"

PATCHES = [
    ('game.sell_g', [
        ("outside_comfort float8, outside_brand float8, outside_nonstop_km float8, conn_recapture float8, conn_min_leg_km float8);   -- 0039",
         "outside_comfort float8, outside_brand float8, outside_nonstop_km float8, conn_recapture float8, conn_min_leg_km float8,   -- 0039\n"
         "    autopilot_skill float8, ap_skill_top float8, ap_skill_ref float8, ap_fc_week_sd float8, ap_obs_sd float8, ap_ps_weeks float8, ap_ps_floor float8,\n"
         "    ap_rival_lag float8, ps_market_sd float8, bot_skill float8);   -- 0057"),
    ]),
    ('game.rm_setup', [
        ("  v_region text := game.world_region(p_world);\nbegin\n  select * into rw from public.worlds where id = p_world;\n  select * into g from pg_temp._g;\n",
         "  v_region text := game.world_region(p_world);\n  v_z float8; v_zb float8;   -- 0057\nbegin\n"
         "  select * into rw from public.worlds where id = p_world;\n  select * into g from pg_temp._g;\n"
         "  -- 0057: how far autopilot is from the truth (0: it knows the market as the engine does), and each market's own\n"
         "  -- price sensitivity in this world against the region's (hidden; the truth)\n"
         "  v_z := game.ap_z(g.autopilot_skill, g.ap_skill_top, g.ap_skill_ref);\n"
         "  v_zb := game.ap_z(coalesce(g.bot_skill, g.autopilot_skill), g.ap_skill_top, g.ap_skill_ref);   -- the computer-run airlines' own level\n"
         "  drop table if exists pg_temp._ps;\n"
         "  create temp table _ps on commit drop as\n"
         "  select q.a, q.b, game.market_psx(p_world, q.a, q.b, g.ps_market_sd) as psx from (select distinct a, b from pg_temp._cap) q;\n"),
        ("         case when x.week - v_w >= v_near then 7 else 1 end::float8 as dw\n    from public.route_weeks x\n",
         "         case when x.week - v_w >= v_near then 7 else 1 end::float8 as dw,\n"
         "         -- 0057: the market's own price sensitivity (truth), autopilot's estimate of it, and its forecast against the\n"
         "         -- market's expected travellers (1: it knows them)\n"
         "         tp.psx, game.ap_psb(zz.zc, g.ap_ps_weeks, g.ap_ps_floor, coalesce(kn.flown, 0), tp.psx) as psb,\n"
         "         case when zz.z > 0 then exp(greatest(-3, least(3,\n"
         "                game.ap_lvl(zz.zc, g.ap_obs_sd, coalesce(kn.flown, 0), coalesce(kn.prior_err, 0), coalesce(kn.prior_sd, 0), coalesce(kn.obs_sum, 0))\n"
         "                + game.ap_eps(zz.z, g.ap_fc_week_sd, x.route_id, x.week)))) else 1 end::float8 as fcm,\n"
         "         zz.zc * least(1, greatest(0, coalesce(g.ap_rival_lag, 0))) as lagw,   -- the share of rivals' moves in a week it sees late\n"
         "         null::float8 as xb0, null::float8 as xl0, null::float8 as xu0,   -- its own offer when the week's selling began\n"
         "         0::float8 as l_ps, 0::float8 as l_rv, 0::float8 as l_ot          -- money lost this week, by cause (game.rm_price)\n"
         "    from public.route_weeks x\n"),
        ("    left join pg_temp._ev2 ev on ev.a = c.a and ev.b = c.b and ev.week = c.week\n    cross join lateral (select exp(greatest(-300, least(300, g.noshow_market_sd",
         "    left join pg_temp._ev2 ev on ev.a = c.a and ev.b = c.b and ev.week = c.week\n"
         "    join pg_temp._ps tp on tp.a = c.a and tp.b = c.b\n"
         "    left join game.route_knowledge kn on kn.route_id = x.route_id\n"
         "    cross join lateral (select case when al.is_ai then v_zb else v_z end as z, least(1, case when al.is_ai then v_zb else v_z end) as zc) zz\n"
         "    cross join lateral (select exp(greatest(-300, least(300, g.noshow_market_sd"),
        ("         0::float8 as sbt, 0::float8 as slt, 0::float8 as sut  -- everything's attraction on the market this day\n    from sf\n",
         "         0::float8 as sbt, 0::float8 as slt, 0::float8 as sut, -- everything's attraction on the market this day\n"
         "         tps.psx, null::float8 as sbt0, null::float8 as slt0, null::float8 as sut0   -- 0057: and when the week's selling began\n"
         "    from sf\n    join pg_temp._ps tps on tps.a = sf.a and tps.b = sf.b\n"),
        ("g.seg_biz_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare + case",
         "g.seg_biz_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case"),
        ("g.seg_lei_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare + case",
         "g.seg_lei_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case"),
        ("g.seg_bud_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare + case",
         "g.seg_bud_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case"),
    ]),
    ('game.rm_bands', [
        ("coalesce(sum(q.tb * c.b), 0) * r.infl as rb,", "coalesce(sum(q.tb * c.b), 0) * r.infl * r.fcm as rb,   -- 0057: as autopilot believes them"),
        ("coalesce(sum(q.tl * ((1 - q.th) * c.l + q.th * c.e)), 0) * r.infl as rl,", "coalesce(sum(q.tl * ((1 - q.th) * c.l + q.th * c.e)), 0) * r.infl * r.fcm as rl,"),
        ("coalesce(sum(q.tu * ((1 - q.th) * c.u + q.th * c.e)), 0) * r.infl as ru,", "coalesce(sum(q.tu * ((1 - q.th) * c.u + q.th * c.e)), 0) * r.infl * r.fcm as ru,"),
        ("   group by r.route_id, r.week, bd.band, r.infl;", "   group by r.route_id, r.week, bd.band, r.infl, r.fcm;"),
    ]),
    ('game.rm_attract', [
        ("                 ube - g.seg_biz_price * ps / ref as bs, ube - g.seg_biz_price * (pf / ref - v_fxb) as bf,\n"
         "                 ule - g.seg_lei_price * ps / ref as ls, ule - g.seg_lei_price * (pf / ref - v_fxl) as lf,\n"
         "                 uue - g.seg_bud_price * ps / ref as us, uue - g.seg_bud_price * (pf / ref - v_fxu) as uf\n",
         "                 -- 0057: with the market's own price sensitivity\n"
         f"                 {SAVER('biz', 'ube')} as bs, {FLEXI('biz', 'ube', 'v_fxb')} as bf,\n"
         f"                 {SAVER('lei', 'ule')} as ls, {FLEXI('lei', 'ule', 'v_fxl')} as lf,\n"
         f"                 {SAVER('bud', 'uue')} as us, {FLEXI('bud', 'uue', 'v_fxu')} as uf\n"),
        ("game.sell_x(r.ubb - g.seg_biz_price * r.pb / (r.ref * g.biz_fare_mult), g.nest_lambda)",
         "game.sell_x(" + SAVER('biz', 'r.ubb', 'r.pb', '(r.ref * g.biz_fare_mult)', 'r.psx') + ", g.nest_lambda)"),
        ("   where s.a = q.a and s.b = q.b and s.week = q.week;\nend",
         "   where s.a = q.a and s.b = q.b and s.week = q.week;\n"
         "  -- 0057: the offers as the week's selling began (autopilot sees its rivals' later moves the week after)\n"
         "  update pg_temp._r2 set xb0 = xbs + xbf + xbb, xl0 = xls + xlf, xu0 = xus + xuf where xb0 is null;\n"
         "  update pg_temp._m2 set sbt0 = sbt, slt0 = slt, sut0 = sut where sbt0 is null;\nend"),
    ]),
    ('game.rm_price', [
        ("  v_fp float8 := game.param('rm_flexi_premium')::float8;\nbegin\n  select * into g from pg_temp._g;\n",
         "  v_fp float8 := game.param('rm_flexi_premium')::float8;\n  v_lag float8 := 0;   -- 0057\nbegin\n  select * into g from pg_temp._g;\n"
         "  -- 0057: on the days after a week's first, autopilot sees a share of its rivals' offers (r.lagw) as they stood\n"
         "  -- when the week's selling began\n"
         "  if not p_all then v_lag := 1; end if;\n"),
        ("* r.infl as nb,", "* r.infl * r.fcm as nb,   -- 0057: as autopilot believes them"),
        ("* r.infl as nl,", "* r.infl * r.fcm as nl,"),
        ("* r.infl as nu,", "* r.infl * r.fcm as nu,"),
        ("         y.pb as fb, y.pl as fl, y.pu as fu, y.sb, y.sbb, y.sl, y.su, lo.lo,\n",
         "         y.pb as fb, y.pl as fl, y.pu as fu, y.sb, y.sbb, y.sl, y.su, lo.lo,\n"
         "         -- 0057: the market as autopilot sees it, and the same figures with the rivals as they are this morning\n"
         "         v.sbt, v.slt, v.sut, yn.pb as fbn, yn.pl as fln, yn.pu as fun, yn.sb as sbn, yn.sl as sln, yn.su as sun,\n"
         "         g.seg_biz_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.sb * (1 - g.nest_lambda * (1 - yn.pb))) as kbn,\n"
         "         g.seg_lei_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.sl * (1 - g.nest_lambda * (1 - yn.pl))) as kln,\n"
         "         g.seg_bud_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.su * (1 - g.nest_lambda * (1 - yn.pu))) as kun,\n"),
        # the sensitivities autopilot prices with: its own estimate
        ("g.seg_biz_price / (g.nest_lambda * r.ref) * (1 - y.sb * (", "g.seg_biz_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.sb * ("),
        ("g.seg_lei_price / (g.nest_lambda * r.ref) * (1 - y.sl * (", "g.seg_lei_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.sl * ("),
        ("g.seg_bud_price / (g.nest_lambda * r.ref) * (1 - y.su * (", "g.seg_bud_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.su * ("),
        ("g.seg_biz_price / (g.nest_lambda * r.ref * g.biz_fare_mult) * (1 - y.sbb * (", "g.seg_biz_price * r.psb / (g.nest_lambda * r.ref * g.biz_fare_mult) * (1 - y.sbb * ("),
        ("    cross join lateral (select\n"
         "        coalesce(power(q.sbt, g.nest_lambda) / (1 + power(q.sbt, g.nest_lambda)), 0) as pb,\n"
         "        coalesce(power(q.slt, g.nest_lambda) / (1 + power(q.slt, g.nest_lambda)), 0) as pl,\n"
         "        coalesce(power(q.sut, g.nest_lambda) / (1 + power(q.sut, g.nest_lambda)), 0) as pu,\n"
         "        coalesce((r.xbs + r.xbf) / nullif(q.sbt, 0), 0) as sb, coalesce(r.xbb / nullif(q.sbt, 0), 0) as sbb,\n"
         "        coalesce((r.xls + r.xlf) / nullif(q.slt, 0), 0) as sl, coalesce((r.xus + r.xuf) / nullif(q.sut, 0), 0) as su) y\n",
         "    -- 0057: the market as autopilot sees it: its own offer now, its rivals' partly as the week began\n"
         "    cross join lateral (select\n"
         "        case when v_lag * r.lagw > 0 and q.sbt0 is not null then greatest(0, q.sbt + v_lag * r.lagw * ((q.sbt0 - r.xb0) - (q.sbt - (r.xbs + r.xbf + r.xbb)))) else q.sbt end as sbt,\n"
         "        case when v_lag * r.lagw > 0 and q.slt0 is not null then greatest(0, q.slt + v_lag * r.lagw * ((q.slt0 - r.xl0) - (q.slt - (r.xls + r.xlf)))) else q.slt end as slt,\n"
         "        case when v_lag * r.lagw > 0 and q.sut0 is not null then greatest(0, q.sut + v_lag * r.lagw * ((q.sut0 - r.xu0) - (q.sut - (r.xus + r.xuf)))) else q.sut end as sut) v\n"
         "    cross join lateral (select\n"
         "        coalesce(power(v.sbt, g.nest_lambda) / (1 + power(v.sbt, g.nest_lambda)), 0) as pb,\n"
         "        coalesce(power(v.slt, g.nest_lambda) / (1 + power(v.slt, g.nest_lambda)), 0) as pl,\n"
         "        coalesce(power(v.sut, g.nest_lambda) / (1 + power(v.sut, g.nest_lambda)), 0) as pu,\n"
         "        coalesce((r.xbs + r.xbf) / nullif(v.sbt, 0), 0) as sb, coalesce(r.xbb / nullif(v.sbt, 0), 0) as sbb,\n"
         "        coalesce((r.xls + r.xlf) / nullif(v.slt, 0), 0) as sl, coalesce((r.xus + r.xuf) / nullif(v.sut, 0), 0) as su) y\n"
         "    cross join lateral (select\n"
         "        coalesce(power(q.sbt, g.nest_lambda) / (1 + power(q.sbt, g.nest_lambda)), 0) as pb,\n"
         "        coalesce(power(q.slt, g.nest_lambda) / (1 + power(q.slt, g.nest_lambda)), 0) as pl,\n"
         "        coalesce(power(q.sut, g.nest_lambda) / (1 + power(q.sut, g.nest_lambda)), 0) as pu,\n"
         "        coalesce((r.xbs + r.xbf) / nullif(q.sbt, 0), 0) as sb,\n"
         "        coalesce((r.xls + r.xlf) / nullif(q.slt, 0), 0) as sl, coalesce((r.xus + r.xuf) / nullif(q.sut, 0), 0) as su) yn\n"),
        # the fare search: autopilot's price estimate (the reference fare scales the sensitivity only) and the market as it sees it
        ("    select r.route_id, r.week, r.ref, r.rp, r.ps as p0, r.pb as q0,\n",
         "    select r.route_id, r.week, r.ref / r.psb as ref, r.rp, r.ps as p0, r.pb as q0,   -- 0057: ref here only scales the sensitivity\n"),
        ("r.xbb as xz, q.sbt, q.slt, q.sut\n", "r.xbb as xz, s.sbt, s.slt, s.sut\n"),
        ("  update pg_temp._r2 r set bpe = n.bpe, bpb = n.bpb, ps = n.ps, pf = n.pf, pb = n.pb\n"
         "    from pg_temp._np n where n.route_id = r.route_id and n.week = r.week;\n",
         "  update pg_temp._r2 r set bpe = n.bpe, bpb = n.bpb, ps = n.ps, pf = n.pf, pb = n.pb\n"
         "    from pg_temp._np n where n.route_id = r.route_id and n.week = r.week;\n"
         "\n"
         "  -- 0057: the money this fare leaves behind, by cause, for the score (economy). Against the fare the same rule would\n"
         "  -- set with the market's own price sensitivity (dp), the rivals' offers of this morning (dr), and no selling way\n"
         "  -- or hand limit (dx). The loss is about half the fare error squared, times how fast travellers fall away, times\n"
         "  -- the travellers the step sells to; it is shared between the causes by how far each moved the fare.\n"
         "  update pg_temp._r2 r set l_ps = r.l_ps + c.loss * abs(c.dp) / c.tot, l_rv = r.l_rv + c.loss * abs(c.dr) / c.tot,\n"
         "         l_ot = r.l_ot + c.loss * abs(c.dx) / c.tot\n"
         "    from (select s.route_id, s.week, d.dp, d.dr, d.dx, abs(d.dp) + abs(d.dr) + abs(d.dx) as tot,\n"
         "                 0.5 * (e.kes / e.es) * (r0.psx / r0.psb) * (e.es / r0.fcm) * case when r0.dw = 1 then 1.0 / greatest(1, 7 - p_t) else 1 end\n"
         "                   * (d.dp + d.dr + d.dx) ^ 2 * r0.fxm as loss\n"
         "            from pg_temp._st s\n"
         "            join pg_temp._r2 r0 on r0.route_id = s.route_id and r0.week = s.week\n"
         "            join pg_temp._bp p on p.route_id = s.route_id and p.week = s.week\n"
         "            join pg_temp._gm gm on gm.route_id = s.route_id and gm.week = s.week\n"
         "            cross join lateral (select\n"
         "                s.nb * s.fb * s.sb + s.nl * s.fl * s.sl + s.nu * s.fu * s.su as es,\n"
         "                s.nb * s.fb * s.sb * s.kb + s.nl * s.fl * s.sl * s.kl + s.nu * s.fu * s.su * s.ku as kes,\n"
         "                s.nb * s.fbn * s.sbn + s.nl * s.fln * s.sln + s.nu * s.fun * s.sun as en,\n"
         "                s.nb * s.fbn * s.sbn * s.kbn + s.nl * s.fln * s.sln * s.kln + s.nu * s.fun * s.sun * s.kun as ken,\n"
         "                greatest(0, gm.m * r0.rp - (v_pc * r0.ref + r0.bpm * p.bpe)) as mk) e\n"
         "            cross join lateral (select\n"
         "                e.mk * (1 - r0.psb / r0.psx) as dp,\n"
         "                case when e.en > 1e-9 and e.ken > 0 and e.es > 1e-9 then e.mk * (1 - (e.kes / e.es) / (e.ken / e.en)) else 0 end as dr,\n"
         "                r0.ps - (gm.m * r0.rp + (1 - r0.bpm) * p.bpe) as dx) d\n"
         "           where gm.gain > 0 and e.es > 1e-9 and e.kes > 0) c\n"
         "   where c.route_id = r.route_id and c.week = r.week and c.tot > 0;\n"),
    ]),
    ('game.rm_sell', [
        ("  perform game.rm_setup(p_world, p_day);\n",
         "  perform game.rm_know(p_world, p_day);    -- 0057: what autopilot knows of each route\n  perform game.rm_setup(p_world, p_day);\n"),
        ("         (l1.km + l2.km) / m.km as det, 0::float8 as p1, 0::float8 as p2, false as open_,\n",
         "         (l1.km + l2.km) / m.km as det, q.psx, 0::float8 as p1, 0::float8 as p2, false as open_,\n"),
        ("g.seg_biz_price * ((c.p1 + c.p2) / c.ref + g.conn_stop_biz", "g.seg_biz_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_biz"),
        ("g.seg_lei_price * ((c.p1 + c.p2) / c.ref + g.conn_stop_lei", "g.seg_lei_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_lei"),
        ("g.seg_bud_price * ((c.p1 + c.p2) / c.ref + g.conn_stop_bud", "g.seg_bud_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_bud"),
        ("  perform game.rm_score(p_world, p_day);     -- 0056: the running best paths, and the score of the flight week now flying\n",
         "  perform game.rm_score(p_world, p_day);     -- 0056: the running best paths, and the score of the flight week now flying\n"
         "  perform game.rm_learn(p_world, p_day);     -- 0057: autopilot counts the flight week now flying\n"),
    ]),
    # the yardstick keeps the truth: the market's own price sensitivity
    ('game.rm_oracle', [
        ("      cross join lateral (select r.ube - g.seg_biz_price * r.ps / r.ref as bs, r.ube - g.seg_biz_price * (r.pf / r.ref - v_fxb) as bf,\n"
         "                                 r.ule - g.seg_lei_price * r.ps / r.ref as ls, r.ule - g.seg_lei_price * (r.pf / r.ref - v_fxl) as lf,\n"
         "                                 r.uue - g.seg_bud_price * r.ps / r.ref as us, r.uue - g.seg_bud_price * (r.pf / r.ref - v_fxu) as uf) u\n",
         f"      cross join lateral (select {SAVER('biz', 'r.ube', 'r.ps', 'r.ref', 'r.psx')} as bs, {FLEXI('biz', 'r.ube', 'v_fxb', 'r.pf', 'r.ref', 'r.psx')} as bf,\n"
         f"                                 {SAVER('lei', 'r.ule', 'r.ps', 'r.ref', 'r.psx')} as ls, {FLEXI('lei', 'r.ule', 'v_fxl', 'r.pf', 'r.ref', 'r.psx')} as lf,\n"
         f"                                 {SAVER('bud', 'r.uue', 'r.ps', 'r.ref', 'r.psx')} as us, {FLEXI('bud', 'r.uue', 'v_fxu', 'r.pf', 'r.ref', 'r.psx')} as uf) u\n"),
        ("game.sell_x(r.ubb - g.seg_biz_price * r.pb / (r.ref * g.biz_fare_mult), g.nest_lambda)",
         "game.sell_x(" + SAVER('biz', 'r.ubb', 'r.pb', '(r.ref * g.biz_fare_mult)', 'r.psx') + ", g.nest_lambda)"),
        ("    select r.route_id, r.week, r.ref, r.rp, r.ps, r.pb, r.fxm, r.sb > 0 as hasb,\n",
         "    select r.route_id, r.week, r.ref, r.rp, r.ps, r.pb, r.fxm, r.sb > 0 as hasb, r.psx,\n"),
        ("b.xb * exp(greatest(-300, least(300, -g.seg_biz_price * (m.m * b.rp - b.ps)", "b.xb * exp(greatest(-300, least(300, -g.seg_biz_price * b.psx * (m.m * b.rp - b.ps)"),
        ("b.xl * exp(greatest(-300, least(300, -g.seg_lei_price * (m.m * b.rp - b.ps)", "b.xl * exp(greatest(-300, least(300, -g.seg_lei_price * b.psx * (m.m * b.rp - b.ps)"),
        ("b.xu * exp(greatest(-300, least(300, -g.seg_bud_price * (m.m * b.rp - b.ps)", "b.xu * exp(greatest(-300, least(300, -g.seg_bud_price * b.psx * (m.m * b.rp - b.ps)"),
        ("b.xz * exp(greatest(-300, least(300, -g.seg_biz_price * (m.m * b.rp * g.biz_fare_mult - b.pb)",
         "b.xz * exp(greatest(-300, least(300, -g.seg_biz_price * b.psx * (m.m * b.rp * g.biz_fare_mult - b.pb)"),
    ]),
    ('game.rm_score', [
        ("  insert into game.route_week_oracle as o (route_id, week, from_week, sold0_e, sold0_b, rev0_e, rev0_b, qe, re, qb, rb)\n",
         "  insert into game.route_week_oracle as o (route_id, week, from_week, sold0_e, sold0_b, rev0_e, rev0_b, qe, re, qb, rb, lp, lr, lo)\n"),
        ("         a.qe, a.re, a.qb, a.rb\n    from pg_temp._or a\n",
         "         a.qe, a.re, a.qb, a.rb, z.l_ps, z.l_rv, z.l_ot   -- 0057: the week's estimates of money lost, by cause\n    from pg_temp._or a\n"),
        ("        qb = game.vadd(o.qb, excluded.qb), rb = game.vadd(o.rb, excluded.rb);\n\n",
         "        qb = game.vadd(o.qb, excluded.qb), rb = game.vadd(o.rb, excluded.rb),\n"
         "        lp = o.lp + excluded.lp, lr = o.lr + excluded.lr, lo = o.lo + excluded.lo;\n\n"),
        ("    q_e, q_could_e, q_free_e, cap_e, q_b, q_could_b, q_free_b, cap_b, seat_e, seat_b)\n",
         "    q_e, q_could_e, q_free_e, cap_e, q_b, q_could_b, q_free_b, cap_b, seat_e, seat_b, c_fc, c_ps, c_rv, c_ot, flown)\n"),
        ("         s.q_e, s.oq_e, s.fq_e, s.cap_e, s.q_b, s.oq_b, s.fq_b, s.cap_b, s.seat_e, s.seat_b\n",
         "         s.q_e, s.oq_e, s.fq_e, s.cap_e, s.q_b, s.oq_b, s.fq_b, s.cap_b, s.seat_e, s.seat_b,\n"
         "         -- 0057: the gap by cause. The three estimates, cut to fit the gap; the rest is the forecast's\n"
         "         (s.could - s.earned) - (s.lp + s.lr + s.lo) * cs.f, s.lp * cs.f, s.lr * cs.f, s.lo * cs.f,\n"
         "         (select k.flown from game.route_knowledge k where k.route_id = s.route_id)\n"),
        ("          select o.route_id, o.week, o.from_week, o.sold0_e, o.sold0_b,\n",
         "          select o.route_id, o.week, o.from_week, o.sold0_e, o.sold0_b, o.lp, o.lr, o.lo,\n"),
        ("                                     + greatest(0, s.oq_b - s.q_b) * coalesce(s.or_b / nullif(s.oq_b, 0), 0)) as spoil) sp\n",
         "                                     + greatest(0, s.oq_b - s.q_b) * coalesce(s.or_b / nullif(s.oq_b, 0), 0)) as spoil) sp\n"
         "    cross join lateral (select case when s.lp + s.lr + s.lo > 0 then least(1, (s.could - s.earned) / (s.lp + s.lr + s.lo)) else 0 end as f) cs\n"),
    ]),
    # the data bank: the market's own price sensitivity, what autopilot believes, and the gap by cause
    ('game.truth_route', [
        ("  v_region text; v_now int; v_ref float8; v_lam float8;\n", "  v_region text; v_now int; v_ref float8; v_lam float8; v_psx float8;\n"),
        ("  v_ub := g.seg_biz_a + g.seg_biz_freq * ln(3)", "  v_psx := game.market_ps(p_world, m.a, m.b);   -- 0057\n  v_ub := g.seg_biz_a + g.seg_biz_freq * ln(3)"),
        ("-(v_ub - g.seg_biz_price * f.pct / 100.0)", "-(v_ub - g.seg_biz_price * (f.pct / 100.0 * v_psx + (1 - v_psx)))"),
        ("-(v_ul - g.seg_lei_price * f.pct / 100.0)", "-(v_ul - g.seg_lei_price * (f.pct / 100.0 * v_psx + (1 - v_psx)))"),
        ("-(v_uu - g.seg_bud_price * f.pct / 100.0)", "-(v_uu - g.seg_bud_price * (f.pct / 100.0 * v_psx + (1 - v_psx)))"),
        ("-(v_ub - g.seg_biz_price * 1.1)", "-(v_ub - g.seg_biz_price * (1 + 0.1 * v_psx))"),
        ("-(v_ul - g.seg_lei_price * 1.1)", "-(v_ul - g.seg_lei_price * (1 + 0.1 * v_psx))"),
        ("-(v_uu - g.seg_bud_price * 1.1)", "-(v_uu - g.seg_bud_price * (1 + 0.1 * v_psx))"),
        ("g.seg_biz_price * 0.1 / v_lam", "g.seg_biz_price * v_psx * 0.1 / v_lam"),
        ("g.seg_lei_price * 0.1 / v_lam", "g.seg_lei_price * v_psx * 0.1 / v_lam"),
        ("g.seg_bud_price * 0.1 / v_lam", "g.seg_bud_price * v_psx * 0.1 / v_lam"),
        ("    'sensitivity', jsonb_build_object(\n", "    'sensitivity', jsonb_build_object(\n      'market_factor', round(v_psx::numeric, 3),   -- 0057: this market against the region\n"),
        ("           'selling_way', x.strategy,\n",
         "           'selling_way', x.strategy,\n"
         "           -- 0057: what autopilot believes: its forecast against the market's expected travellers, its price estimate\n"
         "           'autopilot', (select jsonb_build_object('flown_weeks', bl.flown, 'first_guess', bl.prior_src,\n"
         "                           'forecast_pct', round((100 * (bl.fcm - 1))::numeric, 1), 'route_pct', round((100 * (exp(bl.lvl) - 1))::numeric, 1),\n"
         "                           'price_estimate', round(bl.psb::numeric, 3), 'price_truth', round(bl.psx::numeric, 3))\n"
         "                           from game.ap_belief(x.route_id, x.week) bl),\n"),
        ("'seats', round(sc.cap_e::float8::numeric), 'since_week', sc.from_week, 'whole', sc.whole)\n",
         "'seats', round(sc.cap_e::float8::numeric), 'since_week', sc.from_week, 'whole', sc.whole,\n"
         "                       'flown_weeks', sc.flown, 'causes', case when sc.c_fc is not null then jsonb_build_object(\n"
         "                         'forecast', round(sc.c_fc::float8::numeric), 'price_sensitivity', round(sc.c_ps::float8::numeric),\n"
         "                         'rival_fares', round(sc.c_rv::float8::numeric), 'selling_way', round(sc.c_ot::float8::numeric)) end)\n"),
    ]),
]

TAIL = r"""
-- worlds already running: a record for every route now, so the first week sold after this has them (old routes are
-- taken as flown every week since their first flight)
do $$ declare w record; begin
  for w in select id, game_day from public.worlds where status in ('running', 'paused') and rm = 'v2' loop
    perform game.rm_know(w.id, w.game_day + 1);
  end loop;
end $$;
"""
