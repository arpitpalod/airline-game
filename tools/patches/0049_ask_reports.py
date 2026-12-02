# Migration 0049: ASK and RPK in the quarterly reports; the consultant reads the airline measures. Built with tools/fnpatch.py.
HEAD = r"""-- Migration 0049: ASK and RPK in the quarterly reports, and the consultant reads the airline measures (spec 15, 2 Dec 2026).
--
-- No rule changes. quarterly_reports gains ask and rpk (public, as airlines publish capacity and traffic), written by
-- game.day_quarter and filled in for every quarter already reported from airline_daily. The consultant's look-up adds
-- RPK, RASK, CASK, CASK ex-fuel and yield for the last 28 days and ASK and RPK by quarter; playbook version 3 names the
-- measures and explains 0047's delay costs, missed connections and brand speeds. Fixed: the routes look-up gave every route
-- a load factor of 0 (whole numbers divided; the consultant's report of 30 Nov 2026 noticed and worked around it). Also fixed:
-- the cost per seat-km against the industry gave only the industry's figure (the airline's own is now beside it); the route's
-- weeks called every traveller who did not fly 'denied boarding' (now the overbooked only, with those on cut flights apart);
-- a lasting change (new duty rules, an airport opening) showed until week 1.

alter table public.quarterly_reports add column if not exists ask numeric,   -- seats x km flown in the quarter
  add column if not exists rpk numeric;                                       -- passengers x km flown in the quarter

-- quarter q covers days 91(q-1)+1 to 91q (game.day_quarter runs on day 91q)
update public.quarterly_reports q set ask = s.ask, rpk = s.rpk
  from (select airline_id, ((game_day + 90) / 91) as quarter, sum(ask) as ask, sum(rpk) as rpk
          from public.airline_daily group by airline_id, (game_day + 90) / 91) s
 where s.airline_id = q.airline_id and s.quarter = q.quarter and q.ask is null;

-- playbook version 3: the measures by name, and what 0047 changed
insert into public.consultant_playbook (version, model, body)
select p.version + 1, p.model, p.body || E'\n\n## 8. The airline measures\n'
  || E'Use the industry''s names, as annual reports do, and say each once in plain words.\n'
  || E'- ASK (available seat-km): seats flown times km; the measure of an airline''s size. RPK (revenue passenger-km): passengers times km.\n'
  || E'- Load factor: RPK over ASK. RASK and CASK: revenue and operating cost per ASK; money is made when RASK is above CASK.\n'
  || E'- CASK ex-fuel: costs the airline controls, without fuel; compare it across quarters to see whether the airline is getting leaner.\n'
  || E'- Yield: ticket revenue per RPK. A higher yield with a falling load factor often means fares are too high.\n'
  || E'- Quarters carry ask and rpk: growth in ASK is growth in size; a share of the world''s ASK is a share of its capacity.\n'
  || E'\n## 9. Delays and brand\n'
  || E'- Late flights come from how much of their flying day each aircraft uses, and from the operating style and maintenance plan. '
  || E'Each region''s passenger rules price a delay: meals, a night, refunds, cash compensation (India pays none for a delay, '
  || E'but Rs 10,000 for a missed connection 3 hours late). Crews are paid overtime. The cost is delays_and_missed_connections.\n'
  || E'- Connecting travellers on a late first flight miss their onward flight and wait for the next one; more flights on the onward route shorten the wait.\n'
  || E'- Brand falls fast (half the gap in about 2.5 weeks) and rebuilds slowly (about 6.5 weeks), toward brand_heading_to. '
  || E'Long delays, missed connections and cancellations lower it. Recommend the operating style or fewer hours an aircraft '
  || E'when delays cost more than the style''s extra fuel.'
  from public.consultant_playbook p where p.active order by p.version desc limit 1;
"""
PATCHES = [
    ('game.day_quarter', [
        ("""  insert into public.quarterly_reports (airline_id, quarter, revenue, op_profit, net_profit, pax, load_factor, rask, cask,
                                        otp, brand, net_worth)""",
         """  insert into public.quarterly_reports (airline_id, quarter, revenue, op_profit, net_profit, pax, load_factor, rask, cask,
                                        otp, brand, net_worth, ask, rpk)"""),
        ("""         al.otp, al.brand, round(fin.cash_inr - fin.debt_inr + coalesce(ast.v, 0) - coalesce(adv.v, 0))""",
         """         al.otp, al.brand, round(fin.cash_inr - fin.debt_inr + coalesce(ast.v, 0) - coalesce(adv.v, 0)),
         s.ask, s.rpk   -- 0049"""),
    ]),
    ('public.consultant_data', [
        ("""      'cost_per_seat_km_vs_industry', (select jsonb_object_agg(b.line, jsonb_build_object('industry_median', round(b.median_inr_ask, 3)))
        from public.cost_benchmarks b where b.world_id = w.id and b.week = (select max(week) from public.cost_benchmarks where world_id = w.id)),""",
         """      -- 0049: the airline's own figure beside the industry's (it had only the industry's), over the benchmark's days
      'cost_per_seat_km_vs_industry', (select jsonb_object_agg(b.line, jsonb_build_object('industry_median', round(b.median_inr_ask, 3), 'yours', round(y.v, 3)))
        from public.cost_benchmarks b
        left join (select x.line, x.v / nullif(p.ask, 0) as v
                     from (select sum(ask) as ask, sum(c_fuel) as fuel, sum(c_rent + c_depr + c_insurance) as aircraft, sum(c_maint) as maint,
                                  sum(c_crew) as crew, sum(c_airport + c_slots) as airports, sum(c_dist + c_marketing) as sales, sum(c_overhead) as office
                             from public.airline_daily where airline_id = v_a and game_day > v_d - game.param('benchmark_days')) p
                    cross join lateral (values ('fuel', p.fuel), ('aircraft', p.aircraft), ('maintenance', p.maint), ('crew', p.crew),
                                               ('airports', p.airports), ('sales', p.sales), ('office', p.office)) x(line, v)) y on y.line = b.line
       where b.world_id = w.id and b.week = (select max(week) from public.cost_benchmarks where world_id = w.id)),"""),
        ("""      'flights', sum(flights), 'cancelled', sum(cancelled), 'groundings', sum(groundings),""",
         """      'flights', round(sum(flights)), 'cancelled', round(sum(cancelled), 1), 'groundings', sum(groundings),   -- 0049: rounded"""),
        ("""      'denied_boarding', denied, 'way_of_selling', strategy) order by week)""",
         """      -- 0049: denied boarding is the overbooked travellers (compensated); travellers on flights cut are counted apart
                                        'denied_boarding', comp, 'on_cancelled_flights', round(greatest(0, coalesce(denied, 0) - coalesce(comp, 0))),
                                        'way_of_selling', strategy) order by week)"""),
        ("""      'shocks_now', (select jsonb_agg(jsonb_build_object('kind', e.kind, 'until_week', game.week_of(e.ends_day), 'details', e.payload))""",
         """      'shocks_now', (select jsonb_agg(jsonb_build_object('kind', e.kind, 'until_week', case when e.ends_day is not null then game.week_of(e.ends_day) end,   -- 0049: none for a lasting change
                                                         'details', e.payload))"""),
        ("""          'passengers', sum(pax), 'load_factor', round(sum(rpk) / nullif(sum(ask), 0), 3),""",
         """          'passengers', sum(pax), 'load_factor', round(sum(rpk) / nullif(sum(ask), 0), 3),
          -- 0049: the airline measures, per seat-km and passenger-km
          'ask', round(sum(ask)), 'rpk', round(sum(rpk)),
          'rask', round(sum(rev_ticket + rev_anc) / nullif(sum(ask), 0), 3),
          'cask', round(sum(c_fuel + c_crew + c_maint + c_airport + c_rent + c_slots + c_dist + c_marketing + c_overhead + c_other
                            + c_depr + c_insurance) / nullif(sum(ask), 0), 3),
          'cask_ex_fuel', round(sum(c_crew + c_maint + c_airport + c_rent + c_slots + c_dist + c_marketing + c_overhead + c_other
                                    + c_depr + c_insurance) / nullif(sum(ask), 0), 3),
          'yield', round(sum(rev_ticket) / nullif(sum(rpk), 0), 3),"""),
        ("""        'seats_28d', d.seats, 'passengers_28d', d.pax, 'load_factor_28d', round(d.pax / nullif(d.seats, 0), 3),""",
         """        'seats_28d', d.seats, 'passengers_28d', d.pax, 'load_factor_28d', round(d.pax::numeric / nullif(d.seats, 0), 3),   -- 0049: was whole-number division (always 0)"""),
        ("""                                                       'tax', round(q.tax_inr), 'load_factor', q.load_factor, 'rank', q.rank) order by q.quarter desc)""",
         """                                                       'tax', round(q.tax_inr), 'load_factor', q.load_factor, 'rank', q.rank,
                                                       'ask', round(q.ask), 'rpk', round(q.rpk)) order by q.quarter desc)   -- 0049"""),
    ]),
]
TAIL = ""
