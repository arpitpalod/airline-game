-- 0070: connections sell again on city pairs nobody flies nonstop (spec 14.58).
--
-- What was wrong. The second engine (0052) builds a market for every city pair and flight week that has a nonstop
-- flight on sale (pg_temp._m2 from pg_temp._r2), and a connection must find its city pair among them (pg_temp._cn2
-- joins pg_temp._m2 in game.rm_sell). A pair that an airline connects through its hub, and that nobody flies direct,
-- had no market: the connection was never offered and its travellers never asked. The first engine (0039) built each
-- market from nonstops, connections and outside airlines together, so it sold them.
--
-- The rule now. A city pair and flight week that no airline flies nonstop, but that some airline connects with two
-- of its routes through one airport (both selling connections, each leg conn_min_leg_km or longer, the way round
-- within conn_calc_detour times direct: the limits game.rm_sell already uses), gets a market like any other: the
-- pair's travellers for that week by the same season, growth, festivals, hidden demand, weekly swing and price
-- sensitivity; they choose between the connections on offer and not flying. Nothing else changes: how a connection is
-- priced (each route's share of its own Saver fare), the seats open to it and the travellers' dislike of a stop and a
-- detour are as they were.
--
--   pg_temp._cm            those city pairs and flight weeks (made in game.rm_setup before the markets), with the week
--                          the connection could first be sold (both legs listed): travellers who would have booked
--                          before then book in that week, as on a nonstop's first week on sale
--   pg_temp._m2.conly      true on such a market
--   game.rm_attract        a market with no nonstop: the offers are the connections and the outside airlines
--   public.connection_quote  keeps those markets when it cuts its run down to the route's own, and asks for the pairs
--                          the route would reach whatever its setting now (the transaction-local setting
--                          game.conn_as_if, read by game.rm_setup; the engine itself never sets it)
--
-- Only the flight weeks at most conn_only_weeks (G, 16) ahead get such a market: thin connections are bought late, and
-- a year of flight weeks for every pair a hub could join would more than double the engine's work (measured: a
-- 200-day season in 2,653 seconds against 1,128). Nobody is lost by it: when a flight week comes inside the window, the
-- travellers who would have booked earlier book that week (the rule a nonstop's first week on sale already has).
--
-- The fingerprint changes (tools/pgtest/FINGERPRINT). The previews that sell no connections (rm_preview, lever_quote)
-- drop these markets as before.

insert into public.game_params (key, num, note) values
('conn_only_weeks', 16, 'a city pair nobody flies nonstop is sold by connection from this many weeks before the flight week; who would have booked earlier books then (0070)');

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
  v_cw int := greatest(1, game.param('conn_only_weeks'))::int;   -- 0070: how far ahead a pair with no nonstop is sold by connection
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._g;
  -- 0057: how far autopilot is from the truth (0: it knows the market as the engine does), and each market's own
  -- price sensitivity in this world against the region's (hidden; the truth)
  v_z := game.ap_z(g.autopilot_skill, g.ap_skill_top, g.ap_skill_ref);
  v_zb := game.ap_z(coalesce(g.bot_skill, g.autopilot_skill), g.ap_skill_top, g.ap_skill_ref);   -- the computer-run airlines' own level
  -- 0070: city pairs nobody flies nonstop in a flight week that an airline connects with two of its routes through one
  -- airport (the limits of game.rm_sell's connections), for the flight weeks at most conn_only_weeks ahead;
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
     where m.km >= g.conn_min_leg_km and c.week - v_w < v_cw),
  ns as materialized (   -- the city pairs and weeks with a nonstop on sale
    select distinct c.a, c.b, c.week from pg_temp._cap c join public.route_weeks x on x.route_id = c.route_id and x.week = c.week
     where c.week - v_w < v_cw),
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
    select cm.a, cm.b, cm.week, cm.week - v_w, m.intl, cm.listed = v_w or cm.week - v_w = v_cw - 1, true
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
  -- 0070: a city pair nobody flies nonstop: the offers are the connections and the outside airlines
  update pg_temp._m2 q set sbt = q.cb_ + q.ob_, slt = q.cl + q.ol, sut = q.cu + q.ou where q.conly;
  -- 0057: the offers as the week's selling began (autopilot sees its rivals' later moves the week after)
  if exists (select 1 from pg_temp._r2 where lagw > 0 and xb0 is null) then   -- 0058: only when some airline sees its rivals late
    update pg_temp._r2 set xb0 = xbs + xbf + xbb, xl0 = xls + xlf, xu0 = xus + xuf where xb0 is null;
    update pg_temp._m2 set sbt0 = sbt, slt0 = slt, sut0 = sut where sbt0 is null;
  end if;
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

-- ---------- the consultant's playbook, version 9 ----------
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 15. Connections where nobody flies direct\n\n'
  || 'A connection over two of the airline''s routes through one airport is also sold on a city pair that no airline flies nonstop. There the only rival is not flying at all, so such pairs bring connecting travellers that a pair with a nonstop on it often will not. When advising on a hub, look at the city pairs it joins that have no nonstop (the hub study lists the connecting markets), and remember that both routes must sell connections.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
