-- Migration 0056 (spec 14.44; the pricing rebuild of section 21, stage 1, third merge): the score. For every route and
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
language sql immutable as $$ select array[0, 0.1, 0.2, 0.35, 0.5, 0.7, 0.95, 1.25, 1.6, 2.1]::float8[] $$;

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
  select y.route_id, y.week, array[y.da[(y.e0 & 31)::int + 1], y.da[(y.e1 & 31)::int + 1], y.da[(y.e2 & 31)::int + 1], y.da[(y.e3 & 31)::int + 1], y.da[(y.e4 & 31)::int + 1], y.da[(y.e5 & 31)::int + 1], y.da[(y.e6 & 31)::int + 1], y.da[(y.e7 & 31)::int + 1], y.da[(y.e8 & 31)::int + 1], y.da[(y.e9 & 31)::int + 1]],
         array[y.ra[(y.e0 & 31)::int + 1], y.ra[(y.e1 & 31)::int + 1], y.ra[(y.e2 & 31)::int + 1], y.ra[(y.e3 & 31)::int + 1], y.ra[(y.e4 & 31)::int + 1], y.ra[(y.e5 & 31)::int + 1], y.ra[(y.e6 & 31)::int + 1], y.ra[(y.e7 & 31)::int + 1], y.ra[(y.e8 & 31)::int + 1], y.ra[(y.e9 & 31)::int + 1]],
         array[y.dza[(y.z0 & 31)::int + 1], y.dza[(y.z1 & 31)::int + 1], y.dza[(y.z2 & 31)::int + 1], y.dza[(y.z3 & 31)::int + 1], y.dza[(y.z4 & 31)::int + 1], y.dza[(y.z5 & 31)::int + 1], y.dza[(y.z6 & 31)::int + 1], y.dza[(y.z7 & 31)::int + 1], y.dza[(y.z8 & 31)::int + 1], y.dza[(y.z9 & 31)::int + 1]],
         array[y.rza[(y.z0 & 31)::int + 1], y.rza[(y.z1 & 31)::int + 1], y.rza[(y.z2 & 31)::int + 1], y.rza[(y.z3 & 31)::int + 1], y.rza[(y.z4 & 31)::int + 1], y.rza[(y.z5 & 31)::int + 1], y.rza[(y.z6 & 31)::int + 1], y.rza[(y.z7 & 31)::int + 1], y.rza[(y.z8 & 31)::int + 1], y.rza[(y.z9 & 31)::int + 1]]
    from (select f.route_id, f.week,
                 array_agg(f.d order by f.j) as da, array_agg(f.rev order by f.j) as ra,
                 array_agg(f.dz order by f.j) as dza, array_agg(f.revz order by f.j) as rza,
                 max((round((f.f - (v_pc + 0) * f.ref) * f.d)::bigint << 5) + f.j) as e0,
                 max((round((f.f - (v_pc + 0.1) * f.ref) * f.d)::bigint << 5) + f.j) as e1,
                 max((round((f.f - (v_pc + 0.2) * f.ref) * f.d)::bigint << 5) + f.j) as e2,
                 max((round((f.f - (v_pc + 0.35) * f.ref) * f.d)::bigint << 5) + f.j) as e3,
                 max((round((f.f - (v_pc + 0.5) * f.ref) * f.d)::bigint << 5) + f.j) as e4,
                 max((round((f.f - (v_pc + 0.7) * f.ref) * f.d)::bigint << 5) + f.j) as e5,
                 max((round((f.f - (v_pc + 0.95) * f.ref) * f.d)::bigint << 5) + f.j) as e6,
                 max((round((f.f - (v_pc + 1.25) * f.ref) * f.d)::bigint << 5) + f.j) as e7,
                 max((round((f.f - (v_pc + 1.6) * f.ref) * f.d)::bigint << 5) + f.j) as e8,
                 max((round((f.f - (v_pc + 2.1) * f.ref) * f.d)::bigint << 5) + f.j) as e9,
                 max((round((f.fz - (v_pc + 0) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z0,
                 max((round((f.fz - (v_pc + 0.1) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z1,
                 max((round((f.fz - (v_pc + 0.2) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z2,
                 max((round((f.fz - (v_pc + 0.35) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z3,
                 max((round((f.fz - (v_pc + 0.5) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z4,
                 max((round((f.fz - (v_pc + 0.7) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z5,
                 max((round((f.fz - (v_pc + 0.95) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z6,
                 max((round((f.fz - (v_pc + 1.25) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z7,
                 max((round((f.fz - (v_pc + 1.6) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z8,
                 max((round((f.fz - (v_pc + 2.1) * f.ref * g.biz_fare_mult) * f.dz)::bigint << 5) + f.j) as z9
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
         (l1.km + l2.km) / m.km as det, 0::float8 as p1, 0::float8 as p2, false as open_,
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
    xb = case when c.open_ then game.sell_x(g.seg_biz_a - g.seg_biz_price * ((c.p1 + c.p2) / c.ref + g.conn_stop_biz + g.conn_detour_biz * (c.det - 1)), g.nest_lambda) else 0 end,
    xl = case when c.open_ then game.sell_x(g.seg_lei_a - g.seg_lei_price * ((c.p1 + c.p2) / c.ref + g.conn_stop_lei + g.conn_detour_lei * (c.det - 1)), g.nest_lambda) else 0 end,
    xu = case when c.open_ then game.sell_x(g.seg_bud_a - g.seg_bud_price * ((c.p1 + c.p2) / c.ref + g.conn_stop_bud + g.conn_detour_bud * (c.det - 1)), g.nest_lambda) else 0 end;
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
end $function$;

-- game.truth_route
CREATE OR REPLACE FUNCTION game.truth_route(p_world uuid, p_a text, p_b text, p_week integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  rw public.worlds%rowtype; m public.markets%rowtype; pa public.airports%rowtype; pb public.airports%rowtype;
  g record;
  v_region text; v_now int; v_ref float8; v_lam float8;
  v_sb float8; v_sl float8; v_su float8; v_grow float8;
  v_fb float8; v_fl float8; v_fu float8; v_events jsonb; v_has_ev boolean; v_th float8;
  v_gb float8; v_gl float8; v_gu float8; v_gems jsonb;
  v_nz float8; v_eb float8; v_el float8; v_eu float8; v_tb float8; v_tl float8; v_tu float8;
  v_ub float8; v_ul float8; v_uu float8; v_pb0 float8; v_pl0 float8; v_pu0 float8; v_pb1 float8; v_pl1 float8; v_pu1 float8;
  v_curve jsonb; v_bands jsonb; v_fares jsonb; v_year jsonb; v_feed jsonb; v_air jsonb;
  v_mf float8; v_fly numeric; v_turn numeric; v_seats numeric; v_days int; v_study jsonb; v_country text;
  v_s0b float8; v_s0l float8; v_s0u float8; v_grow0 float8;
begin
  select * into rw from public.worlds where id = p_world;
  if not found then raise exception 'There is no such world'; end if;
  if p_week is null or p_week < 1 then raise exception 'A flight week is 1 or later'; end if;
  select * into m from public.markets where a = least(upper(p_a), upper(p_b)) and b = greatest(upper(p_a), upper(p_b));
  if not found then raise exception 'There is no market between % and %', p_a, p_b; end if;
  select * into pa from public.airports where iata = m.a;
  select * into pb from public.airports where iata = m.b;
  v_region := game.world_region(p_world);
  v_now := game.week_of(rw.game_day + 1);
  select * into g from jsonb_to_record(game.params_for(p_world)) as x(
    seg_biz_a float8, seg_biz_price float8, seg_biz_freq float8, seg_biz_comfort float8,
    seg_lei_a float8, seg_lei_price float8, seg_lei_freq float8, seg_lei_comfort float8,
    seg_bud_a float8, seg_bud_price float8, seg_bud_freq float8, seg_bud_comfort float8,
    biz_fare_mult float8, nest_lambda float8, growth_year float8, growth_year_intl float8, season_start_month float8,
    demand_noise_sd float8, noshow_biz float8, noshow_lei float8, noshow_bud float8, noshow_market_sd float8,
    conn_stop_biz float8, conn_stop_lei float8, conn_stop_bud float8, conn_detour_biz float8, conn_detour_lei float8,
    conn_detour_bud float8, conn_calc_detour float8, conn_recapture float8, conn_min_leg_km float8);
  -- 0054: a week of selling already played has its own fare level on record; later weeks use today's
  v_ref := m.ref_fare::float8 * coalesce((select ww.fare_index from public.world_weeks ww
                                           where ww.world_id = p_world and ww.week = p_week), rw.fare_index, 1)::float8;
  v_lam := g.nest_lambda;

  -- the week's travellers, exactly as game.rm_setup: season, growth and the world's size, festivals and events
  select s.biz, s.lei, s.bud into v_sb, v_sl, v_su from public.season_factors s
   where s.month = ((g.season_start_month::int - 1 + ((((p_week - 1) * 7 + 4 - 1) % 364) * 12) / 364) % 12) + 1;
  v_grow := power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end,
                  ((p_week - 1) * 7 + 3) / 364.0) * rw.demand_scale;
  select (1 + coalesce(sum(e.biz - 1), 0) / 7.0)::float8, (1 + coalesce(sum(e.lei - 1), 0) / 7.0)::float8,
         (1 + coalesce(sum(e.bud - 1), 0) / 7.0)::float8, coalesce(jsonb_agg(distinct e.name), '[]'::jsonb), count(*) > 0
    into v_fb, v_fl, v_fu, v_events, v_has_ev
    from generate_series(0, 6) dd
    join public.demand_events e
      on (((p_week - 1) * 7 + dd) % 364 + 1 - e.start_doy + 364) % 364 < e.days
     and e.region = v_region
     and (e.domestic is null or e.domestic = not m.intl)
     and (e.airports is null or m.a = any (e.airports) or m.b = any (e.airports))
     and (e.regions is null or pa.region = any (e.regions) or pb.region = any (e.regions));
  v_th := least(0.9, case when m.intl then game.param('rm_early_intl') else game.param('rm_early_dom') end::float8
                     + case when v_has_ev then game.param('rm_early_event')::float8 else 0 end);
  -- hidden demand (gems) and the week's swing: what the airlines do not expect
  -- (greatest and least skip a null, so a week with no gem must give 0 before them, not the 300 limit)
  select exp(greatest(-300, least(300, coalesce(sum(ln(x.fb)), 0)))), exp(greatest(-300, least(300, coalesce(sum(ln(x.fl)), 0)))),
         exp(greatest(-300, least(300, coalesce(sum(ln(x.fu)), 0)))),
         coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'factor', round(x.m::numeric, 2)) order by x.kind), '[]'::jsonb)
    into v_gb, v_gl, v_gu, v_gems
    from game.gem_market(p_world, m.a, m.b, p_week, p_week) x;
  v_nz := exp(greatest(-300, least(300, g.demand_noise_sd / sqrt(7) * game.hash_normal(p_world::text || m.a || m.b || p_week)
                                        - g.demand_noise_sd ^ 2 / 14)));
  v_eb := 7 * m.n_biz * v_sb * v_fb * v_grow; v_el := 7 * m.n_lei * v_sl * v_fl * v_grow; v_eu := 7 * m.n_bud * v_su * v_fu * v_grow;
  v_tb := v_eb * v_gb * v_nz; v_tl := v_el * v_gl * v_nz; v_tu := v_eu * v_gu * v_nz;

  -- the booking curve: the share who have come to book by each week out (51 weeks out first, departure last), and
  -- the mix of travellers arriving in each stretch of the sale
  select jsonb_build_object(
           'weeks_out', jsonb_agg(c.n order by c.n desc),
           'business', jsonb_agg(round(c.cb::numeric, 4) order by c.n desc),
           'leisure', jsonb_agg(round(c.cl::numeric, 4) order by c.n desc),
           'budget', jsonb_agg(round(c.cu::numeric, 4) order by c.n desc),
           'all', jsonb_agg(round(((c.cb * v_tb + c.cl * v_tl + c.cu * v_tu) / nullif(v_tb + v_tl + v_tu, 0))::numeric, 4) order by c.n desc))
    into v_curve
    from (select t.n, sum(t.b) over w as cb, sum(t.l) over w as cl, sum(t.u) over w as cu
            from game.truth_curve(p_world, v_th) t window w as (order by t.n desc)) c;

  -- one airline alone, two round trips a day, a standard cabin (as public.route_study): P(fly) = e^U / (1 + e^U)
  v_ub := g.seg_biz_a + g.seg_biz_freq * ln(3) + g.seg_biz_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  v_ul := g.seg_lei_a + g.seg_lei_freq * ln(3) + g.seg_lei_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  v_uu := g.seg_bud_a + g.seg_bud_freq * ln(3) + g.seg_bud_comfort * (1 / 6.0) * sqrt(m.km / 830.0 + 0.7);
  select jsonb_agg(jsonb_build_object('pct', f.pct, 'fare', round(v_ref * f.pct / 100.0),
           'business', round(v_tb * q.pb), 'leisure', round(v_tl * q.pl), 'budget', round(v_tu * q.pu),
           'all', round(v_tb * q.pb + v_tl * q.pl + v_tu * q.pu)) order by f.pct)
    into v_fares
    from generate_series(50, 200, 10) f(pct)
    cross join lateral (select 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price * f.pct / 100.0))))) as pb,
                               1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price * f.pct / 100.0))))) as pl,
                               1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price * f.pct / 100.0))))) as pu) q;
  v_pb0 := 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price)))));
  v_pl0 := 1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price)))));
  v_pu0 := 1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price)))));
  v_pb1 := 1 / (1 + exp(greatest(-300, least(300, -(v_ub - g.seg_biz_price * 1.1)))));
  v_pl1 := 1 / (1 + exp(greatest(-300, least(300, -(v_ul - g.seg_lei_price * 1.1)))));
  v_pu1 := 1 / (1 + exp(greatest(-300, least(300, -(v_uu - g.seg_bud_price * 1.1)))));
  -- bookings lost to a fare 10% up, by the mix of travellers who book in each stretch of the sale
  select jsonb_agg(jsonb_build_object('weeks_out', b.label,
           'fall_pct', round((100 * (1 - (b.wb * v_pb1 + b.wl * v_pl1 + b.wu * v_pu1) / nullif(b.wb * v_pb0 + b.wl * v_pl0 + b.wu * v_pu0, 0)))::numeric, 1),
           'business_share', round((b.wb / nullif(b.wb + b.wl + b.wu, 0))::numeric, 3)) order by b.band)
    into v_bands
    from (select case when t.n <= 1 then 0 when t.n <= 4 then 1 when t.n <= 12 then 2 else 3 end as band,
                 case when t.n <= 1 then '0 to 1' when t.n <= 4 then '2 to 4' when t.n <= 12 then '5 to 12' else '13 or more' end as label,
                 sum(t.b) * v_tb as wb, sum(t.l) * v_tl as wl, sum(t.u) * v_tu as wu
            from game.truth_curve(p_world, v_th) t group by 1, 2) b;

  -- the coming year, week by week: what airlines expect, and the truth with hidden demand and each week's swing
  select jsonb_agg(jsonb_build_object('week', w.week, 'expected', round(t.e), 'truth', round(t.t),
           'festival', ev.names, 'hidden', gm.week is not null) order by w.week)
    into v_year
    from generate_series(v_now, v_now + game.param('sale_weeks')::int - 1) w(week)
    join public.season_factors s
      on s.month = ((g.season_start_month::int - 1 + ((((w.week - 1) * 7 + 4 - 1) % 364) * 12) / 364) % 12) + 1
    cross join lateral (
      select (1 + coalesce(sum(e.biz - 1), 0) / 7.0)::float8 as fb, (1 + coalesce(sum(e.lei - 1), 0) / 7.0)::float8 as fl,
             (1 + coalesce(sum(e.bud - 1), 0) / 7.0)::float8 as fu, coalesce(jsonb_agg(distinct e.name), '[]'::jsonb) as names
        from generate_series(0, 6) dd
        join public.demand_events e
          on (((w.week - 1) * 7 + dd) % 364 + 1 - e.start_doy + 364) % 364 < e.days
         and e.region = v_region
         and (e.domestic is null or e.domestic = not m.intl)
         and (e.airports is null or m.a = any (e.airports) or m.b = any (e.airports))
         and (e.regions is null or pa.region = any (e.regions) or pb.region = any (e.regions))) ev
    left join (select x.week, exp(greatest(-300, least(300, sum(ln(x.fb))))) as fb, exp(greatest(-300, least(300, sum(ln(x.fl))))) as fl,
                      exp(greatest(-300, least(300, sum(ln(x.fu))))) as fu
                 from game.gem_market(p_world, m.a, m.b, v_now, v_now + game.param('sale_weeks')::int - 1) x
                where abs(x.m - 1) > 0.0001 group by x.week) gm on gm.week = w.week
    cross join lateral (
      select 7 * power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end,
                       ((w.week - 1) * 7 + 3) / 364.0) * rw.demand_scale as k,
             exp(greatest(-300, least(300, g.demand_noise_sd / sqrt(7) * game.hash_normal(p_world::text || m.a || m.b || w.week)
                                           - g.demand_noise_sd ^ 2 / 14))) as nz) f
    cross join lateral (
      select f.k * (m.n_biz * s.biz * ev.fb + m.n_lei * s.lei * ev.fl + m.n_bud * s.bud * ev.fu) as e,
             f.k * f.nz * (m.n_biz * s.biz * ev.fb * coalesce(gm.fb, 1) + m.n_lei * s.lei * ev.fl * coalesce(gm.fl, 1)
                           + m.n_bud * s.bud * ev.fu * coalesce(gm.fu, 1)) as t) t;

  -- the city pairs that could flow over this route: travellers between X and one end who could change at the other
  -- (the engine's limits: each leg conn_min_leg_km or longer, the way round at most conn_calc_detour times direct)
  select coalesce(jsonb_agg(to_jsonb(q) order by q.travellers desc, q.pair), '[]'::jsonb) into v_feed
    from (
      select x.other || ' – ' || x.far as pair, x.via as change_at, least(x.other, x.via) || ' – ' || greatest(x.other, x.via) as other_sector,
             round(x.t) as travellers, round(((x.detour - 1) * 100)::numeric) as detour_pct
        from (
          select h.via, h.far, case when mk.a = h.far then mk.b else mk.a end as other,
                 (7 * (mk.n_biz + mk.n_lei + mk.n_bud) * rw.demand_scale)::float8 as t,
                 (lg.km + m.km)::float8 / nullif(mk.km, 0) as detour, lg.km as leg_km
            from (values (m.a, m.b), (m.b, m.a)) h(via, far)
            join public.markets mk on (mk.a = h.far or mk.b = h.far) and h.via not in (mk.a, mk.b)
            join public.markets lg on lg.a = least(h.via, case when mk.a = h.far then mk.b else mk.a end)
                                  and lg.b = greatest(h.via, case when mk.a = h.far then mk.b else mk.a end)) x
        join public.airports ap on ap.iata = x.other and (ap.home = v_region or v_region = any (ap.seen_in))
       where x.detour <= g.conn_calc_detour and x.leg_km >= g.conn_min_leg_km and m.km >= g.conn_min_leg_km
       order by x.t desc limit 12) q;

  -- what a study would report today, before its own error (public.route_study)
  select sum(d.pax_econ + d.pax_biz), sum(d.spill), sum(d.seats_econ + d.seats_biz), count(distinct d.game_day)
    into v_fly, v_turn, v_seats, v_days
    from public.routes r join public.route_daily d on d.route_id = r.id and d.game_day > rw.game_day - 28
   where r.world_id = p_world and least(r.origin, r.dest) = m.a and greatest(r.origin, r.dest) = m.b;
  if coalesce(v_fly, 0) > 0 then
    v_study := jsonb_build_object('flown', true, 'flying_day', round(v_fly / v_days / 2), 'turned_away_day', round(v_turn / v_days / 2),
                                  'load', round(least(1, v_fly / nullif(v_seats, 0)), 3));
  else
    select s.biz, s.lei, s.bud into v_s0b, v_s0l, v_s0u from public.season_factors s
     where s.month = ((g.season_start_month::int - 1 + ((((rw.game_day + 1) - 1) % 364) * 12) / 364) % 12) + 1;
    v_grow0 := power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end, rw.game_day / 364.0) * rw.demand_scale;
    v_study := jsonb_build_object('flown', false,
      'untapped_day', round(((m.n_biz * v_s0b * v_pb0 + m.n_lei * v_s0l * v_pl0 + m.n_bud * v_s0u * v_pu0) * v_grow0)::numeric));
  end if;
  v_study := v_study || jsonb_build_object(
    'quick_width', game.param('study_quick_width'), 'full_width', game.param('study_full_width'),
    'next_quarter', round(game.season_mix(rw.game_day + 1 + 91, m.n_biz, m.n_lei, m.n_bud) / game.season_mix(rw.game_day + 1, m.n_biz, m.n_lei, m.n_bud)
                          * power(1 + case when m.intl then coalesce(g.growth_year_intl, g.growth_year) else g.growth_year end, 91 / 364.0)::numeric, 2));

  -- the airlines flying it that week
  select coalesce(jsonb_agg(jsonb_build_object(
           'code', al.code, 'name', al.name, 'computer', al.is_ai,
           'flights', x.trips, 'seats_economy', x.seats_e, 'seats_business', x.seats_b, 'seat_km', round((x.seats_e + x.seats_b) * m.km),
           'booked', jsonb_build_object('business_in_economy', round(x.bk_be), 'leisure', round(x.bk_l), 'budget', round(x.bk_u),
                                        'business_cabin', round(x.bk_b), 'flexi', round(x.bk_f),
                                        'connecting', round(coalesce(x.bk_cx, 0) + coalesce(x.bk_cxb, 0))),
           'fares', jsonb_build_object('saver', x.price_e, 'flexi', x.price_f, 'business', x.price_b, 'saver_open', x.saver_open),
           'seat_value', jsonb_build_object('economy', round(x.bid_e), 'business', round(x.bid_b)),
           'revenue', round(x.rev_e + x.rev_b), 'connecting_revenue', round(coalesce(x.rev_cx, 0)),
           'expected_economy', round(x.exp_e), 'turned_away', round(x.spill),
           'flown', case when x.flown_e is not null then jsonb_build_object(
                      'economy', round(x.flown_e), 'business', round(x.flown_b), 'revenue', round(x.rev_flown_e + x.rev_flown_b),
                      'no_shows', round(x.noshow), 'denied', round(x.denied), 'empty', round(x.spoil)) end,
           'curve', jsonb_build_object('sold', to_jsonb(x.sold_n), 'fare', to_jsonb(x.price_n), 'seat_value', to_jsonb(x.bid_n)),
           'by_hand', (select to_jsonb(wp) - 'route_id' - 'week' - 'set_day' from public.route_week_plans wp
                        where wp.route_id = x.route_id and wp.week = x.week),
           'selling_way', x.strategy,
           -- 0056: what the flight week earned of what it could have
           'score', (select jsonb_build_object('earned', round(sc.earned::float8::numeric), 'could', round(sc.could::float8::numeric),
                       'share', round((sc.earned / nullif(sc.could, 0))::float8::numeric, 3), 'spoil', round(sc.spoil::float8::numeric), 'spill', round(sc.spill::float8::numeric),
                       'more_seats', round((sc.could_free - sc.could)::float8::numeric), 'seat_worth', round(sc.seat_e::float8::numeric),
                       'rask', round((sc.earned / nullif(sc.ask, 0))::float8::numeric, 2), 'rask_could', round((sc.could / nullif(sc.ask, 0))::float8::numeric, 2),
                       'carried', round(sc.q_e::float8::numeric), 'could_carry', round(sc.q_could_e::float8::numeric), 'wanted', round(sc.q_free_e::float8::numeric),
                       'seats', round(sc.cap_e::float8::numeric), 'since_week', sc.from_week, 'whole', sc.whole)
                       from public.route_week_scores sc where sc.route_id = x.route_id and sc.week = x.week),
           -- 0054: the flight week, week of selling by week of selling (nearest first)
           'history', (select coalesce(jsonb_agg(jsonb_build_object(
                         'weeks_out', h.week - h.sell_week,
                         'business', round((h.b_bs + h.b_bf + h.b_cb)::numeric, 1), 'leisure', round((h.b_ls + h.b_lf + h.b_cl)::numeric, 1),
                         'budget', round((h.b_us + h.b_uf + h.b_cu)::numeric, 1), 'business_cabin', round(h.b_bb::numeric, 1),
                         'flexi', round((h.b_bf + h.b_lf + h.b_uf)::numeric, 1), 'connecting', round((h.b_cb + h.b_cl + h.b_cu)::numeric, 1),
                         'saver', h.price_s, 'flexi_fare', h.price_f, 'business_fare', h.price_b, 'saver_open', h.saver_open,
                         'seat_value', round(h.bid_e::numeric), 'rival_low', h.rival_low, 'turned_away', round(h.lost::numeric, 1),
                         'taken', round((h.rev_e + h.rev_b)::float8::numeric), 'still_expected', round((h.fc_b + h.fc_l + h.fc_u)::numeric),
                         'by_hand', h.by_hand) order by h.sell_week desc), '[]'::jsonb)
                         from public.route_week_history h where h.route_id = x.route_id and h.week = x.week)) order by al.code), '[]'::jsonb)
    into v_air
    from public.route_weeks x
    join public.routes r on r.id = x.route_id
    join public.airlines al on al.id = x.airline_id
   where x.world_id = p_world and x.week = p_week and least(r.origin, r.dest) = m.a and greatest(r.origin, r.dest) = m.b;

  v_mf := exp(greatest(-300, least(300, g.noshow_market_sd * game.hash_normal('ns:' || m.a || m.b) - g.noshow_market_sd ^ 2 / 2)));
  v_country := case when pa.home is distinct from v_region then pa.country when pb.home is distinct from v_region then pb.country end;

  return jsonb_build_object(
    'pair', jsonb_build_object('a', m.a, 'b', m.b, 'city_a', pa.city, 'city_b', pb.city, 'km', m.km, 'international', m.intl,
                               'week', p_week, 'week_now', v_now, 'flown', p_week < v_now),
    'travellers', jsonb_build_object(
      'expected', jsonb_build_object('business', round(v_eb), 'leisure', round(v_el), 'budget', round(v_eu), 'all', round(v_eb + v_el + v_eu)),
      'truth', jsonb_build_object('business', round(v_tb), 'leisure', round(v_tl), 'budget', round(v_tu), 'all', round(v_tb + v_tl + v_tu)),
      'share', jsonb_build_object('business', round((v_tb / nullif(v_tb + v_tl + v_tu, 0))::numeric, 3),
                                  'leisure', round((v_tl / nullif(v_tb + v_tl + v_tu, 0))::numeric, 3),
                                  'budget', round((v_tu / nullif(v_tb + v_tl + v_tu, 0))::numeric, 3)),
      'parts', jsonb_build_object(
        'ordinary_week', jsonb_build_object('business', round(7 * m.n_biz * rw.demand_scale), 'leisure', round(7 * m.n_lei * rw.demand_scale),
                                            'budget', round(7 * m.n_bud * rw.demand_scale)),
        'season', jsonb_build_object('business', v_sb, 'leisure', v_sl, 'budget', v_su),
        'growth', round((v_grow / nullif(rw.demand_scale, 0))::numeric, 3),
        'festival', jsonb_build_object('business', round(v_fb::numeric, 3), 'leisure', round(v_fl::numeric, 3), 'budget', round(v_fu::numeric, 3)),
        'hidden', jsonb_build_object('business', round(v_gb::numeric, 3), 'leisure', round(v_gl::numeric, 3), 'budget', round(v_gu::numeric, 3)),
        'swing', round(v_nz::numeric, 3)),
      'festivals', v_events, 'hidden_demand', v_gems),
    'booking_curve', v_curve,
    'fares', jsonb_build_object('reference', round(v_ref), 'business_cabin', round(v_ref * g.biz_fare_mult), 'at_fare', v_fares),
    'sensitivity', jsonb_build_object(
      'fall_pct', jsonb_build_object('business', round((100 * (1 - v_pb1 / nullif(v_pb0, 0)))::numeric, 1),
                                     'leisure', round((100 * (1 - v_pl1 / nullif(v_pl0, 0)))::numeric, 1),
                                     'budget', round((100 * (1 - v_pu1 / nullif(v_pu0, 0)))::numeric, 1)),
      'by_weeks_out', v_bands,
      'switch_keep_pct', jsonb_build_object(
        'business', round((100 / (1 + exp(greatest(-300, least(300, g.seg_biz_price * 0.1 / v_lam)))))::numeric, 1),
        'leisure', round((100 / (1 + exp(greatest(-300, least(300, g.seg_lei_price * 0.1 / v_lam)))))::numeric, 1),
        'budget', round((100 / (1 + exp(greatest(-300, least(300, g.seg_bud_price * 0.1 / v_lam)))))::numeric, 1))),
    'connections', jsonb_build_object(
      'stop_pct_of_fare', jsonb_build_object('business', round((100 * g.conn_stop_biz)::numeric), 'leisure', round((100 * g.conn_stop_lei)::numeric),
                                             'budget', round((100 * g.conn_stop_bud)::numeric)),
      'detour_pct_of_fare', jsonb_build_object('business', round((100 * g.conn_detour_biz)::numeric), 'leisure', round((100 * g.conn_detour_lei)::numeric),
                                               'budget', round((100 * g.conn_detour_bud)::numeric)),
      'turned_away_try_a_connection', g.conn_recapture > 0, 'could_flow', v_feed),
    'no_shows_pct', jsonb_build_object('business', round((100 * g.noshow_biz * v_mf)::numeric, 1), 'leisure', round((100 * g.noshow_lei * v_mf)::numeric, 1),
                                       'budget', round((100 * g.noshow_bud * v_mf)::numeric, 1)),
    'limits', jsonb_build_object(
      'airports', jsonb_build_array(
        jsonb_build_object('iata', pa.iata, 'runway_class', pa.runway_class, 'slots_a_day', pa.slot_cap),
        jsonb_build_object('iata', pb.iata, 'runway_class', pb.runway_class, 'slots_a_day', pb.slot_cap)),
      'seats_between_countries', case when m.intl and v_country is not null then jsonb_build_object(
        'country', v_country, 'allowed', game.seat_limit(p_world, v_country), 'used', game.seats_used(p_world, v_country)) end),
    'study', v_study,
    'year', v_year,
    'airlines', v_air);
end $function$;
