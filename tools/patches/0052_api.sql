-- ---------- the levers ----------
-- the network's RM levers: policy (applied to every open route; the default for new ones), overbooking and when Saver
-- closes (for every route without its own). A null leaves a lever as it is.
create or replace function public.set_rm_network(p_airline uuid, p_policy text default null, p_overbook text default null,
                                                 p_saver_days int default null) returns void
language plpgsql security definer set search_path = '' as $$
declare rw public.worlds%rowtype;
begin
  rw := game.actor(p_airline, false);
  if rw.status = 'ended' then raise exception 'This season is over'; end if;
  if p_policy is not null and not exists (select 1 from public.rm_strategies where key = p_policy) then
    raise exception 'Choose Fill every seat, Balanced, Top fares or Follow the market'; end if;
  if p_overbook is not null and p_overbook not in ('off', 'careful', 'standard', 'aggressive') then
    raise exception 'Choose Off, Careful, Standard or Aggressive overbooking'; end if;
  if p_saver_days is not null and p_saver_days not in (3, 7, 14, 21) then
    raise exception 'Saver can close 21, 14, 7 or 3 days before departure'; end if;
  insert into public.airline_rm (airline_id, policy, overbook, saver_days)
  values (p_airline, coalesce(p_policy, 'balanced'), coalesce(p_overbook, 'standard'), coalesce(p_saver_days, 7))
  on conflict (airline_id) do update
    set policy = coalesce(p_policy, public.airline_rm.policy), overbook = coalesce(p_overbook, public.airline_rm.overbook),
        saver_days = coalesce(p_saver_days, public.airline_rm.saver_days);
  if p_policy is not null then
    update public.route_plans pl set strategy = p_policy
      from public.routes r where r.id = pl.route_id and r.airline_id = p_airline and r.status = 'open';
  end if;
end $$;

-- a route's own overbooking and Saver closing ('network' clears it back to the network's)
create or replace function public.set_rm_route(p_airline uuid, p_route uuid, p_overbook text default null, p_saver_days int default null)
returns void language plpgsql security definer set search_path = '' as $$
declare rw public.worlds%rowtype;
begin
  rw := game.actor(p_airline, false);
  if rw.status = 'ended' then raise exception 'This season is over'; end if;
  if p_overbook is not null and p_overbook not in ('network', 'off', 'careful', 'standard', 'aggressive') then
    raise exception 'Choose Off, Careful, Standard or Aggressive overbooking'; end if;
  if p_saver_days is not null and p_saver_days not in (0, 3, 7, 14, 21) then
    raise exception 'Saver can close 21, 14, 7 or 3 days before departure'; end if;
  update public.route_plans pl
     set overbook = case when p_overbook is null then pl.overbook when p_overbook = 'network' then null else p_overbook end,
         saver_days = case when p_saver_days is null then pl.saver_days when p_saver_days = 0 then null else p_saver_days end
    from public.routes r where pl.route_id = p_route and r.id = p_route and r.airline_id = p_airline and r.status = 'open';
  if not found then raise exception 'That route is not open'; end if;
end $$;

-- levers for single flight weeks: from week p_from to p_to on one route (or every open route when p_route is null).
-- p_values: policy, overbook, saver_days, fare_min, fare_max, demand_pct; a key set to null clears that lever for those
-- weeks; {"clear": true} clears them all. Only weeks on sale and not yet flown.
create or replace function public.set_rm_weeks(p_airline uuid, p_route uuid, p_from int, p_to int, p_values jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare
  rw public.worlds%rowtype;
  v jsonb := coalesce(p_values, '{}');
  v_first int; v_last int; v_n int; k text;
begin
  rw := game.actor(p_airline, false);
  if rw.status = 'ended' then raise exception 'This season is over'; end if;
  for k in select jsonb_object_keys(v) loop
    if k not in ('policy', 'overbook', 'saver_days', 'fare_min', 'fare_max', 'demand_pct', 'clear') then raise exception 'Unknown lever %', k; end if;
  end loop;
  if v ? 'policy' and v ->> 'policy' is not null and not exists (select 1 from public.rm_strategies where key = v ->> 'policy') then
    raise exception 'Choose Fill every seat, Balanced, Top fares or Follow the market'; end if;
  if v ? 'overbook' and v ->> 'overbook' is not null and v ->> 'overbook' not in ('off', 'careful', 'standard', 'aggressive') then
    raise exception 'Choose Off, Careful, Standard or Aggressive overbooking'; end if;
  if v ? 'saver_days' and v ->> 'saver_days' is not null and (v ->> 'saver_days')::int not in (3, 7, 14, 21) then
    raise exception 'Saver can close 21, 14, 7 or 3 days before departure'; end if;
  if v ? 'demand_pct' and v ->> 'demand_pct' is not null and (v ->> 'demand_pct')::int not between -50 and 100 then
    raise exception 'Demand can be set from -50%% to +100%%'; end if;
  if coalesce((v ->> 'fare_min')::int, 1) <= 0 or coalesce((v ->> 'fare_max')::int, 1) <= 0 then raise exception 'Fares are above zero'; end if;
  if (v ->> 'fare_min')::int >= (v ->> 'fare_max')::int then raise exception 'The fare ceiling must be above the floor'; end if;
  v_first := (rw.game_day + 6) / 7 + 1;   -- the next week of selling: levers count from there
  v_last := v_first + game.param('sale_weeks')::int - 1;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'Choose the weeks'; end if;
  if p_from < v_first or p_to > v_last then raise exception 'Levers can be set for weeks % to %', v_first, v_last; end if;
  if p_route is not null and not exists (select 1 from public.routes r where r.id = p_route and r.airline_id = p_airline and r.status = 'open') then
    raise exception 'That route is not open'; end if;

  if coalesce((v ->> 'clear')::boolean, false) then
    delete from public.route_week_plans wp using public.routes r
     where wp.route_id = r.id and r.airline_id = p_airline and (p_route is null or r.id = p_route) and wp.week between p_from and p_to;
    get diagnostics v_n = row_count;
    return v_n;
  end if;
  if exists (select 1 from public.route_week_plans wp join public.routes r on r.id = wp.route_id
              where r.airline_id = p_airline and (p_route is null or r.id = p_route) and wp.week between p_from and p_to
                and coalesce(case when v ? 'fare_max' then (v ->> 'fare_max')::int else wp.fare_max end, 2147483647)
                    <= coalesce(case when v ? 'fare_min' then (v ->> 'fare_min')::int else wp.fare_min end, 0)) then
    raise exception 'The fare ceiling must be above the floor';
  end if;
  insert into public.route_week_plans (route_id, week, policy, overbook, saver_days, fare_min, fare_max, demand_pct, set_day)
  select r.id, w.w, v ->> 'policy', v ->> 'overbook', (v ->> 'saver_days')::int, (v ->> 'fare_min')::int, (v ->> 'fare_max')::int,
         (v ->> 'demand_pct')::int, rw.game_day
    from public.routes r cross join generate_series(p_from, p_to) w(w)
   where r.airline_id = p_airline and r.status = 'open' and (p_route is null or r.id = p_route)
  on conflict (route_id, week) do update set
    policy = case when v ? 'policy' then excluded.policy else public.route_week_plans.policy end,
    overbook = case when v ? 'overbook' then excluded.overbook else public.route_week_plans.overbook end,
    saver_days = case when v ? 'saver_days' then excluded.saver_days else public.route_week_plans.saver_days end,
    fare_min = case when v ? 'fare_min' then excluded.fare_min else public.route_week_plans.fare_min end,
    fare_max = case when v ? 'fare_max' then excluded.fare_max else public.route_week_plans.fare_max end,
    demand_pct = case when v ? 'demand_pct' then excluded.demand_pct else public.route_week_plans.demand_pct end,
    set_day = excluded.set_day;
  get diagnostics v_n = row_count;
  -- a week left with no levers of its own goes back to the route's
  delete from public.route_week_plans wp using public.routes r
   where wp.route_id = r.id and r.airline_id = p_airline and wp.week between p_from and p_to
     and wp.policy is null and wp.overbook is null and wp.saver_days is null and wp.fare_min is null and wp.fare_max is null and wp.demand_pct is null;
  return v_n;
end $$;

-- ---------- what a flight week shows ----------
-- every variable of one flight week of the airline's route: seats, overbooking, bookings by product and traveller
-- type, fares now and when Saver closes, the bid prices, what it expects by departure, spill so far, the levers in
-- force and where each comes from, the rivals' open fares that week, and the booking curve (seats sold by weeks before
-- the flight week) against the forecast and the route's own past weeks
create or replace function public.rm_week(p_airline uuid, p_route uuid, p_week int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  rw public.worlds%rowtype;
  x public.route_weeks%rowtype;
  r public.routes%rowtype;
  pl public.route_plans%rowtype;
  wp public.route_week_plans%rowtype;
  net public.airline_rm%rowtype;
  m public.markets%rowtype;
  v_h int := game.param('sale_weeks')::int;
  v_now int; v_n int; v_sold numeric; v_cap numeric; v_curve jsonb; v_past jsonb; v_rivals jsonb; v_ns float8;
begin
  select w.* into rw from public.worlds w join public.airlines a on a.world_id = w.id where a.id = p_airline;
  if not exists (select 1 from public.airlines a where a.id = p_airline and (a.user_id = auth.uid() or game.is_server())) then
    raise exception 'Not your airline'; end if;
  select * into r from public.routes where id = p_route and airline_id = p_airline;
  if not found then raise exception 'Not your route'; end if;
  select * into x from public.route_weeks where route_id = p_route and week = p_week;
  if not found then raise exception 'That week is not on sale'; end if;
  select * into pl from public.route_plans where route_id = p_route;
  select * into wp from public.route_week_plans where route_id = p_route and week = p_week;
  select * into net from public.airline_rm where airline_id = p_airline;
  select * into m from public.markets where a = least(r.origin, r.dest) and b = greatest(r.origin, r.dest);
  v_now := (rw.game_day + 6) / 7;   -- the last week of selling
  v_n := p_week - v_now;
  v_sold := x.bk_be + x.bk_l + x.bk_u + x.bk_b;
  v_ns := (m.n_biz * game.param('noshow_biz') + m.n_lei * game.param('noshow_lei') + m.n_bud * game.param('noshow_bud'))
          / nullif(m.n_biz + m.n_lei + m.n_bud, 0);

  -- the forecast: what is sold now plus what it still expects, spread over the weeks left by the market's booking curve
  -- (business late, leisure about five weeks out, visiting friends earlier)
  with k as (select n, (n + 0.5)::float8 as xx from generate_series(0, v_h - 1) n),
  raw as (select n, xx ^ game.param('book_shape_biz') * exp(greatest(-300, least(300, -xx / game.param('book_scale_biz')))) * m.n_biz as b,
                 xx ^ game.param('book_shape_lei') * exp(greatest(-300, least(300, -xx / game.param('book_scale_lei')))) * m.n_lei as l,
                 xx ^ game.param('book_shape_bud') * exp(greatest(-300, least(300, -xx / game.param('book_scale_bud')))) * m.n_bud as u from k),
  sh as (select n, (b + l + u) / sum(b + l + u) over () as s from raw),
  cum as (select n, sum(s) over (order by n desc) as d from sh)   -- share decided by n weeks before
  select jsonb_agg(case when c.n > v_n then null
                        else round((v_sold + greatest(0, coalesce(x.exp_e, v_sold) - (x.bk_be + x.bk_l + x.bk_u))
                                     * (c.d - c0.d) / nullif(1 - c0.d, 0))::numeric, 1) end order by c.n)
    into v_curve
    from cum c cross join (select coalesce((select d from cum where n = greatest(0, v_n)), 1) as d) c0;
  -- the route's own past weeks: share of seats sold by each week before, averaged over its last 13 flown weeks
  select jsonb_agg(z.avg order by z.i) into v_past
    from (select u.i, round(avg(u.v / nullif(y.seats_e + y.seats_b, 0))::numeric, 3) as avg
            from public.route_weeks y cross join lateral unnest(y.sold_n) with ordinality u(v, i)
           where y.route_id = p_route and y.flown_e is not null and y.week >= p_week - 200 and y.sold_n is not null
             and y.week in (select week from public.route_weeks where route_id = p_route and flown_e is not null order by week desc limit 13)
           group by u.i) z;
  -- the rivals' open fares that week (public: anyone can shop them)
  select coalesce(jsonb_agg(jsonb_build_object('airline', al.name, 'code', al.code, 'computer', al.is_ai,
           'fare', case when y.saver_open is false then y.price_f else y.price_e end, 'business', y.price_b, 'flights', y.trips)
           order by al.code), '[]')
    into v_rivals
    from public.route_weeks y join public.routes ro on ro.id = y.route_id join public.airlines al on al.id = y.airline_id
   where y.world_id = rw.id and y.week = p_week and y.airline_id <> p_airline and y.seats_e > 0
     and least(ro.origin, ro.dest) = m.a and greatest(ro.origin, ro.dest) = m.b;

  return jsonb_build_object(
    'week', p_week, 'weeks_out', v_n, 'first_day', (p_week - 1) * 7 + 1, 'flown', x.flown_e is not null,
    'flights', x.trips, 'seats_e', x.seats_e, 'seats_b', x.seats_b, 'overbook_seats', x.ob_e,
    'sold', jsonb_build_object('economy', round(x.bk_be + x.bk_l + x.bk_u, 1), 'business_cabin', round(x.bk_b, 1),
        'flexi', round(coalesce(x.bk_f, 0), 1), 'saver', round(x.bk_be + x.bk_l + x.bk_u - coalesce(x.bk_f, 0), 1),
        'business_travellers', round(x.bk_be + x.bk_b, 1), 'leisure', round(x.bk_l, 1), 'visiting_friends', round(x.bk_u, 1),
        'connections', round(x.bk_cx + x.bk_cxb, 1), 'last_week', round(x.sold_wk, 1)),
    'revenue', round(x.rev_e + x.rev_b), 'avg_fare', round((x.rev_e + x.rev_b) / nullif(v_sold, 0)),
    'fares', jsonb_build_object('saver', x.price_e, 'flexi', x.price_f, 'business', x.price_b, 'saver_open', x.saver_open,
        'reference', round(m.ref_fare * coalesce(rw.fare_index, 1))),
    'bid', jsonb_build_object('economy', round(coalesce(x.bid_e, 0)), 'business', round(coalesce(x.bid_b, 0))),
    'expected_economy', x.exp_e, 'spill', round(x.spill, 1), 'spoil', x.spoil, 'noshow_share', round(v_ns::numeric, 3),
    'levers', jsonb_build_object(
        'policy', coalesce(wp.policy, pl.strategy), 'policy_from', case when wp.policy is not null then 'week' else 'route' end,
        'overbook', coalesce(wp.overbook, pl.overbook, net.overbook, 'standard'),
        'overbook_from', case when wp.overbook is not null then 'week' when pl.overbook is not null then 'route' else 'network' end,
        'saver_days', coalesce(wp.saver_days, pl.saver_days, net.saver_days, 7),
        'saver_days_from', case when wp.saver_days is not null then 'week' when pl.saver_days is not null then 'route' else 'network' end,
        'fare_min', wp.fare_min, 'fare_max', wp.fare_max, 'demand_pct', coalesce(wp.demand_pct, 0)),
    'rivals', v_rivals,
    'curve', jsonb_build_object('sold', coalesce(to_jsonb(x.sold_n), '[]'), 'fare', coalesce(to_jsonb(x.price_n), '[]'),
        'bid', coalesce(to_jsonb(x.bid_n), '[]'), 'forecast', coalesce(v_curve, '[]'), 'past_share', coalesce(v_past, '[]')));
end $$;

-- ---------- alerts ----------
-- flight weeks worth a look, for Home and the route: sold out with two or more weeks to go (the fare was too low:
-- later travellers would have paid more), selling well ahead of the route's usual curve (room to raise fares), or well
-- behind it close to departure (seats likely to fly empty). The usual curve: the route's last 13 flown weeks.
create or replace function public.rm_alerts(p_airline uuid, p_route uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  rw public.worlds%rowtype;
  v_last int; v_out jsonb;
begin
  select w.* into rw from public.worlds w join public.airlines a on a.world_id = w.id where a.id = p_airline;
  if not exists (select 1 from public.airlines a where a.id = p_airline and (a.user_id = auth.uid() or game.is_server())) then
    raise exception 'Not your airline'; end if;
  v_last := (rw.game_day + 6) / 7;   -- the last week of selling
  with usual as (
    select y.route_id, u.i::int - 1 as n, avg(u.v / nullif(y.seats_e + y.seats_b, 0)) as share
      from (select x.route_id, x.seats_e, x.seats_b, x.sold_n, row_number() over (partition by x.route_id order by x.week desc) as k
              from public.route_weeks x
             where x.airline_id = p_airline and x.flown_e is not null and x.sold_n is not null and (p_route is null or x.route_id = p_route)) y
      cross join lateral unnest(y.sold_n) with ordinality u(v, i)
     where y.k <= 13 and u.v is not null
     group by y.route_id, u.i),
  wk as (
    select x.route_id, x.week, x.week - v_last as n, (x.seats_e + x.seats_b)::float8 as seats,
           (x.seats_e + coalesce(x.ob_e, 0) + x.seats_b)::float8 as cap,
           (x.bk_be + x.bk_l + x.bk_u + x.bk_b)::float8 as sold, us.share,
           case when x.saver_open is false then x.price_f else x.price_e end as fare
      from public.route_weeks x left join usual us on us.route_id = x.route_id and us.n = x.week - v_last
     where x.airline_id = p_airline and x.flown_e is null and x.week > v_last and x.seats_e > 0
       and (p_route is null or x.route_id = p_route)),
  al as (
    select wk.*, case
      when wk.n >= 2 and wk.sold >= 0.97 * wk.cap then 'sold_out_early'
      when wk.share is not null and wk.n <= 12 and wk.sold / wk.seats > wk.share + 0.15 then 'ahead'
      when wk.share is not null and wk.n <= 6 and wk.sold / wk.seats < wk.share - 0.15 then 'behind' end as kind
      from wk)
  select coalesce(jsonb_agg(jsonb_build_object('route_id', z.route_id, 'origin', z.origin, 'dest', z.dest, 'week', z.week,
           'weeks_out', z.n, 'kind', z.kind, 'sold', round(z.sold::numeric), 'seats', round(z.seats::numeric),
           'usual', round((z.share * z.seats)::numeric), 'fare', z.fare) order by z.o, z.week), '[]')
    into v_out
    from (select al.*, r.origin, r.dest, case al.kind when 'sold_out_early' then 0 when 'behind' then 1 else 2 end as o
            from al join public.routes r on r.id = al.route_id where al.kind is not null
           order by case al.kind when 'sold_out_early' then 0 when 'behind' then 1 else 2 end, al.week limit 40) z;
  return v_out;
end $$;

-- ---------- previews ----------
-- seats on sale for some markets and weeks (the select of game.sell_seats, read-only), for rm_preview
create or replace function game.rm_cap(p_world uuid, p_w0 int, p_w1 int, p_markets text[]) returns void
language plpgsql set search_path = '' as $$
begin
  drop table if exists pg_temp._cap;
  create temp table _cap on commit drop as
  select r.id as route_id, wk.w as week, r.airline_id, m.a, m.b,
         sum(ro.weekly_trips)::float8 as trips,
         sum(ro.weekly_trips * ac.seats_econ)::float8 as seats_e, sum(ro.weekly_trips * ac.seats_biz)::float8 as seats_b,
         coalesce(sum(ro.weekly_trips * ac.seats_econ * (ac.econ_pitch - 28) / 6.0) / nullif(sum(ro.weekly_trips * ac.seats_econ), 0), 0)::float8 as comf_e,
         coalesce(sum(ro.weekly_trips * ac.seats_biz * case when t.biz_kind = 'lieflat' then 2.6 else 1.6 + (ac.biz_pitch - 36) / 12.0 end)
                  / nullif(sum(ro.weekly_trips * ac.seats_biz), 0), 0)::float8 as comf_b,
         (sum(ro.weekly_trips * (m.km::numeric / t.cruise_kmh + t.block_offset_h)) / sum(ro.weekly_trips))::float8 as block_h
    from public.routes r
    join public.airlines al on al.id = r.airline_id and al.status = 'active'
    join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
    cross join generate_series(p_w0, p_w1) wk(w)
    join public.rotations ro on ro.route_id = r.id
    join public.aircraft ac on ac.id = ro.aircraft_id and ac.airline_id = r.airline_id
         and ac.status in ('active', 'grounded', 'refit', 'delivering') and coalesce(ac.available_day, 0) <= (wk.w - 1) * 7 + 1
    join public.aircraft_types t on t.id = ac.type_id
   where r.world_id = p_world and r.status = 'open' and (p_markets is null or m.a || '-' || m.b = any (p_markets))
     and greatest(r.first_flight_day, al.first_flight_day) <= (wk.w - 1) * 7 + 1
   group by r.id, wk.w, r.airline_id, m.a, m.b;
end $$;

-- E[max(0, X)] for X normal with mean p_mu and spread p_sd (travellers who cannot board)
create or replace function game.rm_excess(p_mu float8, p_sd float8) returns float8
language sql immutable set search_path = '' as $$
  select greatest(0, p_mu * (1 / (1 + exp(greatest(-300, least(300, least(600, -1.702 * p_mu / p_sd)))))) + p_sd * exp(greatest(-300, least(300, -0.5 * (p_mu / p_sd) ^ 2))) / sqrt(2 * pi()))
$$;

-- What each set of levers would bring, sold forward from today to departure with the engine itself (rivals pricing as
-- they do, the airline's own expected demand, no swing or gems). Scope: one flight week (p_week), the route's next 8
-- flight weeks (p_route, no week) or the next 4 of every route (neither). p_options: up to 5 lever sets (policy,
-- overbook, saver_days, fare_min, fare_max, demand_pct); an empty set is the levers as they are. Each answer: seats,
-- sold, load, revenue, average fare, spill (turned away), spoil (seats flown empty), bumped travellers and their
-- compensation, all for the airline's flight weeks in scope. Seats and travellers each way (as the route's flight weeks
-- show them); revenue, compensation and net both ways (the money). New connecting travellers are left out (those
-- already sold count).
create or replace function public.rm_preview(p_airline uuid, p_route uuid, p_week int, p_options jsonb) returns jsonb
language plpgsql security definer set search_path = '' set jit = 'off' as $$
declare
  rw public.worlds%rowtype;
  g record;
  v_v0 int; v_w0 int; v_w1 int; v_w int; v_k int; v_near int := game.param('rm_near_weeks')::int;
  v_days int := greatest(1, least(7, game.param('rm_preview_days')::int));
  v_markets text[]; v_out jsonb := '[]'; o jsonb; v_i int := 0; d int; v_res jsonb;
begin
  rw := game.actor(p_airline, false);
  if jsonb_typeof(p_options) <> 'array' or jsonb_array_length(p_options) not between 1 and 5 then raise exception 'Compare one to five choices'; end if;
  if p_route is not null and not exists (select 1 from public.routes r where r.id = p_route and r.airline_id = p_airline and r.status = 'open') then
    raise exception 'That route is not open'; end if;
  v_v0 := (rw.game_day + 6) / 7 + 1;   -- the next week of selling
  if p_week is not null then
    if p_route is null then raise exception 'Choose the route'; end if;
    v_w0 := p_week; v_w1 := p_week;
  elsif p_route is not null then v_w0 := v_v0; v_w1 := v_v0 + 7;
  else v_w0 := v_v0; v_w1 := v_v0 + 3; end if;
  if v_w0 < v_v0 or v_w1 > v_v0 + game.param('sale_weeks')::int - 1 then raise exception 'That week is not on sale yet'; end if;
  for o in select value from jsonb_array_elements(p_options) loop
    if jsonb_typeof(o) <> 'object' then raise exception 'Each choice is a set of levers'; end if;
    if o ->> 'policy' is not null and not exists (select 1 from public.rm_strategies where key = o ->> 'policy') then
      raise exception 'Choose Fill every seat, Balanced, Top fares or Follow the market'; end if;
    if o ->> 'overbook' is not null and o ->> 'overbook' not in ('off', 'careful', 'standard', 'aggressive') then
      raise exception 'Choose Off, Careful, Standard or Aggressive overbooking'; end if;
    if o ->> 'saver_days' is not null and (o ->> 'saver_days')::int not in (3, 7, 14, 21) then
      raise exception 'Saver can close 21, 14, 7 or 3 days before departure'; end if;
    if o ->> 'demand_pct' is not null and (o ->> 'demand_pct')::int not between -50 and 100 then
      raise exception 'Demand can be set from -50%% to +100%%'; end if;
  end loop;
  select array_agg(distinct m.a || '-' || m.b) into v_markets
    from public.routes r join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest)
   where r.airline_id = p_airline and r.status = 'open' and (p_route is null or r.id = p_route);
  if v_markets is null then return '[]'; end if;

  perform game.sell_g(rw.id);
  select * into g from pg_temp._g;
  drop table if exists pg_temp._po;
  create temp table _po (opt int, route_id uuid, week int, seats float8, sold float8, rev float8, spill float8, spoil float8,
                         bumped float8, comp float8) on commit drop;

  perform game.rm_cap(rw.id, v_w0, v_w1, v_markets);
  for o in select value from jsonb_array_elements(p_options) loop
    perform game.rm_setup(rw.id, (v_v0 - 1) * 7 + 1);
    -- only the markets and weeks in scope (with every airline on them)
    delete from pg_temp._r2 z where not exists (
      select 1 from pg_temp._r2 y where y.airline_id = p_airline and y.a = z.a and y.b = z.b and y.week = z.week
        and (p_route is null or y.route_id = p_route));
    delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
    -- this choice's levers on the airline's flight weeks in scope
    update pg_temp._r2 r set
      policy = coalesce(o ->> 'policy', r.policy),
      bpm = coalesce(s.bp_mult, r.bpm), mkm = coalesce(s.markup_mult, r.mkm), lo = coalesce(s.lo2, r.lo), hi = coalesce(s.hi2, r.hi), gap = coalesce(s.follow_gap, r.gap),
      ob = case when o ->> 'overbook' is not null then game.param('rm_ob_' || (o ->> 'overbook'))::float8 else r.ob end,
      saver_days = coalesce((o ->> 'saver_days')::int, r.saver_days),
      fmin = case when o ? 'fare_min' then (o ->> 'fare_min')::float8 else r.fmin end,
      fmax = case when o ? 'fare_max' then (o ->> 'fare_max')::float8 else r.fmax end,
      infl = case when o ? 'demand_pct' then 1 + coalesce((o ->> 'demand_pct')::float8, 0) / 100 else r.infl end
      from (select 1) one left join public.rm_strategies s on s.key = o ->> 'policy'
     where r.airline_id = p_airline and (p_route is null or r.route_id = p_route);
    update pg_temp._r2 set cap_e = se * (1 + ob * nse), cap_b = sb * (1 + ob * nsb);
    update pg_temp._r2 set re = greatest(0, cap_e - s_e), rb = greatest(0, cap_b - s_b);

    -- sell each week until the flight weeks fly
    for v_w in v_v0..v_w1 loop
      update pg_temp._r2 set n = week - v_w;
      update pg_temp._m2 set n = week - v_w;
      perform game.rm_arrivals(false);
      perform game.rm_bands();
      v_k := case when exists (select 1 from pg_temp._r2 where n < v_near) then v_days else 1 end;
      update pg_temp._r2 set dw = 7.0 / v_k;
      for d in 0..v_k - 1 loop
        update pg_temp._r2 set sopen = (week - 1) * 7 + 1 - ((v_w - 1) * 7 + 1 + d * 7 / v_k) >= saver_days;
        perform game.rm_attract();
        perform game.rm_price(d * 7 / v_k, true, d = 0);   -- the wide fare search on a week's first slice, as the engine
        perform game.rm_attract();
        perform game.rm_book();
      end loop;
      -- the flight weeks flying this week: the airline's outcome (no-shows as expected; the travellers who cannot board
      -- when everyone shows up, from the spread of no-shows)
      insert into pg_temp._po (opt, route_id, week, seats, sold, rev, spill, spoil, bumped, comp)
      select v_i, r.route_id, r.week, r.se + r.sb, f.sold_e + f.sold_b,
             f.rev_e + f.rev_b - z.be * f.fe - z.bb * f.fb, r.lost + coalesce(x.spill, 0),
             greatest(0, r.se + r.sb - (f.sold_e - f.ns_e - z.be) - (f.sold_b - f.ns_b - z.bb)), z.be + z.bb,
             z.be * (g.denied_comp_inr + g.denied_fare_mult * f.fe) + z.bb * (g.denied_comp_inr + g.denied_fare_mult * f.fb)
        from pg_temp._r2 r
        join public.route_weeks x on x.route_id = r.route_id and x.week = r.week
        cross join lateral (select r.s_e + r.g_bs + r.g_bf + r.g_ls + r.g_lf + r.g_us + r.g_uf + r.g_cxb + r.g_cxl + r.g_cxu as sold_e,
                                   r.s_b + r.g_bb as sold_b,
                                   x.rev_e + r.rev_e * r.fxm as rev_e, x.rev_b + r.rev_b * r.fxm as rev_b) f0
        cross join lateral (select f0.*, f0.sold_e * r.nse as ns_e, f0.sold_b * r.nsb as ns_b,
                                   coalesce(f0.rev_e / nullif(f0.sold_e, 0), 0) as fe, coalesce(f0.rev_b / nullif(f0.sold_b, 0), 0) as fb) f
        -- those who cannot board: E[max(0, sold - no-shows - seats)], no-shows swinging week to week as the engine's
        cross join lateral (select game.rm_excess(f.sold_e - f.ns_e - r.se, greatest(0.5, g.noshow_week_sd * f.ns_e)) as be,
                                   game.rm_excess(f.sold_b - f.ns_b - r.sb, greatest(0.5, g.noshow_week_sd * f.ns_b)) as bb) z
       where r.airline_id = p_airline and r.week = v_w and (p_route is null or r.route_id = p_route);
      delete from pg_temp._r2 where week <= v_w;
      delete from pg_temp._m2 where week <= v_w;
      exit when not exists (select 1 from pg_temp._r2);
    end loop;
    v_i := v_i + 1;
  end loop;

  select coalesce(jsonb_agg(jsonb_build_object('option', p.opt, 'levers', p_options -> p.opt,
           'seats', round(p.seats), 'sold', round(p.sold), 'load', round((p.sold - p.bumped) / nullif(p.seats, 0), 3),
           'avg_fare', round(p.rev / nullif(p.sold - p.bumped, 0)), 'spill', round(p.spill), 'spoil', round(p.spoil),
           'bumped', round(p.bumped, 1),
           'revenue', round(2 * p.rev), 'compensation', round(2 * p.comp), 'net', round(2 * (p.rev - p.comp))) order by p.opt), '[]')
    into v_res
    from (select opt, sum(seats)::numeric as seats, sum(sold)::numeric as sold, sum(rev)::numeric as rev, sum(spill)::numeric as spill,
                 sum(spoil)::numeric as spoil, sum(bumped)::numeric as bumped, sum(comp)::numeric as comp from pg_temp._po group by opt) p;
  return jsonb_build_object('weeks', jsonb_build_array(v_w0, v_w1), 'options', v_res);
end $$;

revoke all on function public.set_rm_network(uuid, text, text, int), public.set_rm_route(uuid, uuid, text, int),
  public.set_rm_weeks(uuid, uuid, int, int, jsonb), public.rm_week(uuid, uuid, int), public.rm_preview(uuid, uuid, int, jsonb),
  public.rm_alerts(uuid, uuid) from public, anon;
grant execute on function public.set_rm_network(uuid, text, text, int), public.set_rm_route(uuid, uuid, text, int),
  public.set_rm_weeks(uuid, uuid, int, int, jsonb), public.rm_week(uuid, uuid, int), public.rm_preview(uuid, uuid, int, jsonb),
  public.rm_alerts(uuid, uuid) to authenticated, service_role;
revoke all on function game.sell_g(uuid), game.rm_cap(uuid, int, int, text[]), game.rm_excess(float8, float8) from public, anon, authenticated;
