// The aircraft on offer as a consultant look-up (migration 0088, card #132): the lessors' aircraft, the pool limit, the new
// orders and the wet leases, all public except this airline's own lease count. No other airline's leases, orders, aircraft
// or delivery slots appear in it, and nobody but the server can run it.
export async function checks69(t) {
  const { q, one, ok, as } = t;
  await as(null);
  console.log('The aircraft on offer for the consultant (0088)');
  const err = async (sql, args) => { try { await q(sql, args); return ''; } catch (e) { return String(e.message); } };

  const P = '00000000-0000-0000-0000-0000000069a1', P2 = '00000000-0000-0000-0000-0000000069b1', W = '00000000-0000-0000-0000-0000000069f0';
  await q(`insert into auth.users (id) values ($1), ($2) on conflict do nothing`, [P, P2]);
  await q(`insert into public.profiles (user_id, display_name, is_admin) values ($1, 'Offers admin', true), ($2, 'Offers player', false)
           on conflict (user_id) do update set is_admin = excluded.is_admin`, [P, P2]);
  await q(`insert into public.worlds (id, name, demand_scale, max_airlines, pilots, prelaunch_weeks, selling, rm, bot_scale)
    values ($1, 'Test 69', 0.5, 25, false, 0, true, 'v2', 0)`, [W]);
  await q(`insert into public.world_secrets (world_id, invite_code) values ($1, 'test6992')`, [W]);
  await as(P);
  const A = await one(`select public.found_airline('test6992', 'Offers Air', 'QO', 'DEL')`);
  await as(P2);
  const B = await one(`select public.found_airline('test6992', 'Rival Air', 'QR', 'BOM')`);
  await as(null);
  await q(`select public.admin_start_world($1)`, [W]);
  await as(P);
  const pass = (await one(`select public.admin_pass_create($1, 'offers test')`, [A])).pass_id;
  await as(null);
  const offers = () => one(`select public.consultant_data($1, 'aircraft_offers', '{}')`, [pass]);
  const big = `seats_econ + seats_biz between 150 and 200`;
  const poolAt = (n) => one(`select id from public.aircraft where world_id = $1 and status = 'pool' and ${big} order by built_day desc limit 1 offset $2`, [W, n]);
  const ac = await one(`select count(*)::int from public.aircraft_types`);

  // ---------- the airline leases two aircraft, the rival leases one and wet-leases one ----------
  const legs = [await poolAt(0), await poolAt(1)];
  await as(P);
  await q(`select public.lease_aircraft($1, $2, 'DEL')`, [A, legs[0]]);
  await q(`select public.lease_aircraft($1, $2, 'DEL')`, [A, legs[1]]);
  await as(P2);
  const rivalLease = await poolAt(0);
  await q(`select public.lease_aircraft($1, $2, 'BOM')`, [B, rivalLease]);
  const rivalWet = await one(`select public.wet_lease($1, 'A20N', 'BOM')`, [B]);
  const rivalOrder = await one(`select public.order_aircraft($1, 'A20N', 'BOM', 0, null, 30, 'cash')`, [B]);
  await as(null);

  const o = await offers();
  const text = JSON.stringify(o);
  const pool = await one(`select count(*)::int from public.aircraft where world_id = $1 and status = 'pool'`, [W]);
  const lessorTotal = o.lessor_pool.reduce((s, r) => s + r.aircraft, 0);
  const ages = ['0 to 4 years', '5 to 8 years', '9 years and older'];
  const a20 = await one(`select name from public.aircraft_types where id = 'A20N'`);
  const wet = o.wet_leases.find((w) => w.type === a20);
  const lead = Number(await one(`select num from public.game_params where key = 'order_lead_min_days'`));
  const deposit = Number(await one(`select num from public.game_params where key = 'order_deposit_share'`));

  ok('the look-up is on the consultant\'s list as a data answer, for the game and for the door, with no gap',
    (await one(`select kind from public.consultant_lookups where name = 'aircraft_offers' and active`)) === 'data'
    && (await one(`select public.lookup_list(true)`)).some((l) => l.name === 'aircraft_offers')
    && (await one(`select public.lookup_list(false)`)).some((l) => l.name === 'aircraft_offers')
    && Number(await one(`select count(*) from game.lookup_gaps()`)) === 0);

  ok('it answers with the game week, the pool limit, the lessors\' aircraft, the new orders and the wet leases',
    Number.isInteger(o.game_week) && o.pool_limit && Array.isArray(o.lessor_pool) && Array.isArray(o.new_orders) && Array.isArray(o.wet_leases),
    Object.keys(o).join(', '));

  ok('the pool limit counts only this airline\'s own leases: two made, six allowed, four left (the rival\'s lease is not in it)',
    o.pool_limit.leased_in_window === 2 && o.pool_limit.limit === 6 && o.pool_limit.left === 4 && o.pool_limit.window_days === 91,
    JSON.stringify(o.pool_limit));

  ok('the lessors\' aircraft are the world\'s pool, grouped by cabin and age, with every aircraft counted once and rent a month in dollars',
    lessorTotal === pool && pool > 0 && o.lessor_pool.every((r) => ages.includes(r.age) && r.aircraft > 0 && r.rent_usd_month_from > 0
      && r.rent_usd_month_from <= r.rent_usd_month_to && Number.isInteger(r.arrives_in_days) && r.arrives_in_days > 0),
    `pool ${pool}, counted ${lessorTotal}`);

  ok('each new order has its price, deposit (the world\'s share) and shortest wait, and every type is there',
    o.new_orders.length === ac && o.new_orders.every((x) => x.price_usd > 0 && x.shortest_wait_days >= lead
      && Math.abs(x.deposit_usd - deposit * x.price_usd) <= 1 && typeof x.lands_before_season_end === 'boolean'),
    JSON.stringify(o.new_orders[0]));

  const wetParam = async (k) => Number(await one(`select num from public.game_params where key = $1`, [k]));
  ok('the wet leases give the rate an hour, the aircraft free (the rival\'s wet lease is counted as taken), and the lead time and term',
    o.wet_leases.length === ac && wet && wet.aircraft_in_world > 0 && wet.free_aircraft === wet.aircraft_in_world - 1
    && wet.rate_usd_per_block_hour > 0 && wet.arrives_in_days === await wetParam('wet_lead_days')
    && wet.min_weeks === await wetParam('wet_min_weeks') && wet.min_hours_a_day === await wetParam('wet_min_hours_day'),
    JSON.stringify(wet));

  ok('nothing names another airline, its aircraft or its delivery: no id of the rival or of its aircraft, and no code of its airline',
    !text.includes(B) && !text.includes(rivalLease) && !text.includes(rivalOrder.aircraft_id) && !text.includes(rivalWet.aircraft_id)
    && !text.includes('QR') && !/aircraft_id|airline|reg"/.test(text), text.slice(0, 160));

  // ---------- the limit: a seventh lease is refused, and the look-up shows none left ----------
  await as(P);
  for (let i = 2; i < 6; i++) await q(`select public.lease_aircraft($1, $2, 'DEL')`, [A, await poolAt(0)]);
  const seventh = await err(`select public.lease_aircraft($1, $2, 'DEL')`, [A, await poolAt(0)]);
  await as(null);
  const full = await offers();
  ok('six leases in 91 days leave none, and the seventh is refused by the game as before',
    full.pool_limit.leased_in_window === 6 && full.pool_limit.left === 0 && /at most 6/.test(seventh), `${JSON.stringify(full.pool_limit)} · ${seventh}`);

  // ---------- who may run it ----------
  const who = (await one(`select jsonb_build_object(
      'player', has_function_privilege('authenticated', 'game.aircraft_offers(uuid)', 'execute'),
      'anon', has_function_privilege('anon', 'game.aircraft_offers(uuid)', 'execute'))`));
  ok('the function is for the server alone: a signed-in player or an anonymous caller cannot run it',
    who.player === false && who.anon === false, JSON.stringify(who));
}
