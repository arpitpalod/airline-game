-- 0072: the connections data bank (spec 14.60). No game rule changes: nothing here is read by the engine.
--
-- The owner, 12 Dec 2026: "do we not have connecting route data bank anywhere at all, similarly I don't think we have
-- non-stop data bank for sectors which fly connections. Let's build that as well" and "just like how we have world data
-- for every sector created once World starts can we have the same for all connections".
--
--   public.connection_weeks      what the engine sold: one row per airline, city pair, airport changed at and flight
--                                week (travellers by type and each route's money, added to at every week of selling;
--                                one way, as public.route_weeks counts). Written by game.rm_sell after game.rm_connect.
--                                Kept for good. Each airline reads its own; game admins read all.
--   game.truth_connections       for ANY city pair and flight week, whether or not anyone connects it (worked out on
--                                demand, as the sector data bank is): the rule, the pair's own fare, who sells a
--                                connection over it and through where, who could (two open routes, one not selling),
--                                every airport it could be joined through within the limit, busiest airport first,
--                                with what a connection there would cost and the share of the pair's travellers it
--                                would win as the only way to fly; and the pairs that flowed over this sector as a leg.
--   public.data_bank             the sector's truth as before, with that under "conn"
--   public.data_bank_pairs       its list in three groups: flown nonstop, joined by connection only, joined by nobody
--                                though one airline's two open routes could

create table public.connection_weeks (
  world_id   uuid not null references public.worlds(id) on delete cascade,
  airline_id uuid not null references public.airlines(id) on delete cascade,
  a text not null, b text not null,          -- the city pair, a before b
  hub text not null,                         -- the airport changed at
  week integer not null,                     -- the flight week
  r1 uuid, r2 uuid,                          -- the route to a and the route to b
  bk_b real not null default 0, bk_l real not null default 0, bk_u real not null default 0,   -- travellers booked so far: business, leisure, budget
  rev1 real not null default 0, rev2 real not null default 0,                                 -- and the money to each route
  primary key (world_id, airline_id, a, b, hub, week));
create index connection_weeks_pair on public.connection_weeks (world_id, a, b, week);
alter table public.connection_weeks enable row level security;
revoke all on public.connection_weeks from anon, authenticated;
grant select on public.connection_weeks to authenticated;
create policy read_own on public.connection_weeks for select to authenticated
  using (airline_id in (select id from public.airlines where user_id = (select auth.uid())));
create policy read_admin on public.connection_weeks for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

create or replace function game.truth_connections(p_world uuid, p_a text, p_b text, p_week integer) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare
  rw public.worlds; m public.markets; v jsonb;
  v_a text := least(upper(p_a), upper(p_b)); v_b text := greatest(upper(p_a), upper(p_b));
  v_det float8; v_leg float8; v_lam float8; v_fi float8; v_psx float8; v_ns float8; v_pf float8; v_now int; v_ratio float8;
begin
  select * into rw from public.worlds where id = p_world;
  select * into m from public.markets where a = v_a and b = v_b;
  if rw.id is null or m.a is null then return null; end if;
  v := game.params_for(p_world);
  v_det := (v->>'conn_calc_detour')::float8; v_leg := (v->>'conn_min_leg_km')::float8; v_lam := (v->>'nest_lambda')::float8;
  v_now := game.week_of(rw.game_day + 1);
  v_fi := coalesce((select ww.fare_index from public.world_weeks ww where ww.world_id = p_world and ww.week = p_week), rw.fare_index, 1)::float8;
  v_psx := game.market_psx(p_world, v_a, v_b, (v->>'ps_market_sd')::float8);
  -- the pair's own fare for that flight week: the cheapest nonstop Saver fare on sale there, else its reference fare at the world's fare level
  select min(x.price_e) into v_ns from public.route_weeks x join public.routes r on r.id = x.route_id
   where r.world_id = p_world and r.status = 'open' and least(r.origin, r.dest) = v_a and greatest(r.origin, r.dest) = v_b
     and x.week = p_week and x.flown_e is null;
  v_pf := coalesce(v_ns, m.ref_fare * v_fi);
  v_ratio := 0.8 * v_pf / m.ref_fare;   -- Balanced: 80% of the pair's own fare, against the reference fare travellers judge by
  return jsonb_build_object(
    'rule', jsonb_build_object('times_direct_at_most', v_det, 'each_flight_at_least_km', v_leg,
      'fare_share_from', (v->>'conn_pct_min')::float8, 'fare_share_to', (v->>'conn_pct_max')::float8,
      'pair_fare', round(v_pf), 'cheapest_nonstop', round(v_ns), 'reference_fare', round(m.ref_fare * v_fi)),
    -- sold for this flight week, and over the last four flown weeks (both ways)
    'sold', coalesce((select jsonb_agg(jsonb_build_object('airline', q.code, 'name', q.name, 'change_at', q.hub,
                'week', round((2 * q.wk)::numeric, 1), 'week_fare', round(q.wk_fare), 'last4', round((2 * q.l4)::numeric, 1), 'last4_money', round(2 * q.l4m))
                order by q.l4 + coalesce(q.wk, 0) desc, q.code, q.hub)
        from (select al.code, al.name, c.hub,
                     sum(c.bk_b + c.bk_l + c.bk_u) filter (where c.week = p_week) as wk,
                     sum(c.rev1 + c.rev2) filter (where c.week = p_week) / nullif(sum(c.bk_b + c.bk_l + c.bk_u) filter (where c.week = p_week), 0) as wk_fare,
                     coalesce(sum(c.bk_b + c.bk_l + c.bk_u) filter (where c.week between v_now - 4 and v_now - 1), 0) as l4,
                     coalesce(sum(c.rev1 + c.rev2) filter (where c.week between v_now - 4 and v_now - 1), 0) as l4m
                from public.connection_weeks c join public.airlines al on al.id = c.airline_id
               where c.world_id = p_world and c.a = v_a and c.b = v_b and (c.week = p_week or c.week between v_now - 4 and v_now - 1)
               group by al.code, al.name, c.hub) q), '[]'::jsonb),
    -- every airline with two open routes that join the pair within the limit, and whether both sell connections
    'offered', coalesce((select jsonb_agg(jsonb_build_object('airline', q.code, 'name', q.name, 'change_at', q.hub, 'both_sell', q.both,
                'times_direct', round(q.det::numeric, 2)) order by q.both desc, q.det, q.code)
        from (select al.code, al.name, l1.hub, p1.network and p2.network as both, (l1.km + l2.km)::float8 / m.km as det
                from (select r.id, r.airline_id, h.hub, case when r.origin = h.hub then r.dest else r.origin end as far, mm.km
                        from public.routes r join public.markets mm on mm.a = least(r.origin, r.dest) and mm.b = greatest(r.origin, r.dest)
                        cross join lateral (values (r.origin), (r.dest)) h(hub)
                       where r.world_id = p_world and r.status = 'open' and mm.km >= v_leg) l1
                join (select r.id, r.airline_id, h.hub, case when r.origin = h.hub then r.dest else r.origin end as far, mm.km
                        from public.routes r join public.markets mm on mm.a = least(r.origin, r.dest) and mm.b = greatest(r.origin, r.dest)
                        cross join lateral (values (r.origin), (r.dest)) h(hub)
                       where r.world_id = p_world and r.status = 'open' and mm.km >= v_leg) l2
                  on l2.airline_id = l1.airline_id and l2.hub = l1.hub and l1.far = v_a and l2.far = v_b
                join public.route_plans p1 on p1.route_id = l1.id join public.route_plans p2 on p2.route_id = l2.id
                join public.airlines al on al.id = l1.airline_id
               where l1.km + l2.km <= v_det * m.km) q), '[]'::jsonb),
    -- every airport the pair could be joined through, busiest airport first: what a connection at Balanced would cost
    -- there and the share of the pair's travellers it would win as the only way to fly
    'through', (select jsonb_build_object('airports', count(*), 'largest', coalesce(jsonb_agg(jsonb_build_object(
                'change_at', q.hub, 'city', q.city, 'km', q.k1 + q.k2, 'times_direct', round(q.det::numeric, 2), 'fare', round(0.8 * v_pf),
                'wins_pct', round((100 * (m.n_biz * q.sb + m.n_lei * q.sl + m.n_bud * q.su) / nullif(m.n_biz + m.n_lei + m.n_bud, 0))::numeric, 1))
                order by q.rn) filter (where q.rn <= 12), '[]'::jsonb))
        from (select z.*, ap.city, row_number() over (order by ap.pax_m desc nulls last, z.det, z.hub) as rn,
                     power(z.xb, v_lam) / (1 + power(z.xb, v_lam)) as sb, power(z.xl, v_lam) / (1 + power(z.xl, v_lam)) as sl,
                     power(z.xu, v_lam) / (1 + power(z.xu, v_lam)) as su
                from (select h.hub, h.k1, h.k2, h.det,
                             game.sell_x((v->>'seg_biz_a')::float8 - (v->>'seg_biz_price')::float8 * (v_ratio * v_psx + (1 - v_psx) + (v->>'conn_stop_biz')::float8 + (v->>'conn_detour_biz')::float8 * (h.det - 1)), v_lam) as xb,
                             game.sell_x((v->>'seg_lei_a')::float8 - (v->>'seg_lei_price')::float8 * (v_ratio * v_psx + (1 - v_psx) + (v->>'conn_stop_lei')::float8 + (v->>'conn_detour_lei')::float8 * (h.det - 1)), v_lam) as xl,
                             game.sell_x((v->>'seg_bud_a')::float8 - (v->>'seg_bud_price')::float8 * (v_ratio * v_psx + (1 - v_psx) + (v->>'conn_stop_bud')::float8 + (v->>'conn_detour_bud')::float8 * (h.det - 1)), v_lam) as xu
                        from (select case when m1.a = v_a then m1.b else m1.a end as hub, m1.km as k1, m2.km as k2, (m1.km + m2.km)::float8 / m.km as det
                                from public.markets m1
                                join public.markets m2 on v_b in (m2.a, m2.b)
                                 and case when m2.a = v_b then m2.b else m2.a end = case when m1.a = v_a then m1.b else m1.a end
                               where v_a in (m1.a, m1.b) and m1.km >= v_leg and m2.km >= v_leg and m1.km + m2.km <= v_det * m.km) h) z
                join public.airports ap on ap.iata = z.hub) q),
    -- this sector as one flight of a connection: the pairs that flowed over it in the last four flown weeks (both ways)
    'flows', coalesce((select jsonb_agg(jsonb_build_object('airline', q.code, 'pair', q.a || '-' || q.b, 'change_at', q.hub,
                'travellers', round((2 * q.n)::numeric, 1), 'money_here', round(2 * q.rev)) order by q.n desc, q.a, q.b)
        from (select al.code, c.a, c.b, c.hub, sum(c.bk_b + c.bk_l + c.bk_u) as n,
                     sum(case when r.id = c.r1 then c.rev1 else c.rev2 end) as rev
                from public.connection_weeks c
                join public.routes r on r.id in (c.r1, c.r2) and least(r.origin, r.dest) = v_a and greatest(r.origin, r.dest) = v_b
                join public.airlines al on al.id = c.airline_id
               where c.world_id = p_world and c.week between v_now - 4 and v_now - 1
               group by al.code, c.a, c.b, c.hub order by 5 desc limit 12) q), '[]'::jsonb));
end $$;
revoke all on function game.truth_connections(uuid, text, text, integer) from public, anon, authenticated;

create or replace function public.data_bank(p_world uuid, p_a text, p_b text, p_week integer) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
begin
  perform game.require_admin();
  return game.truth_route(p_world, p_a, p_b, p_week) || jsonb_build_object('conn', game.truth_connections(p_world, p_a, p_b, p_week));
end $$;

create or replace function public.data_bank_pairs(p_world uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare v jsonb; v_det float8 := game.param('conn_calc_detour'); v_leg float8 := game.param('conn_min_leg_km');
begin
  perform game.require_admin();
  with flown as (
    select least(r.origin, r.dest) as a, greatest(r.origin, r.dest) as b, count(distinct r.airline_id) as n
      from public.routes r where r.world_id = p_world and r.status = 'open' group by 1, 2),
  legs as (
    select r.airline_id, h.hub, case when r.origin = h.hub then r.dest else r.origin end as far, mm.km, p.network
      from public.routes r join public.route_plans p on p.route_id = r.id
      join public.markets mm on mm.a = least(r.origin, r.dest) and mm.b = greatest(r.origin, r.dest)
      cross join lateral (values (r.origin), (r.dest)) h(hub)
     where r.world_id = p_world and r.status = 'open' and mm.km >= v_leg),
  joined as (   -- pairs one airline's two open routes join within the limit, with no nonstop on them
    select m.a, m.b, count(distinct l1.airline_id) filter (where l1.network and l2.network) as selling, count(distinct l1.airline_id) as could,
           (m.n_biz + m.n_lei + m.n_bud)::float8 as trav
      from legs l1 join legs l2 on l2.airline_id = l1.airline_id and l2.hub = l1.hub and l1.far < l2.far
      join public.markets m on m.a = l1.far and m.b = l2.far
     where l1.km + l2.km <= v_det * m.km and not exists (select 1 from flown f where f.a = m.a and f.b = m.b)
     group by m.a, m.b, m.n_biz, m.n_lei, m.n_bud)
  select jsonb_build_object('week', game.week_of(w.game_day + 1), 'region', game.world_region(w.id),
           'pairs', coalesce((select jsonb_agg(jsonb_build_object('a', q.a, 'b', q.b, 'airlines', q.n) order by q.n desc, q.a, q.b) from flown q), '[]'::jsonb),
           'by_connection', coalesce((select jsonb_agg(jsonb_build_object('a', q.a, 'b', q.b, 'airlines', q.selling) order by q.trav desc, q.a, q.b)
                                        from (select * from joined where selling > 0 order by trav desc limit 60) q), '[]'::jsonb),
           'by_nobody', coalesce((select jsonb_agg(jsonb_build_object('a', q.a, 'b', q.b, 'airlines', q.could) order by q.trav desc, q.a, q.b)
                                    from (select * from joined where selling = 0 order by trav desc limit 40) q), '[]'::jsonb),
           'by_connection_all', (select count(*) from joined where selling > 0), 'by_nobody_all', (select count(*) from joined where selling = 0))
    into v from public.worlds w where w.id = p_world;
  if v is null then raise exception 'There is no such world'; end if;
  return v;
end $$;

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
  -- 0072: what each connection sold this week, kept for the data bank (read by nothing in the engine)
  insert into public.connection_weeks (world_id, airline_id, a, b, hub, week, r1, r2, bk_b, bk_l, bk_u, rev1, rev2)
  select p_world, c.airline_id, c.a, c.b, c.hub, c.week, c.r1, c.r2, c.db * c.f, c.dl * c.f, c.du * c.f,
         (c.db + c.dl + c.du) * c.f * c.p1, (c.db + c.dl + c.du) * c.f * c.p2
    from pg_temp._cn2 c where c.f > 0 and c.db + c.dl + c.du > 0
  on conflict (world_id, airline_id, a, b, hub, week) do update
    set bk_b = public.connection_weeks.bk_b + excluded.bk_b, bk_l = public.connection_weeks.bk_l + excluded.bk_l,
        bk_u = public.connection_weeks.bk_u + excluded.bk_u, rev1 = public.connection_weeks.rev1 + excluded.rev1,
        rev2 = public.connection_weeks.rev2 + excluded.rev2, r1 = excluded.r1, r2 = excluded.r2;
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

