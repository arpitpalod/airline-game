# Migration 0088: the aircraft on offer, as a consultant look-up (card #132; SPEC "Get aircraft").
# Build: python3 -I tools/fnpatch.py tools/patches/0088_consultant_aircraft_offers.py supabase/migrations/0088_consultant_aircraft_offers.sql
# (delete the migration file first: fnpatch reads each function's current definition from the migrations as they stand).

HEAD = r"""-- Migration 0088 (card #132; SPEC "Get aircraft"): the aircraft an airline could get right now, as a look-up.
-- No game rule changes: nothing here is written, and the engine does not read it. Players see no change.
--   * game.aircraft_offers(airline): read only, server only. Everything in it is the world's public pool and prices, except
--     the pool limit, which is this airline's own count of leases in the last 91 days (the rule of lease_aircraft).
--       lessor_pool  the aircraft the lessors hold, by type, business and economy seats and age (0 to 4, 5 to 8, 9 and
--                    older years): how many, rent a month in US dollars (from and to) and how soon a lease arrives;
--       pool_limit   the leases the airline made in the last 91 days, its limit and what it may still lease;
--       new_orders   each type's price and deposit in US dollars, the shortest wait to delivery and whether it lands
--                    before the season ends (order_quote: the first free slot, no holder of any slot is named or counted);
--       wet_leases   each type's rate an hour in US dollars, the wet aircraft still free in the world, the lead time and
--                    the shortest term.
--     No id, airline name or delivery-slot holder is returned.
--   * consultant_lookups: one row, 'aircraft_offers' (kind data), so the consultant and the door are offered it; the
--     look-up is answered by public.consultant_data (its branch below). Edge functions unchanged.
--   * The register (player_actions) is not touched: the may-recommend flags stay as they are.

create function game.aircraft_offers(p_airline uuid) returns jsonb
language plpgsql stable set search_path = '' as $$
declare
  w public.worlds%rowtype;
  v_day int; v_limit int := game.param('pool_lease_max_qtr')::int; v_leased int;
  v_pool jsonb; v_orders jsonb; v_wet jsonb;
begin
  select x.* into w from public.airlines a join public.worlds x on x.id = a.world_id where a.id = p_airline;
  if not found then raise exception 'No such airline'; end if;
  v_day := w.game_day + 1;
  select count(*)::int into v_leased from public.transactions t
   where t.airline_id = p_airline and t.kind = 'lease' and t.game_day > v_day - 91;

  select coalesce(jsonb_agg(jsonb_build_object(
           'type', g.type, 'business_seats', g.biz, 'economy_seats', g.econ, 'age', g.age, 'aircraft', g.n,
           'rent_usd_month_from', g.lo, 'rent_usd_month_to', g.hi, 'arrives_in_days', g.lead)
           order by g.sort, g.biz, g.econ, g.band), '[]'::jsonb) into v_pool
    from (
      select t.sort, t.name as type, p.seats_biz as biz, p.seats_econ as econ, p.band, ps.lead_days as lead,
             (array['0 to 4 years', '5 to 8 years', '9 years and older'])[p.band + 1] as age,
             count(*)::int as n, min(p.rent) as lo, max(p.rent) as hi
        from (select x.type_id, x.seats_biz, x.seats_econ,
                     case when v_day - x.built_day < 5 * 364 then 0 when v_day - x.built_day < 9 * 364 then 1 else 2 end as band,
                     game.lease_rent_usd(w.id, x.type_id, x.built_day, v_day) as rent
                from public.aircraft x where x.world_id = w.id and x.status = 'pool') p
        join public.aircraft_types t on t.id = p.type_id
        cross join lateral game.pool_state(w.id, t.id) ps
       group by t.sort, t.name, p.seats_biz, p.seats_econ, p.band, ps.lead_days
    ) g;

  select coalesce(jsonb_agg(jsonb_build_object(
           'type', t.name, 'price_usd', oq.price_usd, 'deposit_usd', round(oq.price_usd * game.wparam(w.id, 'order_deposit_share')),
           'shortest_wait_days', oq.delivery_day - v_day, 'delivery_week', game.week_of(oq.delivery_day),
           'lands_before_season_end', oq.delivery_day <= w.season_days) order by t.sort), '[]'::jsonb) into v_orders
    from public.aircraft_types t
    cross join lateral game.order_quote(w.id, t.id, v_day) oq;

  select coalesce(jsonb_agg(jsonb_build_object(
           'type', t.name, 'rate_usd_per_block_hour', game.wet_rate_usd(w.id, t.id),
           'free_aircraft', greatest(0, r.n_max - r.n_out), 'aircraft_in_world', r.n_max,
           'arrives_in_days', game.param('wet_lead_days')::int, 'min_weeks', game.param('wet_min_weeks')::int,
           'min_hours_a_day', game.param('wet_min_hours_day')::int) order by t.sort), '[]'::jsonb) into v_wet
    from public.aircraft_types t
    cross join lateral game.wet_room(w.id, t.id) r;

  return jsonb_build_object(
    'game_week', game.week_of(v_day),
    'pool_limit', jsonb_build_object('window_days', 91, 'limit', v_limit, 'leased_in_window', v_leased,
                                     'left', greatest(0, v_limit - v_leased)),
    'lessor_pool', v_pool,
    'new_orders', v_orders,
    'wet_leases', v_wet);
end $$;
revoke all on function game.aircraft_offers(uuid) from public, anon, authenticated;

insert into public.consultant_lookups (name, kind, does, fields, sort) values
('aircraft_offers', 'data', 'What the airline could get right now, from the public market and its own lease count only. lessor_pool: aircraft the lessors hold for a lease, by type, business and economy seats and age (0 to 4, 5 to 8, 9 and older years), with how many, their rent a month in US dollars (from and to) and how many days a lease takes to arrive. pool_limit: how many aircraft this airline leased in the last 91 days, its limit and how many it may still lease. new_orders: each type from the manufacturer, its price and deposit in US dollars, the shortest wait to delivery in days, the week it would land, and whether it lands before the season ends. wet_leases: each type''s rate an hour in US dollars, the wet aircraft still free in the world, the days a wet lease takes to arrive and its shortest term. No other airline''s leases, orders or delivery slots are shown. Money is in US dollars, as the game prices aircraft.', '[]', 10);
"""

PATCHES = [
    ('public.consultant_data', [
        ("  else\n    return jsonb_build_object('error', 'Unknown look-up ' || p_tool);\n",
         "  -- 0088: the aircraft on offer (lessors, new orders, wet leases) and this airline's own lease limit\n"
         "  elsif p_tool = 'aircraft_offers' then\n"
         "    v_out := game.aircraft_offers(v_a);\n"
         "\n"
         "  else\n    return jsonb_build_object('error', 'Unknown look-up ' || p_tool);\n"),
    ]),
]

TAIL = r"""
do $$
declare g record;
begin
  for g in select * from game.lookup_gaps() loop raise exception 'The consultant''s list has a gap: % (%)', g.name, g.why; end loop;
end $$;
"""
