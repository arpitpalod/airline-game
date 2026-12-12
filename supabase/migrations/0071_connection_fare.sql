-- 0071: three rules for connections change (spec 14.59; the owner, 12 Dec 2026, 23:04 IST).
--
-- 1. WHAT A CONNECTION COSTS ("Shall I change the connection fare so it sits below the city pair's own fare: yes").
--    Before: each of the two routes charged its setting (conn_pct) of its OWN Saver fare, and two fares came to 1.33 to
--    1.54 times what flying the pair direct costs, so no setting undercut a nonstop (14.58).
--    Now: the connection sells at the two routes' settings (their average) of THE CITY PAIR'S OWN FARE:
--      - the cheapest fare on sale that day among the nonstops on the pair with seats left (Saver, or Flexi once
--        Saver has closed), whoever flies them; or
--      - where nobody flies the pair, its reference fare at the world's fare level.
--    The money is shared between the two routes in proportion to their own Saver fares that day, and the connection
--    is open only while each route's share covers what a seat on it is worth (its bid price) and its seats for
--    connecting travellers are not used up: both as before. So a setting of 0.8 now means "20% under flying direct".
--    route_plans.conn_pct keeps its name, its limits (conn_pct_min, conn_pct_max) and every airline's stored value;
--    the computer-run airlines move theirs by the same rule as before (game.bot_network).
-- 2. A YEAR AHEAD ("make it same as the markets. One year prior selling"). 0070 sold a pair nobody flies direct only
--    16 weeks ahead (conn_only_weeks); that limit and its game value go: such a pair is on sale for every flight week
--    its two routes are.
-- 3. THE WAY ROUND ("connection distance can't be more than 1.7 times the direct distance"): conn_calc_detour 2.5 -> 1.7.
--
-- Also: the hub study prices a connection the new way (hub_study_conn_pct of the pair's reference fare), and
-- set_network's refusal says what the setting now means. The fingerprint changes.

update public.game_params set num = 1.7, note = 'a connection is offered only while its two flights together are at most this many times the direct distance (0039; 1.7 since 0071, the owner''s limit)' where key = 'conn_calc_detour';
delete from public.game_params where key = 'conn_only_weeks';
update public.game_params set note = 'the lowest a route''s connection setting may be: the connection''s fare as a share of the city pair''s own fare (0039; of the pair''s fare since 0071)' where key = 'conn_pct_min';
update public.game_params set note = 'the highest a route''s connection setting may be (0039; of the pair''s fare since 0071)' where key = 'conn_pct_max';
update public.game_params set note = 'a hub study prices each connection at this share of the city pair''s reference fare (0040; of the pair''s fare since 0071)' where key = 'hub_study_conn_pct';

update public.conn_options set line = 'Connecting travellers pay 10% less than flying direct and get 1 seat in 10' where key = 'locals';
update public.conn_options set line = 'Connecting travellers pay 20% less than flying direct and get 3 seats in 10' where key = 'balanced';
update public.conn_options set line = 'Connecting travellers pay 30% less than flying direct and get 6 seats in 10' where key = 'feed';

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
  v_pt float8 := game.param('ptest_pct')::float8; v_pe float8 := game.param('ptest_err')::float8;   -- 0063
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._g;
  -- 0057: how far autopilot is from the truth (0: it knows the market as the engine does), and each market's own
  -- price sensitivity in this world against the region's (hidden; the truth)
  v_z := game.ap_z(g.autopilot_skill, g.ap_skill_top, g.ap_skill_ref);
  v_zb := game.ap_z(coalesce(g.bot_skill, g.autopilot_skill), g.ap_skill_top, g.ap_skill_ref);   -- the computer-run airlines' own level
  -- 0070: city pairs nobody flies nonstop in a flight week that an airline connects with two of its routes through one
  -- airport (the limits of game.rm_sell's connections), for every flight week the two routes are on sale (0071);
  -- listed = the week such a connection could first be sold
  drop table if exists pg_temp._cm;
  create temp table _cm on commit drop as
  with legs as materialized (
    select c.airline_id, c.week, h.hub, case when c.a = h.hub then c.b else c.a end as far, m.km::float8 as km, x.listed
      from pg_temp._cap c
      join public.route_plans p on p.route_id = c.route_id
       and (p.network or p.route_id::text = current_setting('game.conn_as_if', true))   -- a quote asks for one route as if it sold them
      join public.route_weeks x on x.route_id = c.route_id and x.week = c.week
      join public.markets m on m.a = c.a and m.b = c.b
      cross join lateral (values (c.a), (c.b)) h(hub)
     where m.km >= g.conn_min_leg_km),
  ns as materialized (   -- the city pairs and weeks with a nonstop on sale
    select distinct c.a, c.b, c.week from pg_temp._cap c join public.route_weeks x on x.route_id = c.route_id and x.week = c.week),
  pairs as (
    select m.a, m.b, l1.week, greatest(l1.listed, l2.listed) as listed
      from legs l1
      join legs l2 on l2.airline_id = l1.airline_id and l2.week = l1.week and l2.hub = l1.hub and l1.far < l2.far
      join public.markets m on m.a = l1.far and m.b = l2.far
     where l1.km + l2.km <= g.conn_calc_detour * m.km)
  select p.a, p.b, p.week, min(p.listed) as listed
    from pairs p left join ns on ns.a = p.a and ns.b = p.b and ns.week = p.week
   where ns.a is null
   group by p.a, p.b, p.week;

  drop table if exists pg_temp._ps;
  create temp table _ps on commit drop as
  select q.a, q.b, game.market_psx(p_world, q.a, q.b, g.ps_market_sd) as psx
    from (select distinct a, b from pg_temp._cap union select a, b from pg_temp._cm) q;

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
    from (select distinct c.a, c.b, c.week, m.intl from pg_temp._cap c join public.markets m on m.a = c.a and m.b = c.b
          union select cm.a, cm.b, cm.week, m.intl from pg_temp._cm cm join public.markets m on m.a = cm.a and m.b = cm.b) q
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
         0::float8 as l_ps, 0::float8 as l_rv, 0::float8 as l_ot,         -- money lost this week, by cause (game.rm_price)
         lv.plist,                                                        -- 0058: on the price list (one fare for the whole sale)
         0::float8 as ptest,                                              -- 0063: under a price test: how far its fare is moved each day,
         null::float8 as ps0, null::float8 as pf0                         -- and autopilot's own fares, before the test moves them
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
        -- 0058: Saver sold to the last day (0) is written as -7 days, so it is on sale through the flight week itself
        (select case when s.d <= 0 then -7 else s.d end
           from (select coalesce(wp.saver_days, p.saver_days, net.saver_days, case when ba.style ilike 'full service%' then 14 else 7 end) as d) s) as saver_days,
        coalesce(net.pricing, 'autopilot') = 'list' and not al.is_ai as plist,
        wp.fare_min, wp.fare_max, 1 + coalesce(wp.demand_pct, 0) / 100.0 as infl) lv
    join public.rm_strategies s on s.key = lv.policy
    cross join lateral (select
        (m.n_biz * g.noshow_biz + m.n_lei * g.noshow_lei + m.n_bud * g.noshow_bud) / nullif(m.n_biz + m.n_lei + m.n_bud, 0) * mf.v as e,
        g.noshow_biz * mf.v as b) ns
   where x.world_id = p_world and x.week >= v_w and x.flown_e is null;
  create index on pg_temp._r2 (route_id, week);
  create index on pg_temp._r2 (a, b, week);
  -- 0063: price tests. A route under one sells above and below autopilot's fare on alternate days, on the flight weeks
  -- priced day by day (game.rm_price); once it has run its weeks, autopilot prices that city pair with the pair's own
  -- price sensitivity, almost exactly. The fare a flight week ended last week at was the test's: autopilot starts the
  -- week from its own (the test's move taken back out), so the test never feeds the fare it is testing around.
  -- No row here unless an airline has started a test.
  update pg_temp._r2 r
     set psb = case when t.end_week <= v_w
                    then game.pt_psb(least(1, case when al.is_ai then v_zb else v_z end), v_pe, r.airline_id, r.a, r.b, r.psx) else r.psb end,
         ptest = case when t.start_week <= v_w and v_w < t.end_week and r.dw = 1 and not r.plist then v_pt else 0 end,
         ps = case when t.start_week < v_w and v_w <= t.end_week and r.n + 1 < v_near and not r.plist
                   then round(r.ps / (1 + v_pt * (1 - 2 * ((r.n + 7) % 2))) / 10) * 10 else r.ps end,
         pf = case when t.start_week < v_w and v_w <= t.end_week and r.n + 1 < v_near and not r.plist
                   then round((round(r.ps / (1 + v_pt * (1 - 2 * ((r.n + 7) % 2))) / 10) * 10 + v_fp * r.rp) / 10) * 10 else r.pf end
    from public.price_tests t
    join public.airlines al on al.id = t.airline_id
   where t.world_id = p_world and t.airline_id = r.airline_id and t.a = r.a and t.b = r.b;
  update pg_temp._r2 set ps0 = ps, pf0 = pf where ptest > 0;

  -- each market and flight week: this week's travellers by type (with the week's swing, gems and the early tail), the
  -- whole week's travellers the airlines expect (season, growth and festivals; not the swing or gems), and the outside
  -- airlines on markets beyond the home region
  drop table if exists pg_temp._m2;
  create temp table _m2 on commit drop as
  with mk as (
    select r.a, r.b, r.week, min(r.n) as n, bool_or(r.intl) as intl, min(r.listed) = v_w as opening, false as conly
      from pg_temp._r2 r group by r.a, r.b, r.week
    union all   -- 0070: and the city pairs reached by connection only
    select cm.a, cm.b, cm.week, cm.week - v_w, m.intl, cm.listed = v_w, true
      from pg_temp._cm cm join public.markets m on m.a = cm.a and m.b = cm.b),
  sf as (
    select mk.a, mk.b, mk.week, mk.n, mk.intl, mk.opening, mk.conly, m.n_biz::float8 as nb, m.n_lei::float8 as nl, m.n_bud::float8 as nu,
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
         tps.psx, null::float8 as sbt0, null::float8 as slt0, null::float8 as sut0,  -- 0057: and when the week's selling began
         sf.conly                                              -- 0070: nobody flies it nonstop that week: connections only
    from sf
    join pg_temp._ps tps on tps.a = sf.a and tps.b = sf.b
    left join pg_temp._ev2 ev on ev.a = sf.a and ev.b = sf.b and ev.week = sf.week
    left join (
      select q.a, q.b, r.week,
             exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_biz)))))) as fb, exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_lei)))))) as fl,
             exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_bud)))))) as fu
        from (select distinct a, b from pg_temp._r2 union select a, b from pg_temp._cm) q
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
  perform game.ptest_week(p_world, p_day);   -- 0063: price tests that cannot finish are dropped; computer-run airlines start theirs
  perform game.rm_know(p_world, p_day);    -- 0057: what autopilot knows of each route
  perform game.rm_setup(p_world, p_day);
  perform game.rm_arrivals(true);
  perform game.rm_bands();

  -- connections (as the first engine's network selling): each a pair of the airline's routes through one airport
  drop table if exists pg_temp._cn2;
  create temp table _cn2 on commit drop as
  with legs as (
    select s.route_id, s.airline_id, s.week, s.a, s.b, s.km, h.hub, case when s.a = h.hub then s.b else s.a end as far, s.rp / s.ref as fi
      from pg_temp._r2 s cross join lateral (values (s.a), (s.b)) h(hub)
     where s.nw and s.km >= g.conn_min_leg_km)
  select l1.airline_id, l1.week, l1.route_id as r1, l2.route_id as r2, m.a, m.b, m.ref_fare::float8 as ref,
         (l1.km + l2.km) / m.km as det, q.psx, 0::float8 as p1, 0::float8 as p2, false as open_,
         m.ref_fare::float8 * l1.fi as pfare, l1.hub,   -- 0071: the pair's own fare (its reference fare at the world's fare level until a nonstop is found below)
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
  -- 0071: the pair's own fare is the cheapest fare on sale today among its nonstops with seats left, whoever flies them
  update pg_temp._cn2 c set pfare = n.fare
    from (select a, b, week, min(case when sopen then ps else pf end) as fare from pg_temp._r2
           where cap_e - s_e > 0.5 group by a, b, week) n
   where n.a = c.a and n.b = c.b and n.week = c.week;
  -- the connection sells at the two routes' settings of that fare, shared between them by their own fares
  update pg_temp._cn2 c set p1 = (r1.cpct + r2.cpct) / 2 * c.pfare * r1.ps / (r1.ps + r2.ps), p2 = (r1.cpct + r2.cpct) / 2 * c.pfare * r2.ps / (r1.ps + r2.ps),
         open_ = (r1.cpct + r2.cpct) / 2 * c.pfare * r1.ps / (r1.ps + r2.ps) >= r1.bpe and (r1.cpct + r2.cpct) / 2 * c.pfare * r2.ps / (r1.ps + r2.ps) >= r2.bpe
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
  perform game.rm_calls(p_world, p_day);     -- 0068: the result of a forecast set by hand on the flight week now flying
  perform game.rm_learn(p_world, p_day);     -- 0057: autopilot counts the flight week now flying
end $function$;

-- public.connection_quote
CREATE OR REPLACE FUNCTION public.connection_quote(p_airline uuid, p_route uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
 SET jit TO 'off'
 SET statement_timeout TO '30s'
AS $function$
declare
  rw public.worlds%rowtype;
  g record;
  v_v0 int; v_w0 int; v_w1 int; v_w int; v_k int; v_near int := game.param('rm_near_weeks')::int;
  v_days int := greatest(1, least(7, game.param('rm_preview_days')::int));
  v_markets text[]; v_out jsonb := '[]'; o jsonb; v_i int := 0; d int; v_res jsonb;
  v_c int; v_km float8; v_now text; v_keys text[]; v_me text;
begin
  rw := game.actor(p_airline, false);
  if p_route is null then raise exception 'Choose the route'; end if;
  if p_route is not null and not exists (select 1 from public.routes r where r.id = p_route and r.airline_id = p_airline and r.status = 'open') then
    raise exception 'That route is not open'; end if;
  v_v0 := (rw.game_day + 6) / 7 + 1;   -- the next week of selling
  v_w0 := v_v0; v_w1 := v_v0 + 3;   -- the next four flight weeks, sold until they fly

  perform game.sell_g(rw.id);
  select * into g from pg_temp._g;
  -- In the run: the route's own market, its partners' (the airline's other open routes through either of its ends that
  -- sell connections, where the two legs make a connection by the engine's rule) and the markets between their far ends.
  select least(r.origin, r.dest) || '-' || greatest(r.origin, r.dest) into v_me from public.routes r where r.id = p_route;
  with me as (select r.id, r.origin, r.dest, m.km::float8 as km from public.routes r
                join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest) where r.id = p_route),
  pr as (
    select case when me.origin = h.hub then me.dest else me.origin end as far0,
           case when o.origin = h.hub then o.dest else o.origin end as far1, me.km as km0, mo.km::float8 as km1,
           least(o.origin, o.dest) || '-' || greatest(o.origin, o.dest) as mkt
      from me cross join lateral (values (me.origin), (me.dest)) h(hub)
      join public.routes o on o.airline_id = p_airline and o.status = 'open' and o.id <> me.id and h.hub in (o.origin, o.dest)
      join public.route_plans op on op.route_id = o.id and op.network
      join public.markets mo on mo.a = least(o.origin, o.dest) and mo.b = greatest(o.origin, o.dest)
     where me.km >= g.conn_min_leg_km and mo.km >= g.conn_min_leg_km),
  od as (
    select pr.mkt, m.a || '-' || m.b as odm
      from pr join public.markets m on m.a = least(pr.far0, pr.far1) and m.b = greatest(pr.far0, pr.far1)
     where pr.far0 <> pr.far1 and pr.km0 + pr.km1 <= g.conn_calc_detour * m.km)
  select array_agg(distinct y.x) into v_markets from (select od.mkt as x from od union select od.odm from od) y;
  if v_markets is null then   -- no connection can be made over this route: nothing to choose
    return jsonb_build_object('none', true,
      'others', (select count(*) from public.routes o join public.routes me on me.id = p_route
                  where o.airline_id = p_airline and o.status = 'open' and o.id <> me.id
                    and (me.origin in (o.origin, o.dest) or me.dest in (o.origin, o.dest))));
  end if;
  v_markets := v_markets || v_me;
  drop table if exists pg_temp._po;
  create temp table _po (opt int, route_id uuid, week int, seats float8, sold float8, rev float8, spill float8, spoil float8,
                         bumped float8, comp float8, cx float8) on commit drop;

  -- 0070: the city pairs this route would reach by connection only are markets too, whatever its setting now
  perform set_config('game.conn_as_if', p_route::text, true);
  perform game.rm_cap(rw.id, v_w0, v_w1, v_markets);
  loop
    perform game.rm_setup(rw.id, (v_v0 - 1) * 7 + 1);
    -- only the markets and weeks in scope (with every airline on them)
    delete from pg_temp._r2 where week < v_w0 or week > v_w1;
    -- nothing of the route flies in those four weeks (before its first flights): nothing to quote yet
    if not exists (select 1 from pg_temp._r2 where route_id = p_route) then
      return jsonb_build_object('none', true, 'wait', true); end if;
    delete from pg_temp._m2 q where not q.conly   -- 0070: a city pair reached by connection only stays
       and not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
    -- 0064: sold to the travellers the airline's own autopilot expects, who mind the price as it believes
    perform game.rm_believe(p_airline);
    -- connections sold in the weeks ahead count against a route's share of seats for them (the engine reads them
    -- again each week; here they are added to what was sold before the run)
    alter table pg_temp._r2 add column cx0 float8;
    update pg_temp._r2 set cx0 = s_cx;
    -- One case a setting (public.conn_options, in its order), side by side in this one run, each on week numbers of
    -- its own (case k: the week + 1000 k; the engine's steps use a flight week only as a key, and its weeks to go
    -- from n). Only this route's setting differs between the cases.
    select array_agg(o.key order by o.sort) into v_keys from public.conn_options o;
    for v_c in 1..array_length(v_keys, 1) - 1 loop
      drop table if exists pg_temp._rk;
      drop table if exists pg_temp._mk;
      create temp table _rk on commit drop as select * from pg_temp._r2 where week < 1000;
      create temp table _mk on commit drop as select * from pg_temp._m2 where week < 1000;
      update pg_temp._rk set week = week + 1000 * v_c;
      update pg_temp._mk set week = week + 1000 * v_c;
      insert into pg_temp._r2 select * from pg_temp._rk;
      insert into pg_temp._m2 select * from pg_temp._mk;
    end loop;
    update pg_temp._r2 r set nw = o.network, cpct = coalesce(o.conn_pct, r.cpct)::float8, cshare = coalesce(o.conn_share, r.cshare)::float8
      from (select c.network, c.conn_pct, c.conn_share, row_number() over (order by c.sort) - 1 as k from public.conn_options c) o
     where r.route_id = p_route and r.week / 1000 = o.k;
    update pg_temp._r2 set cap_e = se * (1 + ob * nse), cap_b = sb * (1 + ob * nsb);
    update pg_temp._r2 set re = greatest(0, cap_e - s_e), rb = greatest(0, cap_b - s_b);

    -- sell each week until the flight weeks fly
    for v_w in v_v0..v_w1 loop
      update pg_temp._r2 set n = week % 1000 - v_w;
      update pg_temp._m2 set n = week % 1000 - v_w;
      perform game.rm_arrivals(false);
      perform game.rm_bands();
      v_k := case when exists (select 1 from pg_temp._r2 where n < v_near) then v_days else 1 end;
      update pg_temp._r2 set dw = 7.0 / v_k;
      for d in 0..v_k - 1 loop
        update pg_temp._r2 set sopen = (week % 1000 - 1) * 7 + 1 - ((v_w - 1) * 7 + 1 + d * 7 / v_k) >= saver_days;
        perform game.rm_attract();
        perform game.rm_price(d * 7 / v_k, true, d = 0);   -- the wide fare search on a week's first slice, as the engine
        if d = 0 then   -- connections sell the whole week's travellers on its first day, as game.rm_sell
          update pg_temp._r2 set s_cx = cx0 + g_cxb + g_cxl + g_cxu;
  drop table if exists pg_temp._cn2;
  create temp table _cn2 on commit drop as
  with legs as (
    select s.route_id, s.airline_id, s.week, s.a, s.b, s.km, h.hub, case when s.a = h.hub then s.b else s.a end as far, s.rp / s.ref as fi
      from pg_temp._r2 s cross join lateral (values (s.a), (s.b)) h(hub)
     where s.nw and s.km >= g.conn_min_leg_km)
  select l1.airline_id, l1.week, l1.route_id as r1, l2.route_id as r2, m.a, m.b, m.ref_fare::float8 as ref,
         (l1.km + l2.km) / m.km as det, q.psx, 0::float8 as p1, 0::float8 as p2, false as open_,
         m.ref_fare::float8 * l1.fi as pfare, l1.hub,   -- 0071: the pair's own fare (its reference fare at the world's fare level until a nonstop is found below)
         0::float8 as xb, 0::float8 as xl, 0::float8 as xu, 0::float8 as db, 0::float8 as dl, 0::float8 as du, 0::float8 as f
    from legs l1
    join legs l2 on l2.airline_id = l1.airline_id and l2.week = l1.week and l2.hub = l1.hub and l1.far < l2.far
    join public.markets m on m.a = l1.far and m.b = l2.far
    join pg_temp._m2 q on q.a = m.a and q.b = m.b and q.week = l1.week
   where l1.km + l2.km <= g.conn_calc_detour * m.km;
  -- 0071: the pair's own fare is the cheapest fare on sale today among its nonstops with seats left, whoever flies them
  update pg_temp._cn2 c set pfare = n.fare
    from (select a, b, week, min(case when sopen then ps else pf end) as fare from pg_temp._r2
           where cap_e - s_e > 0.5 group by a, b, week) n
   where n.a = c.a and n.b = c.b and n.week = c.week;
  -- the connection sells at the two routes' settings of that fare, shared between them by their own fares
  update pg_temp._cn2 c set p1 = (r1.cpct + r2.cpct) / 2 * c.pfare * r1.ps / (r1.ps + r2.ps), p2 = (r1.cpct + r2.cpct) / 2 * c.pfare * r2.ps / (r1.ps + r2.ps),
         open_ = (r1.cpct + r2.cpct) / 2 * c.pfare * r1.ps / (r1.ps + r2.ps) >= r1.bpe and (r1.cpct + r2.cpct) / 2 * c.pfare * r2.ps / (r1.ps + r2.ps) >= r2.bpe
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
        end if;
        perform game.rm_attract();
        if d = 0 then perform game.rm_connect(); end if;
        perform game.rm_book();
        if d = 0 then update pg_temp._m2 set cb_ = 0, cl = 0, cu = 0; end if;
      end loop;
      -- the flight weeks flying this week: the airline's outcome (no-shows as expected; the travellers who cannot board
      -- when everyone shows up, from the spread of no-shows)
      insert into pg_temp._po (opt, route_id, week, seats, sold, rev, spill, spoil, bumped, comp, cx)
      select r.week / 1000, r.route_id, r.week % 1000, r.se + r.sb, f.sold_e + f.sold_b,
             f.rev_e + f.rev_b - z.be * f.fe - z.bb * f.fb, r.lost + coalesce(x.spill, 0),
             greatest(0, r.se + r.sb - (f.sold_e - f.ns_e - z.be) - (f.sold_b - f.ns_b - z.bb)), z.be + z.bb,
             z.be * (g.denied_comp_inr + g.denied_fare_mult * f.fe) + z.bb * (g.denied_comp_inr + g.denied_fare_mult * f.fb),
             coalesce(x.bk_cx, 0) + r.g_cxb + r.g_cxl + r.g_cxu
        from pg_temp._r2 r
        join public.route_weeks x on x.route_id = r.route_id and x.week = r.week % 1000
        cross join lateral (select r.s_e + r.g_bs + r.g_bf + r.g_ls + r.g_lf + r.g_us + r.g_uf + r.g_cxb + r.g_cxl + r.g_cxu as sold_e,
                                   r.s_b + r.g_bb as sold_b,
                                   x.rev_e + r.rev_e * r.fxm as rev_e, x.rev_b + r.rev_b * r.fxm as rev_b) f0
        cross join lateral (select f0.*, f0.sold_e * r.nse as ns_e, f0.sold_b * r.nsb as ns_b,
                                   coalesce(f0.rev_e / nullif(f0.sold_e, 0), 0) as fe, coalesce(f0.rev_b / nullif(f0.sold_b, 0), 0) as fb) f
        -- those who cannot board: E[max(0, sold - no-shows - seats)], no-shows swinging week to week as the engine's
        cross join lateral (select game.rm_excess(f.sold_e - f.ns_e - r.se, greatest(0.5, g.noshow_week_sd * f.ns_e)) as be,
                                   game.rm_excess(f.sold_b - f.ns_b - r.sb, greatest(0.5, g.noshow_week_sd * f.ns_b)) as bb) z
       where r.airline_id = p_airline and r.week % 1000 = v_w;
      delete from pg_temp._r2 where week % 1000 <= v_w;
      delete from pg_temp._m2 where week % 1000 <= v_w;
      exit when not exists (select 1 from pg_temp._r2);
    end loop;
    exit;
  end loop;

  select m.km into v_km from public.routes r join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest) where r.id = p_route;
  -- the setting the route has now, where it is one of the named ones
  select o.key into v_now from public.conn_options o join public.route_plans p on p.route_id = p_route
   where o.network = p.network and (not o.network or (o.conn_pct = p.conn_pct and o.conn_share = p.conn_share)) order by o.sort limit 1;
  return jsonb_build_object(
    'weeks', jsonb_build_array(v_w0, v_w1), 'now', v_now,
    'ask', (select round((2 * sum(p.seats) * v_km)::numeric) from pg_temp._po p where p.opt = 0 and p.route_id = p_route),
    'options', (select jsonb_agg(jsonb_build_object('key', v_keys[q.opt + 1], 'route', round(q.route), 'others', round(q.others),
                   'total', round(q.route) + round(q.others), 'connecting', round(q.cx), 'turned_away', round(q.spill)) order by q.opt)
                  from (select p.opt, coalesce((2 * sum(p.rev - p.comp) filter (where p.route_id = p_route))::numeric, 0) as route,
                               coalesce((2 * sum(p.rev - p.comp) filter (where p.route_id <> p_route))::numeric, 0) as others,
                               coalesce((2 * sum(p.cx) filter (where p.route_id = p_route))::numeric, 0) as cx,
                               coalesce((2 * sum(p.spill) filter (where p.route_id = p_route))::numeric, 0) as spill
                          from pg_temp._po p group by p.opt) q));
end $function$;

-- public.hub_study
CREATE OR REPLACE FUNCTION public.hub_study(p_airline uuid, p_hub text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rw public.worlds%rowtype;
  v_hub text := upper(p_hub);
  v_day int; v_cost numeric; v_w numeric; v_grow numeric; v_grow_i numeric; v_fi numeric; v_region text;
  v_sb numeric; v_sl numeric; v_su numeric; v_lam float8 := game.param('nest_lambda');
  v_res jsonb; v_sug text[]; v_w0 int;
begin
  rw := game.actor(p_airline); v_day := rw.game_day + 1; v_region := game.world_region(rw.id); v_w0 := game.week_of(v_day);
  if not exists (select 1 from public.airports where iata = v_hub and v_region = any (seen_in)) then
    raise exception 'There is no airport % in this world', p_hub;
  end if;
  -- 0045: a hub is where you can open a base, so only in the world's home region (finding 9)
  if (select home from public.airports where iata = v_hub) is distinct from v_region then
    raise exception 'A hub study is for airports where you can open a base; % is not one. A route study shows a market abroad.', v_hub;
  end if;
  v_cost := game.param('hub_study_inr');
  v_w := game.param('hub_study_width');
  perform game.book(p_airline, v_day, -v_cost, 'study', format('Hub and route study, %s', v_hub), -v_cost);

  v_grow := power(1 + game.wparam(rw.id, 'growth_year'), (v_day - 1) / 364.0) * rw.demand_scale;
  v_grow_i := power(1 + game.wparam(rw.id, 'growth_year_intl'), (v_day - 1) / 364.0) * rw.demand_scale;
  v_fi := coalesce(rw.fare_index, 1);
  select f.biz, f.lei, f.bud into v_sb, v_sl, v_su from public.season_factors f
   where f.month = ((game.param('season_start_month')::int - 1 + (((v_day - 1) % 364) * 12) / 364) % 12) + 1;

  -- every route out of the hub with a market of its own, to an airport this world shows
  drop table if exists pg_temp._hs;
  create temp table _hs on commit drop as
  select case when m.a = v_hub then m.b else m.a end as x, m.km::float8 as km, m.ref_fare::float8 as ref, m.intl,
         m.n_biz::float8 * v_sb * coalesce(gg.gb, 1) as nb, m.n_lei::float8 * v_sl * coalesce(gg.gl, 1) as nl,
         m.n_bud::float8 * v_su * coalesce(gg.gu, 1) as nu,   -- 0041: with the next 26 weeks' gems
         case when m.intl then v_grow_i else v_grow end as gr,
         0::float8 as loc, 0::float8 as con
    from public.markets m
    join public.airports ap on ap.iata = case when m.a = v_hub then m.b else m.a end
    left join lateral (select 1 + sum(gx.fb - 1) / 26 as gb, 1 + sum(gx.fl - 1) / 26 as gl, 1 + sum(gx.fu - 1) / 26 as gu
                         from game.gem_market(rw.id, m.a, m.b, v_w0, v_w0 + 25) gx) gg on true
   where v_hub in (m.a, m.b) and v_region = any (ap.seen_in);
  -- its own travellers a week each way: one airline, two round trips a day, reference fare (as the route study)
  update pg_temp._hs set loc = 7 * gr * (
      nb * exp(u.b) / (1 + exp(u.b)) + nl * exp(u.l) / (1 + exp(u.l)) + nu * exp(u.u) / (1 + exp(u.u)))
    from (select x as xx,
                 game.param('seg_biz_a') - game.wparam(rw.id, 'seg_biz_price') * v_fi + game.param('seg_biz_freq') * ln(3)
                   + game.param('seg_biz_comfort') * (1 / 6.0) * sqrt(km / 830 + 0.7) as b,
                 game.param('seg_lei_a') - game.wparam(rw.id, 'seg_lei_price') * v_fi + game.param('seg_lei_freq') * ln(3)
                   + game.param('seg_lei_comfort') * (1 / 6.0) * sqrt(km / 830 + 0.7) as l,
                 game.param('seg_bud_a') - game.wparam(rw.id, 'seg_bud_price') * v_fi + game.param('seg_bud_freq') * ln(3)
                   + game.param('seg_bud_comfort') * (1 / 6.0) * sqrt(km / 830 + 0.7) as u
            from pg_temp._hs) u
   where u.xx = x;

  -- the markets between two of them that a connection through the hub could serve: daily connections at
  -- hub_study_conn_pct of the two reference fares, against the world's nonstops on the market and the airlines outside it
  drop table if exists pg_temp._hp;
  create temp table _hp on commit drop as
  with nst as (
    select least(r.origin, r.dest) as a, greatest(r.origin, r.dest) as b, sum(ro.weekly_trips)::float8 / 7 as f,
           count(distinct r.airline_id) as n
      from public.routes r join public.rotations ro on ro.route_id = r.id
     where r.world_id = rw.id and r.status = 'open'
     group by 1, 2)
  select s1.x as a, s2.x as b, mk.km::float8 as km, (s1.km + s2.km) / mk.km as det,
         game.param('hub_study_conn_pct')::float8 as pf,   -- 0071: of the city pair's own fare
         coalesce(nst.f, 0) as nf, coalesce(nst.n, 0) as nn,
         pa.home is distinct from v_region and pb.home is distinct from v_region and game.param('outside_on') > 0 as outside,
         mk.n_biz::float8 * v_sb * coalesce(gg.gb, 1) as nb, mk.n_lei::float8 * v_sl * coalesce(gg.gl, 1) as nl,
         mk.n_bud::float8 * v_su * coalesce(gg.gu, 1) as nu,
         case when mk.intl then v_grow_i else v_grow end as gr, 0::float8 as wk
    from pg_temp._hs s1
    join pg_temp._hs s2 on s1.x < s2.x
    join public.markets mk on mk.a = s1.x and mk.b = s2.x
    join public.airports pa on pa.iata = mk.a
    join public.airports pb on pb.iata = mk.b
    left join nst on nst.a = mk.a and nst.b = mk.b
    left join lateral (select 1 + sum(gx.fb - 1) / 26 as gb, 1 + sum(gx.fl - 1) / 26 as gl, 1 + sum(gx.fu - 1) / 26 as gu
                         from game.gem_market(rw.id, mk.a, mk.b, v_w0, v_w0 + 25) gx) gg on true
   where s1.km + s2.km <= game.param('conn_calc_detour') * mk.km
     and s1.km >= game.param('conn_min_leg_km') and s2.km >= game.param('conn_min_leg_km');
  -- travellers a week each way, the three types summed
  update pg_temp._hp p set wk = 7 * p.gr * t.v
    from (select q.a as qa, q.b as qb, sum(case s.seg when 'biz' then q.nb when 'lei' then q.nl else q.nu end
                   * game.sell_x(c.u, v_lam) * game.sell_k(game.sell_x(c.u, v_lam)
                     + case when q.nf > 0 then game.sell_x(n.u, v_lam) else 0 end
                     + case when q.outside then game.sell_x(o.u, v_lam) else 0 end, v_lam)) as v
            from pg_temp._hp q
           cross join (values ('biz'), ('lei'), ('bud')) s(seg)
           cross join lateral (select game.param('seg_' || s.seg || '_a') - game.wparam(rw.id, 'seg_' || s.seg || '_price')
                                        * (q.pf + game.param('conn_stop_' || s.seg) + game.param('conn_detour_' || s.seg) * (q.det - 1))
                                      + game.param('seg_' || s.seg || '_freq') * ln(2) as u) c
           cross join lateral (select game.param('seg_' || s.seg || '_a') - game.wparam(rw.id, 'seg_' || s.seg || '_price') * v_fi
                                      + game.param('seg_' || s.seg || '_freq') * ln(1 + q.nf) as u) n
           cross join lateral (select game.param('seg_' || s.seg || '_a') - game.wparam(rw.id, 'seg_' || s.seg || '_price')
                                        * (v_fi * game.param('outside_fare') + case when q.km > game.param('outside_nonstop_km') then game.param('conn_stop_' || s.seg) else 0 end)
                                      + game.param('seg_' || s.seg || '_freq') * ln(1 + game.param('outside_freq'))
                                      + game.param('seg_' || s.seg || '_brand') * (game.param('outside_brand') - 50) / 50 as u) o
           group by q.a, q.b) t
   where t.qa = p.a and t.qb = p.b;
  update pg_temp._hs s set con = coalesce((select sum(p.wk) from pg_temp._hp p where s.x in (p.a, p.b)), 0);

  -- the suggested network: the best hub_study_spokes routes by own and connecting travellers
  select array_agg(x order by loc + con desc) into v_sug
    from (select x, loc, con from pg_temp._hs order by loc + con desc limit game.param('hub_study_spokes')::int) q;

  -- each figure gets its own error
  with mine as (
    select case when r.origin = v_hub then r.dest else r.origin end as x, pl.network
      from public.routes r join public.route_plans pl on pl.route_id = r.id
     where r.airline_id = p_airline and r.status = 'open' and v_hub in (r.origin, r.dest)),
  fly as (
    select case when r.origin = v_hub then r.dest else r.origin end as x, count(distinct r.airline_id) as n
      from public.routes r where r.world_id = rw.id and r.status = 'open' and v_hub in (r.origin, r.dest)
       and exists (select 1 from public.rotations ro where ro.route_id = r.id)
     group by 1),
  e as (select x, greatest(0.3, 1 + v_w / 2 * game.rand_normal()) as e1, greatest(0.3, 1 + v_w / 2 * game.rand_normal()) as e2 from pg_temp._hs)
  select jsonb_build_object(
    'hub', v_hub, 'game_day', v_day, 'cost_inr', v_cost, 'width', v_w,
    'spokes', (select coalesce(jsonb_agg(jsonb_build_object(
                  'x', s.x, 'km', round(s.km), 'intl', s.intl, 'own_wk', round(s.loc * e.e1), 'conn_wk', round(s.con * e.e2),
                  'carriers', coalesce(f.n, 0), 'yours', mi.x is not null, 'network', coalesce(mi.network, false),
                  'suggested', s.x = any (v_sug)) order by s.loc + s.con desc), '[]'::jsonb)
                 from (select * from pg_temp._hs order by loc + con desc limit game.param('hub_study_list')::int) s
                 join e on e.x = s.x
                 left join fly f on f.x = s.x
                 left join mine mi on mi.x = s.x),
    'markets', (select coalesce(jsonb_agg(jsonb_build_object(
                  'a', p.a, 'b', p.b, 'conn_wk', round(p.wk * greatest(0.3, 1 + v_w / 2 * game.rand_normal())),
                  'detour', round(p.det::numeric, 2), 'nonstops', p.nn, 'outside', p.outside) order by p.wk desc), '[]'::jsonb)
                 from (select * from pg_temp._hp order by wk desc limit game.param('hub_study_markets')::int) p),
    'now', (select jsonb_build_object('spokes', count(*),
                     'conn_wk', round(coalesce((select sum(p.wk) from pg_temp._hp p
                                                 where p.a in (select x from mine) and p.b in (select x from mine)), 0)
                                      * greatest(0.3, 1 + v_w / 2 * game.rand_normal())))
              from mine),
    'suggested', jsonb_build_object('spokes', to_jsonb(v_sug),
                   'conn_wk', round(coalesce((select sum(p.wk) from pg_temp._hp p where p.a = any (v_sug) and p.b = any (v_sug)), 0)
                                    * greatest(0.3, 1 + v_w / 2 * game.rand_normal()))),
    -- 0041: the gems at the hub and on its routes in the next 26 weeks
    'gems', (select coalesce(jsonb_agg(jsonb_build_object('kind', q.name, 'at', q.at, 'from_week', q.w1, 'to_week', q.w2) order by q.w1), '[]'::jsonb)
               from (select k.name, coalesce(case when gr.scope = 'pair' then gr.a || '-' || gr.b end, gr.a) as at, min(gr.week) as w1, max(gr.week) as w2
                       from game.gem_rows(rw.id, v_w0, v_w0 + 25) gr join public.gem_kinds k on k.key = gr.kind
                      where abs(gr.m - 1) > 0.05
                        and ((gr.scope = 'airport' and (gr.a = v_hub or gr.a in (select x from pg_temp._hs order by loc + con desc limit game.param('hub_study_list')::int)))
                          or (gr.scope = 'pair' and v_hub in (gr.a, gr.b)))
                      group by k.name, gr.scope, gr.a, gr.b) q),
    'rivals', jsonb_build_object(
      'flying', (select count(distinct r.airline_id) from public.routes r
                  where r.world_id = rw.id and r.status = 'open' and r.airline_id <> p_airline and v_hub in (r.origin, r.dest)),
      'connecting', (select count(distinct r.airline_id) from public.routes r join public.route_plans pl on pl.route_id = r.id
                      where r.world_id = rw.id and r.status = 'open' and r.airline_id <> p_airline and v_hub in (r.origin, r.dest)
                        and pl.network)))
    into v_res;

  update game.world_gems g set known_by = array_append(g.known_by, p_airline)
   where g.world_id = rw.id and not p_airline = any (g.known_by)
     and g.id in (select gr.id from game.gem_rows(rw.id, v_w0, v_w0 + 25) gr
                   where abs(gr.m - 1) > 0.05
                     and ((gr.scope = 'airport' and (gr.a = v_hub or gr.a in (select x from pg_temp._hs order by loc + con desc limit game.param('hub_study_list')::int)))
                       or (gr.scope = 'pair' and v_hub in (gr.a, gr.b))));
  insert into public.hub_studies (airline_id, world_id, hub, game_day, cost_inr, result)
  values (p_airline, rw.id, v_hub, v_day, v_cost, v_res);
  return v_res;
end $function$;

-- public.set_network
CREATE OR REPLACE FUNCTION public.set_network(p_airline uuid, p_route uuid, p_on boolean, p_pct numeric DEFAULT NULL::numeric, p_share numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rw public.worlds%rowtype;
  v_pct numeric;
  v_share numeric;
begin
  rw := game.actor(p_airline, false);
  if rw.status not in ('setup', 'running') then raise exception 'This world is not running'; end if;
  if not exists (select 1 from public.routes where id = p_route and airline_id = p_airline and status = 'open') then
    raise exception 'That route is not yours';
  end if;
  select coalesce(p_pct, conn_pct), coalesce(p_share, conn_share) into v_pct, v_share from public.route_plans where route_id = p_route;
  if v_pct < game.param('conn_pct_min') or v_pct > game.param('conn_pct_max') then
    raise exception 'A connection sells for % to % of what flying direct costs', round(100 * game.param('conn_pct_min')) || '%', round(100 * game.param('conn_pct_max')) || '%';
  end if;
  if v_share < 0 or v_share > 1 then raise exception 'Seats open to connections run from none to all'; end if;
  update public.route_plans set network = p_on, conn_pct = round(v_pct, 2), conn_share = round(v_share, 2), net_day = rw.game_day
   where route_id = p_route;
  return jsonb_build_object('route_id', p_route, 'network', p_on, 'conn_pct', round(v_pct, 2), 'conn_share', round(v_share, 2));
end $function$;

-- ---------- the register and the playbook ----------
update public.player_actions
   set does = replace(replace(does,
     'conn_pct: the share of the route''s own fare a connecting traveller pays for this leg',
     'conn_pct: what a connecting traveller pays as a share of what flying the city pair direct costs (the cheapest nonstop there, or the pair''s reference fare where nobody flies it); where the two routes of a connection differ, their average; the money is shared between the two routes'),
     'More travellers on thin routes and fuller aircraft',
     'A route takes a connecting traveller only while its share of the fare covers what the seat is worth. More travellers on thin routes and fuller aircraft')
 where fn = 'set_network';

insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 16. What a connection costs (this replaces what sections 14 and 15 say about its price)\n\n'
  || 'A connection sells at the route''s setting (Locals first 90%, Balanced 80%, Feed the network 70%) of what flying the city pair direct costs: the cheapest nonstop on that pair, or the pair''s reference fare where nobody flies it. Where its two routes have different settings the connection takes their average. The money is shared between the two routes by their own fares, and a route takes the traveller only while its share covers what a seat is worth and its seats for connecting travellers last. So a deeper cut fills flights that would leave with empty seats and does nothing on flights that fill by themselves. A connection may be at most 1.7 times as long as flying direct, and is on sale as far ahead as its two routes. Advise Feed the network on routes that fly with seats to spare, Locals first or Nonstop only on routes that turn travellers away.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
