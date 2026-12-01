-- Migration 0044: a computer-run airline short of cash no longer stops its world's day.
--
-- What was wrong: at a quarter end, game.bot_enter opens routes to contest players (open_route, which books the launch
-- fee). A computer-run airline whose cash had gone below zero was refused the fee ("Not enough cash"), the error ran up
-- through bot_quarter into game.run_day, and the whole day failed. Live, game.tick would retry that day every minute and
-- the world would stop. Found by the season simulation (1 Dec 2026): both runs stopped near day 455 when Koel Air, in the
-- red, tried to enter a player's market. No running world is at risk today (every computer-run airline in Test World has
-- cash), but a full World 1 could reach it in its second year.
--
-- What changes: game.bot_enter opens no new market for an airline whose cash is below bot_enter_min_cash (G, Rs 20 crore,
-- the same floor as the yearly hub study): an airline in the red doesn't expand. Nothing else changes.
insert into public.game_params (key, num, note) values
  ('bot_enter_min_cash', 200000000, 'a computer-run airline enters a player''s market only with at least this much cash (0044)');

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
      -- 0044: no new market without the cash to launch it; the launch fee would be refused and stop the day
      exit when (select f.cash_inr from public.airline_finance f where f.airline_id = al.id) < game.param('bot_enter_min_cash');
      -- 0044: no new market without the cash to launch it; the launch fee would be refused and stop the day
      exit when (select f.cash_inr from public.airline_finance f where f.airline_id = al.id) < game.param('bot_enter_min_cash');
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
