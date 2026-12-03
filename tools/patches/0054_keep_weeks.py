# Migration 0054: every flight week kept, and its week-by-week history. Built with tools/fnpatch.py.
HEAD = r"""-- Migration 0054 (spec 14.42; the pricing rebuild of section 21, stage 1, second of three merges): every flight week is
-- kept, and what happened to it in each week of selling is kept as rows. Nothing changes for players: no fare, booking
-- or result moves (the fingerprint is unchanged).
--
-- 1. Flown flight weeks are no longer deleted. Until now game.sell_insights deleted a route's flight week 13 weeks
--    (rm_history_weeks) after it flew. route_weeks grows by one row per route and week flown, which is small (about
--    2,700 rows a game year for 51 routes). Every reader of old weeks already names the weeks it wants.
-- 2. route_week_history: one row per route, flight week and week of selling, written once at the end of that week's
--    selling (game.rm_history, the last step of game.rm_sell) and never changed. One typed column per attribute, so a
--    new attribute is a new column and old rows are untouched. It holds what route_weeks only kept as running totals
--    or packed lists: bookings by traveller type and product, the three fares, the seat values, the money taken, the
--    forecast, the lowest rival fare, travellers turned away and the settings in force that week.
--    The route says whose it is (as route_week_plans), so the row carries no world or airline of its own.
-- 3. world_weeks: one small row per world and week of selling for what moves the whole world: the fare level, the fuel
--    price and the rupee. The data bank now shows a past week's fares at that week's fare level.
-- 4. The data bank's airlines part lists each airline's week-by-week rows for the flight week.
--
-- Not in this file: moving old detail to files (the next merge), and dropping route_weeks' three packed lists
-- (sold_n, price_n, bid_n), which the week sheet and the Seats on sale graph still read until those screens go.

-- ---------- the world's week ----------
create table public.world_weeks (
  world_id    uuid not null references public.worlds on delete cascade,
  week        int not null,              -- the week of selling
  fare_index  real not null,             -- the fare level every fare was priced from that week (14.18)
  fuel_inr_kg real,
  fx_inr_usd  real,
  primary key (world_id, week)
);
alter table public.world_weeks enable row level security;
revoke all on public.world_weeks from anon, authenticated;
grant select on public.world_weeks to authenticated;
create policy read_admin on public.world_weeks for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- ---------- a flight week, week of selling by week of selling ----------
-- Figures are each way for the flight week, as route_weeks. Small types on purpose: this is the table that grows.
create table public.route_week_history (
  route_id   uuid not null references public.routes on delete cascade,
  week       int not null,               -- the flight week
  sell_week  int not null,               -- the week of selling this row records; weeks out = week - sell_week
  price_s    int,                        -- fares on sale at the end of the week: Saver, Flexi, the business cabin
  price_f    int,
  price_b    int,
  rival_low  int,                        -- the lowest economy fare a rival had on sale for the flight week (null: alone)
  fare_min   int,                        -- settings in force: a fare floor and ceiling set by hand
  fare_max   int,
  seats_e    real not null,              -- seats on sale
  seats_b    real not null,
  over_e     real not null,              -- economy seats that may be sold beyond the cabin (overbooking)
  -- booked in this week of selling: business, leisure and budget travellers on Saver (s) and Flexi (f), the business
  -- cabin, and connecting travellers by type
  b_bs real not null, b_bf real not null, b_ls real not null, b_lf real not null, b_us real not null, b_uf real not null,
  b_bb real not null, b_cb real not null, b_cl real not null, b_cu real not null,
  -- booked so far, after this week (route_weeks' running totals at that moment)
  t_be real not null, t_l real not null, t_u real not null, t_b real not null, t_f real not null, t_cx real not null,
  rev_e real not null, rev_f real not null, rev_b real not null, rev_cx real not null,   -- money taken this week
  bid_e real, bid_b real,                -- what a seat was worth: economy, business cabin
  fc_b real, fc_l real, fc_u real,       -- travellers the forecast still expects on the market after this week, by type
  exp_e real,                            -- economy bookings expected by departure
  lost real not null,                    -- travellers turned away this week
  ob real,                               -- settings in force: overbooking (0 off to 1 aggressive)
  saver_days smallint,                   -- Saver closes this many days before departure
  demand_pct smallint,                   -- the forecast moved by hand, in percent
  saver_open boolean not null,
  network    boolean,                    -- network selling on
  by_hand    boolean not null,           -- the flight week had a setting of its own
  policy     text,                       -- the selling way
  primary key (route_id, week, sell_week)
);
-- rows arrive in order of the week of selling and are never changed, so a block-range index finds a span of weeks
create index route_week_history_sell_week on public.route_week_history using brin (sell_week);
alter table public.route_week_history enable row level security;
revoke all on public.route_week_history from anon, authenticated;
grant select on public.route_week_history to authenticated;
create policy read_own on public.route_week_history for select to authenticated
  using (route_id in (select r.id from public.routes r join public.airlines a on a.id = r.airline_id where a.user_id = (select auth.uid())));

-- the last step of a week of selling under the second engine: one row per flight week on sale, and the world's week.
-- It reads the engine's working tables (pg_temp._r2, _b2) and route_weeks as rm_finish left them, and changes nothing
-- the engine reads. A row that is already there is left alone: keeping history must never stop a world.
create or replace function game.rm_history(p_world uuid, p_day int) returns void
language plpgsql set search_path = '' set jit = off as $$
declare
  v_w int := game.week_of(p_day);
  rw public.worlds%rowtype;
begin
  select * into rw from public.worlds where id = p_world;
  insert into public.world_weeks (world_id, week, fare_index, fuel_inr_kg, fx_inr_usd)
  values (p_world, v_w, coalesce(rw.fare_index, 1), rw.fuel_inr_kg, rw.fx_inr_usd)
  on conflict (world_id, week) do nothing;

  insert into public.route_week_history (route_id, week, sell_week, price_s, price_f, price_b, rival_low, fare_min, fare_max,
    seats_e, seats_b, over_e, b_bs, b_bf, b_ls, b_lf, b_us, b_uf, b_bb, b_cb, b_cl, b_cu,
    t_be, t_l, t_u, t_b, t_f, t_cx, rev_e, rev_f, rev_b, rev_cx, bid_e, bid_b, fc_b, fc_l, fc_u, exp_e, lost,
    ob, saver_days, demand_pct, saver_open, network, by_hand, policy)
  select z.route_id, z.week, v_w, round(z.ps)::int, round(z.pf)::int, case when z.sb > 0 then round(z.pb)::int end,
         round(rv.low)::int, round(z.fmin)::int, round(z.fmax)::int,
         z.se, z.sb, greatest(0, z.cap_e - z.se),
         z.g_bs, z.g_bf, z.g_ls, z.g_lf, z.g_us, z.g_uf, z.g_bb, z.g_cxb, z.g_cxl, z.g_cxu,
         x.bk_be, x.bk_l, x.bk_u, x.bk_b, coalesce(x.bk_f, 0), coalesce(x.bk_cx, 0),
         z.rev_e * z.fxm, z.rev_f * z.fxm, z.rev_b * z.fxm, z.rev_cx * z.fxm,
         z.bpe, case when z.sb > 0 then z.bpb end, fc.rb, fc.rl, fc.ru, x.exp_e, z.lost,
         z.ob, z.saver_days, round((z.infl - 1) * 100)::int, z.sopen, z.nw,
         coalesce(wp.policy is not null or wp.overbook is not null or wp.saver_days is not null or wp.fare_min is not null
                  or wp.fare_max is not null or wp.demand_pct is not null, false),
         z.policy
    from pg_temp._r2 z
    join public.route_weeks x on x.route_id = z.route_id and x.week = z.week
    left join (select b.route_id, b.week, sum(b.rb) as rb, sum(b.rl) as rl, sum(b.ru) as ru
                 from pg_temp._b2 b group by b.route_id, b.week) fc on fc.route_id = z.route_id and fc.week = z.week
    left join lateral (select min(case when o.sopen then o.ps else o.pf end) as low
                         from pg_temp._r2 o
                        where o.a = z.a and o.b = z.b and o.week = z.week and o.airline_id <> z.airline_id and o.se > 0) rv on true
    left join public.route_week_plans wp on wp.route_id = z.route_id and wp.week = z.week
  on conflict (route_id, week, sell_week) do nothing;
end $$;
revoke all on function game.rm_history(uuid, int) from public, anon, authenticated;

"""

PATCHES = [
    # the week's history is written once the week's selling is closed
    ('game.rm_sell', [
        ("  perform game.rm_finish(p_world, p_day);\nend",
         "  perform game.rm_finish(p_world, p_day);\n"
         "  perform game.rm_history(p_world, p_day);   -- 0054: the week's row for every flight week on sale; reads only what the engine left\nend"),
    ]),
    # flown flight weeks stay (they were deleted 13 weeks after flying)
    ('game.sell_insights', [
        ("  delete from public.route_weeks where world_id = p_world and week < v_w - g.rm_history_weeks::int;\n",
         "  -- 0054: flown flight weeks are kept (they were deleted rm_history_weeks after flying)\n"),
    ]),
    # the data bank: a past week's fares at that week's own fare level, and each airline's week-by-week rows
    ('game.truth_route', [
        ("  v_ref := m.ref_fare::float8 * coalesce(rw.fare_index, 1)::float8;",
         "  -- 0054: a week of selling already played has its own fare level on record; later weeks use today's\n"
         "  v_ref := m.ref_fare::float8 * coalesce((select ww.fare_index from public.world_weeks ww\n"
         "                                           where ww.world_id = p_world and ww.week = p_week), rw.fare_index, 1)::float8;"),
        ("           'selling_way', x.strategy) order by al.code), '[]'::jsonb)",
         "           'selling_way', x.strategy,\n"
         "           -- 0054: the flight week, week of selling by week of selling (nearest first)\n"
         "           'history', (select coalesce(jsonb_agg(jsonb_build_object(\n"
         "                         'weeks_out', h.week - h.sell_week,\n"
         "                         'business', round((h.b_bs + h.b_bf + h.b_cb)::numeric, 1), 'leisure', round((h.b_ls + h.b_lf + h.b_cl)::numeric, 1),\n"
         "                         'budget', round((h.b_us + h.b_uf + h.b_cu)::numeric, 1), 'business_cabin', round(h.b_bb::numeric, 1),\n"
         "                         'flexi', round((h.b_bf + h.b_lf + h.b_uf)::numeric, 1), 'connecting', round((h.b_cb + h.b_cl + h.b_cu)::numeric, 1),\n"
         "                         'saver', h.price_s, 'flexi_fare', h.price_f, 'business_fare', h.price_b, 'saver_open', h.saver_open,\n"
         "                         'seat_value', round(h.bid_e::numeric), 'rival_low', h.rival_low, 'turned_away', round(h.lost::numeric, 1),\n"
         "                         'taken', round((h.rev_e + h.rev_b)::numeric), 'still_expected', round((h.fc_b + h.fc_l + h.fc_u)::numeric),\n"
         "                         'by_hand', h.by_hand) order by h.sell_week desc), '[]'::jsonb)\n"
         "                         from public.route_week_history h where h.route_id = x.route_id and h.week = x.week)) order by al.code), '[]'::jsonb)"),
    ]),
]

TAIL = ""
