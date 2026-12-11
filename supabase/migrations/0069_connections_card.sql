-- 0069: connections as a route's second card, with each setting's money shown first (spec 14.57; the closing list of
-- section 23, 4c; section 21: "Who gets the seat? Feed the network, balanced, locals first").
--
--  * public.conn_options (G): the named settings the card offers. Each is a pair of the two values public.set_network
--    has taken since 0039 (what a connecting traveller pays the route, as a share of its own fare, and the share of its
--    seats open to them), or connections off. Balanced is the pair a player's route has had by default since 0039.
--  * public.connection_quote(airline, route): the route's next four flight weeks sold forward until they fly, once for
--    each setting side by side in one run, together with the airline's other routes through the route's two ends and the
--    markets between their far ends, every airline on them included. It gives each setting's ticket money on this route
--    and on the airline's other routes in the run, the connecting travellers and the travellers turned away. It changes
--    nothing. As every quote since 0064 it sells to the travellers the airline's own autopilot expects.
--  * Nothing changes in the engine or in public.set_network: the card saves a setting through it.

create table public.conn_options (   -- (G)
  key        text primary key,
  sort       integer not null,
  name       text not null,
  line       text not null,      -- one line under the name on the card
  network    boolean not null,   -- connections on
  conn_pct   numeric,            -- what a connecting traveller pays the route, as a share of its own fare
  conn_share numeric             -- the share of the route's seats open to connecting travellers
);
alter table public.conn_options enable row level security;
grant select on public.conn_options to authenticated;
create policy read_all on public.conn_options for select to authenticated using (true);
insert into public.conn_options (key, sort, name, line, network, conn_pct, conn_share) values
('nonstop',  1, 'Nonstop only',     'No connecting travellers on this route',                                        false, null, null),
('locals',   2, 'Locals first',     'Connecting travellers get 1 seat in 10 and pay 90% of this route''s fare',      true,  0.90, 0.10),
('balanced', 3, 'Balanced',         'Connecting travellers get 3 seats in 10 and pay 80% of this route''s fare',     true,  0.80, 0.30),
('feed',     4, 'Feed the network', 'Connecting travellers get 6 seats in 10 and pay 70% of this route''s fare',     true,  0.70, 0.60);

-- public.connection_quote, from public.lever_quote and the connection step of game.rm_sell as they stand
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

  perform game.rm_cap(rw.id, v_w0, v_w1, v_markets);
  loop
    perform game.rm_setup(rw.id, (v_v0 - 1) * 7 + 1);
    -- only the markets and weeks in scope (with every airline on them)
    delete from pg_temp._r2 where week < v_w0 or week > v_w1;
    -- nothing of the route flies in those four weeks (before its first flights): nothing to quote yet
    if not exists (select 1 from pg_temp._r2 where route_id = p_route) then
      return jsonb_build_object('none', true, 'wait', true); end if;
    delete from pg_temp._m2 q where not exists (select 1 from pg_temp._r2 r where r.a = q.a and r.b = q.b and r.week = q.week);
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

revoke all on function public.connection_quote(uuid, uuid) from public, anon;
grant execute on function public.connection_quote(uuid, uuid) to authenticated, service_role;

-- ---------- the register ----------
insert into public.player_actions (fn, title, does, say, fields, consultant, why_not, sort) values
('connection_quote', 'What each connections setting would bring', 'Sells a route''s next four flight weeks forward under each connections setting, with the airline''s other routes through its two ends. Changes nothing.', null, '[]'::jsonb, false, 'a quote: it prices a choice and changes nothing', 36);
update public.player_actions
   set does = does || ' The app offers four settings and shows what each would bring before one is saved: Nonstop only (on false); Locals first (conn_pct 0.9, conn_share 0.1); Balanced (0.8, 0.3); Feed the network (0.7, 0.6). Recommend one of the four.'
 where fn = 'set_network';
do $$ begin
  if exists (select 1 from game.register_gaps()) then
    raise exception 'the register is missing: %', (select string_agg(g::text, ', ') from game.register_gaps() g); end if;
end $$;

-- ---------- the consultant's playbook, version 8 ----------
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 14. Connections over a route\n\n'
  || 'Each route has one of four connections settings (set_network; the look-up actions lists them). Connecting travellers fill seats that would fly empty and bring money to the airline''s other routes through the same airport; on a full route they take seats from local travellers who pay more. '
  || 'Read the look-up chair for the route: connecting travellers carried, local travellers turned away, and how full it flew. A route that turns local travellers away while carrying many connecting ones wants Locals first or Nonstop only; a route flying with empty seats beside a busy partner route wants Balanced or Feed the network. The player sees what each setting would bring on the route''s card before saving, so name the setting and the two figures that led you to it.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
