# Migration 0063: the price test (new table, values and functions in HEAD) and its three hooks in the selling engine.
HEAD = r"""-- 0063: the price test (spec 14.51; section 21, stage 3, third merge; the owner's yes of 9 Dec 2026).
--
-- Autopilot guesses how much each city pair's travellers mind the price (0057). Its guess starts at the region's figure
-- and, left alone, never gets closer than 70% of the way off (ap_ps_floor). A price test finds the pair's own figure:
-- for ptest_weeks (4) weeks of selling, on the flight weeks priced day by day (those less than rm_near_weeks, 16, weeks
-- out), the route's Saver fare is set ptest_pct (8%) above autopilot's fare one day and 8% below it the next. That costs
-- money while it runs. From the week after, autopilot prices that city pair with its own figure to within about 10%
-- (ptest_err), for the rest of the season.
--
-- IT DOES NOTHING WHILE AUTOPILOT'S KNOWLEDGE IS SWITCHED OFF (autopilot_skill 1, as live today): autopilot then knows
-- every market as the engine does, no test can be started ('Autopilot already knows what this market pays') and the
-- card does not show. Nothing an airline earns changes with this migration: the 200-day fingerprint is unchanged.
--
-- Before it is started the airline is shown what it costs (ptest_cost_rate, 0.5%, of the route's ticket money over the
-- test's weeks: a measured rate, G) and what its price guesses cost it a week now (the score's cause, 0057). A route needs
-- ptest_min_flown (4) flown flight weeks first, and autopilot must be moving its fares (not the price list, 0058).
-- A test whose route closes, or whose airline goes back to the price list, before the end is dropped and teaches
-- nothing. One test per airline and city pair in a season.
--
-- The computer-run airlines have the same ability (the owner, 9 Dec 2026): each tests one route at a time, the one
-- where its price guesses cost the most, when bot_ptest_payback (8) weeks of that loss are more than the test costs.
-- They start it through the same public function a player uses.

create table public.price_tests (
  id         bigint generated always as identity primary key,
  world_id   uuid not null references public.worlds on delete cascade,
  airline_id uuid not null references public.airlines on delete cascade,
  route_id   uuid not null references public.routes on delete cascade,
  a          text not null references public.airports,
  b          text not null references public.airports,
  start_week int not null,               -- the first week of selling at the test's fares
  end_week   int not null,               -- the first week of selling after it: autopilot knows the city pair from here
  cost_est   bigint not null default 0,  -- what the airline was shown before starting: the cost of the test
  lost_week  bigint not null default 0,  -- and what its price guesses cost it a week then
  unique (airline_id, a, b)
);
create index price_tests_world_idx on public.price_tests (world_id);
alter table public.price_tests enable row level security;
grant select on public.price_tests to authenticated;
create policy read_own on public.price_tests for select to authenticated
  using (airline_id in (select id from public.airlines where user_id = (select auth.uid())));
create trigger log_change after insert or update or delete on public.price_tests for each row execute function game.log_change('id', '', '');

insert into public.game_params (key, num, note) values
('ptest_pct', 0.08, 'price test: how far above and below autopilot''s fare the Saver fare is set on alternate days (0063)'),
('ptest_weeks', 4, 'price test: weeks of selling it runs'),
('ptest_err', 0.05, 'price test: how far off autopilot''s figure for the city pair still is afterwards (one standard deviation, in logs, capped at two: within about 10%)'),
('ptest_cost_rate', 0.005, 'price test: its cost as a share of the route''s ticket money over the weeks it runs, shown before it is started (measured 9 Dec 2026: 0.42% over 97 routes, 0.48% on the middle route; the engine does not use it)'),
('ptest_min_flown', 4, 'price test: flown flight weeks a route needs before one can be started'),
('bot_ptest_payback', 8, 'computer-run airlines start a price test on the route where their price guesses cost most when this many weeks of that loss are more than the test costs (0 = they never test)');

-- autopilot's figure for a city pair's price sensitivity once its airline has tested prices there
create or replace function game.pt_psb(p_zc float8, p_err float8, p_airline uuid, p_a text, p_b text, p_psx float8) returns float8
language sql immutable as $$
  select (p_psx * exp(coalesce(p_zc, 0) * coalesce(p_err, 0)
          * greatest(-2, least(2, game.hash_normal('pt:' || p_airline::text || p_a || p_b)))))::float8 $$;

-- every route of an airline and where it stands with a price test: closed | known (tested) | running | list (fares on
-- the price list) | knows (autopilot knows every market: its knowledge is switched off) | early (too few flown weeks) |
-- open (one can be started). With the route's flight weeks among the airline's last four scored ones (the CEO's chair's
-- own four weeks, 0060): how many, their ticket money and seat-km, what the price guesses cost, and the test's cost.
create or replace function game.ptest_routes(p_airline uuid)
returns table (route_id uuid, a text, b text, state text, start_week int, end_week int, weeks int, earned float8, ask float8, lost float8, cost float8)
language sql stable set search_path to '' as $$
  with me as (
    select al.id, al.is_ai, (w.game_day + 6) / 7 + 1 as nxt,   -- the next week of selling
           game.params_for(al.world_id) as j,
           coalesce((select n.pricing from public.airline_rm n where n.airline_id = al.id), 'autopilot') = 'list' and not al.is_ai as plist
      from public.airlines al join public.worlds w on w.id = al.world_id
     where al.id = p_airline),
  zz as (
    select me.*, game.ap_z(case when me.is_ai then coalesce((me.j ->> 'bot_skill')::float8, (me.j ->> 'autopilot_skill')::float8)
                                else (me.j ->> 'autopilot_skill')::float8 end,
                           (me.j ->> 'ap_skill_top')::float8, (me.j ->> 'ap_skill_ref')::float8) as z
      from me),
  sc as (
    select s.route_id, s.ask::float8 as ask, s.earned::float8 as earned, coalesce(s.c_ps, 0)::float8 as c_ps,
           dense_rank() over (order by s.week desc) as k
      from public.route_week_scores s
      join public.routes x on x.id = s.route_id
     where x.airline_id = p_airline),
  l4 as (
    select sc.route_id, count(*)::int as weeks, sum(sc.earned) as earned, sum(sc.ask) as ask, sum(sc.c_ps) as lost
      from sc where sc.k <= 4 group by sc.route_id)
  select r.id, least(r.origin, r.dest), greatest(r.origin, r.dest),
         case when r.status <> 'open' then 'closed'
              when t.id is not null and t.end_week <= zz.nxt then 'known'
              when t.id is not null then 'running'
              when zz.plist then 'list'
              when zz.z <= 0 then 'knows'
              when coalesce(l4.weeks, 0) < game.param('ptest_min_flown') then 'early'
              else 'open' end,
         t.start_week, t.end_week, coalesce(l4.weeks, 0), coalesce(l4.earned, 0), coalesce(l4.ask, 0), coalesce(l4.lost, 0),
         (coalesce(l4.earned, 0) / greatest(1, coalesce(l4.weeks, 0)) * game.param('ptest_weeks') * game.param('ptest_cost_rate'))::float8
    from public.routes r
    cross join zz
    left join public.price_tests t on t.airline_id = r.airline_id and t.a = least(r.origin, r.dest) and t.b = greatest(r.origin, r.dest)
    left join l4 on l4.route_id = r.id
   where r.airline_id = p_airline $$;

-- the price test on one route, for its airline (read only)
create or replace function public.price_test(p_airline uuid, p_route uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare a public.airlines%rowtype; q record; v_nxt int;
begin
  select * into a from public.airlines where id = p_airline;
  -- coalesce: an airline with no owner (computer-run) makes the comparison null, and "not null" would let anyone through
  if not found or not coalesce(a.user_id = auth.uid() or game.is_server()
      or exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin), false) then
    raise exception 'Not your airline'; end if;
  select * into q from game.ptest_routes(p_airline) x where x.route_id = p_route;
  if not found then raise exception 'Not your route'; end if;
  select (w.game_day + 6) / 7 + 1 into v_nxt from public.worlds w where w.id = a.world_id;
  return jsonb_build_object(
    'state', q.state,
    'pct', round((100 * game.param('ptest_pct'))::numeric)::int, 'weeks', game.param('ptest_weeks')::int,
    'near_weeks', game.param('rm_near_weeks')::int,
    'start_week', q.start_week, 'end_week', q.end_week,
    -- weeks of the test already sold
    'done', case when q.state = 'running' then greatest(0, least(q.end_week - q.start_week, v_nxt - q.start_week)) end,
    'cost', case when q.state = 'open' then round(q.cost::numeric) end,
    'lost_week', case when q.state = 'open' then round((q.lost / greatest(1, q.weeks))::numeric) end,
    'ask_week', case when q.state = 'open' then q.ask / greatest(1, q.weeks) end);
end $$;

-- start one: its fares begin with the next week of selling
create or replace function public.start_price_test(p_airline uuid, p_route uuid) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare rw public.worlds%rowtype; q record; v_nxt int; v_n int := game.param('ptest_weeks')::int;
begin
  rw := game.actor(p_airline, false);
  if rw.status = 'ended' then raise exception 'This season is over'; end if;
  if p_route is null then raise exception 'Choose the route'; end if;
  select * into q from game.ptest_routes(p_airline) x where x.route_id = p_route;
  if not found then raise exception 'Not your route'; end if;
  if q.state = 'closed' then raise exception 'That route is not open';
  elsif q.state = 'running' then raise exception 'A price test is already running on this route';
  elsif q.state in ('known', 'knows') then raise exception 'Autopilot already knows what this market pays';
  elsif q.state = 'list' then raise exception 'Fares are on the price list: let autopilot move them first';
  elsif q.state = 'early' then raise exception 'Fly this route for % weeks first', game.param('ptest_min_flown')::int;
  end if;
  v_nxt := (rw.game_day + 6) / 7 + 1;
  insert into public.price_tests (world_id, airline_id, route_id, a, b, start_week, end_week, cost_est, lost_week)
  values (rw.id, p_airline, p_route, q.a, q.b, v_nxt, v_nxt + v_n, round(q.cost), round(q.lost / greatest(1, q.weeks)));
  return jsonb_build_object('start_week', v_nxt, 'end_week', v_nxt + v_n, 'cost', round(q.cost::numeric));
end $$;

-- each week of selling, before the flight weeks are set up: tests that cannot finish are dropped, and the computer-run
-- airlines start theirs
create or replace function game.ptest_week(p_world uuid, p_day int) returns void
language plpgsql set search_path to '' as $$
declare v_w int := game.week_of(p_day); j jsonb; v_zb float8; v_pay float8; r record;
begin
  delete from public.price_tests t
   where t.world_id = p_world and t.end_week > v_w
     and (exists (select 1 from public.routes x where x.id = t.route_id and x.status <> 'open')
          or exists (select 1 from public.airline_rm n join public.airlines al on al.id = n.airline_id
                      where n.airline_id = t.airline_id and n.pricing = 'list' and not al.is_ai));
  v_pay := coalesce(game.param('bot_ptest_payback'), 0)::float8;
  if v_pay <= 0 then return; end if;
  j := game.params_for(p_world);
  v_zb := game.ap_z(coalesce((j ->> 'bot_skill')::float8, (j ->> 'autopilot_skill')::float8), (j ->> 'ap_skill_top')::float8, (j ->> 'ap_skill_ref')::float8);
  if v_zb <= 0 then return; end if;   -- they know every market already
  for r in
    select distinct on (al.id) al.id as airline_id, q.route_id
      from public.airlines al
      cross join lateral game.ptest_routes(al.id) q
     where al.world_id = p_world and al.is_ai and al.status = 'active'
       and q.state = 'open' and q.lost / greatest(1, q.weeks) * v_pay > q.cost
       and not exists (select 1 from public.price_tests t where t.airline_id = al.id and t.end_week > v_w)   -- one at a time
     order by al.id, q.lost desc, q.route_id
  loop
    begin
      perform public.start_price_test(r.airline_id, r.route_id);
    exception when others then   -- a test that cannot start must never stop the world's day (as 0044)
      raise warning 'price test not started for airline % on route %: %', r.airline_id, r.route_id, sqlerrm;
    end;
  end loop;
end $$;
"""

PATCHES = [
    ('game.rm_setup', [
        ("  v_z float8; v_zb float8;   -- 0057\n",
         "  v_z float8; v_zb float8;   -- 0057\n"
         "  v_pt float8 := game.param('ptest_pct')::float8; v_pe float8 := game.param('ptest_err')::float8;   -- 0063\n"),
        ("         lv.plist                                                         -- 0058: on the price list (one fare for the whole sale)\n",
         "         lv.plist,                                                        -- 0058: on the price list (one fare for the whole sale)\n"
         "         0::float8 as ptest,                                              -- 0063: under a price test: how far its fare is moved each day,\n"
         "         null::float8 as ps0, null::float8 as pf0                         -- and autopilot's own fares, before the test moves them\n"),
        ("  create index on pg_temp._r2 (a, b, week);\n",
         "  create index on pg_temp._r2 (a, b, week);\n"
         "  -- 0063: price tests. A route under one sells above and below autopilot's fare on alternate days, on the flight weeks\n"
         "  -- priced day by day (game.rm_price); once it has run its weeks, autopilot prices that city pair with the pair's own\n"
         "  -- price sensitivity, almost exactly. The fare a flight week ended last week at was the test's: autopilot starts the\n"
         "  -- week from its own (the test's move taken back out), so the test never feeds the fare it is testing around.\n"
         "  -- No row here unless an airline has started a test.\n"
         "  update pg_temp._r2 r\n"
         "     set psb = case when t.end_week <= v_w\n"
         "                    then game.pt_psb(least(1, case when al.is_ai then v_zb else v_z end), v_pe, r.airline_id, r.a, r.b, r.psx) else r.psb end,\n"
         "         ptest = case when t.start_week <= v_w and v_w < t.end_week and r.dw = 1 and not r.plist then v_pt else 0 end,\n"
         "         ps = case when t.start_week < v_w and v_w <= t.end_week and r.n + 1 < v_near and not r.plist\n"
         "                   then round(r.ps / (1 + v_pt * (1 - 2 * ((r.n + 7) % 2))) / 10) * 10 else r.ps end,\n"
         "         pf = case when t.start_week < v_w and v_w <= t.end_week and r.n + 1 < v_near and not r.plist\n"
         "                   then round((round(r.ps / (1 + v_pt * (1 - 2 * ((r.n + 7) % 2))) / 10) * 10 + v_fp * r.rp) / 10) * 10 else r.pf end\n"
         "    from public.price_tests t\n"
         "    join public.airlines al on al.id = t.airline_id\n"
         "   where t.world_id = p_world and t.airline_id = r.airline_id and t.a = r.a and t.b = r.b;\n"
         "  update pg_temp._r2 set ps0 = ps, pf0 = pf where ptest > 0;\n"),
    ]),
    ('game.rm_price', [
        ("  if not p_all then v_lag := 1; end if;\n",
         "  if not p_all then v_lag := 1; end if;\n"
         "  -- 0063: a route under a price test is priced from autopilot's own fare of yesterday, not from the test's: put it\n"
         "  -- back and work out again who would choose whom\n"
         "  perform 1 from pg_temp._r2 where ptest > 0 limit 1;\n"
         "  if found then\n"
         "    update pg_temp._r2 set ps = ps0, pf = pf0 where ptest > 0;\n"
         "    perform game.rm_attract();\n"
         "  end if;\n"),
        ("    from pg_temp._r2 r where r.route_id = n.route_id and r.week = n.week and r.plist;\n",
         "    from pg_temp._r2 r where r.route_id = n.route_id and r.week = n.week and r.plist;\n"
         "  -- 0063: a route under a price test keeps autopilot's fare aside and sells that much above it one day and below it\n"
         "  -- the next (the days swap each week, so a flight week gets as many dear days as cheap ones); Flexi keeps its\n"
         "  -- distance above Saver\n"
         "  update pg_temp._r2 r set ps0 = n.ps, pf0 = n.pf\n"
         "    from pg_temp._np n where n.route_id = r.route_id and n.week = r.week and r.ptest > 0;\n"
         "  update pg_temp._np n\n"
         "     set ps = round(n.ps * (1 + r.ptest * (1 - 2 * ((p_t + r.n) % 2))) / 10) * 10,\n"
         "         pf = round((round(n.ps * (1 + r.ptest * (1 - 2 * ((p_t + r.n) % 2))) / 10) * 10 + v_fp * r.rp) / 10) * 10\n"
         "    from pg_temp._r2 r where r.route_id = n.route_id and r.week = n.week and r.ptest > 0;\n"),
    ]),
    ('game.rm_sell', [
        ("  perform game.rm_know(p_world, p_day);    -- 0057: what autopilot knows of each route\n",
         "  perform game.ptest_week(p_world, p_day);   -- 0063: price tests that cannot finish are dropped; computer-run airlines start theirs\n"
         "  perform game.rm_know(p_world, p_day);    -- 0057: what autopilot knows of each route\n"),
    ]),
    ('game.ap_belief', [
        ("t.psx, game.ap_psb(z.zc, v.pw, v.pfl, coalesce(k.flown, 0), t.psx),",
         "t.psx,\n"
         "         -- 0063: a city pair its airline has tested prices on (as game.rm_setup will see it at the next week of selling)\n"
         "         case when exists (select 1 from public.price_tests pt join public.worlds w on w.id = pt.world_id\n"
         "                            where pt.airline_id = r.airline_id and pt.a = least(r.origin, r.dest) and pt.b = greatest(r.origin, r.dest)\n"
         "                              and pt.end_week <= (w.game_day + 6) / 7 + 1)\n"
         "              then game.pt_psb(z.zc, game.param('ptest_err')::float8, r.airline_id, least(r.origin, r.dest), greatest(r.origin, r.dest), t.psx)\n"
         "              else game.ap_psb(z.zc, v.pw, v.pfl, coalesce(k.flown, 0), t.psx) end,"),
    ]),
]

TAIL = r"""
revoke all on function game.pt_psb(float8, float8, uuid, text, text, float8), game.ptest_routes(uuid), game.ptest_week(uuid, int) from public, anon, authenticated;
revoke all on function public.price_test(uuid, uuid), public.start_price_test(uuid, uuid) from public, anon;
grant execute on function public.price_test(uuid, uuid), public.start_price_test(uuid, uuid) to authenticated, service_role;
"""
