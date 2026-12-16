# End-to-end check of the app against the local stack: joins from an invite link, founds an airline, starts the
# world as admin, opens a route, flies days, and uses every player action from the screens. Saves screenshots at
# phone (390x844) and laptop (1440x900) sizes and fails on any page error or failed action.
# Usage: python3 e2e.py <app url, e.g. http://localhost:4173/airline-game/> <screenshot dir>
import json, os, re, subprocess, sys, time
from playwright.sync_api import sync_playwright, expect

BASE, OUT = sys.argv[1], sys.argv[2]
subprocess.run(['mkdir', '-p', OUT])
def sql(q):
    return subprocess.run(['psql', '-h', '/tmp', '-p', os.environ.get('PGPORT', '54322'), '-U', 'postgres', '-Atc', q], capture_output=True, text=True, check=True).stdout.strip()

CODE = sql("select s.invite_code from world_secrets s join worlds w on w.id = s.world_id where w.name = 'World 1'")
WORLD = sql("select id from worlds where name = 'World 1'")
EMAIL, PW = 'arpit@test.in', 'flying-high-1'
PW2 = 'flying-higher-2'   # after the password reset

def email_code(email):
    # The shim keeps the code Supabase would have emailed (spec 14.21).
    import urllib.request
    with urllib.request.urlopen(f'http://localhost:54321/__test/code?email={email}') as r:
        return json.loads(r.read()).get('code')
errors = []

def watch(page):
    page.on('pageerror', lambda e: errors.append(f'pageerror: {e}'))
    page.on('console', lambda m: m.type == 'error' and errors.append(f'console: {m.text}'))
    def bad(r):   # say which request a "Failed to load resource" was, and what the server answered
        if r.status >= 400:
            try: body = r.text()[:200]
            except Exception: body = ''
            print(f'  HTTP {r.status} {r.request.method} {r.url.split("/")[-1][:60]} {(r.request.post_data or "")[:160]} -> {body}')
    page.on('response', bad)

def toast_ok(page, expect_text, timeout=10000):
    """Waits for the action's own toast; fails at once if an error toast appears instead."""
    hit = page.locator('.toast.error:not([data-seen]), .toast:not(.error):not([data-seen]):has-text("%s")' % expect_text).first
    hit.wait_for(timeout=timeout)
    txt = hit.inner_text()
    if 'error' in (hit.get_attribute('class') or ''):
        page.screenshot(path=f'{OUT}/FAILED.png', full_page=True)
        raise AssertionError(f'action failed: {txt}')
    print('  toast:', txt)
    page.evaluate("document.querySelectorAll('.toast').forEach(t => t.setAttribute('data-seen', '1'))")
    return txt

def shot(page, name):
    page.wait_for_timeout(500)
    page.screenshot(path=f'{OUT}/{name}.png', full_page=True)
    print('  shot', name)

def go(page, hash_):
    page.goto(BASE + '#' + hash_)
    page.wait_for_load_state('networkidle')

import atexit
atexit.register(lambda: errors and print('\npage errors so far:\n  ' + '\n  '.join(errors)))

with sync_playwright() as p:
    b = p.chromium.launch()
    # ---------- Phone ----------
    ctx = b.new_context(viewport={'width': 390, 'height': 844}, device_scale_factor=2, is_mobile=True, has_touch=True)
    page = ctx.new_page(); watch(page)
    print('join from invite link')
    go(page, f'/join?code={CODE}')
    expect(page.get_by_role('tab', name='I have an invite')).to_have_attribute('aria-selected', 'true')
    shot(page, 'p01-join')
    page.get_by_label('Email').fill(EMAIL)
    page.get_by_label('Password').fill(PW)
    page.get_by_role('button', name='Create account').click()
    print('confirm the email with the 6-digit code')
    page.get_by_role('heading', name='Check your email').wait_for()
    mark = len(errors)   # a wrong code answers 403 by design
    page.get_by_label('6-digit code').fill('000000')
    page.get_by_role('button', name='Confirm').click()
    expect(page.get_by_role('alert')).to_contain_text('wrong or has expired')
    errors[mark:] = [e for e in errors[mark:] if 'status of 403' not in e]
    shot(page, 'p01b-code')
    page.get_by_label('6-digit code').fill(email_code(EMAIL))
    page.get_by_role('button', name='Confirm').click()
    page.get_by_text('Found your airline').wait_for()
    page.get_by_label('Airline name').fill('Tarang Air')
    page.get_by_placeholder('Search city or code').fill('Delhi')
    page.locator('.item', has_text='DEL').first.click()
    shot(page, 'p02-setup')
    page.get_by_role('button', name='Found Tarang Air').click()
    page.get_by_text('Pre-launch: 13 weeks to your first flights').wait_for()
    expect(page.locator('.checklist')).to_contain_text('has no route yet')
    shot(page, 'p03-home-new')

    print('admin starts the world')
    sql("update profiles set is_admin = true")
    page.reload(); page.wait_for_load_state('networkidle')
    go(page, '/admin')
    page.get_by_text('Invite colleagues').wait_for()
    expect(page.locator('.card.tight.num')).to_contain_text(CODE)
    shot(page, 'p04-admin')
    page.get_by_role('button', name='Start the world').click()
    page.locator('.sheet').get_by_role('button', name='Start', exact=True).click()
    toast_ok(page, 'has started')
    page.get_by_label('One game week takes').select_option('1')
    page.get_by_role('button', name='Change the clock').click()
    toast_ok(page, 'now takes 1 hour')
    page.get_by_role('heading', name='Storage').wait_for()   # 0055: the database and the files
    page.get_by_text('weeks after flying').wait_for()
    print('autopilot: the admin sets its skill, one value (migration 0057)')
    page.get_by_role('heading', name='Autopilot').wait_for()
    skill0 = page.get_by_label('Autopilot skill').input_value()
    page.get_by_label('Autopilot skill').fill('86')
    page.locator('.card', has=page.get_by_role('heading', name='Autopilot')).get_by_role('button', name='Save').click()
    toast_ok(page, 'next week of selling')
    assert sql("select num from game_params where key = 'autopilot_skill'") == '0.86', 'the skill was not saved'
    sql(f"update game_params set num = {int(skill0) / 100} where key = 'autopilot_skill'")
    shot(page, 'p04b-autopilot')
    print('connections: the admin sets the longest way round and the cut for empty seats (migration 0073)')
    cadm = page.locator('[data-admin="connections"]'); cadm.wait_for()
    assert page.get_by_label('Longest way round, times direct').input_value() == '1.7' and page.get_by_label('Deepest cut on a flight, %').input_value() == '50'
    page.get_by_label('Longest way round, times direct').fill('1.6')
    cadm.get_by_role('button', name='Save').click()
    toast_ok(page, 'next week of selling')
    assert sql("select num from game_params where key = 'conn_calc_detour'") == '1.6', 'the way round was not saved'
    sql("update game_params set num = 1.7 where key = 'conn_calc_detour'")
    print('what a consultant can ask: the list on the Admin screen (migration 0074)')
    lk = page.locator('[data-admin="lookups"]'); lk.wait_for()
    expect(lk).to_contain_text('18 look-ups');   # 0078: brief; 0081: casebook
    expect(lk.locator('[data-lookup="casebook"]')).to_contain_text('never at the door')
    expect(lk.locator('[data-lookup]').first).to_have_attribute('data-lookup', 'brief'); expect(lk.locator('[data-lookup="connection_quote"]')).to_contain_text('up to 30 seconds')
    expect(lk.locator('[data-lookup="context"]')).to_contain_text('through the door only'); expect(lk.locator('[data-prompt]')).to_have_count(5)
    print('the data bank: an admin reads a route\'s truth, read only (migration 0053)')
    page.get_by_role('heading', name='Data bank').wait_for()
    go(page, '/admin/databank')
    page.get_by_text('Travellers that week').wait_for()
    page.get_by_role('heading', name='Booking curve').wait_for()
    page.get_by_role('heading', name='Price sensitivity').wait_for()
    page.get_by_role('heading', name='Airlines flying it').wait_for()
    page.get_by_title('Week 20', exact=True).click()   # a flight week after the pre-launch, picked on the year's bars
    page.get_by_role('columnheader', name='Rival low').first.wait_for()   # 0054: each airline's rows, week of selling by week of selling
    page.get_by_text('kept').first.wait_for()
    # 0082: which fare sold how many seats, a line for each fare inside a week of selling
    fl = page.locator('[data-fares]').first; fl.wait_for()
    assert fl.locator('tbody tr[data-fare-line]').count() >= 1 and fl.locator('tbody tr[data-fares-week]').count() >= 1, 'no fare lines on the data bank'
    page.get_by_text('Which fare sold how many seats').first.wait_for()
    # seats show as whole numbers on a screen, whatever the engine keeps (the owner, 16 Dec 2026)
    odd = fl.evaluate("t => [...t.querySelectorAll('tr[data-fare-line]')].flatMap(r => [1, 3, 4].map(i => r.children[i].textContent)).filter(x => /[.]/.test(x))")
    assert not odd, f'seats on the data bank are not whole numbers: {odd[:5]}'
    shot(page, 'p04c-databank-airlines')
    # on a phone the browser widens the window to fit the page, so compare with the phone's own 390, and every card with its content
    assert page.evaluate('document.documentElement.scrollWidth') <= 391, 'the data bank page is wider than the phone'
    assert page.evaluate("[...document.querySelectorAll('.card')].every(c => c.scrollWidth <= c.clientWidth + 1)"), 'a data bank table is wider than its card'
    page.get_by_label('Sector').select_option('other')
    page.get_by_label('First airport').fill('BLR'); page.get_by_label('Second airport').fill('IXC')
    page.get_by_text('Nobody has seats on sale').wait_for()
    # 0072: the connections data bank on a pair nobody flies: the rule, nobody selling, the airports it could go through
    rule = page.locator('[data-conn-rule]'); rule.wait_for()
    expect(rule).to_contain_text('1.7 times direct at most'); expect(rule).to_contain_text('nobody flies it')
    expect(rule).to_contain_text('50% at most')   # 0073: the cut is worked out on the go, up to this
    expect(page.locator('[data-conn-sold]')).to_contain_text('Nobody has sold a connection over this pair')
    assert page.locator('[data-conn-through] tbody tr').count() >= 3, 'no airports to join the pair through'
    expect(page.locator('[data-conn-through]')).to_contain_text('busiest first')
    assert page.evaluate('document.documentElement.scrollWidth') <= 391, 'the data bank page is wider than the phone (another pair)'
    assert page.evaluate("[...document.querySelectorAll('.card')].every(c => c.scrollWidth <= c.clientWidth + 1)"), 'a data bank table is wider than its card (another pair)'
    shot(page, 'p04c-databank')
    go(page, '/admin')
    print('admin sets this world\'s disruptions')
    page.get_by_role('button', name='Rough', exact=True).click()
    expect(page.get_by_label('Currency swings: how often')).not_to_have_value('0.364')
    page.get_by_role('button', name='Save disruptions').click()
    toast_ok(page, 'Disruptions saved')
    shot(page, 'p04b-disruptions')
    assert float(sql("select num from world_params wp join worlds w on w.id = wp.world_id where w.name = 'World 1' and key = 'event_fx_prob_day'")) > 0.0019
    page.get_by_role('button', name='Real', exact=True).click()
    page.get_by_role('button', name='Save disruptions').click()
    toast_ok(page, 'Disruptions saved')

    print('open a route and assign the aircraft; with autopilot pricing from what it has learned, a market is a range that a study narrows (migration 0059)')
    sql("update game_params set num = 0.84 where key = 'autopilot_skill'")
    page.reload()
    go(page, '/network')
    page.get_by_role('button', name='Open route').first.click()
    page.locator('.sheet .item', has_text='BOM').first.click()
    guess = page.locator('.sheet [data-market-week]').inner_text()
    assert ' to ' in guess, f'no range on a market nobody has studied: {guess}'
    page.locator('.sheet').get_by_role('button', name='Quick study').click()
    toast_ok(page, 'Study done')
    expect(page.locator('.sheet')).to_contain_text('Nobody flies it now')
    expect(page.locator('.sheet')).to_contain_text('Autopilot now plans from this study')
    studied = page.locator('.sheet [data-market-week]').inner_text()
    span = lambda t: (lambda lo, hi: hi / lo)(*[float(x.replace(',', '')) for x in t.split(' to ')])
    assert ' to ' in studied and span(studied) < span(guess), f'the study did not narrow the range: {guess} then {studied}'
    shot(page, 'p05a-market-range')
    assert sql("select src from game.market_knowledge") == 'quick'
    sql("update game_params set num = 1 where key = 'autopilot_skill'")
    page.reload()
    go(page, '/network')
    page.get_by_role('button', name='Open route').first.click()
    page.locator('.sheet .item', has_text='BOM').first.click()
    assert ' to ' not in page.locator('.sheet [data-market-week]').inner_text(), 'a range while autopilot knows everything'
    shot(page, 'p05a-study')
    expect(page.locator('.sheet')).to_contain_text('first flight in week 14')
    expect(page.locator('.sheet')).to_contain_text('Launch: stations, sales and marketing')   # 0033: a launch is priced
    page.locator('.sheet').get_by_role('button', name='Open route').click()
    toast_ok(page, 'Route opened')
    page.get_by_text('Put an aircraft on this route').wait_for()
    expect(page.locator('.sheet')).to_contain_text('Room for')
    shot(page, 'p05-assign')
    page.get_by_role('button', name='Assign').click()
    toast_ok(page, 'round trips a week')

    print('quick wins (migration 0058): a new airline starts on a price list; three choices across its network, one at a time')
    rm_row = "select pricing || ':' || overbook || ':' || saver_days from airline_rm where airline_id = (select id from airlines where name = 'Tarang Air')"
    assert sql(rm_row) == 'list:off:0', sql(rm_row)
    go(page, '/')
    qw = page.locator('[data-quick-win]')
    expect(qw).to_contain_text('Let autopilot move fares')
    expect(qw).to_contain_text('one fare until you do')
    shot(page, 'p05b-quick-win')
    assert page.evaluate('document.documentElement.scrollWidth') <= 391, 'Home with a quick win is wider than the phone'
    qw.get_by_role('button', name='Switch it on').click()
    toast_ok(page, 'Autopilot moves your fares')
    expect(qw).to_contain_text('Close Saver a week before departure')
    qw.get_by_role('button', name='Close it').click()
    toast_ok(page, 'Saver closes 7 days')
    expect(qw).to_contain_text('Sell a few more seats than you have')
    qw.get_by_role('button', name='Overbook').click()
    toast_ok(page, 'Overbooking is on')
    expect(qw).to_have_count(0)
    assert sql(rm_row) == 'autopilot:standard:7', sql(rm_row)

    print('ops: hedge fuel, choose a maintenance strategy and an operating style')
    go(page, '/ops')
    page.get_by_role('heading', name='Your strategies').wait_for()
    expect(page.locator('.card', has_text='Crew')).to_contain_text('hired for you')
    shot(page, 'p05b-ops')
    go(page, '/ops/fuel')   # refactor (merge C): the old address leads to Hedging, fuel tab
    page.get_by_role('heading', name='Hedging').wait_for()
    page.get_by_role('radio', name='50%').click()
    page.get_by_role('button', name='Hedge this way').click()
    toast_ok(page, 'Hedging 50%')
    go(page, '/ops/maintenance')
    page.get_by_role('radio', name='Flight-hour contract').click()
    expect(page.locator('.card', has_text='Expect for your fleet')).to_contain_text('Maintenance a week')
    shot(page, 'p05d-maintenance')
    page.get_by_role('button', name='Switch to flight-hour contract').click()
    toast_ok(page, 'Flight-hour contract from week')
    go(page, '/ops/style')
    page.get_by_role('radio', name='High utilisation').click()
    expect(page.locator('.card', has_text='Expect for your fleet')).to_contain_text('Round trips that fit')
    shot(page, 'p05e-style')
    expect(page.locator('.card', has_text='Expect for your fleet')).to_contain_text('On time, once settled')   # 0045: from the schedules
    expect(page.locator('.card', has_text='Expect for your fleet')).to_contain_text('Delays a week')   # 0047
    page.get_by_role('button', name='Fly this way').click()
    toast_ok(page, 'High utilisation from')
    print('ops: hedge a quarter of each week\'s dollars')
    go(page, '/ops/hedging')
    page.get_by_role('tab', name='Dollars').click()
    page.get_by_text('The rupee this week').wait_for()
    page.get_by_role('radio', name='25%').click()
    shot(page, 'p05f-dollars')
    page.get_by_role('button', name='Hedge this way').click()
    toast_ok(page, 'Hedging 25%')
    assert sql("select usd_hedge_share from airline_ops o join airlines a on a.id = o.airline_id where a.name = 'Tarang Air'") == '0.25'

    print('the pre-launch: 13 weeks with nothing flying')
    go(page, '/')
    # starting the world played its first week at once
    page.get_by_text('Pre-launch: 12 weeks to your first flights').wait_for()
    expect(page.locator('.page-head .sub')).to_contain_text('Week 2 · 8 to 14 Jan 3000')
    expect(page.locator('.checklist')).to_contain_text('1 route on sale')
    expect(page.locator('.card', has_text='Coming up')).to_contain_text('Holi')
    shot(page, 'p05c-prelaunch')
    for _ in range(77):
        sql(f"select game.run_day('{WORLD}')")
    page.reload(); page.wait_for_load_state('networkidle'); page.wait_for_timeout(800)
    page.get_by_text('Pre-launch: 1 week to your first flights').wait_for()
    expect(page.locator('.page-head .sub')).to_contain_text('Week 13 · 26 Mar to 1 Apr 3000')
    assert sql(f"select count(*) from airline_daily d join airlines a on a.id = d.airline_id where a.world_id = '{WORLD}'") == '0', 'something flew in the pre-launch'

    print('fly week 14, the first week of flights')
    for _ in range(14):
        sql(f"select game.run_day('{WORLD}')")
    page.reload(); page.wait_for_load_state('networkidle'); page.wait_for_timeout(800)
    go(page, '/')
    page.get_by_text("Last week's profit").wait_for()
    shot(page, 'p06-home')
    go(page, '/ops')
    expect(page.locator('.card', has_text='Cost per seat-km')).to_contain_text('Industry median')
    expect(page.locator('.fx-strip')).to_contain_text('of your costs')
    shot(page, 'p06b-ops')

    go(page, '/network'); page.wait_for_timeout(600)
    shot(page, 'p07-network')
    nrm = page.locator('.card', has_text='Selling across the network')
    nrm.get_by_role('tab', name='Careful').click()
    nrm.get_by_role('button', name='Save').click()
    toast_ok(page, 'It counts from the next week of selling')
    assert sql("select overbook from airline_rm where airline_id = (select id from airlines where name = 'Tarang Air')") == 'careful'
    print('selling (0067): one way of selling for the whole airline, with what it brings; a route has none of its own')
    nrm.get_by_role('tab', name='Top fares').click()
    nrm.get_by_role('button', name='What it brings').click()
    expect(nrm).to_contain_text('With changes', timeout=30000)   # the next 4 flight weeks of every route sold forward twice
    shot(page, 'p07a-network-way')
    nrm.get_by_role('button', name='Save').click()
    toast_ok(page, 'It counts from the next week of selling')
    assert sql("select string_agg(distinct p.strategy, ',') from route_plans p join routes r on r.id = p.route_id join airlines a on a.id = r.airline_id where a.name = 'Tarang Air' and r.status = 'open'") == 'top'
    nrm.get_by_role('tab', name='Balanced').click()
    nrm.get_by_role('button', name='Save').click()
    toast_ok(page, 'It counts from the next week of selling')
    assert sql("select string_agg(distinct p.strategy, ',') from route_plans p join routes r on r.id = p.route_id join airlines a on a.id = r.airline_id where a.name = 'Tarang Air' and r.status = 'open'") == 'balanced'
    page.locator('.list .item.link').first.click()
    page.get_by_text('How full, last 4 weeks').wait_for()
    print('the route page (0067): the old selling screens are gone; a year is on sale')
    for gone in ['How it sells', 'Seats on sale', 'How it compares', 'Compare the 4 ways', 'Sell this way']:
        expect(page.get_by_text(gone)).to_have_count(0)
    assert int(sql(f"select max(week) - min(week) from route_weeks where airline_id = (select id from airlines where name = 'Tarang Air') and flown_e is null")) >= 50, 'not a year on sale'
    expect(page.locator('.card', has_text='Competition')).to_contain_text('Recent moves')
    shot(page, 'p07b-selling')
    print('connections (0069): the chair\'s second card; one route alone has nothing to choose')
    conn = page.locator('[data-chair="connections"]'); conn.wait_for()
    expect(conn).to_contain_text('Who gets the seat?')
    expect(conn.locator('[data-conn-none]')).to_contain_text('Needs another of your routes through')
    assert conn.get_by_role('radio').count() == 0 and conn.get_by_role('button').count() == 0, 'a setting is offered with no second route'
    for gone in ['Network selling', 'Also connections', 'Seats open to connections']:
        expect(page.get_by_text(gone)).to_have_count(0)
    rid0 = page.url.split('/route/')[1].split('?')[0]
    print('currency: an international route sells mostly abroad')
    dom_url = page.url
    far = sql("select case when m.a = 'DEL' then m.b else m.a end from markets m where m.intl and 'DEL' in (m.a, m.b) and m.km < 2500 order by m.n_biz + m.n_lei + m.n_bud desc limit 1")
    rid = sql(f"select public.open_route((select id from airlines where name = 'Tarang Air'), 'DEL', '{far}')")
    go(page, f'/route/{rid}'); page.reload(); page.wait_for_load_state('networkidle')
    page.get_by_text('Where you sell tickets').wait_for()
    page.locator('.card', has_text='Where you sell tickets').get_by_role('tab', name='Abroad').click()
    expect(page.locator('.card', has_text='Where you sell tickets')).to_contain_text('Sales team abroad')
    if sql(f"select count(*) from seat_limits s join airports a on a.country = s.country where a.iata = '{far}'") == '1':
        expect(page.locator('.card', has_text='Seats India')).to_contain_text('Airlines in this world may fly')
    shot(page, 'p07c-sell-abroad')
    page.get_by_role('button', name='Sell mostly abroad').click()
    toast_ok(page, 'Tickets sell mostly abroad')
    assert sql(f"select sell_where from route_plans where route_id = '{rid}'") == 'abroad'
    print('connections (0069): with a second route through Delhi, four named settings; the first is chosen with nothing to work out, the second from what each brings')
    conn = page.locator('[data-chair="connections"]'); conn.wait_for()
    assert [r.get_attribute('aria-label') for r in conn.get_by_role('radio').all()] == ['Nonstop only', 'Locals first', 'Balanced', 'Feed the network']
    expect(conn).to_contain_text('may take 3 seats in 10')   # 0073: a setting says only how many seats; autopilot works out the price
    expect(conn.get_by_role('radio', name='Nonstop only')).to_contain_text('now')
    expect(conn.locator('[data-conn-idle]')).to_contain_text('Brings nothing until another route through')
    expect(conn.get_by_role('button', name='Choose a setting')).to_be_disabled()
    conn.get_by_role('radio', name='Balanced').click()
    shot(page, 'p07d-connections-first')
    conn.get_by_role('button', name='Choose Balanced').click()
    toast_ok(page, 'Balanced, from next week')
    assert sql(f"select network::text || ' ' || conn_pct::text || ' ' || conn_share::text from route_plans where route_id = '{rid}'") == 'true 0.80 0.30'
    page.goto(dom_url); page.wait_for_load_state('networkidle')
    conn = page.locator('[data-chair="connections"]'); conn.wait_for()
    assert conn.get_by_role('button', name=re.compile('^Choose')).count() == 0, 'a setting can be chosen before its money is shown'
    conn.get_by_role('radio', name='Feed the network').click()
    conn.get_by_role('button', name='See what each brings').click()
    conn.get_by_role('button', name='Choose Feed the network').wait_for(timeout=60000)
    # the engine's own answer here: no connection within 1.7 times direct, nothing flying yet (the pre-launch), every setting alike, or figures
    idle = conn.locator('[data-conn-idle]').inner_text() if conn.locator('[data-conn-idle]').count() else ''
    said = ('no connection within the limit' if 'short enough to sell' in idle else 'nothing flies yet' if 'Nothing flies here' in idle
            else 'every setting alike' if conn.locator('[data-conn-flat]').count() else 'figures')
    assert not idle or said in ('no connection within the limit', 'nothing flies yet'), idle
    print(f'  the quote from the engine: {said}')
    # the card with figures on it (the engine's quote is checked against the engine in checks_55): a quote as the server gives it
    canned = {'weeks': [14, 17], 'now': 'nonstop', 'ask': 5200000, 'options': [
        {'key': 'nonstop', 'route': 162560273, 'others': 65782181, 'total': 228342454, 'connecting': 0, 'turned_away': 0},
        {'key': 'locals', 'route': 162851951, 'others': 65817033, 'total': 228668984, 'connecting': 27, 'turned_away': 1},
        {'key': 'balanced', 'route': 162822634, 'others': 65792350, 'total': 228614984, 'connecting': 64, 'turned_away': 18},
        {'key': 'feed', 'route': 162521718, 'others': 65815900, 'total': 228337618, 'connecting': 114, 'turned_away': 59}]}
    page.route('**/rpc/connection_quote', lambda r: r.fulfill(json=canned))
    page.reload(); page.wait_for_load_state('networkidle')
    conn = page.locator('[data-chair="connections"]'); conn.wait_for()
    conn.get_by_role('radio', name='Feed the network').click()
    conn.get_by_role('button', name='See what each brings').click()
    conn.get_by_role('button', name='Choose Feed the network').wait_for(timeout=20000)
    page.unroute('**/rpc/connection_quote')
    assert conn.locator('[data-conn-diff]').count() == 3 and conn.locator('.dbar').count() == 3, conn.inner_text()
    assert conn.locator('.dbar i.up').count() == 2 and conn.locator('.dbar i.down').count() == 1, 'the bars do not point the way of the money'
    expect(conn.locator('[data-conn-diff="locals"]')).to_contain_text('+'); expect(conn.locator('[data-conn-diff="feed"]')).to_contain_text('−')
    expect(conn.locator('[data-conn-rule]')).to_contain_text('Weeks 14 to 17 · against Nonstop only')
    qt = conn.locator('[data-conn-quote]').inner_text()
    assert 'This route' in qt and 'Your other routes' in qt and 'RASK' in qt and '−' in qt and '+' in qt, qt
    expect(conn.locator('[data-conn-away]')).to_contain_text('Turned away here: 59 · 0 on Nonstop only')
    print('  ' + ' | '.join(conn.inner_text().split(chr(10))[:22]))
    assert page.evaluate('document.documentElement.scrollWidth') <= 391, 'the route page with the connections card is wider than the phone'
    assert page.evaluate("(c => c.scrollWidth <= c.clientWidth + 1)(document.querySelector('[data-chair=\"connections\"]'))"), 'the connections card is wider than its card'
    shot(page, 'p07e-connections-quote')
    conn.get_by_role('button', name='Choose Feed the network').click()
    toast_ok(page, 'Feed the network, from next week')
    assert sql(f"select network::text || ' ' || conn_pct::text || ' ' || conn_share::text from route_plans where route_id = '{rid0}'") == 'true 0.70 0.60'
    sql(f"select public.close_route((select id from airlines where name = 'Tarang Air'), '{rid}')")
    page.goto(dom_url); page.wait_for_load_state('networkidle')
    page.get_by_text('How full, last 4 weeks').wait_for()

    print('last flights; What works where and the practice flight are gone (0067)')
    page.get_by_text('Last flights').wait_for()
    expect(page.locator('.card', has_text='Last flights')).to_contain_text('flew of')
    expect(page.locator('.card', has_text='Last flights')).to_contain_text('A typical flight in week')
    expect(page.locator('.card', has_text='Last flights').locator('[data-last-fare]')).to_contain_text('Average fare')   # 0082: ticket money over travellers
    expect(page.locator('.card', has_text='Last flights')).to_contain_text(re.compile(r'seats · fare '))
    go(page, '/insights'); page.wait_for_timeout(600)
    expect(page.get_by_text('Practice flight')).to_have_count(0)
    page.get_by_text("Last week's profit").wait_for()   # the old address leads Home
    go(page, '/network'); page.wait_for_timeout(600)
    page.locator('.list .item.link').first.click()
    page.get_by_text('How full, last 4 weeks').wait_for()
    page.get_by_role('button', name='Full study').click()
    toast_ok(page, 'Study done')
    expect(page.locator('.card', has_text='Route study')).to_contain_text('Business · leisure · budget')
    expect(page.get_by_text('Break-even load')).to_be_visible()
    expect(page.get_by_text('CASK', exact=True)).to_be_visible()
    shot(page, 'p08-route')

    print('lease from the pool')
    go(page, '/market')
    page.locator('.list .item.link').first.click()
    page.get_by_role('button', name='More aircraft to lease').click()
    page.get_by_role('button', name='Lease 2 aircraft').click()
    toast_ok(page, 'leased')
    page.get_by_role('heading', name='Fleet').wait_for()
    shot(page, 'p09-fleet')

    print('wet lease')
    go(page, '/market?tab=wet')
    page.get_by_role('button', name='Wet-lease one').nth(1).click()
    expect(page.locator('.sheet')).to_contain_text('free in this world')   # 0033: wet lessors are few
    expect(page.locator('.sheet')).to_contain_text('13 weeks from arrival')
    page.get_by_role('button', name='Wet-lease it').click()
    toast_ok(page, 'arrives in week')

    print('order with a business cabin, on a loan')
    go(page, '/market?tab=order')
    page.get_by_role('button', name='Choose cabin and order').nth(1).click()
    page.get_by_role('button', name='More business rows').click()
    page.get_by_role('button', name='More business rows').click()
    page.wait_for_timeout(500)
    shot(page, 'p10-configurator')
    page.get_by_role('button', name='More aircraft to order').click()
    page.get_by_role('tab', name='₹ loan').click()
    expect(page.locator('.card', has_text='Order new')).to_contain_text('no currency risk')
    page.get_by_role('button', name='Order 2 for').click()
    toast_ok(page, 'aircraft ordered')
    assert sql("select count(*) from aircraft_terms t join airlines a on a.id = t.airline_id where a.name = 'Tarang Air' and t.loan_ccy = 'inr' and t.finance_loan") == '2'

    print('extras: include meals, raise the bag price')
    go(page, '/extras')
    page.get_by_text('How extras work').wait_for()
    page.locator('.card', has_text='Meal on board').get_by_role('tab', name='Include free').click()
    page.get_by_role('button', name='More Checked bag price').click()
    shot(page, 'p16-extras')
    page.get_by_role('button', name='Save extras').click()
    toast_ok(page, 'Extras saved')

    print('borrow, repay, marketing')
    go(page, '/money')
    page.get_by_role('button', name='Borrow').click(); toast_ok(page, 'Borrowed')
    page.get_by_label('Amount (₹ crore)').fill('5')
    page.get_by_role('button', name='Repay').click(); toast_ok(page, 'Repaid')
    for _ in range(3): page.get_by_role('button', name='More marketing a week').click()
    page.get_by_role('button', name='Save marketing').click(); toast_ok(page, 'Marketing spend saved')
    shot(page, 'p11-money')
    page.get_by_role('tab', name='Cash flow').click()
    expect(page.locator('.card', has_text='Cash flow')).to_contain_text('Tickets sold')
    shot(page, 'p11b-cashflow')
    page.get_by_role('tab', name='Balance sheet').click()
    expect(page.locator('.card', has_text='Balance sheet')).to_contain_text('Advance sales')
    shot(page, 'p11c-balance')
    page.get_by_role('tab', name='Profit', exact=True).click()

    print('open a second base at BOM from the map')
    go(page, '/network'); page.wait_for_timeout(500)
    page.locator('svg text', has_text='BOM').first.click()
    page.get_by_role('button', name='Open a base here').click()
    toast_ok(page, 'is now a base')
    print('hub and route study (0040) of Mumbai')
    go(page, '/network'); page.wait_for_timeout(500)
    page.locator('svg text', has_text='BOM').first.click()
    page.get_by_role('button', name=re.compile('Study this hub')).click()
    toast_ok(page, 'Study done')
    expect(page.get_by_text('Top connecting markets through Mumbai')).to_be_visible()
    shot(page, 'p11d-hub-study')
    print('0045: no hub study abroad; the route list in groups')
    go(page, '/network?airport=DXB'); page.wait_for_timeout(500)
    expect(page.locator('.sheet')).to_contain_text('A hub study is for airports in')
    expect(page.locator('.sheet').get_by_role('button', name=re.compile('Study this hub'))).to_have_count(0)
    go(page, '/network'); page.wait_for_timeout(500)
    expect(page.locator('.card', has_text='Your routes')).to_contain_text(re.compile('Flying now|Starting soon'))
    print('studies (refactor, merge A): the hub study is listed with the prices')
    go(page, '/studies')
    expect(page.locator('.card', has_text='Prices')).to_contain_text('Hub and route study')
    expect(page.locator('.list')).to_contain_text('Mumbai')
    shot(page, 'p11e-studies')
    go(page, '/network'); page.wait_for_timeout(500)

    print('fly 7 more weeks so the leased aircraft arrive')
    for _ in range(49):
        sql(f"select game.run_day('{WORLD}')")
    page.reload(); page.wait_for_load_state('networkidle')

    print('the score: a flown week on the data bank shows what it earned of what it could (migration 0056)')
    go(page, '/admin/databank?week=18')
    page.get_by_text('Earned of what it could').first.wait_for()
    page.get_by_text('Sold too cheaply').first.wait_for()
    page.get_by_text('Lost to the forecast').first.wait_for()   # 0057: the gap by cause, and what autopilot believes
    page.get_by_text('price estimate').first.wait_for()
    assert page.evaluate('document.documentElement.scrollWidth') <= 391, 'the data bank page with scores is wider than the phone'
    assert page.evaluate("[...document.querySelectorAll('.card')].every(c => c.scrollWidth <= c.clientWidth + 1)"), 'a score card is wider than its card'
    shot(page, 'p11f-databank-score')
    scored = sql(f"select count(*) || ',' || round(min(s.earned / nullif(s.could, 0))::numeric, 2) || ',' || round(max(s.earned / nullif(s.could, 0))::numeric, 2) "
                 f"|| ',' || round((sum(s.earned) / nullif(sum(s.could), 0))::numeric, 2) "
                 f"from route_week_scores s join routes r on r.id = s.route_id where r.world_id = '{WORLD}'")
    n_sc, lo_sc, hi_sc, all_sc = scored.split(',')
    # Since autopilot's learning is on (0064) a computer-run airline's single flight week can earn far less than it could
    # (25% seen, 11 Dec 2026: its forecast for one week can be far out), so the floor is on all the weeks together.
    assert int(n_sc) > 50 and 0.0 < float(lo_sc) <= float(hi_sc) <= 1.0 and float(all_sc) > 0.6, f'scores: {scored}'
    print(f'  {n_sc} flown flight weeks scored, from {lo_sc} to {hi_sc} of what they could earn, {all_sc} over all of them')
    print("the CEO's chair on the route page: capacity, the score of the last four flown weeks, where the gap went (migration 0060)")
    crid = sql(f"select s.route_id from route_week_scores s join routes r on r.id = s.route_id join airlines a on a.id = r.airline_id "
               f"where r.world_id = '{WORLD}' and not a.is_ai and r.status = 'open' group by 1 order by count(*) desc, 1 limit 1")
    go(page, f'/route/{crid}'); page.reload(); page.wait_for_load_state('networkidle')
    capc = page.locator('[data-chair="capacity"]'); capc.wait_for()
    expect(capc).to_contain_text('Seats a week'); expect(capc).to_contain_text('Share of seats'); expect(capc).to_contain_text('RASK here')
    scc = page.locator('[data-chair="score"]'); scc.wait_for()
    expect(scc).to_contain_text('of what this market could earn'); expect(scc).to_contain_text('RASK possible')
    want = sql(f"select round(100 * least(1, sum(earned::float8) / sum(could::float8)))::int from (select s.* from route_week_scores s "
               f"where s.route_id = '{crid}' and s.week in (select distinct x.week from route_week_scores x join routes r on r.id = x.route_id "
               f"where r.airline_id = (select airline_id from routes where id = '{crid}') order by 1 desc limit 4)) y")
    shown = page.locator('[data-chair-share]').inner_text().strip()
    assert shown == f'{want}%', f"the chair's score {shown} against the table's {want}%"
    assert page.evaluate('document.documentElement.scrollWidth') <= 391, "the route page with the CEO's chair is wider than the phone"
    assert page.evaluate("[...document.querySelectorAll('[data-chair]')].every(c => c.scrollWidth <= c.clientWidth + 1)"), 'a chair card is wider than its card'
    assert page.locator('[data-chair] p').evaluate_all('els => els.every(e => e.innerText.length < 90)'), 'a line on the chair is a paragraph'
    print(f'  score {shown}; causes shown: ' + ', '.join(page.locator('[data-chair-cause]').evaluate_all('els => els.map(e => e.dataset.chairCause)')))
    shot(page, 'p11g-ceo-chair')

    print("the chair's flight weeks: two picked on the calendar, their picture, the forecast moved with the money both ways (migration 0061)")
    c_al = sql(f"select airline_id from routes where id = '{crid}'")
    sql(f"update airline_rm set pricing = 'autopilot' where airline_id = '{c_al}'")
    sql(f"delete from route_week_plans where route_id = '{crid}'")
    page.reload(); page.wait_for_load_state('networkidle')
    wkc = page.locator('[data-chair="weeks"]'); wkc.wait_for()
    cells = wkc.locator('[data-chair-week]')
    assert cells.count() >= 10, f'the calendar shows {cells.count()} flight weeks'
    for _ in range(12):   # clear whatever the chair picked by itself
        on = wkc.locator('[data-chair-week][aria-pressed="true"]')
        if on.count() == 0: break
        on.first.click()
    assert page.locator('[data-chair="call"]').count() == 0, 'a call is shown with no week picked'
    picked = [int(cells.nth(i).get_attribute('data-chair-week')) for i in (4, 5)]
    for w in picked: wkc.locator(f'[data-chair-week="{w}"]').click()
    picc = page.locator('[data-chair="picture"]'); picc.wait_for()
    expect(picc).to_contain_text(f'Weeks {picked[0]} to {picked[1]}'); expect(picc).to_contain_text('weeks out'); expect(picc).to_contain_text('sold')
    expect(picc.locator('[data-chair-fare]')).to_contain_text(re.compile(r'Average fare .+ in the latest week'))   # 0082: the average fare paid
    callc = page.locator('[data-chair="call"]'); callc.wait_for()
    expect(callc).to_contain_text(re.compile('Forecast for these weeks|the forecast for these weeks')); expect(callc).to_contain_text('Acts from next week')
    start_pct = callc.locator('.stepper .val').inner_text()
    assert start_pct in ('+10%', '+20%', '+30%', '−10%', '−20%', '−30%'), f'the stepper starts at {start_pct}'
    callc.get_by_role('button', name='More forecast').click()
    assert callc.get_by_role('button', name=re.compile('^(Raise it|Lower it)$')).count() == 0, 'the forecast can be set before its money is shown both ways'
    callc.get_by_role('button', name='See both ways').click()
    quote = callc.locator('[data-chair-quote]'); quote.wait_for(timeout=90000)
    qt = quote.inner_text()
    assert qt.count('RASK') == 2 and qt.count('If ') == 2, f'the money both ways: {qt}'
    assert page.evaluate('document.documentElement.scrollWidth') <= 391, "the route page with the chair's weeks is wider than the phone"
    assert page.evaluate("[...document.querySelectorAll('[data-chair]')].every(c => c.scrollWidth <= c.clientWidth + 1)"), 'a chair card is wider than its card'
    shot(page, 'p11h-ceo-call')
    want_pct = int(callc.locator('.stepper .val').inner_text().replace('+', '').replace('−', '-').replace('%', ''))
    callc.get_by_role('button', name=re.compile('^(Raise it|Lower it)$')).click()
    expect(page.locator('[data-chair-hand]')).to_contain_text('Set by hand', timeout=20000)
    got = sql(f"select string_agg(week || ':' || demand_pct, ',' order by week) from route_week_plans where route_id = '{crid}'")
    assert got == f'{picked[0]}:{want_pct},{picked[1]}:{want_pct}', f'the forecast set: {got}'
    assert ('+' if want_pct > 0 else '−') + f'{abs(want_pct)}%' in wkc.locator(f'[data-chair-week="{picked[0]}"]').inner_text(), 'the calendar does not show the week as set by hand'
    callc.get_by_role('button', name='Back to autopilot').click()
    page.wait_for_function("document.querySelector('[data-chair-hand]') === null", timeout=20000)
    assert sql(f"select count(*) from route_week_plans where route_id = '{crid}'") == '0', 'the weeks did not go back to autopilot'
    print(f'  weeks {picked}: forecast {want_pct}% quoted both ways ({" | ".join(qt.split(chr(10))[:6])}), set, and put back')
    print('autopilot on a route: nothing while it knows every market; with its learning on, its health, what it is doing, and no button (migrations 0064, 0066)')
    assert page.locator('[data-autopilot]').count() == 0, 'autopilot\'s card is shown while autopilot knows every market'
    sql("update game_params set num = 0.84 where key = 'autopilot_skill'")
    assert sql("select num from game_params where key = 'ptest_auto'") == '1', 'trying out fares does not start by itself'
    page.reload(); page.wait_for_load_state('networkidle')
    apc = page.locator('[data-autopilot="route"]'); apc.wait_for(timeout=20000)
    expect(apc).to_contain_text('Autopilot')
    expect(apc).to_contain_text('lost in every ₹100')
    expect(apc).to_contain_text('Counting travellers')
    expect(apc).to_contain_text('started from')
    shown = float(apc.locator('[data-autopilot-lost]').inner_text().replace('₹', ''))
    want = sql(f"select (public.autopilot(r.airline_id, r.id) -> 'routes' -> 0 ->> 'lost') || ' ' || (public.autopilot(r.airline_id, r.id) -> 'routes' -> 0 ->> 'band') from routes r where r.id = '{crid}'").split()
    assert abs(shown - float(want[0])) < 0.051 and apc.get_attribute('data-band') == want[1], f'the card shows {shown}, the server says {want}'
    expect(apc).to_contain_text({'green': 'Knows it well', 'orange': 'Getting there', 'red': 'Learning'}[want[1]])
    sql("select game.ptest_week(id, game_day + 1) from worlds where name = 'World 1'")   # the engine's step at the next week of selling
    got = sql(f"select (t.start_week - (w.game_day + 6) / 7) || ',' || (t.end_week - t.start_week) from price_tests t join worlds w on w.id = t.world_id where t.route_id = '{crid}'")
    assert got == '1,4', f'autopilot did not start trying out fares on the route: {got}'
    page.reload(); page.wait_for_load_state('networkidle')
    apc = page.locator('[data-autopilot="route"]'); apc.wait_for(timeout=20000)
    expect(apc).to_contain_text('Trying out fares · starts next week')
    assert apc.get_by_role('button').count() == 0, 'autopilot\'s card has a button'
    assert page.evaluate('document.documentElement.scrollWidth') <= 391, 'the route page with autopilot\'s card is wider than the phone'
    assert page.evaluate("[...document.querySelectorAll('[data-chair], [data-autopilot]')].every(c => c.scrollWidth <= c.clientWidth + 1)"), 'a card is wider than its card'
    assert page.locator('[data-chair] p, [data-autopilot] p').evaluate_all('els => els.every(e => e.innerText.length < 90)'), 'a line on the route page is a paragraph'
    apc.scroll_into_view_if_needed()
    shot(page, 'p11i-autopilot')
    print('  ' + apc.inner_text().replace(chr(10), ' | ')[:230])
    go(page, '/network')
    apl = page.locator('[data-autopilot="list"]'); apl.wait_for(timeout=20000)
    expect(apl).to_contain_text('least known first')
    if want[1] == 'green':
        expect(apl).to_contain_text('Knows every route well')
    else:
        expect(apl.locator(f'[data-autopilot-row="{want[1]}"]').first).to_contain_text('a week')
    assert page.evaluate('document.documentElement.scrollWidth') <= 391, 'the routes screen with autopilot\'s list is wider than the phone'
    shot(page, 'p11j-autopilot-list')
    print('  ' + apl.inner_text().replace(chr(10), ' | ')[:200])
    sql(f"delete from price_tests where route_id = '{crid}'")   # the rest plays as before it
    sql("update game_params set num = 1 where key = 'autopilot_skill'")
    print('move the leased aircraft to BOM, then refit it')
    go(page, '/fleet')
    expect(page.locator('.card.link', has_text='Wet lease').first).to_contain_text('Result last week')
    page.locator('.card.link', has_text='Wet lease').first.click()
    expect(page.locator('.card', has_text='Money')).to_contain_text('Wet-lease charge')
    shot(page, 'p12a-aircraft-money')
    page.go_back()
    page.locator('.card.link', has_text='Leased').first.click()
    page.get_by_role('button', name='Move to another base').click()
    page.get_by_label('New base').select_option('BOM')
    expect(page.locator('.sheet')).to_contain_text(re.compile('flies there empty|delivered there at no cost'))   # 0033: a ferry flight
    page.locator('.sheet').get_by_role('button', name='Move', exact=True).click()
    toast_ok(page, 'Moved to')
    page.get_by_role('button', name='Change cabin').click()
    page.get_by_role('button', name='Less economy pitch').click()
    expect(page.get_by_text(re.compile('No flights already sold are cut|This refit cancels'))).to_be_visible()   # 0045
    page.get_by_role('button', name='Refit for').click()
    toast_ok(page, 'Refit booked')
    shot(page, 'p12-aircraft')

    print('a shock on the network: an airport closure shows on Home')
    sql(f"insert into events (world_id, kind, announced_day, starts_day, ends_day, payload) select id, 'airport_closed', game_day, game_day + 1, game_day + 3, '{{\"airport\": \"DEL\"}}' from worlds where id = '{WORLD}'")
    go(page, '/'); page.reload(); page.wait_for_load_state('networkidle')
    page.get_by_text('Delhi airport is closed until week').wait_for()
    shot(page, 'p13b-airport-closed')
    sql(f"delete from events where world_id = '{WORLD}' and kind = 'airport_closed'")

    print('the consultant: the admin asks Claude (a stub here) for a report and does one of its actions (spec 14.25)')
    assert sql("select count(*) from route_plans p join airlines a on a.id = p.airline_id where a.name = 'Tarang Air' and p.conn_share = 0.5") == '0'
    go(page, '/'); page.get_by_role('button', name='Menu').click()
    page.locator('.sheet .item', has_text='Consultant').click()
    page.get_by_text('Fee for a report').wait_for()
    page.get_by_role('button', name='Ask Claude').click()
    page.locator('.sheet').get_by_role('button', name='Pay').click()
    toast_ok(page, 'Claude is reading your books')
    page.get_by_text('Stub report').wait_for(timeout=30000)
    expect(page.locator('strong', has_text='A made-up aircraft')).to_have_count(0)   # an id Claude was never shown is dropped
    expect(page.get_by_role('button', name='Do it')).to_have_count(2)
    shot(page, 'p13c-consultant')
    page.get_by_role('button', name='Do it').first.click()
    expect(page.locator('.sheet')).to_contain_text('connections on')
    page.locator('.sheet').get_by_role('button', name='Do it').click()
    toast_ok(page, 'Done:')
    assert sql("select count(*) from route_plans p join airlines a on a.id = p.airline_id where a.name = 'Tarang Air' and p.network and p.conn_share = 0.5") == '1'
    assert sql("select count(*) from transactions t join airlines a on a.id = t.airline_id where a.name = 'Tarang Air' and t.kind = 'consultant'") == '1'
    assert sql("select status || ' ' || tokens_cached || ' ' || (cost_usd > 0) || ' ' || quotes from consultant_reports") == 'done 5200 true 1'   # three turns; one quote sold forward (0074)
    assert sql("select jsonb_array_length(report->'dropped') || ' ' || (report->'dropped'->0->>'reason') from consultant_reports") == '1 aircraft_id 00000000-0000-0000-0000-000000000000 was not in the look-ups'
    expect(page.get_by_text('Left out: A made-up aircraft')).to_have_count(1)
    stub = [json.loads(l) for l in open('/tmp/claude_stub.log')]
    assert len(stub) == 3 and all(r['headers']['key'] for r in stub)
    offered = [x['name'] for x in stub[0]['body']['tools']]   # 0074: the tools come from the game's list, the quotes among them
    assert offered[:10] == ['brief', 'actions', 'overview', 'selling', 'routes', 'route_weeks', 'chair', 'fleet', 'market', 'ops_preview'], offered   # 0078: brief first
    assert offered[10:] == ['connection_quote', 'lever_quote', 'rm_preview', 'price_quote', 'cut_quote', 'submit_report'], offered
    assert all(r['body']['system'][0].get('cache_control') for r in stub), 'the playbook is not cached'
    assert not any('Tarang' in json.dumps(r['body']['messages']) for r in stub), 'a player-written name reached Claude'
    # the whole conversation is kept for admins (migration 0050): every turn, the look-ups as sent, the raw report
    tr = json.loads(sql("select trace::text from consultant_traces"))
    t1, tq, t2 = tr['turns']
    # the middle turn ran the quotes through the list (0074): the card's quote and a cost answered, a route that is not the airline's refused
    assert [r['name'] for r in tq['results']] == ['connection_quote', 'price_quote', 'connection_quote'], tq['results']
    assert '"error"' not in tq['results'][0]['content'] and '"error"' not in tq['results'][1]['content'], tq['results']
    assert "not one of this airline's routes" in tq['results'][2]['content'], tq['results'][2]
    assert tr['fn_version'] == 8 and tr['band'] == 'mid' and tr['end']['ok'] and tr['opening'].startswith("Write this week's report"), tr.get('end')
    # 0083: no clock: the run hands the report on (here before every turn but a run's first: CONSULTANT_HOP_TEST)
    assert tr['end']['runs'] == 3 and [r['hop'] for r in tr['runs']] == [0, 1, 2] and [x['run'] for x in tr['turns']] == [0, 1, 2], tr['runs']
    assert sql("select (report->>'runs') || ' ' || (alive_at is not null) || ' ' || (select count(*) from game.consultant_states) from consultant_reports") == '3 true 0'
    assert [b['type'] for b in t1['content']] == ['text', 'tool_use', 'tool_use', 'tool_use'] and t1['stop_reason'] == 'tool_use'
    assert [r['name'] for r in t1['results']] == ['overview', 'routes', 'fleet'] and all(r['content'] and r['chars'] > 0 for r in t1['results'])
    assert t1['attempts'][0]['status'] == 200 and t1['usage']['cache_creation_input_tokens'] == 2600
    raw = t2['content'][0]['input']
    assert t2['forced'] is False and len(raw['actions']) == 3, 'the raw report keeps the action the check dropped'
    assert sql("select (chars > 0) || ' ' || (select count(*) from consultant_reports) from consultant_traces") == 'true 1'
    assert 'Tarang' not in json.dumps(tr) and 'x-api-key' not in json.dumps(tr).lower()

    print("the consultant's door (migration 0075): the admin opens one to the own airline, an MCP client reads through it, and ended it is closed")
    import urllib.request, urllib.error
    go(page, '/admin')
    door = page.locator('[data-admin="door"]'); door.wait_for()
    # 0076: do the books add up? the week-by-week rows of routes, connections, city pairs and the world against each other;
    # 0082: and the fare-by-fare record against the routes (its seats, and each fare times its seats)
    bk = page.locator('[data-admin="books"]'); bk.wait_for()
    expect(bk).to_contain_text('Yes, all 8'); expect(bk.locator('[data-books][data-ok="yes"]')).to_have_count(8)
    expect(bk.locator('[data-books="fare_money"]')).to_contain_text('Each fare times its seats')
    expect(bk.locator('[data-books][data-ok="no"]')).to_have_count(0)
    bk.scroll_into_view_if_needed(); shot(page, 'p49-books')
    # 0078: the AI bill: the report just written, split into the playbook, each look-up and the writing; each look-up's read
    bill = page.locator('[data-admin="ai-bill"]'); bill.wait_for()
    expect(bill.locator('[data-bill-report]')).to_have_count(1); expect(bill.locator('[data-bill-lookup="overview"]')).to_contain_text('tokens')
    expect(bill.locator('[data-bill="month"]')).to_contain_text('1 report')
    bill.locator('[data-bill-report] summary').click(); expect(bill.locator('[data-bill-report]')).to_contain_text('playbook and tools')
    bill.scroll_into_view_if_needed(); shot(page, 'p50-ai-bill')
    door.get_by_role('button', name='Open a door').click()
    toast_ok(page, 'Door open')
    addr, key = door.locator('[data-door-address]').input_value(), door.locator('[data-door-key]').input_value()
    assert re.fullmatch(r'door_[0-9a-f]{64}', key) and addr.endswith('/functions/v1/door') and key not in addr, 'the door gave no address and key'
    expect(door.locator('[data-pass]')).to_have_count(1)
    shot(page, 'p13d-door')
    def mcp(method, params=None, k=key, bearer=False, note=False, n=[0]):
        """One MCP message to the real door function: the key in the address, or as a bearer token."""
        n[0] += 1
        body = {'jsonrpc': '2.0', 'method': method}
        if not note: body['id'] = n[0]
        if params is not None: body['params'] = params
        h = {'content-type': 'application/json', 'accept': 'application/json, text/event-stream'}
        if bearer: h['authorization'] = 'Bearer ' + k
        rq = urllib.request.Request('http://127.0.0.1:54333/door' + ('' if bearer or not k else '/' + k), data=json.dumps(body).encode(), headers=h, method='POST')
        try:
            with urllib.request.urlopen(rq, timeout=60) as r: st, raw = r.status, r.read()
        except urllib.error.HTTPError as e: st, raw = e.code, e.read()
        return st, (json.loads(raw) if raw else None)
    tool = lambda name, args: mcp('tools/call', {'name': name, 'arguments': args})[1]['result']
    st, init = mcp('initialize', {'protocolVersion': '2025-06-18', 'capabilities': {}, 'clientInfo': {'name': 'e2e', 'version': '0'}})
    assert st == 200 and init['result']['protocolVersion'] == '2025-06-18' and set(init['result']['capabilities']) == {'tools', 'prompts', 'resources'}, init
    assert 'you cannot act' in init['result']['instructions'] and '{n:' not in init['result']['instructions'] and 'Tarang' not in json.dumps(init), init
    assert mcp('notifications/initialized', note=True) == (202, None)
    st, tl = mcp('tools/list', bearer=True)   # the same key as a bearer token, as the Claude API's connector sends it
    tools = tl['result']['tools']; names = [x['name'] for x in tools]
    assert st == 200 and len(names) == 17 and names[0] == 'brief' and names[-2:] == ['context', 'prompts'] and 'connection_quote' in names, names   # 0078: brief
    assert all(x['annotations']['readOnlyHint'] and x['description'] and x['inputSchema']['type'] == 'object' for x in tools)
    assert 'route_id' in next(x for x in tools if x['name'] == 'lever_quote')['inputSchema']['required']
    ov = tool('overview', {})
    assert ov['isError'] is False and 'cash_inr' in json.loads(ov['content'][0]['text']), ov
    bad = tool('price_quote', {'kind': 'close_route', 'route_id': '00000000-0000-0000-0000-000000000000'})
    assert bad['isError'] is True and "not one of this airline's routes" in bad['content'][0]['text'], bad
    assert mcp('tools/call', {'name': 'data_bank', 'arguments': {}})[1]['error']['code'] == -32602   # not on the list: never reaches the database
    assert [p['name'] for p in mcp('prompts/list')[1]['result']['prompts']] == ['review', 'route', 'aircraft', 'cash', 'hub']
    assert mcp('prompts/get', {'name': 'route'})[1]['result']['messages'][0]['content']['text'].startswith('Why does this route lose money')
    res = mcp('resources/list')[1]['result']['resources']
    assert len(res) >= 18 and res[1]['uri'] == 'door://context/1', res[:2]
    assert mcp('resources/read', {'uri': 'door://context/1'})[1]['result']['contents'][0]['text'].startswith('## 1. ')
    assert mcp('no/such')[1]['error']['code'] == -32601 and mcp('ping')[1]['result'] == {}
    assert mcp('tools/list', k='')[0] == 401 and mcp('tools/list', k='door_' + 'a' * 64)[0] == 401
    assert sql("select count(*) || ' ' || count(*) filter (where refused is not null) || ' ' || string_agg(name, ',' order by id) from door_log") == '3 1 overview,price_quote,context'
    assert sql(f"select count(*) from door_log d where to_jsonb(d)::text like '%{key}%'") == '0' and key not in open('/tmp/door.log').read()
    door.locator('[data-pass]').get_by_role('button', name='End').click()
    toast_ok(page, 'Door closed')
    expect(door.locator('[data-pass]')).to_have_count(0)
    assert mcp('tools/list')[0] == 401, 'an ended door still answered'

    print('bands of models (migration 0079): the admin builds the budget band from OpenRouter (a stub); a report falls back past a busy free model')
    go(page, '/admin')
    mo = page.locator('[data-admin="models"]'); mo.wait_for()
    expect(mo.locator('[data-band="mid"]')).to_contain_text('In use')
    expect(mo.locator('[data-band="budget"]')).to_contain_text('No models yet')
    mo.get_by_role('button', name='Build from OpenRouter').click()
    toast_ok(page, 'Budget band: 5 models from 6 that qualify')
    expect(mo.locator('[data-band="budget"] [data-band-model]')).to_have_count(5)
    assert sql("select string_agg(model, ',' order by rank) from ai_models where band = 'budget'") == 'stub/busy:free,stub/fine:free,stub/third:free,stub/fourth:free,stub/paid'
    gets = [json.loads(l) for l in open('/tmp/claude_stub.log')]
    assert sorted(r['get'].split('?')[0] for r in gets if r.get('get')) == ['/api/v1/benchmarks', '/api/v1/models'] and all(r['headers']['key'] for r in gets if r.get('get'))
    mo.scroll_into_view_if_needed(); shot(page, 'p51-models')
    go(page, '/'); page.get_by_role('button', name='Menu').click()
    page.locator('.sheet .item', has_text='Consultant').click()
    page.get_by_role('button', name='Ask Claude').click()
    pick = page.locator('[data-band-pick]'); pick.wait_for()
    pick.get_by_role('tab', name='Budget').click()
    expect(pick).to_contain_text('Stub: Busy (free), then Stub: Fine (free)')
    shot(page, 'p52-band-pick')
    page.locator('.sheet').get_by_role('button', name='Pay').click()
    toast_ok(page, 'Claude is reading your books')
    page.get_by_text('Budget stub report by stub/fine:free').wait_for(timeout=30000)
    assert sql("select band || ' ' || model || ' ' || status || ' ' || quotes from consultant_reports order by created_at desc limit 1") == 'budget openrouter:stub/fine:free done 0'
    orq = [r for r in (json.loads(l) for l in open('/tmp/claude_stub.log')) if r.get('api') == 'openrouter' and 'body' in r]
    assert [r['body']['model'] for r in orq] == ['stub/busy:free', 'stub/fine:free', 'stub/fine:free'], [r['body']['model'] for r in orq]
    assert all(r['headers']['key'] for r in orq) and orq[0]['body']['messages'][0]['role'] == 'system' and orq[0]['body']['tool_choice'] == 'auto'
    names = [x['function']['name'] for x in orq[1]['body']['tools']]   # the budget band has no quote that sells forward
    assert 'rm_preview' not in names and 'connection_quote' not in names and 'price_quote' in names and names[0] == 'brief' and names[-1] == 'submit_report', names
    assert [m['role'] for m in orq[2]['body']['messages']] == ['system', 'user', 'assistant', 'tool', 'tool'], [m['role'] for m in orq[2]['body']['messages']]
    assert [c['function']['name'] for c in orq[2]['body']['messages'][2]['tool_calls']] == ['brief', 'routes']
    tr = json.loads(sql("select t.trace::text from consultant_traces t join consultant_reports r on r.id = t.report_id where r.band = 'budget'"))
    assert tr['fn_version'] == 8 and tr['models'][0] == 'openrouter:stub/busy:free' and tr['turns'][0]['model'] == 'openrouter:stub/fine:free', tr.get('models')
    assert 'openrouter:stub/busy:free failed (OpenRouter answered 429' in tr['turns'][0]['attempts'][1]['fallback'], tr['turns'][0]['attempts']
    assert tr['turns'][1]['usage'] == {'input_tokens': 3900, 'cache_creation_input_tokens': 0, 'cache_read_input_tokens': 0, 'output_tokens': 250}
    assert sql("select fails || ' ' || (last_fail like '%429%') from ai_models where id = 'openrouter:stub/busy:free'") == '1 true'
    assert sql("select (fails = 0 and last_ok_at is not null)::text from ai_models where id = 'openrouter:stub/fine:free'") == 'true'
    go(page, '/admin'); page.reload(); page.wait_for_load_state('networkidle')   # the bill and the bands are kept a minute
    bill = page.locator('[data-admin="ai-bill"]'); bill.wait_for()
    expect(bill.locator('[data-bill-report]')).to_have_count(2)
    expect(bill.locator('[data-bill-provider="openrouter"]')).to_contain_text('$0.0000')
    expect(page.locator('[data-admin="models"] [data-band-model="openrouter:stub/busy:free"]')).to_contain_text('failed')
    bill.scroll_into_view_if_needed(); shot(page, 'p53-ai-bill-bands')

    print('consultant firms (migration 0080): the admin hires Banyan for Operations, asks a report under the hire, opens an Independent door and closes it')
    sql("update game_params set num = 6 where key = 'consultant_per_day'")
    go(page, '/'); page.get_by_role('button', name='Menu').click()
    page.locator('.sheet .item', has_text='Consultant').click()
    firms = page.locator('[data-firms]'); firms.wait_for()
    expect(firms.locator('[data-firm]')).to_have_count(4)
    expect(firms.locator('[data-firm="kite"]')).to_contain_text('known for Operations')
    expect(firms.locator('[data-firm-score="banyan"]')).to_contain_text('New: no record yet')   # 0081
    expect(firms.locator('[data-firm-score="independent"]')).to_have_count(0)
    shot(page, 'p54-firms')
    firms.locator('[data-firm="banyan"]').get_by_role('button', name='Hire').click()
    sh = page.locator('[data-hire-sheet="banyan"]'); sh.wait_for()
    sh.get_by_role('button', name='Operations').click(); sh.get_by_role('tab', name='3 months').click()
    expect(sh).to_contain_text('12 game weeks · 6 reports')
    shot(page, 'p55-hire-sheet')
    sh.get_by_role('button', name='Hire for').click()
    toast_ok(page, 'Banyan Group hired')
    hired = page.locator('[data-hired]'); hired.wait_for()
    expect(hired).to_contain_text('Operations'); expect(hired).to_contain_text('6 of 6 reports left')
    hired.get_by_role('button', name='Ask for a report').click()
    page.locator('.sheet').get_by_role('button', name='Ask', exact=True).click()
    toast_ok(page, 'Claude is reading your books')
    page.wait_for_function("() => document.querySelectorAll('.badge').length > 0 && [...document.querySelectorAll('.badge')].some((b) => b.textContent === 'Hired')", timeout=30000)
    assert sql("select firm || ' ' || band || ' ' || status || ' ' || fee_inr::int from consultant_reports order by created_at desc limit 1") == 'banyan mid done 0'
    assert sql("select used || '/' || reports || ' ' || area from consultant_hires where firm = 'banyan'") == '1/6 operations'
    req = [json.loads(l) for l in open('/tmp/claude_stub.log')]
    last = [r for r in req if r.get('api') == 'anthropic'][-1]['body']
    assert '## The area you were hired for' in last['system'][0]['text'] and 'You were hired for Operations' in last['system'][0]['text']
    assert 'covers Operations only' in last['messages'][0]['content'], last['messages'][0]['content'][:200]
    offered = [x for x in last['tools'] if x['name'] == 'submit_report'][0]['input_schema']['properties']['actions']['items']['properties']['fn']['enum']
    assert set(offered) == {'set_maint_plan', 'set_op_style', 'set_rotation', 'return_aircraft'}, offered
    assert not any(x['name'] == 'casebook' for x in last['tools']), 'a firm with an empty casebook offered it'   # 0081
    assert sql("select count(*) from firm_cases where firm = 'banyan'") == '0'   # the stub's actions are all outside Operations: none kept
    expect(hired).to_contain_text('5 of 6 reports left')
    shot(page, 'p56-hired')
    firms.locator('[data-firm="independent"]').get_by_role('button', name='Hire').click()
    page.locator('[data-hire-sheet="independent"]').get_by_role('button', name='Hire for').click()
    made = page.locator('[data-door-made]'); made.wait_for()
    ikey = made.locator('input').nth(1).input_value()
    assert re.fullmatch(r'door_[0-9a-f]{64}', ikey), ikey
    assert mcp('tools/list', k=ikey)[0] == 200
    shot(page, 'p57-independent-key')
    made.get_by_role('button', name='Done').click()
    door = page.locator('[data-independent]'); door.wait_for()
    expect(door).to_contain_text('Door open')
    door.get_by_role('button', name='Close the door').click()
    toast_ok(page, 'Door closed')
    assert mcp('tools/list', k=ikey)[0] == 401, 'a closed Independent door still answered'
    assert sql("select game.firm_score('banyan') ->> 'reports' || ' ' || (game.firm_score('banyan') ->> 'cases')") == '1 0'   # 0081: the record the card shows
    go(page, '/admin'); page.reload(); page.wait_for_load_state('networkidle')
    fa = page.locator('[data-admin="firms"]'); fa.wait_for()
    expect(fa.locator('[data-admin-firm="banyan"]')).to_contain_text('1 of'); expect(fa.locator('[data-admin-firm="banyan"]')).to_contain_text('1 reports')
    expect(fa.locator('[data-admin-hire]')).to_have_count(2)
    fa.scroll_into_view_if_needed(); shot(page, 'p58-admin-firms')

    print('the consultant exam (migration 0083): with the world paused, every firm reports on the same airlines, then each is run forward with and without the advice')
    ex = page.locator('[data-admin="exam"]'); ex.wait_for()
    expect(ex).to_contain_text('Pause the world to run it')
    sql("update game_params set num = 2 where key = 'exam_airlines'"); sql("update game_params set num = 1 where key = 'exam_weeks'")
    sql(f"update worlds set status = 'paused', paused_at = now() where id = '{WORLD}'")
    page.reload(); ex = page.locator('[data-admin="exam"]'); ex.wait_for()
    ex.get_by_role('button', name='Run the exam').click()
    toast_ok(page, 'Exam started: 3 firms, 2 airlines')
    for _ in range(90):
        if sql("select status from consultant_exams order by created_at desc limit 1") != 'writing': break
        time.sleep(1)
    assert sql("select status from consultant_exams order by created_at desc limit 1") == 'scoring', sql("select string_agg(coalesce(firm, '-') || ':' || status, ' ') from consultant_exam_runs")
    assert sql("select count(*) from consultant_reports where exam_id is not null and status = 'done' and fee_inr = 0") == '6'
    assert sql("select count(distinct band) || ' ' || bool_and(report ? 'runs') from consultant_reports where exam_id is not null") == '3 true'
    expect(page.get_by_text('Budget stub report')).to_have_count(0)   # the exam's reports are not shown to the airline
    for _ in range(12):
        if sql("select game.exam_score_step()") in ('done', 'idle'): break
    assert sql("select status || ' ' || jsonb_array_length(result->'firms') from consultant_exams order by created_at desc limit 1") == 'done 3'
    gd = sql("select game_day from consultant_exams order by created_at desc limit 1")
    assert sql(f"select status || ' ' || game_day from worlds where id = '{WORLD}'") == f"paused {gd}", 'the exam moved the world'
    page.reload(); ex = page.locator('[data-admin="exam"]'); ex.wait_for()
    expect(ex.locator('[data-exam-firm]')).to_have_count(3)
    expect(ex).to_contain_text('Extra profit over 1 week against no advice')
    ex.scroll_into_view_if_needed(); shot(page, 'p59-admin-exam')
    sql(f"update worlds set status = 'running', paused_at = null where id = '{WORLD}'")

    print('the logs (migration 0051): the player\'s decisions, join attempts, a crash the app reports')
    uid = sql(f"select id from auth.users where email = '{EMAIL}'")
    assert int(sql(f"select count(*) from activity_log where user_id = '{uid}' and api_role = 'authenticated' and action = 'public.found_airline'")) >= 1
    assert int(sql(f"select count(*) from activity_log where user_id = '{uid}' and action = 'public.set_network' and (changes->'conn_share'->>1)::numeric = 0.5")) >= 1
    assert int(sql("select count(*) from app_events where kind = 'join' and message = 'ok'")) >= 1
    assert sql(f"select count(*) from app_events where args::text like '%{CODE}%' or detail::text like '%{CODE}%' or message like '%{CODE}%'") == '0'
    mark = len(errors)
    page.evaluate("setTimeout(() => { throw new Error('e2e crash check') })")
    page.wait_for_timeout(1500)
    errors[mark:] = [e for e in errors[mark:] if 'e2e crash check' not in e]
    assert sql(f"select count(*) from app_events where kind = 'crash' and message like '%e2e crash check%' and user_id = '{uid}' and detail->>'build' <> ''") == '1'

    if not os.environ.get('SKIP_TEARDOWN'):   # keeps a flying airline for screenshots
        print('take VT-AAA off its route, end its wet lease, close the route')
        go(page, '/network'); page.locator('.list .item.link').first.click()
        page.get_by_text('How full, last 4 weeks').wait_for()
        for _ in range(30):
            b_less = page.get_by_role('button', name='Less round trips a week').first
            if b_less.is_disabled(): break
            b_less.click()
        page.locator('.list .item', has_text='VT-AAA').get_by_role('button', name='Save').click()
        cut = page.locator('.sheet', has_text='Take VT-AAA off this route?')   # 0045: sold flights, shown before they go
        expect(cut).to_contain_text('flights already on sale')
        shot(page, 'p14-cut-check')
        cut.get_by_role('button', name='Go ahead and cancel them').click()
        toast_ok(page, 'taken off this route')
        go(page, '/fleet')
        page.locator('.card.link', has_text='VT-AAA').click()
        page.get_by_role('button', name='End the wet lease').click()
        expect(page.locator('.sheet')).to_contain_text(re.compile('Nothing more is owed|minimum hours left'))
        page.locator('.sheet').get_by_role('button', name='End the wet lease').click()
        toast_ok(page, 'wet lease has ended')
        go(page, '/network'); page.locator('.list .item.link').first.click()
        page.get_by_role('button', name='Close this route').click()
        expect(page.locator('.sheet')).to_contain_text('Tickets sold, refunded')   # 0033: refunds and compensation shown first
        page.locator('.sheet').get_by_role('button', name='Close route').click()
        toast_ok(page, 'Route closed')

    go(page, '/ranks'); page.wait_for_timeout(500)
    shot(page, 'p13-ranks')
    print('one feed (refactor, merge E): filters')
    feed = page.locator('.card', has_text='News and world events')
    feed.get_by_role('tab', name='Yours').click()
    expect(feed).to_contain_text('joined your fleet')
    feed.get_by_role('tab', name='All').click()

    # Home menu sheet
    go(page, '/')
    page.get_by_role('button', name='Menu').click()
    shot(page, 'p14-menu')
    ctx.close()

    # ---------- Laptop ----------
    ctx = b.new_context(viewport={'width': 1440, 'height': 900})
    page = ctx.new_page(); watch(page)
    go(page, '/')
    print('forgot password: a code by email, then a new password')
    page.get_by_role('tab', name='Sign in').click()
    page.get_by_role('button', name='Forgot password?').click()
    page.get_by_label('Email').fill(EMAIL)
    page.get_by_role('button', name='Send me a code').click()
    page.get_by_role('heading', name='New password').wait_for()
    page.get_by_label('6-digit code').fill(email_code(EMAIL))
    page.get_by_label('New password').fill(PW2)
    shot(page, 'd00-reset')
    page.get_by_role('button', name='Save and sign in').click()
    page.get_by_text("Last week's profit").wait_for()
    assert sql(f"select password from auth.users where email = '{EMAIL}'") == PW2
    shot(page, 'd01-home')
    for h, n in [('/extras', 'd09-extras'), ('/network', 'd02-network'), ('/ops', 'd04-ops'), ('/fleet', 'd04b-fleet'), ('/money', 'd05-money'), ('/market', 'd06-market'), ('/ranks', 'd08-ranks'), ('/configure/A21N', 'd07-configurator')]:
        go(page, h); page.wait_for_timeout(700); shot(page, n)
    go(page, '/network')
    if page.locator('.list .item.link').count():
        page.locator('.list .item.link').first.click(); page.get_by_text('How full, last 4 weeks').wait_for()
        shot(page, 'd03-route')
    go(page, '/admin'); page.get_by_text('Selling strategies').wait_for()
    page.get_by_role('heading', name='Computer-run airlines').wait_for()
    page.get_by_label('Koel Air aggression').fill('0.8')
    page.locator('tr', has_text='Koel Air').get_by_role('button', name='Save').click()
    toast_ok(page, 'Koel Air saved')
    shot(page, 'd10-admin')
    ctx.close()

    print('an existing player joins a second world from its invite link')
    sql("insert into worlds (name, demand_scale) values ('Test World', 0.5)")
    sql("insert into world_secrets (world_id, invite_code) select id, 'second01' from worlds where name = 'Test World'")
    ctx = b.new_context(viewport={'width': 390, 'height': 844}, is_mobile=True, has_touch=True)
    page = ctx.new_page(); watch(page)
    mark = len(errors)
    go(page, '/join?code=second01')
    page.get_by_label('Email').fill(EMAIL)
    page.get_by_label('Password').fill(PW2)
    page.get_by_role('button', name='Create account').click()
    page.get_by_text('Found your airline').wait_for()
    expect(page.get_by_label('Invite code')).to_have_value('second01')
    page.get_by_label('Airline name').fill('Second Air')
    page.locator('.item', has_text='BOM').first.click()
    page.get_by_role('button', name='Found Second Air').click()
    page.get_by_role('heading', name='Second Air').wait_for()
    shot(page, 'p15-second-world')
    errors[mark:] = [e for e in errors[mark:] if 'status of 400' not in e]

    print('a player earns the right to found a world, founds one and plays it When all are ready (spec 14.22)')
    sql("update profiles set is_admin = false")
    go(page, '/worlds'); page.reload(); page.wait_for_load_state('networkidle')
    page.get_by_role('heading', name='Your worlds').wait_for()
    expect(page.locator('.list').first).to_contain_text('Tarang Air')
    go(page, '/worlds/new')
    page.get_by_role('heading', name='What it takes').wait_for()
    expect(page.locator('.card', has_text='What it takes')).not_to_contain_text('4 of 4 done')
    TA = sql("select id from airlines where name = 'Tarang Air'")
    for qn in range(1, 5):
        sql(f"insert into quarterly_reports (airline_id, quarter, revenue, op_profit, net_profit, pax) values ('{TA}', {qn}, 1e9, 3e7, 2e7, 1000) "
            "on conflict (airline_id, quarter) do update set op_profit = 3e7")
    page.reload(); page.wait_for_load_state('networkidle')
    expect(page.locator('.card', has_text='What it takes')).to_contain_text('4 of 4 done')
    page.get_by_label('World name').fill('Monsoon League')
    expect(page.locator('.choice', has_text='Middle East')).to_be_disabled()
    page.locator('.choice', has_text='15 min').click()
    page.locator('.choice', has_text='When all are ready').click()
    shot(page, 'p16-new-world')
    page.get_by_role('button', name='Next: the market').click()
    page.locator('.choice', has_text='₹250 cr').click()
    page.locator('.choice', has_text='Banks watch you closely').click()
    page.locator('.choice', has_text='Seven in ten').click()
    page.locator('.choice', has_text='Only players').click()
    expect(page.locator('.choice', has_text='Twice as often')).to_contain_text('an airport closure every quarter')
    shot(page, 'p17-new-world-market')
    page.get_by_role('button', name='Found Monsoon League').click()
    page.get_by_text('Monsoon League is founded').wait_for()
    page.get_by_role('button', name='Found my airline').click()
    page.get_by_text('Joining Monsoon League').wait_for()
    expect(page.locator('.kv')).to_contain_text('₹250 cr')
    expect(page.get_by_label('Invite code')).to_have_count(0)
    page.get_by_label('Airline name').fill('Monsoon Air')
    page.locator('.item', has_text='BLR').first.click()
    page.get_by_role('button', name='Found Monsoon Air').click()
    page.get_by_role('heading', name='Monsoon Air').wait_for()
    MW = sql("select id from worlds where name = 'Monsoon League'")
    assert sql("select credit_limit_inr::bigint from airline_finance f join airlines a on a.id = f.airline_id where a.name = 'Monsoon Air'") == '1000000000'
    print('it starts by itself once its minimum has joined (lowered to 1 here), then the founder plays it When all are ready')
    sql(f"update worlds set min_players = 1 where id = '{MW}'")
    sql("select game.tick()")
    assert sql(f"select status from worlds where id = '{MW}'") == 'running'
    for _ in range(84):
        sql(f"select game.run_day('{MW}')")
    page.reload(); page.wait_for_load_state('networkidle')
    page.get_by_text('0 of 1 ready').wait_for()
    shot(page, 'p18-ready')
    page.get_by_role('button', name='Ready', exact=True).click()
    toast_ok(page, 'Ready. The week')
    day = int(sql(f"select game_day from worlds where id = '{MW}'"))
    sql("select game.tick()")
    assert int(sql(f"select game_day from worlds where id = '{MW}'")) == day + 7, 'the week was not played once all were ready'
    go(page, '/admin'); page.reload(); page.wait_for_load_state('networkidle')
    page.get_by_role('heading', name='Your world').wait_for()
    expect(page.locator('body')).not_to_contain_text('Selling strategies')
    page.get_by_role('button', name='Move on the clock').click()
    toast_ok(page, 'Weeks now move on the clock')
    shot(page, 'p19-your-world')
    go(page, '/worlds'); page.wait_for_timeout(600)
    shot(page, 'p20-worlds')
    ctx.close()
    b.close()

print('week-by-week history: a player reads only their own routes and cannot write (migration 0054)')
def as_user(uid, q):
    claims = '{"sub":"%s","role":"authenticated"}' % uid
    r = subprocess.run(['psql', '-h', '/tmp', '-p', os.environ.get('PGPORT', '54322'), '-U', 'postgres', '-At', '-c',
                        f"begin; set local role authenticated; select set_config('request.jwt.claims', '{claims}', true); {q}; rollback;"],
                       capture_output=True, text=True)
    return r.stdout.strip().split('\n')[-2] if r.returncode == 0 else 'ERROR ' + r.stderr.strip()
PLAYER = sql("select a.user_id from airlines a join worlds w on w.id = a.world_id where w.name = 'World 1' and not a.is_ai and a.user_id is not null limit 1")
all_rows = int(sql("select count(*) from route_week_history"))
own = as_user(PLAYER, "select count(*) || ',' || count(*) filter (where r.airline_id not in (select id from airlines where user_id = auth.uid())) "
                      "from route_week_history h join routes r on r.id = h.route_id")
mine, others = [int(x) for x in own.split(',')]
assert 0 < mine < all_rows and others == 0, f'history rows seen by a player: {own} of {all_rows}'
nobody = as_user('00000000-0000-0000-0000-00000000dead', 'select count(*) from route_week_history')
assert nobody == '0', f'a stranger sees history rows: {nobody}'
print('markets (migration 0059): the table is for admins only; players see each market through markets_seen')
assert as_user('00000000-0000-0000-0000-00000000dead', 'select count(*) from markets') == '0', 'a player can read the markets table'
was_admin = sql(f"select coalesce((select is_admin from profiles where user_id = '{PLAYER}'), false)")
sql(f"update profiles set is_admin = false where user_id = '{PLAYER}'")
assert as_user(PLAYER, 'select count(*) from markets') == '0', 'a player who is not an admin can read the markets table'
# 0060: the score table stays closed to a player; the chair gives the player's own market and refuses another airline's
assert as_user(PLAYER, 'select count(*) from route_week_scores') == '0', 'a player who is not an admin can read the score table'
pr = sql(f"select r.airline_id || ',' || r.id from routes r join airlines a on a.id = r.airline_id where a.user_id = '{PLAYER}' order by r.status desc, r.id limit 1")
assert ',' in pr, f"the player has no route to sit in the chair of: {pr}"
p_al, p_rt = pr.split(',')
own_chair = as_user(PLAYER, f"select public.chair('{p_al}', '{p_rt}') ->> 'weeks'")
assert own_chair.isdigit(), f"a player's own chair: {own_chair}"
ot = sql("select r.airline_id || ',' || r.id from routes r join airlines a on a.id = r.airline_id where a.is_ai limit 1")
o_al, o_rt = ot.split(',')
other_chair = as_user(PLAYER, f"select public.chair('{o_al}', '{o_rt}')")
assert other_chair.startswith('ERROR') and 'Not your airline' in other_chair, f"another airline's chair: {other_chair[:120]}"
cross = as_user(PLAYER, f"select public.chair('{p_al}', '{o_rt}')")
assert cross.startswith('ERROR') and 'Not your route' in cross, f"a rival's route in the player's chair: {cross[:120]}"
print("  the CEO's chair (0060): a player reads the own market's, not a rival's; the score table stays closed")
# 0063: the price test: a player reads and starts the own, never a rival's, and cannot write the table
own_pt = as_user(PLAYER, f"select public.price_test('{p_al}', '{p_rt}') ->> 'state'")
assert own_pt in ('open', 'running', 'known', 'list', 'knows', 'early', 'closed'), f"a player's own price test: {own_pt}"
other_pt = as_user(PLAYER, f"select public.price_test('{o_al}', '{o_rt}')")
assert other_pt.startswith('ERROR') and 'Not your airline' in other_pt, f"another airline's price test: {other_pt[:120]}"
start_pt = as_user(PLAYER, f"select public.start_price_test('{o_al}', '{o_rt}')")
assert start_pt.startswith('ERROR') and 'not your airline' in start_pt, f"starting another airline's price test: {start_pt[:120]}"
reg_n = as_user(PLAYER, "select count(*) from player_actions")   # 0065: the register is read by players, never written
as_user(PLAYER, "update player_actions set consultant = false, why_not = 'x' where fn = 'borrow'")
assert int(reg_n) >= 39 and sql("select consultant::text from player_actions where fn = 'borrow'") == 'true', f"the register: {reg_n} rows read, or a player wrote it"
assert sql("select count(*) from game.register_gaps()") == '0', "a player's function has no row in the register"
gone = as_user(PLAYER, f"select public.set_strategy('{p_al}', '{p_rt}', 'top')")   # 0067: a route has no way of selling of its own
assert gone.startswith('ERROR') and 'does not exist' in gone, f"a route's own way of selling: {gone[:120]}"
assert as_user(PLAYER, 'select count(*) from sector_insights') == '0', 'a player reads What works where'
print(f"  the old selling functions are gone (0067); What works where is closed to players ({sql('select count(*) from sector_insights')} rows kept for the computer-run airlines)")
own_start = as_user(PLAYER, f"select public.start_price_test('{p_al}', '{p_rt}')")   # 0064: autopilot starts it, never a player
assert own_start.startswith('ERROR') and 'by itself' in own_start, f"a player starting the own price research: {own_start[:120]}"
write_pt = as_user(PLAYER, f"insert into price_tests (world_id, airline_id, route_id, a, b, start_week, end_week) select world_id, airline_id, id, least(origin, dest), greatest(origin, dest), 1, 2 from routes where id = '{p_rt}'")
assert write_pt.startswith('ERROR') and 'permission denied' in write_pt, f"a player writing a price test directly: {write_pt[:120]}"
print("  price research (0063, 0064): a player reads the own, not a rival's, cannot start it and cannot write the table")
sql(f"update profiles set is_admin = true where user_id = '{PLAYER}'")
assert int(as_user(PLAYER, 'select count(*) from markets')) > 20000, 'an admin cannot read the markets table'
sql(f"update profiles set is_admin = {'true' if was_admin == 't' else 'false'} where user_id = '{PLAYER}'")
wr = as_user(PLAYER, 'delete from route_week_history')
assert wr.startswith('ERROR') and 'permission denied' in wr, f'a player could write history: {wr}'
print(f'  a player sees {mine} of {all_rows} rows, a stranger none, and cannot delete')


print('old week-by-week detail moves to files: the real archive function and the files it writes (migration 0055)')
import gzip, json, urllib.request, glob
def archive():
    req = urllib.request.Request('http://localhost:54321/functions/v1/archive', data=b'{}', headers={'content-type': 'application/json'}, method='POST')
    with urllib.request.urlopen(req, timeout=180) as r: return json.loads(r.read())
sql("update game_params set num = 500 where key = 'history_keep_weeks_pairs'")   # 0076: the city pairs' and connections' rows wait for their own turn below
first = archive()
assert first == {**first, 'files': 0, 'rows': 0}, f'with a game year to keep nothing should move yet: {first}'
W1 = sql("select id from worlds where name = 'World 1'")
sql("update game_params set num = 3 where key = 'history_keep_weeks'; update game_params set num = 2 where key = 'history_batch'")
ready = json.loads(sql("select public.history_next(1000)"))
before = int(sql("select count(*) from route_week_history"))
assert len(ready) >= 3, f'flight weeks ready to move: {len(ready)}'
moved = archive()
assert moved['files'] == 2 and moved['rows'] == ready[0]['rows'] + ready[1]['rows'] and moved['bytes'] > 0, f'the first call moves a batch of two: {moved}'
files = sorted(glob.glob(f'/tmp/e2e-storage/history/*/week_*.csv.gz'))
assert len(files) == 2, files
lines = gzip.open(files[0], 'rt').read().strip().split('\n')
assert lines[0].startswith('airline,origin,dest,route_id,week,sell_week,') and len(lines) - 1 == ready[0]['rows'], f'{lines[0][:60]} / {len(lines) - 1} rows'
rec = sql("select count(*) || ',' || sum(rows) || ',' || sum(bytes) from history_files")
assert rec == f"2,{moved['rows']},{moved['bytes']}", f'the record of files: {rec}'
assert int(sql("select count(*) from route_week_history")) == before - moved['rows'], 'exactly the moved rows left the database'
assert sum(os.path.getsize(f) for f in files) == moved['bytes'], 'the files are the size on record'
while archive()['files'] > 0: pass   # the rest, a batch at a time
assert sql("select public.history_next(10)") == '[]' and len(glob.glob('/tmp/e2e-storage/history/*/week_*.csv.gz')) == len(ready), 'every ready flight week is in a file'
left = int(sql("select count(*) from route_week_history"))
assert archive()['files'] == 0 and int(sql("select count(*) from route_week_history")) == left, 'a call with nothing ready changes nothing'
print(f"  {len(ready)} flight weeks in files ({sum(os.path.getsize(f) for f in glob.glob('/tmp/e2e-storage/history/*/week_*.csv.gz')) // 1024} KB for {before - left} rows); {left} rows stay")
sql("update game_params set num = 52 where key = 'history_keep_weeks'; update game_params set num = 6 where key = 'history_batch'")

print("the city pairs' and the connections' week-by-week rows move the same way (migration 0076)")
sql("update game_params set num = 3 where key = 'history_keep_weeks_pairs'; update game_params set num = 2 where key = 'history_batch'")
ready2 = json.loads(sql("select public.history_next2(1000)"))
n_mk = [r for r in ready2 if r['kind'] == 'market']; n_cx = [r for r in ready2 if r['kind'] == 'conn']
before2 = int(sql("select (select count(*) from market_week_history) + (select count(*) from connection_week_history)"))
assert len(n_mk) >= 3, f'city-pair flight weeks ready to move: {len(n_mk)}'
moved2 = archive()
assert moved2['files'] == 2 and moved2['rows'] == ready2[0]['rows'] + ready2[1]['rows'] and moved2['bytes'] > 0, f'the first call moves a batch of two: {moved2}'
while archive()['files'] > 0: pass
mf = sorted(glob.glob('/tmp/e2e-storage/history/*/market_week_*.csv.gz')); cf = sorted(glob.glob('/tmp/e2e-storage/history/*/conn_week_*.csv.gz'))
assert len(mf) == len(n_mk) and len(cf) == len(n_cx), f'{len(mf)} city-pair files for {len(n_mk)} flight weeks, {len(cf)} connection files for {len(n_cx)}'
ml = gzip.open(mf[0], 'rt').read().strip().split('\n')
assert ml[0].startswith('a,b,week,sell_week,look_b,look_l,look_u,ns_b') and len(ml) - 1 == n_mk[0]['rows'], f'{ml[0][:60]} / {len(ml) - 1} rows'
if cf: assert gzip.open(cf[0], 'rt').readline().startswith('airline,a,b,hub,week,sell_week,ask_b'), 'a connection file starts with its heading'
left2 = int(sql("select (select count(*) from market_week_history) + (select count(*) from connection_week_history)"))
assert left2 == before2 - sum(r['rows'] for r in ready2), 'exactly the moved rows left the database'
assert sql("select public.history_next2(10)") == '[]', 'nothing is left waiting'
kinds = sql("select string_agg(k, ',' order by k) from (select distinct kind as k from history_files) x")
assert kinds == ('conn,market,route' if cf else 'market,route'), f'the files are recorded by kind: {kinds}'
assert len(glob.glob('/tmp/e2e-storage/history/*/week_*.csv.gz')) == len(ready), "the routes' own files are untouched"
print(f"  {len(mf)} city-pair files and {len(cf)} connection files ({sum(os.path.getsize(f) for f in mf + cf) // 1024} KB for {before2 - left2} rows); {left2} rows stay")
sql("update game_params set num = 13 where key = 'history_keep_weeks_pairs'; update game_params set num = 6 where key = 'history_batch'")

print('the fare-by-fare lines move the same way (migration 0082)')
sql("update game_params set num = 3 where key = 'history_keep_weeks_fares'")
ready3 = [r for r in json.loads(sql("select public.history_next2(1000)")) if r['kind'] == 'fares']
before3 = int(sql("select count(*) from route_week_fares"))
assert len(ready3) >= 3 and all(r['rows'] > 0 for r in ready3), f'flight weeks of fare lines ready to move: {len(ready3)}'
while archive()['files'] > 0: pass
ff = sorted(glob.glob('/tmp/e2e-storage/history/*/fares_week_*.csv.gz'))
assert len(ff) == len(ready3), f'{len(ff)} files of fare lines for {len(ready3)} flight weeks'
fl = gzip.open(ff[0], 'rt').read().strip().split('\n')
assert fl[0].startswith('airline,origin,dest,week,sell_week,step,steps,fare_s,fare_f,fare_b,n_s') and len(fl) - 1 == ready3[0]['rows'], f'{fl[0][:60]} / {len(fl) - 1} rows'
left3 = int(sql("select count(*) from route_week_fares"))
assert left3 == before3 - sum(r['rows'] for r in ready3), 'exactly the moved fare lines left the database'
assert sql("select public.history_next2(10)") == '[]', 'nothing is left waiting'
assert 'fares' in sql("select string_agg(k, ',' order by k) from (select distinct kind as k from history_files) x"), 'the files of fare lines are on record'
print(f"  {len(ff)} files of fare lines ({sum(os.path.getsize(f) for f in ff) // 1024} KB for {before3 - left3} lines); {left3} lines stay")
sql("update game_params set num = 13 where key = 'history_keep_weeks_fares'")
print('\nerrors:' if errors else '\nno page errors')
for e in errors: print(' ', e)
sys.exit(1 if errors else 0)
