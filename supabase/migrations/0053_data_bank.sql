-- 0053: the data bank (spec 14.41 and section 21; the pricing rebuild, stage 1, first merge).
--
-- What it changes: nothing for players. It adds three read-only functions and no table, and touches no existing function.
--   public.data_bank(world, a, b, week)  game admins only: a route's truth for any city pair and flight week, flown or
--                                        not, worked out from the very values and formulas the selling engine uses
--                                        (game.rm_setup, game.rm_arrivals, public.route_study), and the airlines
--                                        flying it that week.
--   public.data_bank_pairs(world)        game admins only: the pairs flown in a world, for the page's picker.
--   game.truth_route, game.truth_curve   the work behind them (not callable from the app).
-- Nothing is stored: every figure is worked out on demand, and comes out the same every time, because the week's swing
-- is already drawn from a fixed seed (world, pair, flight week) and the rest is kept data.

-- The booking curve of one flight week: of all who will want to fly, the share of each traveller type that comes to
-- book in the week n weeks before it (as game.rm_setup's _c2 and game.rm_arrivals; p_th = the early tail's share).
create or replace function game.truth_curve(p_world uuid, p_th float8)
returns table (n int, b float8, l float8, u float8)
language sql stable set search_path = '' as $$
  with g as (select * from jsonb_to_record(game.params_for(p_world)) as x(
               book_shape_biz float8, book_scale_biz float8, book_shape_lei float8, book_scale_lei float8,
               book_shape_bud float8, book_scale_bud float8)),
  k as (select n, (n + 0.5)::float8 as x from generate_series(0, game.param('sale_weeks')::int - 1) n),
  raw as (select k.n,
                 k.x ^ g.book_shape_biz * exp(greatest(-300, least(300, -k.x / g.book_scale_biz))) as b,
                 k.x ^ g.book_shape_lei * exp(greatest(-300, least(300, -k.x / g.book_scale_lei))) as l,
                 k.x ^ g.book_shape_bud * exp(greatest(-300, least(300, -k.x / g.book_scale_bud))) as u,
                 k.x * exp(greatest(-300, least(300, -k.x / greatest(1, game.param('rm_early_scale'))::float8))) as e
            from k cross join g),
  nrm as (select raw.n, raw.b / sum(raw.b) over () as b, raw.l / sum(raw.l) over () as l,
                 raw.u / sum(raw.u) over () as u, raw.e / sum(raw.e) over () as e from raw)
  select nrm.n, nrm.b, (1 - p_th) * nrm.l + p_th * nrm.e, (1 - p_th) * nrm.u + p_th * nrm.e from nrm
$$;

-- A route's truth for one flight week, and the airlines flying it.
create or replace function game.truth_route(p_world uuid, p_a text, p_b text, p_week int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  rw public.worlds%rowtype; m public.markets%rowtype; pa public.airports%rowtype; pb public.airports%rowtype;
  g record;
  v_region text; v_now int; v_ref float8; v_lam float8;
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
  v_ref := m.ref_fare::float8 * coalesce(rw.fare_index, 1)::float8;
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
  v_ub := g.seg_biz_a + g.seg_biz_freq * ln(3) + g.seg_biz_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  v_ul := g.seg_lei_a + g.seg_lei_freq * ln(3) + g.seg_lei_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  v_uu := g.seg_bud_a + g.seg_bud_freq * ln(3) + g.seg_bud_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  select jsonb_agg(jsonb_build_object('pct', f.pct, 'fare', round(v_ref * f.pct / 100.0),
           'business', round(v_tb * q.pb), 'leisure', round(v_tl * q.pl), 'budget', round(v_tu * q.pu),
           'all', round(v_tb * q.pb + v_tl * q.pl + v_tu * q.pu)) order by f.pct)
    into v_fares
    from generate_series(50, 200, 10) f(pct)
    cross join lateral (select 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price * f.pct / 100.0))))) as pb,
                               1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price * f.pct / 100.0))))) as pl,
                               1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price * f.pct / 100.0))))) as pu) q;
  v_pb0 := 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price)))));
  v_pl0 := 1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price)))));
  v_pu0 := 1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price)))));
  v_pb1 := 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price * 1.1)))));
  v_pl1 := 1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price * 1.1)))));
  v_pu1 := 1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price * 1.1)))));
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
           'selling_way', x.strategy) order by al.code), '[]'::jsonb)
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
      'fall_pct', jsonb_build_object('business', round((100 * (1 - v_pb1 / nullif(v_pb0, 0)))::numeric, 1),
                                     'leisure', round((100 * (1 - v_pl1 / nullif(v_pl0, 0)))::numeric, 1),
                                     'budget', round((100 * (1 - v_pu1 / nullif(v_pu0, 0)))::numeric, 1)),
      'by_weeks_out', v_bands,
      'switch_keep_pct', jsonb_build_object(
        'business', round((100 / (1 + exp(greatest(-300, least(300, g.seg_biz_price * 0.1 / v_lam)))))::numeric, 1),
        'leisure', round((100 / (1 + exp(greatest(-300, least(300, g.seg_lei_price * 0.1 / v_lam)))))::numeric, 1),
        'budget', round((100 / (1 + exp(greatest(-300, least(300, g.seg_bud_price * 0.1 / v_lam)))))::numeric, 1))),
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
end $$;
revoke all on function game.truth_curve(uuid, float8), game.truth_route(uuid, text, text, int) from public, anon, authenticated;

-- The data bank, for game admins: read only.
create or replace function public.data_bank(p_world uuid, p_a text, p_b text, p_week int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform game.require_admin();
  return game.truth_route(p_world, p_a, p_b, p_week);
end $$;

-- The pairs flown in a world (by any airline, computer-run ones included), most airlines first, and the week it is in.
create or replace function public.data_bank_pairs(p_world uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  perform game.require_admin();
  select jsonb_build_object('week', game.week_of(w.game_day + 1), 'region', game.world_region(w.id),
           'pairs', coalesce((
             select jsonb_agg(jsonb_build_object('a', q.a, 'b', q.b, 'airlines', q.n) order by q.n desc, q.a, q.b)
               from (select least(r.origin, r.dest) as a, greatest(r.origin, r.dest) as b, count(distinct r.airline_id) as n
                       from public.routes r where r.world_id = w.id and r.status = 'open' group by 1, 2) q), '[]'::jsonb))
    into v from public.worlds w where w.id = p_world;
  if v is null then raise exception 'There is no such world'; end if;
  return v;
end $$;
revoke all on function public.data_bank(uuid, text, text, int), public.data_bank_pairs(uuid) from public, anon;
grant execute on function public.data_bank(uuid, text, text, int), public.data_bank_pairs(uuid) to authenticated, service_role;
