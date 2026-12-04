# Migration 0056: the score. Built with tools/fnpatch.py.
GRID = [0, 0.1, 0.2, 0.35, 0.5, 0.7, 0.95, 1.25, 1.6, 2.1]   # the seat worths tried, as shares of the reference fare
# for each seat worth: the best fare's place on the grid, as one whole number (the gain in whole rupees, then the place in
# the low five bits), so the search needs no arrays; the travellers and money are then read at that place
AGG_E = ',\n                 '.join(f'max((round((f.f - (v_pc + {v}) * f.ref) * f.d)::bigint << 5) + f.j) as e{i}' for i, v in enumerate(GRID))
AGG_Z = ',\n                 '.join(f'max((round((f.fz - (v_pc + {v}) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z{i}' for i, v in enumerate(GRID))
PICK = lambda arr, p: 'array[' + ', '.join(f'y.{arr}[(y.{p}{k} & 31)::int + 1]' for k in range(len(GRID))) + ']'
HEAD = (r"""-- Migration 0056 (spec 14.44; the pricing rebuild of section 21, stage 1, third merge): the score. For every route and
-- flown flight week: what it earned, what it could have earned with full knowledge and the same seats, that gap as
-- seats flown empty and seats sold too cheaply, and what more seats would have earned. Nothing changes for players:
-- no fare, booking or result moves (the fingerprint is unchanged) and no player screen shows it yet.
--
-- What "could earn" is. Each selling day the engine sets a fare to earn the most above what a seat is worth (its bid
-- price), with the rivals' offers held as they are. It has to guess the seat's worth, because it does not know who is
-- still to come. Looking back, the right worth is one number for the whole sale: the one at which the seats just sell
-- out (or nothing, when there are seats to spare). So, on every selling day, game.rm_oracle works out for ten such
-- worths the fare the same rule would set, with that day's real travellers and the rivals as they really were, and
-- adds up the travellers and the money each would bring. When the flight week has flown, game.rm_score picks the
-- worth that fills the seats and reads off the money: that is what the flight week could have earned. The same sum
-- with nothing for the seat's worth is what the market would have paid with seats to spare.
-- The business cabin is scored the same way on its own seats; connecting travellers are left as they were.

-- the running sums per flight week on sale: working state, not kept once the week is scored
create table game.route_week_oracle (
  route_id  uuid not null references public.routes on delete cascade,
  week      int not null,
  from_week int not null,                -- the first week of selling counted (a flight week already on sale when this
                                         -- arrived is scored from then on, against the seats and money it had left)
  sold0_e   float8 not null,             -- before from_week: economy seats sold to local travellers,
  sold0_b   float8 not null,             -- business-cabin seats sold,
  rev0_e    float8 not null,             -- money taken from local economy travellers, and from the business cabin
  rev0_b    float8 not null,
  qe float8[] not null, re float8[] not null,   -- by seat worth: economy travellers and money on the best path
  qb float8[] not null, rb float8[] not null,   -- the same for the business cabin
  primary key (route_id, week)
);
revoke all on game.route_week_oracle from public, anon, authenticated;

-- the score of a flown flight week: kept for good. Figures are each way for the week, as route_weeks.
create table public.route_week_scores (
  route_id   uuid not null references public.routes on delete cascade,
  week       int not null,               -- the flight week
  from_week  int not null,               -- the first week of selling the score covers
  whole      boolean not null,           -- it covers the whole sale (nothing was sold before from_week)
  ask        real not null,              -- seat-kilometres, to turn the money into RASK
  earned     real not null,              -- ticket money taken in those weeks: local economy, business cabin, connections
  could      real not null,              -- the most it could have taken with full knowledge and the same seats
  best_path  real not null,              -- the money on the best path itself. It can be less than earned: the best path earns the most
                                         -- after the cost of carrying each traveller, and fares below it can take more money while
                                         -- earning less; could is then set to earned
  pax_cost   real not null,              -- that cost, per economy traveller (a business-cabin traveller: times the business fare multiple)
  could_free real not null,              -- the most the market would have paid with seats to spare
  spoil      real not null,              -- of could - earned: seats that flew empty and could have been sold
  spill      real not null,              -- of could - earned: seats sold too cheaply, while dearer travellers were still to come
  q_e real not null, q_could_e real not null, q_free_e real not null, cap_e real not null,   -- economy, local travellers: carried,
  q_b real not null, q_could_b real not null, q_free_b real not null, cap_b real not null,   -- on the best path, with seats to spare, seats they had
  seat_e     real not null,              -- what an economy seat was worth on the best path (0: seats to spare), a business seat
  seat_b     real not null,
  primary key (route_id, week)
);
alter table public.route_week_scores enable row level security;
revoke all on public.route_week_scores from anon, authenticated;
grant select on public.route_week_scores to authenticated;
-- admins only for now: players see their scores when the two chairs are built (stage 3)
create policy read_admin on public.route_week_scores for select to authenticated
  using (exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

-- the seat worths tried, as shares of the reference fare (a method's grid, not a game value)
create or replace function game.oracle_grid() returns float8[]
language sql immutable as $$ select array[""" + ", ".join(str(v) for v in GRID) + r"""]::float8[] $$;

create or replace function game.vadd(a float8[], b float8[]) returns float8[]
language sql immutable as $$
  select array_agg(coalesce(t.x, 0) + coalesce(t.y, 0) order by t.i) from unnest(a, b) with ordinality t(x, y, i)
$$;

-- One selling step, just before its bookings: for each flight week priced now and each seat worth, the fare the
-- engine's own rule would set (the most above cost and seat worth, rivals held) and what it brings. It reads the
-- engine's working tables and writes only its own (pg_temp._or).
create or replace function game.rm_oracle(p_t int) returns void
language plpgsql set search_path = '' set jit = off set enable_memoize = off as $$
declare
  g record;
  v_daily int := 3;   -- flight weeks this many weeks out or nearer are worked every day; the rest once a week, on day one
  v_pc float8 := game.param('rm_pax_cost')::float8;
  v_fp float8 := game.param('rm_flexi_premium')::float8;
  v_fxb float8 := game.param('rm_flex_biz')::float8;
  v_fxl float8 := game.param('rm_flex_lei')::float8;
  v_fxu float8 := game.param('rm_flex_bud')::float8;
  v_mu float8 := greatest(0.01, game.param('rm_fare_nest'))::float8;
begin
  select * into g from pg_temp._g;
  create temp table if not exists _or (route_id uuid, week int, qe float8[], re float8[], qb float8[], rb float8[],
                                       primary key (route_id, week)) on commit drop;
  insert into pg_temp._or as o (route_id, week, qe, re, qb, rb)
  with base as materialized (
    select r.route_id, r.week, r.ref, r.rp, r.ps, r.pb, r.fxm, r.sb > 0 as hasb,
           case when r.dw > 1 then 15 else 30 end as npts,   -- a far flight week, with few travellers yet, on every other fare
           q.ab * w.w as ab, q.al * w.w as al, q.au * w.w as au,   -- this step's travellers, as they really came
           -- what the airline's economy offer is worth to each traveller type at the fares on sale, seats left or not
           game.sell_x(game.rm_iv(u.bs, u.bf, r.sopen, v_mu), g.nest_lambda) as xb,
           game.sell_x(game.rm_iv(u.ls, u.lf, r.sopen, v_mu), g.nest_lambda) as xl,
           game.sell_x(game.rm_iv(u.us, u.uf, r.sopen, v_mu), g.nest_lambda) as xu,
           game.rm_fshare(u.bs, u.bf, r.sopen, v_mu) as fb, game.rm_fshare(u.ls, u.lf, r.sopen, v_mu) as fl,
           game.rm_fshare(u.us, u.uf, r.sopen, v_mu) as fu,
           case when r.sb > 0 then game.sell_x(r.ubb - g.seg_biz_price * r.pb / (r.ref * g.biz_fare_mult), g.nest_lambda) else 0 end as xz,
           -- everyone else in the market as they were: rivals with seats, connections, airlines outside the world
           greatest(0, q.sbt - (r.xbs + r.xbf)) as ob, greatest(0, q.slt - (r.xls + r.xlf)) as ol,
           greatest(0, q.sut - (r.xus + r.xuf)) as ou, greatest(0, q.sbt - r.xbb) as oz
      from pg_temp._r2 r
      join pg_temp._m2 q on q.a = r.a and q.b = r.b and q.week = r.week
      cross join lateral (select r.ube - g.seg_biz_price * r.ps / r.ref as bs, r.ube - g.seg_biz_price * (r.pf / r.ref - v_fxb) as bf,
                                 r.ule - g.seg_lei_price * r.ps / r.ref as ls, r.ule - g.seg_lei_price * (r.pf / r.ref - v_fxl) as lf,
                                 r.uue - g.seg_bud_price * r.ps / r.ref as us, r.uue - g.seg_bud_price * (r.pf / r.ref - v_fxu) as uf) u
      -- the share of the week's travellers this step stands for: a far flight week sells its whole week on day one
      -- (as in the engine); a near one a seventh a day, worked daily in its last weeks and in one go before that
      cross join lateral (select case when r.dw > 1 or (r.n > v_daily and p_t = 0) then 1.0 when r.n <= v_daily then 1 / 7.0 end::float8 as w) w
     where w.w is not null and q.ab + q.al + q.au > 1e-9),
  fare as materialized (   -- fares from 0.3 to 3.2 times the reference: the travellers and the money each brings
    select b.route_id, b.week, b.ref, m.j, m.m * b.rp as f, m.m * b.rp * g.biz_fare_mult as fz,
           dd.db + dd.dl + dd.du as d,
           (dd.db * (m.m * b.rp + b.fb * v_fp * b.ref) + dd.dl * (m.m * b.rp + b.fl * v_fp * b.ref)
            + dd.du * (m.m * b.rp + b.fu * v_fp * b.ref)) * b.fxm as rev,
           dd.dz, dd.dz * m.m * b.rp * g.biz_fare_mult * b.fxm as revz
      from base b
      cross join lateral (select i as j, (0.3 + 2.9 * i / (b.npts - 1))::float8 as m from generate_series(0, b.npts - 1) i) m
      -- (each step below ends in "offset 0" so that it is worked out once per fare: without it the planner folds the
      -- steps into one expression and repeats every exp() many times over)
      cross join lateral (select
          b.xb * exp(greatest(-300, least(300, -g.seg_biz_price * (m.m * b.rp - b.ps) / (g.nest_lambda * b.ref)))) as xb,
          b.xl * exp(greatest(-300, least(300, -g.seg_lei_price * (m.m * b.rp - b.ps) / (g.nest_lambda * b.ref)))) as xl,
          b.xu * exp(greatest(-300, least(300, -g.seg_bud_price * (m.m * b.rp - b.ps) / (g.nest_lambda * b.ref)))) as xu,
          case when b.hasb then b.xz * exp(greatest(-300, least(300, -g.seg_biz_price * (m.m * b.rp * g.biz_fare_mult - b.pb)
                                                 / (g.nest_lambda * b.ref * g.biz_fare_mult)))) else 0 end as xz offset 0) x1
      cross join lateral (select
          b.ab * x1.xb * game.sell_k(greatest(1e-12, b.ob + x1.xb), g.nest_lambda) as db,
          b.al * x1.xl * game.sell_k(greatest(1e-12, b.ol + x1.xl), g.nest_lambda) as dl,
          b.au * x1.xu * game.sell_k(greatest(1e-12, b.ou + x1.xu), g.nest_lambda) as du,
          case when b.hasb then b.ab * x1.xz * game.sell_k(greatest(1e-12, b.oz + x1.xz), g.nest_lambda) else 0 end as dz offset 0) dd)
  -- for each seat worth, the fare that earns most above cost and that worth: its travellers and its money
  select y.route_id, y.week, """ + PICK('da', 'e') + """,
         """ + PICK('ra', 'e') + """,
         """ + PICK('dza', 'z') + """,
         """ + PICK('rza', 'z') + """
    from (select f.route_id, f.week,
                 array_agg(f.d order by f.j) as da, array_agg(f.rev order by f.j) as ra,
                 array_agg(f.dz order by f.j) as dza, array_agg(f.revz order by f.j) as rza,
                 """ + AGG_E + """,
                 """ + AGG_Z + """
            from fare f group by f.route_id, f.week) y
  on conflict (route_id, week) do update
    set qe = game.vadd(o.qe, excluded.qe), re = game.vadd(o.re, excluded.re), qb = game.vadd(o.qb, excluded.qb), rb = game.vadd(o.rb, excluded.rb);
end $$;
revoke all on function game.rm_oracle(int) from public, anon, authenticated;

-- The end of a week of selling: the week's sums join the running ones, and the flight week that has now sold its last
-- seat is scored. Reads what the engine left; changes nothing the engine reads.
create or replace function game.rm_score(p_world uuid, p_day int) returns void
language plpgsql set search_path = '' set jit = off as $$
declare
  g record;
  v_w int := game.week_of(p_day);
  v_l float8[] := game.oracle_grid();
begin
  if to_regclass('pg_temp._or') is null then return; end if;
  select * into g from pg_temp._g;
  insert into game.route_week_oracle as o (route_id, week, from_week, sold0_e, sold0_b, rev0_e, rev0_b, qe, re, qb, rb)
  select a.route_id, a.week, v_w, greatest(0, z.s_e - z.s_cx), z.s_b,
         (x.rev_e - coalesce(x.rev_cx, 0)) - (z.rev_e - z.rev_cx) * z.fxm, x.rev_b - z.rev_b * z.fxm,
         a.qe, a.re, a.qb, a.rb
    from pg_temp._or a
    join pg_temp._r2 z on z.route_id = a.route_id and z.week = a.week
    join public.route_weeks x on x.route_id = a.route_id and x.week = a.week
  on conflict (route_id, week) do update
    set qe = game.vadd(o.qe, excluded.qe), re = game.vadd(o.re, excluded.re),
        qb = game.vadd(o.qb, excluded.qb), rb = game.vadd(o.rb, excluded.rb);

  -- the flight week now flying has sold its last seat: score it
  insert into public.route_week_scores (route_id, week, from_week, whole, ask, earned, could, best_path, pax_cost, could_free, spoil, spill,
    q_e, q_could_e, q_free_e, cap_e, q_b, q_could_b, q_free_b, cap_b, seat_e, seat_b)
  select s.route_id, s.week, s.from_week, s.sold0_e + s.sold0_b < 0.5, s.ask,
         s.earned, s.could, s.or_e + s.or_b + s.cx, s.pax_cost, greatest(s.could, s.free_e + s.free_b + s.cx), sp.spoil, s.could - s.earned - sp.spoil,
         s.q_e, s.oq_e, s.fq_e, s.cap_e, s.q_b, s.oq_b, s.fq_b, s.cap_b, s.seat_e, s.seat_b
    from (
      select t.*, t.e_e + t.e_b + t.cx as earned,
             -- never less than what was earned (travellers a rival turned away, who then came, are not in the sums)
             greatest(t.e_e, t.or_e) + greatest(t.e_b, t.or_b) + t.cx as could
        from (
          select o.route_id, o.week, o.from_week, o.sold0_e, o.sold0_b,
                 ((x.seats_e + x.seats_b) * z.km)::float8 as ask,
                 game.param('rm_pax_cost')::float8 * z.ref as pax_cost,
                 (x.rev_e - coalesce(x.rev_cx, 0)) - o.rev0_e as e_e, x.rev_b - o.rev0_b as e_b, coalesce(x.rev_cx, 0)::float8 as cx,
                 (x.bk_be + x.bk_l + x.bk_u - coalesce(x.bk_cx, 0)) - o.sold0_e as q_e, x.bk_b - o.sold0_b as q_b,
                 ce.cap as cap_e, cb.cap as cap_b,
                 pe.q as oq_e, pe.r as or_e, pe.w * z.ref as seat_e, o.qe[1] as fq_e, o.re[1] as free_e,
                 pb.q as oq_b, pb.r as or_b, pb.w * z.ref * z.bm as seat_b, o.qb[1] as fq_b, o.rb[1] as free_b
            from game.route_week_oracle o
            join (select r.route_id, r.week, r.km, r.ref, r.cap_e, r.cap_b, g.biz_fare_mult::float8 as bm
                    from pg_temp._r2 r) z on z.route_id = o.route_id and z.week = o.week
            join public.route_weeks x on x.route_id = o.route_id and x.week = o.week
            -- the seats local travellers had in those weeks: the cabin, less connections, less what was sold before
            cross join lateral (select greatest(0, z.cap_e - coalesce(x.bk_cx, 0) - o.sold0_e)::float8 as cap) ce
            cross join lateral (select greatest(0, z.cap_b - o.sold0_b)::float8 as cap) cb
            cross join lateral game.oracle_pick(o.qe, o.re, v_l, ce.cap) pe
            cross join lateral game.oracle_pick(o.qb, o.rb, v_l, cb.cap) pb
           where o.week = v_w and exists (select 1 from public.routes rt where rt.id = o.route_id and rt.world_id = p_world)) t) s
    cross join lateral (select least(s.could - s.earned,
                                     greatest(0, s.oq_e - s.q_e) * coalesce(s.or_e / nullif(s.oq_e, 0), 0)
                                     + greatest(0, s.oq_b - s.q_b) * coalesce(s.or_b / nullif(s.oq_b, 0), 0)) as spoil) sp
  on conflict (route_id, week) do nothing;
  delete from game.route_week_oracle o using public.routes rt where rt.id = o.route_id and rt.world_id = p_world and o.week <= v_w;
end $$;
revoke all on function game.rm_score(uuid, int) from public, anon, authenticated;

-- from the sums by seat worth, the one that fills the seats: travellers, money and the worth (as a share of the
-- reference fare). Travellers fall as the worth rises; between two worths the money is read off in proportion.
create or replace function game.oracle_pick(p_q float8[], p_r float8[], p_l float8[], p_cap float8,
                                            out q float8, out r float8, out w float8)
language plpgsql immutable as $$
declare n int := array_length(p_q, 1); i int; t float8;
begin
  if n is null or coalesce(p_q[1], 0) <= 0 then q := 0; r := 0; w := 0; return; end if;
  if p_q[1] <= p_cap then q := p_q[1]; r := p_r[1]; w := 0; return; end if;       -- seats to spare
  for i in 1..n - 1 loop
    if p_q[i + 1] <= p_cap then
      t := case when p_q[i] > p_q[i + 1] then (p_q[i] - p_cap) / (p_q[i] - p_q[i + 1]) else 1 end;
      q := p_cap; r := p_r[i] + t * (p_r[i + 1] - p_r[i]); w := p_l[i] + t * (p_l[i + 1] - p_l[i]); return;
    end if;
  end loop;
  q := p_cap; r := p_r[n] * p_cap / p_q[n]; w := p_l[n];                              -- dearer than the grid goes
end $$;

""")

PATCHES = [
    ('game.rm_sell', [
        ("  perform game.rm_attract();\n  perform game.rm_connect();\n  perform game.rm_book();\n",
         "  perform game.rm_attract();\n"
         "  perform game.rm_oracle(0);   -- 0056: what each seat worth would bring this step (reads only)\n"
         "  perform game.rm_connect();\n  perform game.rm_book();\n"),
        ("    perform game.rm_attract();\n    perform game.rm_book();\n",
         "    perform game.rm_attract();\n"
         "    perform game.rm_oracle(t);   -- 0056\n"
         "    perform game.rm_book();\n"),
        ("  perform game.rm_history(p_world, p_day);   -- 0054: the week's row for every flight week on sale; reads only what the engine left\n",
         "  perform game.rm_history(p_world, p_day);   -- 0054: the week's row for every flight week on sale; reads only what the engine left\n"
         "  perform game.rm_score(p_world, p_day);     -- 0056: the running best paths, and the score of the flight week now flying\n"),
    ]),
    # the data bank: each airline's score for a flown flight week
    ('game.truth_route', [
        # a real cast straight to numeric keeps six digits: go through float8 (0054's money taken)
        ("'taken', round((h.rev_e + h.rev_b)::numeric)", "'taken', round((h.rev_e + h.rev_b)::float8::numeric)"),
        ("           'selling_way', x.strategy,\n",
         "           'selling_way', x.strategy,\n"
         "           -- 0056: what the flight week earned of what it could have\n"
         "           'score', (select jsonb_build_object('earned', round(sc.earned::float8::numeric), 'could', round(sc.could::float8::numeric),\n"
         "                       'share', round((sc.earned / nullif(sc.could, 0))::float8::numeric, 3), 'spoil', round(sc.spoil::float8::numeric), 'spill', round(sc.spill::float8::numeric),\n"
         "                       'more_seats', round((sc.could_free - sc.could)::float8::numeric), 'seat_worth', round(sc.seat_e::float8::numeric),\n"
         "                       'rask', round((sc.earned / nullif(sc.ask, 0))::float8::numeric, 2), 'rask_could', round((sc.could / nullif(sc.ask, 0))::float8::numeric, 2),\n"
         "                       'carried', round(sc.q_e::float8::numeric), 'could_carry', round(sc.q_could_e::float8::numeric), 'wanted', round(sc.q_free_e::float8::numeric),\n"
         "                       'seats', round(sc.cap_e::float8::numeric), 'since_week', sc.from_week, 'whole', sc.whole)\n"
         "                       from public.route_week_scores sc where sc.route_id = x.route_id and sc.week = x.week),\n"),
    ]),
]

TAIL = ""
