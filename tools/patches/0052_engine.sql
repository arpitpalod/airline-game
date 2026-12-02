-- ---------- the engine ----------
-- the second engine's tables for one week of selling, from pg_temp._cap (the seats on sale) and the flight weeks:
-- _c2 booking curves, _ev2 festivals, _r2 each flight week on sale, _m2 each market and flight week (with the outside
-- airlines); used by rm_sell and by rm_preview
create or replace function game.rm_setup(p_world uuid, p_day integer) returns void
language plpgsql set search_path = '' set jit = 'off' as $$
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
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._g;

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
         case when x.week - v_w >= v_near then 7 else 1 end::float8 as dw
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
         0::float8 as sbt, 0::float8 as slt, 0::float8 as sut  -- everything's attraction on the market this day
    from sf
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
    ob_ = game.sell_x(g.seg_biz_a - g.seg_biz_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare + case when q.km > g.outside_nonstop_km then g.conn_stop_biz else 0 end)
            + g.seg_biz_freq * ln(1 + g.outside_freq) + g.seg_biz_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_biz_brand * (g.outside_brand - 50) / 50, g.nest_lambda),
    ol = game.sell_x(g.seg_lei_a - g.seg_lei_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare + case when q.km > g.outside_nonstop_km then g.conn_stop_lei else 0 end)
            + g.seg_lei_freq * ln(1 + g.outside_freq) + g.seg_lei_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_lei_brand * (g.outside_brand - 50) / 50, g.nest_lambda),
    ou = game.sell_x(g.seg_bud_a - g.seg_bud_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare + case when q.km > g.outside_nonstop_km then g.conn_stop_bud else 0 end)
            + g.seg_bud_freq * ln(1 + g.outside_freq) + g.seg_bud_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_bud_brand * (g.outside_brand - 50) / 50, g.nest_lambda)
    from public.airports pa, public.airports pb
   where pa.iata = q.a and pb.iata = q.b and g.outside_on > 0
     and pa.home is distinct from v_region and pb.home is distinct from v_region;

end $$;

-- this week's travellers on each market and flight week (from _m2.n). p_real: the week's swing and gems, and everyone
-- who would have booked by now when a flight week first opens on its market; otherwise what the airlines expect
create or replace function game.rm_arrivals(p_real boolean) returns void
language plpgsql set search_path = '' set jit = 'off' as $$
begin
  if p_real then
  -- this week's travellers: the week's share of the flight week's (all who would have booked by now when the flight
  -- week first opens on its market), with the swing and gems
    update pg_temp._m2 q set
    ab = q.tb * q.gb * q.nz * case when q.opening then c.pb + c.b else c.b end,
    al = q.tl * q.gl * q.nz * ((1 - q.th) * case when q.opening then c.pl + c.l else c.l end + q.th * case when q.opening then c.pe + c.e else c.e end),
    au = q.tu * q.gu * q.nz * ((1 - q.th) * case when q.opening then c.pu + c.u else c.u end + q.th * case when q.opening then c.pe + c.e else c.e end)
    from pg_temp._c2 c where c.n = q.n;
  else
    update pg_temp._m2 q set ab = q.tb * c.b, al = q.tl * ((1 - q.th) * c.l + q.th * c.e), au = q.tu * ((1 - q.th) * c.u + q.th * c.e)
      from pg_temp._c2 c where c.n = q.n;
  end if;
end $$;

-- the travellers each flight week still expects after this week, by time band (from _r2.n)
create or replace function game.rm_bands() returns void
language plpgsql set search_path = '' set jit = 'off' as $$
begin
  -- the travellers each flight week still expects in the weeks after this one, by time band: the airline's own forecast
  -- (the market's expected week, the share of each type still to decide, and the player's demand influence)
  drop table if exists pg_temp._b2;
  create temp table _b2 on commit drop as
  select r.route_id, r.week, bd.band,
         coalesce(sum(q.tb * c.b), 0) * r.infl as rb,
         coalesce(sum(q.tl * ((1 - q.th) * c.l + q.th * c.e)), 0) * r.infl as rl,
         coalesce(sum(q.tu * ((1 - q.th) * c.u + q.th * c.e)), 0) * r.infl as ru,
         0::float8 as e, 0::float8 as k, 0::float8 as eb, 0::float8 as kb, 0::float8 as ce, 0::float8 as cbz
    from pg_temp._r2 r
    join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
    cross join generate_series(0, 3) bd(band)
    left join pg_temp._c2 c on c.n < r.n and c.band = bd.band
   where bd.band <= (select c0.band from pg_temp._c2 c0 where c0.n = r.n)
   group by r.route_id, r.week, bd.band, r.infl;
  create index on pg_temp._b2 (route_id, week);

end $$;

-- One week of selling under the second engine: seven days, each priced then sold. Called by game.sell_week after
-- sell_refunds and sell_seats (pg_temp._cap holds the seats on sale) and before sell_fly.
create or replace function game.rm_sell(p_world uuid, p_day integer) returns void
language plpgsql set search_path = '' set jit = 'off' as $$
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
         (l1.km + l2.km) / m.km as det, 0::float8 as p1, 0::float8 as p2, false as open_,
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
    xb = case when c.open_ then game.sell_x(g.seg_biz_a - g.seg_biz_price * ((c.p1 + c.p2) / c.ref + g.conn_stop_biz + g.conn_detour_biz * (c.det - 1)), g.nest_lambda) else 0 end,
    xl = case when c.open_ then game.sell_x(g.seg_lei_a - g.seg_lei_price * ((c.p1 + c.p2) / c.ref + g.conn_stop_lei + g.conn_detour_lei * (c.det - 1)), g.nest_lambda) else 0 end,
    xu = case when c.open_ then game.sell_x(g.seg_bud_a - g.seg_bud_price * ((c.p1 + c.p2) / c.ref + g.conn_stop_bud + g.conn_detour_bud * (c.det - 1)), g.nest_lambda) else 0 end;
  update pg_temp._m2 q set cb_ = s.xb, cl = s.xl, cu = s.xu
    from (select a, b, week, sum(xb) as xb, sum(xl) as xl, sum(xu) as xu from pg_temp._cn2 group by a, b, week) s
   where s.a = q.a and s.b = q.b and s.week = q.week;
  perform game.rm_attract();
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
    perform game.rm_book();
  end loop;
  insert into pg_temp._r2 select * from pg_temp._r2f;
  insert into pg_temp._b2 select * from pg_temp._b2f;

  perform game.rm_finish(p_world, p_day);
end $$;

-- Saver and Flexi of one airline are near-identical: travellers first choose the airline's economy (attraction from the
-- logsum of the two) and then the fare family with a sharper scale (rm_fare_nest), so Flexi goes to those who value
-- flexibility more than its premium (mostly business travellers). When Saver has closed, economy is Flexi alone.
create or replace function game.rm_iv(p_us float8, p_uf float8, p_open boolean, p_mu float8) returns float8
language sql immutable as $$
  select case when p_open then greatest(p_us, p_uf) + p_mu * ln(1 + exp(greatest(-300, least(300, -abs(p_us - p_uf) / p_mu)))) else p_uf end
$$;
create or replace function game.rm_fshare(p_us float8, p_uf float8, p_open boolean, p_mu float8) returns float8
language sql immutable as $$
  select case when p_open then 1 / (1 + exp(greatest(-300, least(300, least(600, (p_us - p_uf) / p_mu))))) else 1 end
$$;

-- attraction (the nested logit's exp(utility / lambda)) of each product at its current fare, zero when it cannot sell,
-- and the sum on each market (with connections and the outside airlines)
create or replace function game.rm_attract() returns void
language plpgsql set search_path = '' set jit = 'off' as $$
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
    xbb = case when r.sb > 0 and r.rb > 0.5 then game.sell_x(r.ubb - g.seg_biz_price * r.pb / (r.ref * g.biz_fare_mult), g.nest_lambda) else 0 end,
    xls = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.ls, u.lf, r.sopen, v_mu), g.nest_lambda) * (1 - game.rm_fshare(u.ls, u.lf, r.sopen, v_mu)) else 0 end,
    xlf = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.ls, u.lf, r.sopen, v_mu), g.nest_lambda) * game.rm_fshare(u.ls, u.lf, r.sopen, v_mu) else 0 end,
    xus = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.us, u.uf, r.sopen, v_mu), g.nest_lambda) * (1 - game.rm_fshare(u.us, u.uf, r.sopen, v_mu)) else 0 end,
    xuf = case when r.re > 0.5 then game.sell_x(game.rm_iv(u.us, u.uf, r.sopen, v_mu), g.nest_lambda) * game.rm_fshare(u.us, u.uf, r.sopen, v_mu) else 0 end
    from (select route_id, week,
                 ube - g.seg_biz_price * ps / ref as bs, ube - g.seg_biz_price * (pf / ref - v_fxb) as bf,
                 ule - g.seg_lei_price * ps / ref as ls, ule - g.seg_lei_price * (pf / ref - v_fxl) as lf,
                 uue - g.seg_bud_price * ps / ref as us, uue - g.seg_bud_price * (pf / ref - v_fxu) as uf
            from pg_temp._r2) u
   where u.route_id = r.route_id and u.week = r.week;
  update pg_temp._m2 q set sbt = s.xb + q.cb_ + q.ob_, slt = s.xl + q.cl + q.ol, sut = s.xu + q.cu + q.ou
    from (select a, b, week, sum(xbs + xbf + xbb) as xb, sum(xls + xlf) as xl, sum(xus + xuf) as xu from pg_temp._r2 group by a, b, week) s
   where s.a = q.a and s.b = q.b and s.week = q.week;
end $$;

-- fares. Each flight week's bid price, economy and business: the lowest value at which the demand it still expects (each
-- time band at cost + bid price + that band's markup) fits the seats left; zero when seats are not scarce. Demand in a
-- band falls with the fare at its logit own-price sensitivity, d ln D / d fare = beta / (lambda x ref) x
-- (1 - s x (1 - lambda x (1 - P(fly)))), mixed over the travellers still to come in it; the markup is 1 / that. Solved
-- from a one-band estimate and two Newton steps. Each product's fare = cost + policy x bid price + policy x the current
-- band's markup, within the policy's bounds and the week's floor and ceiling; Flexi = Saver + rm_flexi_premium of the
-- reference fare. Follow the market takes the lowest rival economy fare that week, never below cost plus the bid price.
create or replace function game.rm_price(p_t int, p_all boolean, p_wide boolean default null) returns void
language plpgsql set search_path = '' set jit = 'off' as $$
declare
  g record;
  v_pc float8 := game.param('rm_pax_cost')::float8;
  v_fp float8 := game.param('rm_flexi_premium')::float8;
begin
  select * into g from pg_temp._g;
  -- the state of each flight week now: the rest of this week's travellers, the chance to fly, its shares, the price
  -- sensitivity of each traveller type, and the lowest rival economy fare that week
  drop table if exists pg_temp._st;
  create temp table _st on commit drop as
  select r.route_id, r.week, c.band as cb, r.ref, r.ps, r.pb, r.re, r.rb,
         -- (a flight week opening on its market also has everyone who would have booked by now: the airlines know it)
         (1 - p_t / 7.0) * q.tb * (c.b + case when q.opening then c.pb else 0 end) * r.infl as nb,
         (1 - p_t / 7.0) * q.tl * ((1 - q.th) * (c.l + case when q.opening then c.pl else 0 end)
                                   + q.th * (c.e + case when q.opening then c.pe else 0 end)) * r.infl as nl,
         (1 - p_t / 7.0) * q.tu * ((1 - q.th) * (c.u + case when q.opening then c.pu else 0 end)
                                   + q.th * (c.e + case when q.opening then c.pe else 0 end)) * r.infl as nu,
         y.pb as fb, y.pl as fl, y.pu as fu, y.sb, y.sbb, y.sl, y.su, lo.lo,
         g.seg_biz_price / (g.nest_lambda * r.ref) * (1 - y.sb * (1 - g.nest_lambda * (1 - y.pb))) as kb,
         g.seg_lei_price / (g.nest_lambda * r.ref) * (1 - y.sl * (1 - g.nest_lambda * (1 - y.pl))) as kl,
         g.seg_bud_price / (g.nest_lambda * r.ref) * (1 - y.su * (1 - g.nest_lambda * (1 - y.pu))) as ku,
         g.seg_biz_price / (g.nest_lambda * r.ref * g.biz_fare_mult) * (1 - y.sbb * (1 - g.nest_lambda * (1 - y.pb))) as kbb
    from pg_temp._r2 r
    join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
    join pg_temp._c2 c on c.n = r.n
    cross join lateral (select
        coalesce(power(q.sbt, g.nest_lambda) / (1 + power(q.sbt, g.nest_lambda)), 0) as pb,
        coalesce(power(q.slt, g.nest_lambda) / (1 + power(q.slt, g.nest_lambda)), 0) as pl,
        coalesce(power(q.sut, g.nest_lambda) / (1 + power(q.sut, g.nest_lambda)), 0) as pu,
        coalesce((r.xbs + r.xbf) / nullif(q.sbt, 0), 0) as sb, coalesce(r.xbb / nullif(q.sbt, 0), 0) as sbb,
        coalesce((r.xls + r.xlf) / nullif(q.slt, 0), 0) as sl, coalesce((r.xus + r.xuf) / nullif(q.sut, 0), 0) as su) y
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
    select r.route_id, r.week, r.ref, r.rp, r.ps as p0, r.pb as q0,
           v_pc * r.ref + r.bpm * p.bpe as c0, v_pc * r.ref * g.biz_fare_mult + r.bpm * p.bpb as d0,
           s.nb, s.nl, s.nu, r.xbs + r.xbf as xb, r.xls + r.xlf as xl, r.xus + r.xuf as xu, r.xbb as xz, q.sbt, q.slt, q.sut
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
end $$;

-- connections book this week's travellers on day one, within each route's connection share and seats
create or replace function game.rm_connect() returns void
language plpgsql set search_path = '' set jit = 'off' as $$
declare g record;
begin
  select * into g from pg_temp._g;
  update pg_temp._cn2 c set
    db = q.ab * c.xb * game.sell_k(q.sbt, g.nest_lambda), dl = q.al * c.xl * game.sell_k(q.slt, g.nest_lambda),
    du = q.au * c.xu * game.sell_k(q.sut, g.nest_lambda), f = 0
    from pg_temp._m2 q where q.a = c.a and q.b = c.b and q.week = c.week;
  with legroom as (
    select v.r, c0.week,
           least(1, greatest(0, least(min(r.re), min(r.cshare * r.cap_e - r.s_cx))) / nullif(sum(c0.db + c0.dl + c0.du), 0)) as f
      from pg_temp._cn2 c0 cross join lateral (values (c0.r1), (c0.r2)) v(r)
      join pg_temp._r2 r on r.route_id = v.r and r.week = c0.week
     where c0.db + c0.dl + c0.du > 0
     group by v.r, c0.week)
  update pg_temp._cn2 c set f = least(coalesce(f1.f, 0), coalesce(f2.f, 0))
    from legroom f1, legroom f2
   where f1.r = c.r1 and f1.week = c.week and f2.r = c.r2 and f2.week = c.week;
  update pg_temp._r2 r set g_cxb = r.g_cxb + s.b, g_cxl = r.g_cxl + s.l, g_cxu = r.g_cxu + s.u,
         rev_cx = r.rev_cx + s.rev, rev_e = r.rev_e + s.rev, re = greatest(0, r.re - s.b - s.l - s.u)
    from (select v.r, c.week, sum(c.db * c.f) as b, sum(c.dl * c.f) as l, sum(c.du * c.f) as u, sum((c.db + c.dl + c.du) * c.f * v.p) as rev
            from pg_temp._cn2 c cross join lateral (values (c.r1, c.p1), (c.r2, c.p2)) v(r, p)
           where c.f > 0 group by v.r, c.week) s
   where s.r = r.route_id and s.week = r.week;
end $$;

-- one day of bookings: each market's travellers of the day (dw: a seventh of the week's, or all of it for far flight
-- weeks on day one) choose among everything open (nested logit) and are seated up to the seats left (business cabin
-- first; part of its overflow takes economy on the same airline); those turned away choose once more among the products
-- that still have seats and the outside airlines; the rest are lost. Spill counts every traveller a flight week turned
-- away, whether or not a rival seated them.
create or replace function game.rm_book() returns void
language plpgsql set search_path = '' set jit = 'off' as $$
declare g record;
begin
  select * into g from pg_temp._g;
  drop table if exists pg_temp._d2;
  create temp table _d2 on commit drop as
  with d as (
    select r.route_id, r.week, r.a, r.b, r.re as rme, r.rb as rmb, r.xbs, r.xbf, r.xbb, r.xls, r.xlf, r.xus, r.xuf,
           q.ab * r.dw / 7 * game.sell_k(q.sbt, g.nest_lambda) as kb, q.al * r.dw / 7 * game.sell_k(q.slt, g.nest_lambda) as kl,
           q.au * r.dw / 7 * game.sell_k(q.sut, g.nest_lambda) as ku
      from pg_temp._r2 r join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week),
  e as (
    select d.*, d.kb * d.xbs as dbs, d.kb * d.xbf as dbf, d.kb * d.xbb as dbb, d.kl * d.xls as dls, d.kl * d.xlf as dlf,
           d.ku * d.xus as dus, d.ku * d.xuf as duf from d),
  f as (
    select e.*, least(e.dbb, e.rmb) as gbb, g.biz_downgrade_share * greatest(0, e.dbb - e.rmb) as dg from e)
  select f.*, x.fe,
         (f.dbb - f.gbb - f.dg) + (f.dbs + f.dbf + f.dg) * (1 - x.fe) as lb, (f.dls + f.dlf) * (1 - x.fe) as ll, (f.dus + f.duf) * (1 - x.fe) as lu,
         greatest(0, f.rme - x.tot * x.fe) as le, greatest(0, f.rmb - f.gbb) as lbz
    from f cross join lateral (select f.dbs + f.dbf + f.dg + f.dls + f.dlf + f.dus + f.duf as tot,
                                      case when f.dbs + f.dbf + f.dg + f.dls + f.dlf + f.dus + f.duf > f.rme
                                           then f.rme / (f.dbs + f.dbf + f.dg + f.dls + f.dlf + f.dus + f.duf) else 1 end as fe) x;
  -- recapture: each market's turned-away travellers choose again among what still has seats (and the outside airlines)
  drop table if exists pg_temp._d3;
  create temp table _d3 on commit drop as
  with lost as (
    select a, b, week, sum(lb) as lb, sum(ll) as ll, sum(lu) as lu from pg_temp._d2 group by a, b, week having sum(lb + ll + lu) > 1e-6),
  att as (
    select d.a, d.b, d.week,
           sum(case when d.le > 0.5 then d.xbs + d.xbf else 0 end + case when d.lbz > 0.5 then d.xbb else 0 end) as sb,
           sum(case when d.le > 0.5 then d.xls + d.xlf else 0 end) as sl, sum(case when d.le > 0.5 then d.xus + d.xuf else 0 end) as su
      from pg_temp._d2 d group by d.a, d.b, d.week),
  kk as (
    select l.a, l.b, l.week, l.lb * game.sell_k(s.sb + q.ob_, g.nest_lambda) as kb, l.ll * game.sell_k(s.sl + q.ol, g.nest_lambda) as kl,
           l.lu * game.sell_k(s.su + q.ou, g.nest_lambda) as ku
      from lost l join att s on s.a = l.a and s.b = l.b and s.week = l.week
      join pg_temp._m2 q on q.a = l.a and q.b = l.b and q.week = l.week),
  r as (
    select d.route_id, d.week, d.le,
           case when d.le > 0.5 then k.kb * d.xbs else 0 end as rbs, case when d.le > 0.5 then k.kb * d.xbf else 0 end as rbf,
           case when d.lbz > 0.5 then least(d.lbz, k.kb * d.xbb) else 0 end as rbb,
           case when d.le > 0.5 then k.kl * d.xls else 0 end as rls, case when d.le > 0.5 then k.kl * d.xlf else 0 end as rlf,
           case when d.le > 0.5 then k.ku * d.xus else 0 end as rus, case when d.le > 0.5 then k.ku * d.xuf else 0 end as ruf
      from pg_temp._d2 d join kk k on k.a = d.a and k.b = d.b and k.week = d.week)
  select r.*, case when r.rbs + r.rbf + r.rls + r.rlf + r.rus + r.ruf > r.le then r.le / (r.rbs + r.rbf + r.rls + r.rlf + r.rus + r.ruf) else 1 end as fr
    from r;
  update pg_temp._r2 r set
    g_bs = r.g_bs + n.bs, g_bf = r.g_bf + n.bf, g_bb = r.g_bb + n.bb, g_ls = r.g_ls + n.ls, g_lf = r.g_lf + n.lf,
    g_us = r.g_us + n.us, g_uf = r.g_uf + n.uf,
    rev_e = r.rev_e + (n.bs + n.ls + n.us) * r.ps + (n.bf + n.lf + n.uf) * r.pf,
    rev_f = r.rev_f + (n.bf + n.lf + n.uf) * r.pf, rev_b = r.rev_b + n.bb * r.pb,
    lost = r.lost + n.lost,
    re = greatest(0, r.re - (n.bs + n.bf + n.ls + n.lf + n.us + n.uf)), rb = greatest(0, r.rb - n.bb)
    from (select d.route_id, d.week,
                 d.dbs * d.fe + coalesce(x.rbs * x.fr, 0) as bs, (d.dbf + d.dg) * d.fe + coalesce(x.rbf * x.fr, 0) as bf,
                 d.gbb + coalesce(x.rbb, 0) as bb, d.dls * d.fe + coalesce(x.rls * x.fr, 0) as ls, d.dlf * d.fe + coalesce(x.rlf * x.fr, 0) as lf,
                 d.dus * d.fe + coalesce(x.rus * x.fr, 0) as us, d.duf * d.fe + coalesce(x.ruf * x.fr, 0) as uf,
                 d.lb + d.ll + d.lu as lost
            from pg_temp._d2 d left join pg_temp._d3 x on x.route_id = d.route_id and x.week = d.week) n
   where n.route_id = r.route_id and n.week = r.week;
end $$;

-- the week's selling written to each flight week: bookings, money, fares and bid prices now, and the point of its
-- booking curve
create or replace function game.rm_finish(p_world uuid, p_day integer) returns void
language plpgsql set search_path = '' set jit = 'off' as $$
declare
  v_w int := game.week_of(p_day);
  v_h int := game.param('sale_weeks')::int;
begin
  update public.route_weeks x set
    price_e = z.ps, price_f = z.pf, price_b = case when z.sb > 0 then z.pb end, saver_open = z.sopen,
    bid_e = round(z.bpe::numeric, 2), bid_b = round(z.bpb::numeric, 2), strategy = z.policy,
    bk_be = x.bk_be + z.g_bs + z.g_bf + z.g_cxb, bk_l = x.bk_l + z.g_ls + z.g_lf + z.g_cxl, bk_u = x.bk_u + z.g_us + z.g_uf + z.g_cxu,
    bk_b = x.bk_b + z.g_bb, bk_f = coalesce(x.bk_f, 0) + z.g_bf + z.g_lf + z.g_uf,
    rev_e = x.rev_e + z.rev_e * z.fxm, rev_f = coalesce(x.rev_f, 0) + z.rev_f * z.fxm, rev_b = x.rev_b + z.rev_b * z.fxm,
    rev_cx = x.rev_cx + z.rev_cx * z.fxm, bk_cx = x.bk_cx + z.g_cxb + z.g_cxl + z.g_cxu,
    sold_wk = z.g_bs + z.g_bf + z.g_ls + z.g_lf + z.g_us + z.g_uf + z.g_cxb + z.g_cxl + z.g_cxu + z.g_bb,
    spill = x.spill + z.lost, ob_e = round((z.cap_e - z.se)::numeric, 1),
    exp_e = round((z.s_e + z.g_bs + z.g_bf + z.g_ls + z.g_lf + z.g_us + z.g_uf + z.g_cxb + z.g_cxl + z.g_cxu + coalesce(fc.e, 0))::numeric, 1),
    sold_n = coalesce(x.sold_n, array_fill(null::real, array[v_h])),
    price_n = coalesce(x.price_n, array_fill(null::int, array[v_h])),
    bid_n = coalesce(x.bid_n, array_fill(null::int, array[v_h]))
    from pg_temp._r2 z left join (select route_id, week, sum(e) as e from pg_temp._b2 group by route_id, week) fc
           on fc.route_id = z.route_id and fc.week = z.week
   where x.route_id = z.route_id and x.week = z.week;
  update public.route_weeks x set
    sold_n[z.n + 1] = (x.bk_be + x.bk_l + x.bk_u + x.bk_b)::real,
    price_n[z.n + 1] = (case when z.sopen then z.ps else z.pf end)::int,
    bid_n[z.n + 1] = round(z.bpe)::int
    from pg_temp._r2 z
   where x.route_id = z.route_id and x.week = z.week and z.n < v_h;
  -- weeks with no seats on sale this week sold nothing
  update public.route_weeks x set sold_wk = 0
   where x.world_id = p_world and x.week >= v_w and x.flown_e is null and x.sold_wk <> 0
     and not exists (select 1 from pg_temp._r2 z where z.route_id = x.route_id and z.week = x.week);
  insert into pg_temp._money (airline_id, sales)
  select z.airline_id, 2 * sum((z.rev_e + z.rev_b) * z.fxm) from pg_temp._r2 z group by z.airline_id;
end $$;
