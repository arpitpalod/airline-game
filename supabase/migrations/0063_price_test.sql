-- 0063: the price test (spec 14.51; section 21, stage 3, third merge; the owner's yes of 9 Dec 2026).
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

-- game.rm_setup
CREATE OR REPLACE FUNCTION game.rm_setup(p_world uuid, p_day integer)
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
  v_z float8; v_zb float8;   -- 0057
  v_pt float8 := game.param('ptest_pct')::float8; v_pe float8 := game.param('ptest_err')::float8;   -- 0063
begin
  select * into rw from public.worlds where id = p_world;
  select * into g from pg_temp._g;
  -- 0057: how far autopilot is from the truth (0: it knows the market as the engine does), and each market's own
  -- price sensitivity in this world against the region's (hidden; the truth)
  v_z := game.ap_z(g.autopilot_skill, g.ap_skill_top, g.ap_skill_ref);
  v_zb := game.ap_z(coalesce(g.bot_skill, g.autopilot_skill), g.ap_skill_top, g.ap_skill_ref);   -- the computer-run airlines' own level
  drop table if exists pg_temp._ps;
  create temp table _ps on commit drop as
  select q.a, q.b, game.market_psx(p_world, q.a, q.b, g.ps_market_sd) as psx from (select distinct a, b from pg_temp._cap) q;

  -- booking curves over the whole sale, n weeks before the flight week: business, leisure, visiting friends, and the
  -- early tail; p* = the share already decided before week n; band = week n's time band for the bid price
  drop table if exists pg_temp._c2;
  create temp table _c2 on commit drop as
  with k as (select n, (n + 0.5)::float8 as x from generate_series(0, v_h - 1) n),
  raw as (select n, x ^ g.book_shape_biz * exp(greatest(-300, least(300, -x / g.book_scale_biz))) as b, x ^ g.book_shape_lei * exp(greatest(-300, least(300, -x / g.book_scale_lei))) as l,
                 x ^ g.book_shape_bud * exp(greatest(-300, least(300, -x / g.book_scale_bud))) as u, x * exp(greatest(-300, least(300, -x / v_es))) as e from k),
  nrm as (select n, b / sum(b) over () as b, l / sum(l) over () as l, u / sum(u) over () as u, e / sum(e) over () as e from raw)
  select n, b, l, u, e,
         coalesce(sum(b) over w, 0) as pb, coalesce(sum(l) over w, 0) as pl, coalesce(sum(u) over w, 0) as pu,
         coalesce(sum(e) over w, 0) as pe,
         case when n <= 1 then 0 when n <= 4 then 1 when n <= 12 then 2 else 3 end as band
    from nrm window w as (order by n desc rows between unbounded preceding and 1 preceding);

  -- festivals and events by market and flight week (as the first engine), for demand, the early tail and the
  -- computer-run airlines' Top fares weeks
  drop table if exists pg_temp._ev2;
  create temp table _ev2 on commit drop as
  select q.a, q.b, q.week,
         (1 + sum(e.biz - 1) / 7.0)::float8 as fb, (1 + sum(e.lei - 1) / 7.0)::float8 as fl, (1 + sum(e.bud - 1) / 7.0)::float8 as fu
    from (select distinct c.a, c.b, c.week, m.intl from pg_temp._cap c join public.markets m on m.a = c.a and m.b = c.b) q
    join public.airports pa on pa.iata = q.a
    join public.airports pb on pb.iata = q.b
    cross join generate_series(0, 6) dd
    join public.demand_events e
      on (((q.week - 1) * 7 + dd) % 364 + 1 - e.start_doy + 364) % 364 < e.days
     and e.region = v_region
     and (e.domestic is null or e.domestic = not q.intl)
     and (e.airports is null or q.a = any (e.airports) or q.b = any (e.airports))
     and (e.regions is null or pa.region = any (e.regions) or pb.region = any (e.regions))
   group by q.a, q.b, q.week;

  -- each flight week on sale: its seats, what is sold, its levers (week, then route, then network), and the parts of
  -- travellers' choice that do not depend on its fares
  drop table if exists pg_temp._r2;
  create temp table _r2 on commit drop as
  with ax as materialized (
    select q.airline_id, t.d_biz, t.d_lei, t.d_bud
      from (select distinct airline_id from pg_temp._cap) q cross join lateral game.anc_terms(q.airline_id) t)
  select x.route_id, x.week, x.week - v_w as n, x.airline_id, c.a, c.b, m.intl, m.km::float8 as km,
         m.ref_fare::float8 as ref, m.ref_fare::float8 * coalesce(rw.fare_index, 1)::float8 as rp,
         case when m.intl then 1 + coalesce(po.usd_share, 0) * (rw.fx_inr_usd / game.wparam(p_world, 'fx_ref_inr_usd') - 1) else 1 end::float8 as fxm,
         c.seats_e as se, c.seats_b as sb,
         p.network as nw, p.conn_pct::float8 as cpct, p.conn_share::float8 as cshare,
         lv.policy, s.bp_mult::float8 as bpm, s.markup_mult::float8 as mkm, s.lo2::float8 as lo, s.hi2::float8 as hi,
         s.follow_gap::float8 as gap, lv.ob, lv.saver_days, lv.fare_min::float8 as fmin, lv.fare_max::float8 as fmax, lv.infl,
         c.seats_e * (1 + lv.ob * ns.e) as cap_e, c.seats_b * (1 + lv.ob * ns.b) as cap_b,
         ns.e as nse, ns.b as nsb,   -- no-shows expected (share of bookings), economy and business
         (x.bk_be + x.bk_l + x.bk_u)::float8 as s_e, x.bk_b::float8 as s_b, x.bk_cx::float8 as s_cx, x.listed,
         -- utilities apart from the fare (as the first engine's), per traveller type
         g.seg_biz_a - g.seg_biz_price * ax.d_biz + g.seg_biz_freq * ln(1 + c.trips / 7) + g.seg_biz_comfort * c.comf_e * sqrt(c.block_h)
           + g.seg_biz_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as ube,
         g.seg_biz_a + g.seg_biz_cabin_a + g.seg_biz_freq * ln(1 + c.trips / 7) + g.seg_biz_comfort * c.comf_b * sqrt(c.block_h)
           + g.seg_biz_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as ubb,
         g.seg_lei_a - g.seg_lei_price * ax.d_lei + g.seg_lei_freq * ln(1 + c.trips / 7) + g.seg_lei_comfort * c.comf_e * sqrt(c.block_h)
           + g.seg_lei_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as ule,
         g.seg_bud_a - g.seg_bud_price * ax.d_bud + g.seg_bud_freq * ln(1 + c.trips / 7) + g.seg_bud_comfort * c.comf_e * sqrt(c.block_h)
           + g.seg_bud_brand * (al.brand - 50) / 50 + coalesce(po.util_bonus, 0) as uue,
         -- fares and bid prices carried from last week (a new flight week starts at the reference fare)
         coalesce(x.price_e, round(m.ref_fare * coalesce(rw.fare_index, 1)))::float8 as ps,
         coalesce(x.price_f, round(m.ref_fare * coalesce(rw.fare_index, 1) * (1 + v_fp)))::float8 as pf,
         coalesce(x.price_b, round(m.ref_fare * coalesce(rw.fare_index, 1) * g.biz_fare_mult))::float8 as pb,
         0::float8 as bpe, 0::float8 as bpb, true as sopen,
         greatest(0, c.seats_e * (1 + lv.ob * ns.e) - (x.bk_be + x.bk_l + x.bk_u))::float8 as re,
         greatest(0, c.seats_b * (1 + lv.ob * ns.b) - x.bk_b)::float8 as rb,
         0::float8 as xbs, 0::float8 as xbf, 0::float8 as xbb, 0::float8 as xls, 0::float8 as xlf, 0::float8 as xus, 0::float8 as xuf,
         -- this week's bookings and money, by traveller type and product (cxb, cxl, cxu: connections)
         0::float8 as g_bs, 0::float8 as g_bf, 0::float8 as g_bb, 0::float8 as g_ls, 0::float8 as g_lf, 0::float8 as g_us, 0::float8 as g_uf,
         0::float8 as g_cxb, 0::float8 as g_cxl, 0::float8 as g_cxu,
         0::float8 as rev_e, 0::float8 as rev_f, 0::float8 as rev_b, 0::float8 as rev_cx, 0::float8 as lost, 0::float8 as exp_e,
         -- far flight weeks sell all of this week's travellers on its first day (1 = a day's seventh, 7 = the whole week)
         case when x.week - v_w >= v_near then 7 else 1 end::float8 as dw,
         -- 0057: the market's own price sensitivity (truth), autopilot's estimate of it, and its forecast against the
         -- market's expected travellers (1: it knows them)
         tp.psx, game.ap_psb(zz.zc, g.ap_ps_weeks, g.ap_ps_floor, coalesce(kn.flown, 0), tp.psx) as psb,
         case when zz.z > 0 then exp(greatest(-3, least(3,
                game.ap_lvl(zz.zc, g.ap_obs_sd, coalesce(kn.flown, 0), coalesce(kn.prior_err, 0), coalesce(kn.prior_sd, 0), coalesce(kn.obs_sum, 0))
                + game.ap_eps(zz.z, g.ap_fc_week_sd, x.route_id, x.week)))) else 1 end::float8 as fcm,
         zz.zc * least(1, greatest(0, coalesce(g.ap_rival_lag, 0))) as lagw,   -- the share of rivals' moves in a week it sees late
         null::float8 as xb0, null::float8 as xl0, null::float8 as xu0,   -- its own offer when the week's selling began
         0::float8 as l_ps, 0::float8 as l_rv, 0::float8 as l_ot,         -- money lost this week, by cause (game.rm_price)
         lv.plist,                                                        -- 0058: on the price list (one fare for the whole sale)
         0::float8 as ptest,                                              -- 0063: under a price test: how far its fare is moved each day,
         null::float8 as ps0, null::float8 as pf0                         -- and autopilot's own fares, before the test moves them
    from public.route_weeks x
    join pg_temp._cap c on c.route_id = x.route_id and c.week = x.week
    join public.route_plans p on p.route_id = x.route_id
    join public.markets m on m.a = c.a and m.b = c.b
    join public.airlines al on al.id = x.airline_id
    join ax on ax.airline_id = x.airline_id
    left join public.pos_options po on po.key = p.sell_where and m.intl
    left join public.airline_rm net on net.airline_id = x.airline_id
    left join public.route_week_plans wp on wp.route_id = x.route_id and wp.week = x.week
    left join public.bot_airlines ba on al.is_ai and ba.code = al.code
    left join pg_temp._ev2 ev on ev.a = c.a and ev.b = c.b and ev.week = c.week
    join pg_temp._ps tp on tp.a = c.a and tp.b = c.b
    left join game.route_knowledge kn on kn.route_id = x.route_id
    cross join lateral (select case when al.is_ai then v_zb else v_z end as z, least(1, case when al.is_ai then v_zb else v_z end) as zc) zz
    cross join lateral (select exp(greatest(-300, least(300, g.noshow_market_sd * game.hash_normal('ns:' || m.a || m.b) - g.noshow_market_sd ^ 2 / 2))) as v) mf
    cross join lateral (select
        coalesce(wp.policy,
                 case when al.is_ai and ev.a is not null and greatest(ev.fb, ev.fl, ev.fu) > 1.05 then 'top' end,   -- festival weeks
                 p.strategy) as policy,
        game.param('rm_ob_' || coalesce(wp.overbook, p.overbook, net.overbook, 'standard'))::float8 as ob,
        -- 0058: Saver sold to the last day (0) is written as -7 days, so it is on sale through the flight week itself
        (select case when s.d <= 0 then -7 else s.d end
           from (select coalesce(wp.saver_days, p.saver_days, net.saver_days, case when ba.style ilike 'full service%' then 14 else 7 end) as d) s) as saver_days,
        coalesce(net.pricing, 'autopilot') = 'list' and not al.is_ai as plist,
        wp.fare_min, wp.fare_max, 1 + coalesce(wp.demand_pct, 0) / 100.0 as infl) lv
    join public.rm_strategies s on s.key = lv.policy
    cross join lateral (select
        (m.n_biz * g.noshow_biz + m.n_lei * g.noshow_lei + m.n_bud * g.noshow_bud) / nullif(m.n_biz + m.n_lei + m.n_bud, 0) * mf.v as e,
        g.noshow_biz * mf.v as b) ns
   where x.world_id = p_world and x.week >= v_w and x.flown_e is null;
  create index on pg_temp._r2 (route_id, week);
  create index on pg_temp._r2 (a, b, week);
  -- 0063: price tests. A route under one sells above and below autopilot's fare on alternate days, on the flight weeks
  -- priced day by day (game.rm_price); once it has run its weeks, autopilot prices that city pair with the pair's own
  -- price sensitivity, almost exactly. The fare a flight week ended last week at was the test's: autopilot starts the
  -- week from its own (the test's move taken back out), so the test never feeds the fare it is testing around.
  -- No row here unless an airline has started a test.
  update pg_temp._r2 r
     set psb = case when t.end_week <= v_w
                    then game.pt_psb(least(1, case when al.is_ai then v_zb else v_z end), v_pe, r.airline_id, r.a, r.b, r.psx) else r.psb end,
         ptest = case when t.start_week <= v_w and v_w < t.end_week and r.dw = 1 and not r.plist then v_pt else 0 end,
         ps = case when t.start_week < v_w and v_w <= t.end_week and r.n + 1 < v_near and not r.plist
                   then round(r.ps / (1 + v_pt * (1 - 2 * ((r.n + 7) % 2))) / 10) * 10 else r.ps end,
         pf = case when t.start_week < v_w and v_w <= t.end_week and r.n + 1 < v_near and not r.plist
                   then round((round(r.ps / (1 + v_pt * (1 - 2 * ((r.n + 7) % 2))) / 10) * 10 + v_fp * r.rp) / 10) * 10 else r.pf end
    from public.price_tests t
    join public.airlines al on al.id = t.airline_id
   where t.world_id = p_world and t.airline_id = r.airline_id and t.a = r.a and t.b = r.b;
  update pg_temp._r2 set ps0 = ps, pf0 = pf where ptest > 0;

  -- each market and flight week: this week's travellers by type (with the week's swing, gems and the early tail), the
  -- whole week's travellers the airlines expect (season, growth and festivals; not the swing or gems), and the outside
  -- airlines on markets beyond the home region
  drop table if exists pg_temp._m2;
  create temp table _m2 on commit drop as
  with mk as (
    select r.a, r.b, r.week, min(r.n) as n, bool_or(r.intl) as intl, min(r.listed) = v_w as opening
      from pg_temp._r2 r group by r.a, r.b, r.week),
  sf as (
    select mk.a, mk.b, mk.week, mk.n, mk.intl, mk.opening, m.n_biz::float8 as nb, m.n_lei::float8 as nl, m.n_bud::float8 as nu,
           m.km::float8 as km, s.biz, s.lei, s.bud,
           power(1 + case when mk.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end, ((mk.week - 1) * 7 + 3) / 364.0)
             * rw.demand_scale as grow
      from mk join public.markets m on m.a = mk.a and m.b = mk.b
      join public.season_factors s
        on s.month = ((g.season_start_month::int - 1 + ((((mk.week - 1) * 7 + 4 - 1) % 364) * 12) / 364) % 12) + 1)
  select sf.a, sf.b, sf.week, sf.n, sf.intl, sf.opening, sf.km,
         7 * sf.nb * sf.biz * coalesce(ev.fb, 1) * sf.grow as tb,
         7 * sf.nl * sf.lei * coalesce(ev.fl, 1) * sf.grow as tl,
         7 * sf.nu * sf.bud * coalesce(ev.fu, 1) * sf.grow as tu,
         least(0.9, case when sf.intl then v_ei else v_ed end + case when ev.a is not null then v_ee else 0 end) as th,
         coalesce(gm.fb, 1) as gb, coalesce(gm.fl, 1) as gl, coalesce(gm.fu, 1) as gu,
         exp(greatest(-300, least(300, g.demand_noise_sd / sqrt(7) * game.hash_normal(p_world::text || sf.a || sf.b || sf.week) - g.demand_noise_sd ^ 2 / 14))) as nz,
         0::float8 as ab, 0::float8 as al, 0::float8 as au,
         0::float8 as ob_, 0::float8 as ol, 0::float8 as ou,   -- outside airlines' attraction (fixed for the week)
         0::float8 as cb_, 0::float8 as cl, 0::float8 as cu,   -- connections' attraction (set each day)
         0::float8 as sbt, 0::float8 as slt, 0::float8 as sut, -- everything's attraction on the market this day
         tps.psx, null::float8 as sbt0, null::float8 as slt0, null::float8 as sut0   -- 0057: and when the week's selling began
    from sf
    join pg_temp._ps tps on tps.a = sf.a and tps.b = sf.b
    left join pg_temp._ev2 ev on ev.a = sf.a and ev.b = sf.b and ev.week = sf.week
    left join (
      select q.a, q.b, r.week,
             exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_biz)))))) as fb, exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_lei)))))) as fl,
             exp(greatest(-300, least(300, sum(ln(greatest(0.2, 1 + (r.m - 1) * r.w_bud)))))) as fu
        from (select distinct a, b from pg_temp._r2) q
        join public.airports pa on pa.iata = q.a
        join public.airports pb on pb.iata = q.b
        join game.gem_rows(p_world, v_w, v_w + v_h - 1) r
          on (r.scope = 'airport' and r.a in (q.a, q.b)) or (r.scope = 'pair' and r.a = q.a and r.b = q.b)
          or (r.scope = 'country' and ((pa.country = r.country and pb.home = v_region) or (pb.country = r.country and pa.home = v_region)))
       group by q.a, q.b, r.week) gm on gm.a = sf.a and gm.b = sf.b and gm.week = sf.week;
  create index on pg_temp._m2 (a, b, week);
  -- airlines outside the world (as the first engine): every seat they need
  update pg_temp._m2 q set
    ob_ = game.sell_x(g.seg_biz_a - g.seg_biz_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case when q.km > g.outside_nonstop_km then g.conn_stop_biz else 0 end)
            + g.seg_biz_freq * ln(1 + g.outside_freq) + g.seg_biz_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_biz_brand * (g.outside_brand - 50) / 50, g.nest_lambda),
    ol = game.sell_x(g.seg_lei_a - g.seg_lei_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case when q.km > g.outside_nonstop_km then g.conn_stop_lei else 0 end)
            + g.seg_lei_freq * ln(1 + g.outside_freq) + g.seg_lei_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_lei_brand * (g.outside_brand - 50) / 50, g.nest_lambda),
    ou = game.sell_x(g.seg_bud_a - g.seg_bud_price * (coalesce(rw.fare_index, 1)::float8 * g.outside_fare * q.psx + (1 - q.psx) + case when q.km > g.outside_nonstop_km then g.conn_stop_bud else 0 end)
            + g.seg_bud_freq * ln(1 + g.outside_freq) + g.seg_bud_comfort * g.outside_comfort * sqrt(q.km / 830 + 0.6) + g.seg_bud_brand * (g.outside_brand - 50) / 50, g.nest_lambda)
    from public.airports pa, public.airports pb
   where pa.iata = q.a and pb.iata = q.b and g.outside_on > 0
     and pa.home is distinct from v_region and pb.home is distinct from v_region;

end $function$;

-- game.rm_price
CREATE OR REPLACE FUNCTION game.rm_price(p_t integer, p_all boolean, p_wide boolean DEFAULT NULL::boolean)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
 SET jit TO 'off'
AS $function$
declare
  g record;
  v_pc float8 := game.param('rm_pax_cost')::float8;
  v_fp float8 := game.param('rm_flexi_premium')::float8;
  v_lag float8 := 0;   -- 0057
begin
  select * into g from pg_temp._g;
  -- 0057: on the days after a week's first, autopilot sees a share of its rivals' offers (r.lagw) as they stood
  -- when the week's selling began
  if not p_all then v_lag := 1; end if;
  -- 0063: a route under a price test is priced from autopilot's own fare of yesterday, not from the test's: put it
  -- back and work out again who would choose whom
  perform 1 from pg_temp._r2 where ptest > 0 limit 1;
  if found then
    update pg_temp._r2 set ps = ps0, pf = pf0 where ptest > 0;
    perform game.rm_attract();
  end if;
  -- the state of each flight week now: the rest of this week's travellers, the chance to fly, its shares, the price
  -- sensitivity of each traveller type, and the lowest rival economy fare that week
  drop table if exists pg_temp._st;
  create temp table _st on commit drop as
  select r.route_id, r.week, c.band as cb, r.ref, r.ps, r.pb, r.re, r.rb,
         -- (a flight week opening on its market also has everyone who would have booked by now: the airlines know it)
         (1 - p_t / 7.0) * q.tb * (c.b + case when q.opening then c.pb else 0 end) * r.infl * r.fcm as nb,   -- 0057: as autopilot believes them
         (1 - p_t / 7.0) * q.tl * ((1 - q.th) * (c.l + case when q.opening then c.pl else 0 end)
                                   + q.th * (c.e + case when q.opening then c.pe else 0 end)) * r.infl * r.fcm as nl,
         (1 - p_t / 7.0) * q.tu * ((1 - q.th) * (c.u + case when q.opening then c.pu else 0 end)
                                   + q.th * (c.e + case when q.opening then c.pe else 0 end)) * r.infl * r.fcm as nu,
         y.pb as fb, y.pl as fl, y.pu as fu, y.sb, y.sbb, y.sl, y.su, lo.lo,
         -- 0057: the market as autopilot sees it, and the same figures with the rivals as they are this morning
         v.sbt, v.slt, v.sut, yn.pb as fbn, yn.pl as fln, yn.pu as fun, yn.sb as sbn, yn.sl as sln, yn.su as sun,
         g.seg_biz_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.sb * (1 - g.nest_lambda * (1 - yn.pb))) as kbn,
         g.seg_lei_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.sl * (1 - g.nest_lambda * (1 - yn.pl))) as kln,
         g.seg_bud_price * r.psb / (g.nest_lambda * r.ref) * (1 - yn.su * (1 - g.nest_lambda * (1 - yn.pu))) as kun,
         g.seg_biz_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.sb * (1 - g.nest_lambda * (1 - y.pb))) as kb,
         g.seg_lei_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.sl * (1 - g.nest_lambda * (1 - y.pl))) as kl,
         g.seg_bud_price * r.psb / (g.nest_lambda * r.ref) * (1 - y.su * (1 - g.nest_lambda * (1 - y.pu))) as ku,
         g.seg_biz_price * r.psb / (g.nest_lambda * r.ref * g.biz_fare_mult) * (1 - y.sbb * (1 - g.nest_lambda * (1 - y.pb))) as kbb
    from pg_temp._r2 r
    join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
    join pg_temp._c2 c on c.n = r.n
    -- 0057: the market as autopilot sees it: its own offer now, its rivals' partly as the week began
    cross join lateral (select
        case when v_lag * r.lagw > 0 and q.sbt0 is not null then greatest(0, q.sbt + v_lag * r.lagw * ((q.sbt0 - r.xb0) - (q.sbt - (r.xbs + r.xbf + r.xbb)))) else q.sbt end as sbt,
        case when v_lag * r.lagw > 0 and q.slt0 is not null then greatest(0, q.slt + v_lag * r.lagw * ((q.slt0 - r.xl0) - (q.slt - (r.xls + r.xlf)))) else q.slt end as slt,
        case when v_lag * r.lagw > 0 and q.sut0 is not null then greatest(0, q.sut + v_lag * r.lagw * ((q.sut0 - r.xu0) - (q.sut - (r.xus + r.xuf)))) else q.sut end as sut) v
    cross join lateral (select
        coalesce(power(v.sbt, g.nest_lambda) / (1 + power(v.sbt, g.nest_lambda)), 0) as pb,
        coalesce(power(v.slt, g.nest_lambda) / (1 + power(v.slt, g.nest_lambda)), 0) as pl,
        coalesce(power(v.sut, g.nest_lambda) / (1 + power(v.sut, g.nest_lambda)), 0) as pu,
        coalesce((r.xbs + r.xbf) / nullif(v.sbt, 0), 0) as sb, coalesce(r.xbb / nullif(v.sbt, 0), 0) as sbb,
        coalesce((r.xls + r.xlf) / nullif(v.slt, 0), 0) as sl, coalesce((r.xus + r.xuf) / nullif(v.sut, 0), 0) as su) y
    cross join lateral (select
        coalesce(power(q.sbt, g.nest_lambda) / (1 + power(q.sbt, g.nest_lambda)), 0) as pb,
        coalesce(power(q.slt, g.nest_lambda) / (1 + power(q.slt, g.nest_lambda)), 0) as pl,
        coalesce(power(q.sut, g.nest_lambda) / (1 + power(q.sut, g.nest_lambda)), 0) as pu,
        coalesce((r.xbs + r.xbf) / nullif(q.sbt, 0), 0) as sb,
        coalesce((r.xls + r.xlf) / nullif(q.slt, 0), 0) as sl, coalesce((r.xus + r.xuf) / nullif(q.sut, 0), 0) as su) yn
    cross join lateral (select min(case when o.sopen then o.ps else o.pf end) as lo from pg_temp._r2 o
                         where o.a = r.a and o.b = r.b and o.week = r.week and o.airline_id <> r.airline_id) lo
   where p_all or r.dw = 1;
  create index on pg_temp._st (route_id, week);

  -- each band's expected bookings at today's fares, how fast they fall with the fare, and c = its demand at cost plus
  -- its markup before the bid price
  update pg_temp._b2 b set e = z.e, k = z.k, eb = z.eb, kb = z.kb,
         ce = case when z.k > 0 then z.e * exp(greatest(-300, least(300, -z.k * (v_pc * z.ref + 1 / z.k - z.ps)))) else 0 end,
         cbz = case when z.kb > 0 then z.eb * exp(greatest(-300, least(300, -z.kb * (v_pc * z.ref * g.biz_fare_mult + 1 / z.kb - z.pb)))) else 0 end
    from (select y.route_id, y.week, y.band, y.ref, y.ps, y.pb, y.e, case when y.e > 1e-9 then y.ke / y.e else 0 end as k,
                 y.eb, case when y.eb > 1e-9 then y.kz / y.eb else 0 end as kb
            from (select b0.route_id, b0.week, b0.band, s.ref, s.ps, s.pb,
                         v.rb * s.fb * s.sb + v.rl * s.fl * s.sl + v.ru * s.fu * s.su as e,
                         v.rb * s.fb * s.sb * s.kb + v.rl * s.fl * s.sl * s.kl + v.ru * s.fu * s.su * s.ku as ke,
                         v.rb * s.fb * s.sbb as eb, v.rb * s.fb * s.sbb * s.kbb as kz
                    from pg_temp._b2 b0 join pg_temp._st s on s.route_id = b0.route_id and s.week = b0.week
                    cross join lateral (select b0.rb + case when s.cb = b0.band then s.nb else 0 end as rb,
                                               b0.rl + case when s.cb = b0.band then s.nl else 0 end as rl,
                                               b0.ru + case when s.cb = b0.band then s.nu else 0 end as ru) v) y) z
   where z.route_id = b.route_id and z.week = b.week and z.band = b.band;

  -- the bid prices: a one-band estimate, then two Newton steps (zero while the demand fits the seats left)
  drop table if exists pg_temp._bp;
  create temp table _bp on commit drop as
  select s.route_id, s.week, s.re, s.rb,
         case when z.ce > s.re + 0.5 and z.ke > 0 then ln(z.ce / greatest(s.re, 0.5)) / (z.ke / z.ce) else 0 end as bpe,
         case when z.cb > s.rb + 0.5 and z.kb > 0 then ln(z.cb / greatest(s.rb, 0.5)) / (z.kb / z.cb) else 0 end as bpb
    from pg_temp._st s
    join (select route_id, week, sum(ce) as ce, sum(k * ce) as ke, sum(cbz) as cb, sum(kb * cbz) as kb
            from pg_temp._b2 group by route_id, week) z on z.route_id = s.route_id and z.week = s.week;
  for i in 1..2 loop
    drop table if exists pg_temp._bq;
    create temp table _bq on commit drop as
    select p.route_id, p.week, p.re, p.rb,
           greatest(0, case when z.de < 0 and (p.bpe > 0 or z.fe > p.re + 0.5) then p.bpe - (z.fe - p.re) / z.de else p.bpe end) as bpe,
           greatest(0, case when z.db < 0 and (p.bpb > 0 or z.fb > p.rb + 0.5) then p.bpb - (z.fb - p.rb) / z.db else p.bpb end) as bpb
      from pg_temp._bp p
      join (select b.route_id, b.week, sum(b.ce * exp(greatest(-300, least(300, -b.k * p0.bpe)))) as fe, -sum(b.k * b.ce * exp(greatest(-300, least(300, -b.k * p0.bpe)))) as de,
                   sum(b.cbz * exp(greatest(-300, least(300, -b.kb * p0.bpb)))) as fb, -sum(b.kb * b.cbz * exp(greatest(-300, least(300, -b.kb * p0.bpb)))) as db
              from pg_temp._b2 b join pg_temp._bp p0 on p0.route_id = b.route_id and p0.week = b.week
             group by b.route_id, b.week) z on z.route_id = p.route_id and z.week = p.week;
    drop table pg_temp._bp;
    alter table pg_temp._bq rename to _bp;
  end loop;

  -- the fare that earns most from this week's travellers, given the bid price: (fare - cost - policy x bid price) x the
  -- travellers it sells to, by the nested logit with the airline's own fare moved and the rivals' held (Saver and Flexi
  -- move together; business cabin apart). A coarse grid, then a fine one around the best. Solving it this way, rather
  -- than taking 1 / sensitivity at today's share, keeps a fare from swinging between the policy's bounds day to day.
  drop table if exists pg_temp._g0;
  create temp table _g0 on commit drop as
    select r.route_id, r.week, r.ref / r.psb as ref, r.rp, r.ps as p0, r.pb as q0,   -- 0057: ref here only scales the sensitivity
           v_pc * r.ref + r.bpm * p.bpe as c0, v_pc * r.ref * g.biz_fare_mult + r.bpm * p.bpb as d0,
           s.nb, s.nl, s.nu, r.xbs + r.xbf as xb, r.xls + r.xlf as xl, r.xus + r.xuf as xu, r.xbb as xz, s.sbt, s.slt, s.sut
      from pg_temp._r2 r
      join pg_temp._st s on s.route_id = r.route_id and s.week = r.week
      join pg_temp._bp p on p.route_id = r.route_id and p.week = r.week
      join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
     where s.nb + s.nl + s.nu > 1e-9;
  create index on pg_temp._g0 (route_id, week);
  analyze pg_temp._g0;
  -- economy: fares from 0.25 to 3.25 times the reference on a week's first day, within 25% of the fare on the days after
  -- (business cabin: the same on its own fare), then 0.02 steps around the best
  drop table if exists pg_temp._g1;
  create temp table _g1 on commit drop as
  select e.route_id, e.week, e.m, z.m as mz
    from (select distinct on (route_id, week) b0.route_id, b0.week, k.m
            from pg_temp._g0 b0 cross join lateral (select case when coalesce(p_wide, p_all) then 0.25 + 0.1 * i else b0.p0 / b0.rp * (0.75 + 0.05 * i) end::float8 as m
                                                     from generate_series(0, case when coalesce(p_wide, p_all) then 30 else 10 end) i) k
            cross join lateral (select b0.xb * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as b,
                                 b0.xl * exp(greatest(-300, least(300, -g.seg_lei_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as l,
                                 b0.xu * exp(greatest(-300, least(300, -g.seg_bud_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as u) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xb + x1.b) as b, greatest(1e-12, b0.slt - b0.xl + x1.l) as l,
                                 greatest(1e-12, b0.sut - b0.xu + x1.u) as u) i1
      cross join lateral (select b0.nb * (x1.b / i1.b) * (power(i1.b, g.nest_lambda) / (1 + power(i1.b, g.nest_lambda)))
                               + b0.nl * (x1.l / i1.l) * (power(i1.l, g.nest_lambda) / (1 + power(i1.l, g.nest_lambda)))
                               + b0.nu * (x1.u / i1.u) * (power(i1.u, g.nest_lambda) / (1 + power(i1.u, g.nest_lambda))) as d) t
           where b0.xb + b0.xl + b0.xu > 0
           order by b0.route_id, b0.week, (k.m * b0.rp - b0.c0) * t.d desc) e
    full join (select distinct on (route_id, week) b0.route_id, b0.week, k.m
            from pg_temp._g0 b0 cross join lateral (select case when coalesce(p_wide, p_all) then 0.25 + 0.1 * i else b0.q0 / (b0.rp * g.biz_fare_mult) * (0.75 + 0.05 * i) end::float8 as m
                                                     from generate_series(0, case when coalesce(p_wide, p_all) then 30 else 10 end) i) k
            cross join lateral (select b0.xz * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp * g.biz_fare_mult - b0.q0)
                                                                     / (g.nest_lambda * b0.ref * g.biz_fare_mult)))) as z) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xz + x1.z) as z) i1
      cross join lateral (select b0.nb * (x1.z / i1.z) * (power(i1.z, g.nest_lambda) / (1 + power(i1.z, g.nest_lambda))) as d) t
           where b0.xz > 0
           order by b0.route_id, b0.week, (k.m * b0.rp * g.biz_fare_mult - b0.d0) * t.d desc) z on z.route_id = e.route_id and z.week = e.week;
  create index on pg_temp._g1 (route_id, week);
  analyze pg_temp._g1;
  drop table if exists pg_temp._gm;
  create temp table _gm on commit drop as
  select b0.route_id, b0.week, e.m, e.gain, z.m as mz, z.gain as gz
    from pg_temp._g0 b0
    left join lateral (select k.m, (k.m * b0.rp - b0.c0) * t.d as gain
                         from pg_temp._g1 g1 cross join lateral (select greatest(0.05, g1.m + 0.02 * (i - 5))::float8 as m from generate_series(0, 10) i) k
                         cross join lateral (select b0.xb * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as b,
                                 b0.xl * exp(greatest(-300, least(300, -g.seg_lei_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as l,
                                 b0.xu * exp(greatest(-300, least(300, -g.seg_bud_price * (k.m * b0.rp - b0.p0) / (g.nest_lambda * b0.ref)))) as u) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xb + x1.b) as b, greatest(1e-12, b0.slt - b0.xl + x1.l) as l,
                                 greatest(1e-12, b0.sut - b0.xu + x1.u) as u) i1
      cross join lateral (select b0.nb * (x1.b / i1.b) * (power(i1.b, g.nest_lambda) / (1 + power(i1.b, g.nest_lambda)))
                               + b0.nl * (x1.l / i1.l) * (power(i1.l, g.nest_lambda) / (1 + power(i1.l, g.nest_lambda)))
                               + b0.nu * (x1.u / i1.u) * (power(i1.u, g.nest_lambda) / (1 + power(i1.u, g.nest_lambda))) as d) t
                        where g1.route_id = b0.route_id and g1.week = b0.week and g1.m is not null
                        order by 2 desc limit 1) e on true
    left join lateral (select k.m, (k.m * b0.rp * g.biz_fare_mult - b0.d0) * t.d as gain
                         from pg_temp._g1 g1 cross join lateral (select greatest(0.05, g1.mz + 0.02 * (i - 5))::float8 as m from generate_series(0, 10) i) k
                         cross join lateral (select b0.xz * exp(greatest(-300, least(300, -g.seg_biz_price * (k.m * b0.rp * g.biz_fare_mult - b0.q0)
                                                                     / (g.nest_lambda * b0.ref * g.biz_fare_mult)))) as z) x1
      cross join lateral (select greatest(1e-12, b0.sbt - b0.xz + x1.z) as z) i1
      cross join lateral (select b0.nb * (x1.z / i1.z) * (power(i1.z, g.nest_lambda) / (1 + power(i1.z, g.nest_lambda))) as d) t
                        where g1.route_id = b0.route_id and g1.week = b0.week and g1.mz is not null
                        order by 2 desc limit 1) z on true;
  create index on pg_temp._gm (route_id, week);

  -- fares now: the fare that earns most (the last fare's own markup when nobody is expected), scaled by the policy
  drop table if exists pg_temp._np;
  create temp table _np on commit drop as
  select r.route_id, r.week, p.bpe, p.bpb, f.ps, round((f.ps + v_fp * r.rp) / 10) * 10 as pf,
         round(least(r.hi * r.rp * g.biz_fare_mult, greatest(r.lo * r.rp * g.biz_fare_mult,
           v_pc * r.ref * g.biz_fare_mult + r.bpm * p.bpb
             + r.mkm * case when gm.gz > 0 then greatest(0, gm.mz * r.rp * g.biz_fare_mult - (v_pc * r.ref * g.biz_fare_mult + r.bpm * p.bpb))
                            else greatest(0, r.pb - v_pc * r.ref * g.biz_fare_mult - r.bpm * p.bpb) end)) / 10) * 10 as pb
    from pg_temp._r2 r
    join pg_temp._st s on s.route_id = r.route_id and s.week = r.week
    join pg_temp._b2 cb on cb.route_id = r.route_id and cb.week = r.week and cb.band = s.cb
    join pg_temp._bp p on p.route_id = r.route_id and p.week = r.week
    left join pg_temp._gm gm on gm.route_id = r.route_id and gm.week = r.week
    -- within the policy's bounds; the week's own floor and ceiling (the player's) over them (a floor counts up to 10x the
    -- reference fare)
    cross join lateral (select round(least(coalesce(r.fmax, 1e12), greatest(least(coalesce(r.fmin, 0), 10 * r.rp), least(r.hi * r.rp, greatest(r.lo * r.rp,
                    case when r.policy = 'follow' and s.lo is not null
                         then greatest(v_pc * r.ref + p.bpe, s.lo * (1 + r.gap))
                         else v_pc * r.ref + r.bpm * p.bpe + r.mkm * case when gm.gain > 0 then greatest(0, gm.m * r.rp - (v_pc * r.ref + r.bpm * p.bpe))
                                                                         else greatest(0, r.ps - v_pc * r.ref - r.bpm * p.bpe) end end)))) / 10) * 10 as ps) f;
  -- 0058: an airline on its price list sells at the reference fare, at the world's fare level, whatever the search says
  update pg_temp._np n set ps = round(r.rp / 10) * 10, pf = round((round(r.rp / 10) * 10 + v_fp * r.rp) / 10) * 10,
         pb = round(r.rp * g.biz_fare_mult / 10) * 10
    from pg_temp._r2 r where r.route_id = n.route_id and r.week = n.week and r.plist;
  -- 0063: a route under a price test keeps autopilot's fare aside and sells that much above it one day and below it
  -- the next (the days swap each week, so a flight week gets as many dear days as cheap ones); Flexi keeps its
  -- distance above Saver
  update pg_temp._r2 r set ps0 = n.ps, pf0 = n.pf
    from pg_temp._np n where n.route_id = r.route_id and n.week = r.week and r.ptest > 0;
  update pg_temp._np n
     set ps = round(n.ps * (1 + r.ptest * (1 - 2 * ((p_t + r.n) % 2))) / 10) * 10,
         pf = round((round(n.ps * (1 + r.ptest * (1 - 2 * ((p_t + r.n) % 2))) / 10) * 10 + v_fp * r.rp) / 10) * 10
    from pg_temp._r2 r where r.route_id = n.route_id and r.week = n.week and r.ptest > 0;
  -- the new fares, and (0057) the money each leaves behind, by cause, for the score (economy). Against the fare the
  -- same rule would set with the market's own price sensitivity (dp), the rivals' offers of this morning (dr), and
  -- no selling way, price list or hand limit (dx). The loss is about half the fare error squared, times how fast
  -- travellers fall away, times the travellers the step sells to; it is shared by how far each moved the fare.
  update pg_temp._r2 r set bpe = n.bpe, bpb = n.bpb, ps = n.ps, pf = n.pf, pb = n.pb,
         l_ps = r.l_ps + coalesce(c.loss * abs(c.dp) / c.tot, 0), l_rv = r.l_rv + coalesce(c.loss * abs(c.dr) / c.tot, 0),
         l_ot = r.l_ot + coalesce(c.loss * abs(c.dx) / c.tot, 0)
    from pg_temp._np n
    left join (select s.route_id, s.week, d.dp, d.dr, d.dx, abs(d.dp) + abs(d.dr) + abs(d.dx) as tot,
                 0.5 * (e.kes / e.es) * (r0.psx / r0.psb) * (e.es / r0.fcm) * case when r0.dw = 1 then 1.0 / greatest(1, 7 - p_t) else 1 end
                   * (d.dp + d.dr + d.dx) ^ 2 * r0.fxm as loss
            from pg_temp._st s
            join pg_temp._r2 r0 on r0.route_id = s.route_id and r0.week = s.week
            join pg_temp._np n0 on n0.route_id = s.route_id and n0.week = s.week
            join pg_temp._bp p on p.route_id = s.route_id and p.week = s.week
            join pg_temp._gm gm on gm.route_id = s.route_id and gm.week = s.week
            cross join lateral (select
                s.nb * s.fb * s.sb + s.nl * s.fl * s.sl + s.nu * s.fu * s.su as es,
                s.nb * s.fb * s.sb * s.kb + s.nl * s.fl * s.sl * s.kl + s.nu * s.fu * s.su * s.ku as kes,
                s.nb * s.fbn * s.sbn + s.nl * s.fln * s.sln + s.nu * s.fun * s.sun as en,
                s.nb * s.fbn * s.sbn * s.kbn + s.nl * s.fln * s.sln * s.kln + s.nu * s.fun * s.sun * s.kun as ken,
                greatest(0, gm.m * r0.rp - (v_pc * r0.ref + r0.bpm * p.bpe)) as mk) e
            cross join lateral (select
                e.mk * (1 - r0.psb / r0.psx) as dp,
                case when e.en > 1e-9 and e.ken > 0 and e.es > 1e-9 then e.mk * (1 - (e.kes / e.es) / (e.ken / e.en)) else 0 end as dr,
                n0.ps - (gm.m * r0.rp + (1 - r0.bpm) * p.bpe) as dx) d
           where gm.gain > 0 and e.es > 1e-9 and e.kes > 0) c on c.route_id = n.route_id and c.week = n.week and c.tot > 0
   where n.route_id = r.route_id and n.week = r.week;

end $function$;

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
    xb = case when c.open_ then game.sell_x(g.seg_biz_a - g.seg_biz_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_biz + g.conn_detour_biz * (c.det - 1)), g.nest_lambda) else 0 end,
    xl = case when c.open_ then game.sell_x(g.seg_lei_a - g.seg_lei_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_lei + g.conn_detour_lei * (c.det - 1)), g.nest_lambda) else 0 end,
    xu = case when c.open_ then game.sell_x(g.seg_bud_a - g.seg_bud_price * ((c.p1 + c.p2) / c.ref * c.psx + (1 - c.psx) + g.conn_stop_bud + g.conn_detour_bud * (c.det - 1)), g.nest_lambda) else 0 end;
  update pg_temp._m2 q set cb_ = s.xb, cl = s.xl, cu = s.xu
    from (select a, b, week, sum(xb) as xb, sum(xl) as xl, sum(xu) as xu from pg_temp._cn2 group by a, b, week) s
   where s.a = q.a and s.b = q.b and s.week = q.week;
  perform game.rm_attract();
  perform game.rm_oracle(0);   -- 0056: what each seat worth would bring this step (reads only)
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
    perform game.rm_oracle(t);   -- 0056
    perform game.rm_book();
  end loop;
  insert into pg_temp._r2 select * from pg_temp._r2f;
  insert into pg_temp._b2 select * from pg_temp._b2f;

  perform game.rm_finish(p_world, p_day);
  perform game.rm_history(p_world, p_day);   -- 0054: the week's row for every flight week on sale; reads only what the engine left
  perform game.rm_score(p_world, p_day);     -- 0056: the running best paths, and the score of the flight week now flying
  perform game.rm_learn(p_world, p_day);     -- 0057: autopilot counts the flight week now flying
end $function$;

-- game.ap_belief
CREATE OR REPLACE FUNCTION game.ap_belief(p_route uuid, p_week integer, OUT flown integer, OUT prior_src text, OUT psx double precision, OUT psb double precision, OUT lvl double precision, OUT eps double precision, OUT fcm double precision)
 RETURNS record
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select coalesce(k.flown, 0), coalesce(k.prior_src, 'none'), t.psx,
         -- 0063: a city pair its airline has tested prices on (as game.rm_setup will see it at the next week of selling)
         case when exists (select 1 from public.price_tests pt join public.worlds w on w.id = pt.world_id
                            where pt.airline_id = r.airline_id and pt.a = least(r.origin, r.dest) and pt.b = greatest(r.origin, r.dest)
                              and pt.end_week <= (w.game_day + 6) / 7 + 1)
              then game.pt_psb(z.zc, game.param('ptest_err')::float8, r.airline_id, least(r.origin, r.dest), greatest(r.origin, r.dest), t.psx)
              else game.ap_psb(z.zc, v.pw, v.pfl, coalesce(k.flown, 0), t.psx) end,
         l.lvl, e.eps, case when z.z > 0 then exp(greatest(-3, least(3, l.lvl + e.eps))) else 1 end
    from public.routes r
    join public.airlines al on al.id = r.airline_id
    left join game.route_knowledge k on k.route_id = r.id
    cross join lateral (select game.params_for(r.world_id) as j) pj
    cross join lateral (select (pj.j ->> 'ap_ps_weeks')::float8 as pw, (pj.j ->> 'ap_ps_floor')::float8 as pfl, (pj.j ->> 'ap_obs_sd')::float8 as so, (pj.j ->> 'ap_fc_week_sd')::float8 as fsd,
                               game.ap_z(case when al.is_ai then coalesce((pj.j ->> 'bot_skill')::float8, (pj.j ->> 'autopilot_skill')::float8) else (pj.j ->> 'autopilot_skill')::float8 end,
                                         (pj.j ->> 'ap_skill_top')::float8, (pj.j ->> 'ap_skill_ref')::float8) as z0) v
    cross join lateral (select v.z0 as z, least(1, v.z0) as zc) z
    cross join lateral (select game.market_psx(r.world_id, least(r.origin, r.dest), greatest(r.origin, r.dest), (pj.j ->> 'ps_market_sd')::float8) as psx) t
    cross join lateral (select game.ap_lvl(z.zc, v.so, coalesce(k.flown, 0), coalesce(k.prior_err, 0), coalesce(k.prior_sd, 0), coalesce(k.obs_sum, 0)) as lvl) l
    cross join lateral (select game.ap_eps(z.z, v.fsd, r.id, p_week) as eps) e
   where r.id = p_route $function$;

revoke all on function game.pt_psb(float8, float8, uuid, text, text, float8), game.ptest_routes(uuid), game.ptest_week(uuid, int) from public, anon, authenticated;
revoke all on function public.price_test(uuid, uuid), public.start_price_test(uuid, uuid) from public, anon;
grant execute on function public.price_test(uuid, uuid), public.start_price_test(uuid, uuid) to authenticated, service_role;
