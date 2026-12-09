-- 0062: a fresh Test World (spec 14.50; the owner's yes of 9 Dec 2026).
--
-- The owner's playtest world ended on 5 Dec 2026 with its season (day 2,366), so nothing new can be seen or timed live.
-- game.open_test_world() opens the next one, and can be called again when that one's season ends (about two weeks at
-- a game week an hour):
--   * the ended world keeps everything, under a numbered name ("Test World 1");
--   * the new "Test World" is made by public.create_world, as a founded world is, so it gets every rule value a world
--     has (region, banks, shocks, seats, delays, the consultant): India, a game week an hour, 25 places, the
--     computer-run airlines, the usual defaults for the rest;
--   * it starts by itself the minute its first player has founded an airline (min_players 1), with the usual 13-week
--     pre-launch in an hour; it has no closing date (a founded world closes if nobody joins in a week).
--   * a game admin is set as its founder, so the Worlds screen lists it with a Join button until it starts.
-- The invite code is made here and shown on the Admin screen. It is never returned or printed: the repository and its
-- workflow logs are public.

create or replace function game.open_test_world() returns uuid
language plpgsql security definer set search_path to '' as $$
declare v_n int; v jsonb; v_id uuid;
begin
  if exists (select 1 from public.worlds where name = 'Test World' and status <> 'ended') then
    return null;   -- one is open or running
  end if;
  select count(*) + 1 into v_n from public.worlds where name ~ '^Test World [0-9]+$';
  update public.worlds set name = 'Test World ' || v_n where name = 'Test World';
  v := public.create_world('Test World', jsonb_build_object('pace', '1h', 'places', '25', 'min_players', 1));
  v_id := (v ->> 'world_id')::uuid;
  -- no closing date; and a game admin as its founder, so that it is listed on the Worlds screen with a Join button while
  -- it waits (a world with no founder takes players by typed invite code only)
  update public.worlds
     set join_deadline = null,
         founder_id = (select p.user_id from public.profiles p where p.is_admin order by p.user_id limit 1)
   where id = v_id;
  return v_id;
end $$;
revoke all on function game.open_test_world() from public, anon, authenticated;
comment on function game.open_test_world() is
  'Opens a fresh Test World (a game week an hour, 25 places, starts with its first airline) when none is open or running; the ended one is kept under a numbered name. Returns the new world''s id, never its invite code.';

do $$ begin perform game.open_test_world(); end $$;
