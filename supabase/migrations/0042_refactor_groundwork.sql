-- Migration 0042 (spec 14.34): refactor groundwork. No rule changes for any world.
--
-- What changes:
--  * The old computer-run airline planner (before 0024: one route per aircraft) is gone. Its four functions
--    game.bot_seed_v1, bot_enter_v1, bot_exit_v1 and bot_quarter_v1 were kept only for the older local checks, which now
--    run with the current planner; game.bot_seed, bot_enter, bot_exit and bot_quarter lose the switch to them, and the
--    game value bot_plan (1 everywhere live) is deleted.
--  * Built with tools/fnpatch.py from the current definitions (tools/patches/0042_refactor_groundwork.py).

-- game.bot_seed
CREATE OR REPLACE FUNCTION game.bot_seed(p_world uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  rw public.worlds%rowtype;
  b record; n record; grp record;
  v_day int; v_al uuid; v_route uuid; v_ac uuid; v_built int; v_k int; v_seats numeric; v_count int := 0;
  v_scale numeric; v_min int := game.param('bot_min_weekly')::int;
  v_age numeric := game.param('bot_max_age_years');
  v_term int := game.param('lease_term_days')::int;
begin
  select * into rw from public.worlds where id = p_world;
  if rw.bot_scale <= 0 or game.world_region(p_world) <> 'india' or exists (select 1 from public.airlines where world_id = p_world and is_ai) then return 0; end if;
  v_day := rw.game_day + 1;
  v_scale := rw.demand_scale * rw.bot_scale;
  for b in select * from public.bot_airlines order by sort loop
    drop table if exists pg_temp._seed;
    create temp table _seed on commit drop as
    select bn.origin, bn.dest, bn.type_id, bn.biz_rows, bn.biz_pitch, bn.econ_pitch,
           round(bn.aircraft * bn.weekly_trips * v_scale)::int as t,
           game.bot_fit(bn.type_id, bn.biz_rows, bn.biz_pitch, bn.econ_pitch, m.km) as fit
      from public.bot_network bn join public.markets m on m.a = least(bn.origin, bn.dest) and m.b = greatest(bn.origin, bn.dest)
     where bn.code = b.code;
    delete from pg_temp._seed where t < v_min;
    continue when not exists (select 1 from pg_temp._seed);
    v_al := null;
    insert into public.airlines (world_id, is_ai, name, code, created_day)
    values (p_world, true, b.name, b.code, v_day)
    on conflict do nothing returning id into v_al;
    continue when v_al is null;
    insert into public.airline_finance (airline_id, cash_inr, credit_limit_inr) values (v_al, 0, game.param('credit_limit_inr'));
    perform game.book(v_al, v_day, game.param('start_cash_inr'), 'equity', 'Founding equity');
    insert into public.bases (airline_id, iata, opened_day) select distinct v_al, origin, v_day from pg_temp._seed;
    for grp in select s.origin, s.type_id, s.biz_rows, coalesce(s.biz_pitch, 0) as bp, max(s.biz_pitch) as biz_pitch, s.econ_pitch,
                      sum(s.t::float8 / s.fit) as need
                 from pg_temp._seed s group by s.origin, s.type_id, s.biz_rows, coalesce(s.biz_pitch, 0), s.econ_pitch loop
      v_k := greatest(1, round(grp.need))::int;
      if grp.need > v_k then
        update pg_temp._seed s set t = floor(s.t * v_k / grp.need)
         where s.origin = grp.origin and s.type_id = grp.type_id and s.biz_rows = grp.biz_rows
           and coalesce(s.biz_pitch, 0) = grp.bp and s.econ_pitch = grp.econ_pitch;
      end if;
      for i in 1..v_k loop
        v_built := v_day - floor(random() * v_age * 364)::int;
        insert into public.aircraft (world_id, type_id, airline_id, reg, built_day, status, available_day, base_iata,
                                     biz_rows, biz_pitch, econ_pitch, seats_biz, seats_econ)
        select p_world, grp.type_id, v_al, game.next_reg(), v_built, 'active', v_day, grp.origin,
               grp.biz_rows, case when grp.biz_rows > 0 then coalesce(grp.biz_pitch, 44) end, grp.econ_pitch, l.seats_biz, l.seats_econ
          from public.layout_calc(grp.type_id, grp.biz_rows, grp.biz_pitch, grp.econ_pitch, rw.crew_rule) l
        returning id into v_ac;
        insert into public.aircraft_terms (aircraft_id, airline_id, holding, lease_usd_month, lease_end_day, deposit_inr, start_day)
        values (v_ac, v_al, 'lease', game.lease_rent_usd(p_world, grp.type_id, v_built, v_day),
                v_day + floor(random() * v_term)::int, 0, v_day);
        v_count := v_count + 1;
      end loop;
    end loop;
    v_seats := 0;
    for n in select s.*, l.seats from pg_temp._seed s
               cross join lateral public.layout_calc(s.type_id, s.biz_rows, s.biz_pitch, s.econ_pitch, rw.crew_rule) l
              where s.t >= v_min order by s.t desc, s.origin, s.dest loop
      v_route := public.open_route(v_al, n.origin, n.dest);
      insert into game.bot_plan (route_id, airline_id, trips, type_id, biz_rows, biz_pitch, econ_pitch, base, since_day)
      values (v_route, v_al, n.t, n.type_id, n.biz_rows, case when n.biz_rows > 0 then coalesce(n.biz_pitch, 44) end, n.econ_pitch,
              n.origin, v_day);
      v_seats := v_seats + n.t * n.seats * 2 / 7.0;
    end loop;
    insert into game.bot_start (airline_id, aircraft)
    values (v_al, (select count(*) from public.aircraft where airline_id = v_al));
    perform game.bot_pack(v_al);
    delete from game.bot_plan where airline_id = v_al and trips < 1;
    perform public.set_marketing(v_al, least(game.param('marketing_max_inr_day'), round(b.mkt_inr_pax * 0.85 * v_seats)));
  end loop;
  insert into public.news (world_id, game_day, kind, body)
  select p_world, v_day, 'world', 'Established airlines in this world: ' || string_agg(al.name, ', ' order by al.name) || '.'
    from public.airlines al where al.world_id = p_world and al.is_ai
  having count(*) > 0;
  return v_count;
end $function$;

-- game.bot_enter
CREATE OR REPLACE FUNCTION game.bot_enter(p_world uuid, p_day integer)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  al record; cand record; grp record;
  v_taken text[] := '{}';
  v_n int := 0; v_k int; v_route uuid; v_fare int; v_fit int;
begin
  for al in select a.id, a.name, a.code, ba.fare_lo, ba.fare_hi
              from public.airlines a join public.bot_airlines ba on ba.code = a.code
             where a.world_id = p_world and a.is_ai and a.status = 'active' order by a.code loop
    v_k := 0;
    for cand in
      with pr as (   -- city pairs players fly, over the last 28 days
        select least(r.origin, r.dest) as a, greatest(r.origin, r.dest) as b,
               sum(d.pax_econ + d.pax_biz)::numeric / nullif(sum(d.seats_econ + d.seats_biz), 0) as lf,
               sum(d.revenue_inr) as rev, min(r.fare_econ) as fare
          from public.routes r
          join public.airlines pa on pa.id = r.airline_id and not pa.is_ai and pa.status = 'active'
          join public.route_daily d on d.route_id = r.id and d.game_day > p_day - 28
         where r.world_id = p_world and r.status = 'open' and r.opened_day <= p_day - game.param('bot_enter_min_days')
         group by 1, 2)
      select pr.*, m.km, m.ref_fare, bs.iata as base, case when bs.iata = pr.a then pr.b else pr.a end as other
        from pr
        join public.markets m on m.a = pr.a and m.b = pr.b
        join public.bases bs on bs.airline_id = al.id and bs.iata in (pr.a, pr.b)
       where pr.lf >= game.param('bot_enter_lf') and pr.fare >= game.param('bot_enter_fare_mult') * m.ref_fare
         and not (pr.a || '-' || pr.b = any (v_taken))
         and not exists (select 1 from public.routes x where x.airline_id = al.id and x.status = 'open'
                            and least(x.origin, x.dest) = pr.a and greatest(x.origin, x.dest) = pr.b)
         and not exists (select 1 from public.routes x join public.airlines xa on xa.id = x.airline_id and xa.is_ai
                          where x.world_id = p_world and x.status = 'closed' and x.opened_day > p_day - game.param('bot_retry_days')
                            and least(x.origin, x.dest) = pr.a and greatest(x.origin, x.dest) = pr.b)
         and (select count(distinct x.airline_id) from public.routes x
               where x.world_id = p_world and x.status = 'open' and least(x.origin, x.dest) = pr.a and greatest(x.origin, x.dest) = pr.b
                 and exists (select 1 from public.rotations ro where ro.route_id = x.id)) < game.param('bot_enter_max_airlines')
       order by pr.rev desc
    loop
      exit when v_k >= game.param('bot_enter_qtr');
      select p.type_id, p.biz_rows, p.biz_pitch, p.econ_pitch into grp
        from game.bot_plan p
        cross join lateral public.layout_calc(p.type_id, p.biz_rows, p.biz_pitch, p.econ_pitch) l
       where p.airline_id = al.id and p.base = cand.base and l.range_km >= cand.km
         and (select min(ap.runway_class) from public.airports ap where ap.iata in (cand.a, cand.b))
             >= (select t.runway_class from public.aircraft_types t where t.id = p.type_id)
       group by p.type_id, p.biz_rows, p.biz_pitch, p.econ_pitch
       order by sum(p.trips) desc limit 1;
      continue when not found;
      v_fare := round(greatest(al.fare_lo * cand.ref_fare, least(al.fare_hi * cand.ref_fare, cand.fare * game.param('bot_enter_undercut'))));
      v_fit := game.bot_fit(grp.type_id, grp.biz_rows, grp.biz_pitch, grp.econ_pitch, cand.km);
      v_route := public.open_route(al.id, cand.base, cand.other, v_fare);
      insert into game.bot_plan (route_id, airline_id, trips, type_id, biz_rows, biz_pitch, econ_pitch, base, since_day)
      values (v_route, al.id, least(v_fit, game.param('bot_enter_weekly')::int), grp.type_id, grp.biz_rows, grp.biz_pitch,
              grp.econ_pitch, cand.base, p_day);
      perform game.bot_balance(al.id, p_day, false);
      continue when not exists (select 1 from public.rotations ro where ro.route_id = v_route);
      insert into public.news (world_id, game_day, airline_id, kind, body, private)
      values (p_world, p_day, al.id, 'route',
              format('%s starts flying %s to %s, against the airlines already there.', al.name,
                     (select city from public.airports where iata = cand.base), (select city from public.airports where iata = cand.other)),
              false);
      v_taken := v_taken || (cand.a || '-' || cand.b);
      v_k := v_k + 1; v_n := v_n + 1;
    end loop;
  end loop;
  return v_n;
end $function$;

-- game.bot_exit
CREATE OR REPLACE FUNCTION game.bot_exit(p_world uuid, p_day integer)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare r record; v_n int := 0;
begin
  for r in
    select rt.id, rt.airline_id
      from public.routes rt join public.airlines al on al.id = rt.airline_id and al.is_ai and al.status = 'active'
     where rt.world_id = p_world and rt.status = 'open' and rt.opened_day <= p_day - game.param('bot_exit_min_days')
       and game.bot_entered(rt.airline_id, rt.origin, rt.dest)
       and coalesce((select sum(z.pax_econ + z.pax_biz)::numeric / nullif(sum(z.seats_econ + z.seats_biz), 0)
                       from public.route_daily z where z.route_id = rt.id and z.game_day > p_day - 28), 0) < game.param('bot_exit_lf')
  loop
    perform game.bot_close(r.airline_id, r.id, p_day);
    v_n := v_n + 1;
  end loop;
  for r in
    select rt.id, rt.airline_id,
           coalesce((select sum(z.revenue_inr - z.var_cost_inr - z.aircraft_cost_inr) from public.route_daily z
                      where z.route_id = rt.id and z.game_day > p_day - 28), 0) as result
      from public.routes rt join public.airlines al on al.id = rt.airline_id and al.is_ai and al.status = 'active'
     where rt.world_id = p_world and rt.status = 'open' and rt.opened_day <= p_day - game.param('bot_drop_min_days')
       and not game.bot_entered(rt.airline_id, rt.origin, rt.dest)
       and (select count(*) from public.route_daily z where z.route_id = rt.id and z.game_day > p_day - 28) >= 21
       and coalesce((select sum(z.pax_econ + z.pax_biz)::numeric / nullif(sum(z.seats_econ + z.seats_biz), 0)
                       from public.route_daily z where z.route_id = rt.id and z.game_day > p_day - 28), 0) < game.param('bot_drop_lf')
       and (least(rt.origin, rt.dest), greatest(rt.origin, rt.dest)) not in
           (select m.a, m.b from public.markets m where m.zone = game.world_region(p_world) order by m.n_biz + m.n_lei + m.n_bud desc limit 8)
     order by 3
  loop
    continue when r.result >= 0;
    continue when (select count(*) from public.routes o where o.airline_id = r.airline_id and o.status = 'open') <= game.param('bot_keep_routes');
    perform game.bot_close(r.airline_id, r.id, p_day);
    v_n := v_n + 1;
  end loop;
  return v_n;
end $function$;

-- game.bot_quarter
CREATE OR REPLACE FUNCTION game.bot_quarter(p_world uuid, p_day integer)
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  al record; r record; v_n int := 0; v_min int := game.param('bot_min_weekly')::int;
begin
  v_n := game.bot_exit(p_world, p_day);
  v_n := v_n + game.bot_enter(p_world, p_day);
  drop table if exists pg_temp._bot_grow;
  create temp table _bot_grow (route_id uuid primary key) on commit drop;
  for al in select a.id from public.airlines a where a.world_id = p_world and a.is_ai and a.status = 'active' order by a.code loop
    drop table if exists pg_temp._bst;
    create temp table _bst on commit drop as
    select p.route_id, p.trips,
           ((sum(d.revenue_inr) - sum(d.var_cost_inr + d.aircraft_cost_inr)) / nullif(sum(d.revenue_inr), 0))::float8 as margin,
           (sum(d.pax_econ + d.pax_biz)::numeric / nullif(sum(d.seats_econ + d.seats_biz), 0))::float8 as lf,
           count(*) as days
      from game.bot_plan p join public.route_daily d on d.route_id = p.route_id and d.game_day > p_day - 28
     where p.airline_id = al.id and p.since_day <= p_day - game.param('bot_exit_min_days') and p.trips > 0
     group by p.route_id, p.trips;
    -- 0029: concentrate. A route losing more than bot_close_margin, or one a cut would leave below bot_keep_weekly round
    -- trips, closes outright (never one of the eight busiest domestic markets, never below bot_keep_routes routes); its
    -- aircraft go to the routes that earn, or back to the lessors (bot_balance). The rest of the losing routes are cut.
    if game.param('bot_concentrate') >= 1 then
      v_min := game.param('bot_keep_weekly')::int;
      for r in
        select s.route_id from pg_temp._bst s join public.routes rt on rt.id = s.route_id and rt.status = 'open'
         where s.days >= 21 and s.margin < game.param('bot_cut_margin')
           and (s.margin < game.param('bot_close_margin') or round(s.trips * (1 - game.param('bot_cut_share'))) < v_min)
           and (least(rt.origin, rt.dest), greatest(rt.origin, rt.dest)) not in
               (select m.a, m.b from public.markets m where m.zone = game.world_region(p_world) order by m.n_biz + m.n_lei + m.n_bud desc limit 8)
         order by s.margin
      loop
        exit when (select count(*) from public.routes o where o.airline_id = al.id and o.status = 'open') <= game.param('bot_keep_routes');
        perform game.bot_close(al.id, r.route_id, p_day);
        v_n := v_n + 1;
      end loop;
    end if;
    update game.bot_plan p set trips = greatest(least(p.trips, v_min), round(p.trips * (1 - game.param('bot_cut_share')))::int)
      from pg_temp._bst s
     where s.route_id = p.route_id and s.days >= 21 and s.margin < game.param('bot_cut_margin');
    insert into pg_temp._bot_grow (route_id)
    select s.route_id from pg_temp._bst s
     where s.days >= 21 and s.margin > game.param('bot_grow_margin') and s.lf > game.param('bot_grow_lf')
    on conflict do nothing;
    update game.bot_plan p set trips = ceil(p.trips * (1 + game.param('bot_grow_share')))::int
      from pg_temp._bot_grow g where g.route_id = p.route_id and p.airline_id = al.id;
    v_n := v_n + game.bot_balance(al.id, p_day, true);
  end loop;
  return v_n;
end $function$;

drop function game.bot_seed_v1(uuid);
drop function game.bot_enter_v1(uuid, integer);
drop function game.bot_exit_v1(uuid, integer);
drop function game.bot_quarter_v1(uuid, integer);
delete from public.game_params where key = 'bot_plan';
