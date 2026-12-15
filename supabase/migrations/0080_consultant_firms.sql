-- Migration 0080 (spec 25.8; the consultant firms, step 3 of 5; the design is the Project doc
-- airline-game/CONSULTANT-FIRMS.md, decided with the owner 14 and 15 Dec 2026; his "On to next" of 15 Dec, 18:18 IST):
-- CONSULTANT FIRMS AND HIRING. No game rule changes: nothing here is read by the engine.
--   * public.consultant_firms (G, public): Sterling Rao & Co (the top band: Claude Opus), Banyan Group (mid: Claude
--     Sonnet), Kite Advisory (budget: open models through OpenRouter) and Independent (the player's own AI through a
--     door of its own). A firm's price a month for one area is a share of the airline's last 28 days of revenue (the whole
--     airline costs firm_whole_mult times that); it writes reports_month reports for every month hired; it can take
--     seats_per_10 clients for every 10 places in a world (scarce, as every scarce thing: principle 7).
--   * public.consultant_areas (G, public): Commercial, Operations, Finance, Customer, each with the register's actions it
--     may recommend, the look-ups to read first and a short brief added to the playbook. A hire without an area is the
--     whole airline.
--   * public.consultant_hires (read-own): a hire of 1, 3 or 6 months (4, 12 or 24 game weeks), PAID IN FULL WHEN HIRED
--     (no refund for ending early); one firm and one Independent at a time.
--   * Who may hire: an airline with at least firm_min_revenue_28d (G, ₹250 crore) of revenue over its last 28 days;
--     game admins are exempt, to test. Once firm_book_at_budget (G, 80%) of the month's AI budget is spent, the firms
--     that run on the game's AI take no new client. Independent costs the game no AI: the player's own AI pays.
--   * A firm's price moves at each game quarter's end, by rule only (game.firm_mult): every seat taken, up
--     firm_price_step (G, 10%); a third of its seats or fewer taken, down as much; within firm_price_min_mult and
--     firm_price_max_mult (G, 0.5 and 2). Quarters count from the day firms opened in the world (world value
--     firm_from_day). The world's consultant rule sets firm_price_mult: Free 0, Standard 1, Premium 1.5.
--   * public.firm_offer(airline) (read): the hire card. public.hire_firm(airline, firm, area, months),
--     public.end_hire(airline, hire), public.hire_new_key(airline) (Independent: a new key, the old one ends).
--   * The report under a hire: consultant_start uses the firm's band, charges nothing (the hire is paid), counts the
--     report against the hire, and focuses it on the area (its brief added to the playbook, only its actions offered,
--     its look-ups read first). Without a hire only a game admin may ask (as before, for testing): the one-off report
--     is gone for players, since a consultant is now hired for special cases only (the owner, 15 Dec);
--     consultant_needs_hire (G, 1) set to 0 brings it back.
--   * Independent: hiring it opens a door (a pass, 0075) for the hire's term; the key is shown once. door_pass closes a
--     hire's door when the hire ends.
--   * public.admin_firms(world) (game admins): every firm's seats, clients, price multiple and fees; public.admin_set_firm.
-- The edge functions are unchanged: consultant_start hands over the firm's band, area brief and actions.

insert into public.game_params (key, num, note) values
('firm_min_revenue_28d', 2500000000, 'Consultant firms: an airline may hire one only with at least this much revenue over its last 28 days (₹250 crore); game admins are exempt (0080)'),
('firm_whole_mult', 2, 'Consultant firms: the whole airline costs this many times one area (0080)'),
('firm_price_step', 0.1, 'Consultant firms: at a quarter''s end a firm with every seat taken costs this much more, one with a third of its seats or fewer taken this much less (0080)'),
('firm_price_min_mult', 0.5, 'Consultant firms: the lowest a firm''s price may fall to, against its rate card (0080)'),
('firm_price_max_mult', 2, 'Consultant firms: the highest a firm''s price may rise to, against its rate card (0080)'),
('firm_book_at_budget', 0.8, 'Consultant firms on the game''s AI take no new client once this share of the month''s AI budget is spent (0080)'),
('firm_price_mult', 1, 'Consultant firms: the world''s price multiple, a world rule (Free 0, Standard 1, Premium 1.5) (0080)'),
('firm_from_day', 0, 'Consultant firms: the game day firms opened in a world; quarters before it do not move prices (0080)'),
('firm_pass_days', 400, 'Independent: how long a hire''s door may stay open in real days at most (the hire''s end closes it first) (0080)'),
('consultant_needs_hire', 1, 'Consultant: 1 a player asks for reports only under a firm''s hire; 0 the one-off report for a fee, as before 0080 (game admins may always ask) (0080)')
on conflict (key) do nothing;

-- the world rule: what firms charge (worlds made before 0080 keep their choice; firms open there from today's day)
update public.world_options set
  vals = vals || case option when 'free' then '{"firm_price_mult": 0}' when 'premium' then '{"firm_price_mult": 1.5}' else '{"firm_price_mult": 1}' end::jsonb,
  blurb = case option
    when 'off' then 'No consultants: every decision is yours alone.'
    when 'free' then 'Consultant firms charge nothing: a world for learning.'
    when 'standard' then 'Consultant firms charge their rate card.'
    when 'premium' then 'Consultant firms charge half as much again: hiring one is a real decision.' end
 where setting = 'consultant';
insert into public.world_params (world_id, key, num, public)
select w.id, 'firm_price_mult', case w.rules ->> 'consultant' when 'free' then 0 when 'premium' then 1.5 else 1 end, true
  from public.worlds w
on conflict (world_id, key) do nothing;
insert into public.world_params (world_id, key, num, public)
select w.id, 'firm_from_day', w.game_day, true from public.worlds w
on conflict (world_id, key) do nothing;

create table public.consultant_firms (
  key          text primary key,
  name         text not null,
  line         text not null,                   -- one line on the hire card
  band         text references public.ai_bands (key),   -- null: the player's own AI through a door (Independent)
  strong_in    text[] not null default '{}',    -- areas its practice is known for ('whole' = the whole airline)
  price_pct    numeric not null check (price_pct >= 0),   -- a month, one area: share of the last 28 days' revenue
  reports_month int not null default 0 check (reports_month >= 0),
  seats_per_10 numeric check (seats_per_10 > 0),   -- clients for every 10 places in a world; null: no limit
  active       boolean not null default true,
  sort         int not null default 0
);
alter table public.consultant_firms enable row level security;
grant select on public.consultant_firms to authenticated;
create policy read_all on public.consultant_firms for select to authenticated using (true);
insert into public.consultant_firms (key, name, line, band, strong_in, price_pct, reports_month, seats_per_10, sort) values
('sterling', 'Sterling Rao & Co', 'The most thorough: reads deepest and tries the most choices before it advises', 'top', '{whole,finance}', 0.03, 4, 2, 1),
('banyan', 'Banyan Group', 'Strong on selling and routes', 'mid', '{commercial}', 0.02, 2, 3, 2),
('kite', 'Kite Advisory', 'Quick and cheap: a short read, no choices tried', 'budget', '{operations}', 0.01, 1, 5, 3),
('independent', 'Independent', 'Your own AI, through a door to your airline''s books', null, '{}', 0.03, 0, null, 4);

create table public.consultant_areas (
  key        text primary key,
  name       text not null,
  line       text not null,                     -- what it covers, one line on the hire card
  fns        text[] not null default '{}',      -- the register's actions it may recommend
  read_first text[] not null default '{brief,actions}',
  brief      text not null,                     -- added to the playbook for a report in this area
  active     boolean not null default true,
  sort       int not null default 0
);
alter table public.consultant_areas enable row level security;
grant select on public.consultant_areas to authenticated;
create policy read_all on public.consultant_areas for select to authenticated using (true);
insert into public.consultant_areas (key, name, line, fns, read_first, brief, sort) values
('commercial', 'Commercial', 'Fares, selling, routes and connections',
  '{set_pricing,set_rm_network,set_forecast,set_network,set_sell_where,open_route,close_route,set_rotation,route_study,hub_study}',
  '{brief,actions,selling}',
  'You were hired for Commercial: how the airline sells and where it flies. Find where routes earn less than their seats could (the look-up selling), why, and what to change first. Recommend only the actions offered; say in words anything else you would do.', 1),
('operations', 'Operations', 'Maintenance, punctuality and how the aircraft fly',
  '{set_maint_plan,set_op_style,set_rotation,return_aircraft}',
  '{brief,actions,ops_preview,fleet}',
  'You were hired for Operations: how the aircraft fly. Find what delays, cancellations, groundings and idle aircraft cost against the industry (the look-ups ops_preview and fleet), and what to change first. Recommend only the actions offered; say in words anything else you would do.', 2),
('finance', 'Finance', 'Cash, debt, hedges and what aircraft cost',
  '{set_hedge,set_usd_hedge,borrow,repay,return_aircraft}',
  '{brief,actions,overview,ops_preview}',
  'You were hired for Finance: cash, debt and risk. Find how long cash lasts, which aircraft cost more than they earn, and which risks a hedge would cover (the look-ups overview and ops_preview). Recommend only the actions offered; say in words anything else you would do.', 3),
('customer', 'Customer', 'Brand, punctuality and marketing',
  '{set_marketing,set_op_style}',
  '{brief,actions,overview}',
  'You were hired for Customer: how travellers see the airline. Find what brand, punctuality and delays cost in travellers and fares, and what to change first. Recommend only the actions offered; say in words anything else you would do.', 4);

create table public.consultant_hires (
  id         uuid primary key default gen_random_uuid(),
  world_id   uuid not null references public.worlds (id) on delete cascade,
  airline_id uuid not null references public.airlines (id) on delete cascade,
  firm       text not null references public.consultant_firms (key),
  area       text references public.consultant_areas (key),   -- null: the whole airline
  user_id    uuid,
  made_at    timestamptz not null default now(),
  start_day  int not null,
  end_day    int not null,                       -- the hire runs while the world's day is before it
  months     int not null check (months in (1, 3, 6)),
  price_inr  numeric not null,                   -- the whole term, paid when hired
  revenue_28d numeric not null,                  -- what the price was worked out from
  mult       numeric not null,                   -- the firm's price multiple then (its quarters and the world's rule)
  reports    int not null default 0,             -- reports the hire may ask for
  used       int not null default 0,
  pass_id    uuid references public.consultant_passes (id),   -- Independent: its door
  ended_day  int                                 -- ended early by the airline
);
create index consultant_hires_airline on public.consultant_hires (airline_id);
create index consultant_hires_world_firm on public.consultant_hires (world_id, firm);
alter table public.consultant_hires enable row level security;
grant select on public.consultant_hires to authenticated;
create policy read_own on public.consultant_hires for select to authenticated
  using (airline_id in (select id from public.airlines where user_id = (select auth.uid()))
         or exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.is_admin));

alter table public.consultant_reports add column hire_id uuid references public.consultant_hires (id), add column firm text;
alter table public.consultant_passes add column hire_id uuid references public.consultant_hires (id);

-- a hire's last day: it runs while the world's day is before this
create function game.hire_until(h public.consultant_hires) returns int
language sql immutable set search_path to '' as $$ select coalesce(h.ended_day, h.end_day) $$;

-- the airline's hire of a firm (or of Independent) running now
create function game.hire_now(p_airline uuid, p_independent boolean default false) returns public.consultant_hires
language sql stable set search_path to '' as $$
  select h.* from public.consultant_hires h
    join public.airlines a on a.id = h.airline_id join public.worlds w on w.id = a.world_id
   where h.airline_id = p_airline and w.game_day < game.hire_until(h) and ((h.firm = 'independent') = p_independent)
   order by h.made_at desc limit 1
$$;

-- a firm's clients a world can hold: seats_per_10 for every 10 places; null where it has no limit
create function game.firm_seats(p_world uuid, p_firm text) returns int
language sql stable set search_path to '' as $$
  select case when f.seats_per_10 is null then null else greatest(1, round(f.seats_per_10 * w.max_airlines / 10.0))::int end
    from public.consultant_firms f, public.worlds w where f.key = p_firm and w.id = p_world
$$;

-- a firm's clients in a world on a day
create function game.firm_taken(p_world uuid, p_firm text, p_day int) returns int
language sql stable set search_path to '' as $$
  select count(*)::int from public.consultant_hires h
   where h.world_id = p_world and h.firm = p_firm and h.start_day <= p_day and p_day < game.hire_until(h)
$$;

-- A firm's price multiple in a world now: each quarter's end since firms opened there, every seat taken moves it up
-- firm_price_step, a third or fewer taken moves it down as much, within the limits. A firm with no limit stays at 1.
create function game.firm_mult(p_world uuid, p_firm text) returns numeric
language plpgsql stable set search_path to '' as $$
declare v_m numeric := 1; v_seats int := game.firm_seats(p_world, p_firm); v_day int; v_from int; v_q int; v_t int;
        v_step numeric := game.param('firm_price_step');
begin
  if v_seats is null then return 1; end if;
  select game_day into v_day from public.worlds where id = p_world;
  v_from := game.wparam(p_world, 'firm_from_day')::int;
  for v_q in (v_from / 91 + 1) .. (v_day / 91) loop
    v_t := game.firm_taken(p_world, p_firm, v_q * 91 - 1);
    if v_t >= v_seats then v_m := v_m * (1 + v_step);
    elsif v_t * 3 <= v_seats then v_m := v_m * (1 - v_step); end if;
    v_m := least(game.param('firm_price_max_mult'), greatest(game.param('firm_price_min_mult'), v_m));
  end loop;
  return round(v_m, 4);
end $$;

-- an airline's revenue over its last 28 days (as overview and the brief count it)
create function game.revenue_28d(p_airline uuid) returns numeric
language sql stable set search_path to '' as $$
  select coalesce(sum(d.rev_ticket + d.rev_anc), 0) from public.airline_daily d
   where d.airline_id = p_airline
     and d.game_day > (select w.game_day from public.airlines a join public.worlds w on w.id = a.world_id where a.id = p_airline) - 28
$$;

-- What hiring a firm costs: its share a month (twice for the whole airline) of the last 28 days' revenue, times the
-- months, the firm's multiple and the world's rule; rounded to a lakh
create function game.firm_price(p_airline uuid, p_firm text, p_area text, p_months int) returns numeric
language sql stable set search_path to '' as $$
  select round(f.price_pct * case when p_area is null then game.param('firm_whole_mult') else 1 end * p_months
               * game.revenue_28d(p_airline) * game.firm_mult(a.world_id, p_firm) * game.wparam(a.world_id, 'firm_price_mult') / 100000) * 100000
    from public.consultant_firms f, public.airlines a where f.key = p_firm and a.id = p_airline
$$;

-- the month's AI spend against the budget (real dollars)
create function game.ai_month_share() returns numeric
language sql stable set search_path to '' as $$
  select coalesce(sum(cost_usd), 0) / nullif(game.param('consultant_budget_usd_month'), 0)
    from public.consultant_reports where created_at >= date_trunc('month', now())
$$;

-- a hire as the app shows it
create function game.hire_json(h public.consultant_hires) returns jsonb
language sql stable set search_path to '' as $$
  select case when h.id is null then null else jsonb_build_object('id', h.id, 'firm', h.firm, 'firm_name', f.name, 'area', h.area,
    'area_name', coalesce(ar.name, 'Whole airline'), 'months', h.months, 'price_inr', h.price_inr,
    'from_week', game.week_of(h.start_day), 'until_week', game.week_of(game.hire_until(h)), 'weeks_left', greatest(0, ceil((game.hire_until(h) - w.game_day) / 7.0))::int,
    'reports', h.reports, 'used', h.used, 'left', greatest(0, h.reports - h.used),
    'door_open', h.pass_id is not null and exists (select 1 from public.consultant_passes p where p.id = h.pass_id and p.ended_at is null and p.ends_at > now())) end
    from public.consultant_firms f, public.worlds w left join public.consultant_areas ar on ar.key = h.area
   where f.key = h.firm and w.id = h.world_id
$$;

-- ---------- the hire card ----------
create function public.firm_offer(p_airline uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare ra public.airlines%rowtype; rw public.worlds%rowtype; v_admin boolean; v_rev numeric; v_min numeric; v_full boolean;
begin
  select * into ra from public.airlines where id = p_airline;
  if not found then raise exception 'Airline not found'; end if;
  if not game.is_server() and (auth.uid() is null or ra.user_id is distinct from auth.uid()) then raise exception 'This is not your airline'; end if;
  select * into rw from public.worlds where id = ra.world_id;
  v_admin := coalesce((select is_admin from public.profiles where user_id = auth.uid()), false);
  v_rev := game.revenue_28d(p_airline);
  v_min := game.param('firm_min_revenue_28d');
  v_full := game.ai_month_share() >= game.param('firm_book_at_budget');
  return jsonb_build_object(
    'on', game.wparam(rw.id, 'consultant_on') >= 1, 'admin', v_admin,
    'revenue_28d', round(v_rev), 'min_revenue_28d', v_min, 'big_enough', v_rev >= v_min or v_admin,
    'price_mult_world', game.wparam(rw.id, 'firm_price_mult'), 'whole_mult', game.param('firm_whole_mult'),
    'hire', game.hire_json(game.hire_now(p_airline)), 'independent', game.hire_json(game.hire_now(p_airline, true)),
    'months', '[1, 3, 6]'::jsonb,
    'areas', (select coalesce(jsonb_agg(jsonb_build_object('key', a.key, 'name', a.name, 'line', a.line) order by a.sort), '[]'::jsonb)
                from public.consultant_areas a where a.active),
    'firms', (select coalesce(jsonb_agg(jsonb_build_object(
        'key', f.key, 'name', f.name, 'line', f.line, 'strong_in', to_jsonb(f.strong_in), 'reports_month', f.reports_month,
        'band', f.band, 'models', (select jsonb_agg(m.name order by m.rank) from public.ai_models m where m.band = f.band and m.active),
        'seats', game.firm_seats(rw.id, f.key), 'taken', game.firm_taken(rw.id, f.key, rw.game_day),
        'mult', game.firm_mult(rw.id, f.key),
        'month_area_inr', game.firm_price(p_airline, f.key, 'commercial', 1),
        'month_whole_inr', game.firm_price(p_airline, f.key, null, 1),
        'why_not', case
          when f.band is not null and not exists (select 1 from public.ai_models m where m.band = f.band and m.active) then 'Not taking clients yet'
          when game.firm_seats(rw.id, f.key) is not null and game.firm_taken(rw.id, f.key, rw.game_day) >= game.firm_seats(rw.id, f.key) then 'Full: every seat is taken'
          when f.band is not null and v_full and not v_admin then 'Fully booked this month'
        end) order by f.sort), '[]'::jsonb)
                from public.consultant_firms f where f.active));
end $$;
revoke all on function public.firm_offer(uuid) from public, anon;
grant execute on function public.firm_offer(uuid) to authenticated, service_role;

-- a door for an Independent hire: the key leaves the database here and in hire_new_key, nowhere else
create function game.hire_pass(h public.consultant_hires) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare v_key text; v_id uuid;
begin
  update public.consultant_passes set ended_at = now() where hire_id = h.id and ended_at is null;
  v_key := 'door_' || replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  insert into public.consultant_passes (world_id, airline_id, made_by, label, ends_at, hire_id)
    values (h.world_id, h.airline_id, coalesce(auth.uid(), h.user_id, '00000000-0000-0000-0000-000000000000'), 'Independent',
            now() + make_interval(days => game.param('firm_pass_days')::int), h.id)
    returning id into v_id;
  insert into game.pass_keys (pass_id, key_hash) values (v_id, game.pass_hash(v_key));
  update public.consultant_hires set pass_id = v_id where id = h.id;
  return jsonb_build_object('key', v_key,
    'address', coalesce((select nullif(trim(s.value), '') from game.settings s where s.key = 'functions_url'), '') || '/door');
end $$;
revoke all on function game.hire_pass(public.consultant_hires) from public, anon, authenticated;

create function public.hire_firm(p_airline uuid, p_firm text, p_area text default null, p_months int default 1) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare rw public.worlds%rowtype; f public.consultant_firms%rowtype; v_admin boolean; v_price numeric; v_rev numeric;
        v_seats int; h public.consultant_hires%rowtype; v_door jsonb;
begin
  rw := game.actor(p_airline);
  if auth.uid() is null and not game.is_server() then raise exception 'Sign in first'; end if;
  perform pg_advisory_xact_lock(hashtext('firm:' || rw.id::text));   -- one hire at a time in a world: seats are scarce
  v_admin := coalesce((select is_admin from public.profiles where user_id = auth.uid()), false);
  if game.wparam(rw.id, 'consultant_on') < 1 then raise exception 'This world was founded without consultants'; end if;
  select * into f from public.consultant_firms where key = p_firm and active;
  if not found then raise exception 'No such firm'; end if;
  if p_months not in (1, 3, 6) then raise exception 'A firm is hired for 1, 3 or 6 months'; end if;
  if f.key = 'independent' then p_area := null;
  elsif p_area is not null and not exists (select 1 from public.consultant_areas a where a.key = p_area and a.active) then
    raise exception 'No such area';
  end if;
  if (game.hire_now(p_airline, f.key = 'independent')).id is not null then
    raise exception '%', case when f.key = 'independent' then 'Your airline already has a door open: end it first'
                              else 'Your airline already has a firm: end that hire first' end;
  end if;
  v_rev := game.revenue_28d(p_airline);
  if v_rev < game.param('firm_min_revenue_28d') and not v_admin then
    raise exception 'Firms take airlines with at least % of revenue over 28 days; yours made %',
      game.money_text(rw.id, game.param('firm_min_revenue_28d')), game.money_text(rw.id, v_rev);
  end if;
  if f.band is not null and not exists (select 1 from public.ai_models m where m.band = f.band and m.active) then
    raise exception '% is not taking clients yet', f.name;
  end if;
  v_seats := game.firm_seats(rw.id, f.key);
  if v_seats is not null and game.firm_taken(rw.id, f.key, rw.game_day) >= v_seats then raise exception '% is full: every seat is taken', f.name; end if;
  if f.band is not null and not v_admin and game.ai_month_share() >= game.param('firm_book_at_budget') then
    raise exception '% is fully booked this month', f.name;
  end if;
  v_price := game.firm_price(p_airline, f.key, p_area, p_months);
  if v_price > 0 then
    perform game.book(p_airline, rw.game_day + 1, -v_price, 'consultant', format('%s hired for %s month%s', f.name, p_months, case when p_months > 1 then 's' else '' end), -v_price);
  end if;
  insert into public.consultant_hires (world_id, airline_id, firm, area, user_id, start_day, end_day, months, price_inr, revenue_28d, mult, reports)
  values (rw.id, p_airline, f.key, p_area, auth.uid(), rw.game_day, rw.game_day + 28 * p_months, p_months, v_price, round(v_rev),
          game.firm_mult(rw.id, f.key) * game.wparam(rw.id, 'firm_price_mult'), f.reports_month * p_months)
  returning * into h;
  if f.key = 'independent' then v_door := game.hire_pass(h); select * into h from public.consultant_hires where id = h.id; end if;
  return game.hire_json(h) || coalesce(jsonb_build_object('door', v_door), '{}'::jsonb);
end $$;
revoke all on function public.hire_firm(uuid, text, text, int) from public, anon;
grant execute on function public.hire_firm(uuid, text, text, int) to authenticated, service_role;

-- ending a hire early: nothing is paid back (the term was paid when hired); an Independent door closes at once
create function public.end_hire(p_airline uuid, p_hire uuid) returns void
language plpgsql security definer set search_path to '' as $$
declare rw public.worlds%rowtype;
begin
  rw := game.actor(p_airline, false);
  update public.consultant_hires h set ended_day = rw.game_day
   where h.id = p_hire and h.airline_id = p_airline and rw.game_day < game.hire_until(h);
  if not found then raise exception 'No such hire running'; end if;
  update public.consultant_passes set ended_at = now() where hire_id = p_hire and ended_at is null;
end $$;
revoke all on function public.end_hire(uuid, uuid) from public, anon;
grant execute on function public.end_hire(uuid, uuid) to authenticated, service_role;

-- Independent: a new key for the running hire (a lost key, or one shared too widely); the old one stops at once
create function public.hire_new_key(p_airline uuid) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare h public.consultant_hires%rowtype;
begin
  perform game.actor(p_airline, false);
  h := game.hire_now(p_airline, true);
  if h.id is null then raise exception 'Your airline has no door open'; end if;
  return game.hire_pass(h);
end $$;
revoke all on function public.hire_new_key(uuid) from public, anon;
grant execute on function public.hire_new_key(uuid) to authenticated, service_role;

-- ---------- for game admins ----------
create function public.admin_firms(p_world uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare rw public.worlds%rowtype;
begin
  perform game.require_admin();
  select * into rw from public.worlds where id = p_world;
  if not found then raise exception 'No such world'; end if;
  return jsonb_build_object('world', rw.name, 'week', game.week_of(rw.game_day), 'ai_month_share', round(game.ai_month_share(), 3),
    'firms', (select coalesce(jsonb_agg(jsonb_build_object('key', f.key, 'name', f.name, 'band', f.band, 'active', f.active,
        'price_pct', f.price_pct, 'reports_month', f.reports_month, 'seats_per_10', f.seats_per_10,
        'seats', game.firm_seats(rw.id, f.key), 'taken', game.firm_taken(rw.id, f.key, rw.game_day), 'mult', game.firm_mult(rw.id, f.key),
        'hires', (select count(*) from public.consultant_hires h where h.world_id = rw.id and h.firm = f.key),
        'fees_inr', (select coalesce(sum(h.price_inr), 0) from public.consultant_hires h where h.world_id = rw.id and h.firm = f.key),
        'reports', (select count(*) from public.consultant_reports r where r.world_id = rw.id and r.firm = f.key and r.status = 'done'),
        'ai_usd', (select round(coalesce(sum(r.cost_usd), 0), 4) from public.consultant_reports r where r.world_id = rw.id and r.firm = f.key))
        order by f.sort), '[]'::jsonb) from public.consultant_firms f),
    'hires', (select coalesce(jsonb_agg(game.hire_json(h) || jsonb_build_object('airline', a.code) order by h.made_at desc), '[]'::jsonb)
                from public.consultant_hires h join public.airlines a on a.id = h.airline_id where h.world_id = rw.id));
end $$;
revoke all on function public.admin_firms(uuid) from public, anon;
grant execute on function public.admin_firms(uuid) to authenticated;

-- a firm's rate card (game admins): any of name, line, band, price_pct, reports_month, seats_per_10, active
create function public.admin_set_firm(p_firm text, p_vals jsonb) returns void
language plpgsql security definer set search_path to '' as $$
begin
  perform game.require_admin();
  update public.consultant_firms f set
    name = coalesce(p_vals ->> 'name', f.name), line = coalesce(p_vals ->> 'line', f.line),
    band = case when p_vals ? 'band' then p_vals ->> 'band' else f.band end,
    price_pct = coalesce((p_vals ->> 'price_pct')::numeric, f.price_pct),
    reports_month = coalesce((p_vals ->> 'reports_month')::int, f.reports_month),
    seats_per_10 = case when p_vals ? 'seats_per_10' then (p_vals ->> 'seats_per_10')::numeric else f.seats_per_10 end,
    active = coalesce((p_vals ->> 'active')::boolean, f.active)
   where f.key = p_firm;
  if not found then raise exception 'No such firm'; end if;
end $$;
revoke all on function public.admin_set_firm(text, jsonb) from public, anon;
grant execute on function public.admin_set_firm(text, jsonb) to authenticated;

-- the register (principle 14): hiring is the player's own call, never the consultant's
insert into public.player_actions (fn, title, does, say, fields, consultant, why_not, sort) values
('hire_firm', 'Hire a consultant firm', 'Hires a firm for 1, 3 or 6 months, for one area or the whole airline, paid in full when hired: its share of the last 28 days'' revenue a month (the whole airline twice that). Only an airline with at least {inr:firm_min_revenue_28d} of revenue over 28 days may hire. Independent opens a door to the airline''s books for the player''s own AI.', null,
  '[{"name": "firm", "arg": "p_firm", "type": "enum", "values": [["sterling", "Sterling Rao & Co"], ["banyan", "Banyan Group"], ["kite", "Kite Advisory"], ["independent", "Independent"]]}, {"name": "area", "arg": "p_area", "type": "enum", "optional": true, "note": "None: the whole airline", "values": [["commercial", "Commercial"], ["operations", "Operations"], ["finance", "Finance"], ["customer", "Customer"]]}, {"name": "months", "arg": "p_months", "type": "enum", "values": [[1, "1 month"], [3, "3 months"], [6, "6 months"]]}]'::jsonb,
  false, 'Hiring a consultant is the player''s own call', 43),
('end_hire', 'End a hire early', 'Ends a firm''s hire, or an Independent door, before its term. Nothing is paid back.', null,
  '[{"name": "hire", "arg": "p_hire", "type": "string"}]'::jsonb, false, 'Hiring a consultant is the player''s own call', 44),
('hire_new_key', 'A new key to the door', 'For an Independent hire: makes a new key and stops the old one at once.', null, '[]'::jsonb,
  false, 'Hiring a consultant is the player''s own call', 45);

-- public.consultant_finish
CREATE OR REPLACE FUNCTION public.consultant_finish(p_report uuid, p_ok boolean, p_report_json jsonb, p_tokens_in integer, p_tokens_cached integer, p_tokens_out integer, p_cost_usd numeric, p_error text, p_model text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.consultant_reports%rowtype;
begin
  select * into r from public.consultant_reports where id = p_report for update;
  if not found or r.status <> 'working' then raise exception 'No report is being written with that id'; end if;
  update public.consultant_reports
     set status = case when p_ok then 'done' else 'failed' end, report = p_report_json,
         tokens_in = coalesce(p_tokens_in, 0), tokens_cached = coalesce(p_tokens_cached, 0), tokens_out = coalesce(p_tokens_out, 0),
         cost_usd = coalesce(p_cost_usd, 0), error = left(p_error, 500),
         model = coalesce(p_model, model)   -- 0079: the model that answered last
   where id = p_report;
  if not p_ok and r.hire_id is not null then   -- 0080: a report under a hire that could not be written goes back to it
    update public.consultant_hires set used = greatest(0, used - 1) where id = r.hire_id;
  end if;
  if not p_ok and r.fee_inr > 0 then   -- the fee comes back when no report could be written (a free world pays none)
    perform game.book(r.airline_id, (select game_day + 1 from public.worlds where id = r.world_id), r.fee_inr,
                      'consultant', 'Claude consultant fee refunded', r.fee_inr, true);
  end if;
end $function$;

-- game.door_pass
CREATE OR REPLACE FUNCTION game.door_pass(p_key text)
 RETURNS consultant_passes
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.consultant_passes%rowtype;
begin
  select c.* into p from game.pass_keys k join public.consultant_passes c on c.id = k.pass_id where k.key_hash = game.pass_hash(p_key);
  if not found or p.ended_at is not null or p.ends_at <= now() then raise exception 'This door is closed'; end if;
  -- 0080: an Independent hire's door closes when the hire ends (its term is in game weeks)
  if p.hire_id is not null and not exists (select 1 from public.consultant_hires h join public.worlds w on w.id = h.world_id
                                          where h.id = p.hire_id and w.game_day < game.hire_until(h)) then
    raise exception 'This door is closed';
  end if;
  return p;
end $function$;

-- public.consultant_status
CREATE OR REPLACE FUNCTION public.consultant_status(p_airline uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  ra public.airlines%rowtype; rw public.worlds%rowtype; v_admin boolean; v_fee numeric; v_today int; v_qtr int; v_spent numeric; v_why text;
  h public.consultant_hires%rowtype;   -- 0080: the firm hired now, if any
begin
  -- the owner check of game.actor, without its row locks: the app reads this through a read-only transaction
  select * into ra from public.airlines where id = p_airline;
  if not found then raise exception 'Airline not found'; end if;
  if not game.is_server() and (auth.uid() is null or ra.user_id is distinct from auth.uid()) then
    raise exception 'This is not your airline';
  end if;
  select * into rw from public.worlds where id = ra.world_id;
  v_admin := coalesce((select is_admin from public.profiles where user_id = auth.uid()), false);
  h := game.hire_now(p_airline);
  v_fee := case when h.id is not null then 0 else game.consultant_fee(p_airline) end;   -- 0080: a hire is paid when hired
  select count(*) into v_today from public.consultant_reports
   where user_id = auth.uid() and created_at > now() - interval '24 hours' and status <> 'failed';
  select count(*) into v_qtr from public.consultant_reports
   where airline_id = p_airline and status <> 'failed' and (game_day - 1) / 91 = rw.game_day / 91;
  select coalesce(sum(cost_usd), 0) into v_spent from public.consultant_reports where created_at >= date_trunc('month', now());
  v_why := case
    when ra.status <> 'active' then 'This airline is not active'
    when rw.status = 'setup' then 'The consultant opens once the world has started'
    when rw.status = 'ended' then 'This world has ended'
    when game.wparam(rw.id, 'consultant_on') < 1 then 'This world was founded without the consultant'
    when game.param('consultant_open') < 1 and not v_admin then 'The consultant is being tested by the admins'
    when h.id is null and not v_admin and game.param('consultant_needs_hire') >= 1 then 'Hire a firm to ask for reports'   -- 0080
    when h.id is not null and h.used >= h.reports then 'This hire''s reports are used up'
    when v_spent >= game.param('consultant_budget_usd_month') then 'The consultant is fully booked this month; back on the 1st'
    when v_today >= game.param('consultant_per_day') then format('%s reports in 24 hours is the most', game.param('consultant_per_day')::int)
    when h.id is null and v_qtr >= game.param('consultant_per_quarter') and not v_admin then 'One report a game quarter: the next one opens next quarter'
    when v_fee > 0 and (select cash_inr from public.airline_finance where airline_id = p_airline) < v_fee then 'Not enough cash for the fee'
  end;
  return jsonb_build_object('fee_inr', v_fee, 'can_ask', v_why is null, 'reason', v_why, 'asked_today', v_today,
    'on', game.wparam(rw.id, 'consultant_on') >= 1, 'fee_share', game.wparam(rw.id, 'consultant_fee_share'),
    'fee_min_inr', game.wparam(rw.id, 'consultant_fee_min_inr'),
    'per_day', game.param('consultant_per_day'), 'this_quarter', v_qtr, 'admin', v_admin,
    'hire', game.hire_json(h),   -- 0080
    'busy', exists (select 1 from public.consultant_reports where airline_id = p_airline and status = 'working'
                     and created_at > now() - interval '10 minutes'));
end $function$;

-- public.consultant_start
CREATE OR REPLACE FUNCTION public.consultant_start(p_airline uuid, p_band text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare rw public.worlds%rowtype; s jsonb; v_fee numeric; v_id uuid; pb public.consultant_playbook%rowtype;
        bd public.ai_bands%rowtype; v_models jsonb; v_band text;
        h public.consultant_hires%rowtype; ar public.consultant_areas%rowtype; v_firm text;   -- 0080
begin
  rw := game.actor(p_airline, false);          -- a paused world may ask too; setup and ended are refused by the status
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  perform pg_advisory_xact_lock(hashtext('consultant:' || p_airline::text));
  -- a report still 'working' after 10 minutes never finished (the edge function stops at 150 seconds): fee back
  perform public.consultant_finish(x.id, false, null, 0, 0, 0, 0, 'Did not finish')
     from public.consultant_reports x where x.airline_id = p_airline and x.status = 'working' and x.created_at < now() - interval '10 minutes';
  s := public.consultant_status(p_airline);
  if (s ->> 'busy')::boolean then raise exception 'A report for this airline is already being written'; end if;
  if not (s ->> 'can_ask')::boolean then raise exception '%', s ->> 'reason'; end if;
  select * into pb from public.consultant_playbook where active order by version desc limit 1;
  if not found then raise exception 'The consultant has no playbook yet'; end if;
  -- 0079: the band that writes it: a game admin may pick one to compare them; everyone else gets the default
  if p_band is not null and not exists (select 1 from public.profiles p where p.user_id = auth.uid() and p.is_admin) then
    raise exception 'Only game admins may pick which models write the report';
  end if;
  -- 0080: under a hire the firm's own band writes it (an admin may still pick one to compare)
  h := game.hire_now(p_airline);
  if h.id is not null then
    select f.key, f.band into v_firm, v_band from public.consultant_firms f where f.key = h.firm;
    select * into ar from public.consultant_areas where key = h.area;
  end if;
  v_band := coalesce(p_band, v_band, (select value from game.settings where key = 'consultant_band'), 'mid');
  select * into bd from public.ai_bands where key = v_band;
  if not found then raise exception 'No such band of models: %', v_band; end if;
  select jsonb_agg(jsonb_build_object('id', m.id, 'provider', m.provider, 'model', m.model, 'name', m.name, 'free', m.free,
           'usd_mtok', jsonb_build_object('in', m.usd_mtok_in, 'out', m.usd_mtok_out,
                                          'cache_read', coalesce(m.usd_mtok_cache_read, m.usd_mtok_in),
                                          'cache_write', coalesce(m.usd_mtok_cache_write, m.usd_mtok_in))) order by m.rank)
    into v_models from public.ai_models m where m.band = v_band and m.active;
  if v_models is null then raise exception 'The % band has no models yet', v_band; end if;
  v_fee := (s ->> 'fee_inr')::numeric;
  if v_fee > 0 then perform game.book(p_airline, rw.game_day + 1, -v_fee, 'consultant', 'Claude consultant report', -v_fee); end if;
  insert into public.consultant_reports (airline_id, world_id, user_id, game_day, fee_inr, model, playbook, band, hire_id, firm)
  values (p_airline, rw.id, auth.uid(), rw.game_day + 1, v_fee, v_models -> 0 ->> 'id', pb.version, v_band, h.id, v_firm) returning id into v_id;
  if h.id is not null then update public.consultant_hires set used = used + 1 where id = h.id; end if;
  return jsonb_build_object('report_id', v_id, 'fee_inr', v_fee, 'model', v_models -> 0 ->> 'model',
                            -- 0080: the area a firm was hired for, added to the playbook
                            'playbook', pb.body || case when ar.key is not null then E'\n\n## The area you were hired for\n\n' || ar.brief
                                                      when h.id is not null then E'\n\n## The area you were hired for\n\nYou were hired for the whole airline. Look at every department and lead with what costs the most.'
                                                      else '' end,
                            'firm', v_firm, 'area', h.area,
                            'band', v_band, 'models', v_models, 'wait_seconds', bd.wait_seconds,   -- 0079
                            'actions', case when ar.key is null then public.action_list(true)   -- 0065: what the consultant may recommend (the register)
                                            else (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(public.action_list(true)) x
                                                   where x ->> 'fn' = any (ar.fns)) end,   -- 0080: only the area's
                            -- 0074: what it may ask (the list), how its report opens and how many quotes may sell forward
                            'lookups', public.lookup_list(false),
                            'opening', (select jsonb_build_object('ask', q.ask || coalesce(' This report covers ' || ar.name || ' only: ' || lower(ar.line) || '.', ''),
                                                                  'read_first', to_jsonb(coalesce(ar.read_first, q.reads)))
                                          from public.consultant_prompts q where q.key = 'review' and q.active),
                            'max_quotes', bd.max_quotes,   -- 0079: the band's own depth
                            'max_turns', bd.max_turns,
                            'usd_mtok', v_models -> 0 -> 'usd_mtok');
end $function$;

do $$
declare g record;
begin
  for g in select * from game.lookup_gaps() loop raise exception 'The consultant''s list has a gap: % (%)', g.name, g.why; end loop;
  for g in select * from game.register_gaps() loop raise exception 'The register has a gap: %', g.fn; end loop;
end $$;
