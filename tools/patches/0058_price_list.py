# Migration 0058: a new airline starts on a price list. Built with tools/fnpatch.py.
HEAD = r"""-- Migration 0058 (spec 14.46; owner, 5 Dec 2026): a new airline starts on a price list, and its first quick wins are
-- three choices across its network, in order of size:
--   1. let autopilot move fares (until then every route sells at the market's reference fare, at the world's fare
--      level, for the whole sale: fares are never set by hand);
--   2. close Saver before departure (until then Saver is sold to the last day);
--   3. overbook (until then one booking a seat).
-- Also, with no change to any result: game.rm_price sets the new fares and adds 0057's estimates of money lost in
-- one statement where it had two, and game.rm_attract takes its snapshot of the offers only when some airline sees
-- its rivals late (0057, switched off, had made a live selling day about a fifth slower).
-- WHAT CHANGES. An airline founded after this starts with all three off. Airlines already flying keep selling as
-- they do (autopilot, their overbooking and Saver closing); so do the computer-run airlines. An airline in a world
-- that has not started yet (World 1: the owner's) starts as a new one does.
-- public.quick_wins gives the airline what each choice is worth from its own last flown weeks.

alter table public.airline_rm add column pricing text not null default 'autopilot' check (pricing in ('list', 'autopilot'));
alter table public.airline_rm drop constraint airline_rm_saver_days_check;
alter table public.airline_rm add constraint airline_rm_saver_days_check check (saver_days in (0, 3, 7, 14, 21));   -- 0: Saver sold to the last day
comment on column public.airline_rm.pricing is 'list: every route at the reference fare for the whole sale; autopilot: fares moved by how each flight sells';

-- every player's airline has its row from here on. Airlines already flying: as they sell today
insert into public.airline_rm (airline_id, policy, overbook, saver_days, pricing)
select a.id, 'balanced', 'standard', 7, 'autopilot' from public.airlines a where not a.is_ai
on conflict (airline_id) do nothing;
-- airlines in worlds not started yet begin as new ones
update public.airline_rm n set pricing = 'list', overbook = 'off', saver_days = 0
  from public.airlines a join public.worlds w on w.id = a.world_id
 where a.id = n.airline_id and w.status = 'setup' and not a.is_ai;
alter table public.airline_rm alter column pricing set default 'list', alter column overbook set default 'off',
                              alter column saver_days set default 0;

create or replace function game.airline_rm_new() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  insert into public.airline_rm (airline_id) values (new.id) on conflict (airline_id) do nothing;
  return new;
end $$;
revoke all on function game.airline_rm_new() from public, anon, authenticated;
create trigger airlines_rm_new after insert on public.airlines
  for each row when (not new.is_ai) execute function game.airline_rm_new();

-- the first choice: the price list or autopilot, for the whole network
create or replace function public.set_pricing(p_airline uuid, p_pricing text) returns void
language plpgsql security definer set search_path to '' as $$
declare rw public.worlds%rowtype;
begin
  rw := game.actor(p_airline, false);
  if rw.status = 'ended' then raise exception 'This season is over'; end if;
  if p_pricing is null or p_pricing not in ('list', 'autopilot') then raise exception 'Choose the price list or autopilot'; end if;
  insert into public.airline_rm (airline_id, pricing) values (p_airline, p_pricing)
  on conflict (airline_id) do update set pricing = excluded.pricing;
end $$;
revoke all on function public.set_pricing(uuid, text) from public, anon;
grant execute on function public.set_pricing(uuid, text) to authenticated, service_role;

-- what each quick win is worth, from the airline's own last four flown flight weeks (each way for the week, as
-- route_weeks): the money they took against the most they could have; business travellers who bought Saver in the
-- last two weeks of selling and what that was below Flexi; seats that flew empty to no-shows on flights sold out
create or replace function public.quick_wins(p_airline uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare n public.airline_rm%rowtype; v_out jsonb;
begin
  if not exists (select 1 from public.airlines a where a.id = p_airline and (a.user_id = auth.uid() or game.is_server())) then
    raise exception 'Not your airline'; end if;
  select * into n from public.airline_rm where airline_id = p_airline;
  with wk as (
    select x.route_id, x.week, x.seats_e, x.noshow, x.denied, x.flown_e,
           dense_rank() over (order by x.week desc) as k
      from public.route_weeks x where x.airline_id = p_airline and x.flown_e is not null and x.seats_e > 0),
  last4 as (select * from wk where k <= 4)
  select jsonb_build_object(
      'pricing', coalesce(n.pricing, 'autopilot'), 'overbook', coalesce(n.overbook, 'standard'), 'saver_days', coalesce(n.saver_days, 7),
      'routes', (select count(*) from public.routes r where r.airline_id = p_airline and r.status = 'open'),
      'weeks', (select count(distinct week) from last4),
      'took', (select round(coalesce(sum(s.earned::float8), 0)::numeric) from last4 l join public.route_week_scores s on s.route_id = l.route_id and s.week = l.week),
      'could', (select round(coalesce(sum(s.could::float8), 0)::numeric) from last4 l join public.route_week_scores s on s.route_id = l.route_id and s.week = l.week),
      'business_on_saver', (select round(coalesce(sum(h.b_bs::float8), 0)::numeric) from last4 l join public.route_week_history h
                              on h.route_id = l.route_id and h.week = l.week and h.sell_week >= l.week - 1),
      'below_flexi', (select round(coalesce(sum(h.b_bs::float8 * (h.price_f - h.price_s)), 0)::numeric) from last4 l join public.route_week_history h
                        on h.route_id = l.route_id and h.week = l.week and h.sell_week >= l.week - 1 and h.price_f > h.price_s),
      'no_show_seats', (select round(coalesce(sum(least(l.noshow, greatest(0, l.seats_e - l.flown_e))::float8), 0)::numeric) from last4 l
                         where l.flown_e + l.noshow >= 0.98 * l.seats_e),
      'denied', (select round(coalesce(sum(l.denied::float8), 0)::numeric) from last4 l))
    into v_out;
  return v_out;
end $$;
revoke all on function public.quick_wins(uuid) from public, anon;
grant execute on function public.quick_wins(uuid) to authenticated, service_role;
"""

import os
# 0057's separate statement for the money lost by cause, as it stands in game.rm_price: folded into the fare update below
_m = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'supabase', 'migrations', '0057_autopilot.sql'), encoding='utf-8').read()
_a = _m.index("  -- 0057: the money this fare leaves behind, by cause")
_e = "   where c.route_id = r.route_id and c.week = r.week and c.tot > 0;\n"
OLD_CAUSE = _m[_a:_m.index(_e, _a) + len(_e)]

PATCHES = [
    ('game.rm_setup', [
        ("         0::float8 as l_ps, 0::float8 as l_rv, 0::float8 as l_ot          -- money lost this week, by cause (game.rm_price)\n",
         "         0::float8 as l_ps, 0::float8 as l_rv, 0::float8 as l_ot,         -- money lost this week, by cause (game.rm_price)\n"
         "         lv.plist                                                         -- 0058: on the price list (one fare for the whole sale)\n"),
        ("        coalesce(wp.saver_days, p.saver_days, net.saver_days, case when ba.style ilike 'full service%' then 14 else 7 end) as saver_days,\n",
         "        -- 0058: Saver sold to the last day (0) is written as -7 days, so it is on sale through the flight week itself\n"
         "        (select case when s.d <= 0 then -7 else s.d end\n"
         "           from (select coalesce(wp.saver_days, p.saver_days, net.saver_days, case when ba.style ilike 'full service%' then 14 else 7 end) as d) s) as saver_days,\n"
         "        coalesce(net.pricing, 'autopilot') = 'list' and not al.is_ai as plist,\n"),
    ]),
    ('game.rm_price', [
        # one statement sets the new fares and adds 0057's estimates of money lost by cause (it was two: a second pass
        # over every flight week on sale, seven times a week)
        (OLD_CAUSE, ""),
        ("  update pg_temp._r2 r set bpe = n.bpe, bpb = n.bpb, ps = n.ps, pf = n.pf, pb = n.pb\n"
         "    from pg_temp._np n where n.route_id = r.route_id and n.week = r.week;\n",
         "  -- 0058: an airline on its price list sells at the reference fare, at the world's fare level, whatever the search says\n"
         "  update pg_temp._np n set ps = round(r.rp / 10) * 10, pf = round((round(r.rp / 10) * 10 + v_fp * r.rp) / 10) * 10,\n"
         "         pb = round(r.rp * g.biz_fare_mult / 10) * 10\n"
         "    from pg_temp._r2 r where r.route_id = n.route_id and r.week = n.week and r.plist;\n"
         "  -- the new fares, and (0057) the money each leaves behind, by cause, for the score (economy). Against the fare the\n"
         "  -- same rule would set with the market's own price sensitivity (dp), the rivals' offers of this morning (dr), and\n"
         "  -- no selling way, price list or hand limit (dx). The loss is about half the fare error squared, times how fast\n"
         "  -- travellers fall away, times the travellers the step sells to; it is shared by how far each moved the fare.\n"
         "  update pg_temp._r2 r set bpe = n.bpe, bpb = n.bpb, ps = n.ps, pf = n.pf, pb = n.pb,\n"
         "         l_ps = r.l_ps + coalesce(c.loss * abs(c.dp) / c.tot, 0), l_rv = r.l_rv + coalesce(c.loss * abs(c.dr) / c.tot, 0),\n"
         "         l_ot = r.l_ot + coalesce(c.loss * abs(c.dx) / c.tot, 0)\n"
         "    from pg_temp._np n\n"
         "    left join (select s.route_id, s.week, d.dp, d.dr, d.dx, abs(d.dp) + abs(d.dr) + abs(d.dx) as tot,\n"
         "                 0.5 * (e.kes / e.es) * (r0.psx / r0.psb) * (e.es / r0.fcm) * case when r0.dw = 1 then 1.0 / greatest(1, 7 - p_t) else 1 end\n"
         "                   * (d.dp + d.dr + d.dx) ^ 2 * r0.fxm as loss\n"
         "            from pg_temp._st s\n"
         "            join pg_temp._r2 r0 on r0.route_id = s.route_id and r0.week = s.week\n"
         "            join pg_temp._np n0 on n0.route_id = s.route_id and n0.week = s.week\n"
         "            join pg_temp._bp p on p.route_id = s.route_id and p.week = s.week\n"
         "            join pg_temp._gm gm on gm.route_id = s.route_id and gm.week = s.week\n"
         "            cross join lateral (select\n"
         "                s.nb * s.fb * s.sb + s.nl * s.fl * s.sl + s.nu * s.fu * s.su as es,\n"
         "                s.nb * s.fb * s.sb * s.kb + s.nl * s.fl * s.sl * s.kl + s.nu * s.fu * s.su * s.ku as kes,\n"
         "                s.nb * s.fbn * s.sbn + s.nl * s.fln * s.sln + s.nu * s.fun * s.sun as en,\n"
         "                s.nb * s.fbn * s.sbn * s.kbn + s.nl * s.fln * s.sln * s.kln + s.nu * s.fun * s.sun * s.kun as ken,\n"
         "                greatest(0, gm.m * r0.rp - (v_pc * r0.ref + r0.bpm * p.bpe)) as mk) e\n"
         "            cross join lateral (select\n"
         "                e.mk * (1 - r0.psb / r0.psx) as dp,\n"
         "                case when e.en > 1e-9 and e.ken > 0 and e.es > 1e-9 then e.mk * (1 - (e.kes / e.es) / (e.ken / e.en)) else 0 end as dr,\n"
         "                n0.ps - (gm.m * r0.rp + (1 - r0.bpm) * p.bpe) as dx) d\n"
         "           where gm.gain > 0 and e.es > 1e-9 and e.kes > 0) c on c.route_id = n.route_id and c.week = n.week and c.tot > 0\n"
         "   where n.route_id = r.route_id and n.week = r.week;\n"),
    ]),
    ('game.rm_attract', [
        # the snapshot of the offers is only taken when some airline sees its rivals late (0057 took it every week)
        ("  update pg_temp._r2 set xb0 = xbs + xbf + xbb, xl0 = xls + xlf, xu0 = xus + xuf where xb0 is null;\n"
         "  update pg_temp._m2 set sbt0 = sbt, slt0 = slt, sut0 = sut where sbt0 is null;\n",
         "  if exists (select 1 from pg_temp._r2 where lagw > 0 and xb0 is null) then   -- 0058: only when some airline sees its rivals late\n"
         "    update pg_temp._r2 set xb0 = xbs + xbf + xbb, xl0 = xls + xlf, xu0 = xus + xuf where xb0 is null;\n"
         "    update pg_temp._m2 set sbt0 = sbt, slt0 = slt, sut0 = sut where sbt0 is null;\n"
         "  end if;\n"),
    ]),
    ('public.set_rm_network', [
        ("  if p_saver_days is not null and p_saver_days not in (3, 7, 14, 21) then\n    raise exception 'Saver can close 21, 14, 7 or 3 days before departure'; end if;\n",
         "  if p_saver_days is not null and p_saver_days not in (0, 3, 7, 14, 21) then   -- 0058: 0 = sold to the last day\n"
         "    raise exception 'Saver can stay on sale to the last day, or close 21, 14, 7 or 3 days before departure'; end if;\n"),
    ]),
]

TAIL = ""
