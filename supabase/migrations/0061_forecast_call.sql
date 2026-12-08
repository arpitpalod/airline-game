-- Migration 0061 (spec 14.49; the pricing rebuild of section 21, stage 3, second merge): the CEO's chair gets its picture
-- and its call. Flight weeks are picked on a calendar, several at once; the forecast for them can be moved by hand, and
-- before it is set the airline sees the money both ways (principle 10).
--
-- No rule changes: the forecast lever itself is 0052's (route_week_plans.demand_pct). New here: three reads and one
-- way to set it for a list of weeks.
--
--   public.chair_weeks(airline, route)          the flight weeks on sale: seats, sold, fare, the usual share sold by now,
--                                               whether a week is worth a look, any forecast set by hand
--   public.chair_picture(airline, route, weeks) the chosen weeks' bookings and fare by weeks before they fly
--   public.lever_quote(airline, route, weeks, pct)
--                                               the forecast moved by pct on those weeks, sold forward by the engine in
--                                               four cases: left alone or moved, and the travellers coming as autopilot
--                                               expects or as the moved forecast says
--   public.set_forecast(airline, route, weeks, pct)   sets it (0 puts the weeks back on autopilot)

create or replace function public.chair_weeks(p_airline uuid, p_route uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare a public.airlines%rowtype; r public.routes%rowtype; v_last int; v_out jsonb;
begin
  select * into a from public.airlines where id = p_airline;
  if not found or not coalesce(a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin), false) then
    raise exception 'Not your airline'; end if;
  select * into r from public.routes where id = p_route and airline_id = p_airline;
  if not found then raise exception 'Not your route'; end if;
  select (w.game_day + 6) / 7 into v_last from public.worlds w where w.id = a.world_id;   -- the last week of selling

  with
  -- the share of seats sold by weeks before departure, over the route's last 13 flown flight weeks
  usual as (
    select h.week - h.sell_week as n, avg((h.t_be + h.t_l + h.t_u + h.t_b) / nullif(h.seats_e + h.seats_b, 0))::float8 as share
      from public.route_week_history h
     where h.route_id = p_route and h.week - h.sell_week >= 0
       and h.week in (select x.week from public.route_weeks x where x.route_id = p_route and x.flown_e is not null order by x.week desc limit 13)
     group by 1),
  wk as (
    select x.week, x.week - v_last as n, (x.seats_e + x.seats_b)::float8 as seats,
           (x.seats_e + coalesce(x.ob_e, 0) + x.seats_b)::float8 as cap,
           (x.bk_be + x.bk_l + x.bk_u + x.bk_b)::float8 as sold, us.share,
           case when x.saver_open is false then x.price_f else x.price_e end as fare, wp.demand_pct as pct
      from public.route_weeks x
      left join usual us on us.n = x.week - v_last
      left join public.route_week_plans wp on wp.route_id = x.route_id and wp.week = x.week
     where x.route_id = p_route and x.flown_e is null and x.week > v_last and x.seats_e > 0
       and r.status = 'open')   -- a closed route has no week to decide on
  select jsonb_build_object(
      'week_now', v_last,
      'pricing', coalesce((select n.pricing from public.airline_rm n where n.airline_id = p_airline), 'autopilot'),
      'usual', coalesce((select jsonb_agg(jsonb_build_object('n', u.n, 'share', round(u.share::numeric, 4)) order by u.n) from usual u), '[]'::jsonb),
      'weeks', coalesce((select jsonb_agg(jsonb_build_object('week', wk.week, 'n', wk.n, 'seats', round(wk.seats::numeric), 'sold', round(wk.sold::numeric),
                 'fare', wk.fare, 'usual', round(wk.share::numeric, 4), 'pct', wk.pct,
                 -- worth a look: the rules of 0052's flight weeks to look at
                 'kind', case when wk.n >= 2 and wk.sold >= 0.97 * wk.cap then 'sold_out_early'
                              when wk.share is not null and wk.n <= 12 and wk.sold / wk.seats > wk.share + 0.15 then 'ahead'
                              when wk.share is not null and wk.n <= 6 and wk.sold / wk.seats < wk.share - 0.15 then 'behind' end) order by wk.week)
                 from wk), '[]'::jsonb))
    into v_out;
  return v_out;
end $$;

create or replace function public.chair_picture(p_airline uuid, p_route uuid, p_weeks int[]) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare a public.airlines%rowtype; v_k int; v_out jsonb;
begin
  select * into a from public.airlines where id = p_airline;
  if not found or not coalesce(a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin), false) then
    raise exception 'Not your airline'; end if;
  if not exists (select 1 from public.routes r where r.id = p_route and r.airline_id = p_airline) then raise exception 'Not your route'; end if;
  select count(distinct w) into v_k from unnest(p_weeks) w;
  if coalesce(v_k, 0) not between 1 and 12 then raise exception 'Choose one to twelve flight weeks'; end if;
  -- by weeks before the flight week, where every chosen week has been on sale that long
  select coalesce(jsonb_agg(jsonb_build_object('n', z.n, 'share', round(z.share::numeric, 4), 'fare', round(z.fare)) order by z.n desc), '[]'::jsonb)
    into v_out
    from (select h.week - h.sell_week as n,
                 (sum(h.t_be + h.t_l + h.t_u + h.t_b) / nullif(sum(h.seats_e + h.seats_b), 0))::float8 as share,
                 avg(case when h.saver_open then h.price_s else h.price_f end)::numeric as fare
            from public.route_week_history h
           where h.route_id = p_route and h.week = any (p_weeks) and h.week - h.sell_week >= 0
           group by 1 having count(*) = v_k) z;
  return v_out;
end $$;

create or replace function public.set_forecast(p_airline uuid, p_route uuid, p_weeks int[], p_pct int) returns int
language plpgsql security definer set search_path to '' as $$
declare w int; v_n int := 0;
begin
  if p_route is null then raise exception 'Choose the route'; end if;
  if p_weeks is null or (select count(distinct x) from unnest(p_weeks) x) not between 1 and 12 then raise exception 'Choose one to twelve flight weeks'; end if;
  if p_pct is null or p_pct not between -50 and 100 then raise exception 'The forecast can move from -50%% to +100%%'; end if;
  if exists (select 1 from public.airline_rm n where n.airline_id = p_airline and n.pricing = 'list') then
    raise exception 'Fares are on the price list: let autopilot move them first'; end if;
  -- set_rm_weeks checks the owner, the route and that each week is on sale
  for w in select distinct x from unnest(p_weeks) x order by 1 loop
    perform public.set_rm_weeks(p_airline, p_route, w, w, jsonb_build_object('demand_pct', nullif(p_pct, 0)));
    v_n := v_n + 1;
  end loop;
  return v_n;
end $$;

-- public.lever_quote, from public.rm_preview as it stands
CREATE OR REPLACE FUNCTION public.lever_quote(p_airline uuid, p_route uuid, p_weeks integer[], p_pct integer)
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
  v_c int; v_f float8; v_km float8;
begin
  rw := game.actor(p_airline, false);
  if p_route is null then raise exception 'Choose the route'; end if;
  if p_weeks is null or (select count(distinct x) from unnest(p_weeks) x) not between 1 and 12 then raise exception 'Choose one to twelve flight weeks'; end if;
  if p_pct is null or p_pct = 0 or p_pct not between -50 and 100 then raise exception 'The forecast can move from -50%% to +100%%'; end if;
  if exists (select 1 from public.airline_rm n where n.airline_id = p_airline and n.pricing = 'list') then
    raise exception 'Fares are on the price list: let autopilot move them first'; end if;
  if p_route is not null and not exists (select 1 from public.routes r where r.id = p_route and r.airline_id = p_airline and r.status = 'open') then
    raise exception 'That route is not open'; end if;
  v_v0 := (rw.game_day + 6) / 7 + 1;   -- the next week of selling
  select min(x), max(x) into v_w0, v_w1 from unnest(p_weeks) x;
  if v_w0 < v_v0 or v_w1 > v_v0 + game.param('sale_weeks')::int - 1 then raise exception 'That week is not on sale yet'; end if;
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
  loop
    perform game.rm_setup(rw.id, (v_v0 - 1) * 7 + 1);
    -- only the markets and weeks in scope (with every airline on them)
    delete from pg_temp._r2 z where not exists (
      select 1 from pg_temp._r2 y where y.airline_id = p_airline and y.a = z.a and y.b = z.b and y.week = z.week
        and (p_route is null or y.route_id = p_route));
    delete from pg_temp._r2 where not (week = any (p_weeks));
    delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
    -- The four cases sell side by side in this one run, each on week numbers of its own (case k: the week + 1000 k;
    -- the engine's steps use a flight week only as a key, and its weeks to go from n). Case 0: the forecast left as
    -- it stands, the travellers as autopilot expects. 1: the forecast moved, travellers as expected. 2: left as it
    -- stands, the travellers as the moved forecast says. 3: moved, and they come as it says.
    for v_c in 1..3 loop
      drop table if exists pg_temp._rk;
      drop table if exists pg_temp._mk;
      create temp table _rk on commit drop as select * from pg_temp._r2 where week < 1000;
      create temp table _mk on commit drop as select * from pg_temp._m2 where week < 1000;
      update pg_temp._rk set week = week + 1000 * v_c;
      update pg_temp._mk set week = week + 1000 * v_c;
      insert into pg_temp._r2 select * from pg_temp._rk;
      insert into pg_temp._m2 select * from pg_temp._mk;
    end loop;
    update pg_temp._r2 r set infl = 1 + p_pct / 100.0
     where r.airline_id = p_airline and r.route_id = p_route and r.week / 1000 in (1, 3);
    -- what the market really does in cases 2 and 3: the travellers still to come are scaled, and every airline's
    -- forecast is scaled back, so each believes what it believed (the airline's own moved forecast is then right)
    v_f := 1 + p_pct / 100.0;
    update pg_temp._m2 set tb = tb * v_f, tl = tl * v_f, tu = tu * v_f where week / 1000 in (2, 3);
    update pg_temp._r2 set infl = infl / v_f where week / 1000 in (2, 3);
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
        perform game.rm_attract();
        perform game.rm_book();
      end loop;
      -- the flight weeks flying this week: the airline's outcome (no-shows as expected; the travellers who cannot board
      -- when everyone shows up, from the spread of no-shows)
      insert into pg_temp._po (opt, route_id, week, seats, sold, rev, spill, spoil, bumped, comp)
      select r.week / 1000, r.route_id, r.week % 1000, r.se + r.sb, f.sold_e + f.sold_b,
             f.rev_e + f.rev_b - z.be * f.fe - z.bb * f.fb, r.lost + coalesce(x.spill, 0),
             greatest(0, r.se + r.sb - (f.sold_e - f.ns_e - z.be) - (f.sold_b - f.ns_b - z.bb)), z.be + z.bb,
             z.be * (g.denied_comp_inr + g.denied_fare_mult * f.fe) + z.bb * (g.denied_comp_inr + g.denied_fare_mult * f.fb)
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
       where r.airline_id = p_airline and r.week % 1000 = v_w and (p_route is null or r.route_id = p_route);
      delete from pg_temp._r2 where week % 1000 <= v_w;
      delete from pg_temp._m2 where week % 1000 <= v_w;
      exit when not exists (select 1 from pg_temp._r2);
    end loop;
    exit;
  end loop;

  select m.km into v_km from public.routes r join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest) where r.id = p_route;
  select jsonb_build_object(
      'weeks', (select jsonb_agg(x order by x) from (select distinct x from unnest(p_weeks) x) y), 'pct', p_pct,
      'seats', round(max(p.seats) filter (where p.opt = 0)), 'ask', round(2 * max(p.seats) filter (where p.opt = 0) * v_km),
      'as_expected', jsonb_build_object('hold', round(max(p.net) filter (where p.opt = 0)), 'set', round(max(p.net) filter (where p.opt = 1))),
      'as_set', jsonb_build_object('hold', round(max(p.net) filter (where p.opt = 2)), 'set', round(max(p.net) filter (where p.opt = 3))))
    into v_res
    from (select opt, sum(seats)::numeric as seats, (2 * sum(rev - comp))::numeric as net from pg_temp._po group by opt) p;
  return v_res;
end $function$;

revoke all on function public.chair_weeks(uuid, uuid), public.chair_picture(uuid, uuid, int[]), public.set_forecast(uuid, uuid, int[], int),
  public.lever_quote(uuid, uuid, int[], int) from public, anon;
grant execute on function public.chair_weeks(uuid, uuid), public.chair_picture(uuid, uuid, int[]), public.set_forecast(uuid, uuid, int[], int),
  public.lever_quote(uuid, uuid, int[], int) to authenticated, service_role;
-- The older comparison of the four ways sells eight flight weeks forward four times and runs close to the 8 seconds a
-- player's call is allowed: give it the same room until it goes with the old screens.
alter function public.rm_preview(uuid, uuid, int, jsonb) set statement_timeout to '30s';
comment on function public.lever_quote(uuid, uuid, int[], int) is
  'The forecast moved by a percentage on chosen flight weeks, sold forward by the engine in four cases (left alone or moved; travellers as autopilot expects or as the moved forecast says). Changes nothing.';
