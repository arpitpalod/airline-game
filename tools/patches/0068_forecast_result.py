# Migration 0068: the result of a forecast set by hand, in the feed once its week has flown (the closing list's fourth
# merge, second part; spec 14.56). No game rule changes: the engine only writes down what happened.
HEAD = r"""-- 0068: the result of a forecast set by hand, once its flight week has flown (spec 14.56; the closing list of
-- section 23, merge 4b; section 21: "the result of each hand setting in the feed once its week has flown").
--
-- The rule. When a flight week flies with a forecast set by hand on it (set_forecast, 0061), three figures are counted
-- for that city pair and week, all as multiples of the market's expected travellers:
--   came      = the travellers who came: by type, expected x hidden demand x the week's swing (what game.rm_arrivals sells to)
--   autopilot = its own forecast as the week flew (pg_temp._r2.fcm; 1 where it knows every market)
--   yours     = autopilot's forecast x the hand setting (1 + pct/100)
-- The row keeps pct, came_pct = came against autopilot's forecast (percent), and closer = your forecast was nearer to
-- what came than autopilot's (on a ratio scale: |ln(came/yours)| < |ln(came/autopilot)|); beside them the flight
-- week's score (earned, what it could have earned, what it lost to the forecast: route_week_scores).
-- One private line goes to the airline's feed (news kind 'call'). No game rule changes: nothing here is read by the engine.

create table public.forecast_calls (
  route_id   uuid not null references public.routes(id) on delete cascade,
  week       integer not null,
  world_id   uuid not null references public.worlds(id) on delete cascade,
  airline_id uuid not null references public.airlines(id) on delete cascade,
  game_day   integer not null,
  pct        integer not null,   -- the forecast set by hand, against autopilot's (percent)
  came_pct   numeric not null,   -- the travellers who came, against autopilot's forecast (percent)
  closer     boolean not null,   -- the hand forecast was nearer to what came than autopilot's
  earned     real,               -- the flight week's score (route_week_scores): earned,
  could      real,               --   what the same seats could have earned with the market fully known,
  c_fc       real,               --   and what was lost to the forecast
  primary key (route_id, week)
);
create index forecast_calls_airline_idx on public.forecast_calls (airline_id);
create index forecast_calls_world_idx on public.forecast_calls (world_id);
alter table public.forecast_calls enable row level security;
grant select on public.forecast_calls to authenticated;
create policy read_own on public.forecast_calls for select to authenticated
  using (airline_id in (select id from public.airlines where user_id = (select auth.uid())));

create or replace function game.rm_calls(p_world uuid, p_day integer) returns void
language plpgsql set search_path to '' as $$
declare v_w int := game.week_of(p_day);
begin
  if to_regclass('pg_temp._r2') is null or to_regclass('pg_temp._m2') is null then return; end if;
  with c as (
    insert into public.forecast_calls (route_id, week, world_id, airline_id, game_day, pct, came_pct, closer, earned, could, c_fc)
    select z.route_id, z.week, p_world, z.airline_id, p_day, round((z.infl - 1) * 100)::int,
           round(((t.came / z.fcm - 1) * 100)::numeric, 1),
           abs(ln(t.came / (z.fcm * z.infl))) < abs(ln(t.came / z.fcm)),
           s.earned, s.could, s.c_fc
      from pg_temp._r2 z
      join pg_temp._m2 q on q.a = z.a and q.b = z.b and q.week = z.week
      cross join lateral (select greatest(1e-6, (q.tb * q.gb + q.tl * q.gl + q.tu * q.gu) * q.nz / nullif(q.tb + q.tl + q.tu, 0))::float8 as came) t
      left join public.route_week_scores s on s.route_id = z.route_id and s.week = z.week
     where z.week = v_w and round((z.infl - 1) * 100) <> 0 and z.infl > 0 and z.fcm > 0 and t.came is not null
    on conflict (route_id, week) do nothing
    returning route_id, week, airline_id, pct, came_pct, closer, earned, could)
  insert into public.news (world_id, game_day, airline_id, kind, body, private)
  select p_world, p_day, c.airline_id, 'call',
         ao.city || ' – ' || ad.city || ', week ' || c.week || ': you forecast ' || abs(c.pct) || '% '
           || case when c.pct > 0 then 'more' else 'fewer' end || ' travellers than autopilot; '
           || case when abs(c.came_pct) < 0.5 then 'as many came as it expected'
                   else round(abs(c.came_pct)) || '% ' || case when c.came_pct > 0 then 'more' else 'fewer' end || ' came than it expected' end
           || '. ' || case when c.closer then 'Your forecast was closer.' else 'Autopilot''s was closer.' end
           || case when c.could > 0 then ' The week earned ' || round((100 * c.earned / c.could)::numeric) || ' in every 100 it could.' else '' end,
         true
    from c
    join public.routes r on r.id = c.route_id
    join public.airports ao on ao.iata = r.origin
    join public.airports ad on ad.iata = r.dest;
end $$;
revoke all on function game.rm_calls(uuid, integer) from public, anon, authenticated;
"""

PATCHES = [
    ('game.rm_sell', [
        ("""  perform game.rm_score(p_world, p_day);     -- 0056: the running best paths, and the score of the flight week now flying
""",
         """  perform game.rm_score(p_world, p_day);     -- 0056: the running best paths, and the score of the flight week now flying
  perform game.rm_calls(p_world, p_day);     -- 0068: the result of a forecast set by hand on the flight week now flying
"""),
    ]),
    # the chair: how the airline's own forecasts on this route have turned out so far
    ('public.chair_weeks', [
        ("""      'pricing', coalesce((select n.pricing from public.airline_rm n where n.airline_id = p_airline), 'autopilot'),
""",
         """      'pricing', coalesce((select n.pricing from public.airline_rm n where n.airline_id = p_airline), 'autopilot'),
      -- 0068: the airline's own forecasts on this route that have flown, and how many were nearer than autopilot's
      'calls', (select jsonb_build_object('n', count(*), 'closer', count(*) filter (where fc.closer)) from public.forecast_calls fc where fc.route_id = p_route),
"""),
    ]),
    # the consultant reads the same
    ('public.consultant_data', [
        ("""                     'own_forecast_weeks', q.hand,
""",
         """                     'own_forecast_weeks', q.hand,
                     -- 0068: forecasts set by hand that have flown, and how many were nearer to what came than autopilot's
                     'own_forecasts_flown', (select jsonb_build_object('n', count(*), 'closer_than_autopilot', count(*) filter (where fc.closer))
                                               from public.forecast_calls fc where fc.route_id = q.id),
"""),
    ]),
]

TAIL = r"""
-- ---------- the consultant's playbook, version 7 ----------
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 13. The player''s own forecasts\n\n'
  || 'A player may move autopilot''s forecast for chosen flight weeks of a route (set_forecast). When such a week flies, the game counts the travellers who came against autopilot''s forecast and against the player''s. The look-up selling gives, per route, own_forecast_weeks (set and not yet flown) and own_forecasts_flown: how many have flown and how many were closer than autopilot''s. '
  || 'Where most of a route''s flown forecasts were not closer, say so with the two numbers and recommend handing the weeks still ahead back to autopilot (set_forecast with pct 0). Where most were closer, the player reads that market better than autopilot does: say that too. Fewer than three flown forecasts prove nothing either way: tag it Guessing.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
"""
