# Migration 0061: the CEO's chair, the picture and the call (spec 14.49; section 21, stage 3, second merge).
# public.lever_quote is built from public.rm_preview's current definition: the selling loop and the outcome are taken as
# they are; the scope (a list of flight weeks), the four cases sold side by side in one run, and the answer are new.

NEEDS = ['public.rm_preview']

HEAD = r"""-- Migration 0061 (spec 14.49; the pricing rebuild of section 21, stage 3, second merge): the CEO's chair gets its picture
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
"""

TAIL = r"""
revoke all on function public.chair_weeks(uuid, uuid), public.chair_picture(uuid, uuid, int[]), public.set_forecast(uuid, uuid, int[], int),
  public.lever_quote(uuid, uuid, int[], int) from public, anon;
grant execute on function public.chair_weeks(uuid, uuid), public.chair_picture(uuid, uuid, int[]), public.set_forecast(uuid, uuid, int[], int),
  public.lever_quote(uuid, uuid, int[], int) to authenticated, service_role;
-- The older comparison of the four ways sells eight flight weeks forward four times and runs close to the 8 seconds a
-- player's call is allowed: give it the same room until it goes with the old screens.
alter function public.rm_preview(uuid, uuid, int, jsonb) set statement_timeout to '30s';
comment on function public.lever_quote(uuid, uuid, int[], int) is
  'The forecast moved by a percentage on chosen flight weeks, sold forward by the engine in four cases (left alone or moved; travellers as autopilot expects or as the moved forecast says). Changes nothing.';
"""


def BUILD(defs):
    src = defs['public.rm_preview']

    def rep(old, new):
        nonlocal src
        n = src.count(old)
        assert n == 1, f'{n} times: {old[:90]}'
        src = src.replace(old, new)

    def cut(start, end, new):
        """Replace from the one place `start` begins to the end of the next `end` after it."""
        nonlocal src
        assert src.count(start) == 1, start[:90]
        i = src.index(start)
        j = src.index(end, i) + len(end)
        src = src[:i] + new + src[j:]

    rep("FUNCTION public.rm_preview(p_airline uuid, p_route uuid, p_week integer, p_options jsonb)",
        "FUNCTION public.lever_quote(p_airline uuid, p_route uuid, p_weeks integer[], p_pct integer)")
    # a player's call is cut off after 8 seconds (the role's limit); PostgREST applies a function's own limit instead
    rep(" SET jit TO 'off'\nAS $function$", " SET jit TO 'off'\n SET statement_timeout TO '30s'\nAS $function$")
    rep("  v_markets text[]; v_out jsonb := '[]'; o jsonb; v_i int := 0; d int; v_res jsonb;\n",
        "  v_markets text[]; v_out jsonb := '[]'; o jsonb; v_i int := 0; d int; v_res jsonb;\n"
        "  v_c int; v_f float8; v_km float8;\n")
    # what may be asked: one route, one to twelve weeks on sale, a forecast moved either way
    cut("  if jsonb_typeof(p_options) <> 'array'", "raise exception 'Compare one to five choices'; end if;\n",
        "  if p_route is null then raise exception 'Choose the route'; end if;\n"
        "  if p_weeks is null or (select count(distinct x) from unnest(p_weeks) x) not between 1 and 12 then raise exception 'Choose one to twelve flight weeks'; end if;\n"
        "  if p_pct is null or p_pct = 0 or p_pct not between -50 and 100 then raise exception 'The forecast can move from -50%% to +100%%'; end if;\n"
        "  if exists (select 1 from public.airline_rm n where n.airline_id = p_airline and n.pricing = 'list') then\n"
        "    raise exception 'Fares are on the price list: let autopilot move them first'; end if;\n")
    cut("  if p_week is not null then\n", "  else v_w0 := v_v0; v_w1 := v_v0 + 3; end if;\n",
        "  select min(x), max(x) into v_w0, v_w1 from unnest(p_weeks) x;\n")
    cut("  for o in select value from jsonb_array_elements(p_options) loop\n    if jsonb_typeof(o) <> 'object'",
        "      raise exception 'Demand can be set from -50%% to +100%%'; end if;\n  end loop;\n", "")
    # one run of the engine, not one per choice
    rep("  for o in select value from jsonb_array_elements(p_options) loop\n    perform game.rm_setup(",
        "  loop\n    perform game.rm_setup(")
    rep("    v_i := v_i + 1;\n  end loop;\n", "    exit;\n  end loop;\n")
    # only the chosen weeks
    rep("    delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);\n",
        "    delete from pg_temp._r2 where not (week = any (p_weeks));\n"
        "    delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);\n")
    # in place of the older preview's choice of levers: the four cases
    cut("    -- this choice's levers on the airline's flight weeks in scope\n",
        "     where r.airline_id = p_airline and (p_route is null or r.route_id = p_route);\n",
        "    -- The four cases sell side by side in this one run, each on week numbers of its own (case k: the week + 1000 k;\n"
        "    -- the engine's steps use a flight week only as a key, and its weeks to go from n). Case 0: the forecast left as\n"
        "    -- it stands, the travellers as autopilot expects. 1: the forecast moved, travellers as expected. 2: left as it\n"
        "    -- stands, the travellers as the moved forecast says. 3: moved, and they come as it says.\n"
        "    for v_c in 1..3 loop\n"
        "      drop table if exists pg_temp._rk;\n"
        "      drop table if exists pg_temp._mk;\n"
        "      create temp table _rk on commit drop as select * from pg_temp._r2 where week < 1000;\n"
        "      create temp table _mk on commit drop as select * from pg_temp._m2 where week < 1000;\n"
        "      update pg_temp._rk set week = week + 1000 * v_c;\n"
        "      update pg_temp._mk set week = week + 1000 * v_c;\n"
        "      insert into pg_temp._r2 select * from pg_temp._rk;\n"
        "      insert into pg_temp._m2 select * from pg_temp._mk;\n"
        "    end loop;\n"
        "    update pg_temp._r2 r set infl = 1 + p_pct / 100.0\n"
        "     where r.airline_id = p_airline and r.route_id = p_route and r.week / 1000 in (1, 3);\n"
        "    -- what the market really does in cases 2 and 3: the travellers still to come are scaled, and every airline's\n"
        "    -- forecast is scaled back, so each believes what it believed (the airline's own moved forecast is then right)\n"
        "    v_f := 1 + p_pct / 100.0;\n"
        "    update pg_temp._m2 set tb = tb * v_f, tl = tl * v_f, tu = tu * v_f where week / 1000 in (2, 3);\n"
        "    update pg_temp._r2 set infl = infl / v_f where week / 1000 in (2, 3);\n")
    # the flight week behind each case's number
    rep("      update pg_temp._r2 set n = week - v_w;\n", "      update pg_temp._r2 set n = week % 1000 - v_w;\n")
    rep("      update pg_temp._m2 set n = week - v_w;\n", "      update pg_temp._m2 set n = week % 1000 - v_w;\n")
    rep("        update pg_temp._r2 set sopen = (week - 1) * 7 + 1 - (", "        update pg_temp._r2 set sopen = (week % 1000 - 1) * 7 + 1 - (")
    rep("      select v_i, r.route_id, r.week, r.se + r.sb,", "      select r.week / 1000, r.route_id, r.week % 1000, r.se + r.sb,")
    rep("        join public.route_weeks x on x.route_id = r.route_id and x.week = r.week\n",
        "        join public.route_weeks x on x.route_id = r.route_id and x.week = r.week % 1000\n")
    rep("       where r.airline_id = p_airline and r.week = v_w and (p_route is null or r.route_id = p_route);\n",
        "       where r.airline_id = p_airline and r.week % 1000 = v_w and (p_route is null or r.route_id = p_route);\n")
    rep("      delete from pg_temp._r2 where week <= v_w;\n", "      delete from pg_temp._r2 where week % 1000 <= v_w;\n")
    rep("      delete from pg_temp._m2 where week <= v_w;\n", "      delete from pg_temp._m2 where week % 1000 <= v_w;\n")
    # the answer: ticket money after compensation, both ways, for each case
    cut("  select coalesce(jsonb_agg(jsonb_build_object('option', p.opt, 'levers', p_options -> p.opt,",
        "  return jsonb_build_object('weeks', jsonb_build_array(v_w0, v_w1), 'options', v_res);\n",
        "  select m.km into v_km from public.routes r join public.markets m on m.a = least(r.origin, r.dest) and m.b = greatest(r.origin, r.dest) where r.id = p_route;\n"
        "  select jsonb_build_object(\n"
        "      'weeks', (select jsonb_agg(x order by x) from (select distinct x from unnest(p_weeks) x) y), 'pct', p_pct,\n"
        "      'seats', round(max(p.seats) filter (where p.opt = 0)), 'ask', round(2 * max(p.seats) filter (where p.opt = 0) * v_km),\n"
        "      'as_expected', jsonb_build_object('hold', round(max(p.net) filter (where p.opt = 0)), 'set', round(max(p.net) filter (where p.opt = 1))),\n"
        "      'as_set', jsonb_build_object('hold', round(max(p.net) filter (where p.opt = 2)), 'set', round(max(p.net) filter (where p.opt = 3))))\n"
        "    into v_res\n"
        "    from (select opt, sum(seats)::numeric as seats, (2 * sum(rev - comp))::numeric as net from pg_temp._po group by opt) p;\n"
        "  return v_res;\n")
    assert 'p_options' not in src and 'p_week ' not in src and 'p_week)' not in src and "o ->>" not in src, 'a use of the old arguments is left'
    return HEAD + '\n-- public.lever_quote, from public.rm_preview as it stands\n' + src.rstrip() + ';\n' + TAIL
