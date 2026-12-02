# Migration 0052: the second RM engine (spec 20, 14.40). Built with tools/fnpatch.py.
import os
HEAD = r"""-- Migration 0052: revenue management, second engine (spec 20 and 14.40, owner's decisions 2 Dec 2026).
--
-- A rule change for every live world. The first engine set one fare per flight week, moved once a game week, and every
-- traveller of that week booked at it until the seats ran out (no inventory control). This engine prices like airline
-- RM: each day of selling, every airline sets each flight week's fares from a bid price (the seat's opportunity cost:
-- seats left against the demand it still expects, in four time bands with their own traveller mix) plus a markup from
-- how price-sensitive the travellers buying then are, within its RM policy's bounds. Economy sells as Saver and Flexi
-- from the same seats (Saver closes a set number of days before departure); Business is its own cabin. Travellers turned
-- away by a full product choose again among those with seats (recapture). Connections sell only when each route's part
-- of the fare covers its bid price. Overbooking is a network lever placed by each flight week's expected no-shows.
-- Flights sell 52 weeks ahead, with an early tail of leisure and visiting-friends travel. Players set the levers for the
-- network, a route or any single flight week; computer-run airlines use the same engine and levers.
-- worlds.rm: 'v2' for every live world; 'v1' keeps the first engine (the older checks run it, unchanged).

alter table public.worlds add column if not exists rm text not null default 'v2' check (rm in ('v1', 'v2'));

insert into public.game_params (key, num, note) values
('rm_preview_days', 3, 'days of selling a preview runs in each near week (the engine runs 7)'),
('rm_near_weeks', 16, 'flight weeks nearer than this are re-priced every day of selling; farther ones once a week'),
('rm_early_dom', 0.08, 'share of leisure and visiting-friends travel on domestic markets booking early (peaks about rm_early_scale weeks out)'),
('rm_early_intl', 0.20, 'the same on international markets'),
('rm_early_event', 0.15, 'extra early share in festival and event weeks'),
('rm_early_scale', 12, 'weeks before the flight week the early bookers peak'),
('rm_flex_biz', 0.45, 'what Flexi is worth to a business traveller, as a share of the reference fare'),
('rm_flex_lei', 0.10, 'what Flexi is worth to a leisure traveller'),
('rm_flex_bud', 0.03, 'what Flexi is worth to a traveller visiting friends and relatives'),
('rm_fare_nest', 0.15, 'how sharply travellers pick between Saver and Flexi of one airline (the inner nest''s scale; smaller = sharper)'),
('rm_flexi_premium', 0.25, 'Flexi sells at the Saver fare plus this share of the reference fare'),
('rm_pax_cost', 0.15, 'cost of carrying one more traveller (fees, catering, distribution), as a share of the reference fare: the lowest a bid-price fare goes'),
('rm_ob_off', 0, 'overbooking Off: share of expected no-shows sold beyond the seats'),
('rm_ob_careful', 0.4, 'overbooking Careful (about 1 in 10,000 travellers bumped)'),
('rm_ob_standard', 0.7, 'overbooking Standard (about 1 in 1,000 bumped)'),
('rm_ob_aggressive', 1, 'overbooking Aggressive (about 6 in 1,000 bumped, almost no seat flown empty for no-shows)'),
('brand_denied_k', 200, 'brand points lost for each traveller in a hundred who could not board on an overbooked flight (0052)')
on conflict (key) do nothing;
update public.game_params set num = 52, note = 'flights go on sale this many weeks before the week they fly (52 from 0052)' where key = 'sale_weeks';

-- the policies' bid-price weights and fare bounds (G, Admin screen): fare = per-traveller cost + bp_mult x bid price
-- + markup_mult x markup, within lo2 and hi2 times the reference fare
alter table public.rm_strategies add column if not exists bp_mult numeric not null default 1 check (bp_mult between 0 and 3),
  add column if not exists markup_mult numeric not null default 1 check (markup_mult between 0 and 3),
  add column if not exists lo2 numeric not null default 0.6 check (lo2 > 0),
  add column if not exists hi2 numeric not null default 2.4 check (hi2 > 0);
update public.rm_strategies set bp_mult = v.bp, markup_mult = v.mk, lo2 = v.lo, hi2 = v.hi
  from (values ('fill', 0.75, 0.9, 0.5, 1.8), ('balanced', 1.0, 1.0, 0.6, 2.4), ('top', 1.3, 1.15, 0.75, 3.0),
               ('follow', 1.0, 1.0, 0.6, 2.4)) v(k, bp, mk, lo, hi)
 where key = v.k;

-- the levers: network (airline_rm), route (route_plans: strategy, and the two below), flight week (route_week_plans)
create table public.airline_rm (
  airline_id uuid primary key references public.airlines on delete cascade,
  policy text not null default 'balanced' references public.rm_strategies,
  overbook text not null default 'standard' check (overbook in ('off', 'careful', 'standard', 'aggressive')),
  saver_days int not null default 7 check (saver_days in (3, 7, 14, 21))
);
alter table public.route_plans add column if not exists overbook text check (overbook in ('off', 'careful', 'standard', 'aggressive')),
  add column if not exists saver_days int check (saver_days in (3, 7, 14, 21));
create table public.route_week_plans (
  route_id uuid not null references public.routes on delete cascade,
  week int not null,
  policy text references public.rm_strategies,
  overbook text check (overbook in ('off', 'careful', 'standard', 'aggressive')),
  saver_days int check (saver_days in (3, 7, 14, 21)),
  fare_min int check (fare_min > 0),
  fare_max int check (fare_max > 0),
  demand_pct int check (demand_pct between -50 and 100),
  set_day int,
  primary key (route_id, week),
  check (fare_max is null or fare_min is null or fare_max > fare_min)
);
alter table public.airline_rm enable row level security;
alter table public.route_week_plans enable row level security;
revoke all on public.airline_rm, public.route_week_plans from anon, authenticated;
grant select on public.airline_rm, public.route_week_plans to authenticated;
create policy read_own on public.airline_rm for select to authenticated
  using (airline_id in (select a.id from public.airlines a where a.user_id = (select auth.uid())));
create policy read_own on public.route_week_plans for select to authenticated
  using (route_id in (select r.id from public.routes r join public.airlines a on a.id = r.airline_id where a.user_id = (select auth.uid())));

-- what each flight week records under the second engine (null under the first, so its results are unchanged)
alter table public.route_weeks
  add column if not exists price_f int,          -- Flexi fare now
  add column if not exists saver_open boolean,   -- Saver on sale now
  add column if not exists bid_e numeric,        -- bid price now, economy and business (rupees)
  add column if not exists bid_b numeric,
  add column if not exists bk_f numeric,         -- Flexi bookings (inside bk_be + bk_l + bk_u)
  add column if not exists rev_f numeric,        -- their revenue (inside rev_e)
  add column if not exists ob_e numeric,         -- seats sold beyond the cabin allowed now (overbooking)
  add column if not exists exp_e numeric,        -- economy bookings expected by departure at today's fares
  add column if not exists spoil numeric,        -- seats flown empty (when the week flies)
  add column if not exists sold_n real[],        -- the booking curve: seats sold by weeks before the flight week ([1] = in the week before)
  add column if not exists price_n int[],        -- the Saver (or, when closed, Flexi) fare at each of those points
  add column if not exists bid_n int[];          -- the economy bid price at each of those points

@@ENGINE@@
"""
_d = os.path.dirname(os.path.abspath(__file__))
HEAD = HEAD.replace("@@ENGINE@@", open(os.path.join(_d, "0052_gvals.sql")).read() + open(os.path.join(_d, "0052_engine.sql")).read() + open(os.path.join(_d, "0052_api.sql")).read())

PATCHES = [
    ('game.sell_week', [
        ("  drop table if exists pg_temp._g;   -- 0043: the stages read the game values from here\n  create temp table _g on commit drop as select * from jsonb_to_record(game.params_for(p_world)) as x(   -- 0027: the world's own values (growth)\n    seg_biz_a float8, seg_biz_price float8, seg_biz_freq float8, seg_biz_comfort float8, seg_biz_brand float8,\n    seg_lei_a float8, seg_lei_price float8, seg_lei_freq float8, seg_lei_comfort float8, seg_lei_brand float8,\n    seg_bud_a float8, seg_bud_price float8, seg_bud_freq float8, seg_bud_comfort float8, seg_bud_brand float8,\n    biz_fare_mult float8, nest_lambda float8, biz_downgrade_share float8, seg_biz_cabin_a float8,\n    growth_year float8, growth_year_intl float8, season_start_month float8, demand_noise_sd float8,\n    book_shape_biz float8, book_scale_biz float8, book_shape_lei float8, book_scale_lei float8,\n    book_shape_bud float8, book_scale_bud float8, fare_ramp_power float8,\n    noshow_biz float8, noshow_lei float8, noshow_bud float8, noshow_market_sd float8, noshow_week_sd float8,\n    denied_comp_inr float8, rm_history_weeks float8, watch_ahead_weeks float8,\n    news_fare_move float8, news_flights_move float8, insight_min_routes float8,\n    cancel_notice_days float8, denied_fare_mult float8,   -- 0033\n    conn_stop_biz float8, conn_stop_lei float8, conn_stop_bud float8, conn_detour_biz float8, conn_detour_lei float8,\n    conn_detour_bud float8, conn_calc_detour float8, outside_on float8, outside_freq float8, outside_fare float8,\n    outside_comfort float8, outside_brand float8, outside_nonstop_km float8, conn_recapture float8, conn_min_leg_km float8);   -- 0039\n",
         "  perform game.sell_g(p_world);   -- 0052: the game values, built by game.sell_g (also for rm_preview)\n"),
        ("  perform game.sell_fares(p_world, p_day);\n  perform game.sell_demand(p_world, p_day);\n  perform game.sell_book(p_world, p_day);\n",
         "  if rw.rm = 'v2' then   -- 0052: the second engine (daily bid-price selling)\n"
         "    perform game.rm_sell(p_world, p_day);\n"
         "  else\n"
         "    perform game.sell_fares(p_world, p_day);\n    perform game.sell_demand(p_world, p_day);\n    perform game.sell_book(p_world, p_day);\n"
         "  end if;\n"),
    ]),
    ('game.sell_fly', [
        ("  -- the money: tickets sold in, refunds and compensation out (compensation is a cost; the rest moves cash only)\n",
         "  -- 0052, second engine: seats flown empty (spoil), and travellers bumped from an overbooked flight dent the brand\n"
         "  if rw.rm = 'v2' then\n"
         "    update public.route_weeks x set spoil = greatest(0, x.seats_e + x.seats_b - x.flown_e - x.flown_b)\n"
         "     where x.world_id = p_world and x.week = v_w;\n"
         "    update public.airlines al set brand = greatest(0, al.brand - game.param('brand_denied_k') * z.bumped / z.pax)\n"
         "      from (select airline_id, sum(comp) as bumped, sum(flown_e + flown_b) as pax from public.route_weeks\n"
         "             where world_id = p_world and week = v_w group by airline_id) z\n"
         "     where al.id = z.airline_id and z.bumped > 0 and z.pax > 0;\n"
         "  end if;\n\n"
         "  -- the money: tickets sold in, refunds and compensation out (compensation is a cost; the rest moves cash only)\n"),
    ]),
]
TAIL = """
revoke all on function game.rm_iv(float8, float8, boolean, float8), game.rm_fshare(float8, float8, boolean, float8),
  game.rm_setup(uuid, int), game.rm_arrivals(boolean), game.rm_bands(), game.rm_sell(uuid, int), game.rm_attract(), game.rm_price(int, boolean, boolean), game.rm_connect(), game.rm_book(), game.rm_finish(uuid, int)
  from public, anon, authenticated;
"""
