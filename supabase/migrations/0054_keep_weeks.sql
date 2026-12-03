-- Migration 0054 (spec 14.42; the pricing rebuild of section 21, stage 1, second of three merges): every flight week is
-- kept, and what happened to it in each week of selling is kept as rows. Nothing changes for players: no fare, booking
-- or result moves (the fingerprint is unchanged).
--
-- 1. Flown flight weeks are no longer deleted. Until now game.sell_insights deleted a route's flight week 13 weeks
--    (rm_history_weeks) after it flew. route_weeks grows by one row per route and week flown, which is small (about
--    2,700 rows a game year for 51 routes). Every reader of old weeks already names the weeks it wants.
-- 2. route_week_history: one row per route, flight week and week of selling, written once at the end of that week's
--    selling (game.rm_history, the last step of game.rm_sell) and never changed. One typed column per attribute, so a
--    new attribute is a new column and old rows are untouched. It holds what route_weeks only kept as running totals
--    or packed lists: bookings by traveller type and product, the three fares, the seat values, the money taken, the
--    forecast, the lowest rival fare, travellers turned away and the settings in force that week.
--    The route says whose it is (as route_week_plans), so the row carries no world or airline of its own.
-- 3. world_weeks: one small row per world and week of selling for what moves the whole world: the fare level, the fuel
--    price and the rupee. The data bank now shows a past week's fares at that week's fare level.
-- 4. The data bank's airlines part lists each airline's week-by-week rows for the flight week.
--
-- Not in this file: moving old detail to files (the next merge), and dropping route_weeks' three packed lists
-- (sold_n, price_n, bid_n), which the week sheet and the Seats on sale graph still read until those screens go.

-- ---------- the world's week ----------
create table public.world_weeks (
  world_id    uuid not null references public.worlds on delete cascade,
  week        int not null,              -- the week of selling
  fare_index  real not null,             -- the fare level every fare was priced from that week (14.18)
  fuel_inr_kg real,
  fx_inr_usd  real,
  primary key (world_id, week)
);
alter table public.world_weeks enable row level security;
revoke all on public.world_weeks from anon, authenticated;
grant select on public.world_weeks to authenticated;
create policy read_admin on public.world_weeks for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- ---------- a flight week, week of selling by week of selling ----------
-- Figures are each way for the flight week, as route_weeks. Small types on purpose: this is the table that grows.
create table public.route_week_history (
  route_id   uuid not null references public.routes on delete cascade,
  week       int not null,               -- the flight week
  sell_week  int not null,               -- the week of selling this row records; weeks out = week - sell_week
  price_s    int,                        -- fares on sale at the end of the week: Saver, Flexi, the business cabin
  price_f    int,
  price_b    int,
  rival_low  int,                        -- the lowest economy fare a rival had on sale for the flight week (null: alone)
  fare_min   int,                        -- settings in force: a fare floor and ceiling set by hand
  fare_max   int,
  seats_e    real not null,              -- seats on sale
  seats_b    real not null,
  over_e     real not null,              -- economy seats that may be sold beyond the cabin (overbooking)
  -- booked in this week of selling: business, leisure and budget travellers on Saver (s) and Flexi (f), the business
  -- cabin, and connecting travellers by type
  b_bs real not null, b_bf real not null, b_ls real not null, b_lf real not null, b_us real not null, b_uf real not null,
  b_bb real not null, b_cb real not null, b_cl real not null, b_cu real not null,
  -- booked so far, after this week (route_weeks' running totals at that moment)
  t_be real not null, t_l real not null, t_u real not null, t_b real not null, t_f real not null, t_cx real not null,
  rev_e real not null, rev_f real not null, rev_b real not null, rev_cx real not null,   -- money taken this week
  bid_e real, bid_b real,                -- what a seat was worth: economy, business cabin
  fc_b real, fc_l real, fc_u real,       -- travellers the forecast still expects on the market after this week, by type
  exp_e real,                            -- economy bookings expected by departure
  lost real not null,                    -- travellers turned away this week
  ob real,                               -- settings in force: overbooking (0 off to 1 aggressive)
  saver_days smallint,                   -- Saver closes this many days before departure
  demand_pct smallint,                   -- the forecast moved by hand, in percent
  saver_open boolean not null,
  network    boolean,                    -- network selling on
  by_hand    boolean not null,           -- the flight week had a setting of its own
  policy     text,                       -- the selling way
  primary key (route_id, week, sell_week)
);
-- rows arrive in order of the week of selling and are never changed, so a block-range index finds a span of weeks
create index route_week_history_sell_week on public.route_week_history using brin (sell_week);
alter table public.route_week_history enable row level security;
revoke all on public.route_week_history from anon, authenticated;
grant select on public.route_week_history to authenticated;
create policy read_own on public.route_week_history for select to authenticated
  using (route_id in (select r.id from public.routes r join public.airlines a on a.id = r.airline_id where a.user_id = (select auth.uid())));

-- the last step of a week of selling under the second engine: one row per flight week on sale, and the world's week.
-- It reads the engine's working tables (pg_temp._r2, _b2) and route_weeks as rm_finish left them, and changes nothing
-- the engine reads. A row that is already there is left alone: keeping history must never stop a world.
create or replace function game.rm_history(p_world uuid, p_day int) returns void
language plpgsql set search_path = '' set jit = off as $$
declare
  v_w int := game.week_of(p_day);
  rw public.worlds%rowtype;
begin
  select * into rw from public.worlds where id = p_world;
  insert into public.world_weeks (world_id, week, fare_index, fuel_inr_kg, fx_inr_usd)
  values (p_world, v_w, coalesce(rw.fare_index, 1), rw.fuel_inr_kg, rw.fx_inr_usd)
  on conflict (world_id, week) do nothing;

  insert into public.route_week_history (route_id, week, sell_week, price_s, price_f, price_b, rival_low, fare_min, fare_max,
    seats_e, seats_b, over_e, b_bs, b_bf, b_ls, b_lf, b_us, b_uf, b_bb, b_cb, b_cl, b_cu,
    t_be, t_l, t_u, t_b, t_f, t_cx, rev_e, rev_f, rev_b, rev_cx, bid_e, bid_b, fc_b, fc_l, fc_u, exp_e, lost,
    ob, saver_days, demand_pct, saver_open, network, by_hand, policy)
  select z.route_id, z.week, v_w, round(z.ps)::int, round(z.pf)::int, case when z.sb > 0 then round(z.pb)::int end,
         round(rv.low)::int, round(z.fmin)::int, round(z.fmax)::int,
         z.se, z.sb, greatest(0, z.cap_e - z.se),
         z.g_bs, z.g_bf, z.g_ls, z.g_lf, z.g_us, z.g_uf, z.g_bb, z.g_cxb, z.g_cxl, z.g_cxu,
         x.bk_be, x.bk_l, x.bk_u, x.bk_b, coalesce(x.bk_f, 0), coalesce(x.bk_cx, 0),
         z.rev_e * z.fxm, z.rev_f * z.fxm, z.rev_b * z.fxm, z.rev_cx * z.fxm,
         z.bpe, case when z.sb > 0 then z.bpb end, fc.rb, fc.rl, fc.ru, x.exp_e, z.lost,
         z.ob, z.saver_days, round((z.infl - 1) * 100)::int, z.sopen, z.nw,
         coalesce(wp.policy is not null or wp.overbook is not null or wp.saver_days is not null or wp.fare_min is not null
                  or wp.fare_max is not null or wp.demand_pct is not null, false),
         z.policy
    from pg_temp._r2 z
    join public.route_weeks x on x.route_id = z.route_id and x.week = z.week
    left join (select b.route_id, b.week, sum(b.rb) as rb, sum(b.rl) as rl, sum(b.ru) as ru
                 from pg_temp._b2 b group by b.route_id, b.week) fc on fc.route_id = z.route_id and fc.week = z.week
    left join lateral (select min(case when o.sopen then o.ps else o.pf end) as low
                         from pg_temp._r2 o
                        where o.a = z.a and o.b = z.b and o.week = z.week and o.airline_id <> z.airline_id and o.se > 0) rv on true
    left join public.route_week_plans wp on wp.route_id = z.route_id and wp.week = z.week
  on conflict (route_id, week, sell_week) do nothing;
end $$;
revoke all on function game.rm_history(uuid, int) from public, anon, authenticated;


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
  perform game.rm_history(p_world, p_day);   -- 0054: the week's row for every flight week on sale; reads only what the engine left
end $function$;

-- game.sell_insights
CREATE OR REPLACE FUNCTION game.sell_insights(p_world uuid, p_day integer)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
-- Selling, stage 8 of 8: what works where (0043: moved here unchanged; called in order by its parent)
declare
  rw public.worlds%rowtype;
  g record;
  v_w int := game.week_of(p_day);
  v_h int := game.param('sale_weeks')::int;
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._g;
  -- What works where (0020): the last 13 flown weeks of every route, by kind of sector, how many airlines fly the market
  -- and how the route sold. A cell needs insight_min_routes routes, so no single airline's results can be read off it.
  delete from public.sector_insights where world_id = p_world;
  insert into public.sector_insights (world_id, week, band, shape, strategy, routes, weeks, load, fare_index, rev_index)
  with fw as (
    select x.route_id, x.week, x.strategy, (x.seats_e + x.seats_b)::float8 as seats,
           (x.flown_e + x.flown_b)::float8 as flown, (x.rev_flown_e + x.rev_flown_b)::float8 as rev,
           m.ref_fare::float8 as ref, m.a, m.b, m.km, m.intl
      from public.route_weeks x
      join public.routes r on r.id = x.route_id
      join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
     where x.world_id = p_world and x.flown_e is not null and x.week > v_w - 13 and x.seats_e + x.seats_b > 0 and x.strategy is not null),
  sh as (select a, b, week, count(*) as n from fw group by a, b, week)
  select p_world, v_w,
         case when fw.intl then 'intl' when fw.km < 800 then 'short' when fw.km < 1800 then 'medium' else 'long' end,
         case when sh.n = 1 then 'alone' when sh.n = 2 then 'two' when sh.n <= 4 then 'few' else 'many' end,
         fw.strategy, count(distinct fw.route_id), count(*),
         round((sum(fw.flown) / sum(fw.seats))::numeric, 4),
         round((sum(fw.rev) / nullif(sum(fw.flown * fw.ref), 0))::numeric, 4),
         round((sum(fw.rev) / sum(fw.seats * fw.ref))::numeric, 4)
    from fw join sh on sh.a = fw.a and sh.b = fw.b and sh.week = fw.week
   group by 3, 4, 5
  having count(distinct fw.route_id) >= g.insight_min_routes;

  -- history
  -- 0054: flown flight weeks are kept (they were deleted rm_history_weeks after flying)
  delete from public.market_moves where world_id = p_world and week < v_w - 13;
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
           'selling_way', x.strategy,
           -- 0054: the flight week, week of selling by week of selling (nearest first)
           'history', (select coalesce(jsonb_agg(jsonb_build_object(
                         'weeks_out', h.week - h.sell_week,
                         'business', round((h.b_bs + h.b_bf + h.b_cb)::numeric, 1), 'leisure', round((h.b_ls + h.b_lf + h.b_cl)::numeric, 1),
                         'budget', round((h.b_us + h.b_uf + h.b_cu)::numeric, 1), 'business_cabin', round(h.b_bb::numeric, 1),
                         'flexi', round((h.b_bf + h.b_lf + h.b_uf)::numeric, 1), 'connecting', round((h.b_cb + h.b_cl + h.b_cu)::numeric, 1),
                         'saver', h.price_s, 'flexi_fare', h.price_f, 'business_fare', h.price_b, 'saver_open', h.saver_open,
                         'seat_value', round(h.bid_e::numeric), 'rival_low', h.rival_low, 'turned_away', round(h.lost::numeric, 1),
                         'taken', round((h.rev_e + h.rev_b)::numeric), 'still_expected', round((h.fc_b + h.fc_l + h.fc_u)::numeric),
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
end $function$;
