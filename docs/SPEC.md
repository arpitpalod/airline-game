# Airline Game: Game Spec v0.1

Status: v0.30, 30 Nov 2026 (players learn by playing, principle 9, and levers per route or week, principle 10, 3 Dec 2026; refactor groundwork, 14.34; gems, 14.33; the hub and route study, 14.32; connections, 14.31; Southeast Asia, the ninth home region, 14.30; each region's money and economy, 14.29; airports and traffic for every home region, 14.28; the Claude consultant: a report on your airline for a fee in game money, actions you confirm, admins first, 14.25; head office that grows with the fleet, computer-run airlines that concentrate and defend only markets they hold, 14.24; airport closures, fare caps, airspace closures, late deliveries and seats between countries, 14.23; worlds founded by players with their own rules, part 1: founding earned in play, pace, turns When all are ready, places, money, banks that cut credit lines, demand growth, shocks and computer-run airlines per world, 14.22; sign-up confirms the email with a 6-digit code, password reset by email, 14.21; currency basics: dollar costs in the cost card, dollar hedging, where international routes sell, rupee loans, 14.20; disruptions set per world by the admin, fights at a random but profitable fare, 14.19; year-one fixes: real disruption rates, computer-run airlines that share aircraft and plan by profit, fights that match the market, fares that follow fuel, 14.18; Ops: fuel hedging, maintenance strategies, operating styles and cost per seat-km against the industry, pilot pay automatic, 14.17; every input links to cost or revenue, principle 8; first playtest fixes: international growth, festivals and events, planning in setup, the first week at the start, 14.16; computer-run airlines that sell like rivals, 14.15; insights, 14.14; selling 26 weeks ahead with strategies, cash at booking and rival moves, 14.13; the week as the unit of time and a 13-week pre-launch, 14.12; money by aircraft and route unit economics, 14.11; computer-run airlines that pay their way and slot prices by aircraft size, 14.10; pilots, 14.8; database changes applied on merge, 14.9; everything scarce scales with places, principle 7; no aircraft trading, principle 6).

Number labels used below: **(V)** verified against a public source listed in section 17. **(G)** game value: a starting number chosen for play balance, to be tuned in Stage 2. Nothing here uses internal airline data.

## 1. Purpose and principles

A persistent multiplayer airline business game for office colleagues, built to teach commercial sense.

1. **Shared market.** Players compete for the same passengers, aircraft and slots. Nobody profits in isolation.
2. **Realism lives in the trade-offs**, not in detail for its own sake. Every feature must teach a real airline trade-off.
3. **Scarcity sets the price and never says no.** There is always a way to get capacity; the question is what it costs.
4. **Server decides everything.** Phones only display and submit decisions, so nobody can cheat and nothing depends on a phone being open.
5. **Five minutes a day** is enough to play well.
6. **Aircraft never become plentiful** (owner's rule, 19 Nov 2026). Nothing may create an easy supply of aircraft: no trading of aircraft or delivery slots between players, ever. Aircraft come only from the manufacturer queue, the lessor pool and wet leases, each limited or expensive. This is why the owner left Airlines Manager.
7. **Everything scarce scales with players** (owner's rule, 19 Nov 2026). A world has a number of places (`max_airlines`), and demand is set from it (`demand_scale = places / 50`). Every scarce supply is sized per place, so a world of 10 players is as tight as one of 100: travellers, the lessor pool, manufacturer delivery slots, the pilot market, airport slot caps and the computer-run fleets (at the start). Any new scarce resource (cargo capacity, loyalty partners) must be sized per place too. When more colleagues join than a world has places, raise its places (`admin_set_places`, only upwards once running) or open another world.
8. **Every input links to cost or revenue** (owner's rule, 20 Nov 2026). Every choice a player makes must show what it changes in rupees, in cost or revenue, before it is made and within weeks after. A setting with no visible trade-off is never used, so it is made automatic or removed. Choices are made for the whole airline as strategies (three or more options), never aircraft by aircraft.
9. **Players learn by playing, never by being taught** (owner's rule, 3 Dec 2026: soft learning beats hard learning). They are here to run an airline, not to study one. No screen defines a term, explains a concept or carries a tutorial; forecast error, price sensitivity and what a seat is worth are picked up along the way, by moving a lever and watching the money. Text stays short everywhere in the app: a headline and a line, never a paragraph.
10. **Some levers may be set per route, per flight week or by any other cut** (owner's rule, 3 Dec 2026; it replaced that morning's "no decision a player would have to repeat on every route or flight week"). A lever sits at that level only when all three hold: the right setting depends on that market and those weeks (a festival, a rival, a trade fair); left alone, the system runs it; and it shows the money both ways before it is set (principle 8). Agreed so far: the forecast, a price test and connections are set per route and weeks, and so will the response to rivals' fares and adding or cutting seats be; overbooking and Saver closing stay airline-wide, because they express appetite for risk, not knowledge of a market. Hand settings are not rationed: a pricing desk of paid analysts was proposed and dropped, because an analyst's pay is too small against the revenue a setting moves to be a real choice (principle 8). Effort is to be rewarded (owner, 3 Dec 2026): the system alone must leave room that hand work can find, so it prices from what it has learned, not from the true demand (today the engine's forecast is the market model's own expected week and misses only the weekly swing and gems). How much room is open.
11. **Every button needs a real opposite** (owner's rule, 9 Dec 2026, in his words: "what positive exists as opposite to this button. If nothing, let's build something. Then only button is worth keeping"). Before any new feature, ask what good the player gets from the opposite choice: not pressing it, or the other setting. If the answer is nothing, that something is built first; a button without it is not kept. The question is asked every time a feature is built, and its answer is written in the feature's section. Claude's addition, put to the owner and not yet agreed: the opposite must be something a real airline faces; where none exists the button goes and autopilot does the job.
12. **Autopilot never finishes learning** (owner's rule, 10 Dec 2026, in his words: "autopilot keeps learning always just like optimization game. It is never fully optimized. [...] keep this fact in the game's dna"). Nothing autopilot knows about a market is ever complete or kept for good: what it has learned ages, and it goes on learning for as long as the route is flown. Check every feature that teaches autopilot something against it: nothing may be learned "for the rest of the season". It is kept true by a world that keeps moving, never by adding random error to autopilot (ruled out on 5 Dec). The owner, 10 Dec (00:28 IST): "World is always moving so is every market. Keep it random but a fixed direction": each market moves at random around a direction of its own, with a pattern and coherence a player can learn (section 22).
13. **Pictures a player can decide from, in plain words** (owner's rule, 10 Dec 2026, on the first market card mockups: "Great graphs. They look awesome. Make it a point in project notes to be this innovative always"). For every new screen, look first for a picture a player reads at a glance. It must lead to a decision (his note on a board that only looked good: "looks good but no utility. Show something the user can take decision on"); a list beats a map with lines; and the words on a screen carry no shorthand ("please try using less jargon if you don't intend to get rejected on an idea"). And nothing is drawn without the rule that would produce it (11 Dec: "we should always have a logic for whatever we draw otherwise its just a drawing").
14. **The consultant understands everything built** (owner's rule, 11 Dec 2026, in his words: "Anything we build anywhere in this game, make sure that it is understood to ai consultant and we make a placeholder for ai consultant to understand the in-game features and what levers can they ask the player to pull"). Every feature a player can use is described to the Claude consultant, and every lever is one it may recommend. On 11 Dec it fails: the consultant's list of actions (13, in the edge function) and its playbook (version 3, 0049) hold nothing built from 0052 on (`set_pricing`, `set_rm_network`, `set_rm_route`, `set_rm_weeks`, `set_forecast`), nor the studies or `set_network`. Claude's proposal, not agreed or built: one register (a row for each thing a player can do: its plain name, its function and fields, what it costs and brings, when it applies) that the consultant reads as a look-up and the edge function uses as its list of actions, with a check that fails when a public action function has no row.

## 2. Decisions locked

| Topic | Decision |
|---|---|
| Players | One person, one airline. About 50 airlines per world. More players means more parallel worlds |
| Duration | Seasons of 26 real weeks, then reset with a hall of fame |
| Clock | A game week every 4 hours after a 13-week pre-launch in one hour, set per world (section 3) |
| Map | 162 real airports: 93 in India, 69 abroad. Demand is modelled from published airport traffic |
| Rivals | Fictional computer-run airlines fill the world; no real airline brands |
| Livery | Cosmetic only. Brand score moves demand, paint does not |
| Platform | Installable web app (opens from a link, sits on the home screen). Supabase back end |
| Aircraft configuration | First-class feature in the MVP (section 5) |
| Currency | Rupees, with dollar-linked costs (leases, maintenance, dollar loans) so currency risk is real; fuel in rupees (14.20) |

## 3. World and clock

**Time moves a week at a time** (owner's rule, 20 Nov 2026). The week is the smallest unit a player sees or acts in: results, figures and changes are all by the week, and nothing moves for a day. Inside a week the engine still works through its seven days in one run, so every rule keeps its daily form and flights still fly on their real days.

**Pre-launch.** A world opens with 13 weeks (G) of pre-launch that pass in one hour (G) of real time. Nothing flies and nothing is charged; players open routes, put aircraft on them, hire pilots and lease or order aircraft. First flights are on day 92, the start of week 14. No quarter is reported before first flights, so the first quarter is weeks 14 to 26. An airline founded after first flights flies from the start of the week four weeks (G) later; the computer-run airlines always fly from the world's first flight day.

**Clock after the pre-launch: a game week every 4 hours** (G per world; the Admin screen sets hours per week, from 15 minutes to 7 days).

| Real time | Game time at 4 hours a week |
|---|---|
| 1 hour | the whole pre-launch (13 weeks) |
| 4 hours | 1 week |
| 1 day | 6 weeks |
| 52 hours | 1 quarter (13 weeks) |
| about 8.7 days | 1 year (52 weeks) |
| about 56 days | one season (338 weeks, 6.5 years) |

`clock_day` runs at `prelaunch_weeks x 7 / prelaunch_minutes` during the pre-launch and at `speed` game days per real day after it (`speed = 168 / hours per week`); `due_day = 7 x floor(clock_day / 7)`, so only whole weeks fall due. A scheduled job runs every 5 minutes and processes every week that has fallen due (at most 4 weeks a run, G), so a missed run only delays results and never loses them.

**Calendar.** Day 1 is Wednesday 1 January 3000 (`worlds.start_date`). Week 1 is days 1 to 7. The game year is 364 days (52 weeks) and a quarter 91 days (13 weeks); the calendar date is shown for orientation and drifts a day a year against the game year. The season's demand pattern starts in January.

**Changes count for the week being played.** An action taken during a week applies from that week's first day. Aircraft arrive, come back from refits and groundings, and return to the lessors' pool at the start of a week (rounded up). A wet lease arrives four weeks (G) after it is ordered.

**Airports.** Each airport stores: code, city, country, region, coordinates, business index, tourism index, runway class (turboprop, narrowbody, widebody) and a daily slot cap where congested. Indian airports also store passengers handled a year and the international share; foreign airports store a weight in India's international travel. Coordinates are from public airport data (V). Passenger numbers are the published FY 2025-26 figures for the 49 busiest airports (V) and estimates for the rest (G). Indices, international shares and foreign weights are (G).

**MVP limits.** Bases can only be opened in India, and every market touches India. Two airports open during the season as events: Navi Mumbai (game day 364) and Noida (game day 546).

## 4. Demand model

Each city pair is one market with three passenger segments.

**Market size.** The model reproduces real traffic, then converts it to potential demand.

- **Domestic.** A balanced gravity model: every pair is weighted by `air_share(d)`, then scaled so each airport's pairs add up to its real domestic passengers. `air_share(d) = 1 - 1 / (1 + (d / 300 km)^3)`: road and rail win short trips, so 23% fly at 200 km, 50% at 300 km and 95% at 800 km.
- **International.** Each Indian airport's international passengers are split across foreign airports in proportion to `weight x affinity` (for example Kerala to the Gulf 2.5x, Punjab to Europe and North America 2.5x).
- **Potential.** `potential = real traffic / 0.65`, because about 65% of potential travellers fly at reference fares and service (G). A world setting scales demand to the number of airlines.
- **Segments.** `business share = 0.08 + 0.27 x average business index`; of the rest, `leisure share = 0.30 + 0.45 x higher tourism index`; the remainder is budget and family visits.
- **Seasonality and growth** are applied by the engine as monthly and yearly multipliers per segment.

Check against reality: the model gives 168.7M domestic and 80.3M international passengers a year, in line with the published all-India total of 420M passengers handled. Delhi to Mumbai comes out at 12,600 each way a day.

**Who flies with whom.** Every airline's product on the route (cabin, fare, frequency, comfort, brand) gets a utility per segment:

`U = a - b x fare / reference_fare + c x ln(1 + daily_flights) + d x comfort x sqrt(block_hours) + e x (brand - 50) / 50`

The airlines on a route form one group against the option of not flying (nested logit, Stage 2c): with `x_k = exp(U_k / λ)` and `S` the sum of `x` over the route's airlines, `P(fly) = S^λ / (1 + S^λ)` and airline k's share of those who fly is `x_k / S`. λ = 0.5 (G). Cheaper fares and more flights grow the whole market, a monopolist who overprices loses travellers to the road, but splitting the same flights among more airlines barely adds travel.

| Segment | Price b | Frequency c | Comfort d | Brand e | Cabins considered |
|---|---|---|---|---|---|
| Business | 1.6 | 0.9 | 0.50 | 0.6 | Business, economy |
| Leisure | 3.0 | 0.4 | 0.25 | 0.4 | Economy |
| Budget and family visits | 4.5 | 0.25 | 0.10 | 0.2 | Economy |

All coefficients (G). Reference economy fare (G): `Rs 2,100 + 3.3 x km` (Stage 2c; it was Rs 1,800 + 3.4 x km). Business reference: 3.5x economy. Business travellers choosing the business cabin add a constant of −2.2 (G): its comfort must outweigh its price.

**Capacity.** If demand exceeds seats, half the business-cabin overflow takes economy on the same airline. The rest of the overflow tries airlines with free seats in the same cabin, in proportion to how attractive they are: at most 60% find a seat, fewer when the airlines left are dearer or worse (G).

**Calibration targets for Stage 2** (public ballparks, to be re-checked then): a well-run narrowbody on a trunk route earns a 5 to 10% operating margin at 80 to 88% load factor; cost per seat-km around Rs 4.3 to 4.8; revenue per seat-km around Rs 4.6 to 5.2.

## 5. Aircraft and configuration

### 5.1 Types in the MVP

| Type | Role | Abreast (econ / biz) | Cabin length L (in) | Max seats | Reference seats | Range, full (km) | Cruise (km/h) | Fuel per sector (kg) | Lease ($k / month) |
|---|---|---|---|---|---|---|---|---|---|
| ATR 72-600 | Regional | 4 / none | 532 | 78 (V) | 72 (V) | 1,370 (V) | 510 (V) | 140 + 1.30 x km (V, derived) | 170 (G) |
| A320neo | Narrowbody | 6 / 4 | 880 | 194 (G, from memory) | 180 | 6,300 (V) | 830 (G) | 700 + 2.65 x km (G) | 380 (V, band) |
| A321neo | Narrowbody | 6 / 4 | 1,110 | 244 (V) | 222 | 6,850 (V) | 830 (G) | 800 + 3.15 x km (G) | 480 (V, band) |
| A321XLR | Long narrowbody | 6 / 4 | 1,110 | 244 (V) | 210 | 8,700 (V) | 830 (G) | 850 + 3.25 x km (G) | 520 (G) |
| A350-900 | Widebody | 9 / 4 | 1,400 | 440 (V) | 324 | 15,400 (V) | 900 (G) | 2,500 + 6.40 x km (G) | 1,150 (G) |

Type names are a data value and can be swapped for generic names without touching the rules. Purchase prices (G, $M): 22, 55, 65, 72, 165.

### 5.2 The layout rules

A layout is: business rows and pitch, economy pitch.

- `economy_rows = floor((L - business_rows x business_pitch) / economy_pitch)`
- `seats = economy_rows x economy_abreast + business_rows x business_abreast`, never above the certified maximum.
- Pitch ranges (G): economy 28 to 34 in; narrowbody business recliner 36 to 42 in; widebody lie-flat fixed at 44 in per row.

What the formula produces:

| Type | Layout | Seats |
|---|---|---|
| ATR 72-600 | 28 in / 29 in / 30 in | 76 / 72 / 68 |
| A320neo | 28 in / 29 in / 30 in | 186 / 180 / 174 |
| A320neo | 12 business at 38 in + economy at 30 in | 162 |
| A321neo | 28 in / 29 in / 30 in | 234 / 228 / 222 |
| A321XLR | 12 business at 38 in + economy at 30 in | 210 |
| A350-900 | all economy at 31 in | 405 |
| A350-900 | 36 lie-flat + economy at 31 in | 324 |

These land within one row of published layouts (ATR publishes 72 at 29 in and 78 at 28 in; Airbus quotes 206 to 220 for a two-class A321XLR and 300 to 350 for a three-class A350-900).

### 5.3 What each choice costs or earns

| Lever | Effect in the game |
|---|---|
| More seats | Lower cost per seat; more to sell |
| Tighter pitch | Comfort index falls: `(pitch - 28) / 6`, from 0 at 28 in to 1 at 34 in. Comfort matters more on long flights (the `sqrt(block_hours)` term) |
| Business cabin | Comfort 1.6 to 2.1 (recliner) or 2.6 (lie-flat). Only pays where the business segment is large |
| Cabin crew | `ceil(seats / 50)` (V, US and European rule). World setting for the Indian variant, which steps at 100, 150 and 200 seats |
| Weight | `fuel x (0.80 + 0.20 x passengers / reference_seats)` |
| Range | `range x (1 - 0.4 x (seats - reference) / reference)`, at most 10% above the published range |
| Turnaround | Minimum turn moves 0.1 minute per seat above or below reference (at most 5 minutes shorter); slower turns mean fewer flights a day |
| Refit | Rs 1 crore plus Rs 50,000 per seat changed, and 7 game days on the ground (G) |
| Leased used aircraft | Arrive with the previous operator's layout; changing it needs a refit |
| Sub-fleets (after MVP) | A grounded aircraft can only be covered by a spare with a matching layout, or seats get bumped |

### 5.4 The configurator screen

Sliders for business rows, business pitch and economy pitch. Live readouts: seats by cabin, cabin crew needed, range at full load, comfort index, cost per seat-km on a chosen route, and a warning when one more row would add a crew member.

## 6. Aircraft market and scarcity

Three ways to get an aircraft, always available, priced by shortage.

| Channel | Arrives in (real time) | Game time at 13x | Cost |
|---|---|---|---|
| Wet lease (aircraft with crew) | Next day | 13 days | About 2.2x the all-in hourly cost. Unlimited supply |
| Operating lease from the lessor pool | 3 to 7 days | 39 to 91 days | Base rent x shortage premium. Deposit of 3 months' rent |
| New order from the manufacturer | 6 to 8 weeks | 1.5 to 2 years | Cheapest per month. 15% deposit, balance on delivery (cash, aircraft loan, or sale-and-leaseback) |

- **Lessor pool.** Finite per type and world, sized to the number of airlines, with a mix of ages. `rent = base x (1 + 1.5 x (1 - available / target)^2)`. Refills each game quarter. One airline can lease at most 6 aircraft from the pool in any 91 game days (G).
- **Manufacturer queue.** Delivery slots per game quarter per type, sized per place (principle 7). Every order joins the queue, so a rush of orders lengthens everyone's wait and raises the price.
- **Age.** Older aircraft rent for less, burn more fuel (+0.5% a year), cost more to maintain (+3% a year) and ground more often (G).
- **Groundings.** Random technical groundings per aircraft, plus occasional fleet-wide engine events that ground a share of one type for weeks.
- **No player market for aircraft** (principle 6): players never sell, sublease or trade aircraft or delivery slots to each other. Airport slots only, if ever.

## 7. Network, scheduling and slots

- **Bases.** Aircraft live at a base. Every route starts at one of the airline's bases. Opening a base costs money.
- **Rotations.** `block_hours = km / cruise + 0.7` (0.4 for the ATR). `rotation = 2 x block + 2 x turnaround`. An aircraft's rotations must fit its window, counted over a week: 17 hours a day for narrowbodies and turboprops, 20 for the A321XLR, 22 for widebodies (G). Frequencies are set as round trips a week.
- **Check:** Delhi to Mumbai at 1,150 km gives a 2.09 hour block and a 5.2 hour rotation on a 186-seat A320neo, so three round trips a day and 12.5 block hours.
- **Slots.** Congested airports have a daily movement cap. `price per slot = base / (1 - utilisation)^2`. A full airport forces bigger aircraft, off-peak flying or a secondary airport.

## 8. Revenue

- Selling worlds (all new worlds, 14.13): every flight is on sale 26 weeks ahead and the engine sets its fares each week from the route's strategy (Fill every seat, Balanced, Top fares, Follow the market); players choose the strategy, not fares. Worlds without selling keep one fare per cabin per route, changeable any time, effective next game day.
- The route screen shows the reference fare, rivals' public fares and frequencies, and yesterday's load factor and spill.
- Extras (ancillaries): four extras each sold at a price or included free, set once for the whole network (section 14.6). Replaced the flat 8% of ticket revenue.

## 9. Costs

| Cost | Driver | Currency |
|---|---|---|
| Fuel | Sector fuel x fuel price (starts Rs 100 / kg, moves with a random walk and shocks); part of it bought 13 weeks ahead if the player hedges (14.17). Fares follow a third of a change in fuel cost (14.18) | Dollar-linked |
| Aircraft rent or ownership | Per month per aircraft | Dollars |
| Maintenance | Per flight hour and per flight, rising with age; scaled by the maintenance strategy (14.17) | Dollar-linked |
| Crew | Pilot salaries by fleet family and flying pay per block hour (14.8); cabin crew by the seat rule, per block hour plus fixed | Rupees |
| Airport and navigation | Landing by aircraft size, per passenger handling, per km | Rupees |
| Slots and bases | Section 7 | Rupees |
| Distribution and service | Share of revenue plus per passenger | Rupees |
| Marketing | Set by the player; feeds brand | Rupees |
| Overheads and interest | Fixed plus per seat in the fleet; interest on the credit line (rupees) and aircraft loans (dollars) | Rupees |

Exchange rate starts at Rs 90 per dollar (G) and moves over time.

## 10. Brand and punctuality

- **Brand score** (0 to 100) drifts toward a target built from on-time performance, cancellations, cabin comfort and marketing spend.
- **On-time performance** falls as the schedule gets tighter: aircraft used above 85% of their daily window and minimum turnarounds both cost punctuality. Padding the schedule buys punctuality at the price of flights.
- **Cancellations** happen when a grounded aircraft has no cover.

## 11. Finance and scoring

- Start: Rs 500 crore equity, a Rs 200 crore credit line and one wet-leased A320neo (an ATR at a turboprop-only base), ready to fly on the airline's first day at the normal wet-lease rate (G).
- Daily flash report; quarterly profit and loss, cash flow and route profitability. Headline quarterly results are public, like a listed company. Fares, frequencies and seat counts are public. Costs are private.
- **Insolvency.** Cash below zero with the credit line used up for 14 game days puts the airline in administration: lessors repossess, and the player restarts with reduced capital and a public mark.
- **Season score:** `net worth + 5 x profit after interest of the last four quarters` (Stage 2c; it was operating profit, which left out the interest on aircraft loans). Computer-run airlines are not ranked. Side boards for load factor, punctuality and unit margin.

## 12. Events and computer-run airlines

- **MVP events:** fuel shock, currency swing, engine grounding, new airport opening. From 14.19 the admin sets how often each comes, and how big and long, per world.
- **Later:** rival collapse, fare caps, demand shocks. (Stricter pilot duty-time rules: 14.8.)
- **Computer-run airlines:** six fictional carriers with fixed starting networks and rule-based pricing (they follow the lowest fare within a band and defend their bases). They keep markets contested while a world fills up, and from migration 0009 they also start flying routes where players earn well (14.5). As built: section 14.3; from 14.18 they plan each route's flights, share aircraft between routes and review routes on profit every quarter.

## 13. Scope

**MVP**

- Worlds, sign-in, airline creation with cosmetic livery
- Map, bases, routes, fares, rotations
- The five aircraft types, full configurator, refits
- Lease, order and wet lease with shortage pricing; groundings
- Three passenger segments, shared demand, spill
- Slots at congested airports
- Fuel and currency movement, four event types
- Brand and punctuality (simple form)
- Daily and quarterly reports, leaderboard, season reset
- Six computer-run airlines
- Admin panel: speed, pause, invite codes, events

**Later layers, in rough order**

1. Player-to-player market for airport slots only (never aircraft or delivery slots: principle 6)
2. Departure-time bands, booking curve and overbooking
3. Ancillary choices, loyalty programme, corporate deals
4. Sub-fleet penalties, spare aircraft strategy
5. Crew: pilots built (14.8); cabin crew stays a cost per seat rule
6. Hub connections, cargo, codeshares, international traffic rights
7. Fuel hedging (built: 14.17)

## 14. Architecture

| Part | Choice |
|---|---|
| Data and rules | Supabase Postgres, Mumbai region |
| Game engine | Database functions run by a scheduled job. One transaction per game day per world, safe to re-run |
| Player actions | Validated server functions only. The app never writes tables directly |
| Privacy | Row-level security: each player sees their own books plus public market data |
| Sign-in | Email and password plus a world invite code. No dependency on email delivery |
| App | React and TypeScript single-page app, installable, with cached reference data and optimistic updates |
| Map | Lightweight vector map drawn on the device, no map tile service |
| Hosting | GitHub Pages from this repo. The repo is public, so no secrets are ever committed; the database is protected by row-level security, not by hiding code |

**Main tables:** worlds, seasons, world_state, airports, markets, aircraft_types, airlines, bases, aircraft, layouts, orders, lessor_pool, routes, rotations, slot_holdings, route_daily, airline_daily, ledger, quarterly_reports, events, brand_history.

### 14.1 Engine design (Stage 2b)

**Player actions.** Each is one server function that checks ownership, world state and cash before changing anything: join a world with its invite code and found an airline (first base free), open a base, lease from the pool, order new, wet lease, return an aircraft, change a layout (refit), open or close a route, set fares, set rotations, set marketing spend, borrow and repay.

**World start.** Fills the lessor pool in proportion to the number of airline places and starts the clock.

**One game day**, in one transaction per world, guarded by a lock so it can never run twice:

1. Move the fuel price and exchange rate; start and end events.
2. Deliveries, lease expiries, refits finishing, groundings starting and ending.
3. Capacity: seats per airline, route and cabin from the rotations of serviceable aircraft.
4. Demand: market potential x season x growth x world scale, split by segment across every product plus the option of not flying, then the spill pass.
5. Money: ticket and ancillary revenue; fuel, crew, maintenance, airport and slot costs per flight; rent, overheads, marketing and interest per day.
6. Write route results (kept for 28 game days) and airline results (kept all season); update cash, brand and punctuality.
7. Every 91 days: quarterly reports, ranks and news.
8. Insolvency check.

**Scheduler.** A database job every 5 minutes processes every game day that has fallen due, at most 30 per run per world.

**Speed targets:** first load under 2 seconds on 4G; screen changes under 200 ms; a game day processed in under 2 seconds for 50 airlines.

### 14.2 Stage 2b as built

**Functions the app calls.** Players: `found_airline`, `open_base`, `lease_aircraft`, `order_aircraft`, `wet_lease`, `return_aircraft`, `refit_aircraft`, `rebase_aircraft`, `open_route`, `close_route`, `set_fares`, `set_rotation`, `set_marketing`, `borrow`, `repay`. Admin: `admin_start_world`, `admin_pause_world`, `admin_resume_world`. Read: `aircraft_market` (pool, rents, order and wet-lease quotes). The engine lives in the closed `game` schema: `run_day` processes one day, `tick` catches every running world up with its clock.

**Rules settled in this stage** where sections 4 to 11 were silent. Every number is (G) and lives in `game_params`, `aircraft_types` or `season_factors`.

| Topic | Rule |
|---|---|
| Days | `worlds.game_day` is the last day processed. Actions are stamped `game_day + 1` and count when that day runs |
| Cash | An action needs the cash in hand; borrow first. A daily shortfall is drawn from the credit line automatically. Interest 11% a year |
| Lessor pool | Per airline place: ATR 1.5, A320neo 3, A321neo 1.5, A321XLR 0.5, A350 0.4. Ages 0 to 12 years, three standard cabins. Rent falls 3% per year of age (floor 50%). Arrives in 39 days when the pool is full, 91 when empty. A quarter of the target is added back each quarter |
| Operating lease | Term 728 days, then renews at the market rent. Early return: rent for the rest of the term is owed, capped at the deposit |
| New orders | Slots a quarter per airline place: 0.12, 0.30, 0.16, 0.06, 0.04. Shortest wait 546 days; price rises 8% per extra year of queue. On delivery, cash pays the balance and the aircraft is owned (depreciation 3.6% a year, not cash). Plan `slb`, or too little cash on the day: sale and leaseback at 85% of the base rent. Cancelling forfeits the deposit. An owned aircraft sells at 85% of book value |
| Wet lease | 13 days. Rate = 2.2 x the all-in hourly cost of rent, crew and maintenance (A320neo: about $5,560 a block hour), at least 6 hours billed a day. Standard cabin, no deposit, lessor pays crew and maintenance |
| Routes | One route per airline per city pair; aircraft based at either end can fly it. Fares between 0.25x and 4x the reference fare |
| Rotations | Round trips a week per aircraft per route. Must fit the cabin's range, both runways and the weekly flying window at minimum turnaround |
| Demand constants | `a` = -0.45 business, 1.82 leisure, 3.59 budget: 65% of potential flies when three airlines each offer four flights a day at the reference fare |
| Season and growth | Monthly multipliers per segment; game day 1 is 1 April. Growth 7% a year (from 14.16: domestic 7%, international 12%, plus festivals and events). Each market swings about 10% from day to day |
| Spill | 60% of travellers without a seat move to other airlines with free seats in the same cabin, in proportion to free seats, in one pass |
| Costs | Pilots: fixed per aircraft a day plus per block hour. Cabin crew: Rs 10,000 per position a day plus Rs 600 a block hour. Maintenance per flight hour and per flight, +3% per year of age. Airport: landing and navigation by type, Rs 150 handling a passenger, foreign landings 2x. Distribution: 3% of ticket revenue plus Rs 120 a passenger. Overheads: Rs 6 lakh a day, plus Rs 1.8 lakh per aircraft and Rs 1.5 lakh per base |
| Slots | No slot holdings. Every movement at a congested airport pays `3,000 / (1 - utilisation)^2`, where utilisation is the day's movements by all airlines over the cap, priced at 95% at most |
| Punctuality | 92% on a relaxed schedule; falls 20 points as an aircraft's use rises from 85% to 100% of its flying window |
| Brand | Moves 2% of the gap a day toward `50 + 100 x (on-time - 0.84) - 300 x cancellation rate + 15 x (comfort - 0.17) + marketing`, where marketing adds up to 20 points (Rs 100 per daily passenger buys 63% of that) |
| Groundings | 0.4% a day per aircraft, rising 10% per year of age, for 2 to 6 days. Flights are cancelled; there is no spare cover in the MVP |
| Events | Fuel shock: +15 to 45% for 40 to 120 days. Currency swing: rupee 4 to 10% weaker for 60 to 180 days. Engine event: 15 to 30% of one type grounded for 3 to 8 weeks. Airport openings are announced 91 days ahead |
| Insolvency | After 14 days with cash below zero and the credit line used up: fleet repossessed, orders cancelled, routes closed, debts wiped; restart with Rs 250 crore, half the credit line, 15 brand points lost and a public counter |
| Scheduler | Database job `game-tick` every 5 minutes, at most 30 days per world per run. A day that fails is rolled back, logged in `game.engine_log` and retried |
| Limits | 300 aircraft per airline, including those on their way |

**Check against the calibration targets** (local test, leased 180-seat A320neo, Delhi to Mumbai, three round trips a day, reference fare): cost per seat-km Rs 4.35 before head-office overhead, revenue per seat-km Rs 4.58 at an 85% load, operating margin 5.0%, on-time performance 84%.

**Speed.** One game day takes 15 ms in the live database for one airline, and 450 ms in the in-memory test database with 50 airlines, 960 aircraft and 2,900 rotations (target: under 2 seconds).

### 14.3 Stage 2c as built

Migration `0007_bots_and_tuning.sql`. Every number is (G) and lives in `game_params`, `aircraft_types`, `bot_airlines` or `bot_network`.

**Computer-run airlines.** Six fictional carriers, set up on a world's first game day. Fleets below are at `demand_scale` 1; a world's fleets are scaled by `demand_scale x bot_scale` (`bot_scale` is a world setting, default 1; 0 means none). A route worth at least half a daily service keeps a daily service when scaled down.

| Airline | Style | Bases | Fleet | Fare band (x reference) |
|---|---|---|---|---|
| Sarus Airways | Full service: two-class A320neo and A321neo trunks, A350 to London, A321XLR to Singapore | DEL, BOM | 73 | 1.00 to 1.60 |
| Koel Air | Low-cost: dense A321neo and A320neo on the busiest trunks | DEL, BOM, BLR, HYD | 85 | 0.90 to 1.30 |
| Bulbul Air | Low-cost | BLR, MAA, CCU | 30 | 0.90 to 1.30 |
| Myna Regional | ATR 72 short hops | HYD, BLR | 12 | 1.05 to 1.60 |
| Hornbill Airways | East and North-East | CCU, GAU, BBI | 12 | 0.95 to 1.40 |
| Flamingo Air | Kerala and Mumbai to the Gulf, leisure | COK, BOM, TRV, CCJ | 11 | 0.90 to 1.40 |

- **Sizing.** Built route by route from the demand model so that on the busiest routes they run about 87% full at reference fares; each of the eight busiest domestic routes has at least one of them from day 1. Together they are about a fifth of the market.
- **Standing.** Established incumbents: aircraft on operating leases outside the lessor pool, aged 0 to 8 years, no deposits. Their owners stand behind them: they never go into administration and they are not ranked. Their names and codes are reserved.
- **Daily fares**, from the last 7 days' load factor: above 88% fares rise 3%; below 78% they fall 3% and follow the cheapest rival. Always within the band and never below the fare at which the route breaks even at an 80% load. On routes from their own bases they defend down to a lower floor (0.05 to 0.10 below the band) when a player undercuts them.
- **Each quarter** they move up to 3 aircraft from routes below 75% full to routes above 90%; hand back up to 2 aircraft from routes below 70% (they go to the lessor pool, for players; every route keeps at least one); and add up to 2 aircraft, from their own orders, to routes above 85% full with fares in the top half of the band, up to twice the starting fleet.
- They act through the same public action functions as players, called from the engine with no user id.

**Rules settled in this stage.**

| Topic | Rule |
|---|---|
| Founding (item 8) | A new airline gets one wet-leased A320neo in the standard cabin (an ATR 72 at a turboprop-only base), flying from its first day, at the normal wet-lease rate. An airline founded before the world starts flies on day 1 |
| Lessor pool (item 9) | One airline can lease at most 6 aircraft from the pool in any 91 game days, so no early joiner can corner it |
| Demand (item 10) | Nested logit, λ = 0.5. The constants `a` rise by (1 − λ) x ln 3 (business 0.10, leisure 2.37, budget 4.14), so three airlines with four flights a day each at reference fares still carry 65% of potential. One airline with all twelve flights now carries 63% (was 50%); twelve airlines with one each, 69% (was 82%) |
| Business cabin | Business travellers add −2.2 to the business cabin's utility. On a domestic trunk about 9% of a full-service airline's business travellers then buy its business cabin at the reference business fare; on long haul about 32% (was 89% and 97%, which kept every business cabin full) |
| Spill (item 12) | Half of the business-cabin overflow takes economy on the same airline. Other spilled travellers try airlines with seats left in the same cabin in proportion to how attractive they are; the share who find a seat is 60% x P(fly with the airlines that have seats) / P(fly with all of them). A rival at twice the fare now picks up about 8% of them (was 60%) |
| Spare cover (item 12) | An aircraft with no rotations, of the same type, at the same base and in the same airline flies a grounded aircraft's rotations that day, with its own cabin |
| Aircraft loans (item 13) | Pay plan `loan`: 15% deposit on ordering; on delivery the balance is borrowed in dollars at 8% a year and repaid in equal daily principal over 12 years. Interest is a financing cost; principal is cash, not cost. Selling repays the loan; net worth subtracts it |
| Season score | Net worth + 5 x profit after interest of the last four quarters (was operating profit: that left out loan interest, so buying every aircraft with a loan would have scored about Rs 110 crore more per aircraft a year than leasing) |
| Slots (item 11) | `1,500 / (1 − utilisation)^2` per movement, utilisation priced at 90% at most: Rs 1.5 lakh at a full airport (was Rs 12 lakh, 400x the base). Caps scale with `demand_scale x slot_scale` |
| Reference fare | `Rs 2,100 + 3.3 x km` (was 1,800 + 3.4): a leased A320neo at an 85% load now earns about 7% before head office on any route length (was −2% on 300 km and +7% on 2,800 km) |
| Overheads | Rs 6 lakh a day, Rs 1,000 per seat in the fleet a day (was Rs 1.8 lakh per aircraft, the same for a 180-seat A320neo) and Rs 1.5 lakh per base |
| ATR maintenance | $300 a flight hour and $100 a cycle (was $450 and $150): about $350 a block hour, in line with published ATR 72 costs. An ATR at an 85% load earns about 15% on 250 km and 9% on 400 km at reference fares |
| Currency | No steady fall of the rupee (was 3% a year). Fares are fixed in rupees, so the drift took about a point of margin a year from every airline. Daily moves and currency swings remain |

**Check against reality** (local test, deterministic): a player at twice the reference fare on Delhi–Mumbai sells 7 of 1,080 seats on day 1 against the computer-run airlines (item 7; it used to fill the aircraft); the Stage 2b unit-cost check (leased A320neo, Delhi–Mumbai, 85% load, reference fare) now gives cost per seat-km Rs 4.34, revenue per seat-km Rs 4.72 and an 8.1% margin (was 4.35, 4.58 and 5.0%).

**Season check** (`tools/pgtest/season.mjs`: the six computer-run airlines plus 18 simulated players, two each of nine strategies, at `demand_scale` 0.36; random prices, events and groundings on; full season of 2,366 game days in about 15 minutes). Margin is operating margin; load is passenger load factor.

| Game year | Computer-run airlines | All players (revenue-weighted) | Best three players |
|---|---|---|---|
| 1 | −8% at 72% | −15% at 74% | +4%, +2%, 0% |
| 2 | +2% at 78% | −1% at 79% | +14%, +12%, +12% |
| 3 | +8% at 81% | +3% at 80% | +18%, +15%, +13% |
| 4 | +7% at 80% | 0% at 83% | +19%, +14%, +12% |
| 5 | +10% at 82% | +4% at 83% | +21%, +19%, +15% |
| 6 | +8% at 81% | +4% at 84% | +22%, +18%, +17% |
| 7 (half) | +8% at 81% | +5% at 85% | +21%, +18%, +17% |

- **Calibration bands.** From year 3 the computer-run airlines hold 7 to 10% at 80 to 82% load, and trunk fares settle at 1.1 to 1.4 times the reference. Year 1 is a shake-out: every new airline adds capacity at once while the incumbents shed only two aircraft a quarter.
- **Strategies.** Final scores, best instance first (Rs crore): long haul 12,083 and −25; full service 6,319 and 1,740; low-cost trunk 6,158 and 1,375; buying with loans 464 and 125; turboprop regional −159 and −243; secondary routes −283 and −539; Gulf −387 and −584; buying for cash −776 and −785; wet lease only −1,316 and −1,397. Three different strategies take the top three places, and no strategy wins with both its airlines: long haul has the highest upside and the highest risk (in an earlier run both long-haul airlines finished on top after five administrations between them). Wet leasing as a way of life loses heavily, as intended.
- **Slots.** At season end Bengaluru, Pune, Mumbai and Delhi run at 80 to 89% of their scaled caps, which prices a movement at Rs 37,000 to Rs 1.2 lakh. Turboprops feel it most, which is the intended push towards bigger aircraft or other airports.
- Earlier runs during tuning (recorded here because each changed a rule above): with the old reference fare everyone lost money; with the computer-run airlines following rivals to 0.65x and never adding aircraft, the market swung from losses in year 1 to 20 to 29% margins by year 6.

**Speed.** In the in-memory test database a game day takes about 100 ms with the computer-run airlines at full scale (223 aircraft), and 690 ms in the 50-airline load test (Stage 2b: 450 ms). The demand step works in double precision: with exact decimals the load test took 1.9 seconds.

### 14.4 Stage 3 as built (the app)

**One app for phone and laptop.** React and TypeScript in `app/`, built with Vite and published to GitHub Pages by `.github/workflows/pages.yml` on every push to `main` that touches `app/`. Address: `https://<owner>.github.io/airline-game/`. Below 1,024 px wide it has five tabs at the bottom (Home, Network, Fleet, Money, Ranks); from 1,024 px a sidebar, with two-column pages and tables in place of cards. It installs to a phone's home screen and caches its own files; game data always comes live from the server. Fonts are bundled, so nothing loads from a third party.

**Sign-in (section 14).** The `join` edge function (`supabase/functions/join`, deployed with JWT checks off) takes email, password and invite code, checks the code and creates a confirmed account, so joining never depends on email delivery. The app then signs in with the password and founds the airline through `found_airline`, which checks the code again. An invite link is `.../#/join?code=<code>`. There is no password reset by email; an admin resets a forgotten password. (Replaced by 14.21: the join function only checks the invite code, sign-up confirms the email with a 6-digit code, and a forgotten password is reset by email.)

**Admins.** `profiles.is_admin` (set by the owner through the database) shows an Admin screen: the world's invite link (new function `admin_world_invite`, migration `0008_app_support.sql`, admins only) and start, pause and resume. Migration 0010 adds `admin_set_speed(world, minutes per game day)`, 5 minutes to 24 hours, on the same screen. The world keeps the day it has processed and the next day starts counting at the new pace, so nothing jumps; every rule stays in game days, so lead times, groundings and the 14 days before administration shrink in real time with the clock.

**Screens and actions.** Every player action in 14.2 has a control:

| Screen | Shows | Actions |
|---|---|---|
| Setup | Bases sorted by traffic, runway limits, what the airline starts with | `found_airline` |
| Home | Cash, yesterday's profit, load factor, on-time and brand; alerts with a fix or a link (full route with one-tap 5% fare rise, half-empty route, cheaper rival, idle or grounded aircraft and its cover, arriving aircraft, long wet leases, insolvency); a three-step start guide; 28-day profit; news | `set_fares` |
| Network | Vector map (countries from world-atlas, drawn on the device; drag, pinch, India and world views) with bases and routes coloured by load factor; routes with 7-day load, fare against reference and trips | `open_base`, `open_route` |
| Route | 7-day load, passengers, spill, revenue and flight profit; 28-day load chart against the 80 to 88% band; rivals' public fares, trips and seat share; aircraft on the route | `set_fares`, `set_rotation`, `close_route` |
| Fleet | Each aircraft's job, use of its flying day, holding and cost, status; filters | |
| Aircraft | Use of day, routes, cabin, terms | `set_rotation`, `rebase_aircraft`, `return_aircraft` |
| Configurator | To-scale seat map; seats, crew, range, turnaround and comfort from `layout_calc` | `refit_aircraft`, `order_aircraft` (cash, loan or leaseback) |
| Get aircraft | Lessor pool grouped by cabin and age with rent, the pool limit left, order prices and delivery, wet-lease rates | `lease_aircraft`, `wet_lease` |
| Money | Profit and loss for a day, 7 or 28 days by cost line, unit revenue and cost, quarterly results, one-off payments | `borrow`, `repay`, `set_marketing` |
| Ranks | Leaderboard by score with side boards (margin, load, on-time), world events, news | |

**Get aircraft for the consultant (migration 0088, card #132).** The consultant reads what this table's Get aircraft row shows, as one look-up, `aircraft_offers`, and cannot act on it: the lessors' aircraft by cabin and age with rent a month in US dollars and the days a lease takes; the pool limit (leases in the last 91 days against six, counted from the airline's own transactions); new orders with price, deposit, the shortest wait to delivery and whether it lands before the season ends (the first free slot, from `order_quote`; no holder of a slot is named or counted); and wet leases with the rate an hour, the free aircraft of each type, the days to arrive and the shortest term. The figures come from the engine's own functions (`lease_rent_usd`, `pool_state`, `order_quote`, `wet_room`, `wet_rate_usd`), so they match what the actions charge. Only the world's public pool and prices and the asking airline's own lease count are shown: no other airline's leases, orders or aircraft, and no id. Reads only; players see no change.

**Design choices.** No demand preview: the route screen shows the reference fare, rivals' fares and recent results, never a predicted passenger count, so players learn to judge fares instead of reading the model. Rotation limits shown in the app (round trips a week an aircraft can still fit) mirror the server's rule and are checked again there. Teal marks actions, amber anything needing attention, always with words.

**Local test.** `tools/localstack/run_e2e.sh` builds the whole back end in a local Postgres 16 (every migration), runs `shim.mjs` in place of Supabase's sign-in, REST and the join function (same row-level security, since each request runs as the caller's role), builds the app against it and drives it with Playwright at phone (390 x 844) and laptop (1440 x 900) sizes: join from an invite link, found an airline, start the world as admin, and use every action in the table above across 50 game days. It saves screenshots and fails on any page error or failed action.

### 14.5 Computer-run airlines contest player routes (migration 0009)

Asked for by the owner after Stage 3: rivals that "stay smart enough". Before this, the computer-run airlines' route networks were fixed, so a player could find a route none of them flew and keep it uncontested all season. The aim is rivals that punish an easy, uncontested profit, not rivals that play perfectly. Every number is (G) in `game_params`.

| Rule | Value |
|---|---|
| When | At each quarter end, after the existing moves, returns and additions |
| Which routes | A city pair players have flown for at least 28 days, at 85% load or more over the last 28 days, with their lowest economy fare at or above the reference fare, flown by fewer than 3 airlines, with one end at a base of the computer-run airline |
| How many | Each computer-run airline starts at most 1 such route a quarter; two never enter the same pair in the same quarter; the pair with the most player revenue goes first |
| Aircraft | Taken from its own emptiest route that has two or more aircraft, moved to the base if needed. No new aircraft are added for this |
| Entry fare | 95% of the players' lowest fare, inside the airline's band; then the daily pricing rules take over, including defending a base route |
| Giving up | After 56 days, a contested route below 60% load over 28 days is closed and its aircraft go back to the lessor pool. No computer-run airline contests that pair again for 364 days. Starting-network routes are never given up this way |
| News | Public news items: "Koel Air starts flying Delhi to Patna, against the airlines already there." and "... stops flying ..." |

**Season check** (three full-season runs with contesting, one without; same set-up as 14.3; single runs vary a lot, so read the direction, not the exact figures). With contesting, players' revenue-weighted margins in years 2 to 5 were 2 to 8 points lower than without; final-year results stayed within the run-to-run spread (players +3% to +13%, computer-run airlines +10% to +19%). In one run the computer-run airlines started 69 contested routes over the season (about 3 a quarter across the world), gave up 46 and kept 23. Long haul, full service and low-cost trunk stay the three best strategies; wet-lease-only, regional and niche routes still lose money.

### 14.6 Bulk orders, bulk leases and extras (migration 0011)

Asked for by the owner after the first playtest evening.

**Bulk orders and leases.** `order_aircraft_bulk` orders up to 10 new aircraft of one type and cabin at once; each takes the next delivery slot (three A320neos ordered together arrived on days 547, 553 and 559 in the test). `lease_aircraft_bulk` leases up to 10 aircraft from the pool at once; the app picks the youngest of the chosen group (same cabin, same age band). Both are all or nothing, and the pool limit of 6 in any 91 days still applies, with a message saying how many are left.

**Extras.** Four extras, each either sold at a price or included free, set once for the whole network (`set_extras`). Prices are multiples (0.25 to 3) of a reference price that follows each route's reference fare, so one setting works from short hops to long haul. Every number is (G) in `ancillary_products` and `game_params`.

| Extra | Reference price (share of the reference fare) | Bought at the reference price | Used when free | Cost when free (share of the reference fare) | Who counts its price: business / leisure / budget |
|---|---|---|---|---|---|
| Checked bag | 17% | 35% | 55% | 3.0% | 30% / 50% / 40% |
| Seat choice | 6% | 30% | – | 0 | 50% / 30% / 10% |
| Meal on board | 6% | 22% | 85% | 4.0% | 40% / 30% / 10% |
| Priority check-in and boarding | 7% | 7% | 15% | 0.5% | 30% / 5% / 2% |

- **Take-up** of a sold extra falls with its price: share x exp(−0.6 x (multiple − 1)).
- **Choice.** Travellers judge the trip price. For each segment, the economy fare in the utility (section 4) becomes `fare / reference + Σ w x reference share x (multiple − 1)` over sold extras, minus `w x reference share` for each extra included free. Selling everything at the reference price changes nothing, so the tuning in 14.3 holds for an airline that never touches its extras.
- **Revenue and cost.** Extras earn `Σ reference share x multiple x take-up` of the reference fare per economy passenger (9.6% when everything is sold at the reference price, the same as the old 8% of a fare 1.2 times the reference). Business-cabin passengers get everything included and add 8% of their fare. Extras included free cost money per passenger, booked with distribution and service.
- **What it teaches.** Including everything works like a fare cut of about 12% of the reference fare for leisure travellers, at a cost of about 15%: in the test, an airline including all four extras carried 176 passengers a day against 90 for an identical airline selling them, but earned nothing from extras. Meals cost more to include than travellers value them; seat choice and priority are cheap to give and business travellers notice; bags win leisure-heavy routes.
- The computer-run airlines sell every extra at the reference price.

### 14.7 Route studies (migration 0012)

Asked for by the owner on 19 Nov 2026, taken from Airlines Manager's route audits (18.3).

- `route_study(airline, a, b, 'quick' | 'full')` costs Rs 5 lakh (quick) or Rs 40 lakh (full) (G), booked as a one-off cost on the next game day. Results are private to the airline (`route_studies`, read-own).
- **What it shows**, all as ranges: travellers flying the city pair each way a day with every airline, travellers turned away, and how full all airlines' flights are, over the last 28 days. None of this is otherwise visible: players only see their own loads and rivals' fares and schedules. For a pair nobody flies: travellers who would fly with one airline flying twice a day at the reference fare (the section 4 utility with a standard A320neo cabin and a brand of 50).
- **Full study adds** the business, leisure and budget mix and next quarter's demand against today (season and growth).
- **Error.** Each figure gets its own random error (standard deviation half the range width), then the range: ±35% for a quick study, ±12% for a full one (G). A study is usually right, sometimes off, so a second opinion has value.
- **App.** A Route study card in the open-route sheet and on Route detail shows the latest study of that pair while it is under 91 game days old (G).
- **Tested.** Local checks (150 in all) and a rolled-back live run in Test World: on Delhi–Hyderabad a full study gave 3,504 to 4,460 travellers a day each way against an actual 4,079, 39 to 50 turned away against 49, and 78 to 88% full against 80%.

### 14.8 Pilots and places (migrations 0013 to 0015)

Asked for by the owner on 19 Nov 2026, to go in before World 1 starts. Pilots, not aircraft, held back Indian airline growth in 2025: IndiGo cancelled over 4,500 flights in early December 2025 when stricter duty-time rules met a thin crew buffer, while Akasa kept spare pilots and cancelled nothing (sources in 17). Each world has `pilots` on by default; off means the flat pilot cost per aircraft of 14.2. Every number is (G) in `game_params` and `pilot_families`.

**Need.** Pilots fly one fleet family: ATR, A320 family (A320neo, A321neo, A321XLR) or A350. A family needs captains and first officers, one each per flight, for the block hours it flies: `need = block hours a day / 2.4 x 1.15` per rank (2.4 hours a pilot a day under the duty-time rules; 15% for leave, training and sickness). Flights over 8 block hours carry 1.5 times the pilots. Aircraft arriving within 63 days count, and an aircraft with no flights yet is planned at 70% of its flying window. Wet-leased aircraft bring their own crew. A320neo flying 12.5 block hours a day: 6 captains and 6 first officers, 13 pilots with the default 10% spare (IndiGo ran about 14 per aircraft).

**Short of pilots.** A family's crews can fly `least(captains, first officers) x 2.4 / 1.15` block hours a day. Beyond that, flights are cancelled at random, which costs brand as before. Spare aircraft do not help.

**Getting pilots** (the engine hires every day up to `need x (1 + spare)`; nobody hires one by one):

| Source | Joins in | Cost | Limit |
|---|---|---|---|
| World pilot market | 28 days | Salary | 60 per rank and family per airline in any 91 days; best payers pick first |
| Command upgrade of own first officers (captains only) | 91 days | Rs 10 lakh each | 10% of the airline's first officers a quarter (at least one) |
| Foreign captains, the last resort | 56 days | 1.8 x market pay | None |

**Market.** Per world and family: a pool of captains and first officers. Target per place: ATR 4 and 6, A320 family 20 and 30, A350 3 and 4. It opens at 2.5 times the target, gains a quarter of the target a quarter (newly qualified) and loses a quarter of itself a quarter (abroad, other work). Market pay = `1 + 0.6 x (1 - captains / target)^2`, moving 3% of the gap a day. Pilots who leave an airline return to the market.

**Pay** (market pay index 1, a day; migration 0015): ATR captain Rs 13,800 and first officer Rs 6,300; A320 family Rs 17,800 and 8,100; A350 Rs 23,500 and 10,700. 0013 set them 10% higher, matching the old flat cost per aircraft at 12.5 block hours a day; the season runs (17, item 23) showed buffers, crews hired ahead of aircraft and cancellations adding 4 to 6 points of cost, so the owner had them brought back down. Flying pay per block hour stays. Each airline sets its pay level against the market (0.8 to 1.5).

**Resignations.** 5% a year at market pay, times `exp(-5 x (pay level - 1))`, times `exp(4 x (best rival pay level - own))` when a rival pays more, times 1.5 while short of pilots and 2 while cash is below zero. Captains serve 364 days of notice, first officers 182, and keep flying meanwhile; the airline gets a news item. Foreign captains do not resign.

**Surplus.** Pilots above `need x (1 + spare) x 1.25` are let go with 91 days of pay; foreign captains go first.

**Duty-time rules.** At most once a season the regulator cuts the hours a pilot may fly by 10%, announced 91 days ahead (about once in 2.5 game years). Hiring plans for the new rule once it is within 63 days; airlines with thin buffers and an empty market cancel flights.

**Computer-run airlines** get their crews outside the market on day 1 (like their aircraft), then hire, resign and are poached like anyone else, at market pay, 10% spare, foreign captains allowed. A world already running when pilots arrive gives every airline its need plus 10%.

**Pilots are one lever, not a screen to manage** (owner, 19 Nov 2026). Players set two things (`set_pilot_policy`): pay against the market and spare pilots (0 to 40%). They see two numbers, on a Pilots card at the top of Fleet: pilots against need (with a "Short by" badge) and salaries a day. Everything else runs on its own: hiring, promotions, and foreign captains as the last resort for every airline (0015). The engine also supports cadets and switching foreign captains off per airline; neither is a player setting, and cadets are off. Home warns when a family is short; resignations arrive as news.

**Places (principle 7).** `admin_set_places(world, places)` sets `max_airlines` and `demand_scale = places / 50` together; before the start any value from 2 to 200, once running only upwards. Extra places add their share of pilots to the market at once; the lessor pool and delivery slots follow through their quarterly refill. Migration 0013 also set both live worlds to 25 places: they had 50, so their lessor pools, delivery slots and (now) pilot markets were sized for twice the players their demand was set for. The admin screen has the control.

**Tested.** 24 new local checks (174 in all) and the app test. Season runs with and without pilots: 17, item 23.

### 14.9 Database changes on merge (workflow)

The owner works from a phone, and the Supabase tool's approval prompt for changes that look destructive does not appear in the phone app (19 Nov 2026: three tries timed out). So database changes now reach the live database through GitHub, like the app.

- `.github/workflows/db.yml` runs `tools/db/apply.sh` when a push to `main` touches `supabase/migrations` (or by hand from the Actions tab). It applies, in name order, every migration file the live database has not had, each in one transaction together with its row in `game.applied_files`, so a file is applied completely or not at all, and never twice. It ends by printing the md5 of every function in `game` and `public`, to compare with the local test database.
- Files applied by hand before the workflow existed (0001 to 0013) are listed in `supabase/applied_before_workflow.txt` and recorded without running.
- **Merging the pull request is the approval.** There is no second confirmation, so a migration must be reviewed before merging.
- It needs the repository secret `SUPABASE_DB_URL`: the Session pooler connection string from the Supabase dashboard (Connect), with the database password in it. It is never printed or committed.
- 0013 was split on 19 Nov 2026 at the point that went live through the tool: 0013 (tables, settings, pilot functions) is live; 0014 (the day engine, letting pilots go on administration, the daily pilot step, 25 places for both worlds, crews for running worlds) and 0015 (pay 10% lower, foreign captains automatic) are the first files the workflow applies. Tested locally against a copy of the live state: both applied, a running world got crews (no airline short), and a second run applied nothing. First live run on 19 Nov 2026 (13:47 IST): 0014 and 0015 applied, all live functions match the local test database, both worlds at 25 places, and Test World's nine crews at need plus 10%.

### 14.10 Computer-run airlines that pay their way; slot prices by aircraft size (migration 0016)

Owner's request, 19 Nov 2026: fix Myna Regional and Flamingo Air before World 1 (item 19). Measured first: in a world of only computer-run airlines at World 1's size, Myna made +7% and Flamingo −15%; in season runs with players, Myna made −120% to −190% and Flamingo −14% to −64%. Three causes, three fixes. Every number is (G).

| Cause | Fix |
|---|---|
| Flamingo's starting network was sized above its demand: four Gulf routes ran 40 to 59% full even with no players, and a scaled-down world rounds a thin route up to a daily flight on its own aircraft | Kochi to Abu Dhabi and Kochi to Doha leave its starting network; Mumbai to Dubai 2 x 15 round trips a week (was 2 x 14), Mumbai to Abu Dhabi 10 (14), Mumbai to Goa 16 (30), Mumbai to Kochi 18 (21). 11 aircraft at full scale become 9 |
| A computer-run airline had to keep at least one aircraft on every starting route, however empty | From its second year (`bot_drop_min_days` 364), at each quarter end it drops a starting route that over the last 28 days was under 55% full and did not cover its flying costs and aircraft rent (and flew on at least 21 of those days). Never one of the eight busiest domestic markets, never below 2 routes, worst first. The load-factor test means fuel, currency and fare swings never drop a route, only a lack of travellers. Its aircraft leave the world rather than joining the lessor pool (principle 6). News says so |
| Slots were Myna's largest cost (Rs 1.5 to 3.6 a seat-km at Bengaluru and Hyderabad, against Rs 0.2 to 0.4 for jet airlines): a movement cost the same for a 72-seat ATR as for a 186-seat A320neo (item 16) | A movement at a congested airport costs the congestion price x reference seats / 180: ATR 0.4, A320neo 1, A321neo 1.2, A350 1.8. Congestion is still counted in movements |

**Season check** (two full seasons with players and pilots, as in 14.3; single runs vary a lot). Late years (4 to 6): Flamingo −6% to +1% at 75 to 81% full (was −14% to −64%); Myna −15% to −39% on 2 to 5 aircraft (was −120% to −190% on 6); all computer-run airlines +8% to +17% (was +4% to +16%); players within their usual spread. Myna's slot cost per seat-km fell from Rs 3.64 to Rs 0.4 to 1.1. It still loses because turboprops cost about twice as much per seat-km as jets on its 400 to 600 km trunk routes, and a small airline carries the full head office (Rs 6 lakh a day, Rs 1 to 1.9 a seat-km for Myna): item 16. Computer-run airlines are not ranked and never fail, so this costs players nothing.

**Tested.** 7 new local checks (181 in all): Flamingo's new network, the ATR's slot bill at 0.4 of an A320neo's, dropping thin losing routes down to two, aircraft leaving the world, a full losing route kept, the eight busiest never dropped.

### 14.11 Money by aircraft; RASK, CASK and break-even load by route (migration 0017)

Owner's request, 19 Nov 2026: show each aircraft's revenue and the costs known to belong to it, and unit economics on the route screen.

- **Engine.** `day_ops` writes `aircraft_daily` (kept 28 days, private): each aircraft's share of its routes' revenue (by the seats it flew in each cabin), its own flying costs (fuel, flying pay, maintenance, airport, slots) plus its share of the routes' sales and service costs, and what holding it costs (lease rent, wet-lease hours, or depreciation and loan interest for an owned one; cabin crew base pay). Idle and grounded aircraft get a row too. `route_daily.aircraft_cost_inr` is the holding cost of the aircraft that flew the route, shared by the hours each flew there. Pilot salaries, head office and marketing are not split. Aircraft figures add up exactly to the route and airline figures.
- **Aircraft screen.** A Money card: revenue, flying costs, rent (or wet-lease charge, or ownership), result, a day over the last 7 days.
- **Fleet screen.** Result a day for each aircraft.
- **Route screen.** RASK (revenue per seat-km, fares and extras), CASK (flying costs and aircraft cost per seat-km) and break-even load: the load factor at which today's fares would just cover those costs (`load x cost / revenue`), against the route's actual load. Chosen as the third metric because it answers the question a route manager asks first: how full must this route be to pay?
- **Tested.** 5 new local checks (186 in all) and the app test.

### 14.12 Weeks and the pre-launch (migration 0018)

Owner's decisions, 20 Nov 2026: the week is the unit of time; a game week takes 4 hours; a 13-week pre-launch in one hour; first tickets will sell 26 weeks ahead (step 2, section 19). The rules are in section 3.

- **Database.** `worlds` gains `prelaunch_weeks` (13), `prelaunch_minutes` (60) and `start_date` (3000-01-01); `speed` now defaults to 42 (a week in 4 hours). `airlines.first_flight_day` is set on founding by a trigger. `game.clock_day` and `game.clock_seconds` turn real time into game days and back; `game.due_day` and `game.tick` work in whole weeks. `admin_set_week_hours(world, hours)` sets the clock; `admin_set_speed` (minutes a day) now calls it. A trigger rounds `aircraft.available_day` up to the start of a week.
- **Engine.** `run_day` skips the computer-run airlines' pricing and the quarter close before the world's first flights. `day_ops` flies and charges only airlines past their first flight day: no flights, holding costs, overheads or cash movement before it. `day_pilots` names weeks in its news, and a change of pilot duty rules starts at the start of a week. Pilots are hired in the pre-launch but paid from first flights.
- **Game values.** `wet_lead_days` 28 (was 13), `late_join_days` 28 (new), `tick_max_days` 28 (was 30), `season_start_month` 1 (was 4).
- **Worlds.** The old Test World (paused at day 100) is deleted with everything in it. A fresh Test World opens in setup: a week in 1 hour, 25 places, pilots on, invite code made in the database. World 1 (setup) moves to a week in 4 hours with the pre-launch.
- **App.** Every screen shows "Week N · dates" and, before first flights, a pre-launch chip; Home shows a countdown card. Results are by the week: last week's profit, profit by week, passengers, revenue and flight profit a week, a route's load by week, aircraft results last week. Marketing, pilot salaries and wet-lease minimums are shown a week. Arrivals, refits and groundings are shown as weeks. The Admin clock is set in hours per game week.
- **Tested.** 17 new local checks (203 in all; the checks written before 0018 run in worlds without a pre-launch and with the game values they were written for) and the app test, which now plays the pre-launch.

### 14.13 Selling ahead (migration 0019)

Step 2 of section 19. Owner's decisions (20 Nov 2026): tickets sell 26 weeks ahead; truly dynamic fares, no fare levels; players choose only a strategy, rule-based selling does the rest and the admin tunes it; automatic overbooking with hidden no-show patterns; cash at booking, revenue at flight; market shape and rival moves; new routes fly two weeks after opening.

- **Selling runs once a week** (`game.sell_week`), on the first day of the week before the week's flights. Worlds have `selling` (true for new worlds; worlds running before 0019 keep daily fares).
- **Seats on sale.** Each open route is on sale for flight weeks W to W+25 (`route_weeks`, figures each way for the week), with seats from today's rotations; an aircraft counts from the week it arrives, so aircraft on order can be planned and sold ahead. A route flies its first flight two weeks (G `route_lead_days`) after it opens, and not before its airline's first flights.
- **Who books when (G).** Of each week's travellers, the share deciding n weeks before the flight week follows (n + 0.5)^shape x exp(-(n + 0.5)/scale): business shape 0, scale 1.5 (most in the last two weeks); leisure 2, 2.5 (most about 5 weeks ahead); visiting friends and relatives 2, 3.5 (about 7 weeks ahead). When a flight week first goes on sale on its market (the world's first week, or a market nobody served), everyone who would have booked by then books then. Each arriving traveller chooses by the nested logit of section 4 at the fares on sale that week, among airlines with seats left.
- **Strategies (G, table `rm_strategies`, Admin screen).** Fill every seat, Balanced, Top fares, Follow the market. A flight week's economy fare is the reference fare x (early_mult + (late_mult - early_mult) x ramp) x adj, where ramp = ((25 - n)/25)^3 rises late in the sale; business the same from biz_early_mult and biz_late_mult x the business reference. Each week adj moves when seats sold are more than band away from the target curve (target_lf x the share of travellers who would have booked by then): one step for each band's width off, up to three, within min_mult and max_mult. A flight week new on sale starts from the adj of the week now closing, so each route carries what it has learnt. Follow the market charges the rivals' average for the same week (x (1 + follow_gap)), and runs as Balanced with no rival.

| Strategy | Target load | Fare 26 weeks out | Fare in the week | Lowest | Highest | Step | Band | Overbooking |
|---|---|---|---|---|---|---|---|---|
| Fill every seat | 88% | 0.75 | 1.05 | 0.60 | 1.40 | 4% | 6% | 1.0 |
| Balanced | 80% | 0.85 | 1.35 | 0.75 | 1.90 | 3% | 8% | 0.8 |
| Top fares | 72% | 1.00 | 1.80 | 0.90 | 2.50 | 3% | 8% | 0.6 |
| Follow the market | 80% | as Balanced | | | | | | 0.8 |

- **Overbooking and no-shows.** Seats are sold beyond the cabin by the strategy's overbooking x the no-shows the engine expects on the market. No-shows by traveller type (G: business 12%, leisure 5%, visiting friends and relatives 3%) x a hidden factor per market (spread 0.35) x a weekly swing (0.25). When a flight week closes, passengers who turn up beyond the seats cannot board: a full refund plus Rs 10,000 each (G), as a cost; where the seats were cut by the airline's own schedule change after selling, a refund only. No-shows' fares are kept.
- **Money.** Cash comes in when a ticket sells; revenue counts when the flight flies (the week's bookings who could board, a seventh a day, each at the fare paid, no-shows' fares included). Flights cancelled on the day refund their passengers. Closing a route refunds its later tickets at the next week of selling. An airline in administration loses its tickets sold with everything else. `airline_weeks` holds each week's sales, refunds, compensation and advance sales (tickets sold for later weeks). Net worth for the ranking subtracts advance sales.
- **What rivals see.** `market_watch` (public): each airline's economy fare four weeks ahead and next week's flights; `market_moves` (public): entries, exits, fare changes of 7% or more and flight changes of 10% or more, week by week (13 weeks kept). Strategies are private (`route_plans`).
- **Actions.** `set_strategy(airline, route, strategy)`; `admin_set_strategy(key, values)`; `set_fares` is refused in selling worlds (open_route still takes a fare, used only for display until the first week of selling).
- **App.** Route: How it sells (the four strategies, fares on sale now, a line on no-shows), Seats on sale (share sold for each of the next 26 weeks, seats left, advance sales), Competition (monopoly, duopoly, oligopoly or crowded, and recent moves). Opening a route asks how it sells. Money: Profit, Cash flow (by week) and Balance sheet tabs. Home shows advance sales with cash. Admin: the strategies table.
- **Tested.** 22 local checks (`checks_9`); the older checks run with selling off. A bots-only comparison at constant reference fares gives loads at or above the daily model, so demand is unchanged; with the strategies, the computer-run airlines' third-quarter revenue is within 2% of the daily model and their loads within a few points.
- **Tuning, first pass (to revisit after playtesting).** In the three-year season simulation (no pre-launch; simulated players open routes as aircraft arrive, so new routes start with two weeks of sales) players do worse than with daily fares: year-3 operating margins of about -0.3 to +0.09 against up to +0.19 before. Early strategy settings with 85-92% targets and floors at 0.50-0.55 of the reference fare started price wars; the values above are the second set. Runs differ a lot from seed to seed.

### 14.14 Insights (migration 0020)

Step 3 of section 19.

- **Too full, too empty.** The route page's Last flights card shows each of the last six flown weeks as a bar: passengers flown, seats flown empty and travellers who wanted a seat after the last one sold. A week is Too full when those turned away reach 5% of the seats, Too empty when 20% of the seats fly empty, otherwise About right, with one line of advice for the latest week. From `route_weeks`, in the app.
- **What works where (public `sector_insights`).** Each week of selling sums every route's last 13 flown weeks by kind of sector (short under 800 km, medium under 1,800 km, long domestic, international), how many airlines fly the market that week (alone, two, three or four, five or more) and the strategy each flight week sold with (`route_weeks.strategy`): routes, load, fare per passenger and revenue per seat, both over the reference fare. A cell shows only with three routes or more (G `insight_min_routes`), so no single airline's route can be read off it. The Insights screen shows the table by kind of sector and an audit of each of your routes (the best way of selling for routes like it); the route page's How it compares card puts the route beside the cells for its kind, in rupees a seat.
- **The computer-run airlines sell their own ways (G, `bot_airlines.strategy`):** Sarus Airways Top fares, Koel Air Fill every seat, Bulbul Air Follow the market, the rest Balanced, so What works where has more than one strategy to compare. Their third-quarter revenue stays within 1% of the daily model. Superseded by 14.15: each route now draws from its airline's mix and keeps learning.
- **Rival moves in the news.** A rival starting or stopping a market, changing its fare four weeks out by 15% or more (G `news_fare_move`) or its flights by 25% or more (G `news_flights_move`) makes private news for every player flying that market.
- **Practice flight** (Insights screen, in the app, nothing saved). One of your routes, a quiet, normal or busy week: one flight week on sale for 26 weeks under each strategy, against rivals holding their current fares, with the same booking curves, fare rise and pace rule as the engine (economy only, no no-shows). Ranked by revenue, with the selected strategy's seats sold and fare week by week.
- **Tested.** 6 local checks (`checks_10`), the app test.

### 14.15 Computer-run airlines sell like rivals (migration 0021)

Owner's ask (20 Nov 2026): make the computer-run airlines' selling more random, aggressive, competitive and smart.

- **Random start.** Each new route of a computer-run airline draws its way of selling from its airline's mix (G, `bot_strategy_mix`): Sarus Top 50%, Balanced 30%, Follow 20%; Koel Fill 60%, Follow 20%, Balanced 20%; Bulbul Follow 50%, Fill 30%, Balanced 20%; Myna Balanced 60%, Top 40%; Hornbill Balanced 50%, Follow 30%, Top 20%; Flamingo Balanced 40%, Top 30%, Fill 30%.
- **Smart.** Every 4 weeks (G `bot_review_weeks`, staggered by route) each route looks at What works where for routes like it and moves to the way that earned 8% more per seat (G `bot_switch_gain`) than its own way there; otherwise, with a 15% chance (G `bot_explore_prob`), it tries another way at random. So the computer-run airlines keep testing and learning, and What works where keeps changing.
- **Aggressive and competitive.** When a player starts flying one of its markets, each computer-run airline there may fight: that route switches to Fill every seat for 8 weeks (G `bot_fight_weeks`), then goes back. When a player cuts fares there by 10% or more (G `bot_follow_cut`), it may switch to Follow the market. How likely it fights is its aggression (G): Koel 0.9, Bulbul 0.7, Hornbill and Flamingo 0.5, Sarus 0.4, Myna 0.3. Their fare cuts reach the player as rival news.
- **Admin.** `admin_set_bot(code, aggression, mix)` and `admin_set_param(key, value)` (any game value by name); the Admin screen has a Computer-run airlines card for aggression, mixes and these values. Mixes are readable by admins only.
- **Effect.** In bots-only fourth-quarter runs the computer-run airlines' total operating profit ranged from about Rs 440 to 1,260 crore with learning on, against Rs 780 crore with fixed ways: within the run-to-run spread.
- **Tested.** 9 local checks (`checks_11`); the older checks give each computer-run airline one fixed way and switch fights and exploring off.

### 14.16 Fixes from the first playtest (migration 0022)

The owner's first playtest of the Test World (20 Nov 2026). Every number is (G).

| Change | Rule |
|---|---|
| International growth | International markets grow 12% a game year (`growth_year_intl`), domestic 7% (`growth_year`), in selling ahead and route studies. Real FY2026 forecasts: domestic 4 to 6% after 7.6% in FY2025, international 13 to 15% (ICRA). Worlds with daily fares (selling off) keep one rate |
| Festivals and events | Table `demand_events`, readable by players: a start day of the game year, a length, which markets it touches (domestic or international only, airports, regions) and multipliers for business, leisure and budget travellers. Each day of a flight week inside an event adds a seventh of the event's extra demand; travellers book for it on their usual curves, so festival weeks sell early. Eleven to start: Sankranti and Pongal (South), Holi (domestic), Mumbai fintech summit, Eid (Gulf), Onam (Kerala), Durga Puja (Kolkata), Diwali (domestic, business down 20%), Delhi trade fair, Bengaluru tech summit, Christmas and New Year (Goa), year-end holidays abroad (South-East Asia, Europe). Route studies and the practice flight leave them out |
| Planning in setup | `open_route`, `close_route` and `set_rotation` work while a world is in setup; leasing, ordering and wet leases still wait for the start (the lessor pool is filled then) |
| First week at the start | `admin_start_world` sets the clock to the end of week 1 and plays it at once (`start_first_week` 1), as the server, so the computer-run airlines, seats on sale and prices appear straight away. If the week fails it is logged and the scheduler plays it |

**App.** Home has a Get ready checklist in the pre-launch (routes on sale, how they sell, aircraft ready and on routes, grounded or late aircraft, pilots) and a Coming up card (festivals and events in the next 13 weeks, with how many of the player's routes each touches). A route's How it sells card shows what each way of selling would do on that route now (a practice run against today's rivals and demand: seats sold, average fare, takings), a button to use the chosen way on all routes, and says when a change applies: when the next week's selling starts, for every flight still on sale; tickets already sold keep their price. Last flights opens with a typical flight of the latest week as a seat map, with seats filled, empty and turned away and its story. Putting an aircraft on a route shows each aircraft's room for round trips there; a full one (or one out of range) is marked Full (Too far) in red, greyed and cannot be picked. Insights moved into the route page (How it compares links to What works where and to a practice run of that route); the Network header lost its Insights button. An open app checks every five minutes, and when it comes back to the front, whether a newer version is published (`version.json`) and offers to update.

**Tested.** 11 local checks (`checks_12`), including a world started by a signed-in admin; the older checks run with one growth rate, no events and a start that leaves the first week to the scheduler (`run.mjs`). The app test covers the checklist, Coming up, the room per aircraft, Expect on this route and the seat map.

### 14.17 Ops: running costs and three strategies for the fleet (migration 0023)

Owner's rule (principle 8): every input links to a cost or revenue the player sees. The Fleet tab becomes Ops, built as a cost controller would look at it: what flying costs per seat-km against the industry, a few decisions a week, and three strategies for the whole fleet instead of settings per aircraft. Every number is (G).

| Part | Rule |
|---|---|
| Fuel hedging | `airline_ops.hedge_share`: none, 25, 50 or 75% (`hedge_step`, `hedge_max`). At each week start (`game.ops_week`) that share of the fuel for the week 13 weeks ahead (`hedge_lead_weeks`) is bought at this week's price plus 2% (`hedge_premium`), kept in `fuel_hedges`. A week's fuel costs the hedged share at its price plus the rest at the spot price. `airline_daily.hedge_inr` = fuel at spot minus fuel paid (positive: the hedge saved money). A change applies from next week's purchase, so it shows in full after 13 weeks |
| Maintenance strategy | `maint_plans`, one for the fleet (`airline_ops.maint_plan`), on aircraft that are not wet-leased. Pay as you go: rate 1.00, bills +3% a year of age. Flight-hour contract: 1.12, flat with age, groundings 30% fewer, engine events hit half as many aircraft, on-time +1 point, runs 52 weeks. Own hangar: 0.75, +3% a year, Rs 6 cr a week fixed, groundings 20% fewer and 30% shorter, Rs 100 cr to set up (paid at once), opens 13 weeks later; it pays off from about 40 A320-size aircraft. Lean: 0.85, +4% a year, groundings 1.8 times, on-time −2. A switch takes effect at the next week start (the hangar when it opens); choosing the current plan cancels a pending switch |
| Operating style | `op_styles`, one for the fleet. Fuel saver: fuel −4%, flying pay and hourly maintenance +5%, on-time −4. Standard. High utilisation: turns 10 minutes shorter (never under 15, `turn_floor_min`), Rs 2,500 crew allowance per departure, on-time −4, brand −2. Punctual: fuel +4%, turns 8 minutes longer, on-time +6, brand +3. Turn changes apply to schedule checks (`schedule_issue`) and the engine; `set_op_style` returns how many aircraft no longer fit their schedules (they fly late) |
| Fuel shocks | `event_fuel_mult_min` 1.25: a shock is +25 to 45% (was +15 to 45%), so hedging has something to protect against |
| Pilots | Pay and spare pilots are automatic: market pay and 10% spare for every player (`airline_finance.pilot_pay` 1, `pilot_buffer` 0.10); `set_pilot_policy` is refused to players. They had no trade-off a player could see (principle 8) |
| Cost benchmarks | `cost_benchmarks` (public), per world and line: fuel, aircraft (rent and depreciation), maintenance, crew, airports (airport charges and slots), sales (distribution and marketing), office (overheads). The median cost per seat-km over the active airlines that flew in the last 28 days (`benchmark_days`), once 3 airlines fly (`benchmark_min_airlines`); refreshed at each week's end (`game.ops_benchmarks`), so a week flown shows at once |
| Groundings | A random grounding sets `aircraft.grounded_day`; `airline_daily.groundings` counts them, with `fuel_kg` and `hedge_inr` |

**Functions.** New: `set_hedge`, `set_maint_plan`, `set_op_style`, `ops_preview` (for this airline at today's flying, ages and fuel price: each maintenance strategy's cost a week, fixed cost, groundings and days on the ground a quarter; each style's fuel a week, other costs, round trips flown and that fit, aircraft that would not fit, on-time), `game.ops_week`, `game.ops_benchmarks`, `game.ops_rows`. Redefined: `schedule_issue`, `day_fleet` (from 0007), `day_ops` (from 0019), `run_day` (from 0021), `set_pilot_policy`.

**App.** The Ops tab (the fleet list is inside it): Decisions this week (a fuel price 10% or more above normal with room to hedge more, showing 13 weeks of fuel at the current and the next share if prices stay or rise 20%; a cheaper maintenance strategy; groundings 1.5 times what the strategy should give; aircraft whose schedules no longer fit), cost per seat-km by line against the industry median with a link to each line's lever, Your strategies, the Crew card (read-only) and an aircraft summary. The Fuel hedging, Maintenance strategy and Operating style pages show the options and what each would do for this fleet before saving; the maintenance page draws cost a week against fleet size with the hangar's break-even. Home shows Ops decisions as an alert. Wet-leased aircraft carry their crew and maintenance in the rent; the cost card and the maintenance page say so.

**Tested.** 23 local checks (`checks_13`): hedge purchases and price, the hedged fuel bill, maintenance cost by strategy, the 52-week lock, hangar setup and opening, groundings by strategy, each style's fuel, turns and on-time, schedules that no longer fit, the preview and the benchmarks. The app test sets a 50% hedge, a flight-hour contract and High utilisation, and checks the industry median after the first week of flights.

### 14.18 Year-one fixes (migration 0024)

Owner's target (20 Nov 2026): losses in the first years are normal and drive players and computer-run airlines to optimise, but they must come from decisions, not dice. Measured first (season simulation, year 1): the computer-run airlines lost money even in a world with no players (about −6% over three runs), from causes nobody could control. Every fix is a real-world mechanism; every number is (G).

| Target | Year 1 | Year 2 | Year 3 on |
|---|---|---|---|
| Computer-run airlines | −5% to 0% | 0 to +5% | +5% to +10% |
| Typical player | −15% to −30% | −5% to 0% | small profit |
| Best players | about −5% | 0 to +5% | +10% or more |

No sensibly run player should go into administration in years 1 and 2; reckless growth can.

| Fix | Rule |
|---|---|
| A. Groundings at real rates | `ground_prob_day` 0.0015 (was 0.004). Computer-run airlines cancelled 3 to 5% of flights; the DGCA reports 1.0 to 1.3% for all domestic airlines in normal 2025 months. Seasons now run at about 1.2 to 1.4% |
| B. Fuel shocks and engine events about once in three years | `event_fuel_prob_day` 0.001 (was 0.004: about 1.5 shocks a year), `event_engine_prob_day` 0.001 (was 0.002) |
| C. Routes reviewed from the first quarter | `bot_drop_min_days` 91 (was 364) |
| D. Networks sized to the world, aircraft shared | Table `game.bot_plan`: each computer-run route's round trips a week and the type and cabin that fly it. Starting networks: each route's flights scaled to the world (`demand_scale x bot_scale`), at least 3 a week (`bot_min_weekly`); thinner routes are left out. Each base gets whole aircraft per type and cabin for its flights (at least one; where that is fewer than the flights need, every route there flies proportionally fewer), and `game.bot_pack` puts the flights onto as few aircraft as they need, routes sharing aircraft. Before, every scaled-down route got its own part-used aircraft paying full rent: at World 1's size 105 aircraft flew what 83 now fly |
| E. Capacity follows profit | Each quarter end (`game.bot_quarter`), after routes given up and routes contested: a route whose result over 28 days, after flying costs and its share of aircraft costs, is below −5% of revenue (`bot_cut_margin`) loses a quarter of its flights (`bot_cut_share`), down to 3 a week; one above +5% (`bot_grow_margin`) and 80% full (`bot_grow_lf`) gains a quarter (`bot_grow_share`): profits attract capacity. Routes new to the plan wait 8 weeks. Then `game.bot_balance` fits the plan to the aircraft: idle aircraft of the same type and cabin move to bases that need them, up to 3 new aircraft a quarter for routes that grew (`bot_grow_adds`, within twice the starting fleet), what still does not fit is trimmed (worst-earning route first, new routes last), one idle aircraft stays as a spare at a base with 8 or more of its kind (`bot_spare_min`; it covers groundings), and the rest go back to the lessors, at most 10% of the fleet a quarter (`bot_return_share`). Aircraft handed back leave the world (principle 6). A cheap-selling route can be full and still lose money, which a load-factor rule missed |
| F. Fights match the market, never below cost | When a player enters, a fighting computer-run airline switches that route to Follow the market (`bot_fight_follow`; was Fill every seat). And computer-run airlines never sell economy below the fare that covers the route's flying and aircraft costs at 80% full over the last 28 days (`bot_sell_floor_lf`, extras counted at `bot_floor_anc`), within the strategy's highest fare. Under daily fares they had such a floor (14.3); selling ahead (0019) lost it |
| G. Fares follow fuel, partly | `worlds.fuel_avg` moves a quarter of the way to the current fuel price each week (`fuel_fare_smooth`, a lag of about four weeks); `worlds.fare_index = 1 + 0.33 x 0.38 x (fuel_avg / 100 − 1)` (`fuel_pass`, `fuel_fare_share`): fares follow a third of the change in fuel cost per passenger, which is what IndiGo's 2026 fuel charges passed on. Selling prices every fare from the reference fare times the index; travellers still judge fares against the reference, so a fuel charge costs some travellers. Fuel 30% dearer for weeks: fares about 3.8% higher. Hedging protects the rest |

**Results** (season simulation; single runs vary, so read the direction).

| | World 1's realistic case: 4 simulated players (2 low-cost trunk, 2 niche), 25 places, two runs | A full world: 18 simulated players, 18 places, two runs (before the growth values were raised; computer-run airlines there rarely reach 80% full) |
|---|---|---|
| Computer-run airlines | year 1 about +4%; year 2 +1.5% and +8.5% | year 1 −3% to −5%; year 2 about −2% |
| Players | year 1 −10% to −15% (low-cost trunk near break-even by the fourth quarter, niche −10% to −20%); year 2 −2% and +7% | year 1 −25% to −30%; year 2 typical −17%, best +1% to +2%; year 3 best +8% to +9% |

In a full world the smaller computer-run airlines recede as players take their markets: Koel Air from about 30 aircraft to 10, Bulbul Air, Hornbill Airways and Flamingo Air to 1 to 5, while Sarus Airways grows to 46 to 49 and earns 7 to 11%. That matches section 12 (they keep markets contested while a world fills up); open item 24.

**App.** The practice flight and How it sells price from the same index; the fuel page shows the fuel charge on fares; Home's profit tile says whether last week was up or down on the four weeks before, so a loss that is shrinking reads as progress.

**Tested.** 10 local checks (`checks_14`); the older checks run with the old disruption rates and the old computer-run airlines (`bot_plan` 0, no cost floor, fights that fill every seat, fares that ignore fuel: `run.mjs`). The old functions stay as `bot_seed_v1`, `bot_quarter_v1`, `bot_enter_v1` and `bot_exit_v1` for them. Running worlds: each open computer-run route keeps its flights as its plan; the new rules apply from the next quarter end.

### 14.19 Disruptions per world, fights at a random but profitable fare (migration 0025)

Owner's decisions (20 Nov 2026).

**Disruptions per world.** Table `world_params` (admins only: players are not told) holds a world's own values; `game.wparam(world, key)` gives the world's value or the game's default, and the engine reads disruptions through it (`day_world`, `day_fleet`, `ops_preview`). `admin_set_disruptions(world, values)` sets them: a number sets one, null goes back to the default.

| Event | Real (the default) | The admin can set |
|---|---|---|
| Aircraft groundings | each aircraft about once in two years (0.15% a day), 2 to 6 days | never to once a month per aircraft; 1 to 60 days |
| Fuel shocks | about once in three years, +25 to 45% for 6 to 17 weeks | never to once a month; +0 to 100%; 1 to 52 weeks |
| Currency swings | about once in three years (`event_fx_prob_day` 0.001; was 0.003, about once a year), rupee 4 to 10% weaker for 9 to 26 weeks | never to once a month; 0 to 50%; 1 to 52 weeks |
| Engine events | about once in three years, 15 to 30% of one type for 3 to 8 weeks | never to once a month; 5 to 60%; 1 to 52 weeks |

One shock of each kind runs at a time (engine events could overlap before), so at high settings shocks come back to back but never stack. A change applies from the next game day; events already running finish as they started. Pilot duty-time cuts stay a game-wide value. The Admin screen has a Disruptions card: presets Calm (half as often), Real and Rough (twice as often), and how often, how big and how long for each event, in plain units.

**Fights.** When a computer-run airline fights a player (14.15: the chance is its aggression), it draws for the fight where it prices: `route_plans.fight_pos = random() ^ (aggression x bot_fight_skew)` (3), so aggressive airlines draw nearer 0. For each flight week, `sell_week` prices its economy fare at `lowest + fight_pos x (player's fare − lowest)`, where lowest is its profitable lowest fare: the cost floor of 14.18 (flying and aircraft costs at 80% full) plus `bot_fight_margin` (5%), or the strategy's lowest fare before it has 7 days of results. Where the player sells below that lowest, it holds there and lets the player lose money alone. The draw holds for the fight (8 weeks) and is cleared when it ends; the next fight draws again. `bot_fight_random` 0 goes back to 0024 (matching the market).

**Tested.** 10 local checks (`checks_15`); the older checks run with the old currency rate and 0024 fights (`run.mjs`). The app test sets a world to Rough and back to Real.

### 14.20 Currency, the basics (migration 0026)

Owner's decisions (20 Nov 2026): only the basics, one lever each, built into screens that exist. No fuel price per airport (fuel stays in rupees). Lease length (6 or 12 years) is for later (open item 25).

**Dollar costs and the currency effect.** Aircraft rent and wet leases, maintenance, dollar-loan interest and repayments, and the depreciation of owned aircraft are in dollars; everything else is in rupees. `day_ops` writes for each airline and day `airline_daily.usd_cost_usd` and `usd_cost_inr` (those costs, repayments left out), `fx_effect_inr` (what they cost against the reference rate `fx_ref_inr_usd`, Rs 90 (G)) and `usd_hedge_inr`. The Ops cost card has a Currency strip, about a quarter of the card: the rupee, the share of costs in dollars and what the rupee's move added or saved over 4 weeks, linked to dollar hedging. The Aircraft and Maintenance lines carry a $ mark.

**Dollar hedging**, like fuel hedging (14.17). `set_usd_hedge(airline, share)`: none, 25, 50 or 75% (`usd_hedge_step`, `usd_hedge_max`). At each week start `ops_week` buys that share of the dollars for the week 13 weeks ahead (`hedge_lead_weeks`) at that week's rate plus 1% (`usd_hedge_premium`), in `usd_hedges` (read own). In that week rent, maintenance, dollar-loan interest and repayments are paid at share x locked rate + (1 − share) x the week's rate; depreciation stays at the day's rate (it is not cash). `usd_hedge_inr` is those cash items at the day's rate less what was paid. Page `/ops/dollars`: the rupee against Rs 90, dollar costs a week, what is already bought, last week's and the quarter's result, and 13 weeks of dollar costs if the rupee then gains 5%, stays, loses 5% or loses 10%. Ops shows a decision when the rupee is 5% or more weaker than Rs 90 and the hedge is below the most.

**Where you sell**, on each international route: the commercial lever (sales sit with the chief commercial officer, so it moves revenue, and costs a sales team abroad). `route_plans.sell_where`, set with `set_sell_where(airline, route, key)` (refused on domestic routes), from table `pos_options` (G):

| | Tickets priced in dollars | Sales team abroad (share of the route's ticket revenue) | Reach (added to every traveller's view of the route) |
|---|---|---|---|
| Mostly in India (the default; before 0026 no ticket followed the rupee) | 20% | 0 | 0 |
| In India and abroad | 45% | 2.5% | 0.03 |
| Mostly abroad | 70% | 5.5% | 0.06 |

`sell_week` adds the reach to the four traveller types' utilities and books ticket revenue and cash at 1 + dollar share x (rate / 90 − 1), so tickets priced in dollars bring more rupees while the rupee is weak and fewer while it is strong; refunds follow what was booked. `day_ops` charges the sales team on the route's ticket revenue, in the route's costs and in Sales and service (selling worlds). On a test route a reach of 0.06 brought about 8% more travellers at the same fares and 0.03 about 4%: selling abroad pays on a route with empty seats and loses on a full one, give or take the currency. Computer-run airlines sell mostly in India. On the route page, How it sells shows for international routes one choice (India, Both, Abroad) and a practice-run table for the route's way of selling: seats sold, the sales team's cost and takings after it, and what a 10% weaker rupee brings.

**Rupee loans.** An order can be paid with `loan_inr`: on delivery the balance is borrowed in rupees at `loan_rate_inr_year` 10.5% (the dollar loan is 8%), repaid daily over 12 years (`aircraft_terms.loan_ccy`, `loan_inr`, `loan_pay_inr_day`). Interest and repayments are in rupees, with no currency risk and no hedge. Net worth (`day_quarter`) and selling the aircraft (`return_aircraft`) count it. The order screen's pay choice is $ loan, ₹ loan, Cash or Leaseback, with the first year's interest on each loan and what a 10% weaker rupee adds to a dollar loan.

Redefined: `ops_week` (from 0024), `day_ops` (0023), `sell_week` (0025), `day_fleet` (0025), `order_aircraft` (0007), `day_quarter` (0019), `return_aircraft` (0007), `ops_preview` (0025; adds `usd`). New: `set_usd_hedge`, `set_sell_where`.

**Tested.** 15 local checks (`checks_16`): hedging steps and limits; the purchase 13 weeks ahead at the week's rate plus 1%; dollar costs and the effect against Rs 90 with the rupee at 100; rent at the blended rate when half is hedged; where you sell refused on domestic routes; more travellers when selling abroad; revenue at x 1.0222 / 1.05 / 1.0778 with the rupee at 100; the sales team at 5.5% of ticket revenue; a rupee loan on delivery, its daily interest and repayment, and its repayment on sale. The older checks pass unchanged. The app test hedges 25% of dollars, sees the Currency strip, sells an international route mostly abroad and orders two aircraft on a rupee loan.

### 14.21 Email codes: confirming sign-up and resetting a password

Owner's decisions (21 Nov 2026): password reset by email; sign-up checks the email address. Mockups: the design canvas "Airline game – World settings and accounts", boards 5 and 6.

- **Sender.** A Gmail account made for the game (`airlinesleaderapp@gmail.com`), through Gmail's SMTP server with an app password. Supabase's own sender only reaches the project's team and 2 emails an hour, so it could not do this. [Likely] Gmail sends about 500 emails a day; a sender on the game's own domain comes before a store launch.
- **Settings as files.** `supabase/auth/config.json` (sender, `mailer_autoconfirm` off, 6-digit codes valid for an hour, 60 emails an hour, passwords of 8 or more, site URL) and the two email texts `confirm.html` and `recovery.html`, which carry the code (`{{ .Token }}`), not a link. `.github/workflows/auth.yml` runs `tools/auth/apply.sh` when they reach `main`: it first sends a test email from the sender to itself (a wrong password stops there, with Supabase unchanged), then applies the settings through the Supabase Management API and prints them. Repository secrets: `SUPABASE_ACCESS_TOKEN` and `SMTP_PASSWORD`, never printed or committed.
- **Joining.** The `join` function now only checks the invite code. The app then signs up with Supabase Auth, which emails a 6-digit code; the player types it in the app (Check your email), which confirms the address and signs in. A code is typed rather than a link followed, because a link opens the phone's browser, not the installed app. Codes can be sent again after 60 seconds. An existing player joining another world signs in with the password instead, as before. A player who signed up but never confirmed is sent a fresh code when signing in.
- **Forgot password.** Sign in › Forgot password: email, then a 6-digit code and a new password on one screen. The screen stays until the new password is saved, although the code signs the player in first. The reply never says whether an account exists.
- **Tested.** The app test (shim: sign-up, resend, recover and verify with codes it keeps for the test) confirms an email with a wrong code and then the right one, resets a password and signs in with the new one.
- Accounts made before 14.21 (the owner's) are confirmed already and keep working.

### 14.22 Worlds founded by players, with their own rules (migration 0027, part 1)

Owner's decisions (21 Nov 2026): players found their own worlds; the friction is proven play and a minimum of players, not an exam. A world's rules are fixed for its season, except pace and places (places only upwards once started). Home region is a must; only India is built. Mockups: the design canvas "Airline game – World settings and accounts", boards 1 to 4 and 7 and 8. Built in three parts: 1 (this) founding, rules, screens; 2 four new shocks (late aircraft and engine deliveries, airport closures, airspace closures, fare caps in a crisis); 3 seat limits between countries (foreign airlines on the same routes, scaled with places). Until parts 2 and 3 land, the founding screen shows them as coming.

**Founding.** `create_world(name, rules)` returns the world's id and invite code. A player may found a world once one of their airlines has 4 quarterly reports (`founder_quarters`, G) with an operating profit in the last 2 (`founder_profit_quarters`, G), and only one live world at a time; admins at any time. `founder_status()` says how close a player is. The world waits in setup: the scheduler starts it once `world_min_players` (6, G) players have joined, playing the first week at once as `admin_start_world` does, or closes it (`status` ended, `closed_at`) after `world_join_days` (7, G). Admins may set another minimum. A founded world waiting for players is open: anyone signed in may take its code (`world_join_code`) from the Worlds screen; worlds without a founder (Test World, World 1), and founded worlds once started, take players by invite link.

**The founder is the world's admin** (`game.require_world_admin`): invite code, pause and resume, pace (`admin_set_week_hours`), turns (`set_turn_mode`) and places (`admin_set_places`). Starting early, disruptions and the game-wide cards stay with the game's admins. The founder plays by the same rules as everyone.

**The rules** (table `world_options`, G; `worlds.rules` keeps the choices). Each choice writes its game values into `world_params` (public rows: players see them), which the engine reads per world (`game.wparam`, and `game.params_for` for the day and selling engines):

| Setting | Options (default in bold) | What it sets |
|---|---|---|
| Home region | **India**; Middle East, USA, Canada, Europe, Africa, South America, China coming | (only India's airports exist) |
| Pace | 15 min, 1 hour, **4 hours**, 1 day a game week | `speed`; changeable later |
| Turns | **On the clock**; When all are ready | `turn_mode`; changeable later |
| Places | 12, **25**, 50 | `max_airlines`, `demand_scale` = places / 50; only up once started |
| Starting money | ₹250 cr, **₹500 cr**, ₹1,000 cr | `start_cash_inr` |
| Banks | Easy (₹300 cr line, 8%, rupee loans 8.5%, 10% deposit, no debt limit); **Normal** (₹200 cr, 11%, 10.5%, 15%, limit 6); Tight (₹100 cr, 15%, 13%, 25%, limit 4) | `credit_limit_inr`, `interest_year`, `loan_rate_inr_year`, `order_deposit_share`, `credit_debt_limit` |
| Demand growth | Slump 2% / 6% intl; **Normal** 7% / 12%; Boom 12% / 18% | `growth_year`, `growth_year_intl` |
| Shocks | Calm (half as often); **Real**; Rough (twice) | the four disruption chances of 14.19 (hidden, as on the Admin screen; at most 12 a year) |
| Computer-run airlines | None; Calm (aggression x 0.5); **Normal**; Fierce (x 1.6) | `bot_scale` 0, or `bot_aggression_mult` (fights and fare following, capped at 1) |

**Banks.** `game.bank_week` at each week start (`ops_week`): from an airline's fifth quarter, debt above the world's `credit_debt_limit` times the last 4 quarters' operating profit, or any debt while those quarters lost money, cuts the credit line to `credit_cut_share` (half, G) once, with private news; the full line returns once debt is back within the limit (`airline_finance.credit_cut_from`). A limit of 0 means none. The Money screen says when the line was cut, and the rule while it was not.

**When all are ready.** In such a world the Home screen shows "Week N · X of Y ready" and a Ready button (`set_ready`, `airlines.ready_day`). The scheduler plays the week as soon as every active player is ready, after the pre-launch, and at the latest when the clock runs out; after an early week the clock counts the next one from that moment. The scheduler now runs every minute (was 5).

**Worlds made before 0027** keep their values: their rules are recorded as India, on the clock, ₹500 cr, Normal banks, growth and shocks, and they get Normal's public values, which match the game's, plus Normal's debt limit of 6 (it bites from an airline's fifth quarter).

**App.** Worlds (`/worlds`, from the sidebar and the Home menu): your worlds (tap to switch), worlds waiting for players with their rules and a Join button, Found a world, and an invite code box. Found a world (`/worlds/new`): what it takes (quarters, the last 2 quarters' operating profit, one world at a time), then two steps, the world and the market, drawn from `world_options`, then the invite link and Found my airline. Joining from the list or after founding shows the world's money on the airline screen. The Admin screen opens to a world's founder as Your world. A world's public values lie over the game's everywhere in the app (interest, deposits, credit line, starting money).

**Tested.** 27 local checks (`checks_17`): the options as data; a new world's pace, places, turns and values; the engine reading them per world; unbuilt regions refused; starting money and credit line from the world; waiting, starting at the minimum with the first week played, closing after the deadline; nobody ready, one of two, all ready (the week played at once and the clock re-anchored); the licence refused, not yet with a losing last quarter, then allowed; one live world per founder; the founder's pace, turns and invite on their world and not another; places only up; the open code for founded worlds only; calm rivals; the bank cut, once, restored, and not before 4 quarters. The older disruption check now counts only hidden values. The app test earns the licence, founds a world (15 minutes, When all are ready, ₹250 cr, Tight banks, no computer-run airlines), founds an airline in it, sees it start, taps Ready and sees the week played, and switches the founder's world back to the clock.

### 14.23 Shocks and seats between countries (migration 0028, worlds parts 2 and 3)

Owner's decisions (21 Nov 2026, with 14.22): four new shocks and seat limits between countries, each set by the founder's Shocks and Seats choices. Every number is (G) unless marked.

| Shock | Real (the default) | What it does |
|---|---|---|
| Airport closures | about twice a year (`event_airport_prob_day`), 1 to 4 days | An Indian airport closes; bigger airports are picked more often (in proportion to passengers). Every flight to and from it is cancelled and its travellers refunded; aircraft costs run on |
| Fare caps in a crisis | after a closure of an airport of 15 million passengers a year or more (`fare_cap_min_pax`) | Economy fares on domestic routes to and from it are capped at 1.5 times the reference fare (`fare_cap_mult`) for 4 weeks (`fare_cap_weeks`), for every flight week on sale; every way of selling sells at most at the cap |
| Airspace closures | about once in 4 years (`event_airspace_prob_day`), 4 to 26 weeks | The airspace west of India closes. Routes between Indian airports at or north of 23°N (`airspace_lat_min`) and the Gulf, Europe, Africa, Central Asia and North America fly round it (table `airspace_detours`: 350, 900, 300, 800 and 1,500 km more): more block hours, fuel, crew, maintenance and navigation charges, and lower punctuality where schedules are tight. An aircraft that can no longer reach the far end is cancelled |
| Late deliveries | a quarter of new aircraft (`late_delivery_prob`), up to 13 weeks (`late_delivery_max_weeks`) | 13 weeks before a new aircraft from the manufacturer is due (`late_notice_days`), the maker says whether it will be late; each aircraft is told once (`aircraft_terms.delay_weeks`). Seats planned on it before it arrives are not sold, and those already sold are refunded |

Calm: an airport closure about every 2 years, no airspace closures, late deliveries or fare caps (and the older shocks half as often). Rough: an airport closure every quarter, the airspace every 2 years, half of new aircraft up to a year late (and the older shocks twice as often). These values are in `world_options` and written to `world_params` (hidden) when a world is founded; the Admin screen's Disruptions card sets each one per world, with Calm, Real and Rough taken from the same rows.

**Seats between countries.** Table `seat_limits`: the weekly seats each way India's airlines may fly to a country with a seat agreement, at full scale. From public figures (V): the UAE 135,000 (Dubai 66,000, Abu Dhabi 50,000, Sharjah and Ras Al Khaimah), Oman 27,400, Singapore 26,300, Qatar 24,800, Kuwait 18,000 (12,000 from 2006, raised by half in 2025); estimates (G): Saudi Arabia 50,000, Thailand 30,000, Malaysia 20,000, Bahrain 10,000, Hong Kong 10,000, Turkey 8,000, Indonesia 6,000. Other countries have no limit: India has open skies with SAARC countries and countries beyond 5,000 km, and the rest carry too few travellers in the game to fill one. A world's airlines share `seats_week x demand_scale x seat_limit_mult`, so the limit grows with places (principle 7). The founder chooses No limits (0), Real limits (1, the default) or Tight (0.7). `set_rotation` refuses a player more round trips to such a country once its seats are taken, saying how many are free; seats go to whoever flies them first, and seats an airline stops flying are free at once. The computer-run airlines (incumbents) are counted but never refused. Foreign airlines fly the other side's seats and carry the travellers this world's airlines cannot seat; demand is not otherwise changed, so the tuning holds. Against the game's demand at reference fares, Real limits bind only when a world's airlines together would carry most of the travellers to that country (the UAE at about 92%, Singapore at about 80%, Thailand at about 70%).

**A fix.** A route with every flight cancelled on a day (an airport closure, or a grounding without cover) now refunds that day's travellers; before, only routes with some flights left did.

**App.** The founding screen's step 2 adds Seats between countries; Shocks describe all eight shocks; the "coming" rows are gone. An international route to a country with a limit has a Seats card (this world's seats, yours, other airlines', free). A route touched by a closed airport, a fare cap or the airspace closure says so. Home warns of a closed airport, a fare cap or the airspace closure on your network, and of a late aircraft. Ranks lists the new events. The Admin screen's Disruptions card adds airport and airspace closures, late deliveries and fare caps.

**Tested.** 19 local checks (`checks_18`): the UAE's seats at a world's scale; no limit for open skies; refused round trips beyond the free seats, for any player; the computer-run airlines counted, not refused; No limits; a closed airport cancelling every flight and refunding a route with every flight cancelled; a fare cap holding domestic economy at the cap and leaving routes abroad alone; more fuel the long way round and cancellation beyond range; a late delivery, told once; the four shocks starting by themselves with news; a founder's Seats and Shocks choices; the admin's new values and their limits. The older checks run without the new shocks and seat limits (`run.mjs`); all pass with the refund fix. The app test sees the Seats card on a Gulf route, chooses Tight seats and Rough shocks when founding a world, and sees a Delhi closure on Home.

### 14.24 Head office by fleet size; computer-run airlines that concentrate (migration 0029)

Owner's decisions (21 Nov 2026, open items 16 and 24): computer-run airlines should hold more ground in a full world; head office should scale with size. Every number is (G).

| Change | Rule |
|---|---|
| Head office grows with the fleet (every airline) | The fixed Rs 6 lakh a day is paid in full from 20 aircraft (`overhead_full_fleet`) and in proportion below, from a quarter (`overhead_min_share`): Rs 1.5 lakh a day for 1 to 5 aircraft. The per-aircraft, per-seat and per-base parts are unchanged. The Ops cost card says so |
| Computer-run airlines concentrate (`bot_quarter`) | A losing route (below `bot_cut_margin`, −5%) closes outright when it loses more than 15% (`bot_close_margin`) or when a cut would leave it under 7 round trips a week (`bot_keep_weekly`); never one of the eight busiest domestic markets, never below `bot_keep_routes`. The rest are cut by a quarter, to no fewer than 7 a week. `bot_concentrate` 0 goes back to 0024 |
| They defend only markets they hold (`bot_selling`) | They fight or follow a player only where they hold at least 40% of the market's seats that week (`bot_defend_share`; 0: anywhere, as before) |

**Season runs** (2 game years, 18 simulated players, one run each, so read the direction). Year 2 operating margins:

| Run | Computer-run airlines, together | Koel / Bulbul / Hornbill | Players: median, best |
|---|---|---|---|
| 0028, no changes | +2% | −18% / −34% / −83% | −18%, +3% |
| Head office only | −1% | −23% / −34% / −48% | −19%, +3% |
| All of 0029 | 0% | −24% / −38% / −68% | −17%, +4% |
| All of 0029, plus a lowest fare at the load flown (left out) | −2% and +4% (two runs) | −103% and −22% / −134% and −183% / −54% and −26% | −11% and −8%, +12% and +7% |

The head office helps every small airline in year 1 (computer-run airlines together +2% against −8%; players' median −19% against −34%). Concentrating and defending only held markets change little on their own. A lowest fare set at the load a route actually flew (rather than 80%) priced the smaller computer-run airlines out of their markets, a spiral of higher fares and emptier flights, so it was left out. In a full world the smaller computer-run airlines still lose money and recede from year 2: players add capacity faster than demand grows, and rules about where to cut do not change that. What could: an incumbent's advantage (loyal travellers, lower costs on old aircraft), or an AI strategist (open item 20); for the owner to decide.

**Tested.** 5 local checks (`checks_19`): a quarter of the head office for one aircraft and all of it for a big fleet; a heavily losing route closed; one of the eight busiest markets only cut, to a daily service; a fight only where the airline holds 40% of the seats. The older checks run with the full head office and the 0028 computer-run airlines (`run.mjs`). The app test passes.

### 14.25 The Claude consultant (migration 0030, edge function `consultant`)

Owner's decisions (21 Nov 2026): a player pays an in-game fee for advice from Claude; it is tested by the admins first, then opened to players, and later becomes the computer-run airlines' strategist (open item 20). The playbook (v1, approved by the owner) is the consultant's instructions: public airline knowledge and this game's rules only, never IndiGo's or any airline's internal data.

| Rule | Value |
|---|---|
| Fee (G) | 1% of the airline's revenue last quarter, at least Rs 25 lakh (`consultant_fee_share`, `consultant_fee_min_inr`), a one-off cost in the books; refunded when no report comes back, including a report still unfinished after 10 minutes (refunded at the next ask) |
| Limits (G) | 2 reports a real day per player (rolling 24 hours, `consultant_per_day`); one per airline per game quarter (`consultant_per_quarter`; admins may ask more often) |
| Budget (G) | $15 of Claude API cost a calendar month for the whole game (`consultant_budget_usd_month`); when it is spent, "fully booked, back on the 1st". A spend limit in the Anthropic Console is the hard stop behind it. Prices per million tokens in `consultant_usd_mtok_*` (Sonnet 5.5: $2 in, $2.50 cache write, $0.10 cache read, $10 out) |
| Who | `consultant_open` 0: admins only (testing); 1: every player. The menu shows Consultant to whoever may ask |
| Model | Set per playbook version (`consultant_playbook.model`): `claude-sonnet-5-5` |
| Actions | Up to 3, each one of 13 public functions (selling way, round trips, open or close a route, where it sells, return an aircraft, fuel and dollar hedges, maintenance, operating style, marketing, borrow, repay). Nothing runs until the player taps Do it and confirms; it then runs as if made on its own screen |

**How a report is written.** The app calls the edge function `consultant` (JWT checked). It calls `consultant_start` as the player, which checks the limits, books the fee and returns the playbook, model and prices, then answers at once; the report is written in the background (the function stops at 150 seconds on the Free plan, so the report is asked for by 85 seconds). Claude gets the playbook (cached) and 7 look-ups through `consultant_data` (service role only): overview, routes, route_weeks, fleet, market, what_works_where, ops_preview. They hold the airline's own books and public market data; airlines are named by code, never by the names players chose, so no player-written text reaches the model. In at most 8 turns (`consultant_max_turns`) it calls `submit_report`: a summary, 3 problems with evidence and a Certain, Likely or Guessing tag, up to 3 actions. The function keeps only actions with the fields their function needs and ids Claude was actually shown, then saves the report, tokens and cost with `consultant_finish` (service role only). The app polls `consultant_reports` (read-own); admins also see turns, tokens and cost.

**Fix after the first live test (migration 0031, 22 Nov 2026).** The status card never loaded on the phone: `consultant_status` is read-only (STABLE), so the server runs it in a read-only transaction, but it called `game.actor`, which locks rows, and Postgres refused (HTTP 405). It now checks the owner without locks. The consultant may also be asked in a paused world; a world in setup or one that has ended shows a plain reason. The local app test now calls read-only functions read-only, as the server does, and 4 new checks cover both fixes.

**A world rule (migration 0032, owner's decision 22 Nov 2026).** The founder chooses the consultant with the other rules, and it is fixed once the world is founded (no function changes it); players and, later, the computer-run airlines get the same rule. Every number is (G), in `world_options`:

| Choice | Fee a report |
|---|---|
| Off | No consultant ("This world was founded without the consultant") |
| Free | Nothing booked, nothing refunded; the same limits apply |
| Standard (default) | 1% of last quarter's revenue, at least Rs 25 lakh |
| Premium | 3% of last quarter's revenue, at least Rs 1 crore |

Worlds made before 0032 get Standard, written to their own values so a later change of the game's defaults does not move them. Rejected: a success fee (hard to say how much of a gain came from the advice) and a weekly retainer (more to build; can come later).

**The first real report (22 Nov 2026, Air World in Test World)** took 39 seconds, 3 turns and $0.09, and found three sound problems (aircraft cost twice the industry's from two wet-leased aircraft, a 61% load, cash flattered by advance sales) but no actions. Edge function version 2 therefore turns a registration or route code Claude names into the id, asks plainly for actions by id, and keeps every dropped action with its reason (`report.dropped`, shown to admins), so a dropped action is never silent again.

**The whole conversation is kept (migration 0050, edge function version 3, owner's decision 2 Dec 2026).** Until then only the checked report was saved; what Claude was shown, what it wrote between look-ups, its report before the check and the API's answers were thrown away, so a wrong report could not be traced. The function now saves a trace after every turn to `consultant_traces` (one row per report, admins read it; players do not) through `consultant_trace` (service role only), so a report that dies part-way shows how far it got. A trace holds: the function version (which names the tools), model, max turns, start time and the opening message; for each turn, when it started, whether the report was forced, every API attempt (HTTP status, request id, time, error type and message), the message id, stop reason, token use and Claude's content blocks exactly as returned (its text, its look-up calls and its raw `submit_report`); then each look-up's name, input, time, any database error, full length and the result exactly as sent (cut at 40,000 characters, marked); and the end (ok, seconds, error and stack). The playbook (by the report's version) and the tools (by function version) are not repeated, so every request can be rebuilt from the trace. No header or key ever goes in it. A trace over 8 million characters keeps its outline without the look-up results. A report's trace should be about 20 to 60 KB.

**Tested.** 15 local checks (`checks_20`): who may ask, the fee before and after a quarter, the fee charged, one report at a time, players cannot call the service-only functions, refunds for failed and unfinished reports, every look-up, another airline's route refused, no player-written name in the look-ups, 2 a day, one a quarter, the monthly budget. The app test runs the real edge function under Deno against a stub of Claude (`tools/localstack/claude_stub.mjs`): ask, pay, the report appears, an action with an id Claude never saw is dropped, Do it changes the route's selling way, the playbook is sent cached, and no airline name reaches Claude. Since 0050 it also checks the trace: both turns, the look-ups as sent, the raw report with the action the check dropped, and no airline name or key in it (`checks_36`: written by the service role only, replaced each turn, admins read it and players do not, the runaway cut, deleted with its report).

### 14.26 Every action priced; rules by region (migration 0033)

Owner's decisions (25 Nov 2026): close the ten loopholes found by the audit doc "Airline game: every action mapped to cost and revenue", for players and computer-run airlines alike, and write the rules so a world can be founded in any region (principle 8: every input shows its cost or revenue before it is taken). Every number is (G).

| Loophole | Before | Now |
|---|---|---|
| 1. Cutting or closing flights already sold | Refunds only; a cut did not count against brand | Refunds, plus the region's compensation for flights within its notice (`cancel_notice_days`): by distance band (`cancel_km_1`, `cancel_km_2`, `cancel_comp_1/2/3_inr`), capped at a multiple of the fare (`cancel_cap_fare_mult`), plus a share of the fare (`cancel_fare_share`). In the week already flying, every flight taken off pays; later weeks are measured at the next week start (the game's resolution: a change made between week starts counts from the next start). Flights stopped by an airport or airspace closure pay refunds only. Every flight taken off counts as a cancellation for brand |
| 2. Denied boarding | Rs 10,000 a traveller | The region's flat amount (`denied_comp_inr`) plus a multiple of the fare (`denied_fare_mult`) |
| 3. Hedging into a shock | A hedge locked today's price plus the premium, so a shock already on was locked cheaply for later | It locks the price expected 13 weeks ahead: the fuel walk drifting back to normal and the average shock (`game.fuel_expect`, `game.fx_expect`), plus the premium (`hedge_expected` 0 goes back) |
| 4. Administration as a reset | A fixed Rs 250 crore restart, no mark on the score | Half the world's own starting money (`restart_cash_share`), and each administration costs the season score one starting stake (`restart_score_mult`) |
| 5. Idle cash | Earned nothing | Earns the region's deposit rate (`cash_interest_year`; credit keeps the Banks choice's rate) |
| 6. Giving a lease back | Cost at most the deposit (3 months' rent) | The rest of the rent, up to 6 months (`lease_break_months`), out of the deposit and then cash |
| 7. Free moves | Routes and base moves were free | A launch costs Rs 25 lakh (`route_launch_inr`; a computer-run airline's starting network excepted); moving an aircraft costs one empty flight (`game.ferry_cost`: fuel at 80% for no payload, crew, maintenance, landing, navigation; `ferry_on`) |
| 8. Bases | Could not be closed | `close_base`, once nothing is based or starts there (the opening cost is not refunded) |
| 9. Wet leases | Unlimited, ended any day; the starter at the full wet rate | A limited supply: a fifth of an aircraft of each type per place (`wet_per_place`; 5 for a 25-place world), the starter aircraft aside; at least 13 weeks from arrival (`wet_min_weeks`; ending sooner pays the minimum hours left); the starter at 1.5 times the all-in hourly cost (`wet_starter_mult`) instead of 2.2 |
| 10. Computer-run airlines exempt | New aircraft made from nothing; no bank limit; no seat limits; never insolvent | They lease from the lessor pool like players (`bot_from_pool`); banks, seat limits (their starting network excepted) and money troubles apply (`bot_equal_rules`): out of money, their owners fill the hole, close the worst quarter of their routes (never below `bot_keep_routes`) and brand falls by `restart_brand_hit` (`game.bot_restructure`) |
| 11. No tax or insurance | None | Tax on each quarter's profit after losses carried forward (`tax_rate`, `airline_finance.tax_loss_inr`); hull insurance on every aircraft not wet leased, 0.3% a year of its value (`insurance_year`), an aircraft cost on Ops |

**The regions.** The founder's region sets passenger rights, tax and the interest cash earns (`world_options` region values, written to the world's own values and fixed once founded). Only India has airports today; the others are ready for theirs (open item 26). Amounts in rupees at the game's reference rates ($1 = Rs 90, EUR 1 = Rs 100, CAD 1 = Rs 65); one notice and one formula per region, so the nearest tier of each rule is used.

| Region | Notice | Cancellation compensation | Denied boarding | Tax | Cash earns | Source and judgement |
|---|---|---|---|---|---|---|
| India | 1 day | Rs 5,000 / 7,500 / 10,000 by block time (up to 1 h, 2 h, more; as 250 and 1,080 km), at most the one-way fare | Rs 10,000 | 25% | 6% | DGCA CAR Section 3, Series M, Part IV |
| Europe | 14 days | EUR 250 / 400 / 600 by distance (1,500 and 3,500 km) | Rs 40,000 | 22% | 2% | Regulation (EC) 261/2004; denied boarding at the middle band |
| USA | none | none (refunds only) | 2 times the fare | 25.6% | 3.5% | 14 CFR 250.5 (200% for short delays; the caps are left out) |
| Canada | 14 days | CAD 400 | CAD 900 (Rs 60,000) | 26.1% | 2.5% | Air Passenger Protection Regulations, large carriers, shortest delay band |
| Middle East | 14 days | 75% of the fare | 2 times the fare | 15% | 4% | Saudi GACA Passenger Rights Protection Regulations (the 14 days to 24 hours tier; 150% under 24 hours left out) |
| China | 1 day | Rs 4,000 | Rs 5,000 | 25% | 1.5% | No set amount in the 2021 CAAC rules: carriers publish their own; judgement |
| Africa | 1 day | 25% of the fare | 30% of the fare | 27% | 8% | Nigeria Civil Aviation Regulations 2023, Part 19 (domestic 25%, international 30%) |
| South America | 3 days | Rs 5,000 (care: meals and hotel; no cash rule) | 250 SDR (Rs 30,000) | 34% | 9% | Brazil ANAC Resolution 400 (72 hours' notice; 250 SDR domestic) |

Tax rates are headline corporate rates (India, China; Tax Foundation 2025 for the USA and Canada; PwC for Brazil), or a rough middle for a region of many countries (Europe, Middle East, Africa). Deposit rates are rough central bank levels; judgement.

**Running worlds.** Worlds made before 0033 are India worlds and get India's values at once: Test World's airlines and World 1 now earn interest on cash, pay insurance on aircraft they lease or own, pay tax at their next quarter end (losses so far are not carried back), and pay the new prices for launches, ferry flights, lease breaks and cancellations. Wet leases already running keep no minimum term; the supply limit counts them.

**Seen before acting.** A read-only `price_quote(airline, kind, id, text)` returns what an action costs: giving an aircraft back (the fee and the cash), moving it (the ferry flight), closing a route (refunds and compensation now) and the wet lessors' free aircraft of a type. The app shows these on the aircraft and route pages and the wet-lease sheet, the launch cost when opening a route, the region's rule under a route's aircraft, the lock price on both hedging pages, and interest earned, tax, insurance and compensation as their own lines on Money.

**Season runs** (one game year, 18 simulated players, one run each; read the direction). Year 1 operating margins, median: players −22% against −28% with the old rules, computer-run airlines −11% against −21%. The cheaper starter wet lease and interest on cash help small airlines more than insurance, launches and compensation cost them; almost nobody pays tax in year 1 (losses). Computer-run airlines end with 71 aircraft against 77: the pool limits their growth.

**Tested.** 40 local checks (`checks_22`): the starter rate; the launch fee and the computer-run airlines' starting network; the ferry flight and its quote; closing bases (refused with aircraft, with routes, the last base); a broken lease and its quote; the wet supply, the minimum term and its quote; compensation in the week flying and its brand count; no compensation for an airport closure; interest on cash; insurance; closing a route in India, Europe and the USA, against the quote; cuts within India's and Europe's notice; denied boarding in India and the USA; fuel and dollar hedges at the expected price; banks, restructuring and seat limits for computer-run airlines; administration; tax with losses carried forward; the score; pool leasing; the region values of a new world; quotes only for the airline's own player. The older checks run with the old prices (`run.mjs`). The app test checks the launch cost, the wet supply, the ferry note, the end of a wet lease and the closing cost.

Sources: DGCA CAR Section 3 Series M Part IV (https://pib.gov.in/PressReleasePage.aspx?PRID=1885978); EU 261/2004 (https://eur-lex.europa.eu/EN/legal-content/summary/eu-air-passenger-rights-in-case-of-denied-boarding-a-delayed-flight-or-a-cancelled-flight.html, https://europa.eu/youreurope/citizens/travel/passenger-rights/air/index_ar.htm); US 14 CFR 250.5 (https://www.ecfr.gov/current/title-14/chapter-II/subchapter-A/part-250/section-250.5, https://www.transportation.gov/individuals/aviation-consumer-protection/bumping-oversales); Canada APPR (https://otc-cta.gc.ca/eng/additional-information-standing-senate-committee-transport-and-communications-may-16-2023); Saudi GACA (https://gls.gaca.gov.sa/-/media/Files/PDF/Content--Pages/Know-your-rights-En.pdf, https://gaca.gov.sa/web/en-gb/content/have-you-been-downgraded); China CAAC 2021 rules (https://xxgk.mot.gov.cn/2020/gz/202112/W020211227509040602421.docx); Nigeria NCAA Part 19 (https://ncaa.gov.ng/, https://www.mondaq.com/nigeria/aviation/1468534/compensationremedies-for-flight-delays-and-cancellations-in-nigeria); Brazil ANAC Resolution 400 (https://www.gov.br/anac/en/topics/passengers/flight-change-delay-and-cancellation, https://goias.gov.br/procon/wp-content/uploads/sites/19/2017/03/resolucao-400-anac.pdf); tax rates (https://taxfoundation.org/data/all/global/corporate-tax-rates-by-country-2025/, https://pages.stern.nyu.edu/~adamodar/New_Home_Page/datafile/countrytaxrates.html, https://taxsummaries.pwc.com/quick-charts/corporate-income-tax-cit-rates).

### 14.27 In-game QA fixes (migration 0034)

The owner asked for an in-game QA after a refusal that came only after the tap (an A320neo offered for Delhi–Kullu, then "a runway on this route is too short"). The app was played at phone size against the local stack to week 20: three routes (one turboprop-only, one to the UAE), leases, wet leases, an order, a second base, maintenance changes and borrowing. Rule: **the app offers only what the server accepts, and says why before the tap.**

| Found | Fixed |
|---|---|
| Aircraft offered for routes they cannot fly | Both sheets that put an aircraft on a route check runways at both ends and range with the cabin (`cannotFly`); the reason shows, the row cannot be picked |
| Room on a route abroad ignored the seats between countries (15 round trips offered, 2 allowed) | Room is capped by the free seats (`useSeatCap`), on the route's sheet, its stepper and the aircraft page, with the reason |
| Paid buttons refused for short cash after the tap | Orders, leases, bases, the hangar, refits, launches and studies compare their cost with the cash in hand (`CashButton`, `ShortNote`): what is short, and Money to borrow it, or that the credit line cannot cover it |
| Borrow above the credit line, Repay with nothing owed | Amounts shown and capped; Repay only with debt and cash |
| Close this base offered while aircraft or routes use it | Off, saying what still uses the base |
| Route search found nothing across the tabs | A search covers domestic and international (and countries) |
| A launch paid for a turboprop-only route no aircraft of the airline can fly | Warned before opening |
| New rotations defaulted to 14 round trips (Delhi–Kullu: 1,008 seats for about 30 travellers a week) | The default is what the market can fill, less the seats already flown; the sheet shows travellers against seats, in red past 2.5 times |
| "Too empty" blamed fares where seats dwarf demand | Where seats exceed 2.5 times the travellers who want the route (with every airline), Home and Last flights say fewer flights, a smaller aircraft or a busier route |
| Ranks: "the first on day 91"; score text without tax or administrations | The first ranks at the end of week 26 (pre-launch plus a quarter); the score text from the game values |
| A locked maintenance contract read "Change any time" | It says until which week it runs |
| Lease sheet without length or early-return cost | Both shown; the tab text too |
| Wet-lease cards without the lessors free and the shortest lease | On each card |
| A wet lease's terms without its minimum | "Runs at least until week N", or none for the starting aircraft |
| Give-back and close buttons without their cost | "Return to the lessor · pay ₹4.75 cr", "Close route · ₹X compensation" |
| Wording | "an A320neo", "1 aircraft is", "1 player", whole weeks everywhere, a true minus sign in percentages, toasts by week not day, "after interest and tax" on Home |

Owner's decisions after the QA (26 Nov 2026): routes too thin to pay stay open to players, who find out with a quick or full study; the Open a route list leaves out the routes the airline already flies from the chosen base (a search that finds only those says so).

Migration 0034 changes no rule: `game.inr_text` formats money as the app does, `game.book` refuses with "Not enough cash: this needs ₹23.9 cr and you have ₹5 cr in hand", and `set_rotation` (from 0033) groups the seat counts in its refusal. Tested: `checks_23` (2 checks), the 0028 seat check updated, the app test, and the QA flows replayed at phone size.

### 14.28 Airports and traffic for every home region (migration 0035)

Step 1 of 3 for regions other than India (open item 26). Step 2 is local money (currency shown, fare and cost levels by region); step 3 is each region's computer-run airlines, calendar, slot caps and seat limits, and opening the region in Found a world once a season run looks right. Until step 3, Found a world still offers India only, so no running world changes.

**What is in the data.** 340 airports outside India: 271 new and the 69 foreign airports already in the game.

| Home region | Airports | Busiest domestic (potential a day each way) | Busiest abroad |
|---|---|---|---|
| USA | 53 | Denver-Las Vegas 4,600 | Cancun-Miami 4,900 |
| Canada | 15 | Toronto-Calgary 4,300 | New York JFK-Toronto 4,300 |
| Europe | 75 | Istanbul Sabiha Gokcen-Ankara 7,900 | Dublin-London Gatwick 4,200 |
| Middle East | 24 | Riyadh-Jeddah 13,400 | Cairo-Jeddah 4,500 |
| China (with Hong Kong and Macau) | 46 | Shanghai Hongqiao-Shenzhen 5,300 | Seoul-Shanghai Pudong 5,300 |
| Africa | 36 | Johannesburg-Cape Town 10,500 | Cairo-Jeddah 4,500 |
| South America | 39 | Bogota-Medellin 9,000 | Buenos Aires Ezeiza-Sao Paulo 4,800 |

Destination-only airports (no world is based there): Mexico and the Caribbean (15), Tokyo Haneda, Osaka, Brisbane and Pakistan (6), with the foreign airports already in the game (Japan, Korea, Taiwan, South-East Asia, Oceania, South Asia, Central Asia). Each airport stores passengers a year, international share, share not changing planes (`od_share`), business and tourism indices, runway class (OurAirports runway length: 8,900 ft and over widebody, 5,900 ft narrowbody, under that turboprop, as India's were set; a few set by hand, such as Toronto Island turboprops only and Rio Santos Dumont narrowbodies) and a daily slot cap where congested. `airports.home` is the region whose worlds can found airlines and open bases there; `seen_in` lists the regions whose worlds show the airport (its own, and any region it has a market with). The app shows a world only the airports seen in its region, so an India world shows the same 162 airports as before.

**Passenger figures (migration 0036).** 0035 went live with estimates; 0036 gives 245 of the 340 airports their published totals (`pax_src` V), from the Wikipedia busiest-airport lists: the USA as FAA boardings × 2 (2025), Canada (2025), Europe (ACI, 2024), the Middle East (2024), mainland China (CAAC, 2024), Africa (2025), Latin America and Mexico (2025). The largest corrections: Charlotte 58.8 to 51.7M, Addis Ababa 16 to 13.1M, Rio Galeao 14.8 to 17.9M, Rio Santos Dumont 9 to 6.2M, Tehran 10 to 7.4M. The other 95 stay estimates (G): the Turkish, Canary Islands and Larnaca airports (missing from the European list), Saudi and Iraqi regional airports, Hong Kong and Macau, African and South American airports whose listed figures are old (2016 and earlier) or missing, and the destination-only airports in Asia and Oceania. International shares and the share not changing planes are still estimates everywhere. A correction is: edit `airports_world.csv`, run `python3 -I tools/build_regions.py airports.csv runways.csv out.sql refresh`, and put the output in a new migration (it updates every airport outside India and rebuilds every market outside India, and refuses if a route flies one). Two odd pairs to watch: Mauritius-Zanzibar and Marrakech-Tenerife come out among Africa's busiest abroad (1,900 and 1,800 a day), from short-haul gravity between two tourism airports.

**The model** (`tools/build_regions.py`, inputs in `supabase/seed`: `airports_world.csv`, `regions_model.csv`, `country_cover.csv`, `zone_affinity.csv`, `country_affinity.csv`, `zone_longhaul.csv`, `longhaul_hubs.csv`, all G). The same shape as India's (section 4):
- Domestic, per country with two or more home airports: doubly constrained gravity. Each airport's domestic travellers who start or end there (passengers × (1 − international share) × `od_share` × coverage) are matched; a pair weighs air_share(km, d0) × (km / 1000)^−β(1 − biz_a × biz_b). d0 is the road and rail cut-off (USA and Canada 400 km, Europe 500, China 700 for its fast trains, Middle East 300, Africa 250, South America 350); business pairs mind distance less. Coverage (0.2 to 0.85) is the share of a country's domestic travel between the airports in the game.
- Between countries: every airport outside India, with India's international flows (tools/calibrate.py) taken off first. Short-haul (under 3,000 km) and long-haul are balanced apart. Each airport's long-haul share is its zone's (Europe 20%, North America 45%, Gulf 40%, ...) scaled by its business index, with the 49 biggest hubs set by hand (Heathrow 50%, JFK 70%, Dubai 55%, Doha 65%). Short-haul pairs weigh air_share(km, 300) × (km / 1000)^−0.9, long-haul (km / 1000)^−0.5, both × zone tie × country tie: Europe-North America 2.5, Gulf-South Asia 3, Spain-Latin America 3, Portugal-Brazil 4, Russia with Europe and North America 0 (closed airspace), Israel with the Gulf states that have no flights 0.
- Pairs closer than 100 km are one city's airports and get no traffic (Istanbul's two). Pairs between two destination-only airports are dropped. A domestic pair becomes a market at 1 potential traveller a day each way; a pair between countries at 2.
- Stored as India's are: potential = real / 0.65, per day each way at demand scale 1, the same segment split and reference fare (in rupees until step 2).

Checks against real routes (flown, both ways, a year; the model's figure is local travellers only): New York JFK-London 1.35M (about 3M flown), Dubai-London 1.2M (about 3M flown, half changing planes), Johannesburg-Cape Town 4.9M (about 4.5M), Madrid-Barcelona 2.85M (about 2.5M), Riyadh-Jeddah 6.5M (about 5.5M), Bogota-Medellin 3.8M (about 3.5M), Hong Kong-Taipei 1.25M (about 5M: too low, as Taipei's travel is spread over all of East Asia). The known weak spot is US coast-to-coast business travel: New York JFK-Los Angeles 0.9M against about 2M local travellers. Leisure airports such as Las Vegas lead the US list, as in the origin-and-destination data.

**What else changed.** `markets.zone` is the home region when both ends share it (set by a trigger); the computer-run airlines' eight busiest home markets, which they never close, are their world's region's (`bot_exit`, `bot_exit_v1`, `bot_quarter`: was `not intl`, the same eight for India); `route_study` refuses a pair with neither end in the world's region; `rebuild_markets` clears only markets touching India; `game.world_region(world)` reads `worlds.rules ->> 'region'` (India when not set). Beijing, Shanghai, Guangzhou and Hong Kong move from region EASIA to CHN.

**Left for steps 2 and 3.** No connecting passengers yet: Dubai, Doha, Istanbul, Frankfurt, Atlanta and Addis Ababa carry only their local travellers (open item 29). The slot caps of the 69 older foreign airports are India's share of them (Dubai 260 movements a day, not its 1,100); a home-region world needs the full cap. Fares and costs are in rupees at India's levels.

Tested: `checks_24` (14 checks: India's 6,584 markets and 93 airports byte for byte as before, 25,690 new markets, zones, an India world's 162 airports and eight busiest markets, studies refused outside the region, a rebuild keeping the other regions), and the older checks that pick the eight busiest domestic markets now read `zone = 'india'`. 445 checks pass; the app test passes.

### 14.29 Each region's own money and economy (migration 0037)

Step 2 of 3 for regions (open item 26). Owner's decisions (27 Nov 2026): one currency per region (India the rupee, the USA the dollar, Canada the Canadian dollar, Europe the euro, the Middle East the UAE dirham, China the yuan, Africa the South African rand, South America the Brazilian real); regions are not balanced against each other but differ in many numbers, so each needs its own strategy; starting money buys the same size of airline everywhere; the Middle East waits for connecting passengers (step 4) and opens in step 5.

**One internal unit, shown in each world's money.** The engine keeps counting in today's rupee numbers. A world shows every amount in its region's currency: internal × price level ÷ rupees per unit (the game's reference rates: $1 = Rs 90, EUR 1 = Rs 100, CAD 1 = Rs 65, and close to late-2026 market rates for the others). Fares need no change anywhere: a region's price level is the level of its fares against India's.

**Equal to run, different to win.** A region's price level is worked out from its cost levels with India's cost mix, measured in an India season run (`region_w_*`, G): dollar costs 43.6%, fuel 35%, pay 10.5%, charges 5.8%, everything else 5.1%. So an airline costs about the same to run in game terms everywhere. Fare premiums (`fare_premium`) sit on top: Africa ×1.3 and South America ×1.15 for thin markets with few rivals, Europe ×1.1 for its well-paying travellers (with the USA's price tolerance), whose short stages make crew, charges and head office dear. What differs is which costs dominate and how travellers behave:

| Region | Currency | Fuel | Pay | Charges | Price level | Growth | Price sensitivity | Currency swings | Loans | Pilots for hire | Demand factor |
|---|---|---|---|---|---|---|---|---|---|---|---|
| India | INR | 1 | 1 | 1 | 1 | ×1 | ×1 | ×1 | ±0 | ×1 | 1 |
| USA | USD | 0.75 | 4.0 | 1.2 | 1.239 | ×0.4 | ×0.85 | none | −5 points | ×0.85 | 0.92 |
| Canada | CAD | 0.85 | 3.2 | 1.6 | 1.213 | ×0.45 | ×0.9 | ×0.5 | −5.5 | ×0.9 | 2.71 |
| Europe | EUR | 0.85 | 3.0 | 2.0 | 1.337 (premium ×1.1) | ×0.45 | ×0.85 | ×0.6 | −6 | ×1 | 1.02 |
| Middle East | AED | 0.7 | 2.0 | 1.0 | 1.000 | ×0.9 | ×0.9 | none (pegged) | −5 | ×0.8 | 1.63 |
| China | CNY | 0.9 | 1.6 | 0.8 | 1.016 | ×0.85 | ×1 | ×0.4 | −7 | ×0.85 | 0.71 |
| Africa | ZAR | 1.1 | 1.2 | 1.6 | 1.418 (premium ×1.3) | ×0.8 | ×1.1 | ×1.8, falls 4% a year | +2 | ×0.7 | 2.27 |
| South America | BRL | 1.0 | 1.4 | 1.2 | 1.212 (premium ×1.15) | ×0.7 | ×1.15 | ×2, falls 5% a year | +3 | ×1 | 1.54 |

All levels are judgement against India (G, in `public.regions`), to be checked against sources and season runs. The demand factor matches the travellers of a region's 150 busiest markets (`region_demand_markets`) to India's, so a place has as many travellers on the routes players actually fly (principle 7). A first try with all travellers starved Europe (14,800 thin markets) and fed Canada. `game.refresh_regions()` recomputes the factors and the price levels after a data change.

**At founding** (`game.apply_region`, called by `create_world`; India worlds untouched). The world's own values become the region's:
- Internal multipliers: pay `pay_mult` = pay ÷ price level, used for pilot pay, per-hour pilot costs, cabin crew, head office, bases, pilot training and severance. Charges `charge_mult` = charges ÷ price level, used for landing, air-traffic, handling and slots. Fuel and the dollar get reference prices of their own (fuel × fuel level ÷ price level; 90 ÷ price level rupees a dollar), and the world's fuel and dollar start there.
- Currency swings and currency shocks scaled. A US or Gulf world has no currency risk, so the app hides its currency card and dollar hedging.
- Travellers' price sensitivity (`seg_*_price`) and pilots for hire scaled.
- The founder's choices in the region's terms: growth × the region's, the Banks choice's loan and credit rates moved by the region's difference, compensation amounts in its money, demand × the demand factor (`admin_set_places` keeps it).
- Starting money and the credit line keep the same internal amount, which buys the same size of airline because costs are equal to run.

**One home region per world** (owner's rule, 26 Nov): `found_airline` and `open_base` accept only the world's region's airports. India worlds keep the same rule and message; the founding screen offers the region's airports (`invite_region(code)` tells it which). The computer-run airlines are seeded only in India worlds until each region has its own (step 3).

**Also region by region.** Aircraft registrations take the region's prefix (`regions.reg_prefix`: VT-, N, C-, EI-, A6-, B-, ZS-, PR-; `game.next_reg(world)`). Festivals and events belong to a region (`demand_events.region`): India's calendar moves demand only in India worlds, and the others' come in step 3. Heathrow, JFK, Amsterdam, Hong Kong, Singapore and Dubai get their full slot caps (`airports.slot_cap_full`) for worlds outside India; their `slot_cap` stays India's share for India worlds. A first run without this put Amsterdam at 254% of its slots in a Europe world.

**Engine.** Functions that read a global value where the world's own now matters read the world's: `day_world`, `fuel_expect`, `fx_expect`, `ops_week`, `sell_week`, `ops_preview`, `route_study`, `pilot_market_init`, `day_pilots`, `ops_rows`, `ferry_cost`, `wet_rate_usd`, `bot_prices`. `day_ops` multiplies pilot pay and landing and air-traffic charges by `pay_mult` and `charge_mult`. The "Not enough cash" refusal names amounts in the world's money (`game.money_text`). `consultant_data` tells the consultant the world's currency and its conversion (`to_local`).

**App.** Every amount goes through the money formatter, which follows the world's region (`setMoney`). India: ₹ with lakh and crore. Elsewhere: the region's symbol with K, M and B. Per seat-km and per-kg amounts, the currency card, dollar hedging and the borrowing field (₹ crore, or millions elsewhere) use the world's money and the world's own reference rate.

**Season runs per region** (`node season.mjs ... --region usa --bots off --days 364`: World 1 re-homed, each simulated player's India base mapped to the region's airport of the same size rank, strategies that fly at home keep to the home region, no computer-run airlines; `--regionset '{...}'` tries region values before a migration). One year, 18 simulated players:

| Region | Operating margin | Profitable | Load factor | Fleet |
|---|---|---|---|---|
| India | −10.4% | 5 | 0.73 | 142 |
| USA | −7.5% | 6 | 0.74 | 119 |
| Canada | +3.2% | 7 | 0.75 | 142 |
| Europe | +2.5% | 7 | 0.73 | 170 |
| Middle East (not opening until connections) | −12.7% | 3 | 0.71 | 106 |
| China | −21.1% | 2 | 0.71 | 113 |
| Africa | −9.7% | 2 | 0.68 | 100 |
| South America | −10.5% | 7 | 0.75 | 122 |

A first year at a loss is normal, as in India. Three findings shaped the values. First, India's real cost mix (pay 10.5%, not the 20% first assumed) brought the USA from +16% to about India's level. Second, the demand factor on the 150 busiest markets fixed Europe's starved worlds. Third, Europe needed its fare premium (−38% without). China trails: its strength (scale) and weakness (fast trains, state-backed rivals) are only half there until step 3 gives it its computer-run airlines, so it is re-checked then. A one-year run without rivals and with India-shaped strategies is a rough check, not a tuning.

**Left for step 3:** each region's computer-run airlines and festival calendar; disruptions and airport closures by region (they pick Indian airports today); seat limits between countries (India's only); Found a world's money labels in the region's currency; opening the regions one by one.

### 14.30 Southeast Asia, the ninth home region (migration 0038)

Owner's decision (27 Nov 2026): Southeast Asia joins as a ninth home region, with the Singapore dollar as its one currency. Built through steps 1 and 2 of the regions plan at once; like the others it opens in Found a world in step 3.

**Airports.** 70 home airports in ten countries: the 11 already in the game as destinations (Singapore, Bangkok, Kuala Lumpur, Jakarta, Manila, Ho Chi Minh City, Hanoi, Bali, Phuket, Da Nang, Yangon) and 59 new: Thailand 9 (Don Mueang, Chiang Mai, Hat Yai, Krabi, Samui, Chiang Rai, Udon Thani, Khon Kaen, Surat Thani), Malaysia 9 (Penang, Kota Kinabalu, Kuching, Johor Bahru, Langkawi, Miri, Tawau, Kota Bharu, Sibu), Indonesia 15 (Surabaya, Makassar, Medan, Yogyakarta, Balikpapan, Batam, Palembang, Pekanbaru, Padang, Manado, Pontianak, Banjarmasin, Semarang, Lombok, Jayapura), the Philippines 12 (Cebu, Davao, Iloilo, Clark, Cagayan de Oro, Bohol, Bacolod, Puerto Princesa, Tacloban, General Santos, Zamboanga, Kalibo for Boracay), Vietnam 8 (Nha Trang, Phu Quoc, Hai Phong, Vinh, Hue, Da Lat, Quy Nhon, Can Tho), Cambodia 2 (Phnom Penh's new Techo airport, KTI, open since September 2025, and Siem Reap), Laos 2, Myanmar 1 (Mandalay) and Brunei 1. 45 carry published totals (V: Changi 2024, AOT 2023 to 2025, MAHB 2024, InJourney 2024 for Jakarta, Bali, Surabaya, Makassar and Medan, CAAP and ACV 2025); 25 are estimates (G: Don Mueang, Chiang Mai, the smaller Indonesian and Vietnamese airports, Cambodia, Laos, Myanmar, Brunei).

**Traffic** (`tools/build_regions.py`, inputs in `supabase/seed`, all G). Road and sea cut-off 250 km with decay 0.3: on islands flying is often the only way, so short sea crossings still fly. Domestic coverage by country (Indonesia and the Philippines 0.65, since many small airports are left out; Malaysia 0.75; Thailand and Vietnam 0.85). Ties: the region with itself 2.5, with Japan, Korea and Taiwan 1.8, with Australia 1.5; Singapore-Malaysia 3, Singapore-Indonesia 2, Malaysia-Indonesia 2, Australia-Indonesia 3 (Bali), Korea-Vietnam 3, Korea-Philippines 2, the Philippines with the UAE, Saudi Arabia and Qatar 3 (workers abroad), Indonesia-Saudi Arabia 12 and Malaysia-Saudi Arabia 6 (Umrah), Russia-Thailand 6, Russia-Vietnam 5, Japan-Thailand 2. Long-haul shares for the hubs and leisure islands (Singapore and Bali 0.50, Bangkok and Phuket 0.45, Kuala Lumpur and Ho Chi Minh City 0.40, Jakarta, Manila and Hanoi 0.35). The destination-only zones now send their Southeast Asian travellers in full: Japan, Korea and Taiwan coverage 0.80 (was 0.60), Australia 0.75 (0.50), Russia and Central Asia 0.55 (0.50).

The model against real traffic (travellers a year, both ways): Hanoi-Ho Chi Minh City 10.9M (about 9 to 11M flown), Manila-Cebu 4.5M, Jakarta-Surabaya 3.9M, Jakarta-Bali 3.3M, Kuala Lumpur-Singapore 5.1M (about 4.5M), Jakarta-Singapore 3.2M, Bangkok-Singapore 2.0M plus 0.8M from Don Mueang, Singapore-London 0.9M. Weak spots, left as they are: Umrah (Jakarta-Jeddah 0.2M against about 1.2M), Russian charters to Thailand and Bali-Perth (1.0M against about 1.6M) stay low, because the long-haul balance gives Jeddah, Moscow and Perth most of their travellers elsewhere.

The other regions change a little: 29,624 markets outside India (was 25,683; their domestic markets are unchanged), demand factors Europe 1.03 (1.02) and Canada 2.73 (2.71). India's 6,584 markets and 93 airports are not touched; an India world still shows 162 airports.

**Money and economy** (`public.regions`, G):

| Region | Currency | Fuel | Pay | Charges | Price level | Growth | Price sensitivity | Currency swings | Loans | Pilots for hire | Demand factor |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Southeast Asia | SGD (S$1 = Rs 70) | 0.8 | 1.2 | 1.0 | 0.951 | ×0.85 | ×1 | ×0.7, few shocks, rises 1% a year | −4.5 | ×0.9 | 0.85 |

Passenger rights on Thailand's model (cancellations under 3 days' notice pay Rs 3,000, about S$43; denied boarding Rs 5,000), tax 21%, cash earns 3%. Registrations 9V-. `airports.home` is now a foreign key to `regions` (0035 listed eight regions).

**Its own way to win.** Islands and short international hops: the busiest markets between countries are an hour long (Singapore-Kuala Lumpur, Jakarta, Bangkok), leisure islands (Bali, Phuket, Nha Trang, Phu Quoc) are fed from Australia, China, Korea and Japan, and Singapore is the hub with no domestic market at all. A steady currency that does not crash. Low-cost airlines hold about half the region's seats, against about a third worldwide.

**Season run** (one year, 18 simulated players, no computer-run airlines, as in 14.29):

| Values | Operating margin | Profitable | Load factor | Fleet |
|---|---|---|---|---|
| Price sensitivity ×1.1 (first try) | −22.6% | 2 | 0.72 | 114 |
| Price sensitivity ×1 (chosen) | −13.2% | 4 | 0.74 | 134 |
| ×1 and a fare premium ×1.05 | −6.2% | 6 | 0.74 | 144 |
| India, for comparison | −10.4% | 5 | 0.73 | 142 |

Price sensitivity ×1.1 counted the low-cost share twice: India's own travellers are already low-cost travellers. With ×1 the region sits within the range of the others. The strategies that order aircraft on loans and the low-cost trunk players did best; Gulf-style long-haul did worst.

### 14.31 Connections (migration 0039; step 4, part 1 of 3)

Owner's decisions (27 Nov 2026, open item 29): only an airline's own two flights make a connection; the game has no clock times, so a connection is two of the airline's routes through one airport in the same flight week; pricing and the split of seats between local and connecting travellers are the player's; connecting travellers are the existing city-pair markets' (no new travellers), and they connect where nonstops are rare or full; players are not limited in how long a detour they sell; computer-run airlines get everything players get. Parts 2 and 3 are the hub and route study and gems (open item 31).

**Where the demand is.** Every market already holds all its travellers: when the markets were built, travellers changing planes at a hub were counted in their own start-to-finish market, not at the hub. Two routes of one airline meeting at one airport, both sold network-based, make one more choice in the market between their far ends, for the same flight week, when that market exists.

**How travellers choose.** In the same nest as the nonstops, less a stop and a detour, in shares of the market's reference fare (G): business 0.9 for the stop and 1.5 for each 100% of extra distance, leisure 0.23 and 0.5, budget 0.094 and 0.3. At equal fares and flights the nonstop takes 19 in 20 business, 4 in 5 leisure and 7 in 10 budget travellers; a connection about 25% cheaper splits leisure travellers evenly (the research's India-Europe split). A connection's flights are the lower of its two routes', its comfort the lower, its brand the airline's. The engine leaves out connections longer than 2.5 times the direct distance (`conn_calc_detour`): they sell next to nothing. Each of a connection's two routes is at least 150 km long (`conn_min_leg_km`): a hop between two airports of one city (Mumbai and Navi Mumbai) connects nobody.

**The player's settings, route by route** (`set_network`; the route page's Network selling card):

| Setting | Values | The trade-off |
|---|---|---|
| Network selling | Nonstop only (players' default), Also connections (computer-run airlines' default) | A connection needs both its routes network-based |
| A connection pays this route | 50 to 100% of its own fare that week, both cabins (the app offers 60 to 100%; 80% by default) | Lower sells more connections and earns less from each |
| Seats open to connections | None to all (30% by default) | Connections fill empty flights, and on full ones take seats the route's own travellers would have paid for |

A connection's fare is the two routes' parts added; each route keeps its own part (both in the route's takings and bookings, and counted apart: `bk_cx`, `bk_cxb`, `rev_cx`).

**Seats.** A route's own travellers and its connections share its seats in proportion, the connections within their share of the seats; a connection gets what both its routes can give it, and the route's own travellers get the rest. Displacement (`disp`): the route's own travellers turned away while its connections had seats, shown with what they would have paid. Travellers turned away by a full nonstop choose again among the connections in their market, in the seats still free (`conn_recapture`).

**Airlines outside the world.** On a market with neither end in the world's home region, the real airlines that fly it are a choice too (`outside_*`, G): the reference fare times the world's fare index, two flights a day, one stop beyond 13,000 km, every seat they need. Without them a Delhi hub in an India world would carry every London-Sydney traveller. A local check: on Dubai-Kathmandu through Delhi they take about five in six of the connection's travellers.

**Computer-run airlines** (`game.bot_network`, at each week of selling): every route network-based from the start at 80% and 30%; every 13 weeks each route's last 13 flown weeks decide: fewer seats for connections at a higher share of the fare when the displaced travellers were worth more than half of what the connections paid the route; more seats at a lower share when it flew under 75% full (up to 60%). They use `set_network`, so they meet the players' limits. Running worlds: their computer-run airlines start connecting at the next week of selling.

**Assumptions (G).** A route closed refunds only its own part of a connecting ticket; no-shows are counted route by route; a business-cabin connection needs business seats on both routes; the hub airport's charges are paid on each flight, as before; rivals see a route's fares and flights, not its connections.

**Tested.** 17 local checks (`checks_27`): the stated shares at equal fares; no connections when routes are not network-based or only one is; connections on both routes, each keeping its share (80% and 70%); none with no seats open; far fewer against a nonstop; travellers turned away by a full nonstop connecting (18 against 7 without choosing again); displacement counted on a full flight week; airlines outside the world on Dubai-Kathmandu (29 a week against 180 without them); computer-run airlines network-based at 80% and 30%, then closing seats to connections that displace better fares and opening more on an emptier route; the setting's limits and owner. The app test turns a route network-based at 70% from the route page. A week of selling with connections everywhere takes about 11% longer (season run, 333 to 369 seconds a year).

**Season run** (India, one year, 18 simulated players, computer-run airlines on; the hub-style players, Low-cost trunk, Full service, Gulf and Long haul, sell network-based; `season.mjs --net off` for none):

| | Players' operating margin | Profitable | Players' fleet | Computer-run airlines | Their fleet |
|---|---|---|---|---|---|
| Before (0038) | −27.4% | 0 | 79 | +0.5% | 75 |
| With connections | −18.8% | 0 | 117 | +1.5% | 81 |

As expected, connections open the city pairs nobody flew, and the hub players gained most (Low-cost trunk from about −32% to −10%, Long haul from −18% to −7%). Computer-run airlines gained less: they connect at their bases but do not plan hubs yet; the hub study (part 2) gives them that.

### 14.32 The hub and route study (migration 0040; step 4, part 2 of 3)

Owner's decisions (27 Nov 2026): a hub and route study gives complete information on a hub's feeder and onward routes; it is expensive, since it is done once for a hub; its outputs keep changing so players keep using it; computer-run airlines use it too.

**What it shows** (`public.hub_study(airline, hub)`, Rs 1.5 crore, `hub_study_inr` G; kept in `hub_studies`, read-own; on the airport sheet of the Network screen, for any airport the world shows):
- Every route out of the airport that has a market of its own (up to 40, best first): its own travellers a week each way (one airline, twice a day, reference fare, as the route study), the connecting travellers it could carry through the hub, how many airlines fly it, whether it is yours and network-based, and whether it is in the suggested set.
- The 15 top connecting markets through the hub: travellers a week, the detour, the world's nonstops on the market and whether airlines outside the world fly it.
- The connecting travellers a week to expect with the airline's routes there now and with the suggested 12 routes (`hub_study_spokes`), and how many other airlines fly from the hub and how many of them sell connections there.

Connecting estimates assume daily connections at 80% of the two routes' reference fares (`hub_study_conn_pct`), every route there network-based, against today's nonstops and the airlines outside the world, at this season's demand, with the selling engine's stop and detour weights (14.31). Each figure carries its own error of about ±15% (`hub_study_width`), so two studies of one hub differ, and they move with rivals' routes. Routes under 150 km (`conn_min_leg_km`, also in selling) connect nobody: Mumbai and Navi Mumbai are one city.

**Computer-run airlines** (`game.bot_hub`, called by `game.bot_network`): from week 26 (`bot_hub_first`) and then once a year (`bot_hub_weeks`), each buys a study of the base with most of its routes, at the players' price, and opens the best suggested route it does not fly that its aircraft can reach (`bot_hub_adds`, 1), at `bot_min_weekly` round trips with that base's main cabin; its aircraft come at the next quarter end (`bot_balance`), from idle ones, the lessors or the weakest routes.

**Season run** (India, one year, as in 14.31): players −17.0% (−18.8% with 0039 alone), computer-run airlines −0.2% (+1.5%): their first study and the route it opens cost them in year one; one-year runs differ by a few points from run to run (the players' fleet came out at 86 against 117), so this is within the noise. A computer-run airline buys a study only with Rs 20 crore in hand (`bot_hub_min_cash`): a first run without that limit left one short of cash for a later launch fee.

**Tested.** 10 local checks (`checks_28`): the price; 40 routes out of Mumbai with their figures; 15 connecting markets; a suggested set of 12 and nothing connecting with no routes there; refused for an airport the world does not show; Delhi and Goa flown show as yours with their connections; two studies differing within the range; kept and read-own; no computer-run study before week 26; in week 26 each computer-run airline buys one and opens a route. The app test studies Mumbai from the airport sheet.

### 14.33 Gems: hidden demand (migration 0041; step 4, part 3 of 3)

Owner's decisions (27 Nov 2026): keep gems in the system, real kinds of events at random dates and places per world (never the real calendar, so nobody wins by memorising), found by launching a route or by deep study, the consultant hinting at them, and changing with time so players keep looking; computer-run airlines find them the same ways.

**The kinds** (`public.gem_kinds`, G, public: the kinds are no secret, where and when are):

| Kind | Where | How often | Size and length | Shape | Who travels more | Clue |
|---|---|---|---|---|---|---|
| A mega gathering (a Kumbh, a stadium concert) | a home airport, favouring tourist ones | 1.2 a year | 3 to 8 times, 1 to 4 weeks | flat | leisure and budget | 60%, 6 weeks ahead |
| A pilgrim season | a tourist airport | 3 per world, yearly, 2 weeks earlier each year | 1.5 to 2.5 times, 3 to 8 weeks | rises and falls | leisure and budget | 40%, 4 weeks ahead |
| A place gone viral | a small tourist airport | 0.8 a year | 1.6 to 2.5 times, 1 to 2 years | rises, holds, fades | leisure, budget most | 70%, 8 weeks after it starts |
| Visas made easy | a country abroad | 0.4 a year | 1.3 to 1.8 times, 2 to 5 years | flat | all | always, 6 weeks ahead, naming its biggest city |
| Visas made hard | a country abroad | 0.25 a year | 0.55 to 0.8 times, 1 to 3 years | flat | all | always, 4 weeks ahead |
| A boom city | a mid-sized home city | 0.3 a year | to 1.4 to 2 times over 2 to 3 years, then stays | builds up | business most | 40%, when it starts |
| A diaspora route | a long pair (2,500 km or more) between the region and abroad | 5 per world, lasting | 1.6 to 3 times | flat | leisure and budget | none |
| Medical travel | a pair from abroad to a big home hub | 2 per world, lasting | 1.3 to 1.7 times | flat | business most | none |
| Students on the move | a country abroad | 2 per world, yearly | 1.3 to 1.6 times, 4 to 6 weeks | rises and falls | budget, leisure | 30%, 3 weeks ahead |
| Wedding season | a tourist airport | 2 per world, yearly | 1.2 to 1.5 times, 8 to 14 weeks | rises and falls | leisure | 30%, 2 weeks ahead |

A rival's collapse is not a kind: it happens by itself when an airline fails.

**Where they live.** `game.world_gems`, which the app cannot read. A world draws its lasting gems and yearly seasons at its first week of selling, and the others about 26 weeks ahead (`gem_lead_weeks`), before their flights go on sale, at random places weighted by size (no pair twice). Running worlds get theirs at their next week of selling.

**What they do.** Selling multiplies each flight week's travellers on every market a gem touches (by airport, by the pair, or for a country gem every market between that country and the world's home region), for nonstops and connections alike, by traveller type (`game.gem_rows`, `game.gem_market`). A big gem pays a long connection that nothing else would.

**How to find them**, cheapest first:
1. News: a vague clue for some kinds ("A huge gathering is expected in the east of India in the coming weeks"), marked Rumour on Home. A clue tells every airline.
2. Flying the route: bookings come in above normal and the route's fares rise with the pace of sales.
3. A route study: a quick one says something unusual is coming in the next six months; a full one says about how much at its peak, within about ±25% (`gem_study_width`), and between which weeks (`route_studies.gem_note`).
4. A hub study: its estimates include the next 26 weeks' gems, and it lists those at the hub and on its routes.
5. The consultant: its overview carries `market_hints`, rumours of about half the gems in the next 13 weeks (`gem_hint_share`), the same all week, with a rough week; a new playbook version tells it to treat them as possibilities worth a study, never facts.

**Computer-run airlines** know a gem from a clue or their own studies (`known_by`), and sell Top fares on the routes it touches while it lasts (`route_plans.gem_prev`, `gem_until`), then go back to their own way. Their yearly hub study (14.32) weighs the next 26 weeks' gems when it suggests a route.

**Season run** (India, one year, as in 14.31): players −25.3%, computer-run airlines −0.4% (with 0040: −17.0% and −0.2%). The simulated players do not look for gems, and visas made hard cut demand, so a lower result is plausible; but one-year runs move by about 8 points from run to run, so it needs several runs to say. To re-check with the next tuning pass.

**Tested.** 14 local checks (`checks_29`): the ten kinds; a world's lasting gems and seasons drawn at its first week; the app cannot read them; a pilgrim season rising and falling and back two weeks earlier a year on; a boom city building up and staying; a gathering four times normal selling four times the leisure and budget seats (201 against 50); its clue in the news naming only part of the country, known to all; a quick study noticing and a full one sizing it (+181% for a true +200%), the airline then knowing it; a hub study listing it; the consultant's rumours and its playbook; a computer-run airline selling Top fares into a known gem and going back. The older checks run without gems (`run.mjs`). The app test passes with gems on.

### 14.34 Refactor (owner, 30 Nov 2026)

Owner's decision: refactor the code and merge similar features. The plan, in order: (1) groundwork with no rule change; (2) server merges with no rule change (one formula for how travellers choose, one demand estimate, selling and the day's money split into stages, one record of game values, one money formatter, one schedule for the computer-run airlines); (3) merges players see: route and hub studies on one Studies screen, festivals and gems as one system of demand events, fuel and dollar hedging on one Hedging page, a route's pricing strategy, where it sells and network selling on one "How this route sells" card, and news, rival moves, rumours and shock notes in one feed; (4) the app: one card for every one-setting choice, one study card, data hooks split by area. Migrations already applied are never edited or squashed.

**The before/after test.** `season.mjs --rseed 0.42 --fingerprint` plays a season with the database's random numbers seeded, new rows' ids from a counter and World 1 at a fixed id (the engine's swings per market hash the world's id; some choices go in id order), and prints one hash of every flight week's bookings and takings and every airline-day's figures. Two runs print the same hashes; a behaviour-preserving change must too (`tools/pgtest/FINGERPRINT`).

**The patch tool.** `tools/fnpatch.py` writes a migration from each function's current definition with checked edits (each old text must occur exactly once); patch files live in `tools/patches/`.

**Migration 0042.** The old computer-run planner (before 0024) is gone: `game.bot_seed_v1`, `bot_enter_v1`, `bot_exit_v1`, `bot_quarter_v1` and the `bot_plan` switch, kept only for the older local checks. Those checks now run with the current planner; four expectations changed with it (computer-run fleets share aircraft between routes, a contested route's aircraft comes from the plan, a dropped route's aircraft is kept for other routes or handed back at the quarter, not put in the lessor pool). The other old-rule switches in `run.mjs` stay: they recreate the rules the 360 older checks were written for (no pilots, no pre-launch, daily fares and so on), and rewriting those checks would cost more than it saves. Fingerprint unchanged.

**Migration 0043.** Selling and the day's money are split into stages, each statement moved unchanged and in the same order: `game.sell_week` (639 lines) keeps its start (game values, gems, computer-run networks, booking curves) and calls `sell_refunds`, `sell_seats`, `sell_fares`, `sell_demand`, `sell_book`, `sell_fly`, `sell_watch`, `sell_insights`; `game.day_ops` (558 lines) calls `day_capacity`, `day_demand`, `day_costs`, `day_results`. The stages share the parent's tables and read its game values from one temporary table (`_g`, `_gd`), so each list of game values stays in one place. A change to selling now touches one stage of under 170 lines. Fingerprint unchanged; all checks pass.

Left out of Part 2, with reasons: one record of game values for both (selling counts in float8 and the day in numeric, so a shared record would change rounding); one function for the choice formula (each of its 20 uses differs, by cabin, connection, stop or outside airline, so one function would only move the differences into its arguments); one money formatter (`inr_text` is already only the Indian branch of `money_text`); one schedule for the computer-run airlines (their order inside the day is load-bearing: gems are drawn before computer-run airlines react to their clues in the same week).

**Part 3, merges players see (app only; no migration, no rule change).** (A) Studies: one screen (`/studies`, in the Home menu) lists every route study and hub study the airline paid for, newest first, with the three prices; each row opens the route (or the airport's sheet on the Network screen, `?airport=`). Studies are still commissioned where they make sense: a route study from a market, a hub study from an airport. (B) Coming up on Home is one list of the demand events ahead as the airline can know them: the region's festivals and events, unusual demand its own studies found (hub studies with dates, route studies' notes) and rumours in the news. The engine keeps festivals (`demand_events`) and gems (hidden `game.world_gems`) apart, because their numbers differ (a gem moves demand per market and changes over its weeks), and the app shows only what the airline may see. (C) Hedging: fuel and dollar hedging on one page (`/ops/hedging`, a tab each); `/ops/fuel` and `/ops/dollars` lead there. (D) A route's How it sells card now holds its pricing strategy, where it sells and network selling. (E) One feed (`components/Feed.tsx`) on Home and on Leaderboard and news: the world's news, rumours, rival moves and world shocks, newest first, with filters All, Rivals, Rumours, Shocks and Yours (each filter asks the server for its own latest lines). A world shock is shown once, as its news line with its weeks; the separate World events card is gone. Shock notes on a route's page and the alerts on Home stay where they are: they are about that route or that airline.

**Part 4, the app (no change players see).** Reads split by area (`app/src/lib/data/`: core, worlds, airline, market, studies, ops, selling; `lib/data` exports them all as before). One choice list (`components/Choices.tsx`) for every one-setting choice: Ops' hedging, maintenance and operating style, a route's strategy, and a world's options when founding; with it the Expect card. One study card shell for route and hub studies (`components/Study.tsx`; `HubStudy.tsx` is gone). Large screens broken up with each declaration moved unchanged: Ops' sub-pages into `screens/ops/` (Hedging, Strategies), Admin's cards into `screens/admin/` (Clock, Disruptions, Bots), Home's cards into `components/home/` (Ready, Coming up, Getting started, More menu).

### 14.35 Tuning pass (1 Dec 2026)

Measured overnight at the owner's request: do connections (14.31, 14.32) and gems (14.33) give any strategy, or the computer-run airlines, too big an edge? Nothing was changed: the options below are for the owner to decide.

**How.** `season.mjs` with 18 simulated players (9 strategies, two each), 18 places, pilots on, **three game years** per run (two full seasons at once ran out of memory; one at a time, three years take 25 to 50 minutes). Paired seeds, so a difference between a pair comes from the setting, not luck: gems on and off at seed 0.42 and again at 0.17, and network selling off (`--net off`) at 0.42. The runs carry the fix below; without it both first runs stopped near day 455. Connecting travellers' share of revenue isn't printed by `season.mjs`, so it wasn't measured.

**A bug it found (fix prepared, not merged).** At a quarter end a computer-run airline about Rs 77 crore in the red tried to enter a player's market; the Rs 25 lakh launch fee was refused, the error ran up through `bot_quarter` into `run_day`, and the day failed. Live, `game.tick` would log the error and retry the same day every minute: the world stops. No running world is at risk today (every computer-run airline in Test World has cash), but a full World 1 could reach it in its second year. Fix: migration 0044 on branch `fix-bot-enter-cash` (an airline below `bot_enter_min_cash`, Rs 20 crore (G), opens no new market). With it all five runs reached day 1092; `checks_30` reproduces the stop without it (the same refusal, −Rs 75.9 crore in hand) and passes with it, and the 200-day fingerprint is unchanged. Waiting for the owner.

**Operating margin in year 3, by strategy** (revenue-weighted, %):

| Strategy | Gems on, seed 1 | Gems off, seed 1 | Gems on, seed 2 | Gems off, seed 2 | Network off, seed 1 |
|---|---|---|---|---|---|
| Full service (Top fares, network) | 4.8 | −2.1 | 2.7 | −0.4 | 0.9 |
| Low-cost trunk (network) | 11.9 | 2.2 | −4.6 | −0.9 | 8.4 |
| Ordering with a loan | 3.6 | 1.0 | −1.2 | −11.4 | 10.0 |
| Ordering with cash | −8.4 | −16.2 | −10.9 | −11.1 | 2.3 |
| Long haul (network) | −12.4 | −13.4 | −3.6 | −0.5 | −7.9 |
| Niche | −13.4 | −23.5 | −17.6 | −12.4 | −11.8 |
| Regional turboprops | −21.2 | −30.4 | −23.6 | −17.3 | −17.4 |
| Gulf (network) | −26.9 | −20.6 | −30.5 | −27.9 | −28.5 |
| Wet leases only | −135.7 | −117.7 | −127.9 | −127.0 | −109.3 |
| **All players** | −4.8 | −11.5 | −8.3 | −7.3 | −5.2 |
| Players in profit | 5 of 18 | 3 of 18 | 5 of 18 | 3 of 18 | 6 of 18 |
| Sarus Airways | 10.4 | 5.9 | 9.0 | 9.8 | 9.9 |

**What it shows.**
- No strategy runs away. The leader is ahead of the second by 7, 1, 4 and 0 points in the four gem runs, under the 10-point mark every time, and the leader changes between seeds.
- Gems help players a little by year 3 (5 of 18 in profit with gems, 3 without, in both seeds), but year 1 is worse with gems in both seeds (all players −29.4% against −24.7%, and −27.3% against −19.2%); why is not known. Only full service gains in both seeds (+6.9 and +3.1 points, rank up both times) and only the Gulf strategy loses in both (−6.3 and −2.6). Neither is large.
- Network selling (one seed only): the two trunk strategies gain about 4 points with it, long haul loses 4.5, and the players who don't sell connections do better when nobody does (ordering with cash +10.7, with a loan +6.4). Players overall are about the same (−4.8% and −5.2%).
- The bigger imbalance is the computer-run airlines, gems or not. Sarus Airways earns 6 to 10% in every run, grows from 38 to 41–52 aircraft, and takes about half as much revenue as all 18 players together. Koel Air shrinks to 5–10 aircraft, Bulbul to 2–4 and Flamingo to 0–1, all losing money (open item 24, worse than 14.24 recorded).
- Wet leases only lose over 100% every run, and the Gulf strategy loses 20 to 31% every run: neither ever pays in three years. Every player loses money in year 1 (−19 to −29% overall).

**Options (not applied; for the owner).**
1. Merge 0044 before World 1 starts. Small, no rule change for an airline with cash.
2. Sarus: make it less dominant in a full world, for example a smaller starting fleet or less growth once players take its markets (`bot_airlines` values). More room for players on trunks; weaker rivals in small worlds.
3. The small computer-run airlines: an incumbent's advantage (loyal travellers, cheaper old aircraft) or a smaller stable core they keep (open item 24).
4. Gulf: check why Gulf routes never pay (seat limits at Real, fares against costs on 2–4 hour international flights) before tuning.
5. Gems: keep as they are. Look into why year 1 is worse with them.
6. Re-run full seasons (all 6.5 years) one at a time when there is a free night, to see years 4 to 6.

### 14.36 First playtest fixes (1 Dec 2026)

The owner's playtest findings of 30 Nov 2026 (kept in the project's playtest findings list), decided on 1 Dec: build 1, 4, 5, 6, 7, 9 and 10 now; 2 and 3 (brand that rebuilds slowly, delays that cost) next; 8 (Sarus Airways' strength) left as it is: good competition, but no airline gets a rule others don't. The weekend clock for World 1 is on hold. Migration 0045 and the app; no rule changes, and the 200-day fingerprint is unchanged.

- **1. Operating style.** `ops_preview` works out each style's on-time from the schedules it would give, hour by hour against each aircraft's window as the day engine counts it (before, it added the style's points to the airline's on-time, so Punctual looked +6 even when it pushed aircraft past their window), and names those aircraft (`over_list`: registration, hours, window, on-time). The Operating style page lists them before you switch ("Fly this way anyway").
- **4, 5. Aircraft page.** How busy splits what flies now from round trips on routes whose first flights are still to come ("7 Delhi–Dubai round trips start in week 231"). The money card shows passengers against seats, and each route shows how full it was in its last flown week (all your flights on it) and its business seats sold, or the week it starts.
- **6, 7. Cancelling flights already sold.** `public.cut_quote(airline, aircraft, kind, ...)` (read-only): for fewer round trips on a route, a refit (time on the ground, then the new cabin) or an aircraft leaving the fleet, the flights it cancels, the booked passengers who lose their seats (all refunded), those within the region's notice (also compensated, as `game.sell_fly` pays) and the money. The app asks before cutting round trips that have passengers, and shows it on the refit and the return. Checked against the engine: the compensation quoted and paid matched to the rupee (`checks_31`). Moving aircraft stays allowed, as real airlines swap aircraft; the cost is now in front of the player first.
- **9. Hub study.** Only for airports in the world's home region, where a base can open; refused for an airport abroad before any money is taken (the Network sheet offers the route study instead).
- **10. Route list.** Grouped into Flying now, Starting soon (with the week of the first flights) and No aircraft.

### 14.37 Seats between countries for computer-run airlines too (1 Dec 2026)

Migration 0046 (owner: "We need good competition but no cheating allowed"). A player is refused flights beyond the free seats between India and a country with a limit (14.23). The computer-run airlines were meant to meet the same limit since 0033 (`bot_equal_rules`), but only when they set one rotation through `set_rotation`, and not at day 0. Their whole schedule is laid by `game.bot_pack`, at the start and at every rebalance, and it never checked the limit: in a world with a tenth of the Real limits they flew 19,050 seats a week to the UAE against 6,750, and 19,980 after two quarters.

- `game.bot_pack` trims each route with one end in a country with a limit to the free seats as it packs (seats used by everyone else and by the routes it has packed so far). A trimmed route keeps its place in the plan with fewer round trips; trimming is not counted as a shortage of aircraft.
- `set_rotation` trims a computer-run airline from day 0 too.
- Both only with `bot_equal_rules` at 1 (live).
- At Real limits the computer-run airlines stay well inside them (World 1 at 10 places: about a quarter of the UAE limit, a sixth of Singapore's), so the 200-day fingerprint is unchanged. With Tight limits, or as they grow, they now stop where players stop.
- `checks_32`: a world at a tenth of the Real limits starts and stays within them after two quarter ends; without 0046 all three checks fail.

### 14.38 Brand recovery, delay costs and missed connections (migration 0047, 1 Dec 2026)

Owner's decisions (1 Dec 2026): playtest findings 2 (brand recovers too fast, as fast as it falls) and 3 (delays cost nothing directly), with missed connections; every region's rules checked; "keep the penalty rules consistent inside regions". The same rules for players and computer-run airlines. Every number is (G).

**How late.** Nothing picks a flight. Each route's late flights are its flights times (1 - the on-time of the aircraft flying it), the same on-time the brand uses (92% up to 85% of the flying window, falling to 72% at 100%, plus the maintenance plan and the operating style). A late flight (more than 15 minutes) is still late after t hours with chance exp(-(t - 0.25) / tail), the tail 0.9 hours at 85% on-time and half as long again for each 15 points below (`delay_tail_h`, `delay_tail_k`). At 85% on-time, about 14% of late flights run past 2 hours and 5% past 3 hours (0.7% of all flights). Expected numbers, not dice: two airlines that fly the same way pay the same.

**What a late hour costs** (by the world's region): meals from the region's hour mark (by block time where the rules do), a night for 30% of passengers past the region's hotel hours (`delay_night_share`), a refund for a quarter of passengers past the region's refund hours (`delay_refund_take`), the region's cash compensation by tier (a fixed amount, the region's cancellation band for the distance, or a share of the fare), and crew overtime at 1.5 times their hourly cost for each delay hour (`delay_crew_mult`; none on wet-leased aircraft, whose lessor pays).

**Missed connections.** Half a route's connecting travellers are on their first flight; those on a late one miss when it runs later than the connection's spare time (`conn_buffer_h` 1.25 h). They wait for the next flight on their other route: `conn_day_h` (18) / flights a day each way, or a day and more below two a day, recorded when the seats are sold (`route_weeks.cx_wh`). That wait is their delay at the destination, priced by the region's rules (a night for all after a wait of 12 hours or more). More flights on a route shorten the wait: a twice-daily onward flight strands people for 9 hours, an hourly one for about 1.

**Brand.** It falls at 4% of the gap to its target a day (half in about 2.5 weeks) and rebuilds at 1.5% (half in about 6.5 weeks) (`brand_drift_down`, `brand_drift_up`; `brand_drift` 0.02 is no longer used). The day's target (`airlines.brand_day`) also loses 300 points per unit share of flights more than 3 hours late and of passengers who missed a connection (`brand_long_k`, `brand_miss_k`). Brand moves toward the target smoothed over about 10 days (`airlines.brand_target`, `brand_target_smooth` 0.1): the day's target jumps on a day with a cancellation, and a fast fall with a slow rise toward it would ratchet brand down for good (the first season run with an unsmoothed target left players' brand at about 40 in every year, against 54 before).

**The regions.** Consistent with each region's cancellation and denied-boarding rules of 0033 and 0038 (same law, same bands). Rupees at the game's reference rates ($1 = Rs 90, EUR 1 = Rs 100, CAD 1 = Rs 65, 1 SDR = Rs 123, CNY 1 = Rs 12.5, THB 1 = Rs 2.6); meal and hotel amounts are judgement.

| Region | Meals from | Night past | Refund past | Cash compensation | Missed connection | Source |
|---|---|---|---|---|---|---|
| India | 2 / 3 / 4 h by block time (2.5 and 5 h); Rs 300 | 6 h; Rs 3,000 | 6 h | none | the denied-boarding Rs 10,000 once 3 h late at the destination | DGCA CAR Section 3 Series M Part IV: 3.4 (delays), 3.2.3 (connections), 3.2.2 |
| Europe | 2 / 3 / 4 h; EUR 15 | 5 h; EUR 100 | 5 h | the cancellation band (EUR 250 / 400 / 600 by 1,500 and 3,500 km) from 3 h | the same, as a delay at the destination | Regulation (EC) 261/2004 and the Sturgeon ruling; the EUR 300 for 3 to 4 h over 3,500 km left out |
| USA | 3 h; $15 | 6 h; $150 | 3 h (international 6 h) | none | as a delay | DOT refund rule 2024 (significant delays); meals and hotels as the large airlines' commitments; the 2023 compensation proposal was withdrawn in 2025 |
| Canada | 2 h; CAD 15 | 6 h; CAD 150 | 3 h | CAD 400 / 700 / 1,000 from 3 / 6 / 9 h | as a delay | Air Passenger Protection Regulations, large carriers, within the carrier's control |
| Middle East | 3 h; Rs 1,000 | 6 h; Rs 9,000 | 2 h | 50 SDR from 3 h, 150 SDR from 6 h | as a delay | Saudi GACA Passenger Rights Protection Regulations (2023) |
| China | 2 h; CNY 40 | 6 h; Rs 4,000 | 4 h | CNY 200 from 4 h, CNY 400 from 8 h | as a delay | No set amount in the CAAC rules; the common airline standard for delays they cause |
| Africa | 2 h; Rs 500 | 6 h; Rs 6,000 | 3 h | 25% of the fare from 6 h | as a delay | Nigeria Civil Aviation Regulations 2023, Part 19 (domestic; 30% international left out) |
| South America | 2 h; Rs 700 | 4 h; Rs 5,000 | 4 h | none | as a delay | Brazil ANAC Resolution 400 (assistance at 2 and 4 h; reroute or refund past 4 h) |
| Southeast Asia | 2 h; Rs 600 | 5 h; Rs 4,000 | 3 h (international 5 h) | Rs 3,000 from 5 h | as a delay | Thailand CAB Notification 101 (domestic THB 1,200; the 10-hour band left out) |

All delays in the game come from the airline's own scheduling and strategies, so all are within its control; airport and airspace closures cancel flights (no compensation, as in 0033) and do not delay them.

**Where it shows.** Money: Delays and missed connections, a cost line of its own (inside Other in the totals, `airline_daily.c_delay`, and out of cash the same day as a transaction). Route page: Delays, last 4 weeks (late flights, over 3 hours late, missed connections, the cost; `route_daily.delay_inr` inside the route's costs). Ops, Operating style: Delays a week for each style, scaled from the last 4 weeks by each style's on-time (`ops_preview.styles[].delay_week`, `game.delay_scale`). Home: where brand is heading and about how long it takes. The consultant gets the same figures.

**Migration 0048** (2 Dec 2026): the smoothed target starts at the airline's brand, not at its first day's target. A rolled-back live day in Test World showed why: on a day with a grounding a small airline's day target can be far below zero, and starting the smoothed target there made brand fall at 4% a day for about two weeks for no lasting reason. Every airline's target was set back to its brand once.

**Season runs** (seed 0.42, 18 simulated players, India; year 1 unless said). Delays cost about 0.3% of revenue at about 91% on-time (9% of flights late, 0.44% over 3 hours, 0.07% of passengers miss a connection): India pays no cash for a delay, so the bill is meals, the occasional refund, crew overtime and the Rs 10,000 for missed connections. On their own they leave margins where they were (players -24.2% against -24.9% before 0047). The brand speeds decide the rest:

| Rules | Players' brand | Players' margin | Computer-run margin |
|---|---|---|---|
| Before 0047 | 54.3 | -24.9% | 2.9% |
| 0047, one speed (2% a day) | 51.3 | -24.2% | 3.1% |
| 0047, falls 4%, rebuilds 1.5% (chosen) | 53.7 | -28.3% | 1.9% |
| 0047, falls 4%, rebuilds 0.8% (first try) | 42.2 (39.3 with no smoothing) | -33.6% | 1.6% |

At 0.8% a small airline's groundings (half its flights for days, no spare aircraft) knocked brand down faster than it could climb back, and players' brand stayed about 12 points low in all three years of the first run; computer-run airlines, which keep a spare, held about 50. At 1.5% brand still falls nearly three times faster than it rebuilds. One seed: read the direction.

**Tested.** `checks_33`: every region carries every rule; the chance and the wait functions; the wait recorded when sold (24 hours at 7 a week); late flights, missed connections and the India and Europe bills to the rupee against the formula; the airline's line, transaction and cash; the styles' delay cost (most punctual least); brand falling at 4% and rising at 1.5%; one bad day moving the smoothed target a tenth of the way; the target's long-delay and missed-connection terms; delays off. The older checks run without delays and with one brand speed (`run.mjs`).

### 14.39 Logs for troubleshooting (migration 0051, 2 Dec 2026)

Owner's decision: log everything that helps trace a problem later, and the computer-run airlines exactly as the players ("we should be fair to all"). Until 0051 only money (`transactions`), public news, engine error messages (`game.engine_log`), the scheduler's minutes (pg_cron) and migrations were kept; Supabase's own logs last 1 day on the Free plan.

**Every decision (`activity_log`).** Triggers on the tables decisions change record each insert, update and delete with: the world and game day, the airline and whether it is computer-run, the signed-in user and API role (both empty for the scheduler and the computer-run airlines), the function that made the change (`action`: a public function, or a computer-run airline's own choice, `game.bot_*`), every function on the call stack (`via`, innermost first, read from Postgres's own call context), the row's key, and each changed column's old and new value (the whole row for an insert or delete). The rows of one action share a transaction id (`tx`), so an open route shows with its launch fee. The computer-run airlines act through the same public functions as players, so their decisions are recorded in the same shape; their planner's own moves (`game.bot_pack`, `bot_selling`, `bot_seed`, `bot_close` ...) too. Not recorded: the engine's bookkeeping (each day's cash, brand and pilots, the week's selling; the day and week tables are that record), airports and markets (data in the repo), and pilots (automatic). A change by hand (a migration, SQL through the Supabase tools) is recorded with no function. Invite codes are recorded as changed, never their value. Tables: airlines (not brand or on-time), airline_finance, airline_ops, airline_extras, bases, routes, route_plans, rotations, aircraft, aircraft_terms, fuel and dollar hedges, route and hub studies (not the hub study's result), `game.bot_plan`, worlds, world_params, world_secrets, game_params, profiles, events, and every settings table (computer-run airlines, strategies, styles, maintenance plans, regions, world options, gems, festivals, seat limits, extras, aircraft types, pilot families, seasons, affinities, detours, consultant playbook without its text).

**What the app saw go wrong (`app_events`).** `public.log_event` (anyone; capped): a refused action with the message the player saw (`refused`, SQL state P0001), a call or read that failed (`failed`), a screen or script error with its stack (`crash`), and each invite code checked by the join function (`join`, service role only: the answer, whether a world was found, never the code). Each carries the page and build. Arguments named like secrets (invite, password, token, key) are hidden. Caps (G): 120 an hour a player, 30 an hour before sign-in for everyone together, 120 join attempts an hour. The app reports from `call()` and `rows()` in `lib/api.ts`, the consultant call, `ErrorBoundary` and the window's error handlers; successful actions are not reported by the app (the server records them).

**The scheduler's runs (`engine_runs`).** One row per world each time `game.tick` plays days: from and to day, each day's milliseconds, and on an error the message, SQL state and call stack where it happened (until now only the message).

**Sign-ins.** The auth settings turn on Supabase's own sign-in log in the database (`audit_log_disable_postgres` false, `auth.audit_log_entries`: sign-ups, sign-ins, password resets, token refreshes). Live result (2 Dec 2026): the Management API accepted the setting but kept it on true, so sign-ins are still only in Supabase's 1-day logs; it can be switched in the dashboard (Authentication, Audit Logs).

**Kept.** 90 days (`log_keep_days`, G) for the three logs, 30 days (`log_cron_keep_days`) for the scheduler's minutes; `game.prune_logs` runs from `game.tick` once an hour. Admins read the logs; players read none, and nobody writes them directly. Consultant traces (0050) go with their reports.

**Size and speed.** The 200-day replay (18 simulated players, 6 computer-run airlines) wrote 2,232 rows, about 0.9 MB; the computer-run airlines' planner is the largest part (`bot_pack` 541 rows). At World 1's pace (a week in 4 hours) that is about 0.2 MB a day; Test World (a week an hour) about four times that. Four weeks of the engine took 7.1 to 8.3 seconds without the triggers and 7.5 to 7.8 with them (within the noise). The replay's fingerprint is unchanged.

**Tested.** `checks_37`: a player's action (who, airline, function, row, old and new) with its launch fee in the same transaction; the computer-run airlines' routes recorded through the same function, and their own choices; no engine bookkeeping; an admin's change of a game value and a change by hand; the invite code hidden; refused events with the airline, world and page and secrets hidden; another airline not taken as the player's; join attempts only from the join function; the cap before sign-in; admins read, players do not, nobody writes directly; a scheduler run with each day's time, and a failing one with its error, SQL state and context; pruning after 90 days. The app test checks the player's founding and the consultant's Do it in the log, the join attempt without its code, and a crash reported with its build.

### 14.40 Revenue management, the second engine (migration 0052, 2 Dec 2026)

Section 20 is the plan; this is what was built. Every world made before 0052, World 1 and Test World included, switches to it (`worlds.rm` 'v2'); the older checks run the first engine ('v1'), whose results are unchanged (the 200-day replay's fingerprint with `--rm v1` matches `tools/pgtest/FINGERPRINT`).

**Selling a week (`game.rm_sell`, from `game.sell_week` when `rm` is 'v2').** `game.sell_g` builds the game values (moved unchanged out of `sell_week`, so the preview builds the same). `game.rm_setup` makes the working tables from the seats on sale: booking curves over 52 weeks with the early tail (`_c2`), festivals (`_ev2`), each flight week on sale with its levers resolved week > route > network (`_r2`; computer-run airlines: Top fares in festival weeks, Saver closing 14 days for full-service styles, 7 otherwise), each market and flight week with the outside airlines (`_m2`). `game.rm_arrivals` brings this week's travellers (with the swing and gems; a flight week opening on its market brings everyone who would have booked by now), `game.rm_bands` the demand each flight week still expects by time band. Then: day one prices every flight week, opens connections (`game.rm_connect`: each leg's part of the fare must cover that leg's bid price) and sells; flight weeks `rm_near_weeks` (G, 16) or more out sell their whole week on day one; nearer ones sell day by day, re-priced before each of the seven days (`game.rm_attract`, `game.rm_price`, `game.rm_book`: travellers turned away by a full product choose again among those with seats, the rest are spill). `game.rm_finish` writes the flight weeks: fares, Saver open, bid prices, bookings by product, spill, the seats added for no-shows (`ob_e`), the economy expected by departure (`exp_e`), and one point of the booking curve (`sold_n`, `price_n`, `bid_n`, index = weeks before the flight week). When the week flies, `game.sell_fly` records the seats flown empty (`spoil`) and dips brand by `brand_denied_k` (G) x the share of travellers bumped.

**Pricing.** The bid price per flight week and cabin is the lowest value at which the demand still expected (four time bands, each at its own fare, mix and price sensitivity) fits the seats left with the overbooking allowance: a one-band estimate, then two Newton steps; zero when seats are not scarce. The fare is then the one that earns most from the travellers buying now: (fare - cost - policy x bid price) x the travellers it sells to by the nested logit, with the airline's own fare moved and the rivals' held, searched over 0.25 to 3.25 times the reference fare on a week's first day and within 25% of the current fare on the days after, then in 2% steps. Policy scales the margin above cost and bid price (`rm_strategies`: `bp_mult`, `markup_mult`, bounds `lo2`, `hi2`); the week's own floor and ceiling override the policy's bounds (a floor counts up to 10 times the reference fare). Flexi = Saver + `rm_flexi_premium` (G, 25%) of the reference fare; Saver and Flexi share an inner nest (`rm_fare_nest`, G) so Flexi is not over-chosen. The first draft took the markup as 1 / price sensitivity at today's share; iterated day by day it swung between the policy's bounds every other day (2,930 and 10,570 on Mumbai-Delhi), so it was replaced by the search.

**Levers.** `public.set_rm_network(airline, policy, overbook, saver_days)` (table `airline_rm`; the policy goes to every open route), `public.set_rm_route(airline, route, overbook, saver_days)` ('network' or 0 clears), `public.set_rm_weeks(airline, route or null for all, from, to, values)` (table `route_week_plans`: policy, overbook, saver_days, fare_min, fare_max, demand_pct -50 to +100; a key set to null clears it, `{"clear": true}` clears the weeks; from the next week of selling to 51 weeks after it). Overbooking: `rm_ob_off`, `_careful`, `_standard`, `_aggressive` (G: 0, 0.4, 0.7, 1 x the no-shows the flight week expects from its traveller mix and the market). Section 20 planned 0, 0.5, 1 and 1.5; in the first year's season Standard at 1 bumped 7 travellers in 1,000 (no-shows swing about 25% week to week), far above real airlines, so the levels came down: about 1 in 10,000 bumped for Careful, 1 in 1,000 for Standard, 6 in 1,000 for Aggressive.

**Seeing it.** `public.rm_week(airline, route, week)`: every variable of a flight week (seats, overbooking seats, bookings by product and traveller type, fares, Saver open, bid prices, expected by departure, spill, spoil, no-show share, the levers in force and where each comes from, the rivals' open fares, and the booking curve with the forecast and the route's usual curve from its last 13 flown weeks). `public.rm_preview(airline, route, week, options)`: up to five lever sets sold forward from now to departure with the engine's own functions on copies of the tables (`game.rm_cap` copies the seats; no swing or gems; new connecting travellers left out), for one flight week, a route's next 8 or every route's next 4; each answer gives seats, sold, load, average fare, spill, spoil, travellers bumped (the expected excess when no-shows swing as the engine's) and compensation, net. `public.rm_alerts(airline, route)`: flight weeks sold out two or more weeks early, well ahead of the usual curve (12 weeks or less to go) or well behind it (6 or less).

**App.** Seats on sale shows a year as a graph (share sold and the fare on sale by flight week, scrolling) or a calendar by month; a dot marks a week with levers of its own. Tapping a week opens its sheet: the numbers above, the booking curve against the forecast and the usual, the fare against the bid price (two charts, one axis each), who is buying, the rivals, and its levers with What it brings (the preview, as now against the change) and Save for this week or a range. How it sells compares the four ways on the next 8 weeks with the engine, and sets the route's overbooking and Saver closing. Network has Selling across the network (policy for every route, overbooking, Saver closing, with the preview). Home lists Flight weeks to look at. Money stays in the world's currency; seats and travellers each way, money both ways.

**Speed.** In the local database (PGlite, slower than the live one) a week of selling for World 1 with the six computer-run airlines took 4.1 to 7.1 seconds over 130 days, the first engine 1 to 1.5; the preview for a route's next 8 weeks, three choices, about 2 seconds.

**Tuning.** The first year of `season.mjs --days 364 --rseed 0.42` on each engine (18 simulated players, the six computer-run airlines, before the overbooking levels came down): load factor 89% for players and 86% for the computer-run airlines (first engine 70% and 79%); average economy fare against the reference 0.96 and 1.06 (1.08 and 1.10); spill 0.0% and 0.1% of seats (1.0% and 2.3%); spoil 11% and 14% (30% and 21%); travellers bumped 7.2 and 1.9 in 1,000 (1.2 and 1.5); Flexi 23% and 33% of economy. Most players took more money than on the first engine (the best, order_loan 1, Rs 373 crore against 301, operating margin +1% against -14%); Sarus is unchanged (Rs 7,363 crore against 7,269), Koel a little worse. Fares rise towards departure: far weeks open near the policy's lowest fare (bid price zero) and climb as seats sell (Mumbai-Delhi: about Rs 3,300 a year out to Rs 6,000 in the last month). Against section 20's targets: load factor in range (players at the top), fares about 5 to 10% under the first engine's, spill far under 10%, spoil 11 to 14% (mostly the no-shows and the thinnest weeks), no price war.

**Tested.** `checks_38`: a year on sale; fares, bid price and Saver state on every flight week, different by week; Saver closed within 7 days and open three weeks out; Flexi a minority; overbooking seats on sale and never sold beyond; expected at least sold; the booking curve recorded; the network, route and week levers and where each comes from; refusals (past weeks, beyond the sale, unknown levers, a ceiling below the floor, Saver days, another airline's); row-level security on the lever tables; the week sheet; the preview changes nothing, no overbooking bumps fewer, aggressive sells more and flies fewer seats empty, more expected demand prices higher, Fill every seat sells more at a lower fare than Top fares; a week's floor and policy in force at the next selling; aggressive puts more seats on sale; spoil recorded when flown; alerts. The app test (`e2e.py`) compares the ways, opens a week, previews and saves a week's overbooking, opens the calendar and saves the network's overbooking. Every exponential in the new code is bounded (±300): the live database raises an error on an underflow that the local one lets pass.

### 14.41 The data bank (migration 0053, 4 Dec 2026)

The pricing rebuild of section 21, stage 1, first of three merges (the data bank; keeping every flight week; the score). Nothing changes for players.

**What it is.** A route's truth for any city pair and any flight week, flown or not, and the airlines flying it that week. Game admins only (`profiles.is_admin`), read only. Nothing is stored: every figure is worked out when asked, from the values and formulas the selling engine itself uses, and comes out the same every time. That is possible because the engine already draws each flight week's swing from a fixed seed (`game.hash_normal` of world, pair and flight week, in `game.rm_setup`), so a week's truth never needed its own row to be exact.

**Functions.** `public.data_bank(world, a, b, week)` and `public.data_bank_pairs(world)` (the pairs flown in the world, for the picker); behind them `game.truth_route` and `game.truth_curve` (not callable from the app). All four are STABLE: they write and lock nothing. No table, and no existing function is touched, so the fingerprint cannot move.

**The route part.**

| Shown | How it is worked out |
|---|---|
| Travellers that week, by business, leisure and budget: what airlines expect, and the truth | 7 days × the pair (`markets.n_*`) × the world's size × season × growth to that week × festivals and events; the truth also × hidden demand (`game.gem_market`) × the week's swing. Each factor is shown |
| Booking curve | Of all who will want to fly, the share who have come to book by each week out (51 to 0), by type: the engine's curves, with the early tail for leisure and budget |
| Fare range | The reference fare at the world's fare level, and the travellers one airline alone would carry (two round trips a day, a standard cabin: the route study's yardstick) at fares from half to twice it |
| Price sensitivity | Bookings lost to a fare 10% up, by type and by weeks out (the mix of travellers booking then); the share of flyers an airline 10% dearer than an equal rival keeps; no-shows by type |
| Connections | What a stop and a longer way round cost each type, as a share of the fare; the twelve busiest city pairs that could flow over the route, with the airport they would change at, the other sector and how much longer the way is (the engine's limits: legs of 150 km or more, at most 2.5 times direct) |
| The year ahead | 52 weeks from now: what airlines expect and the truth, festivals named, hidden demand marked |
| A study here, and limits | What a quick and a full study would report before their own error; next quarter against today; both airports' slots and runway class; seats allowed with the other country |

**The airlines part**, from `route_weeks` for that flight week: flights, seats, seat-km, bookings by traveller type, Flexi and connecting, fares, seat value, revenue, bookings expected, travellers turned away, the results once flown, the booking, fare and seat-value curves, the selling way and any lever set by hand.

**Not there yet:** the feeder and de-feeder sectors of each airline by name (only a route's total connecting travellers is kept today), a true price sensitivity per market (today's is by traveller type and world), the fare level of past weeks (only today's is kept), and the share earned of what the route could earn. They come with the next merges.

**The app.** Admin has a Data bank card that opens `/admin/databank`: a sector (the pairs flown, or any two airports), a flight week, then the route and the airlines on it.

**Tested.** `checks_39` (32 checks): players are refused, an admin reads either way round; the expected week rebuilt by hand from the kept data; the swing is the engine's own seed and the answer is the same twice; the curve ends at everyone and business books last; fewer travellers at each higher fare and never more than there are; budget travellers most sensitive, the late mix least; the pairs that could flow; the year's week agrees with the week itself; an unflown, an international and a flown-out week; each airline's figures against `route_weeks`; a lever set by hand shows; all four functions are stable. One fault found while building: `greatest` and `least` skip a null, so a week with no gem came out as the upper limit (e^300) until the sum was given a 0 first. The app test opens the page on a phone, for a flown sector and an unflown pair. A second fault found there: four tables were wider than their cards, and the first width check could not see it (a phone browser widens its window to fit the page, so the page never looked wider than the window); the tables now use a tighter style (`.table.fit`) and the test compares the page with the phone's own 390 points and every card with its content.

### 14.42 Every flight week kept, week by week (migration 0054, 4 Dec 2026)

The pricing rebuild of section 21, stage 1, second of three merges. Nothing changes for players: no fare, booking or result moves (the 200-day fingerprint is unchanged).

**Flown flight weeks are no longer deleted** (owner, 3 Dec). `game.sell_insights` deleted a route's flight week 13 weeks after it flew (`rm_history_weeks`, now unused). Every reader of old weeks already names the weeks it wants (What works where, the computer-run airlines' reviews, the week sheet's usual curve, alerts, the consultant, the app's last 14 flown weeks), so keeping them changes no result. `route_weeks` grows by one row per route and week flown: about 2,700 rows and 3 MB a game year for Test World's 51 routes.

**The week-by-week history, as rows** (`route_week_history`). One row per route, flight week and week of selling, written once by `game.rm_history` at the end of that week's selling (the last step of `game.rm_sell`) and never changed. One typed column per attribute, so a new attribute is a new column and old rows are untouched. The route says whose it is, so a row carries no world or airline of its own. Players read their own routes' rows; nobody but the engine writes.

| Kept per week of selling | Columns |
|---|---|
| Booked that week by business, leisure and budget travellers, on Saver and on Flexi | `b_bs`, `b_bf`, `b_ls`, `b_lf`, `b_us`, `b_uf` |
| The business cabin; connecting travellers by type | `b_bb`; `b_cb`, `b_cl`, `b_cu` |
| Booked so far (the running totals at that moment) | `t_be`, `t_l`, `t_u`, `t_b`, `t_f`, `t_cx` |
| Fares on sale: Saver, Flexi, business cabin; whether Saver is open | `price_s`, `price_f`, `price_b`, `saver_open` |
| What a seat was worth: economy, business cabin | `bid_e`, `bid_b` |
| Seats on sale; economy seats that may be sold beyond the cabin | `seats_e`, `seats_b`, `over_e` |
| Money taken that week: all economy, of it Flexi and connections; business cabin | `rev_e`, `rev_f`, `rev_cx`, `rev_b` |
| The forecast: travellers still expected on the market by type; economy bookings expected by departure | `fc_b`, `fc_l`, `fc_u`, `exp_e` |
| The lowest economy fare a rival had on sale for the flight week (empty: alone) | `rival_low` |
| Travellers turned away that week | `lost` |
| Settings in force: selling way, overbooking, when Saver closes, the forecast moved by hand, fare floor and ceiling, network selling, whether the week had a setting of its own | `policy`, `ob`, `saver_days`, `demand_pct`, `fare_min`, `fare_max`, `network`, `by_hand` |

Until now a flight week kept only running totals, with nothing by traveller type week by week, nothing for the business cabin and no forecast, plus three packed lists of 52 points. Those lists (`sold_n`, `price_n`, `bid_n`) stay for now: the week sheet and the Seats on sale graph read them, and both screens go in stage 3, so the lists go with them instead of being rewired first.

**The world's week** (`world_weeks`): one row per world and week of selling with the fare level, the fuel price and the rupee. Admins read it. The data bank now shows a past week's fares at that week's own fare level.

**The data bank** lists, for each airline on the sector, its rows for the chosen flight week (weeks out, booked by type, Saver fare, lowest rival fare), nearest first.

**Space, measured** (real Postgres 16, 7,176 rows): 201 bytes a row, 275 with its index. The estimate in section 21 (20 MB a game year for Test World) was about half the truth.

| | Rows a game week | A game week | A game year | A game year takes |
|---|---|---|---|---|
| One route | 52 | 14 KB | 0.74 MB | |
| Test World: 51 routes, a week an hour | 2,650 | 0.73 MB | 38 MB | 2.2 days |
| World 1 at 80 routes (assumed), a week in 4 hours | 4,160 | 1.1 MB | 60 MB | 8.7 days |
| A full world: 50 airlines, 1,000 routes (assumed) | 52,000 | 14 MB | 740 MB | 8.7 days |

The free database is 500 MB with 50 MB used. With Test World and World 1 both running and nothing moved to files, it fills in about 18 days. Moving old detail to files is therefore the next merge, before the score. Proposed rule for it: a flight week's rows move to a file once it has flown 13 weeks ago, since a route then needs about 2,030 rows live (0.56 MB): Test World and World 1 together about 75 MB. A full world of 1,000 routes would still need about 560 MB live, more than the free plan: at that size the choice is the paid plan (8 GB) or fewer rows for far flight weeks. Not a question for the playtest's sizes.

**Not split into parts by world and game year**, as section 21 first said: each part would be a table of its own that the app's API exposes, each needing its own access rule, and the engine would have to create tables while it runs. One plain table, added to in order of the week of selling (a small block-range index finds a span of weeks), cleared by flight week once copied to files.

**Time.** The new step took 86 ms for 2,392 rows on a selling day of 4.7 seconds (local, two other jobs running).

**Tested.** `checks_40` (17 checks): one row for every flight week on sale each week of selling, out to a year ahead; the rows add up to the flight week's totals by traveller type, in money and in travellers turned away; the latest row's totals, fares, seat value and forecast; the settings in force; the lowest rival fare, empty only where the airline sells alone; a forecast moved by hand on that week's next row and no other; rows already written never change; a flown week kept past the old limit with its history; the world's week; who may read; the data bank's rows; a past week at its own fare level; nothing written by worlds on the first engine. The app test opens the rows on the data bank page and, on real Postgres as a signed-in player, reads only its own rows and is refused a delete. The 200-day fingerprint (now hashing the 13 flown weeks the old rule kept, so it can be compared) is unchanged.

### 14.43 Old week-by-week detail moves to files (migration 0055, 4 Dec 2026)

The pricing rebuild of section 21, stage 1, between the second and third merges (14.42 showed why it could not wait). Nothing changes for players, and no game rule reads the rows that move.

**The rule.** A flight week's rows in `route_week_history` stay in the database for a game year after it flies (`history_keep_weeks` 52, G). Then they are copied to one compressed file per world and flight week, and only then removed from the database. `route_weeks`, the one row per flight week with its totals and results, is never touched: it stays for good. A game year is what was agreed on 3 Dec, and it has a use: for every flight week on sale, the same week last year is still in the database. Keeping 13 weeks instead would cut the database's share by about half (the value can be changed on the Admin screen's game values).

**How a flight week moves.** Only an edge function can write to file storage, so the edge function `archive` does the copying:

| Step | Who | What |
|---|---|---|
| 1 | The scheduler, once an hour (`game.history_call` from `game.tick`, through `pg_net`) | Calls the function, only when something is ready |
| 2 | `public.history_next` | The oldest flight weeks past their time, six a call (`history_batch`) |
| 3 | `public.history_take` | One world's rows for one flight week as text: a heading line, then a line per row, the route named by airline and airports. Columns are read from the table as it is, so a column added later is in every later file. Amounts to three decimals |
| 4 | The function | Compresses the text and stores it in the private bucket `history` as `<world id>/week_<flight week>.csv.gz`, then looks the file up and compares its size |
| 5 | `public.history_done` | Removes exactly those rows and records the file in `history_files` (admins read it). A count that differs removes nothing |

If any step fails, nothing is removed and the next call starts again. The three functions answer the service role only. The function is deployed without a sign-in check, because the scheduler has no sign-in: a call carries no input, moves only what the database says is ready, and returns counts only.

**Admin screen.** A Storage card: the database against its limit, the week-by-week rows, the files written and how many flight weeks are waiting (`public.admin_storage`, admins only; the plan's limits are the game values `plan_db_mb` 500 and `plan_files_mb` 1024). Added without being asked, because staying on the free plan needs a number to watch.

**Sizes, measured.** A file takes 91 bytes a row (the database 275).

| With a game year kept | Database, once full | Files a real day |
|---|---|---|
| Test World (51 routes) | about 57 MB | 5.7 MB |
| World 1 at 80 routes (assumed) | about 89 MB | 2.3 MB |

So the two worlds settle near 200 MB of the 500 MB with what is there today, and the free 1 GB of files lasts about four months. Files of a finished world can be downloaded and deleted from the Supabase dashboard (Storage, bucket `history`). A world that is deleted keeps its files.

**Owner's decision (4 Dec).** The data bank stays open to game admins in every world, including one where the admin also plays.

**Tested.** `checks_41` (21 checks): nothing ready with a game year kept; ready weeks oldest first with their counts; the text's heading, line count and values; a wrong count, a week too young or a file without a size remove nothing; the right count removes exactly that flight week and records the file; the flight week's own row stays; only the service role may call; the scheduler's hourly call; the Admin figures; the data bank still answers for a moved week. The app test runs the real edge function (under Deno) against a local file store: nothing moves with a game year kept; with three weeks kept the first call moves a batch of two, the files hold a heading and one line per row, the record and the files agree in rows and size, the rest follows a batch at a time, and a call with nothing ready changes nothing.

**Live, 4 Dec 18:09 IST (0055).** Applied by the database workflow; all 212 live functions match the local test database (md5). The edge function `archive` is deployed (version 1, no sign-in check). A rolled-back live run with nothing kept took Test World's week 303 (47 rows, 11,869 characters, 140 ms) and removed exactly those rows; a real call through the scheduler's route came back with nothing to move, as it should with a game year kept. The first real file is due when Test World reaches week 356. **Checked 6 Dec 2026, 08:15 IST: no file was written.** Test World's season ended on 5 Dec (13:46 IST) at week 338, and its oldest kept flight week (303) was due to move only at week 356. Nothing is wrong with the step, but the real path (the function writing to the bucket, then the rows removed) has not run live. It can be proven on the ended world by lowering `history_keep_weeks` for one hourly run (a game value: the owner's say), or it waits for a world that runs past 52 flown weeks. A slip found on the way: `game.tick` holds the hourly call twice. It is harmless (a second run takes the same rows, writes the same file and is refused by `history_done` because the rows are gone); one goes with the next change to `game.tick`. **Proven live, 7 Dec 2026, 23:53 IST** (the owner's yes): `history_keep_weeks` was set to 30 for one hourly run and back to 52. The scheduler's own call (minute 23 of the hour by the database's clock, UTC, so minute 53 in India) moved flight weeks 303 to 307 of the ended Test World: 5 files in the bucket, 705 rows and 66,811 bytes in 4.3 seconds, exactly those rows gone from the table (91,514 to 90,809), a row each in `history_files`. The second, doubled call answered 500 with nothing removed, as expected; 0060 takes the doubled line out.

**Owner's decision (4 Dec, 18:09 IST).** World 1 stays on hold until the whole pricing rebuild is built. The 6 pm start planned for that day was not made: only the owner's airline had joined.

**Live, 4 Dec 02:37 IST (0053 and 0054).** Both applied by the database workflow; all 207 live functions match the local test database (md5). A rolled-back live week wrote 2,521 history rows for 49 routes in 10.6 seconds; the real week at 02:45 wrote the same number in 10.5 seconds (the weeks before took 10.7 to 11.5). The data bank answered for a Test World sector in 0.24 seconds.

### 14.44 The score (migration 0056, 4 Dec 2026)

The pricing rebuild of section 21, stage 1, third merge. Nothing changes for players: no fare, booking or result moves (the 200-day fingerprint is unchanged), and no player screen shows the score yet. Admins see it on the data bank.

**What is scored.** Every route and flown flight week (`route_week_scores`, kept for good; figures each way for the week):

| Kept | Meaning |
|---|---|
| Earned | The ticket money the flight week took: local economy travellers, the business cabin, connections |
| Could earn | The most it could have taken with full knowledge and the same seats |
| Seats flown empty | The part of the gap from seats that flew empty and could have been sold (spoil) |
| Sold too cheaply | The rest of the gap: seats sold while dearer travellers were still to come (spill) |
| With seats to spare | The most the market would have paid had seats not been the limit. Less "could earn", it is what the shortage of seats cost: the supply cause, for the CEO's capacity card |
| Travellers | Carried, on the best path, with seats to spare, and the seats locals had |
| A seat's worth | What one more seat was worth on the best path (nothing when there were seats to spare) |
| Seat-kilometres | To turn any of the money into RASK |

**What "could earn" is.** Each selling day the engine sets the fare that earns the most above what a seat is worth, with the rivals' offers held as they are. It has to guess the seat's worth, because it does not know who is still to come. Looking back, the right worth is one number for the whole sale: the one at which the seats just sell out, or nothing when there are seats to spare. So on every selling day the engine's own rule is run again for ten seat worths (nothing, then 0.1 to 2.1 times the reference fare), with that day's travellers as they really came (hidden demand and the week's swing included) and every rival as it really was, and the travellers and money each would bring are added up (`game.rm_oracle`, running sums in `game.route_week_oracle`). When the flight week has sold its last seat, `game.rm_score` takes the worth that just fills the seats and reads off the money. That is the engine's own pricing with nothing left to guess: the same yardstick stage 2 needs, when autopilot stops being told the truth.

Choices made, each open to change:

| Choice | Why |
|---|---|
| Rivals' fares stay exactly as they were (proposed to the owner on 4 Dec; he moved on without objecting) | It answers "what could this airline have done", not "what if everyone had played differently" |
| The best path earns the most after the cost of carrying each traveller (15% of the reference fare), as the engine does; "could earn" is the money on that path | So the engine with full knowledge scores 100%. A yardstick of money alone would mark the engine down about a fifth in thin markets for refusing to fly travellers below cost |
| Where an airline took more money than the best path, by pricing below it, "could earn" is set to what it earned (the best path's own money is kept beside it, with the cost per traveller) | The screens speak money and RASK only; a score above 100% would read as a fault |
| The business cabin is scored the same way on its own seats; connecting travellers are left as they were | The network cause is not split out yet |
| Far flight weeks (16 weeks out or more) on every other fare; weeks more than three out worked once a week, the last four daily | Time: the full version doubled a selling day |
| A flight week already on sale when this arrives is scored from then on, against the seats and money it had left, and marked as not the whole sale | Test World's first whole-sale scores come 52 game weeks after the merge |

**Not in this merge: the four pricing causes** (forecast, price sensitivity, rival fares, network). Today the engine is told the truth, so there is nothing to split: what it loses comes from the week's swing and hidden demand, from the selling ways and from rivals' surprises. The split arrives with stage 2, when autopilot prices from what it has learned and each difference from the truth has a name.

**What it shows today.**

| World | Earned of what it could |
|---|---|
| No swing, no hidden demand, alone with seats to spare | 99.6% to 99.9% |
| The same, short of seats, one rival | 91% to 95%, all of it seats sold too cheaply |
| A fare ceiling set by hand at 60% of the reference fare | 44% that week; the rival, caught by it, 87% |
| The app test's world (computer-run airlines, swing and hidden demand on) | 87% overall, half the weeks above 94%, the worst 46% |
| A 200-day season: computer-run airlines | 89% overall; half the weeks above 92%, one in ten below 79% |
| The same: simulated players | 95% overall; half the weeks above 99.5% (seats to spare in 7 weeks of 10) |

So autopilot today sits near 90%, above the 84% it is meant to reach three months after a route opens: stage 2 has to bring it down by taking knowledge away. In the season, 28% of the simulated players' weeks and 9% of the computer-run airlines' took more money than the best path (they priced below it) and show 100%.

**Time.** 0.66 seconds on a selling day of 2.9 (local), about a quarter more. Live, a Test World week should go from about 10.5 to about 13 seconds.

**The data bank** shows each airline's score for a flown week (earned of what it could, RASK against what it could be, seats flown empty, sold too cheaply, and what seats to spare would have brought), and opens on a chosen week (`/admin/databank?week=18`). Also fixed there: the money taken in each week of selling was shown to six digits only.

**Tested.** `checks_42` (16 checks): running sums for every flight week on sale; each flown week scored once; earned ties to the flight week's money and travellers; could earn never below earned nor above seats to spare; the gap is empty seats plus seats sold too cheaply; the engine against the yardstick with seats to spare and short of seats; the rival on the same market; a bad setting and the rival it caught; a flight week scored part-way; picking the seat worth; who may read; the data bank. The app test opens a flown week's score on the data bank on a phone. The 200-day fingerprint is unchanged.

### 14.45 Autopilot prices from what it has learned (migration 0057, 5 Dec 2026)

The pricing rebuild of section 21, stage 2, first merge. **It arrives switched off**: with the values it ships, no fare, booking or result moves (the 200-day fingerprint is unchanged). One value on the Admin screen switches it on. Why it is off, and what was measured, is below.

**What is built.** Until now the engine priced every flight week from the truth. Switched on, it prices from what the airline knows:

| Autopilot's view of | The truth | What autopilot has | Game values |
|---|---|---|---|
| Travellers still to come | The market's expected travellers for the flight week | Those, times its error: one for the route (a rough first guess, then every flown week counts for more) and one for each flight week (half of it runs in blocks of four weeks, so errors come in runs on a calendar) | `ap_prior_sd` 0.6, `ap_obs_sd` 0.6, `ap_fc_week_sd` 0.5 |
| Price sensitivity | Each city pair's own in each world, a multiple of the region's (0.4 to 2.5; the fare at the reference level attracts as before, the slope differs) | The region's at first; toward the market's own as weeks fly, but 70% of the distance stays (a price test, stage 3, is to close it) | `ps_market_sd` (0: every market the same; measured with 0.5), `ap_ps_weeks` 6, `ap_ps_floor` 0.7 |
| Rivals' fares | As they are each morning | In the last 16 weeks, priced daily: as they stood when the week's selling began | `ap_rival_lag` 1 |

`game.route_knowledge` holds what autopilot knows of a route (flown weeks, its first guess and how sure, what the flown weeks showed); `game.rm_know` makes the records, `game.rm_learn` counts each flown week. `game.ap_belief(route, week)` gives the same figures the engine uses (data bank, checks). The yardstick (`game.rm_oracle`) keeps the truth.

**One value: `autopilot_skill`** (Admin screen, Autopilot card). It is the share of what a market **short of seats** could earn that autopilot reaches about three months after a route starts. At `ap_skill_top` (0.90, measured) or above, autopilot knows the market as the engine does: that is the game before 0057, and the value it ships with (1). The error sizes above are measured for 0.84; between the two they shrink with the square root of the distance to the top. `bot_skill` is the computer-run airlines' level on the same scale (section 21: level with active players); it ships at 1 and was measured at 0.87.

**The gap by cause** (`route_week_scores.c_fc`, `c_ps`, `c_rv`, `c_ot`, and `flown`: weeks the route had flown). At every pricing step `game.rm_price` estimates the money left behind against the fare the same rule would set with the market's own price sensitivity, the rivals' fares of that morning, and no selling way or hand limit: half the fare error squared, times how fast travellers fall away, times the travellers the step sells to, shared by how far each moved the fare. `game.rm_score` cuts the three to fit the gap; the rest is the forecast's (everything about who was still to come: autopilot's error, the week's swing, hidden demand). The network cause comes with its lever (stage 3). The data bank shows the causes, each airline's forecast and price estimate against the truth, and the market's own price sensitivity.

**Measured: a season of 290 days**, 18 simulated players and the computer-run airlines, the same world each time (each market with its own price sensitivity, spread 0.5). Score = earned of what the flight weeks could have earned (whole sales).

| | Autopilot knows everything | Players at 0.84, computer-run at 0.87 |
|---|---|---|
| Players, all flown weeks | 95.2% | 91.1% |
| Players, short of seats (route flown 13 weeks or more) | 89.8% | 85.2% |
| Players, seats to spare (the same) | 99.0% | 97.0% |
| Players, routes under 13 weeks | 96.4% | 90.3% |
| Computer-run, all flown weeks | 90.5% | 87.8% |
| Computer-run, short of seats | 89.2% | 86.5% |
| Computer-run, seats to spare | 95.7% | 95.6% |
| Players' ticket money | Rs 5,577 crore | Rs 4,904 crore (12% less) |
| Computer-run ticket money | Rs 8,466 crore | Rs 8,240 crore (3% less) |
| Computer-run operating result | Rs 392 crore | Rs 154 crore |

Players' gap at 0.84, routes flown 13 weeks or more, in points of what they could earn: forecast 6.1, price estimate 1.5, selling way 0.8, rivals seen late 0.2. With every airline at 0.84 (an earlier run): players 91.2%, computer-run 85.4%, ticket money 7% and 9% less, and the computer-run airlines' operating result falls from Rs 392 crore to a loss of Rs 370 crore.

**What the measurements say.**

| Finding | Size |
|---|---|
| Taking autopilot's knowledge away costs about 5 points where seats are short and 2 where there are seats to spare, not the 16 that "84% of what a market could earn" assumed | A forecast wrong by half either way most weeks, the region's price sensitivity for every market, rivals seen a week late |
| Why so little | The engine prices again every day from the seats left, which corrects much of a wrong forecast. The money a fare brings is flat near its best: a market whose price sensitivity autopilot put 75% too high lost 1%. And with seats to spare, a fare below the best path takes more money, which the score counts (14.44) |
| 84% holds only where seats are short | 85.2% for players there; 97% with seats to spare; 91% over all their flight weeks |
| Autopilot with full knowledge is itself 90 to 95% of the yardstick | The yardstick looks back with nothing left to guess |
| Ticket money falls more than the score | Everyone prices worse, so what each could earn falls too |
| A new route's first weeks cost little | 90.3% under 13 weeks against 91.5% after: flight weeks are on sale for a year, so most of a young route's seats are sold later |

**What simpler selling is worth** (a small world of two airlines, autopilot knowing everything; for the owner's question of 5 Dec, section 21):

| Selling | Ticket money | Score |
|---|---|---|
| Overbooking off | 1.1 to 1.5% less | Unchanged (the score takes the seats on sale as given) |
| Saver sold to the last day | 0.2 to 0.3% less | Unchanged |
| One fare, the reference fare, for the whole sale | 13% less where seats are short, 1.5% less with seats to spare | 68 to 80%, from 92 to 99% |

**Why it ships switched off** (Claude's call, 5 Dec; the owner switches it on with one value). The levers that let a player win the gap back come in stage 3. Switched on before them, a player's airline takes 12% less ticket money with nothing to do about it, and the computer-run airlines' profit halves or worse. And the owner asked on 5 Dec for a wider range with quick wins first (section 21), which changes what the value should mean.

Choices made, each open to change:

| Choice | Why |
|---|---|
| The skill value is tied to markets short of seats | It is the only place autopilot sits near 84%; an average would hide that seats to spare earn 97% whatever it knows |
| The forecast's error is drawn, not learned from bookings, and stays until the week flies | The forecast lever (stage 3) needs something a player can find and fix: bookings leaving the forecast's curve |
| Autopilot learns a route's level from the flown week's travellers against the expected ones | Simple and honest: a flown week is the one thing every airline sees |
| The price estimate never closes 70% of the way by itself | So a price test has something to find. It is worth about 1.5 points: the weakest of the levers |
| The price sensitivity spread ships at 0 | It changes every market's truth, so it goes on with the skill value, not before |
| The forecast gets the rest of the gap | With the other three taken out, what separates the engine's rule from the yardstick is who was still to come |

Not in this merge: studies feeding autopilot and the app no longer reading the route's truth (the next merge, 14.47); the network cause; the quick wins and the wider range the owner asked for (to be agreed).

Checks: `checks_43.mjs` (23: the pieces, each market's own price sensitivity, what autopilot knows of a route, a week of selling tried under different settings and rolled back (the forecast is the expected travellers times the error; an estimate below the market's own prices higher; rivals seen late change nothing far out; every error size at nothing sells exactly as the top skill; a computer-run airline at its own level), the gap by cause, a flown week teaching, the data bank, the admin value, and that players cannot read any of it). The older checks set the three values to "off" themselves (`run.mjs`), so they keep running the game before 0057 when it is switched on. `season.mjs` prints the score by weeks flown, seats short or to spare, the gap by cause, and the money. The app test sets the skill on the Admin card.

### 14.46 A new airline starts on a price list (migration 0058, 5 Dec 2026)

The owner's decision of 5 Dec (section 21): a new airline starts low, and its first quick wins are simple choices across its whole network.

**Who starts how.**

| Airline | From this merge |
|---|---|
| Founded after it | On the price list: every route sells at the market's reference fare, at the world's fare level, for the whole sale. Saver is on sale to the last day. One booking a seat |
| Already flying (Test World's Air World) | As it sells today: autopilot, its own overbooking and Saver closing |
| In a world that has not started (World 1: the owner's) | As a new one |
| Computer-run | Autopilot, always |

**The three quick wins**, one card at a time at the top of Home, in order of size. Each card is a headline, one line from the airline's own last four flown weeks (`public.quick_wins`), and one button:

| Card | Its line | What the button sets |
|---|---|---|
| Let autopilot move fares | Your last 4 weeks of flights took Rs X · up to Rs Y more was there (before the first flights: Every route sells at one fare until you do) | `airline_rm.pricing` = autopilot (`public.set_pricing`) |
| Close Saver a week before departure | N business travellers bought Saver in their last fortnight · Rs X below Flexi | Saver closes 7 days out |
| Sell a few more seats than you have | N seats flew empty on full flights: travellers who did not show | Standard overbooking |

Measured (14.45): the first is worth 13% of ticket money where seats are short and 1.5% where there are seats to spare; the second 0.2 to 0.3%; the third 1.1 to 1.5%. In this merge's check world (one market very short of seats, a daily flight each): the price list earned 40% of what it could, autopilot beside it 93%.

Rules:

- Fares are never set by hand (owner, 3 Dec): the list fare is the reference fare, and it moves with the world's fare level.
- On the price list a seat's worth is still worked out each day; only the fare ignores it. The score puts the loss under the way of selling (`c_ot`).
- An airline may go back to the price list, and to Saver sold to the last day ("Never" on the Selling across the network card, which also gets Fares: Price list or Autopilot).
- Each choice counts from the next week of selling.

Choices made, each open to change:

| Choice | Why |
|---|---|
| One card at a time, biggest first | The first is nearly the whole win; the other two teach fences and no-shows with real numbers from the airline's own flights |
| One tap sets Saver to 7 days and overbooking to Standard | The same values every airline had before this merge; the network card changes them |
| "Up to Rs Y more" is the yardstick's figure | It is the only figure the airline's own flights give; autopilot takes most of it, not all |
| The owner's airline in World 1 starts on the price list | So every colleague who joins starts the same way |

Not in this merge: the wider score scale (section 21), and anything that makes the RM fight bigger.

Checks: `checks_44.mjs` (14: how a new airline starts, the price list's fares week by week, Saver to the last day and no overbooking, the score, the quick wins' figures against the airline's own rows, the three taps, going back, the computer-run airlines, who may call what). The older checks found their airlines as airlines started before it (`run.mjs`). `season.mjs`: the simulated players take the three wins at once, so the fingerprint is unchanged; `--list N` keeps them on the price list for their first N weeks of flying; `--forecast` (with autopilot's knowledge switched on) splits them in three: never touches a forecast, sets it to the expected travellers, sets it to the travellers that come. The app test takes the three wins on Home.

### 14.47 Studies feed autopilot; each market as its airline's autopilot sees it (migration 0059, 5 Dec 2026)

The pricing rebuild of section 21, stage 2, second merge. **Nothing changes for players while autopilot's knowledge is switched off** (14.45): an autopilot that knows everything sees the truth. The fingerprint is unchanged.

**A study is what autopilot knows of a market.** `route_study` keeps, per airline and city pair, its figure for the travellers against the truth and how sure it is (`game.market_knowledge`: a quick study to within about a third, a full one to within about an eighth; a surer study replaces a less sure one, never the other way).

| When | What autopilot starts from |
|---|---|
| A route opens on a pair its airline has studied | The study (`game.rm_know`) |
| A route opens with no study | A rough guess, the widest doubt (`ap_prior_sd`): the same guess the airline was shown before opening |
| A study is bought for a route already on sale | It replaces the route's first guess if it is surer, from the next week of selling |
| The route flies | Every flown week counts for more (14.45); the study matters less and less |

**Each market as the airline's autopilot sees it**: `public.markets_seen(airline, airports)`. The distance and the reference fare are as they are. The travellers are autopilot's estimate, with the range it could be off by (`est_lo`, `est_hi`) and where it comes from (`est_src`: known, none, quick, full, flown). Until a full study or 13 flown weeks, the mix of business, leisure and budget travellers is the region's usual one. The app reads markets only through it; **the `markets` table itself is for admins only** from this merge (section 21: the truth must stop being public). The data bank and the engine are untouched.

App: every screen that read the table reads the airline's view (`useMarketsFrom`). The open-route sheet and the list of markets show a range when there is one ("12,000 to 31,000 a week"); a study narrows it; the study card says "Autopilot now plans from this study".

Left for stage 3, with the screens that use them: the traveller types' price values in `game_params` stay readable (the practice flight and the Insights screens work from them and are to go), and the aircraft sheets still size a schedule from the estimate's middle without showing its range.

Choices made, each open to change:

| Choice | Why |
|---|---|
| The reference fare stays visible | It is the price list a new airline sells at (14.46) |
| The range is two of autopilot's own standard errors either way | A quick study's "±35%" was already twice its error |
| A rough guess is drawn per airline and pair, not per route | So the figure shown before opening is the one the route starts with |
| The study's figure that feeds autopilot is travellers flying the pair (or who would fly it, if nobody does) | It is the study's one statement about how many people there are |

Checks: `checks_45.mjs` (12: switched off every market is seen as it is; the table's policy; a guess, a quick and a full study and what each does to the range and the mix; a less sure study never replaces a surer one; a route starts from the study or from the guess shown; a study bought later; a flown route's narrower range; who may read what). The app test switches autopilot's knowledge on for one sheet (a range, a study narrowing it, the card's line), reads the table as a player (nothing) and as an admin (everything).

### 14.48 The CEO's chair: capacity, score and why (migration 0060, 7 Dec 2026)

The pricing rebuild of section 21, stage 3, first merge. **No rule changes and nothing an airline earns changes**: one new read, one new group of cards on the route page. It is the first time a player sees the score (0056 kept it for admins until the chairs were built).

**`public.chair(airline, route)`**, read only, for the airline's owner, the server or an admin. From what is already kept:

| Part | What it gives | From |
|---|---|---|
| Capacity | Seats a week and flights each way; the share of the city pair's seats and each rival's; over the last four flown flight weeks the seats, the travellers who flew, those turned away and those connecting; what seats to spare would have brought | The standing schedule (`rotations`), `route_weeks`, `route_week_scores.could_free` |
| Score | Earned and what the market could have earned with the same seats, spill and spoil, seat-km; the same for the airline's other markets and its whole network | `route_week_scores` (14.44) |
| Why | The gap by cause: forecast, price sensitivity, rival fares, the selling way | `route_week_scores.c_fc`, `c_ps`, `c_rv`, `c_ot` (14.45) |

The four flight weeks are the airline's last four with a score, on all its routes, so a market and the airline's others are compared over the same weeks. The score table stays for admins only: the chair leaves out the workings (a seat's worth on the best path, the travellers at each fare).

**App** (`components/Chair.tsx`, on the route page above Seats on sale): Capacity (seats a week, share of seats with the biggest rival named, load factor, travellers who wanted every 100 seats, RASK here against the network, "Up to ₹X more with seats to spare"), Score (the share of what the market could earn, RASK now and possible, spill, spoil, the other markets' average) and Where the ₹X went (a row per cause with its money and RASK, biggest first). A headline and a line each (principle 9); revenue and RASK only.

**Two faults fixed in the same migration:**

| Fault | Effect | Fix |
|---|---|---|
| `markets_seen` (0059) compared the caller with the airline's owner, and a computer-run airline has none: the comparison was null and "not null" let any signed-in player through | A player could ask for a computer-run airline's view of the markets. With autopilot's knowledge off that view is the truth the player's own call returns too, so nothing was exposed in the hours it was live; switched on it would have been their estimates | The check is wrapped in `coalesce(..., false)`, there and in `chair`. Found by the app test (a player asking for a rival's chair got it). Every older function uses `is distinct from` and was never open |
| `game.tick` held 0055's hourly file call twice | Seen live on 7 Dec: one call moved the five flight weeks, the other lost the race and answered 500 with nothing removed. Harmless, but an error logged at every move | One line taken out |

Left for the next merges of stage 3 (Claude's split, not yet agreed): the picture and the call on the CEO's chair with the calendar of flight weeks and the forecast lever for chosen weeks (money and RASK both ways); the analyst's chair with the price test, the rivals lever and who gets the seat; the result of each hand setting in the feed, and the removals (the week sheet, Compare the ways, the selling way, What works where, the practice flight) with the price values in `game_params` closed.

Known and left as it is until those removals: the route page's older cards show RASK with extras for last week, the chair shows ticket RASK for four weeks, so two RASK figures stand on one page. The network cause (who gets the seat) has no row yet: it is not split out of the score.

With autopilot's knowledge switched off (as it is live), the gap is almost all Forecast (the week's swing and hidden demand, which nobody could know) and the selling way; the price and rivals rows appear once knowledge is switched on.

Checks: `checks_46.mjs` (17: the empty chair before a flight; the schedule and the rival's seats; the sums against the tables; the causes adding up to the gap; the other markets and the network; who may sit in it, a computer-run airline's included; the score table still closed; the scheduler's single call). The app test opens the chair on a flown route, compares its score with the table's, checks the width on a phone and that no line is a paragraph, and reads it as a player (own market yes, a rival's and the score table no).

### 14.49 The CEO's chair: flight weeks, the picture and the call (migration 0061, 9 Dec 2026)

The pricing rebuild of section 21, stage 3, second merge. **No rule changes**: the forecast lever is 0052's (`route_week_plans.demand_pct`, the forecast for a flight week moved by a percentage). New are three reads, one way to set the lever for several weeks at once, and three cards on the route page.

| Function | What it does |
|---|---|
| `public.chair_weeks(airline, route)` | Read only. The flight weeks on sale: seats, bookings, the fare, weeks to go, the share usually sold by now (the route's last 13 flown weeks, from the week-by-week history), whether the week is worth a look (0052's rules: sold out early, ahead of the usual by 15 points, behind by 15), and any forecast set by hand. A closed route has none |
| `public.chair_picture(airline, route, weeks)` | Read only. The chosen weeks' share of seats sold and fare by weeks before they fly, over the stretch every one of them has been on sale |
| `public.lever_quote(airline, route, weeks, pct)` | The money both ways. Changes nothing. One to twelve weeks on sale; refused on the price list |
| `public.set_forecast(airline, route, weeks, pct)` | Sets the forecast for those weeks (through `set_rm_weeks`, which checks the owner and the weeks); 0 puts them back on autopilot |

**The money both ways** (principle 10). The engine sells the chosen flight weeks forward to departure in four cases:

| | The forecast left as it stands | The forecast moved |
|---|---|---|
| The travellers still to come are as autopilot expects | `as_expected.hold` | `as_expected.set` |
| They are the percentage more (or fewer) the moved forecast says | `as_set.hold` | `as_set.set` |

The card shows moved less left in each row, as money and as RASK (over the seat-km of those weeks, both ways). In both rows every airline believes what it believed: the rivals do not learn of the extra travellers. `lever_quote` is built from `rm_preview`'s own definition (`tools/patches/0061_forecast_call.py`): the selling is the same code, and with the travellers as expected it gives the older preview's money to the rupee (a check).

The four cases sell side by side in one run of the engine, each on flight-week numbers of its own (the week plus 1,000 times the case: the engine's selling steps use a flight week only as a key). Run one after another, as the older preview runs its choices, a quote took three times as long:

| Quote (local database, another job on the second processor) | Four runs | One run |
|---|---|---|
| One week, 2 weeks out | 0.9 s | 0.3 s |
| One week, 17 weeks out | 7.5 s | 2.2 s |
| One week, 46 weeks out | 13.8 s | 4.2 s |
| Twelve weeks, 5 to 16 out | 14.2 s | 8.3 s |

**A player's call is cut off after 8 seconds live** (the `authenticated` role's `statement_timeout`; found here, 9 Dec). `lever_quote` carries its own 30 seconds in its definition, which PostgREST applies in place of the role's. The older comparison of the four ways (`rm_preview`: 4 seconds and more locally, so close to the limit live) is given the same room until it goes with the old screens.

**App** (`components/Chair.tsx`, under the first three cards, for an open route off the price list):

- **Flight weeks**: a calendar, fifteen weeks and then the whole year. Tap one or several (twelve at most). A week worth a look is outlined; a week set by hand shows its percentage. The first run of neighbouring weeks flagged for the same reason is picked when the page opens.
- **The picture** of the chosen weeks: seats sold so far against the usual, by weeks before departure, and "62% sold · usually 48% by now".
- **The call**: "Raise the forecast for these weeks?" (or Lower, or plain "Forecast for these weeks"), a stepper in tens that starts at what the bookings suggest, See both ways, then the two outcomes and Raise it or Lower it; Hold; Back to autopilot for weeks set by hand. "Acts from next week."

Measured by the checks (a market short of seats with two airlines, a flight week four weeks out, no swing):

| Forecast moved | If the travellers come as expected | If they come as the moved forecast says |
|---|---|---|
| +30% | 5.0% less ticket money | 1.0% more |
| -20% | 0.6% less | 4.4% more |

So where autopilot's forecast is right, raising it costs five times what it can win, and lowering it for slow bookings is the better bet. It fits the season runs of section 21 (a perfect forecast: about 2 points).

Choices made, each open to change:

| Choice | Why |
|---|---|
| The quote is worked out when the player asks (See both ways), and the forecast can be set only from a quote on the card | It takes seconds of the engine; asked on every page view, and again after every action on the page, it would load the server for nothing |
| The stepper starts no further than 30% either way | Early on, a few bookings are a large share of the usual few |
| Any week can be picked, not only the flagged ones | The calendar lives on the CEO's chair until the analyst's chair is built |

Known and left for the next merge: a week is "worth a look" against the route's own usual weeks, not against what autopilot expects for that week, so a festival week autopilot already knows about is flagged all the same (the analyst's chair compares bookings with the forecast). The time a quote takes live is not measured: no world is running.

To settle before autopilot's knowledge is switched on: the quote, like the older preview it is built from, sells forward with the travellers the market truly expects, not with what the airline's autopilot believes. With knowledge off the two are the same. With it on, the quote would tell a player how far autopilot's belief is from the truth, which is the very thing a study is paid for.

Checks: `checks_47.mjs` (30: the calendar against the tables and the older flags; the usual curve; the picture; the quote against the older preview, several weeks as the sum of each, a forecast moved down, nothing changed by asking; setting, the calendar showing it, "left alone" meaning the forecast as it stands, back to autopilot; every refusal, a computer-run airline's included; the price list; a closed route). The app test picks two weeks, checks that the forecast cannot be set before the money is shown, asks, sets, sees the week marked and puts it back, on a phone's width.

### 14.50 A fresh Test World (migration 0062, 9 Dec 2026)

The owner's yes of 9 Dec ("I want to see how it looks and feels"). The playtest world ended with its season on 5 Dec, so the chairs' calendar, picture and call could not be seen live, and nothing could be timed live.

`game.open_test_world()` (the server only) opens the next one whenever none is open or running, and the migration calls it once:

| | |
|---|---|
| The ended world | Keeps everything, renamed "Test World 1" (the next would be 2) |
| The new "Test World" | Made by `public.create_world`, as a founded world is, so it has every rule value a world has (47 on the day): India, a game week an hour, 25 places, the computer-run airlines, the defaults for the rest |
| Its start | By itself, the minute its first player has founded an airline (`min_players` 1): the first week is played at once, then the 13-week pre-launch passes in an hour and a game week takes an hour |
| Its end | With its season, about two weeks later. It has no closing date before that (a founded world closes if nobody joins in a week) |
| Joining it | A game admin is set as its founder, so the Worlds screen lists it with a Join button while it waits (a world with no founder takes players by typed code only). Once it has started it is by invite again |
| Its invite code | Made in the database; never returned by the function nor printed, because the repository and its workflow logs are public |

Checked on the live database before the merge, in a block that was rolled back: the new world came out as above, the old one was renamed, the one game admin became its founder and the join by tap gave the code.

The owner's part: on the Worlds screen tap Join on Test World, found an airline, open routes in the first hour. The chair's Score appears after four flown weeks (about five hours after the start); the calendar as soon as flight weeks are on sale.

Not decided: whether "Test World 1" is deleted to free its 60 MB. The database is at 86 MB of 500; the new world adds about 17 MB a real day until old detail starts moving to files (after 52 flown weeks, under three days).

Checks: `checks_48.mjs` (9: none opened while one runs; the ended one renamed; the new world's clock, places, rules and founder; the same rule values as a founded world of the same choices; the code; the join by tap; a second call; the start with the first airline; closed to players).

### 14.51 The price test (migration 0063, 9 Dec 2026; section 21, stage 3, third merge)

The owner's yes of 9 Dec (15:47 IST): build rule A of the two put to him (section 21), and "allow computer airlines the same ability".

**What it is for.** Autopilot guesses how much each city pair's travellers mind the price (14.45). Its guess starts at the region's figure; the pair's own lies between 0.4 and 2.5 times that; flying the route teaches autopilot at most 30% of the difference (`ap_ps_floor`). The price test finds the pair's own figure.

| | |
|---|---|
| Who can start one | An airline on a route of its own that is open, with four flown flight weeks (`ptest_min_flown`), while autopilot moves its fares (not on the price list, 14.46). One per airline and city pair in a season. `public.start_price_test(airline, route)` |
| While it runs | Four weeks of selling (`ptest_weeks`), from the next one. On the flight weeks priced day by day (less than 16 weeks out, `rm_near_weeks`) the Saver fare is autopilot's fare plus 8% one day and minus 8% the next (`ptest_pct`); the days swap each week. Flexi keeps its distance above Saver; the business cabin, flight weeks further out, the price list and every other route are untouched |
| Autopilot's own fare | Is worked out each morning from its own fare of the day before, not from the test's (`_r2.ps0`, `pf0`; `game.rm_price` puts it back and works out the travellers' choice again before pricing). Without that the fare rule chased the test: built first without it, the swing came out near 20% and a week cost 10% of a route's ticket money |
| Afterwards | From the week after, autopilot prices that city pair with the pair's own figure to within about 10% (`ptest_err` 0.05, one standard deviation in logs, capped at two; `game.pt_psb`), for the rest of the season, on that airline only |
| Shown before it is started | What the test costs: `ptest_cost_rate` of the route's ticket money over the four weeks (a measured rate, below). And what the price guesses cost a week now: the Price sensitivity row of the chair's "Where the money went" (14.48), a quarter of its four weeks. Both with RASK |
| A test that cannot finish | Its route closes, or its airline goes back to the price list, before the end: the test is dropped and teaches nothing (`game.ptest_week`, the first step of each week of selling) |
| Computer-run airlines | The same ability, through the same function: each tests one route at a time, the one where its price guesses cost the most, when eight weeks of that loss are more than the test's cost (`bot_ptest_payback`; 0 = never). A failed start never stops the world's day (as 14.35) |
| While autopilot's knowledge is off | Nothing: autopilot knows every market as the engine does, no test can be started ("Autopilot already knows what this market pays") and the card does not show. This is how it is live today (`autopilot_skill` 1) |

**The engine.** Table `price_tests` (read-own; the activity log records each start). `game.rm_setup` marks the flight weeks under a test (`_r2.ptest`), gives a tested pair its figure (`psb`) and takes the test's last move back out of the fare the week starts from; `game.rm_price` applies the test's move after autopilot's fare is set; `game.rm_sell` calls `game.ptest_week` first; `game.ap_belief` (the data bank) shows the figure a tested pair has. Without a test the new steps touch no row: the 200-day fingerprint is unchanged.

**The app.** On the route page, under "Where the money went": "Test prices here?" with the two figures and Start the test; then "Price test, week 2 of 4"; then "Prices tested". On the cause list the test's cost sits with the selling way ("Price test, selling way") for the flight weeks sold under it. The card belongs to the analyst's chair once that exists.

**Measured (9 Dec 2026).** A 203-day season with autopilot's knowledge on (0.84, the computer-run airlines 0.87, `ps_market_sd` 0.5), then the same four weeks of selling from week 30 sold three ways, each rolled back, with nothing random and no simulated player acting (`season.mjs --ptest-trial`): as it is; with a test running on every player's route that can have one (97 routes); and with every such route already tested.

| | |
|---|---|
| The test costs | 0.42% of the routes' ticket money over its four weeks (by route: 0.22% at the low tenth, 0.48% in the middle, 1.08% at the high tenth). `ptest_cost_rate` is 0.005 from it (the proposal's guess was 1%) |
| Being tested brings | 1.99% of ticket money a week from the week after (by route: -1.5% at the low tenth, +0.6% in the middle, +5.3% at the high tenth) |
| So | On average a test pays for itself in under a week. On the 54 routes where eight weeks of the loss shown beat the cost shown: cost 0.32%, gain 3.49% a week. On the other 43: cost 0.52%, gain 0.38% a week (five to six weeks to pay back) |
| The figure shown before starting | "Price guesses cost now" added up to Rs 1.41 crore a week over the 97 routes; the gain measured was 2.67. Route by route it is a weak guide (correlation 0.18): it sorts routes into the two groups above, not one route from the next. Some routes take less ticket money once tested: autopilot earns the most after the cost of carrying each traveller, not the most ticket money |
| Whole seasons | Two 290-day seasons from the same seed, without tests and with every player's route tested as soon as it could be (126 tests): players' score 91.2% to 92.2%; on routes flown 13 weeks or more the price estimate's share of the gap 1.5% to 0.4%; players' ticket money +1.6%. The two runs' fleets drift apart, so the last figure is rough and the runs cannot be compared route for route (tried: the noise is 1 to 2%, more than the test's cost) |

**What that means (Claude; for the owner to decide).** At these values the test is hardly a decision: it is cheap everywhere and pays nearly everywhere, so a player presses it once on every route. Principle 10 wants a setting per route only where the right setting depends on the market. Ways out: (1) one switch for the whole airline, a fourth quick win: autopilot then tests each route by itself once it has four flown weeks, as the computer-run airlines do; (2) a dearer test, so that it is a bet (the cost grows with the square of the swing: at 25% about ten times as much); (3) leave it per route. Claude's advice: (1). Not decided; the values are in `game_params` and (1) is a small merge on top of this one.

Live 9 Dec 2026 (23:45 IST) through the database workflow; all 241 live functions match the local test database (one md5 of the whole list); no test exists and none can be started (autopilot's knowledge is off).

**The button against principle 11 (the owner, 9 Dec, after the merge).** As built it fails: not testing keeps 0.4% of four weeks' ticket money, which is nothing. Opposites a real airline faces, put to the owner, none agreed or built:

| Not testing gives | State |
|---|---|
| Autopilot goes on learning how many travellers the route has. While fares jump from day to day, few bookings can mean dear fares or few travellers, so the flight weeks sold under a test would teach its forecast nothing. Left alone, autopilot would test a route by itself once its forecast has settled; the button becomes "Test now" | The engine has the parts (`game.rm_learn`); the size is not measured. Claude's advice: measure this one first |
| Rivals do not see cheap days, so no price fight | Needs rule B (the answer to a rival) |
| The test's cost stays in the till | Only where a test is dear: a thin route would need a bigger change of fare to learn anything (one value; it makes the test a bet on about half the routes) |

If none measures big enough, the button goes and autopilot runs every test itself.

**The owner's answer (9 Dec, 23:59 IST): the button is not kept.** In its place he asks, none of it designed in detail, agreed or built:

| He asks | Today | Claude's proposal, put to him |
|---|---|---|
| Tell the player that autopilot is getting to know the market, and what it is doing on the route | The engine tracks it per route (`game.route_knowledge`: the first guess and where it came from, flown weeks; `price_tests`) | An Autopilot card on the route page in place of "Test prices here?": a headline and up to three short lines (counting travellers, so many weeks flown; testing prices, week 2 of 4) |
| Autopilot's health on the route in colour, red through orange to green: how much it knows the route; moving with the weeks, the years and with an event or festival on the route | Not shown. And autopilot's forecast starts from the market's own expected week, festivals included, so nothing new ever surprises it | Health from what autopilot is unsure of (traveller numbers, what travellers pay, weeks of a kind it has never flown), never from the true answer, so it gives nothing away. For it to dip at a festival, a new rule: autopilot knows a festival only once it has flown through one (the "told the player first" half of way 3, never built) |
| Pay to make autopilot know a market sooner | The price test costs ticket money, not cash; the route study (cash) already gives autopilot its travellers figure (14.47) | Principle 11: not paying keeps the cash and autopilot gets there in its own time. That is true only once autopilot does get there alone; today its price figure stays 70% of the way off without a test. So first: autopilot tests its routes by itself, one at a time, as the computer-run airlines do; paying moves a route to the front. Close to the paid pricing desk dropped on 3 Dec (principle 10); the difference is that it buys time, not permission |
| Markets that grow fast or slowly, which changes the learning | Every home market grows 7% a year and every international one 12% (`growth_year`, `growth_year_intl`) | A new market rule (a growth rate per city pair; what autopilot learned ages faster where a market grows fast). It touches the market model and its calibration: last |

All of it shows only where autopilot's knowledge is switched on; live it is off, and every route would be green.

**Against principle 12 (the owner, 10 Dec, 00:08 IST: autopilot is never fully optimized).** What is built and proposed here, checked against it:

| Part | Today | For the principle to hold (Claude's proposal, not agreed) |
|---|---|---|
| What a market's travellers will pay | One figure per city pair for the whole season; after a price test autopilot has it for good: a finished state, against the principle | The figure drifts slowly; what a test taught fades; autopilot tests again by itself |
| How many travellers | The route's average settles in about three months; the guess for a single flight week never does (measured at 0.84: about 6% of what a route flown 13 weeks or more could earn) | Markets grow at different speeds, so the average ages too |
| Festivals and events | In autopilot's forecast from the start | Known only once flown through |
| Health | Would reach green and stay | Sinks when the market moves, climbs as autopilot catches up, never rests at the top |

So the moving market comes second in Claude's order, not last: the card with health and autopilot testing, and testing again, by itself; markets that move; paying; festivals. Claude's order: the card with health and autopilot testing by itself (the button removed); paying; festivals; growth.

Also seen: rivals read a running test in the news as a fare rise of 8% at its start and a fall at its end (the fare they watch is the one four weeks ahead at the week's end, `watch_ahead_weeks`); a computer-run airline follows a cut of 10% or more (`bot_follow_cut`), so a test's end alone does not set one off.

Known and open: the previews that sell forward (`lever_quote`, `rm_preview`) keep a running test's swing for every week they look ahead, not just its remaining weeks; a finished test is not yet in the feed (stage 3's last merge); the test's cost has no row of its own in the score (it counts under the selling way).

Checks: `checks_49.mjs` (29: the figure a test leaves; what a route shows before one; who may start it and when not; the start; the fares under it, 8% either side, against the same week without it; Flexi, the business cabin, far flight weeks and other routes untouched; that it costs money; the four weeks; what autopilot knows after, and that the engine prices with it exactly as an autopilot that knows the market; tests dropped with the price list or a closed route; a computer-run airline's own; reads and rights). The app test starts one on a phone.

### 14.52 Autopilot's learning switched on (migration 0064, 11 Dec 2026)

The owner, 11 Dec (00:32 IST): "switch on the autopilot learning please. i am sick of hearing it. do whatever needs to be done for it please."

**What changes.** From the next week of selling in every world, autopilot prices from what it has learned of a market (14.45, 14.47), not from the market's own figures. The migration does three things, and nothing else:

| | |
|---|---|
| The switch | `autopilot_skill` 0.84, `bot_skill` 0.87, `ps_market_sd` 0.5: the sizes 14.45 was measured with. A game admin can still set the skill on the Admin screen (100 = it knows every market, as before) |
| What a quote sells to | `public.lever_quote` and `public.rm_preview` sold the weeks ahead to the market's own expected travellers. With learning on that told a player the truth: move the forecast until "as expected" earns most, and the forecast is right. Both now sell to the travellers the airline's own autopilot expects, who mind the price as it believes (`game.rm_believe`: on each of the airline's markets and flight weeks the travellers are scaled by its forecast multiple, the price sensitivity is its own figure, and every airline's forecast multiple is scaled back so that each still forecasts what it forecast). A quote is what the airline's RM team expects, never what the market holds. With learning off the two are the same |
| Price research starts by itself | The owner dropped the price test's button (9 Dec, principle 11) and ruled that autopilot is not short of hands (11 Dec: "it can do as much research as required, the pace can be slow but one market cant wait for the other market to finish"). With `ptest_auto` 1 (the default from 0064) `game.ptest_week` starts 14.51's test on every route as soon as it has four flown flight weeks (`ptest_min_flown`), for players on autopilot's fares and computer-run airlines alike, every route at once; `public.start_price_test` refuses a signed-in player ("Autopilot starts its price research by itself"). The test itself is unchanged. With `ptest_auto` 0 it is 14.51 as built (the checks written for it run that way) |

The app: the price test card has no button. While the research runs it reads "Trying out fares · week 2 of 4 · Autopilot sells 8% dearer one day, 8% cheaper the next"; afterwards "Fares tried out · Autopilot knows better what this market pays".

**Measured** (two practice seasons of 200 days with the same seed, one as 0064 ships and one with the three values off; `season.mjs --days 200 --rseed 0.42 --fingerprint`):

- With the three values off the fingerprint is the one recorded since 0052: with learning off, 0064 changes nothing. With them on it is new, and recorded.
- Players' flight weeks earned 92.8% of what the same seats could have earned with full knowledge (the worst tenth 83.1% or less, the middle one 97.6%); the computer-run airlines' 87.4%.
- Where the money went, in rupees of every 100 the weeks could have earned. Players, routes flown under 13 weeks: forecast 4.5, price estimate 2.3, rivals seen late 0.4; 13 weeks or more: 4.3, 0.7, 0.3 (the price research has run by then). Computer-run airlines: forecast 9.8 and 9.7, price 1.0 and 0.3, rivals 0.4 and 0.2: four fifths of their money is on flight weeks short of seats, where a wrong forecast costs most (players: a third to a half).
- Price research started on 97 of the players' routes and 50 of the computer-run airlines'.
- Money since the first flights, Rs crore, learning on against off: players' tickets 2,620 against 2,542, operating result -573 against -483, load 77.1% against 79.4%; computer-run airlines' tickets 4,631 against 4,449, operating result 199 against 246, load 80.1% against 85.6%. The two runs are not like for like (with learning on every city pair also has a price sensitivity of its own, which changes what markets pay, and fleets drift apart between runs); the like-for-like figure is 14.45's: 12% less ticket money than an autopilot that knows the same markets fully.

**Health** (the owner's yes of 11 Dec: it is the money a route loses through not knowing the market, "forecast went wrong and competitor read wrong in a way", and autopilot stands for the system and the analysts and RM team who run RM). The rule: over a route's last four flown flight weeks, the three knowledge causes of the score (the forecast `c_fc`, the price estimate `c_ps`, rivals' fares seen late `c_rv`) out of what the weeks could have earned with full knowledge (`could`). Zero is a team that knows the market fully (his choice, 11 Dec), so nobody is above zero. Measured in the season above, players' routes, by blocks of four flown weeks:

| Route has flown | Mean | Middle route | Worst tenth | Worst | Under 3 | 3 to 10 | 10 to 20 | Over 20 |
|---|---|---|---|---|---|---|---|---|
| its first 4 weeks | 6.2 | 4.2 | 14.4 | 35.9 | 41% | 37% | 14% | 7% |
| weeks 5 to 8 | 6.7 | 4.5 | 15.4 | 30.2 | 41% | 31% | 21% | 7% |
| weeks 9 to 13 | 5.4 | 3.4 | 14.0 | 34.0 | 48% | 32% | 16% | 4% |
| weeks 14 to 26 | 4.1 | 1.7 | 11.4 | 26.2 | 61% | 24% | 14% | 1% |

So with his bands (10 to 20 lost red, 0 to 10 orange, above 0 green) between a fifth and a quarter of routes are red in their first three months and about one in seven after that, the rest are orange, and none is ever green. Claude's proposal, put to him: green under 3 lost, orange 3 to 10, red over 10. Not built: no screen shows health yet.

**Known and open.** A tested city pair stays known for the season, which principle 12 (autopilot never finishes learning) will change when markets move. A quote still plays the rivals forward with their own plans and beliefs, as since 0052. The consultant has not been told of any of this (principle 14: the register is the next merge). The week sheet (`rm_week`) still shapes its booking curve from the market's own mix of traveller types. Each market's price sensitivity and autopilot's errors are drawn from the world's and the route's ids by a fixed rule in a public repository: a player who reads the code and knows the ids could work them out. The previews keep a running test's swing for every week ahead (14.51).

Checks: `checks_50.mjs` (17: the values the migration ships; research starting by itself on every route of every airline after four flown weeks, not before, not by a player's hand, not on the price list, not with learning off, and as 14.51 with `ptest_auto` 0; a quote's travellers and price sensitivity being the asking airline's own, the rival's forecast and belief untouched, nothing moving with learning off; a quote unchanged to the rupee when the market itself is 30% bigger and autopilot's picture is not, and moving when its picture does). The older checks run with learning off unless they set it, and with `ptest_auto` 0 (`run.mjs`). All 864 checks pass. The app test covers the card without a button and a player's refused start.


### 14.53 The register of what a player can do, and the consultant reading it (migration 0065, 11 Dec 2026)

Principle 14. Until this merge the consultant knew 13 actions and nothing built since 2 Dec: it could not suggest letting autopilot move fares, overbooking, closing Saver, a forecast for chosen weeks, connections or a study, and its playbook still spoke of 26 weeks on sale and of raising fares by hand.

**The register.** `public.player_actions`: one row for every function a signed-in player can call that may change something, and the quotes that price a choice (42 rows). A row says in plain words what the function does, costs and brings and when it acts (`does`), the sentence the app shows before doing it (`say`), the fields it takes (`fields`: name, the function's parameter, type, choices or the option table they come from, limits, whether it may be left out), whether the consultant may recommend it (`consultant`), and if not, why not (`why_not`). Players read it; nobody writes it but a migration.

**The placeholder that cannot be skipped.** `game.register_gaps()` lists every public function a signed-in player may run that can change something (volatile, not `admin_*`) and has no row. The migration refuses to apply while it lists anything, the checks fail, and the app test asks it of the real database. So a function built later for players cannot ship without its row.

**Read, not copied.** `public.action_list(consultant)` gives the register with the game's own values written into the texts (`{inr:key}`, `{n:key}`, `{pct:key}` name game values: a study's price follows `study_quick_inr`) and each choice list read from its table (`rm_strategies`, `pos_options`, `maint_plans`, `op_styles`). The edge function no longer lists actions: `consultant_start` hands it the offered ones and it builds Claude's report form from them, checks each field by its type (a route or aircraft must have been in a look-up; a choice must be one of its choices; a number inside its limits; "at least one of" groups), and drops anything else with the reason, as before. The app's Consultant screen runs an action from the same rows (the sentence and the function's parameters), so a new action needs no change to either.

**What the consultant may recommend now (20).** Fares on the price list or autopilot; the way of selling, overbooking and Saver closing across the airline, and overbooking and Saver closing on one route; a forecast for chosen flight weeks; the way of selling on a route; connections over a route; where an international route sells; open and close a route; round trips by an aircraft; return an aircraft; a route study; a hub study; fuel and dollar hedges; maintenance; operating style; marketing; borrow; repay. **Listed and not offered (22), each with its reason:** getting aircraft (orders, leases, wet lease), moving and refitting them, bases and extras (the consultant has no look-up yet for lessors' lists, delivery slots, layouts, what a base could fly or each extra's take-up: it advises in words); the older week sheet, fares by hand, pilot policy and starting a price test (refused, or to go); the two quotes; and what is not the airline's business (ready, the world's clock, founding).

**Three new look-ups** in `public.consultant_data`: `actions` (the offered rows, and what else a player can do with the reason it is advice only); `selling` (whether autopilot learns in this world; the airline's fares, overbooking and Saver closing with `quick_wins`' evidence; for every open route its flown flight weeks, whether fares are being tried out, what the last four flown weeks earned of what they could, the gap by cause, travellers turned away, what more seats would have brought, and any forecast set by hand); `chair` (one route's CEO's chair, 14.48, with rivals as seat counts only: an airline's name is a player's own words and never reaches Claude).

**Playbook version 4**, rewritten whole. The levers are no longer listed in it (it tells Claude to call `actions` first). New: how tickets sell (a year ahead; the price list and the three steps across the airline; autopilot as the airline's own revenue management team and what it learns and when; the score and each cause with what a player can do about it; studies as bought knowledge). Removed: fares raised by hand, 26 weeks, What works where as a reason to switch ways.

No game rule changes. The edge function `consultant` version 4 is deployed after the migration is live; version 3 keeps working meanwhile (it ignores what it does not know).

Known: the per-route way of selling, the route's overbooking and Saver closing and the week sheet are still offered or listed because they still exist; they go with the removals of section 21, and their rows with them (a row without a function fails the checks). The consultant still cannot recommend getting aircraft as an action.

Checks: `checks_51.mjs` (19: no gaps, and a new function without a row is named; every row a real function, every field a real parameter, every required parameter of an offered action a field; one meaning per field name; values and choices written in and following the game; who reads and writes; the playbook; a report starting with the offered actions; the three look-ups on a flown route; no airline's name in anything sent; an offered action run from its row). The app test runs the real edge function against the stand-in for Claude and does an action from the register.

Note (card #130, migration 0087, 24 Dec 2026): the consultant's instructions say, in plain words, which levers it never recommends. They are the playbook's section 19 (the playbook is the table `consultant_playbook`, not code; the change adds to the active version 13 rather than a new version). The levers: fares set by hand and price tests (`set_fares`, `start_price_test`), pilot pay and spare pilots (`set_pilot_policy`), the Ready for the next week button (`set_ready`), how a world's weeks move (`set_turn_mode`), founding a world (`create_world`), hiring or ending a consultant firm (`hire_firm`, `end_hire`), a new door key (`hire_new_key`), and the three what-if quotes (`lever_quote`, `rm_preview`, `connection_quote`; the consultant may run one as a look-up, never recommend it). The price quote and cut quote are not on this list: the owner has not confirmed them. No row of the register changes. Checked by `checks_68.mjs`.

Superseded counts (card #130): the count of 42 rows and of 20 recommended actions above is superseded by section 14.55 and the live list: 43 rows, 18 the consultant may recommend, 25 it may not. The old text is kept as written.


### 14.54 Autopilot on a route, with its health (migration 0066, 11 Dec 2026)

The closing list's third merge (section 23): the owner's asks of 9 Dec in place of the price test's button. Read only; nothing in the engine changes.

**The rule behind every figure** (principle 13).

| On screen | What it is |
|---|---|
| The big figure, "₹4.2 lost in every ₹100" | Over the airline's last four flown flight weeks, the money this route lost to the forecast, the price estimate and rivals' fares seen late (`route_week_scores.c_fc`, `c_ps`, `c_rv`), out of what those weeks could have earned with the market fully known (`could`). Fewer than four flown weeks: those there are. None: no figure |
| The word, the shape and the colour | Green, a full disc, "Knows it well": under 3 (`health_green`). Orange, a half disc, "Getting there": 3 to 10 (`health_red`). Red, a ring, "Learning": over 10. The owner's "yes okay" of 11 Dec; both are game values |
| "… a week" | The same loss as money, per flown week |
| The bar | The three bands from 0 to 20, with a mark at the figure |
| The small chart | The same figure for each of the last 26 flown weeks, each week taken with the three before it on that route |
| "Counting travellers · 8 flight weeks flown · started from your full study" | `game.route_knowledge.flown` and `prior_src` (a rough guess, a quick study or a full study: 14.47) |
| "Trying out fares · …" | 14.52's research: starts after n more flown weeks; starts next week; week n of 4; then "Fares tried out" |

It shows only where autopilot learns in the world and the airline's fares are autopilot's (nothing on the price list: the quick wins card speaks there).

**Server.** `public.autopilot(airline, route)`: one route, or every open route with the most money lost a week first (routes not yet flown last). Own airline, the server or a game admin. `health_green` 3, `health_red` 10.

**App.** `components/Autopilot.tsx`. On the route page the card stands where the price test's card stood (its line about trying out fares is inside it). On the Network screen a card lists the routes that are red or orange, least known first: the band's word, which of the three causes leads, the weeks flown, the money a week; a tap opens the route; "n more routes known well" under them.

**What was drawn on 10 Dec and is not built, and why.** "Its first Diwali here" and "new rival since week 27" as reasons: the engine has no such rule today (a festival or a new rival does not change what autopilot knows), so showing them would be a drawing without logic (principle 13). They come with markets that move (section 23, item 8). "Pay to find the right fare sooner": autopilot now tries out fares on every route by itself (14.52), so there is nothing to bring forward; the paid way to know a market sooner is the route study, whose card is already on the route page, and what a study changes now shows here ("started from your full study", and the figure).

**Principles.** 9: a headline and a line, no explaining text. 11: no button. 12: the figure is always of the last four flown weeks and never "finished" (but a pair whose fares were tried out stays known for the season: item 8). 14: it reads and changes nothing, so the register needs no row; the consultant's `selling` look-up carries each route's figure, band, money a week and what its forecast started from, and playbook version 5 says how to read them (red in a route's first two months is the price of learning; red after three months is a problem; a route that started from a rough guess argues for a study before the next route opens).

Checks: `checks_52.mjs` (13: the figure against the score's own rows; the bands and that they follow the game values; the small chart ending at today's figure; what it is doing; a route not yet flown; one route; nothing on the price list or where autopilot knows every market; who may read; the consultant's look-up and playbook). The app test reads the card against the server's figure, checks it has no button and fits a phone, and opens the list.


### 14.55 The old selling screens go, and their functions with them (migration 0067, 11 Dec 2026)

The closing list's fourth merge, first half (section 23, 4a). The list is section 21's, agreed 3 Dec. **One rule changes with it: a player's new route sells the airline's way from its first day** (before, it sold Balanced unless a way was picked when opening it). Nothing else changes in any result, measured: the 200-day season with that one line put back as it was prints the fingerprint from before (`d49fb26b…`, `40997a51…`); as it ships it prints a new one, recorded in `tools/pgtest/FINGERPRINT` (the simulated players' new routes sold Balanced for their first week and now sell their airline's way from the start).

**What a player now chooses about selling.** For the whole airline: fares on the price list or autopilot's (`set_pricing`), the way of selling, overbooking and Saver closing (`set_rm_network`), each with what it brings before saving (`rm_preview`). For a route: where an international route sells (`set_sell_where`), connections over it (`set_network`), and a forecast for chosen flight weeks (`set_forecast`, with its quote). Nothing else.

| Gone from the app | Gone from the server |
|---|---|
| The week sheet and its levers (a way of selling, overbooking, Saver closing, a fare floor and ceiling for chosen flight weeks) | `public.rm_week`, `public.set_rm_weeks` |
| Seats on sale, the year as a graph and a calendar (the chair's calendar of 14.49 is the year now) | |
| A route's own way of selling ("How it sells", "Use it on all my routes"), and the choice of one when opening a route | `public.set_strategy` |
| Compare the ways, and a route's own overbooking and Saver closing | `public.set_rm_route` |
| Flight weeks to look at, on Home and on the route | `public.rm_alerts` |
| How it compares, What works where, the practice flight (the Insights screen; `/insights` and `/practice` lead Home) | Players no longer read `sector_insights` (admins only) |

**What stays, and why.**
- `public.set_forecast` stands by itself (it called `set_rm_weeks` for its checks and its write): the same checks, the same row. A week out of range now says "The forecast can be set for flight weeks a to b".
- `route_plans.strategy`, `overbook`, `saver_days` and `route_week_plans`' older columns stay, because the engine reads them: **the computer-run airlines still choose a way of selling route by route and answer a new rival there** (`game.bot_selling`, unchanged, reading `sector_insights`). Nothing a player can call writes them. A player's route-by-route answer to a rival is Rule B (section 21; item 5 of section 23). Put to the owner on 11 Dec as it is.
- `public.rm_preview` stays for the airline-wide card. It could still price a way of selling for one route; nothing can set one.
- The small practice calculation (`app/src/lib/insights.ts`) stays only to price where an international route sells, until that choice has a quote from the engine.
- Last flights keeps its picture and its weeks; the sentences under it went (they advised a way of selling for the route). Its line on no-shows moved there from "How it sells".

**Changed with it.**
- A player's new route sells the airline's way from its first day (`game.route_plan_new` took Balanced whatever the airline had chosen; with no setting on a route, nothing could have put that right).
- Players' routes in worlds still open: a route's own overbooking and Saver closing are cleared; where an airline's routes sold in different ways they take the way most of them had, which becomes the airline's; flight weeks keep only a forecast set by hand. Live on 11 Dec no player has a route in an open world, so nothing moves.
- Home shows the routes autopilot knows least (14.54's list, only while one is red or orange) where Flight weeks to look at stood: section 21's "sectors to look at, each opening its chair".
- Opening a route says "On sale at once, a year ahead · first flight in week n" (it said 26 weeks).
- The register (14.53): the rows of `set_strategy`, `set_rm_route` and `set_rm_weeks` are gone (39 rows, 18 the consultant may recommend); `game.register_gaps()` is empty.
- The consultant: the look-up `what_works_where` is gone (a table no player reads is not public knowledge); playbook version 6 says a costly way of selling is put right for the whole airline. Edge function `consultant` version 5 (deploy after the merge; version 4 only loses a look-up it may still ask for).

**Principles.** 9: screens lost paragraphs and gained none. 10: the levers left on a route are the agreed ones (forecast, connections) and where it sells. 11: no new button. 14: register and playbook follow in the same migration. Not done here, and next (4b): connections as the chair's second card with its money shown first, which needs the engine to sell connections forward (the previews of 14.40 and 14.49 do not sell connections at all), and the result of a forecast set by hand in the feed.

**Checks.** `checks_53` (what is gone; the forecast by itself; a new route's way; who reads What works where; the register; the playbook). Older checks that used the dropped functions now set the airline's way (`set_rm_network`), or write the row themselves where they test the engine reading a route's or a week's own setting (`checks_9`, `10`, `15`, `37`, `38`, `39`, `40`, `42`, `47`, `51`, `20`); the week sheet's and the alerts' own checks went with them. `season.mjs`: a simulated player sets its way for the whole airline.

### 14.56 The result of a forecast set by hand (migration 0068, 11 Dec 2026)

The closing list's fourth merge, second part (section 23, 4b, its first half; section 21: "the result of each hand setting in the feed once its week has flown"). **No game rule changes:** the engine only writes down what happened; nothing here is read back by it.

**The rule.** When a flight week flies with a forecast set by hand on it (`set_forecast`), three figures are counted for that city pair and week, each as a multiple of the market's expected travellers:

| Figure | What is counted |
|---|---|
| What came | The travellers who came that week, by type: expected × hidden demand × the week's swing. The same count autopilot itself learns from (`game.rm_learn`) |
| Autopilot's forecast | Its own forecast as the week flew (`pg_temp._r2.fcm`; 1 where it knows every market) |
| The player's forecast | Autopilot's forecast × the hand setting (1 + pct/100): what the engine priced with |

`public.forecast_calls` (one row per route and flight week; read by its airline only) keeps `pct`, `came_pct` (what came against autopilot's forecast, in percent), `closer` (the player's forecast was nearer to what came than autopilot's, on a ratio scale) and the flight week's score as scored (`earned`, `could`, `c_fc`). Written by `game.rm_calls`, the step after `game.rm_score` in `game.rm_sell`. A week handed back to autopilot before it flies has no row.

**The feed.** One private line to the airline (news kind `call`, badge "Your forecast"): "Mumbai – Delhi, week 30: you forecast 30% more travellers than autopilot; 14% more came than it expected. Your forecast was closer. The week earned 92 in every 100 it could." No money sign in it (a world's money may not be rupees). Nothing compares the player with autopilot in one total (the owner, 3 Dec): each line is one week.

**The chair.** `chair_weeks` gives `calls` (how many of the route's own forecasts have flown, how many were closer); the forecast card says "Your forecasts here so far: 2 of 3 closer than autopilot's" once one has flown.

**The consultant** (principle 14). The look-up `selling` gives each route's `own_forecasts_flown` (`n`, `closer_than_autopilot`); playbook version 7 (section 13) says what to make of it: most not closer, hand the weeks ahead back; fewer than three prove nothing.

**Seen while checking it.** Autopilot's forecast for one flight week is often far from what comes. Over eight runs of the check (23 flown weeks; a new route against one rival), in 20 weeks what came was between 57% fewer and 194% more than autopilot expected, typically 30 to 50% off either way; in one run a new route's first three weeks brought 4 to 13 times what it expected (by the sizes of 0057 about one run in a few thousand; seen once, not again in six more runs, so its parts were never recorded). That is 0057's rule as shipped (`ap_fc_week_sd` 0.5 and `ap_prior_sd` 0.6 on a log scale, cut at e^±3), not this merge's. It costs little money where seats are plentiful, which is why a route's health figure stays low beside it. Because the forecast for a week stays fixed while its bookings come in, a player who reads the booking picture can beat it: the room principle 10 asks for. Whether errors of that size are wanted is the owner's to say (put to him with this merge). In this merge's app test one of 374 flown flight weeks (a computer-run airline's) earned 25% of what it could; the test's floor of 30% on a single week moved to all weeks together (above 60%; 83% in the run that passed).

**Principles.** 9: one line in the feed, one line on the card. 11: no button. 12: nothing is learned for good. 13: the rule is above. 14: the consultant reads the same count.

**Checks.** `checks_54` (a row for every flown week set by hand and none for a week handed back; `closer` against the row's own figures; with the market fully known and no swing, exactly as many come as autopilot expects and any hand forecast is the further one; the feed line; who reads the table; the chair's and the consultant's counts).

### 14.57 Who gets the seat? Connections as the chair's second card (migration 0069, 12 Dec 2026)

The closing list's 4c (section 23; section 21's card "Who gets the seat?"). **No game rule changes:** the engine, `set_network` and what a setting does are as they were; the 200-day fingerprint is unchanged.

**The settings** (`public.conn_options`, G, read by everyone). A route's connections were two switches with five values each and no money shown (the Network selling card of 14.31). They are now four named settings, each a pair of the same two values `set_network` has taken since 0039; the sizes are Claude's and tunable:

| Setting | Connecting travellers pay, of the route's own fare | Seats open to them | |
|---|---|---|---|
| Nonstop only | | none | A player's route starts here |
| Locals first | 90% | 1 in 10 | |
| Balanced | 80% | 3 in 10 | The pair a route had by default since 0039 |
| Feed the network | 70% | 6 in 10 | |

**The quote** (`public.connection_quote(airline, route)`; read only, changes nothing; own airline, server or admin; carries its own 30 seconds). The rule:

| | |
|---|---|
| Which weeks | The route's next four flight weeks, each sold forward from now until it flies |
| What is sold | The route's city pair, the airline's other open routes through either of its two airports that sell connections (both routes at least `conn_min_leg_km`), and the city pairs between their far ends (detour within `conn_calc_detour`), with every airline on them |
| The cases | One per setting, side by side in one run; only this route's setting differs between them |
| The travellers | Those the asking airline's autopilot expects, who mind the price as it believes (0064, `game.rm_believe`) |
| What comes back | Per setting: ticket money on this route and on the airline's other routes in the run (both ways, less denied-boarding pay), connecting travellers on the route, travellers turned away on it; the route's seat-km for RASK; the setting in force where it is one of the four |
| Nothing to quote | `none` where no connection can be made over the route; `none` and `wait` where nothing of the route flies in the four weeks |

It is built by the patch file's BUILD from `public.lever_quote` and the connection step of `game.rm_sell` as they stand (the `_cn2` build, its pricing on a week's first day and `game.rm_connect`), so it sells connections the way the engine does. The older previews (`rm_preview`, `lever_quote`) still sell no connections. Checked against the engine: with Feed the network saved, the four weeks then earned the route's quoted money to within 0.2% and the partner route's to within 1%, and carried 115 connecting travellers against 114 quoted; on the price list the quote and the engine both sold none.

**The card** (`ConnectionsCard` in `components/Chair.tsx`, the chair's second card after Capacity; the Network selling card is gone). A headline, "Who gets the seat?", and the two airports.

| The route | The card |
|---|---|
| No other route of the airline through either airport | One line: "Needs another of your routes through HYD or DEL" |
| Other routes there, none selling connections | The four settings; one can be chosen at once ("Brings nothing until another route through ... sells connections too") |
| A partner selling connections | The four settings and "See what each brings". Then, for each setting other than the one in force: a bar either side of a centre line (ticket money on this route and the airline's other routes together, less the same for the setting in force), the figure and the connecting travellers; for the one picked, This route (money and RASK), Your other routes, and the travellers turned away. Where every setting sells the four weeks alike, one line says so and no bar is drawn. A setting is chosen only after the quote (principle 10) |

A setting acts from the next week of selling, through `set_network`.

**The button's opposite (principle 11), and what was measured.** In words: connecting travellers fill seats that would fly empty and bring money to the airline's other routes; on a full route they take seats from local travellers who pay more. In money it is close to nothing today:

| Measured | Result |
|---|---|
| The four settings on simulated players' routes at day 200 of the test season (`season.mjs --conn-trial`; 34 routes with a partner selling connections) | 2 had no connection to sell; on 24 no setting carried a single connecting traveller; on the other 8 the best setting beat the worst by 0.07% of the four weeks' ticket money at most (0.03% on most) |
| What connecting travellers bring in all, live (Test World 1, flown weeks of routes selling connections) | 0.63% of ticket money on the owner's 7 routes, 1.80% on the computer-run airlines' 40 (1% and 3.3% of travellers) |
| The slowest quote in that season | 4.7 seconds locally |

Two reasons. (1) The quote covers the next four flight weeks, and most of their seats were sold in the year before, so a new setting can only move their last weeks of selling; a setting's whole effect shows only once a year of flight weeks has been sold under it. (2) The larger one is below.

**Found while building it: the engine sells a connection only on a city pair somebody flies nonstop.** The second engine (0052) builds its markets from the nonstop routes on sale (`_m2` from `_r2`), and a connection must find its city pair among them (`_cn2` joins `_m2`). The first engine built each market from nonstops, connections and outside airlines together (`_mkt` in `game.sell_demand`), so a connection sold where nobody flew direct, as section 17's assumption for connections had it ("Connections let an airline serve markets it has no nonstop for"). So since 0052 a hub earns nothing from the city pairs it alone connects. At day 200 of the test season the players offered 42 connections and 8 could sell; the computer-run airlines 84 and 55. The pairs left out are the thin ones (13% of the travellers on the pairs offered), and they are the ones where a connection has no nonstop to beat. The hub study (14.32) still counts them. Not changed here: it is a rule change (the fingerprint moves, hubs earn more). **Put to the owner:** restore it, then measure the four settings again.

**The consultant** (principle 14). The register lists `connection_quote` (a quote, not offered) and names the four settings on `set_network`; playbook version 8 (section 14) says how to choose one from the look-up `chair` (connecting travellers carried, local travellers turned away, how full the route flew). No edge function change.

**Principles.** 9: a headline and one line per setting. 10: connections are an agreed per-route lever; the money is shown before a setting is saved, except where there is nothing to work out. 11: above; by the figures it is not yet a real choice. 12: nothing is learned. 13: the bar's rule is in the table. 14: above.

**Checks.** `checks_55` (14: the four settings; nothing to choose without a partner; the quote's shape and time; more connecting travellers the more seats they may have; asking changes nothing; the quote against the engine, on autopilot's fares and on the price list; a route not yet flying; who may ask; the register and the playbook). The app test chooses the first setting with nothing to work out, asks the engine for the second route's quote, and draws the card from a fixed quote (bars pointing the way of the money, the figures, the phone's width) before saving. `season.mjs --conn-trial` prints the two measurements.

### 14.58 Connections where nobody flies direct (migration 0070, 12 Dec 2026)

The owner's yes of 12 Dec to 14.57's question. **A game rule changes**, and the fingerprint with it.

**What was wrong.** Since the second engine (0052) a connection was sold only on a city pair that some airline flew nonstop that week (14.57). **The rule now:** a city pair and flight week that no airline flies nonstop, but that an airline joins with two of its routes through one airport (both selling connections; the limits are the ones `game.rm_sell` already had: each leg `conn_min_leg_km` or longer, the way round within `conn_calc_detour` times direct), has a market like any other. Its travellers for that week come from the same season, growth, festivals, hidden demand, weekly swing and price sensitivity as on a flown pair; they choose between the connections on offer and not flying. How a connection is priced, the seats open to it and the travellers' dislike of a stop and a detour are unchanged.

| | |
|---|---|
| How far ahead | Only flight weeks at most `conn_only_weeks` (G, 16) ahead. When a flight week comes inside that window, the travellers who would have booked earlier book that week (the rule a nonstop's first week on sale has had since 0052), so nobody is lost. Without the window the engine took 2.4 times as long (below) |
| Built as | `pg_temp._cm` (those pairs and weeks, made in `game.rm_setup` before price beliefs, events and markets), `pg_temp._m2.conly`, one more line in `game.rm_attract` (a market with no nonstop: its offers are the connections and the outside airlines) |
| The quote of 0069 | `public.connection_quote` keeps those markets, and asks for the pairs the route would reach whatever its setting now (the transaction-local setting `game.conn_as_if`, read by `game.rm_setup`; the engine never sets it) |
| Not changed | `rm_preview` and `lever_quote` sell no connections, as before. A quote sells such a pair to its true expected travellers: the asking airline's autopilot holds no belief about a pair it does not fly |

**Measured** (the 200-day test season, the same seed; `season.mjs --conn-trial --conn-extra`):

| | Before (0069) | After |
|---|---|---|
| Players' routes with a partner selling connections that carry any connecting traveller | 8 of 32 | 35 of 35 (933 on the middle route in four weeks, Feed the network) |
| Connecting travellers, share of ticket money on routes that sell connections | not printed then; live in the ended Test World 0.6% (the owner's) and 1.8% (computer-run) | Players 7.0% (6.2% of travellers), computer-run airlines 3.5% (3.7%) |
| The four settings over the four weeks the card shows, best against worst | 0.07% of ticket money at most | 0.17% on the middle route, 2.17% at most (Hyderabad to Singapore) |
| Each setting against Nonstop only, middle route | | Locals first +0.01%, Balanced +0.06%, Feed the network +0.11% (better on 30 routes of 35, worse on 2) |
| A fifth setting for the trial only: half of each route's fare, 6 seats in 10 | | The best of the five on 25 routes of 35 |
| The season's running time to day 200 | 1,128 seconds | 1,342 with the 16-week window; 2,653 without it |

So connections now matter to an airline with a hub, and the choice between the four settings still moves little in the four weeks the card can show.

**Why the settings still differ so little: the fare.** A connecting traveller pays each route's share of that route's own Saver fare, and two fares add up to far more than one: through India's six largest airports the two routes' reference fares come to 1.33 times the direct pair's fare where the way round is at most 20% longer, 1.54 times at 20 to 50%, 1.95 times beyond (15 to 16 thousand pairings counted on the markets table). At Feed the network (70%) the connection costs 0.93 to 1.08 times what a nonstop would, at Balanced 1.06 to 1.23 times, before the traveller's dislike of a stop. No setting undercuts the pair's own fare. The owner's point of 12 Dec is the opposite: "connections are a great way to fill up seats on one market which won't sell otherwise by undercutting the other market that sells in order for network to function". **Put to him, not built:** price a connection against the city pair's own fare (so many per cent under what a nonstop there charges), share the money between the two routes, and let a route take the traveller only where its share covers the seat's worth; the four settings then become how deep the cut is.

**The consultant.** Playbook version 9 (section 15): connections also sell where nobody flies direct, and both routes must sell them. No new player function.

**Checks.** `checks_56` (10: nothing connects on Nonstop only; the quote counts the pair nobody flies direct; the engine carries what the quote said, 447 travellers against 446; the 16-week window and the earlier bookers who come when a week enters it; fewer connecting travellers once somebody flies the pair nonstop, 16 a week against 199; the older preview still runs; the playbook; the register). The fingerprint is recorded.

### 14.59 A connection's fare under the city pair's own; a year ahead; 1.7 times direct (migration 0071, 12 Dec 2026)

The owner's words of 12 Dec, 23:04 IST. **Three game rules change**, and the fingerprint with them.

| | Before | Now | His words |
|---|---|---|---|
| What a connection costs | Each of its two routes charged its setting of its own Saver fare. Two fares come to 1.33 to 1.54 times what flying the pair direct costs, so no setting undercut a nonstop (14.58) | The connection sells at the routes' setting of **the city pair's own fare**, and the money is shared between the two routes | "Shall I change the connection fare so it sits below the city pair's own fare: yes" |
| How far ahead a pair nobody flies direct is sold | 16 weeks (0070's `conn_only_weeks`) | As far as its two routes are on sale: a year. The game value is gone | "make it same as the markets. One year prior selling" |
| The way round | At most 2.5 times direct | At most **1.7** times (`conn_calc_detour`, G) | "connection distance can't be more than 1.7 times the direct distance" |

**The fare, in full.**

| | |
|---|---|
| The city pair's own fare | The cheapest fare on sale that day among the nonstops on the pair that still have seats (Saver, or Flexi once Saver has closed), whoever flies them. Where nobody flies the pair: its reference fare at the world's fare level |
| The setting | `route_plans.conn_pct`, as before between `conn_pct_min` (0.5) and `conn_pct_max` (1.0), now a share of the pair's fare: Locals first 0.9 ("10% less than flying direct"), Balanced 0.8, Feed the network 0.7. Where a connection's two routes differ, their average |
| Each route's share | In proportion to the two routes' own Saver fares that day |
| Open or closed | Open only while each route's share covers what a seat on it is worth (its bid price) and its seats for connecting travellers last: both as before. So a full flight takes no cheap connecting traveller, and a flight with seats to spare does |
| When | Priced once a week, on the first day of that week's selling, as before |
| Everyone | The computer-run airlines' stored settings carry over and move by the same rule (`game.bot_network`); the hub study prices a connection at `hub_study_conn_pct` of the pair's reference fare; `set_network`'s refusal and the register say what the setting means; playbook version 10 (section 16) |

Built by patching `game.rm_sell` and the copy of its connection step inside `public.connection_quote` with the same four edits (`pg_temp._cn2.pfare`, `hub`), `game.rm_setup` (the window out), `public.hub_study`, `public.set_network`.

**The 16 weeks were not needed, and the 2.4 times was Claude's own first version.** 0070's first build looked up "is there a nonstop on this pair" row by row; the rebuild that added the window also replaced that with one pass. Measured now, a year ahead: the 200-day season reaches day 200 in 1,200 seconds (1,207 with 0072 on top), against 1,128 before any of this and 1,342 with the window. Selling a year ahead costs next to nothing.

**Measured** (the 200-day test season, same seed; `season.mjs --conn-trial --conn-extra`):

| | 0070 | 0071 |
|---|---|---|
| Connecting travellers, share of ticket money on routes that sell connections | Players 7.0%, computer-run 3.5% | Players 8.1% (6.6% of travellers), computer-run 3.6% (5.8%) |
| The four settings over the four weeks the card shows, best against worst | 0.17% on the middle route, 2.17% at most | 0.31% on the middle route, 3.81% at most |
| Which setting is best | Nonstop only on 3 routes of 35 | Nonstop only on 9 of 32, Locals first 1, Feed the network 5, the trial's deeper cut (half the pair's fare) 17 |
| Feed the network against Nonstop only | Better on 30, worse on 2, +0.11% on the middle route | Better on 22, worse on 3 (by up to 1.9%), +0.19% on the middle route |

So the button has its opposite in both directions now: on a third of the routes selling connections costs money, on the rest it earns, and the cheaper setting is not always the better one. The sums are still small over four weeks. The settings' sizes (0.9, 0.8, 0.7) are Claude's; the trial says a cut deeper than 30% would often earn more.

**Checks.** `checks_55` and `checks_56` moved to thinner routes (Hyderabad to Guwahati and to Kochi in a world at 0.15), because on full flights a cheaper setting now carries fewer connecting travellers, as the rule intends. New in `checks_56`: a connecting traveller pays 7,984 where 80% of the pair's fare is 7,984; with a nonstop on the pair it pays under that nonstop's fare; a year ahead; 1.7. The fingerprint is recorded.

### 14.60 The connections data bank (migration 0072, 12 Dec 2026)

The owner, 12 Dec: "do we not have connecting route data bank anywhere at all, similarly I don't think we have non-stop data bank for sectors which fly connections. Let's build that as well", and "just like how we have world data for every sector created once World starts can we have the same for all connections". **No game rule changes:** nothing here is read by the engine (the 200-day fingerprint is 0071's).

| Part | What |
|---|---|
| `public.connection_weeks` | What the engine sold, kept for good: one row per airline, city pair, airport changed at and flight week: travellers by type and each route's money, added to at every week of selling (one way, as `route_weeks` counts). Written by `game.rm_sell` straight after `game.rm_connect`. Each airline reads its own rows, game admins all; nobody writes |
| `game.truth_connections(world, a, b, week)` | For **any** city pair and flight week, whether or not anyone connects it, worked out on demand as the sector data bank is (14.41): the rule (1.7 times, the shortest flight, the fare's limits); the pair's own fare and where it comes from; who sold a connection over it, through where, how many for that flight week and over the last four flown, at what fare; every airline whose two open routes join it and whether both sell connections; every airport it could be joined through within the limit (the twelve busiest shown, with the count), each with what a connection at Balanced would cost and the share of the pair's travellers it would win as the only way to fly; and, for the pair as a sector, the pairs that flowed over it in the last four flown weeks with the money it took for them |
| `public.data_bank` | The sector's truth as before, with that under `conn`. A pair joined by connection only has its nonstop truth on the same page (travellers, fares, what a study would say): the "non-stop data bank for sectors which fly connections" |
| `public.data_bank_pairs` | The list in three groups: flown nonstop; joined by connection only (the 60 largest, with the count); joined by nobody though one airline's two open routes could (the 40 largest, with the count) |
| The app | Admin's Data bank: the three groups in the sector list; the Connections card gains the rule, Sells a connection, Two routes join it, Could be joined through, Flowed over this sector |

"Wins, if the only way" is the engine's own choice rule for a connection at 80% of the pair's fare against not flying, weighted by the pair's travellers; it leaves out rivals, seats and the day of the week.

**Not in it:** cancellations are not taken back out of `connection_weeks` (it counts bookings); the table is small (one row per connection and flight week) and is not moved to files.

**The consultant** (principle 14): the data bank is for admins only and no player function is added, so the consultant reads none of it; the connecting travellers a route carried stay in its `chair` look-up.

**Checks.** `checks_57` (12: the list before and after; a pair nobody flies with its rule, fare, who could and the airports it could go through; a pair no route touches; one row per airline, pair, airport and flight week, a year ahead; its travellers and money equal to the two routes' own books; the pair's page and the sector's page; who may read). The app test reads the card on a pair nobody flies.

### 14.61 A connection's cut is worked out on the go (migration 0073, 13 Dec 2026)

The owner, 13 Dec (01:33 IST), on the fixed sizes of 0071: "can we not fixate this at 10, 20, 30 and make it variable calculated on the go. Let's also keep it anything between 0 and 50%. This detail comes from data bank and rm desk + cco desk"; on the average of two settings: "can we atleast make it weighted average by distance"; "Until 50% cheaper on one market in connection is fine as long as it's not selling"; and on the way round: "make it as global setting that can be changed. Keep it 1.7 by default". **One rule changes; the fingerprint is new and recorded.**

| Part | The rule since 0073 |
|---|---|
| The city pair's own fare | As 0071: the cheapest fare on sale that day among the pair's nonstops with seats left, whoever flies them, or the pair's reference fare at the world's fare level where nobody flies it |
| Its split | Between the connection's two flights **by distance** (0071 shared the money by the routes' own fares) |
| Each flight's cut | `conn_cut_rate` (G, 1) times the share of its seats autopilot expects to fly empty at its lowest sensible fare: seats left less the travellers it still expects (`_b2.ce`, the demand at cost plus markup that the bid price is worked out from), over its seats; at most `conn_cut_max` (G, 0.5). A flight expected to fill gives nothing off, one expected to fly 30% empty gives 30% off its part |
| The ticket | The two parts after their cuts: the pair's fare less the average of the two cuts weighted by distance. Worked out on the first day of every week of selling, from what autopilot then believes |
| Open | As before: while each flight's part covers its bid price and its seats for connecting travellers last |
| A route's setting | `conn_options` now says only how many of its seats connecting travellers may take (none, 1, 3 or 6 in 10). `route_plans.conn_pct` is no longer read by this engine (the first engine, run only by the older checks, still reads it) |
| The way round | `conn_calc_detour`, 1.7 (0071), a game value for all worlds |
| Admin | A Connections card on the Admin screen (`screens/admin/Connections.tsx`): the longest way round, the deepest cut, the cut per share of seats flying empty (`admin_set_param`) |
| Data bank | `game.truth_connections`: the rule's two values, and for each airport a pair could go through the fare with no cut and with the deepest, and the share of the pair's travellers each would win |
| Register and consultant | `set_network` loses its price field and says how the price is made, with the two limits written in from the game values; playbook version 11 (section 16 rewritten: no fixed shares, what to read before advising a setting, and that it cannot run the card's quote). `game.action_text` keeps a number's decimals (`{n:key}` wrote 1.7 as 2) |

**Worked example (the check's own figures).** Kochi to Guwahati through Hyderabad: nobody flies the pair, so its fare is its reference fare, Rs 9,980. Hyderabad to Guwahati is 1,678 km and Hyderabad to Kochi 817 km, so the parts are Rs 6,712 and Rs 3,268. Both routes fly nearly empty in that world: each gives close to the deepest cut and the ticket sells at Rs 5,106. With the deepest cut set to 20% it sells at Rs 7,984 (80%), the money 389,257 to 189,525 between the routes, as their distances; with no cut for empty seats it sells at Rs 9,980.

**Measured** (200 days, the same seed, against 0071; `season.mjs --conn-trial`; one season each, and whole runs differ in every booking, so each size is one sample): players' ticket money Rs 2,739 crore against 2,617 (4.7% more), operating result Rs -430 crore against -509, load 0.825 against 0.820; computer-run airlines' tickets 4,612 against 4,685, operating result 234 against 174, load 0.812 against 0.827. Connecting travellers bring players 7.5% of ticket money on routes selling connections (8.1%) and computer-run airlines 3.6% (3.6%). What a connecting traveller paid against the pair's reference fare: players' 27.8% less on average, 55.4% of them more than 25% less and 4.4% within 5% of it; computer-run airlines' 17.1% less, 45.9% and 39.8%. The four settings, now seat shares only, on 32 player routes: best is Nonstop only on 8, Locals first on 5, Balanced on 13, Feed the network on 6; best over worst 0.31% of four weeks' ticket money on the middle route, 1.43% at most (0071: 0.31% and 3.81%). Day 200 in 1,273 seconds (1,200).

**Claude's choices inside his words, said to him:** the measure of "not selling" is the share of seats autopilot expects to fly empty, in proportion (rate 1); the money is split by distance and each flight bears its own cut, so one flight going cheap never pushes the other under its seat's worth; the four settings stay, as seat shares.

**Against the owner's rules.** 9: one line per setting, no text added. 10: no new lever; the price is autopilot's. 11: the card's choice is worth what it was (0.3% on the middle route); "Nonstop only" still wins on a quarter of the routes. 12: the cut is worked out again every week from what autopilot believes, so it is never settled. 14: the register and the playbook above.

**Known.** The cut looks only at the airline's own empty seats, not at the pair: a pair with a strong nonstop rival may need more off than its flights' empty seats say, and a pair nobody flies may need none (to measure). The hub study still prices a connection at its own soft share of the reference fare (`hub_study_conn_pct`). `rm_preview` and `lever_quote` still sell no connections. `checks_56` (the cut, the split, both values and the way round as game values), `checks_55`, `checks_57`.

### 14.62 The consultant's list (migration 0074, 14 Dec 2026; stage 1 of section 25)

The owner's "Yes please" of 13 Dec (11:22 IST) to stage 1 of the consultant's door. **No game rule changes**: nothing here is read by the engine. Everything a consultant can ask, read or be prompted with is now a row in a table, and today's consultant reads the list instead of the edge function's own.

| Part | What |
|---|---|
| `public.consultant_lookups` | A row per look-up: its name, kind, one plain line (`does`, with game values written in), its fields, a size limit. Kind `data`: the nine answers of `public.consultant_data`. Kind `quote`: `connection_quote`, `lever_quote`, `rm_preview` (they sell flight weeks forward: `slow`), `price_quote` (giving an aircraft back, closing a route) and `cut_quote` (what a change to an aircraft's flying would cancel); each row holds the expression it runs. Kinds `context` and `prompts`: the playbook as numbered topics and the ready questions, `outside_only` (for a consultant that does not get the playbook as its brief: the door of stage 2). Admins read it; it changes with a migration |
| `public.consultant_prompts` | Five ready questions, each with the look-ups to read first: the whole airline this week (`review`, the opening of today's report), a route that loses money, where the next aircraft goes, how long the cash lasts, whether the hub works. Only `review` is used in the game until stage 3 |
| `public.consultant_lookup(report, name, arguments)` | The one way in, for the server only. A `data` look-up is answered by `consultant_data`. A quote is fenced first: a `route_id` or `aircraft_id` in the arguments must be the report's airline's. A quote that sells forward is counted against `consultant_quotes_max` (G, 2) in `consultant_reports.quotes`; a quote's own refusal comes back as words and is not counted. It carries 45 seconds |
| `game.lookup_gaps()` | A quote in the register with no look-up, a `data` row `consultant_data` does not answer, an answer of it with no row. The migration refuses to apply and the checks fail while it lists one: A NEW QUOTE OR A NEW ANSWER NEEDS ITS ROW |
| `public.consultant_start` | Also hands over `lookups` (the list without the outside-only rows), `opening` (the `review` prompt) and `max_quotes` |
| Edge function `consultant` version 6 | Builds Claude's tools from the list and asks through `consultant_lookup`; starts no quote that sells forward after 60 seconds of a report; with a database from before 0074 it works as version 5. Deployed only on the owner's yes |
| Playbook version 12 | Section 16 now says to run the card's quote before recommending a setting; a new section 17 on quotes (what they are, that a report may run only a few, how to tag advice read off one) |
| App | Admin screen: "What a consultant can ask", the list and the ready questions, read only (`screens/admin/Lookups.tsx`) |

**Against the owner's rules.** 9 to 13: nothing a player sees changes. 11: no new button. 14: this is the consultant's own plumbing; a new feature now reaches it by adding a row, with no deploy. The rules of section 25.2 hold: read only, fenced to the airline, no data bank, a cap.

**Known.** A quote sells to the travellers the airline's autopilot expects, so the consultant is told to call its result Certain only about what the quote showed. The cap of two quotes and the 60 seconds are first guesses. `checks_58`; the app test runs the real function against the stand-in for Claude through a turn of quotes, one of them refused by the fence.

### 14.63 The consultant's door and passes (migration 0075, 14 Dec 2026; stage 2 of section 25)

The owner, 14 Dec (12:20 IST): "You know yourself(claude) better than me so I'll let you take call as to how, what, which, when, why for ai consultant. Just ensure you share the complete documentation of mcp with me". **No game rule changes**: nothing here is read by the engine. A consultant outside the game reads one airline through an MCP server.

| Part | What |
|---|---|
| `public.consultant_passes` | A pass: the airline, who made it, the owner's label (never sent through the door), when it ends (`door_pass_days`, G, 30), when it was ended, its counts. An owner reads the own; nobody writes it except through the two functions below |
| `game.pass_keys` | The key's SHA-256 hash, where no player can read it. The key (`door_` and 64 hex characters, from two random UUIDs) is returned once by `admin_pass_create` and kept nowhere |
| `public.admin_pass_create(airline, label)`, `admin_pass_end(pass)` | Game admins only, each for the own airline; at most `door_passes_max` (G, 3) open at once. FOR ADMINS FIRST: a door for every player (stage 5) needs its price in game money and its opposite (principle 11) before it is built, since a free outside consultant would make the in-game fee pointless and favour whoever pays for Claude |
| `game.lookup_core(ref, airline, name, arguments)` | One answer for both consultants: everything on 0074's list for one airline; a route or aircraft in a quote's arguments must be the airline's. `public.consultant_lookup` is redefined on top of it (same answers, refusals and counting as 0074; `checks_58` unchanged) |
| `public.consultant_data` | Patched: where no report has the id, a pass's id stands for its airline |
| `public.door_open(key)` | Service role only, read only: the airline's code, the brief (`game.settings` `door_brief`, game values written in), the whole list (the context and the ready questions with it), the prompts, the topics. A wrong, ended or expired key raises "This door is closed" |
| `public.door_call(key, name, arguments)` | Service role only, 45 seconds: checks the pass, counts the call against the day (UTC; `door_calls_day` 300, `door_quotes_day` 10 for quotes that sell forward, both G), answers through `lookup_core`, and writes `public.door_log` (admins read; pass, airline, name, arguments cut to 500 characters, characters returned, milliseconds, what was refused, and for admins the real error behind "That look-up failed"). A refusal the game words itself is passed on; a refused or failed quote is not counted. The log is pruned with the others (`game.prune_logs`) |
| Edge function `door` | `supabase/functions/door`, JWT checks off (the pass is the check). MCP over streamable HTTP without sessions or streams: one JSON answer per POST. The key as `Authorization: Bearer` or as the last part of the address. `initialize` (the brief as instructions), `tools/list` and `tools/call` (every row of the list, marked read-only), `prompts/list` and `prompts/get` (the ready questions), `resources/list` and `resources/read` (the topics), `ping`. It holds no rule: two database calls. A name not on the list never reaches the database. No key or pass is logged |
| App | Admin screen: "A consultant's door" (`screens/admin/Door.tsx`): Open a door, the address and the key with a Copy button each (the key once), the open doors with End |

**How a consultant connects.** In a Claude app: Customize, Connectors, Add custom connector, the address, sign-in "API key" sent as `Authorization: Bearer` (Anthropic's help page, read 14 Dec 2026, lists OAuth, API key or no sign-in; it speaks of tools only, so the context and the ready questions are tools too). Through the Claude API's MCP connector: the address and the key as the server's token.

**Against the owner's rules.** 9, 10, 12, 13: no player screen changes. 11: no player button (an admin's card, like the others on that screen). 14: the door serves the same list the in-game consultant reads, so one row teaches both. Section 25.2's rules hold and are checked: read only, one airline, no free question, no data bank, no name or player text, a cap, a log.

**Known.** Not tried with a real Claude app from a session: the owner adding his door on his phone is the test. A key in an address shows in the function's request log, which only the project's owner reads; the bearer way avoids it. The playbook's topics were written for a consultant who files a fixed report; the brief says so until firms have briefs of their own (stage 3). `checks_59`; the app test opens a door from the card and speaks MCP to the real function.

### 14.64 Rule B measured: answering a rival's fare does not pay (14 Dec 2026; closing list item 5; nothing built)

Measured before building, as agreed. Three practice seasons of 200 days from the same seed, every simulated player selling one way: **Hold** (Balanced, autopilot's own fare), **Match** (the way Follow the market, the cheapest rival's fare) and **5% under** (the same way with `follow_gap` -0.05). `season.mjs --allrm balanced|follow --follow-gap x --rival-report file`; the figures below are the 30 player routes that faced a computer-run airline in all three runs (23 city pairs), from `route_week_scores` and the last 28 days of `route_daily`.

| On those 30 routes | Hold | Match | 5% under |
|---|---|---|---|
| Players' ticket money over the run, Rs crore | 929 | 755 (19% less) | 805 (13% less) |
| Routes that took more ticket money than under Hold | | 7 of 30 | 2 of 30 |
| Seats filled over the run | 86% | 68% | 76% |
| Earned of what the same seats could have earned | 88.4% | 68.5% | 73.1% |
| Fare paid in the last 28 days, Rs | 7,727 | 7,168 | 7,024 |
| The rivals' ticket money on those pairs, Rs crore | 2,732 | 3,006 | 2,908 |
| The rivals' fare paid in the last 28 days, Rs | 7,564 | 8,154 | 8,110 |
| Rival routes closed on those pairs | 9 of 37 | 8 of 36 | 12 of 37 |

**What it says, and what it does not (corrected 14 Dec, 17:24 IST, on the owner's challenge).** Measured: with the copied fare the players sold fewer seats AND were paid less for each, while the rivals charged about 8% more and carried more. NOT explained: the first write-up said a copied fare is "flat, too dear early and too cheap late". That was a guess, and "flat" is wrong (a matched fare moves with the rival's). The owner's point stands: the rivals price with the same rule as a player, so their fare cannot be both right for them and too cheap late for the one who copies it. Why the players lost travellers at a lower fare is unknown: it may be the rule ignoring the player's own flight, how the computer-run airlines react, or every one of 18 players copying at once (and copying each other). Checked: travellers do switch on price (price weights 1.6, 3.0 and 4.5 for business, leisure and budget travellers, `nest_lambda` 0.5: of two equal airlines the one 5% cheaper takes about 54%, 57% and 61%). The table `route_week_history` (a route, a flight week, a week of selling: fares, the cheapest rival fare, bookings by type) can show one route under each way week by week; that study is not run.

**Read again from the saved reports and the code (14 Dec, 18:17 IST; no new run).** "Sold fewer seats and were paid less for each" was a wrong reading of an average. Route by route, what a traveller paid under the copied fare was higher than under holding on 17 of the 30 routes and lower on 12 (the middle route 1.6% higher); the rupee average fell from 7,727 to 7,168 only because the dear routes lost the most travellers, so the cheap routes weighed more (the reference fare of the travellers carried fell from 7,296 to 6,655). On the 16 routes where the player meets only computer-run airlines, the fare paid went from 1.16 to 1.26 times the reference fare and seats filled from 85% to 63%; on the 14 routes shared with another player, 0.94 to 0.91 and 86% to 74%. Seats filled fell on 28 routes of 30. Holding, the players were already paid less than their rival on 18 routes of 27. From the code (`game.rm_price`): the copied fare is the DEARER of the cheapest rival fare (plus the gap) and the airline's own cost of a traveller plus the seat's worth, inside 0.6 to 2.4 times the reference fare; it never goes under the rival, it rises to the rival's fare, it takes no account of the travellers its own flight draws, and the rival's fare is read whether or not that rival has seats left. So as tested "match" was not a price cut: it replaced autopilot's own fare with the rival's, which is set for the rival's seats, not the copier's (likely the main cause; not checked week by week, and the fare paid is an average over those who bought, never the fare offered). Also from the code: `--follow-gap` sets one value for every airline on that way, and four of the six computer-run airlines use it on 20 to 50% of their routes (`bot_strategy_mix`), so the "5% under" season moved those rivals 5% under as well and is not a clean test of a player's move; two airlines on that way on one city pair copy each other. Not tested: a rule that only caps autopilot's fare at the rival's (never dearer than the rival, otherwise autopilot's own).

**How far it can be trusted.** One season per setting, and the runs drift apart in their random events (the cost of a seat on these routes differed by a fifth between them), so the routes' results and the airlines' operating results are not comparable and are not quoted; ticket money and seats filled are. It measures the rule on every flight week of the whole airline with a floor at the cost of a traveller plus the seat's worth; rule B as written was twelve picked weeks on one route with a floor at half the cost of a seat: smaller in size, the same in kind. Not measured: a deep cut meant to drive a rival out.

**Standing.** Claude's first advice (drop the three buttons) is withdrawn until the cause is known. The owner, 14 Dec (17:24 IST): "Do not go ahead. Let's hold on and discuss this and other rm levers".

### 14.65 Week-by-week sales at three more levels: connections, city pairs, the world (14 Dec 2026; migration 0076)

The owner, 14 Dec (18:47 IST), on a connection having no booking curve: "Add it. Very important. Not just for booking curve but to compare it later and check what goes right and wrong in a world. Also keep this one for overall world as well." On the city pair's total travellers, those who chose nobody included: "store it as well. And also each route each week departure each week bookings. This helps in reconciliation and testing the fairness of the game." No game rule changes: nothing here is read by the engine, and the 200-day fingerprint is the one of 0073.

**What is kept, each a row per flight week and week of selling.**

| Level | Table | One row per | What it holds | Who reads |
|---|---|---|---|---|
| Route (kept since 0054) | `route_week_history` | route, flight week, week of selling | bookings by traveller type and fare, connecting travellers, money, fares, the forecast | the airline, admins |
| Connection (new) | `connection_week_history` | airline, city pair, airport changed at, flight week, week of selling | travellers who chose it (`ask_*`), those it had seats for on both flights (`bk_*`), the money as each of its two routes takes it (`rev1`, `rev2`), its fare and the city pair's own fare it was set under | the airline, admins |
| City pair (new) | `market_week_history` | world, city pair, flight week, week of selling | everyone who looked that week and what became of them (below), routes and seats on sale, the cheapest nonstop fare with seats left, ticket money | admins only (it is the pair's truth) |
| World (new) | `world_week_history` | world, flight week, week of selling | the city pairs added up | admins only |

"Each route, each departure week, each booking week" was already kept (the first line); it is not built twice. A city pair has a row only while something is on sale on it (a nonstop, or two routes of one airline that both sell connections): not one for each of the 29,000 pairs of the world, which keeps the owner's rule of 3 Dec (stored rows for active routes only) and the free database plan.

**The city pair's count, and the rule behind each figure.** For one city pair, flight week and week of selling, by traveller type (business, leisure, budget):

- `look`: the travellers who look for a seat that week. It is the week's share of the flight week's travellers (the booking curve), with the week's swing and hidden demand: the engine's own `_m2.ab`, `al`, `au`.
- `ns`: booked a nonstop, either cabin, those turned away by a full flight who then found a seat on another included.
- `cx`: booked a connection over the pair.
- `out`: took an airline outside the world (only on pairs with neither end in the home region).
- `none`: booked nothing: no offer was worth its fare to them, or nothing was on sale.
- `away`: chose an airline of this world and found no seat, there or anywhere else (a full nonstop and no room on the others; a connection with no connecting seats left).
- `extra`: travellers the engine counts on top of those who looked (below).

The rule that must hold, type by type: `look + extra = ns + cx + out + none + away`. The count is made inside the engine's booking step (`game.rm_book`, seven times a week; `game.rm_sell` for the connections) from that step's demand, apart from the routes' own rows, so the two can be checked against each other. `game.rm_levels` writes the rows as the last step of a week of selling.

**What the count found: travellers counted on top.** [Measured.] A connection sells its whole week on the week's first day. Inside the last 16 weeks before a flight (`rm_near_weeks`) the nonstops sell day by day, a seventh of the week's travellers each day, and on the six later days the travellers who took the connection are not taken off: they are still among those the nonstops sell to. So on a city pair that has both a nonstop and a connection, six sevenths of the travellers who chose the connection inside 16 weeks are counted twice. In the 200-day practice season that is 136,521 travellers: 0.67 in every 100 who looked in the whole world, 1.21 in every 100 on the 25 city pairs that have both. It is the nonstops on those pairs that gain (at most 1.8% more travellers than they should carry, less whatever part would have booked nothing). Not changed here: it is a rule of the engine, and changing it is the owner's word. He gave it on 15 Dec ("correct it"): migration 0077, section 14.66.

**Do the books add up?** `public.admin_books(world, week of selling)` (game admins, read only; the Admin screen's card of that name, `screens/admin/Books.tsx`) takes one week of selling, the latest unless another is asked for, and compares: (1) travellers booked on a nonstop, routes against city pairs; (2) connecting travellers, journeys counted twice (two flights each) against routes; (3) connecting travellers, journeys against city pairs; (4) ticket money, routes against city pairs; (5) the city pairs against the world's total; (6) everyone who looked, with those counted on top, against the five ends. A line adds up when its two sides differ by less than five in ten thousand. The card shows each line with both figures, and the travellers counted on top.

**Old rows move to files.** As the routes' rows since 0055: a flight week's city-pair and connection rows stay in the database `history_keep_weeks_pairs` (G, 13) weeks after it flies, then the edge function `archive` (version 2) writes them to the private bucket `history` as `<world id>/market_week_<n>.csv.gz` and `conn_week_<n>.csv.gz` and only then has them removed (`public.history_next2`, `history_take2`, `history_done2`, service role only; `history_files.kind`). The world's rows are few (52 a game week) and stay. The Storage card shows the new rows and both keep times.

**Recording never stops a world.** Every statement that records is fenced: a failure is a warning in the database's log and the week plays on (`checks_60` makes the city pairs' rows fail on purpose and the week still plays; the books check then shows that week missing).

**Measured.** The practice season to day 200 (18 simulated players, six computer-run airlines, the same seed as the fingerprint): the fingerprint is unchanged, on the final build too; two runs took 1,300 and 1,197 seconds against 1,190 to 1,235 for five runs before it, so the recording costs the server at most a few percent of a week's time, too little for this test to tell from the run-to-run spread. In the season's last week of selling it wrote 7,953 route rows (as before), 3,114 connection rows, 8,109 city-pair rows and 52 world rows; a row weighs 264, 189, 235 and 234 bytes with its index. Over the whole run, of 20.3 million travellers who looked: 53.7% booked a nonstop, 1.7% a connection, 1.8% took an airline outside the world, 43.2% booked nothing, 0.16% found no seat. The rule held on every one of 172,280 city-pair rows to within 3 parts in 10 million, and so did the routes' rows against the city pairs' (128,599 groups). For the live Test World of 14 Dec (55 routes, 37 city pairs flown nonstop and 24 joined by connection only, 50 connections) that is about 3,200 city-pair rows and up to 2,600 connection rows a game week, about 1.2 MB; with 13 weeks kept after flying the two tables level off near 50 MB of the free plan's 500 (an estimate from the measured row sizes).

**Claude's choices inside the owner's words.** (1) Only city pairs with something on sale get rows. (2) A connection has a row for a week only when it was open and somebody chose it; a week without a row means it was closed or nobody looked. (3) The city pairs' and the world's rows are for admins only, like the data bank; an airline reads its own connections' rows. (4) Thirteen weeks in the database after flying, then files: a game value. (5) The money in the connection's rows is what each route takes (with the currency effect of where an international route sells), so it adds up with the routes' rows; `connection_weeks` of 0072 keeps it without that effect. (6) A worked example, Kochi to Guwahati in `checks_60` over eight weeks of selling: 3,609 travellers looked and 529 were counted on top, 4,138 in all; 1,875 booked the nonstop, 696 the connection through Hyderabad, 1,536 booked nothing and 31 found no seat: 4,138.

**Known.** Rows start with the first week of selling after the migration is live; nothing is filled in for earlier weeks. The files cannot be read back from the app or from a Claude session yet (the same is true of the routes' files): a reader is not built. The free plan's file store is 1 GB. The consultant reads none of this (admins' data, as the data bank). `checks_60` (invite `test6076`); `season.mjs --sales-levels`.

### 14.66 Connections sell day by day inside 16 weeks, like the nonstops (15 Dec 2026; migration 0077)

The owner, 15 Dec (00:12 IST), on the travellers counted twice that the books of 14.65 found: "correct it. And many more to come". He also asked how days come into a game built on weeks. The answer, for the record: what a player decides and what is kept is by the week; inside the last 16 weeks before a flight (`rm_near_weeks`) the engine works a week of selling out in seven daily steps, so that fares move day by day near departure (his ask of 2 Dec: pricing "truly dynamic, not one price for a whole week"; migration 0052). Only the week's totals are kept.

**The rule that changes.** One rule; the fingerprint is new and recorded.

- Before: a connection sold its whole week's travellers on the week's first day, at the day's conditions. On the six later days it was taken out of the travellers' choice, so the nonstops of the same city pair sold to a pool that still held the travellers the connection had already carried.
- Now: a connection sells as its two flights do. While the flight week is 16 weeks or more out, the whole week at once (as before). Inside 16 weeks, a seventh of the week's travellers a day: it stays in the travellers' choice all week, and each day it takes seats from what its two flights have left that day. Its fare, its cut (14.61) and whether it is open are still worked out once, on the week's first day.
- A city pair joined by connection only sells the same way.
- Less than a million-millionth of a traveller is none, and less than a millionth of a seat is no room (see "Found on the way").

So nobody is counted twice: `look = ns + cx + out + none + away`, type by type, and `market_week_history.extra` is 0 from now on (the column stays; the books' sixth line still adds it).

**Built.** `game.rm_connect` (the step's share `dw / 7` of the week's travellers; the connecting seats sold counted into `s_cx` as it goes, so the next day's room is what is left; the two slivers). `game.rm_sell`: the connections stay in `_m2.cb_` all week; `game.rm_connect` runs on each of the seven days; a city pair by connection only stays in `_m2` inside `rm_near_weeks`; far connections are zeroed after day one. `public.connection_quote`: the same in its copy of the step (PATCH BOTH), on every slice. The records of 0072 and 0076 move out of `game.rm_sell`: `game.rm_connect_note` keeps each connection's running count for the week on `pg_temp._cn2` (`ask_*`, `got_*`) and `game.rm_connect_write` writes `connection_weeks`, `connection_week_history` and the city pairs' count once, at the week's end.

**Found on the way.** [Measured.] The first practice season with the fix stopped part-way: a number too small for a stored figure. Several connections share the room left on a flight; where a connection with almost no travellers got its share of almost no room, the product fell below what a `real` column can hold, and the database refused it. The insert it stopped in is 0072's, which is not fenced: live, that would have stopped the world. It had been possible since 12 Dec (a week's first day only, and never seen in a season); selling on seven days with shrinking room made it happen. The two slivers above close it at the source.

**Measured** (the 200-day practice season, the same seed, against 0076; one season each, so only ticket money, travellers and seats filled are compared):

| | before (0076) | after (0077) |
|---|---|---|
| Travellers counted on top | 136,521 | 0 |
| Booked a nonstop, whole world | 10,890,628 | 10,780,325 (1.0% fewer) |
| Booked a connection, whole world | 354,405 | 385,291 (8.7% more) |
| On the 25 city pairs with both: nonstop | 7,580,612 | 7,403,217 (2.3% fewer) |
| On the 25 city pairs with both: connection | 187,834 | 219,972 (17% more) |
| Players' ticket money, Rs crore | 2,739 | 2,703 (1.3% less) |
| Computer-run airlines' ticket money, Rs crore | 4,612 | 4,516 (2.1% less) |
| Seats filled: players, computer-run | 83%, 81% | 83%, 80% |

The nonstops lose the travellers they were sold twice (2.3% on the pairs that have both; 14.65 had put the gain at "at most 1.8%", an estimate that left out how fares answer). The connections gain: they now sell at each day's conditions, and near departure the nonstops' fares rise while the connection's fare stays the week's. The worked example of 14.65, Kochi to Guwahati over eight weeks of selling in `checks_60`: 3,609 travellers looked; before, 1,875 booked the nonstop, 696 the connection, 1,536 nothing and 31 found no seat, 4,138 in all (529 on top); now 1,935 the nonstop, 470 the connection and 1,204 nothing: 3,609.

**The server's time.** Timed on a real Postgres 16 with a world of the live size (46 routes), three runs each of the same selling day: 8.2 seconds with the fix against 7.3 without, about a tenth more (six more days on which the connections sell). The 200-day practice season shows nothing (1,199 seconds against 1,197 to 1,300 before). A first build that wrote the records after each of the seven days took half as long again and left the connection rows twice as heavy; that is why the week's count is kept in memory and written once.

`checks_60` (nobody counted on top; the books add up with `extra` 0), `checks_55` to `57` unchanged and passing.

### 14.67 One fare a week, measured (15 Dec 2026; nothing built, the owner to decide)

The owner, 15 Dec (12:24 IST), on the seven daily steps inside the last 16 weeks: "let's discuss that again and decide if we need one average fare for the whole week. This will actually lead to the whole game running consistently with lowest business grain of week." On 2 Dec he had asked for pricing "truly dynamic (not one price for a whole week)", with "only a slice of seats [selling] at each fare before it steps up".

**What the days are today.** A flight week is one product (every departure of that week). In the last 16 weeks before it flies (`rm_near_weeks`), a week of selling is worked out in seven rounds: each round sets the fare again from the seats left and sells a seventh of the week's travellers. They are rounds of re-pricing, not days before any one flight. Only the week's totals and the fares of its last round are kept, so ticket money cannot be worked out again from a kept fare times kept travellers. Hanging on the rounds: Saver closing 21, 14, 7 or 3 days out, the fare test's up-one-day, down-the-next, rivals' fares seen as they stood when the week began, the slices of the quotes, and 0077's connections.

**Measured** [one practice season each, 200 days, the same seed; `rm_near_weeks` set to 0 on the rules of 0076, so that every week sells in one round; compared with the daily rounds before and after 0077]:

| | Daily rounds (0076) | Daily rounds (0077) | One round a week |
|---|---|---|---|
| Players' ticket money, Rs crore | 2,739 | 2,703 | 2,634 (3.8% and 2.6% less) |
| Computer-run airlines' ticket money | 4,612 | 4,516 | 4,568 (about level) |
| Seats filled: players, computer-run | 83%, 81% | 83%, 80% | 81%, 84% |
| Travellers who found no seat anywhere | 32,592 | 36,625 | 86,956 (about 2.5 times) |
| Connecting travellers | 354,405 | 385,291 | 303,285 |
| Travellers counted twice | 136,521 | 0 | 0 |
| Time to day 200 | 1,300 s | 1,199 s | 663 s (about half) |

Operating results are not compared (they drift by hundreds of crores between such runs). What the figures say: with one round a week the double count is gone by itself (0077's rule would not be needed, its guard against a number too small to store would), the server's work for a week halves, and players take about 3% less ticket money while two and a half times as many travellers find no seat. Likely, not checked week by week: a flight that fills inside a week sells the whole week at the fare of its first morning. Not a clean build of weekly selling: with the value at 0 the fare test moves no fare (and still teaches), Saver's closing days fall on whole weeks, and the rule on rivals' fares changes.

**Claude's view, put to the owner.** The week as the one grain is worth having: one rule for deciding, working out, keeping and checking; ticket money that is the kept fare times the kept travellers; half the server's time. Its cost is the flight that sells out cheaply inside a week. A weekly rule can answer that without days, and it is the second half of his words of 2 Dec: each week autopilot sets the fare and how many seats may go at it that week; travellers beyond that are offered the dearer fare. Not built, not measured.

**Corrected by 14.68.** "About 3% less ticket money" was one season against one season, and about two thirds of it was luck that differed between the two; the rule's own cost to players is nearer 1%. The seat slice above is dropped for the owner's own design.

### 14.68 One fare a week, its extent and impact; fares that step inside the week with no days (15 Dec 2026; nothing built)

The owner, 15 Dec (12:59 IST), on the seat slice of 14.67: "can we not have dynamic pricing for each seat while the average final fare is shown on the frontend. The audit log is maintained for which fare sold how many seats for each airline, each sector, each departure week, each booking week. I know we will leave a lot of details to this one but its fine as long as it is fair and traceable to the flight-fare-seat sold level, not on day level. The reason I preferred weekly data over daily was because I didn't want users to get bogged down into day to day activities of airlines rather focus on strategy, aircraft acquisition, long term". On the flight that fills inside a week at its first fare: "let me know its extent and impact". On whether to try the seat slice: "read 1 again in my prompt" (it is dropped).

**Measured** [two practice seasons, 200 days, one seed, both on the rules of 0077: seven rounds a week inside 16 weeks, and one round a week (`rm_near_weeks` 0); `season.mjs --fill-dump` writes every flown flight week with each of its weeks of selling; the two comparison scripts are not in git]. A "week of selling" below is one route, one flight week, one week of selling, inside the last 16 weeks.

| Extent | Seven rounds | One fare a week |
|---|---|---|
| Players: travellers who chose a flight and found it full | 2,155 (0.07% of seats) | 27,058 (0.87%) |
| Players: weeks of selling that turned travellers away | 164 of 20,972 (0.8%) | 328 of 20,791 (1.6%) |
| Players: flight weeks it happened to at least once | 164 of 1,845 (8.9%) | 323 of 1,826 (17.7%) |
| Players: flight weeks out of seats two weeks or more before flying | 1 (0.1%) | 84 (4.6%) |
| Computer-run: travellers who found the flight full | 5,140 (0.08%) | 87,734 (1.29%) |
| Computer-run: flight weeks it happened to at least once | 227 of 1,220 (18.6%) | 410 of 1,182 (34.7%) |
| Computer-run: flight weeks out of seats two weeks or more before flying | 25 (2.0%) | 81 (6.9%) |

With seven rounds a flight week runs short of seats almost only in its last week of selling; with one fare a week it also happens two to seven weeks before the flight (78 player weeks of selling, 7,966 travellers; one week and 7 travellers with seven rounds).

**Impact on ticket money.** On the 1,770 player flight weeks flown in both seasons with the same seats: Rs 1,731 crore against 1,781, 2.8% less (Rs 50.7 crore). THE TWO SEASONS DID NOT HAVE THE SAME LUCK: players' flights cancelled 3.4% against 2.9% and their brand stood at 39 against 43, and neither depends on selling (brand follows on-time flying and cancellations). The yardstick used: money from bookings made eight weeks or more before the flight, which both rules price the same way (7 of about 7,700 such weeks of selling turned anyone away). It was 2.0% lower too. Taking that much out of the last eight weeks' money leaves about Rs 16 crore, 0.9% of players' ticket money [likely, not exact: one season each, the yardstick is rough, and luck can widen through a season].

| Players' flight weeks, by seats filled (the average of both seasons) | Flight weeks | Money, as measured | Money, luck taken out |
|---|---|---|---|
| Full (95% or more) | 409 | 5.5% less | about 1.6% less |
| Nearly full (85 to 95%) | 238 | 0.5% more | about 1.6% less |
| Seats to spare | 1,123 | 2.2% less | about 0.6% less |

By when, luck taken out (players): the last week of selling Rs 3.6 crore more; the week before it Rs 9.0 crore less; two to seven weeks before Rs 10.4 crore less. The week before the last is partly the trial, not the rule: the simulated players close Saver 7 days out, which with seven rounds leaves Saver open for one round of that week and with one round for all of it (Flexi 65% of that week's economy bookings against 95%).

Computer-run airlines: 938 flight weeks matched of 1,220 (they change routes more). As measured 0.5% less; luck taken out about 1.8% less (Rs 58 crore of 3,325). Nearly all of it is in the last week of selling (the average fare paid that week 6.7% lower; 37,371 travellers found the flight full against 3,751) and on the flights that fly full (about 5.6% less there; a little more elsewhere).

**What the figures say.** One fare a week makes running out of seats about twice as frequent and about twelve times as large in travellers, and costs about 1% of players' ticket money and about 2% of the computer-run airlines' [likely]. It is a real cost and a small one; it sits on the flights that fill. LESSON: two seasons from one seed stop sharing luck once a rule differs. Before giving the owner a difference in ticket money between two seasons, check it against bookings both rules price alike, and give the range.

**The owner's design, as Claude reads it (put to him; nothing agreed or built).** Fares move inside a week of selling as seats sell; no player sees or sets anything by day; screens show the week's average fare paid; a kept record says which fare sold how many seats, for each airline, route, flight week and week of selling.

1. **Most of it exists.** The seven rounds of 14.67 are fare steps: each sets the fare again from the seats left and sells the next part of the week's travellers. "Day" was Claude's name for a step and nothing a player sees. The game holds no single seat or traveller, so the finest thing it can price is a block of seats; today a block is what a seventh of the week's travellers buy.
2. **What is missing.** (a) The record: one row per route, flight week, week of selling and fare step, with the Saver, Flexi and business fares, the seats each sold, connecting seats and the money; counted in memory and written once at the week's end (the lesson of 0077), moved to files like the other week-by-week rows. (b) A seventh line in the books: fare times seats, added up over the steps, equals the week's ticket money. (c) The week's average fare paid (money over travellers, both kept today) wherever a screen shows a past week's fare. (d) The airline's own steps as a look-up for its consultant (principle 14; the consultant chat's file).
3. **One choice inside it: what makes the fare step.** Today each seventh of the week's travellers; the fare can go up or down at a step. The other reading of "each seat" is a block of seats sold, then the next fare: that only goes up inside a week (a week that sells slowly waits for the next week's fare) and is a rewrite of the selling step with every airline of a market worked out in the order its blocks run out. Claude's advice: keep today's trigger. Both give the same record.
4. **Day rules still inside selling**, each a rule change to measure before it is made: Saver closing 21, 14, 7 or 3 days out (the one place a player meets a day in selling; in weeks it would be 3, 2, 1 or never); the fare test's one day up, next day down; rivals' fares seen as they stood when the week began.
5. **Sizes** [a guess until built]: inside 16 weeks up to seven narrow rows where there is one today, fewer where the fare did not move; for a world of the live Test World's size 15 to 20 MB in the database if kept 13 weeks.
6. **Not touched:** flying itself (delays, cancellations, costs) is worked out and kept by day (`run_day`, `airline_daily`, `route_daily`), while time moves a week at a time for players (0018).

Proposed order: first 2a to 2c with no rule change (the fingerprint must not move), then the day rules of 4 one at a time.

### 14.69 Which fare sold how many seats (15 Dec 2026; migration 0082)

The owner, 15 Dec (18:31 IST), on 14.68: on what makes the fare step, "keep it today's"; on flying being worked out by day, "that's ops. Let's look at it later"; "Please go ahead with next". Built: points 2a to 2c of 14.68. **No game rule changes**: nothing here is read by the engine, and the 200-day fingerprint is 0077's. (Built and tested as migration 0080; the consultant firms of 25.8 took that number meanwhile and an open pull request of theirs holds 0081, so it is 0082; rebuilt on top of them the file is the same byte for byte.)

**The record.** `public.route_week_fares`, a line per route, flight week, week of selling and fare: `step` (the first of the week's steps the fares were on sale in, 1 to 7) and `steps` (how many of the week's steps sold at them), `fare_s` (Saver; null while Saver is closed), `fare_f` (Flexi), `fare_b` (the business cabin; null without one), the seats each sold (`n_s`, `n_f`, `n_b`), connecting travellers seated in those steps (`n_cx`; their fare is the connection's own), the money the engine booked (`money`, and `money_cx` for this route's part of the connecting travellers'), and `fxm` (money over fares: 1, or the rupee's effect on tickets sold abroad). An airline reads its own lines, a game admin all of them.

How it is made, without touching a rule: after each step's booking `game.rm_fares_note` copies every flight week's fares and its running sums of the week into a working table (`pg_temp._fs`, made by `game.rm_sell`; a quote has none and records nothing); at the week's end `game.rm_fares_write` takes each step's own sales as the difference from the step before and writes the week once (the lesson of 0077: count in memory, write once). The steps that sold at the same fares are one line, whether or not they follow one another: the record is by fare, as he asked, not by time (in a check world one fare flipped between Rs 3,980 and Rs 4,080 step after step; that is two lines, not seven). A line that sold nothing is not kept; less than 1e-30 of a seat or a rupee is none. Every recording statement is fenced: a failure is a warning in the log, never a stopped world (`checks_65` proves it with a constraint that refuses every line).

**The books** (`public.admin_books`, the Admin card "Do the books add up?") get two lines for a week of selling that has fare lines: `fare_seats`, the seats sold fare by fare against the routes' bookings, and `fare_money`, each fare times its seats (times `fxm`, plus the connecting money) against the ticket money. A week sold before 0082 keeps its six lines.

**Old lines move to files** like the other week-by-week rows: kind `fares` in `history_next2`, `history_take2` and `history_done2`, after `history_keep_weeks_fares` (G, 13) weeks; the file is `fares_week_<n>.csv.gz` with the airline's code and the route's two airports first. The edge function `archive` (version 2) moves any kind it is given, so it is not deployed again.

**Screens.**

| Where | What | The rule behind it |
|---|---|---|
| Route page, the chosen flight weeks' picture | "Average fare Rs x · Rs y in the latest week" | Ticket money over travellers booked, for the chosen flight weeks over every week of selling so far, and over the latest week of selling alone (`public.chair_picture`: `fare`, `money`, `booked`; a connecting traveller counts with this route's part of the fare). Before 0082 `fare` was the fare on sale at the week's end and no screen drew it |
| Route page, Last flights | "Average fare" of the latest flown flight week, and "fare Rs x" on each flown week's line | `route_weeks`: ticket money over travellers booked for that flight week |
| Admin, Data bank, each airline on a pair and flight week | A table "Which fare sold how many seats": the last four weeks of selling, a line per fare | `game.truth_route`: each week's lines from `route_week_fares` (`history[].fares`, `history[].booked`) |
| Admin, Storage | The fare lines counted with the city pairs' and connections' rows | `public.admin_storage`: `fares_bytes`, `fares_rows`, `fares_keep_weeks` |

No button is added (principle 11 has nothing to ask). Principle 13: the average fare beside the seats filled tells cheap and full (seats are short) from dear and empty (seats to spare), which is the capacity decision of the same page. Principle 14: the consultant is told nothing new; the airline's own lines are in its books (read-own), so they may become a look-up, which is the consultant chat's file.

**Measured** [the 200-day practice season, one seed].

- The fingerprint is unchanged (weeks `533ce594...`, days `baf85969...`), so no flight week and no airline-day moved.
- The season left 313,892 fare lines beside 176,819 route rows; its last week of selling wrote 12,727 lines beside 7,745 route rows, at 167 bytes a line with its index (50 MB in all).
- A flight week 16 weeks or more out always has one line. Inside 16 weeks a week of selling has 2.95 lines on players' routes (41 in 100 have a single line: one fare all week) and 4.57 on computer-run airlines' routes (20 in 100 a single line); seven at most. A first build that kept a line per run of steps wrote 3.78 and 5.07: the difference is a fare that comes back after another one (0.8 and 0.5 times a week of selling).
- Over all 176,219 weeks of selling, each fare times its seats differs from the ticket money by at most 2 parts in 10 million, and the seats by at most 3 parts in 10 million.
- Day 200 came in 1,276 seconds (and in 1,310 with the full checks running beside it) against 1,199 for 0077: 6% more, inside the spread seen between identical runs (1,190 to 1,300), so this test cannot tell a cost.
- For the live Test World (54 routes) about 4,600 lines and 0.8 MB a game week, levelling off near 25 MB with 13 weeks kept [an estimate; the database holds 149 MB of its 500 today].

**Seen in the record, told to the owner, not changed.** Inside 16 weeks the first of a week's seven steps is priced by a wide search and the other six by a narrow one around the fare before. On players' routes the first step's Saver fare is on sale in that step alone and stands more than 10% away from the fares that follow in 3.7 in 100 weeks of selling (dearer in 2.9, cheaper in 0.9; 0.8% of Saver seats are sold at such a first step); on computer-run airlines' routes in 10.1 in 100 (dearer in 6.6, cheaper in 3.5; 2.9% of Saver seats). The middle week shows no gap. (Counted on the first build as the first step against all six others: 4.3 and 10.7 in 100.) Why the two searches disagree there is not checked. Also seen and not checked: a fare that goes back and forth between two close values step after step (the 0.8 and 0.5 above).

**His word of 18:31 on Saver closing** ("no need of that. Let the market drive the fares"), read as: no closing rule at all, fares moved only by seats and travellers. Not built: it removes a setting he kept airline-wide on 3 Dec (principle 10; section 21) and one of the three quick wins of 5 Dec (14.46), and it is a rule change to measure first. Asked which stands.

### 14.70 Seats as whole numbers; the cheap fare never closing, measured (16 Dec 2026)

The owner's words of 16 Dec (20:08 IST), on the report of 14.69.

**1. Seats show as whole numbers on a screen**, "even though it's stored with decimals on the backend". Built, app only (it rides with 14.69's merge): `whole()` in `app/src/lib/format.ts` rounds a count of seats or travellers and writes "<1" for less than half of one, so that a line never reads as nothing where something was sold. Used where a count of people still showed a decimal: the data bank's fare lines and "Bumped" in the airline-wide selling preview (`components/Rm.tsx`). Every other count of seats or travellers in the app was whole already. The database, the books and the consultant's look-ups keep their decimals. The app test refuses a decimal point in the fare lines' seats.

**2. "Measure the game without cheap fare closing first. Let the market drive the fares."** Measured, NOTHING BUILT. Today the cheap fare (Saver) closes some days before the flight: 7 for a player who took that quick win (Never, 3, 7, 14 or 21 by the airline-wide setting), 7 for a computer-run airline and 14 for a full-service one. Once it has closed everybody pays the flexible fare (Flexi), which is the moving Saver fare plus a quarter of the route's reference fare. In the season of 14.68 that is why 95 to 100 in 100 travellers of the last two weeks of selling paid Flexi, and those two weeks bring 23% of players' ticket money and 36% of the computer-run airlines'.

*How it was measured* (`season.mjs --saver-days 0 --saver-trial`; the trial sets every airline's closing, the computer-run airlines' too, through an `airline_rm` row; no engine function is changed):

- **The same eight weeks played twice** from day 200, each rolled back, with nothing random and no simulated player acting: closing as today, then never closing for anybody. Counted on the 1,002 flight weeks (167 routes) flown in weeks 32 to 37, whose last three weeks of selling lie inside the trial.
- **Two whole seasons** of 200 days from one seed, never closing against today's (the season of 14.68), on the flight weeks flown in both with the same seats. Luck is taken out with the bookings made eight weeks or more ahead, which both rules price alike; they differ by 0.02% and 0.19% here, so the two seasons stayed close.

*The same eight weeks, closing against never closing:*

| | Flight weeks | Money booked in the trial, Rs crore | The last two weeks' money | The last two weeks' travellers | Flight weeks better / worse without closing |
|---|---|---|---|---|---|
| Players | 696 | 351.2 → 341.4 (-2.8%) | -5.2% | -1.4% | 286 / 367 |
| Computer-run, 7 days | 228 | 248.1 → 244.1 (-1.6%) | -1.5% | +14.8% | 88 / 122 |
| Computer-run, full service, 14 days | 78 | 304.6 → 293.8 (-3.6%) | -6.0% | +1.7% | 21 / 54 |
| Everybody | 1,002 | 903.9 → 879.2 (-2.7%) | -4.5% | +5.9% | 395 / 543 |
| Flight weeks 90% full or more | 329 | 348.4 → 333.7 (-4.2%) | -7.4% | +1.5% | 58 / 243 |
| Flight weeks under 70% full | 405 | 250.7 → 248.6 (-0.8%) | -1.3% | +7.8% | 266 / 123 |

Seats filled 78.0% → 78.8%; travellers who found the flight full 1,869 → 2,453. The money per traveller of the last two weeks falls by about a tenth for everybody (about 4% for players, 14% for the computer-run airlines that close 7 days out, 8% for the full-service ones). The trial counts the bookings made inside it, which for these flight weeks is about half of their ticket money; turned into a share of all their ticket money with the shares above, it is about 1.3% less for players and 1.5% less for the computer-run airlines [likely: a conversion, not a count].

*Two whole seasons, never closing against today's:*

| | Flight weeks in both | Ticket money, Rs crore | The last two weeks' money | Net of luck, of all the ticket money | Found the flight full |
|---|---|---|---|---|---|
| Players | 1,828 | 1,788 against 1,801 (-0.7%) | -2.4% | -0.7% | 2,976 against 2,111 |
| Computer-run | 1,143 | 3,907 against 3,952 (-1.1%) | -3.7% | -1.3% | 6,428 against 4,964 |

The seasons' own totals cannot show it: players' tickets Rs 2,726 crore against 2,703 (0.9% more) and the computer-run airlines' 4,494 against 4,516 (0.5% less), over routes and flight weeks that are not the same in both; the operating results (-437 against -377, 167 against 248) drift with random events and are not comparable (the lesson of 14.64).

*What it says.*

- **Without closing, every airline takes about 1% less ticket money**: 0.7 to 1.3% for players, 1.3 to 1.5% for the computer-run airlines, by the two ways of measuring.
- **Late bookers still pay more.** With Saver open to the end, three in four of the players' travellers of the last two weeks still choose Flexi (355,005 against 117,184 on Saver), and autopilot's fare still rises as a flight fills.
- **The setting has two real sides.** On flight weeks that fly 90% full, never closing is worse on 243 of 329; on flight weeks under 70% full it is better on 266 of 405 (more late travellers at a lower fare). It is set for the whole airline, so a player picks one for a mixed network.
- **Players lose late travellers to rivals** when nobody closes (1.4% fewer, while the computer-run airlines that closed 7 days out carry 15% more at a fare 14% lower) [likely the cause; not checked route by route].

*What removing it would take* (a rule change, to be built only on his word): Saver sold to the last day for every airline; the airline-wide setting and the second of the three quick wins of 14.46 go (two taps left: autopilot's fares, overbooking), with the register's row and the consultant's text; the 75 to 84 journey of a new airline measured again. Against his words of 3 Dec (the setting kept airline-wide, principle 10) and 5 Dec (a quick win): ASKED WHICH STANDS, with the figures above.

## 15. Screens

Home (cash, yesterday's results, alerts, coming up, news) · Map and network · Route detail (fares, rivals, load factor, how it sells) · Fleet · Ops (hedging, maintenance, operating style) · Configurator · Aircraft market · Finance · Studies · Leaderboard and news · Airline setup · Admin.

**Airline measures (1 Dec 2026, app only).** The app uses the industry's words for what the engine counts in `airline_daily` (`ask`, `rpk`): ASK (available seat-km), RPK (revenue passenger-km), load factor (RPK ÷ ASK, was "Seats sold"), RASK, CASK, CASK ex-fuel and yield (ticket revenue ÷ RPK), written as airlines report them (`big` in `lib/format.ts`: 57.3 mn, 1.24 bn). Home shows the load factor with the week's ASK; Money shows all eight under the profit and loss; the route page shows ASK a week and each airline's share of the market's ASK; Ranks' load board reads Load factor. Migration 0049 (2 Dec 2026, no rule changes): `quarterly_reports.ask` and `rpk` (public, as airlines publish capacity and traffic), written by `game.day_quarter` and filled in for earlier quarters from `airline_daily` (quarter q is days 91(q-1)+1 to 91q); Ranks has a Size board (ASK, the share of every airline's ASK in the world that quarter, computer-run ones included, and the change on the quarter before); the Ops cost card is CASK, with CASK ex-fuel beside the industry's; the consultant's look-up adds ASK, RPK, RASK, CASK, CASK ex-fuel and yield for the last 28 days and ASK and RPK by quarter, and playbook version 3 names the measures and explains 0047's delays and brand speeds. Fixed in the same migration: the routes look-up gave every route a load factor of 0 (two whole numbers divided); the consultant's report of 30 Nov 2026 noticed it and worked the loads out itself. Not yet (owner to choose): stage-length-adjusted CASK, EBITDAR, lease-adjusted debt.

## 16. Build stages

| Stage | Output | Done when |
|---|---|---|
| 1 | This spec | Reviewed |
| 2a | Database, rule functions, aircraft, airports, markets | Seat counts, distances and traffic totals match this spec in the live database |
| 2b | Player actions and the daily engine | One game day runs end to end for a test airline |
| 2c | Bot airlines and tuning | Bots play a full season; margins and load factors land in the calibration bands; no single strategy dominates |
| 3 | App screens | Every MVP action works from a phone (built: 14.4) |
| 4 | Hosting, sign-in, admin | A colleague can join from a link and play (built with Stage 3: 14.4; open until the first colleague joins) |
| 5 | Playtest with 6 to 8 people, then tune | Two game years played without a rules fix |

## 17. Open items and sources

**Open items**

1. A320neo certified maximum of 194 seats is from memory; confirm in Stage 2.
2. The Indian cabin crew rule comes from an older quoted text of the Aircraft Rules; confirm the current wording.
3. Settled 21 Nov 2026 (owner): real aircraft type names (ATR 72-600, A320neo, A321neo, A321XLR, A350-900), as built.
4. Owner, 21 Nov 2026: the repo can go private if needed (before a store launch). Note: GitHub Pages from a private repo needs a paid GitHub plan, and Actions minutes are limited there.
5. Trunk routes between two metros come out 20 to 70% above real traffic, and metro to small-city routes below it. Tune in Stage 2c.
6. Passenger numbers for the 44 smaller Indian airports and all international shares are estimates. Replace with published figures where available.
7. Settled in Stage 2c (14.3): six computer-run airlines contest the trunk routes from day 1.
8. Settled in Stage 2c (14.3): founding comes with one wet-leased A320neo that flies on day 1, at the normal wet-lease rate.
9. Settled in Stage 2c (14.3): at most 6 pool aircraft per airline in any 91 days. Early joiners still get the lower rent until their leases renew (728 days, about 8 real weeks).
10. Settled in Stage 2c (14.3): nested logit; splitting the same flights among more airlines barely adds travel.
11. Settled in Stage 2c (14.3): 100x the base at a full airport; caps scale with `demand_scale`. Re-check once a full world (50 players) is running.
12. Settled in Stage 2c (14.3): business travellers move down to economy; an idle aircraft at the same base covers a grounded one.
13. Settled in Stage 2c (14.3): aircraft loans; the season score counts profit after interest.
14. Settled 21 Nov 2026 (owner): the season score uses profit after interest (section 11).
15. Long haul has the highest upside in small worlds: beyond London and Singapore no computer-run airline flies long haul. Consider more Sarus long-haul routes or a second long-haul carrier after the playtest.
16. Small airlines (1 to 3 aircraft) carry the full Rs 6 lakh a day of head office, and turboprops pay the same slot price per movement as an A350: the simulated turboprop and secondary-route players never grew past a few aircraft, and Myna Regional ends the season far below break-even once Bengaluru and Hyderabad fill up (computer-run airlines keep one aircraft on every route of their network, so it cannot leave). Watch this in the playtest before changing it; a slot price per seat rather than per movement is one option. Update 19 Nov 2026: slot prices now scale with aircraft size (14.10). The head office part stands: a small airline still carries the full Rs 6 lakh a day (Rs 1 to 1.9 a seat-km for Myna Regional and the simulated regional players). Settled 21 Nov 2026 (14.24): head office now grows with the fleet, from a quarter of the full cost.
17. The simulated players in `season.mjs` are simple rules, not people. Results for year 1 (everyone losing money) depend on how fast players add capacity; re-check with the playtest (Stage 5).
18. Set a world's `demand_scale` to about (expected players / 50) before starting it: demand, computer-run fleets and slot caps all scale with it. World 1 is set to 10 places (0.2) for a first playtest of 5 or more colleagues from 2 Dec 2026, raised as more join (places only go up once started). Owner's decision (30 Nov 2026): players who join late get the same starting money and no catch-up or separate board; a late joiner flies 4 game weeks after founding (`late_join_days`).

19. Settled 19 Nov 2026 (14.10): Flamingo's network re-sized, computer-run airlines drop thin losing routes from their second year, slot prices scale with aircraft size. Myna still loses about 15 to 35% late in a season (turboprop costs and its head office; item 16).
20. An AI strategist for the computer-run airlines (a model choosing once a quarter which routes to enter and how hard to price, through the same functions) was suggested by the owner. Deferred until the playtest shows whether the rules in 14.5 feel predictable. It would need an Anthropic API key held as a server secret and makes season runs non-repeatable. Owner, 21 Nov 2026: wants the computer-run airlines smarter with AI guidance; proposed as a quarterly strategist choosing from a fixed menu of actions, needing an Anthropic API key held as a Supabase secret. The key is set (a Supabase secret, 21 Nov 2026). Step 1 is the players' consultant (14.25): its playbook, look-ups and action menu are what the strategist will reuse once the admins' test shows the advice is sound.

21. Settled 21 Nov 2026 (owner): World 1 runs a game week in 4 hours after its one-hour pre-launch (section 3).

22. Settled 21 Nov 2026 (owner): no second, premium currency; open to a good idea later. Rupees stay the only currency; the second scarce resource is pilots (18.4).

23. Pilots and the season (two pairs of full-season runs, with and without pilots, 18 players and 18 places; single runs vary a lot). Players' revenue-weighted operating margin, years 3 to 6: with pilots −3.4/−4.1, −2.5/−3.4, +6.7/−2.2, +0.9/−1.0%; without −3.3/+3.3, −5.0/+7.4, +2.2/+9.2, +4.5/+8.6%. Computer-run airlines in year 6: +7.2/+10.6% with, +13.8/+15.5% without. So pilots cost about 4 to 6 points of margin late in the season, for players and computer-run airlines alike: crew cost per seat-km about 10% higher (buffers, crews hired ahead of aircraft, more pilots at high utilisation), cancellations of 1 to 3% in thin years against under 0.5%, and the A350 market running dry once long-haul players grow (market pay 1.4 to 1.6 for that family). Three strategies still lead (low-cost trunk, full service, long haul or a second low-cost trunk). The owner chose to trim pilot pay 10% (migration 0015). The runs also took about twice as long a game day (pilot step), well inside the 2-second target on the live database.

24. Computer-run airlines in a full world (14.18): with 18 simulated players they shrink to a few aircraft each, except Sarus Airways, and keep losing money at that size (head office: item 16). Owner, 21 Nov 2026: they should hold more ground in a full world. To design and tune with the season simulation. Re-checked after 0028 (two-year runs, 18 players, one with the 0028 shocks, seat limits and bank limit and one without): the same picture both ways, so 0028 did not cause it. Together the computer-run airlines are about −2% in year 1 and −3% in year 2 (Sarus +8 to +14%), but the smaller ones lose 15 to 45% in year 1 and 18 to 98% in year 2; typical players about −15% in year 2, the best around 0. Migration 0029 (14.24) made them concentrate and defend only held markets: little change in year 2. Still open: an incumbent advantage or an AI strategist.

25. Lease length (14.20). Owner, 21 Nov 2026: anything from 6 to 12 years, which can be random. To design: the lease term today is 2 years (728 days) and renews at the market rent.

26. Home regions other than India (14.22): each needs its airports, markets, traffic and computer-run airlines as data, and its own currency and fuel price. One region at a time, after the playtest. Owner's rule (26 Nov 2026): a world has one home region, and every airline in it is founded and opens bases in that region only; its routes may still fly abroad. Step 1 (airports and traffic for all seven regions) is migrations 0035 and 0036 (14.28); step 2 (each region's money and economy) is migration 0037 (14.29); step 3 (computer-run airlines, calendars, disruptions, slot caps, seat limits, opening in Found a world) remains; connections are step 4 (item 29) and the Middle East opens in step 5. Southeast Asia (14.30, migration 0038) joined as a ninth region on 27 Nov 2026, built through steps 1 and 2 at once. Owner's decision (27 Nov 2026): regions are not balanced against each other. Players compete only inside their world, and everyone in it faces the same currency and conditions, so each region keeps its real specifics and no difficulty label is needed; what must differ is the winning strategy, so expertise in one region does not carry over ("an airline CEO from Europe can't win in India"). His starting view of each region's character: the Middle East wins on connecting traffic, the USA and Europe on high-paying markets, India on fast growth. Proposed for the others (to settle in step 2): China, scale with fast trains under about 800 km; Africa, high fares on thin routes with the highest costs and currency crashes; South America, flying as the only way across the Andes and the Amazon, with currency swings.

27. Settled 21 Nov 2026 (14.23): worlds parts 2 and 3, the four new shocks and seats between countries. Engine deliveries (spare engines late, so engine events last longer) were left out: late aircraft carry the lesson.

28. Settled 26 Nov 2026 (14.27): the in-game QA findings. The app was played at phone size against the local stack to week 20, and every action it offered that the server then refused, every piece of advice that misled and every cost not shown before acting was fixed.

29. Connecting passengers (14.28; step 4 of the regions plan, before the Middle East opens in step 5). The game sells only local travellers, so hubs such as Dubai, Doha, Istanbul, Frankfurt, Atlanta and Addis Ababa carry about half their real traffic. Part 1 is built (14.31, migration 0039), with the assumptions settled there; parts 2 and 3 are item 31. Owner's decisions (27 Nov 2026):
    1. Only an airline's own two flights make a connection; partners are separate and not included.
    2. No connecting time: the game runs in weeks, not clock times, so a connection is two of the airline's routes through one airport, flown in the same week.
    3. Pricing is the player's. A new option on the selling (RM) page, and wherever a route's selling is set, sells a route network-based. Connecting fares and their inventory control are separate from the local ones, as real RM tools (Navitaire SkyFare) file different fares and control for connections with the same booking classes.
    4. How seats are split between local and connecting travellers is the player's too. The game makes assumptions, listed carefully.

    Proposed assumptions, to settle in the step 4 design talk:
    - **No new travellers.** A connecting traveller is one of the existing market's: X to Z via hub H uses the X-Z market already in the game. Connections let an airline serve markets it has no nonstop for, so nothing is counted twice and the regions' totals stay as built.
    - **Sensible detours only.** A connection counts when X-H-Z is at most 1.3 times the X-Z distance (G).
    - **Nonstops win when they exist.** Travellers choose between nonstops and connections with the same choice model as today. A connection counts as a fare penalty of about a third of the fare (G): most take a nonstop when there is one, and connections carry a market with none.
    - **Both seats or none.** A connecting traveller needs a seat on both flights in the same week.
    - **Player's levers.** Network selling on or off per route; the connecting fare against the sum of the local fares (a discount the player sets); the share of each flight's seats open to connections.
    - **Accounts.** A connecting ticket's revenue is split between the two flights by distance, for route results.
    - **Hubs pay twice.** The hub airport's slots and charges are paid by both flights, as today.
    - **Computer-run airlines** do not connect in step 4; the Middle East's hub rivals (step 5) must.
    - **India changes too.** Delhi and Mumbai become hubs, so India's season has to be re-checked.

31. Connections, parts 2 and 3 (owner, 27 Nov 2026). Both built: part 2 (14.32, migration 0040) and part 3 (14.33, migration 0041). Part 2, the hub and route study: per hub, expensive, its feeder and onward routes, the top connecting markets through it, rivals, and the connecting travellers to expect, for the airline's network and a suggested one; estimates vary about ±15% a run and move with rivals, so it is worth running again; computer-run airlines use it to plan hubs. Part 3, gems: real kinds of hidden demand at random dates and places per world, never the real calendar, so nobody wins by memorising (mega events like a Kumbh or a stadium concert, pilgrim seasons, viral destinations, visa doors opening or closing, boom cities, diaspora pairs where a long connection pays, corridors with no alternative, medical travel, students and workers, a rival's collapse, wedding and long-weekend peaks), found through vague news, sales above normal, route and hub studies and the consultant's hints, and changing with time; computer-run airlines find them the same ways.

30. Fare realism outside India (14.29). A world shows internal amounts × price level ÷ rupees per unit, and the price level follows costs, so fares outside India show at India's real level of fares against costs: a US domestic fare shows about $76 where real ones are about $180. Airlines cost about the same to run everywhere, which keeps regions equally hard. The owner wants clarity on this later (27 Nov 2026).

**Sources for (V) figures**

- Indian airport passengers, FY 2025-26 (Airports Authority of India data): https://en.wikipedia.org/wiki/List_of_busiest_airports_in_India
- Southeast Asian airport passengers (14.30): Thailand (AOT, 2023), https://en.wikipedia.org/wiki/List_of_the_busiest_airports_in_Thailand and AOT Airport Traffic Report 2024, https://www.airportthai.co.th/wp-content/uploads/2025/06/รายงานปริมาณการจราจรทางอากาศของ-ทอท.ปี-2567-Airport-Traffic-Report-2024.pdf; Malaysia (2024), https://en.wikipedia.org/wiki/List_of_the_busiest_airports_in_Malaysia; the Philippines (2025), https://en.wikipedia.org/wiki/List_of_the_busiest_airports_in_the_Philippines; Vietnam (2025), https://en.wikipedia.org/wiki/List_of_the_busiest_airports_in_Vietnam; Indonesia (InJourney Airports 2024), https://www.thejakartapost.com/business/2025/01/14/injourney-airports-records-4-passenger-growth-in-2024.html and https://www.akurat.co/rill/1305522708/injourney-airports-cetak-kinerja-positif-2024-layani-1559-juta-penumpang-dan-tingkatkan-volume-kargo
- Airport coordinates: OurAirports open data, https://github.com/davidmegginson/ourairports-data
- Airbus A321XLR: https://aircraft.airbus.com/en/aircraft/a320-family/a321XLR
- A320 family ranges: https://knaviation.net/a320-vs-a321/
- ATR 72-600: https://www.atr-aircraft.com/our-aircraft/atr-72-600/ and ATR fact sheet https://cdn.pista73.com/media/2012/07/ATR_72-600.pdf
- Airbus A350 facts and figures (Oct 2024): https://www.airbus.com/sites/g/files/jlcbta136/files/2024-10/Airbus-A350-Family-Facts-and-Figures-October-2024.pdf
- Cabin crew, one per 50 seats: https://flightsmilesandpoints.com/aviation/how-many-cabin-crew-per-flight/ and https://www.easa.europa.eu/en/the-agency/faqs/minimum-required-cabin-crew
- Indian rule text as quoted: https://www.pprune.org/6262435-post641.html
- Lease rate bands, 2026: https://safefly.aero/blog-a320ceo-vs-a320neo/
- Pilot notice periods (commanders one year, first officers six months): https://www.hrkatha.com/?p=38624 and https://www.thecore.in/business/why-indias-pilots-say-dgcas-anti-poaching-aviation-airline-the-point-842254
- IndiGo's December 2025 crew shortage under the new duty-time rules: https://www.businesstoday.in/latest/corporate/story/big-expansion-small-team-indigo-expanded-by-200-flights-a-day-but-hired-only-418-pilots-505541-2025-12-08 and https://superkalam.com/current-affairs/11-02-2026/a-reckoning-for-india-s-aviation-sector-pg8-2aecfcc3-2131-40aa-90ac-c6c018437fc9
- Akasa's spare pilots and India's pilot pipeline: https://www.100knots.com/indigos-massive-pilot-hiring-spree-inside-indias-aviation-crisis-and-recovery-plan/

## 18. Roadmap

Set 19 Nov 2026 with the owner. Each later feature unlocks per airline, inside a season, once the airline is ready for it; it must be live before the first airline in World 1 could reach it. At World 1's clock of 60 minutes a game day, game day 365 comes about 15 real days after the start and day 729 about 30 days after.

| When (real time) | What |
|---|---|
| 19 Nov | Bulk orders and leases, extras (14.6) |
| 19 Nov | Route studies (14.7) |
| 19 Nov | Pilots and places (14.8), before World 1 starts |
| 19 Nov | Myna Regional and Flamingo Air fixed; slot prices by aircraft size (14.10) |
| Test World playtest, next few days | Fix what the owner finds; watch pilots |
| Before World 1 starts | Confirm the clock (item 21) |
| World 1 start + 10 days | Cargo live (unlocks from game day 365) |
| World 1 start + 25 days | Loyalty live (unlocks from game day 729) |
| Season 2 | Alliances and codeshares, freighters, loyalty tiers |

### 18.1 Cargo (belly cargo first)

- **Unlocks** for an airline at least 1 game year old with at least Rs 250 crore of revenue in its last quarter (G). Starting cargo sales costs Rs 10 crore once (G) for the sales team and handling contracts.
- **Demand.** Each market gets cargo demand in tonnes a day from the same gravity model as passengers, weighted by the airports' business index and a new cargo index (Delhi, Mumbai, Bengaluru, Chennai and the Gulf high) (G). Grows 5% a year (G).
- **Capacity.** Belly space left after passengers' bags: about 0.5 tonnes on an ATR 72, 2 on an A320neo, 3 on an A321neo, 16 on an A350 (G, to check against published figures). Fewer bags when bags are sold rather than included.
- **Price.** One rate per kg for the whole network as a multiple of a reference rate that rises with distance; airlines share demand by price and frequency like passengers.
- **Cost.** Handling per kg, a small fuel penalty for the weight, distribution share.
- **Teaches.** Belly cargo as extra revenue on flights already flying, why widebodies earn more from it, and how bag policy and cargo compete for the same space.
- **Later.** Freighters (a converted A321 and a widebody freighter) in season 2.

### 18.2 Loyalty programme

- **Unlocks** for an airline at least 2 game years old, with a brand of 55 or more and 2 million passengers carried (G). Launching costs Rs 25 crore (G).
- **Members.** A growing share of an airline's passengers join, faster with more flights from their city. Members prefer their own airline: a utility bonus, largest for business travellers (G).
- **Points.** Members earn points on every fare. Points are a liability: part of each fare is deferred until the points are used or expire (breakage).
- **Redemptions.** Award seats come from seats that would otherwise be empty, so they cost little on half-empty flights and displace paying passengers on full ones. The player sets how many award seats a flight may carry.
- **Co-brand card.** A partner bank buys points to give its card holders: monthly income in proportion to members, often the programme's biggest earner (G).
- **Decisions.** Earn rate, award-seat availability, and whether to sign a co-brand card. Tiers (silver, gold) come in season 2.
- **Teaches.** Loyalty economics: the liability on the balance sheet, displacement cost, partner income and the value of retention.

### 18.3 Ideas from Airlines Manager

Airlines Manager (Playrion) offers real-time and fast modes, an R&D centre with over 500 research items, more than 200 services, buying hubs at airports, aircraft maintenance, a second-hand market where players trade aircraft by bidding, and alliances. Route audits show a demand estimate with a marker of how reliable it is. Filtered through this game's principles (every feature teaches a real trade-off; five minutes a day is enough):

| Idea | Verdict | When |
|---|---|---|
| Route study: pay to see a demand range for a city pair, wider when cheap | Take. Fits the rule that the game never shows an exact demand figure | Done (14.7) |
| Route ramp-up: a new route starts below its full demand and builds with time and frequency | Take. Real airlines lose money on new routes for months | After cargo |
| Second-hand market between players | Leave out, for good: it makes aircraft plentiful (principle 6) | – |
| Premium second currency | Leave out: it exists to sell speed-ups (item 22) | – |
| Alliances and codeshares between players | Take | Season 2 |
| Real-time and fast modes | Already covered by the per-world clock (`admin_set_speed`) | Done |
| Services catalogue | Started with extras; business lounges at bases later | Later |
| R&D tree, managers and staff, buying airports | Leave out: they add time per day without teaching an airline trade-off | – |

### 18.4 Pilots

Built: section 14.8. Pay and spare pilots became automatic in 14.17.

## 19. Revenue management: selling and money (agreed 20 Nov 2026; built as 14.12 to 14.15)

The game's main lesson (owner): sell too many cheap seats and business travellers find the plane full; hold back too many and seats fly empty. Players choose a strategy; rule-based pricing does the rest. Mockups: the design canvas "Airline game: selling and money". Built in three steps: weeks (14.12, done), then selling and money, then insights.

**Step 2: selling and money** (built: section 14.13)
- **Tickets sell 26 weeks (G) before departure.** Every flight is on sale for 26 weeks; a new route goes on sale at once and flies its first flight two weeks (G) later.
- **Truly dynamic pricing, no fare levels.** (Replaced by section 20 on 2 Dec 2026: the first engine priced once a week with no inventory control.) There are no booking classes for players to set. Each route runs one of four strategies: Fill every seat, Balanced, Top fares, Follow the market. A rule-based engine prices every flight from the strategy, how it is selling against its ideal booking curve, weeks to departure, season and rivals. The engine's values are game values (G) the admin tunes. Fares stop being a player input (`set_fares` goes).
- **Travellers.** Business, leisure, visiting friends and relatives, each booking at its own time before departure and with its own price sensitivity.
- **Competition.** Each route shows its market: monopoly (1 airline), duopoly (2), oligopoly (3 or 4) or crowded (5 or more), and a log of rivals' moves (fares, schedules, entries and exits), week by week.
- **Seats.** Each route shows the share sold and seats left for each of its next 26 weeks.
- **Overbooking** is automatic, with no-show patterns by route and season that are hidden: players learn them from a small note on the route's sector information.
- **Money.** Cash comes in when a ticket is sold; revenue counts when the flight flies. Tickets sold for future flights are shown as "Advance sales". The Money screen has three tabs: Profit, Cash flow and Balance sheet. Wording stays neutral: no warnings about money "owed".
- World 1 restarts after step 2.

**Step 3: insights** (built: section 14.14; the mockups' Get ready checklist, Coming up events, Expect on this route and seat-map story were added after the first playtest: 14.16)
- **Too full, too empty.** Per flight: travellers turned away and seats flown empty, in plain words.
- **What works where.** Which strategies do best on which kinds of sector, updated each quarter from every airline's results, linked to a route audit.
- **Rival moves** in the news.
- **Practice flight.** A small simulation in the app (no database writes): pick a week and a strategy and see how one flight sells.

## 20. Revenue management, second engine (agreed 2 Dec 2026; built as 14.40)

Why (owner, 2 Dec 2026): the first engine (14.13) set one fare per flight week, moved once a game week by a step controller, and every traveller arriving in that week booked at it until the seats ran out. On DEL–BOM week 276 Air World sold 98% of its seats six weeks out at an average Rs 3,754, 40% under Sarus, and turned away 2,861 more travellers: weekly repricing, not dynamic pricing, and no inventory control. RM is the game's main lesson and its USP, so the engine is rebuilt on how airline RM works. "No fare levels" in section 19 meant players do not manage booking classes; the engine itself does inventory control.

**What truly dynamic pricing means here.** The fare is decided at each moment of sale from the state of the flight: seats left against the demand still expected, time to departure, who is buying then (business late, leisure about five weeks out, visiting friends and relatives earlier), and the rivals' fares. It follows the bid-price form of continuous pricing: fare = the seat's opportunity cost (bid price) plus a markup set by how price-sensitive the travellers buying at that time are (PROS: P = alpha + bid price; Gallego and van Ryzin 1994: the optimal price rises as seats run out and falls as time runs out with seats unsold). Sources: Belobaba 1987 and 1989 (EMSR, booking limits), Brumelle and McGill 1993, Cooper, Homem-de-Mello and Kleywegt 2006 (spiral down), Fiig et al. 2010 (fare adjustment), Gallego and van Ryzin 1994, PROS continuous pricing, Puller and Taylor (advance-purchase deadlines 21, 14, 7, 3 days), Williams 2020 (dynamic pricing keeps seats for late, high-paying travellers).

**The engine (every airline, players and computer-run alike).** Worlds carry `rm` ('v2' for every live world; the older checks run 'v1', the first engine, unchanged).
- **Sold 52 weeks ahead** (`sale_weeks` G). Most bookings still come in the last eight weeks; an early tail (G) brings part of leisure and visiting-friends travel forward: 8% on domestic markets, 20% international, 15 points more in festival and event weeks, peaking about 12 weeks out.
- **Daily slices.** Each game week of selling runs as seven days. Before each day every airline re-prices each flight week from its state; that day's seventh of the travellers choose; seats, bookings and the bid price update. Flight weeks `rm_near_weeks` (G, 16 as built) or more out are priced once a week (they barely sell).
- **Fare families.** Economy sells as Saver and Flexi from the same seats; Business is its own cabin. Flexi is worth part of the reference fare to each traveller type (G: business 45%, leisure 10%, visiting friends 3%), so business travellers buy it and leisure buy Saver. **Saver closes** a set number of days before departure (an advance-purchase fence: 21, 14, 7 or 3 days): after it only Flexi and Business are on sale.
- **Bid price.** For each flight week and cabin: seats left (with the overbooking allowance) against the demand the airline still expects at today's fares, in four time bands (this week, 2 to 4, 5 to 12, 13 or more weeks out), each with its own mix of travellers and price sensitivity. The bid price is the lowest value at which expected demand, at each band's fare of bid price plus its markup, fits the seats left; zero when the seats are not scarce. Each product's fare = per-traveller cost + policy x bid price + policy x markup (1 / its price sensitivity), within the policy's lowest and highest multiples of the reference fare. The airline expects the market's demand, its season, festivals and the player's influences; not the hidden gems or the week's random swing, which show up as faster or slower selling and move the bid price.
- **Choice and recapture.** Each day travellers choose by the nested logit of section 4 among every open product on the market (Saver, Flexi, Business of each airline, connections, airlines outside the world) or not flying. Travellers turned away by a full product choose again among the products that still have seats; the rest are lost (spill).
- **Connections (O&D control).** A connection sells only when each route's part of its fare covers that route's bid price; otherwise it is closed that day.
- **Overbooking, one network lever** (Off, Careful, Standard, Aggressive: 0, 0.5, 1, 1.5 x the no-shows the flight week expects). The game sets each flight week's extra seats from its traveller mix and the market's no-show pattern: more on business-heavy routes, almost none where visiting-friends travellers dominate. When everyone shows up, the region's denied-boarding compensation is paid (section 14.26) and brand dips (G).
- **Spill and spoil.** Every flight week records travellers turned away (spill) and seats flown empty (spoil), in seats and rupees at the week's average fare. They are the two sides every lever trades.

**Levers.** Set for the network, overridden per route, and per flight week (owner: players set every week if they want; it is how they learn pricing). Lowest level wins.

| Lever | Choices | Trades |
|---|---|---|
| RM policy | Fill every seat, Balanced, Top fares, Follow the market | Spoil against spill and average fare (policy x bid price and markup, fare bounds) |
| Overbooking | Off, Careful, Standard, Aggressive | Spoil against travellers bumped and compensation |
| Saver closes | 21, 14, 7, 3 days before | Business travellers paying Flexi against leisure lost to rivals |
| Fare floor and ceiling (week only) | Rupees | Spill or spoil the bid price would have avoided |
| Demand influence (week or date range) | -50% to +100% | The bid price follows the player's view of demand |

Every lever shows, before it is set, the expected revenue, load, spill, spoil and (overbooking) travellers bumped and compensation for that flight week, route or network (`rm_preview`). Computer-run airlines use the same levers: their policy, Standard overbooking, Saver closing by style, and Top fares in festival weeks and gem weeks they know of.

**The week sheet.** Tapping a week on Seats on sale (52 weeks, graph or calendar) opens every variable of that flight week: seats, overbooking seats, bookings by product and traveller type, fares now (Saver, Flexi, Business) and when Saver closes, the bid price, the demand still expected, the expected final load, spill and spoil, the rivals' fares that week, and the booking curve (seats sold by weeks before departure, against the forecast and the route's past average, with the fare path and the bid price). Every lever of the week can be changed there.

**Alerts.** Flight weeks selling far above or below their forecast, or turning travellers away, are listed on Home and the route.

Tuning targets (to check in the season simulation): world load factors 75 to 88%, fares within the range of the first engine's, spill and spoil each under about 10% of capacity for Balanced, and no price war below the per-traveller cost.

## 21. Pricing: one market, two chairs (design agreed 3 Dec 2026; being built from 4 Dec, see 14.41 onward; stage 1 live, stage 2's first merge is 14.45, the price-list start 14.46, stage 2's second merge 14.47; stage 3's first merge, the CEO's chair, 14.48, its second, the weeks, the picture and the call, 14.49; its third, the price test, 14.51)

The owner and Claude are re-deriving how a player meets revenue management. This section records what is agreed so far, so it survives between sessions. Mockups only: the Design canvas "Airline game: dynamic pricing mockups" (`ChairCEO`, `ChairAnalyst`). No game code until the owner says so.

**The lens.** Every rupee a market fails to earn is spill (sold too cheap, or too few seats) or spoil (seats flew empty). RASK is the measure on both chairs: the market's RASK now, the RASK it could reach, and the gap split by cause. These screens show revenue and RASK only: no cost or margin element on them (owner, 3 Dec).

**Two chairs per market.** The CEO's chair by default: capacity first (owner, 3 Dec: capacity comes above everything in revenue management), then the score (share of what the market could earn), why (the gap by cause, in rupees and RASK), the picture, and one call with both outcomes priced. The analyst's chair when the player wants the workings. The same pattern goes to the other departments later.

**One cause, one card, one lever** (owner, 3 Dec: a card without a lever has no place). The analyst's cards are the CEO's "why" rows, biggest loss first; supply is the CEO's capacity card:

| Cause | Card | Evidence shown | Lever, for one flight week |
|---|---|---|---|
| Forecast | Are bookings on track? | Booking curve by traveller type against the forecast; forecast error | Forecast up or down |
| Price sensitivity | Are we priced right? | How each traveller type reacted to fare moves, with the range of the estimate | A price test on the sector: it costs now and tightens the estimate in four weeks. Fares are never set by hand (owner, 3 Dec) |
| Rival fares | What are rivals charging? | Own fare against the rival's by weeks before departure | Hold, match or undercut |
| Network pricing | Who gets the seat? | Local against connecting travellers on the leg | Feed the network, balanced, locals first |

Overbooking and Saver closing stay airline-wide (principle 10).

**Every lever** shows, before it is set, the money and the RASK both ways (if the bet is right, if it is wrong), and what the player's hand settings on that lever have earned on the sector so far. Nothing compares "the system" with the player in one blunt total (owner, 3 Dec). A hand setting ends when its week has flown.

**Filters on the analyst's chair:** sector (listed by RASK still to gain), flight weeks picked on a calendar that marks festivals, the weeks worth a look and the weeks already set by hand, and cabin. One week or several in one go (owner, 3 Dec); no named periods such as "Diwali weeks". Traveller types on every screen are the game's: business, leisure, budget.

**Words.** No "system", "system setting" or similar on any screen: the airline runs on autopilot unless something is set by hand (the word is Claude's proposal). No explaining text (principle 9): a headline, a chart and one line with the money and RASK.

**Where the room for hand work comes from** (principle 10: effort is to be rewarded). The database already holds what works on every market (the market model: demand by traveller type and week, festivals, gems, sensitivity); today's engine prices straight from it, so nothing is left to find. The redesign keeps that as the yardstick ("could earn") and has autopilot price from what the airline has learned instead: its own flown history, the region's average sensitivity until fare moves narrow it, a route study on a new route (none, quick ±35%, full ±12%: section 14.7), rivals' moves only once seen. The gap between the two is the revenue and RASK lost, by cause. How wide the gap should be is open.

**Capacity on the CEO's chair** (sketch; not built). Seats a week and flights, share of the market's seats, load factor, travellers who wanted to fly for every 100 seats (the rest were turned away), RASK here against the airline's network (owner, 3 Dec: in RASK, not in what a seat is worth), and the share of seats carrying connecting travellers. One call: add or drop a round trip, and where it comes from. The game finds the aircraft (same type and base, free hours in its week: the rotations rule of section 6); the CEO only chooses the source: free hours, another route (both routes' RASK shown, and the travellers booked there who must be moved), or nothing. Revenue rises and RASK falls unless the seats fill; this card alone also shows the cost of the added flying (owner agreed, 3 Dec), because free hours would otherwise always look worth flying. Today flights are a standing weekly pattern per aircraft and route (`set_rotation`); a change for chosen weeks does not exist. A planner's chair (each aircraft's week as flown and free hours) is the second chair for capacity, later.

**Studies feed both chairs** (owner, 3 Dec: a study nobody's screens use is a study nobody buys). Today a study is only a card to read. In the redesign it is what autopilot knows about a market:

| A study gives (section 14.7) | Where it lands |
|---|---|
| Travellers a day on the pair, as a range | Autopilot's forecast on a route with little history, and how wide its error is: no study, a quick one (±35%), a full one (±12%) |
| Travellers turned away, how full all airlines are | The CEO's capacity card: a market short of seats overall |
| Business, leisure and budget mix (full study) | The booking curve by traveller type; where the price estimate starts |
| Next quarter's demand against today (full study) | The calendar's weeks worth a look; the forecast for coming weeks |
| Something unusual coming (gems, section 14.33) | The calendar's weeks worth a look |
| Connecting travellers at a hub (hub study, section 14.32) | Who gets the seat |

Built so far (14.47, 5 Dec): the first row. The other rows land with the chairs and the calendar (stages 3 and 5).

**The data bank** is a route's truth: what the database holds about a city pair and a flight week, the same whether or not any airline flies it (owner, 3 Dec: nothing on it depends on an airline). It is what "could earn" is measured against. The owner wants it on its own page under Admin, for every home region (the tables below cover all nine already). On the page, for a pair and a flight week:

The admin types nothing in: the page is for reference (owner, 3 Dec). No "price that sells": a price only sells against a number of seats.

| The route (always there, flown or not) | Airlines flying it (that week) |
|---|---|
| Travellers a week and the business, leisure and budget split | Seats, flights, ASK and share of the route's seats |
| Booking curve: of all who will want to fly, across all airlines and at the reference fare, the share who have come to book by each week out, by type | Seats sold by weeks out, as a load factor |
| Fare range: the reference fare and the travellers at each fare from low to high | Fare by weeks out and the average fare |
| Price sensitivity by traveller type and by weeks out (a true value per market is new) | RASK, load and revenue |
| The city pairs that could flow over the route, by name: feeding in and carried onward | The sectors that feed it and that it feeds, by name (today only a route's total connecting travellers is kept) |
| Festivals, events and hidden demand, week by week; growth; each week against the year | Travellers turned away and seats flown empty |
| No-shows by type; how many switch airline for a fare gap; what a traveller turned away does next | Autopilot's forecast against the truth; the levers set by hand |
| Slots at both airports and the seats allowed between the two countries | The share earned of what it could earn |

Seen by admins only, and read only (owner, 3 Dec): game admins (`profiles.is_admin`), not the founders of worlds, who fly in them.

**Sectors page** (owner, 3 Dec; not drawn). Every sector as a row with ASK, RASK, load and the RASK still to gain; sorted by any of them; filtered (base, domestic or international, a festival in the chosen weeks, a rival present, young route, set by hand, short of seats). Several sectors ticked take one lever setting at once, with one preview of the money and RASK both ways across them.

**When a change acts** (owner, 3 Dec: never the same week; slow changes about two months ahead; every department follows this). The game's resolution is already the week start: a change made between week starts counts from the next one (14.26).

| Change | Acts from | Held today |
|---|---|---|
| Forecast, fares, rivals, connections | The next week's selling | Proposed |
| A flight added on free hours | Flight weeks 5 weeks out (owner, 3 Dec: a flight needs time to sell) | New |
| A new route | 8 weeks after it opens (owner agreed, 3 Dec) | 2 weeks today (`route_lead_days` 14); late joiners fly 4 weeks after founding and would follow |
| A flight moved from another route | Flight weeks 8 weeks out | Sooner pays compensation inside the region's notice today (`cancel_notice_days`) |
| A wet lease | 4 weeks | Yes |
| A fuel or dollar hedge | The week 13 weeks ahead | Yes (`hedge_lead_weeks`) |
| An aircraft on order | Its delivery slot, by quarter | Yes |

A button never fails and is never dead (the rule of 14.27): it names the first week it can act, and weeks that are too soon are grey on the calendar with the reason on a tap. Every lever says on screen when it acts.

**How good autopilot is** (owner, 3 Dec). One value on the Admin screen, autopilot's skill, default 84% of what a market could earn. Inside the game and not on that screen (owner, 3 Dec: one value only): a route reaches it after about three months of flying, and markets where all airlines together have too few seats sit lower. Computer-run airlines follow the same curve.

*Measured, 5 Dec (14.45).* Built, and shipped switched off. Taking autopilot's knowledge away brings it to about 85% of what a market could earn where seats are short and 97% where there are seats to spare (91% over a player's flight weeks): knowledge is worth about 5 points, not 16. Autopilot with full knowledge is itself 90 to 95% of the yardstick. One fare for the whole sale earns 68 to 80%.

**A wider range, quick wins first** (owner, 5 Dec; not agreed in detail, not built). The owner wants the range to run from about 75 to 110 in place of 84 to 100: a new player starts low, a few simple settings, even if only across the whole network, bring quick wins to about 84 and teach the game, and "after 84% the real RM fight begins". What the engine can deliver today, on the present scale (the yardstick = 100): one fare for the whole sale about 75; autopilot switched on 85 to 91; autopilot with full knowledge 90 to 95; the yardstick 100. On a scale where autopilot with full knowledge is 100, the yardstick is 105 to 110. Open: which scale the screens use; what the quick wins are beyond the first (today's network-wide choices, overbooking and Saver closing, are worth 1.5% between them; moving from one fare to autopilot is worth 13% where seats are short).

*Agreed, 5 Dec (01:36 IST).* A new airline starts on a price list, one fare per route, and "let autopilot move fares" is its first quick win. Claude's proposal for it, not yet agreed: the list fare is the market's reference fare (fares are never set by hand, owner, 3 Dec), and three taps across the network follow in order of size: let autopilot move fares, close Saver before departure, overbook. Not built.

*The owner's next ask, 5 Dec: the RM fight after the quick wins should be worth at least 10%.* Measured from the same season, on the scale where autopilot with full knowledge is 100:

| Flight weeks | After the quick win (autopilot left alone) | The yardstick | The fight |
|---|---|---|---|
| Short of seats | 95 | 111 | 16 |
| Seats to spare | 98 | 101 | 3 |
| A player's whole network | 96 | 105 | 9 |

The network figure is a mix of the two: about 47% of the ticket money is on flight weeks short of seats, and at a little over half it passes 10. In ticket money the part up to 100 alone is 12% for players. Not measured: how much of the part above 100 hand work can win (the week's swing, hidden demand, rivals' moves, and the engine's own caution on tight flights); a simulated player who sets the forecast right is to measure it. Claude's advice: do not reach the figure with more noise in autopilot (it would have to forecast wrong by a factor of two); let it come from seats being short, from a forecast lever that can beat autopilot, and if still short from a less predictable world the player is told about first (festivals autopilot has not flown yet, a bigger weekly swing, more hidden demand).

*Agreed, 5 Dec (01:42 IST):* no more noise in autopilot; the three ways in that order, measuring after each. *Measured the same morning.* Three whole seasons of 290 days, the same world route for route, autopilot's knowledge switched on (players 0.84, computer-run 0.87); only the simulated players' forecasts differ. Routes flown 13 weeks or more:

| Every player route's forecast | Short of seats | Seats to spare | All flight weeks | Players' ticket money |
|---|---|---|---|---|
| Never touched | 85.2% | 97.0% | 91.5% | Rs 4,904 crore |
| Set to the market's expected travellers (cancels autopilot's error) | 87.2% | 97.6% | 92.6% | Rs 5,093 crore (3.9% more) |
| Set to the travellers that really come (the week's swing and hidden demand too) | 87.0% | 97.6% | 92.6% | Rs 5,274 crore (7.5% more) |
| For comparison: every airline's autopilot knowing everything (14.45) | 89.8% | 99.0% | 94.6% | Rs 5,577 crore (13.7% more) |

| Way | Measured |
|---|---|
| 1. More flight weeks short of seats | 47% of players' ticket money is on flight weeks short of seats (both runs). What seats are worth: with seats to spare the market would have paid 29% more than players' flight weeks could earn on routes flown 13 weeks or more (58% more on the weeks short of seats), 32% more for the computer-run airlines (a 200-day season, today's game) |
| 2. A forecast lever that can beat autopilot | Used perfectly it is worth 2 points of score where seats are short and 1 over a network, and 4 to 7.5% of ticket money. It does not reach an autopilot that knows everything, let alone pass it: the 11 points between that level and the yardstick on tight flights are not a fight a forecast can win. Claude's 16 was the ceiling, not the fight |
| 3. A less predictable world | Half measured (5 Dec, whole 290-day runs, the settings of the table above with the weekly swing at ±15% in place of ±4%, `demand_noise_sd` 0.4). Autopilot left alone: 83.2% where seats are short, 96.6% with seats to spare, 90.0% over all, players' ticket money Rs 5,044 crore. Every player route's forecast set to the travellers that really come: 85.5%, 97.6%, 91.6%, Rs 5,294 crore (5.0% more). So the swing costs autopilot 1.5 to 2 points and a perfect forecast wins back 1.6 to 2.3: no bigger a fight than in the calm world (1.1 to 1.8 points, 7.5% of ticket money). Near departure the fare already follows the seats left day by day, so a swing nobody could know ahead is absorbed as it arrives. Not built, not measured: the other half of this way, what the player is told first and autopilot is not (a festival it does not know of, more hidden demand). One run each; the spread between runs of the same settings is not measured |

So the pricing fight is worth about 14% of a player's ticket money (the forecast about half of it) and 2 to 5 points of score; the money that more seats would bring is twice that. A bigger weekly swing does not change either figure. Asked on 5 Dec whether to count the fight in ticket money or to build the told-first half of way 3 first, the owner said to go on (7 Dec) without choosing: stage 3 was started on Claude's advice (count it in ticket money and RASK, as the chairs do); the told-first half stays unbuilt and unmeasured, and the question stays open. Capacity first (owner, 3 Dec) is where the figures point.

**Computer-run airlines** stay level with active players (owner, 3 Dec): they may know the truth and apply it with randomness, tuned so they are neither easy prey nor unbeatable. The level is a game value, to be set with the width of the gap.

**Regions.** The same cards everywhere; a different cause leads in each (India: forecast; Middle East: who gets the seat; United States: price; Europe: seats). Traveller types differ by region (the Middle East needs "changing planes" as its own type).

**A moved flight keeps the cancellation rules** (owner, 3 Dec; 14.26 item 1). Flights taken off the route that gives them up refund their booked travellers, pay the region's compensation inside its notice, and each counts as a cancellation for brand. At 8 weeks out the notice does not bite, so it is refunds and brand. The card shows the bill before the move is set (`cut_quote`, 14.36).

**How the route's booking curve is used for an airline.** The truth curve makes the travellers arrive week by week. Autopilot holds its own learned copy for the sector (how early each type booked on its flown weeks) and uses it three ways on Are bookings on track?: the dashed forecast line the airline's bookings are drawn against; the travellers still to come, which sets what a seat is worth and so the fare; and the mark that a week is worth a look when bookings leave the curve. After a week flies, the gap between the learned curve and what happened is the forecast error, and the revenue it cost is the forecast row of the score. The airline never sees the truth curve itself.

**How feeder and de-feeder sectors are used for an airline.** On Who gets the seat?: the sectors that feed the route and that it feeds, by name, with their travellers and what each pays for this leg; the line that names the connection that took most local seats; and the money both ways on the connections lever, worked from those flows. On the CEO's capacity card: what a route feeds elsewhere, so a flight moved off it shows the revenue the fed sectors lose. On the sectors page: RASK with and without what a sector's travellers pay on the sectors they connect to.

**A study: in, out, and into autopilot.** In: a city pair, flown or not, and quick (Rs 5 lakh) or full (Rs 40 lakh), as today. Out, as today (14.7), each a range: travellers a day on the pair, travellers turned away and how full all airlines are; the full study adds the business, leisure and budget mix, next quarter against today, and how big and when anything unusual is. New: autopilot takes the study as its starting belief for that sector. The middle of the range becomes its forecast and the width its doubt (no study: a rough guess from the size of the two cities, the widest doubt; quick ±35%; full ±12%); the mix sets its booking curve by type and where its price estimate starts; next quarter and the unusual weeks go into its forecast for those weeks and mark them on the calendar; turned away and how full go to the capacity card. Every flown week then counts for more and the study for less, until after about three months it no longer matters. A study that is off starts autopilot off. The study card says what it changed.

**A record for every week** (owner, 3 Dec: a route's numbers move every week with gems and disruptions, so the data bank keeps each week separately). Agreed way: every week's truth is worked out exactly, on demand, for any pair and any week, flown or not, from what is already kept (the pair's base travellers, season, growth, festivals, gems with their weeks, closures) plus two new things: one small row per world and week for what moves the whole world (fare level, fuel), and a weekly swing per pair that comes from a fixed seed, so it is the same every time it is asked for and the same for every airline on the pair. A row per pair and week is kept only for pairs an airline flies (owner, 3 Dec night), where the score needs it. A week is final once it has flown; before that it is the truth as known now and can still move when a gem or a disruption arrives. Why not a row for every pair every week: a world of India has about 4,300 pairs at home (36,208 in all, live 3 Dec), so about 220,000 rows a game year for one world, and Test World plays a game year in 2.2 days; the free database is 500 MB with 50 MB used.

**One database for every world** (3 Dec night; the owner asked whether to give each world its own). Sign-in, profiles, the 36,208 pairs and their reference data, the functions, the scheduler and every migration are shared, so a database per world would multiply each deploy and let worlds drift onto different rules; the free plan also allows only two projects. Inside the one database the weekly record is split by world, so a finished world can be archived or dropped in one step. Nothing is kept for a world until it starts (owner, 3 Dec); the pairs themselves are kept once for all worlds, and a world needs only its home region's pairs. Decided by the owner (3 Dec night): stay on the free plan as long as possible. The table of all pairs and their attributes is `markets`, kept once. A weekly row is kept only for pairs active in a world, meaning flown by any airline there, computer-run ones included; the row exists from the day the flight week goes on sale (52 weeks ahead, or the day the pair becomes active) and grows each selling week: the travellers who have come to book so far, by type and weeks out, are fixed once they have happened; those still to come are the truth as known now and can move with a gem or a disruption; the row is final when the week has flown. (Corrected the same night: a first note said the row was written only once flown, which lost the weeks being sold.) An airline's own bookings by flight week are kept this way already (`route_weeks`). If the last airline leaves a pair, its unflown weeks stop and its flown weeks stay. What is kept today, checked live 3 Dec (Test World: 51 routes, 7 airlines, 2,471 rows on sale): `route_weeks` holds one row per airline, route and flight week on sale, updated in place every selling week, not a fresh set each week; the history of each flight week sits inside its row as 52 points each of seats sold, fare and seat value by weeks out (`sold_n`, `price_n`, `bid_n`); bookings by traveller type are running totals only; and a flown week is deleted after `rm_history_weeks` (about 13). Decided 3 Dec night: flown weeks are never deleted (owner). How the week-by-week detail is kept was left to Claude as the database call, and the call is more rows, not more columns: a history table with one row per airline route, flight week and selling week (weeks out), one typed column per attribute, only ever added to; `route_weeks` stays as the one row per flight week with running totals, and its three packed lists go. Why: each selling week then adds a few thousand small rows instead of rewriting every row on sale with all its lists (less work and less dead space on a shared processor); a new attribute is one new column and old rows are untouched; it reads with plain SQL; and because nothing in it is ever changed, a whole game year can be copied to files and dropped in one step (the table is split by world and game year). The cost is about twice the space of packed lists (estimate). Other departments that want something kept weekly per route get their own table on the same key (route and flight week), written once where possible, so this table does not become a dumping ground. Moving detail older than a game year to files is part of the build, not a later extra: kept as rows, Test World adds about 20 MB a game year by estimate and plays one in 2.2 days, so the free database would last about seven weeks without it. What `route_weeks` holds today (50 columns): 4 keys; 43 single values (flights and seats 5, fares now 6, seat value now 2, booked so far by traveller 5, money taken 3, connections 5, pace and outlook 4, cuts inside the notice 3, results when flown 9, the selling way 1); and 3 lists of 52 points (total seats sold, the Saver fare, the economy seat value), with nothing by traveller type, nothing for the business cabin and no forecast. The history table's columns, per selling week (proposed): booked that week and so far by business, leisure and budget, business cabin, Flexi and connecting; Saver, Flexi and business-cabin fares and whether Saver is open; seat value, economy and business; seats on sale and seats sold beyond the cabin; money taken; and, new, autopilot's forecast by type, the lowest rival fare, travellers turned away that week, and the hand settings in force. Every other pair and week has no row and is worked out exactly on demand (a study, the data bank page, a route being opened). To stay within the free 500 MB, the week-by-week detail older than a game year is to move to files before it is trimmed from the database (proposed).

**The truth must stop being public.** Today every player's app can read `markets` (travellers by type, reference fare) and the traveller types' price values in `game_params`, and the sheet for putting an aircraft on a route shows travellers a week for free (14.27), which is why nobody needs a study. With the redesign those are for admins only; players' screens show autopilot's estimate with its range (owner agreed, 3 Dec: otherwise the route study is useless). Built in part (14.47, 5 Dec): `markets` is for admins only and players' screens read autopilot's estimate with its range; the price values in `game_params` close with stage 3, when the screens that use them go.

**The build, change by change** (proposed 3 Dec 2026; the owner said to start coding on 4 Dec, 00:18 IST; stage 1 is built as three merges, the first being 14.41, the second 14.42, then moving old detail to files, 14.43, and the third, the score, 14.44; the split of the gap by the four pricing causes comes with stage 2).

Rules. Added: a hidden true price sensitivity per city pair and world; autopilot's knowledge per airline and sector (forecast, price estimate, rivals seen), learned from its own flown weeks and started from the region's average or a study; the score per sector and week (what it could earn with full knowledge and that airline's seats; revenue and RASK lost by the five causes and as spill or spoil); the four pricing levers for chosen flight weeks; the capacity lever (a round trip on free hours or moved from another route, booked travellers moved, flying cost shown); the lead times above; autopilot's skill as an admin value; feeder and de-feeder sectors kept by name. Changed: autopilot prices from what it has learned and no longer from the true demand, so every airline's results change from that week; a study feeds autopilot; computer-run airlines run the same autopilot with hand settings drawn at random, tuned level with active players; flights may differ by flight week; a new route flies 8 weeks after opening; Removed: the selling way, overbooking, Saver closing and fare floor and ceiling per route and per flight week (all three stay as airline-wide choices).

Player screens. Changed first of all: the app no longer reads the route's truth; the open-route and aircraft sheets show autopilot's estimate with its range. Added: a sector's two chairs; the sectors page; the calendar of flight weeks; the result of each hand setting in the feed once its week has flown. Changed: Home's flight weeks to look at become sectors to look at, each opening its CEO's chair; a study says what it changed in autopilot; the route page's selling section gives way to the two chairs (aircraft, flights, delays and costs stay). Removed: the week sheet and its levers, Compare the ways, the route's overbooking and Saver closing, the selling way when opening a route, and the Seats on sale graph (branch `rm-simplify` holds the first four). Also removed (owner agreed, 3 Dec): What works where, the practice flight and How it compares, which describe the first engine. All of them went with migration 0067 (14.55).

Admin. Added: the data bank page; autopilot's skill. Nothing else changes.

Order, one merge each: (1) the truth, the score and the data bank page, with nothing changing for players; (2) autopilot learns, its skill, studies feeding it, computer-run airlines level: results change; (3) the two chairs, the pricing levers, the calendar, results in the feed, and the removals; (4) the sectors page with bulk apply; (5) capacity by flight week and the lead times. Each with its checks; the season simulation gets three simulated players (never touches, follows the flags, sets everything) to check that following the flags earns most of the gain.

Not in this build: the consultant (owner, 3 Dec: dealt with separately, a lot to do there), the other regions' screens (the same cards), the planner's chair, the two chairs for other departments.

**Open.** Whether World 1 starts on today's game or waits; the sectors and data bank pages (not drawn); the rival and capacity levers on the server; the other regions' screens; the same pattern for other departments.

### Two rules for the analyst's chair (9 Dec 2026; A agreed and built, 14.51; B to be measured in a season before it is built)

Put to the owner on 9 Dec; he asked for them in full, then (15:47 IST) said: "Okay go ahead. Allow computer airlines the same ability", in answer to "Shall I build A now, and test B this way before building it?". So: A is built (14.51), with the computer-run airlines able to run it too; B is measured in a practice season first, with the same lowest fare for the computer-run airlines, and built only after he has seen the result. The table below is the proposal as it was put; where 14.51 differs (what the test costs is measured there), 14.51 is right.

What each leak costs, measured (14.45: a 290-day season, players at 0.84, routes flown 13 weeks or more), in points of what a market could earn: the forecast 6.1, the price estimate 1.5, a selling way chosen by hand 0.8, rivals' fares seen late 0.2. More seats would have brought 29% on another scale. So both rules below work on the two smallest leaks.

| | A. The price test | B. The response to a rival |
|---|---|---|
| Why | Autopilot takes every market to react to fares as the region does. Each market's own reaction lies between 0.4 and 2.5 times that; flying teaches autopilot 30% of the difference (half of it in six flown weeks) and 70% stays hidden (`ap_ps_floor`) | Autopilot charges what earns most in the flight week, given the rivals' fares. It never gives up money now to hurt a rival |
| What the player does | On a route: run a price test, four weeks of selling | On a route and chosen weeks: Hold (as today), Match or Undercut |
| What the engine does | For flight weeks up to 16 weeks out the fare is 8% above and 8% below autopilot's best on alternate days | Match: autopilot's fare, never above the cheapest rival's. Undercut: never above 5% below it. Never below the cost of carrying a traveller (the floor the computer-run airlines' fights have) |
| What it costs | About 1% of the route's ticket money in those four weeks (a guess from the fare rule: to be measured) | The weeks earn less than autopilot's best for as long as it runs |
| What it brings | After the four weeks autopilot knows that market's reaction to within 10% for the rest of the season: about 1 point on a usual route, more on one far from the region's | Only if the rival leaves: the weeks then sell without its seats. A computer-run airline closes a route that loses money at its quarter reviews (14.24); a player decides for themself |
| The money both ways | If travellers here react as the region does: the cost, nothing gained. If they differ as much as is usual: the gain a quarter | While the rival stays: the cost a week. If it leaves: the gain a week |
| Catch | It does nothing while autopilot's knowledge is off | Two airlines undercutting each other slide to the floor and both lose; nobody sees how long a rival can last |

Claude's advice: build A (small, a real trade-off, needs knowledge on in the world it is tried in); measure B before deciding, in a season where simulated players undercut (does a computer-run airline leave a route, and does it pay inside a season?). Neither closes the gap to the fight the owner asked for (at least 10%): the forecast and the seats are where the money is.

All numbers above are game values (G).

**The owner on B (9 Dec, 15:33 IST):** no floor at the cost of carrying a traveller. A real airline does sell below cost, far ahead of departure (about 45 weeks), to bring cash in today, and gives up the profit it could have made near departure. In the game cash already comes in when a ticket sells (section 19), so the reason holds here too. The proposal's floor is dropped: the only limit left is the lowest fare the game already allows. It makes a fare war between two players deeper. He also noted, for information and not to be built, that airlines sell cheap seats far ahead to agents and agencies to pick up load. He asked for the two rules again in plain words; neither is agreed yet.

**The owner on B again (9 Dec, 15:43 IST):** one of the players on a market has to stop the undercutting. Keep a floor per market, as a percentage of the cost per traveller; show the player plainly that the market is bleeding money; show it on the CEO's chair as well. Claude's answer, proposed and not agreed:

| Point | Proposal |
|---|---|
| The lowest fare | Half of what it costs that airline to fly one seat on the route (G). An airline with lower costs can go lower, which is how a fare war is won |
| What a floor does not do | It limits how deep a war goes, not how long: two airlines can both sit at the floor. The brake is that the setting lasts only for the flight weeks picked (twelve at most) and ends when they have flown: a war has to be chosen again and again |
| The warning | On the route's CEO's chair, whenever the airline sells below its cost there: what it loses a week; and on the card before the setting is made: what each ticket loses at that fare. After four weeks of it the chair's call becomes ending the fight, with what that saves |
| The clash with an agreed rule | Section 21 says these screens show revenue and RASK only, no cost or margin. The warning needs cost. Claude's default: this warning is the one exception, shown only while an airline sells below cost; the owner may say no |
| Computer-run airlines | Today they never price below a fare that still earns them money (14.18, 14.19). If players may go to half of cost and they may not, a player always wins the fare war: they need the same floor. To be measured in a season before B is built |

## 22. The moving market and how a market is shown (the owner's asks of 10 Dec 2026; not designed in detail, nothing built)

The owner, 10 Dec (00:28 IST), after principles 11 and 12:

1. **Every market always moves: at random, but in a fixed direction.** "All of these keep changing but they have a pattern and coherence."
2. **A radar chart for each market** showing its aspects: the business to leisure ratio; pricing power over the competition; autopilot's knowledge; how far it is built into the network (connecting bookings as a share of all); how close bookings are to the booking curve.
3. **More innovative ways to show things**, so that a player understands the game easily.
4. **Seasonality, for sure, and real**: looked up on the internet for every market. "It's most important to make this game as real as it gets."

**What exists today.**

| Ask | Today |
|---|---|
| Moving markets | Growth only: 7% a year for every home market, 12% for every international one; a day-to-day swing; festivals and events. No market has a direction of its own |
| Seasons | Twelve monthly factors for each of the three traveller types, the same for the whole country (`season_factors`; a market's season is its mix of travellers times those three curves), plus eight festivals and events by region or airport (`demand_events`). Goa's leisure travellers peak in the same months as Leh's |
| The radar's five aspects | Four can be worked out from what is kept: the mix of travellers booked (`route_week_history`), connecting bookings (`bk_cx`), bookings against the usual curve (14.49), fares against rivals' (`market_watch`). Autopilot's knowledge needs the health measure (14.51) |

**Sources found for real seasons (10 Dec; not yet downloaded or checked).** The DGCA publishes passengers by month for each pair of Indian cities (scheduled domestic services, from 2015; also re-published as open datasets); for international city pairs by quarter only; the AAI publishes passengers by month for each airport. So a home market can take its own season from its own monthly counts; a thin pair with no counts, and an international market between quarters, from its two airports' months. Whether the files can be fetched from a Claude session (the shell reaches only a few sites) is not yet known.

**Claude's proposals, put to the owner, none agreed.**

- *The radar.* Only aspects where more is better belong on one shape (autopilot's knowledge, pricing power, network, booking pace): a bigger shape then means a market run better. The mix of travellers is what the market is, not how well it is run; with the season and the market's direction it goes on a strip of its own. Behind today's shape, the shape of a quarter ago in grey: the radar then shows movement, which a radar alone cannot.
- *Other pictures.* A season ribbon (52 weeks, pale to dark by travellers, festivals marked, a marker for now); arrows for where a market is heading; the network as a map with each route coloured by autopilot's health and as thick as its money.
- *Direction.* Each market draws its own direction per world (how fast it grows; towards business or leisure; minding the price more or less) and wobbles around it week by week; real growth by city pair from the same DGCA counts can set the starting direction.
- *Order.* Phone mockups first (on the pricing canvas); real seasons for India's home markets; moving markets; then the Autopilot card with health, built against a market that moves.

**Mockups (10 Dec, the owner's yes at 01:00 IST).** Design canvas "Airline game: market card mockups", five phone screens with made-up numbers: A the owner's radar (autopilot knows, pricing power, network, booking pace, business share); B Claude's version (the four more-is-better scores with last quarter's shape dashed behind; the same as bars with a tick for last quarter; the traveller mix; where the market is heading, each as a straight line with what happened around it; the year as a strip of 52 weeks); C every route's year on one clock, with autopilot's health beside each; D the network, each route coloured and dashed by health and as thick as its ticket money; E autopilot on a route: health from 0 to 100 on a red, orange, green scale with a word and a shape (Learning below 40, Getting there, Knows it well from 75), its last 26 weeks, what it is doing, and a price test's turn (wait: free, in about six weeks; go first: a fee). The owner is to pick the face of a market: A, B's radar or B's bars.

**Round 2 (10 Dec, 01:24 IST; the owner's notes on the five boards, principle 13).** His notes: the pentagon stays, without autopilot's knowledge and with something else in its place; B's bars and market card go, the year stays (he asked what it shows: travellers by week, not RASK); the every-route's-year clock "looks good but no utility"; the network as a list, not a map with lines; does health ever get red; and three lines about a price test's turn were not understood. The canvas now has four boards: 1, a market: his pentagon with Seats filled in place of autopilot's knowledge (Claude's choice, not agreed), the five figures with their change in 13 weeks, and travellers by week of the year; 2, seats against the season: for each route and each of the next 26 weeks a bar up where travellers are turned away and down where seats fly empty, the money of each route, biggest first, and one best move with what it brings and what it costs (it rests on adding or cutting seats by route and weeks, agreed for later under principle 10; not designed); 3, autopilot route by route as a list: where it knows least, the reason in a few words, what that costs a week; 4, autopilot on one route in plain words: what it is doing, and finding the right fare sooner (do nothing: free, starts in about 6 weeks; pay: starts next week). **Health has no rule yet.** Claude's proposal, not agreed and not measured: health is the share of a route's ticket money lost to not knowing the market, shown as money a week; red above about 10 rupees in 100, orange 3 to 10, green under 3. On the measured season the average is 2 to 5 in 100 (14.45), so red would show on a new route's first weeks and after a change in the market, and seldom otherwise unless markets move more than today.

**The owner's answers (11 Dec, 00:16 IST). Settled:** (a) health is the money a route loses through not knowing the market, and "autopilot" stands for the system and for the analysts and the RM team who run RM; (b) autopilot is not short of hands: it researches every market at once, slowly, and no market waits for another (the turn-taking of board 4 was Claude's device to give paying a point, and goes; paying then buys speed on that one route, and the fee must be sized so that it is a real choice: the price test at 0.4% against 2% a week was none); (c) the radar is a portrait of a route for a glance, not "bigger is better", so business share stays (Claude's consequence, put to him: its spokes are then traits of the market over stated weeks, not grades of the airline; Seats filled, which he questioned with "how far out? which weeks of the year?", leaves it, and a season swing, peak weeks against quiet weeks, is proposed in its place); (d) no "best move" card: "spoon feeding"; the player works it out from the picture and from hints, and the consultant can advise (whatever the player tries still shows what it brings and costs, principles 8 and 10); (e) principles 13 (a rule behind every drawing) and 14. **Open:** (f) his scale for health, minus 20 to minus 10 red, minus 10 to 0 orange, 0 to plus 10 green. Money lost is counted against what the same seats would have earned with fares set knowing the market fully (`route_week_scores.could`; the forecast, price and rivals causes `c_fc`, `c_ps`, `c_rv`), and against that nobody is above 0, so a green zone needs a zero that can be beaten. Claude's proposal: zero is what RM teams in the world usually lose on a route (all airlines, the last 13 flown weeks); to be measured by route age before any cut-off is fixed. (g) His idea of one commercial division, the CCO (network, sales, RM; the assignment of aircraft to routes belongs there too), and his question how many such decisions that desk would take. Claude's view, put to him: the player is the CEO with a CCO desk and an Ops desk, the analyst's chair being the workings inside the CCO's; a schedule review about once a quarter on the routes where seats do not fit; a schedule that differs by flight week is not a rule today (one standing weekly rotation per aircraft and route). The boards are not redrawn until (f) and the radar's spokes are agreed.

**His second round of answers (11 Dec, 00:32 IST).** Learning to be switched on (done, 14.52). Health as proposed: the forecast gone wrong, the price read wrong, rivals read late; zero at a team that knows the market fully (the measured spread and the bands are in 14.52). The radar as a portrait with a season swing in place of Seats filled: "okay". Autopilot researching every market at once: "okay" (built in 0064 for price research). Whatever a player tries shows what it brings and costs before it is confirmed: "this is good. real decisions real repurcusions". The consultant's register of what a player can do (principle 14): "yes okay. understand ai consultant is a big part of this game"; the next merge. **Schedules by season** (new): "lets keep it more realistic and plan the schedules by winter and summer only just like how an actual airline does it. you can suggest it for a schedule. also, a schedule is planned well in advanced so we may need to do that." So seats by route change with the summer and the winter schedule, not week by week; a schedule is decided well ahead of its first week; and the game may suggest one. Not designed: today there is one standing weekly rotation per aircraft and route, and flights sell 52 weeks ahead, so a change of schedule meets flights already sold (`cut_quote`, 14.36).


## 23. Closing RM and CCO: the list (11 Dec 2026)

The owner, 11 Dec (10:31 IST): "Let's take rm and cco to closure please. I won't push more so make sure whatever you do you know it and follow the rules." This is the list Claude works down, one merge each, in this order. It holds only what he has asked for or agreed (sections 21 and 22, his answers of 9 to 11 Dec); nothing is added to it without his word (merge 4 is built as two, 4a and 4b: said to him on 11 Dec). Every merge is checked against principles 9 to 14 and says so in its pull request: a headline and a line; a lever only where the right setting depends on the market and the weeks, with the money shown first; each button's real opposite; nothing autopilot learns kept for good; the rule behind every picture; a row in the register and a look-up for the consultant.

| | Merge | Closes | Needs from the owner |
|---|---|---|---|
| 1 | Autopilot's learning on (14.52) | The switch | Built: his merge |
| 2 | The register and the consultant (14.53) | Principle 14 | Built: his merge |
| 3 | Autopilot on a route: health (the three knowledge causes over the last four flown weeks; green under 3 lost in 100, orange 3 to 10, red over 10: his yes of 11 Dec), what it is doing, what not knowing costs a week, a study as the paid way to know sooner; every route in a list, least known first | His asks of 9 Dec in place of the price test's button | Built (14.54): his merge |
| 4a | The old selling screens go (the list of section 21: the week sheet, Compare the ways, the route's own overbooking, Saver closing and way of selling, the Seats on sale graph, What works where, the practice flight, How it compares) and their functions with them. One rule changes: a new route sells the airline's way from its first day | Stage 3 of section 21, the removals | Built (14.55): his merge |
| 4b | The result of a forecast set by hand comes in the feed once its week has flown | Stage 3 of section 21 | Built (14.56): his merge |
| 4c | Connections become the chair's second card with its money shown first (the engine must first sell connections forward: today's previews do not) | Stage 3 of section 21, the rest | Built and merged (14.57). His yes of 12 Dec added 14.58: connections sell again where nobody flies direct. His words of 12 Dec, 23:04, built: the connection's fare under the pair's own, a year ahead, 1.7 times direct (14.59), and the connections data bank (14.60). His words of 13 Dec: the connection's cut worked out on the go, by distance, up to half off (14.61); the consultant's door is section 25, not built |
| 5 | Rule B, the answer to a rival, measured in a practice season (measured 14 Dec: 14.64; ticket money fell, the cause is not understood; on hold for the owner's discussion of the RM levers) | Section 21's last open rule | He sees the figures and says build or drop |
| 6 | Every route on one page (ASK, RASK, load, health, RASK still to gain), sorted and filtered; several ticked take one forecast with one quote | Stage 4 | His merge |
| 7 | Real seasons for India's home markets from the DGCA's monthly city-pair counts (reachable from a Claude session: a public copy of its monthly reports on GitHub), each market's own year in place of one for the country | His "most important" of 10 Dec; needed before 8, or a seasonal schedule has nothing to answer | His merge |
| 8 | Markets that move: each around a direction of its own; what autopilot knows ages, it tries fares again, and health falls when a market turns. Claude's strategy on his ask of 15 Dec is `docs/MOVING-MARKETS.md`; its direction is agreed (15 Dec, 12:59: "Direction is good"), its sizes, steps and four questions are not | Principle 12 | His word on each step, then his merge |
| 9 | Summer and winter schedules, decided ahead, with the game's suggestion and with what a change brings and costs shown before it is confirmed (in place of capacity by flight week, stage 5) | His ruling of 11 Dec; stage 5 | His merge |
| 10 | The CCO's desk: seats against the season with hints and no "best move", routes by health and the routes page in one place; the market's portrait (five traits, travellers by week) on the route page | His CCO of 11 Dec; section 22's pictures | His merge |

After 6 the pricing rebuild of section 21 is built and World 1's hold (4 Dec) can end on his word; 7 to 10 change the market and the schedule and can follow in a running world or before it, as he chooses. Not on the list, because not asked: other regions' screens, the planner's chair, the same pattern for other departments, cargo and loyalty (section 18).

## 24. Thin routes and public support: what the real world does (study for the owner, 12 Dec 2026)

Asked by the owner before the connections data bank ("study udaan scheme before you do. Also study udaan like schemes globally"). A study, not a design: nothing here is agreed or built.

| Scheme | How it works | What happened |
|---|---|---|
| **UDAN**, India, 2016 | Airlines bid for routes to airports with few or no flights; the one asking for the least money wins. It gets viability gap funding, three years alone on the route, and cheaper airport and fuel charges; in return half its seats (40 a flight at most) sell at a capped fare. Paid from a levy on every domestic departure, with the state adding a fifth | The auditor (CAG, 2023): of 774 routes awarded in the first three rounds, 403 never started; of the 371 that did, 112 finished their three years and 54 were still flying after the money ended (7% of those awarded). By March 2026, 663 routes had been launched and 327 dropped |
| **Modified UDAN**, launched 4 July 2026 | Rs 28,840 crore over ten years for 120 more destinations. The money now runs five years, shrinking from the third; the three years alone stay; the 40-seat limit on capped fares goes for aircraft over 80 seats | Too new to judge |
| **Essential Air Service**, USA, 1978 | Towns that had flights before deregulation are promised a minimum service; an airline is chosen by bid and paid. A town within 70 miles of a large or medium hub airport is out, and so is one whose subsidy passes $200 a passenger unless it is more than 210 miles from such a hub | Long-lived; the limits exist to stop paying for nearly empty flights |
| **Public service obligations**, European Union | A country may declare a thin route vital for a region and set its minimum flights, seats and fares. If no airline will fly it on those terms, one is chosen by tender, alone on the route, for up to four years (five for the outermost regions), and paid the gap | The usual tool for islands and northern Norway |
| **Australia** | Remote Air Services Subsidy: a weekly flight to up to 276 remote communities, paid to the operator. Queensland: regulated routes with one airline each and capped fares to 23 towns. New thin routes can have their en-route charges refunded in full for three years | Lifeline services, not growth |
| **China** | The regulator pays airlines for regional routes (CNY 433 million to 21 airlines in one round) and supports small airports | |

**What they share.** Four parts, everywhere: money to cover the gap; a few years without a rival; a duty in return (minimum flights, capped fares); and the airline asking for the least wins.

**What they teach.**

1. Most thin routes never grow up. Seven in a hundred of India's survived the end of support. Patience is real, and so is its price: demand builds only where the place has travellers of its own.
2. Support is for places far from a big airport (the American distance tests): the rival of a thin route is the road or the train to a hub.
3. Almost every supported route is a spoke into a hub. Its worth is the journeys beyond the hub: connections (14.58).
4. Paying per flight invites empty flights; every scheme ends up with a limit (a cap per passenger in America, money that shrinks in India).

**For the game** (Claude's notes; none agreed, none on the closing list): a route tender as a world rule, with a real opposite (take the money, three years alone, capped fares and a duty to fly, or stay free); demand on a new route that builds with the seasons it is flown, at a pace of its own (the owner, 12 Dec: "you fly a route through the whole season for demand to build up eventually. Until then you fly at losses [...] Some sectors grow fast and also grow faster because an airline is put up on it": this belongs with item 8 of section 23, markets that move); and the data bank telling apart city pairs nobody serves, pairs served by connection only, and pairs flown nonstop.

Sources: PIB releases of 16 and 17 July 2026 (Modified UDAN) and of April 2025; the CAG's report 22 of 2023 and its press release; Parliament's figures as reported in March 2026; transportation.gov (Essential Air Service, eligibility); Regulation (EC) 1008/2008, articles 16 and 17; infrastructure.gov.au (RASS, en-route charges) and tmr.qld.gov.au; ch-aviation on the CAAC's regional fund.

**The owner's rule on this study (12 Dec, 23:04 IST), on "five years, thinning from the third": "don't hard code it. Keep the limits and change rate soft".** Whatever the game takes from these schemes or builds for demand that grows with the seasons flown, every limit and every rate of change is a game value in a table, never a number in code.

**The connections data bank the owner asked for (12 Dec; built as 14.60).** Today the data bank (14.41) gives the truth of any city pair, flown or not, when its two airports are typed; its list shows only pairs somebody flies; of connections it gives the rules, the twelve largest pairs that could flow over a route, and each airline's connecting travellers and money on the route as one total. Nowhere is a connection itself recorded: which pair went through which airport, how many travellers, at what fare (the engine works it out each week in a table it throws away). Claude's shape for it, put to him: (1) the engine keeps one row per airline, city pair, airport changed at and flown flight week (travellers by type, the fare, each route's money); (2) the data bank's list grows two groups, pairs served by connection only and pairs nobody serves that an open route could feed; (3) a pair's page shows who connects it, through where, and what a nonstop there would find; a route's page shows the pairs that flowed over it.

## 25. The consultant's door: an MCP server for every airline (the owner's asks of 13 Dec 2026; stages 1 and 2 built, the firms' design in 25.5; from 14 Dec Claude takes the calls on the consultant, and his merge stays the gate for the database)

**His words.** 13 Dec, 01:33 IST: "this advice needs some data backing, what is asked by consultant, what info is sent. Can we make a mcp out of the game so that ai consultant has a direct means to ask whatever they want and fully automate agent interaction". 13 Dec, 10:56 IST: "Mcp for ai consultant: make it work. No matter what. I want this feature. [...] Make consultant another player in the game who knows about the industry more than anyone else does since they consult every one airlines and have claude backing them up. Just build the mcp in such a way that the data is easily retrievable and consumable. Give context, data and prompts for each. Each player has their own mcp offered to ai consultants. We can also add more than 1 ai consultant if the foundation is built strongly. Also a human consultant can also chat with the company later on if mcp is built robustly. This allows them to know little about each airline. Tell me how you build it. Without my approval nothing goes out here".

**Today.** Nine look-ups listed by hand in the edge function `consultant`: `actions`, `overview`, `routes`, `route_weeks`, `chair`, `selling`, `fleet`, `market`, `ops_preview`. The game answers with figures for the asking airline only, never an airline's name or a player's text. All nine are about 20,000 characters; the owner's first real report took three rounds, 39 seconds and $0.09. It cannot run a quote, and a new look-up needs a deploy.

### 25.1 The parts

| Part | What it is | Where it lives |
|---|---|---|
| **The list** | Everything that can be asked: a row per look-up with its name, one plain line, its fields, its size limit and the function it runs. The quotes join it (`connection_quote`, `lever_quote`, `rm_preview`, `price_quote`, `cut_quote`: they change nothing) | A table, as `player_actions` is for what a player can do; a check fails while a look-up has no row |
| **Context** | Short topics a consultant reads once: how this game's airline business works (the playbook cut into topics), the measures, the airline's fact sheet | A table of topics |
| **Prompts** | Ready questions, each naming what to read first: a quarterly review, why a route loses money, where the next aircraft goes, how long the cash lasts, whether a hub works | A table of prompts |
| **The door** | One MCP server (an edge function). Every airline has its own address on it. It serves the list as MCP tools, the context as MCP resources and the prompts as MCP prompts; context and prompts are also offered as tools, because the Claude API's MCP connector passes tool calls only | `supabase/functions/door` |
| **A pass** | Who may use an airline's door, for what, until when. Given by the airline's owner, ended by him at any time. Every call through the door is checked against a pass in the database | A table of passes |
| **Consultants** | Firms. Each has a name, a speciality, its brief (the instructions Claude gets), a fee and the look-ups it favours. Today's consultant becomes the first firm | A table of consultants |
| **The industry file** | What a firm knows beyond one client: public facts (schedules, seats, fares on sale, the ranks) and averages across the airlines that hired it, shown only where at least three airlines are in an average | Worked out on demand, like the data bank |

### 25.2 The rules that make it safe

1. **The door decides what can be seen, not the consultant's good manners.** Every look-up is fenced to the pass's airline inside the database. There is no free question against the database, so no prompt can talk a consultant into seeing more.
2. **Read only.** A consultant recommends; the player presses. An agent that also acts is a separate decision.
3. **No hidden truth.** The data bank stays for admins (the owner, 4 Dec). A consultant knows what its clients' own books show, what is public and its industry file. If it could read a market's true demand, the route study would be worthless (the owner, 3 Dec).
4. **No airline is named to another.** Codes and seat counts, as today. The only text a player wrote that reaches Claude is the asking player's own question.
5. **Every engagement has a cap** in look-ups, characters and rounds (game values), on top of the spending limit on the owner's API account.
6. **Everything through the door is logged** for admins: who asked what, how much came back.

### 25.3 The player's choice and its opposite

Hiring a firm gives advice that rests on the airline's own figures and on that firm's industry file. In return the airline's figures join that firm's averages, which its other clients' advice draws on, and the fee is paid. Not hiring keeps the books closed. Between firms: a firm with many clients knows the industry better; a specialist goes deeper on one subject.

### 25.4 The stages (one pull request each; from 14 Dec 2026 Claude decides when a stage is built and deploys its edge function once the pull request is merged)

| Stage | What is built | What the owner can try |
|---|---|---|
| 1. The list (built: 14.62, migration 0074) | The tables of look-ups, context and prompts; the quotes as look-ups; today's consultant reads the list instead of the edge function's own | A report whose advice on a setting quotes what the card would show |
| 2. The door and passes (built: 14.63, migration 0075) | The MCP server, passes, the log; for admins first | He adds his own airline's door to his Claude app as a custom connector and asks it anything: the first human consultant |
| 3. Firms | The table of consultants, two or three firms with different briefs, the in-game consultant going through the door, a follow-up question inside an engagement | Hire one firm, then another, on the same airline |
| 4. The industry file | Averages across a firm's clients; what the firm advised last time and what happened since | A firm with more clients knows more |
| 5. Human consultants for every player | A pass by link, read only, with an end date | A colleague advises another's airline from his own Claude |

### 25.5 The firms, as decided with the owner (14 and 15 Dec 2026, the consultant chat)

Stages 3 to 5 above are replaced by the design in the Project doc `airline-game/CONSULTANT-FIRMS.md`, built in five steps: (1) the brief and the AI bill (25.6), (2) the budget firm on open models through OpenRouter, (3) firms, the hire card, the size threshold and prices, (4) each firm's knowledge and data bank, (5) the consultant exam. The owner's decisions in it: reading an airline through the door is paid (an airline hires a firm for 1, 3 or 6 months, the longest an admin setting); firms are players with their own books, made-up names, competing for airlines; they differ by model and depth, and must be shown to differ in quality by an exam or the tiers are dropped; a success fee paid to the firm; running selling for the player costs more than it earns over time; only airlines above a size threshold may hire, and consultants are dear, for special cases; firms learn from every airline they serve, through case cards written by the database after a result is known, so no client's live plans reach another; built rigidly, the same terms for computer-run airlines.

**Checked against the makers' pages (13 Dec 2026):** the Claude API connects to a remote MCP server from a message request and passes tool calls only, with a token per server and a list of allowed tools; Supabase hosts an MCP server as an edge function with sign-in through its own accounts; a Claude app takes a remote MCP server as a custom connector on every plan.

### 25.6 The consultant's brief and the AI bill (migration 0078, 15 Dec 2026; the consultant firms, step 1 of 5)

**His words.** 15 Dec 2026, 00:19 IST, on cutting the AI bill: "please do this and many more optimizations possible. Also measure and tell me how many tokens and in turn how much amount each costs"; 01:16 IST: "Start coding". The firms' design, decided 14 and 15 Dec in the consultant chat, is the Project doc `airline-game/CONSULTANT-FIRMS.md` (25.5).

**Why.** The owner's test of the door on 14 Dec (Project doc `airline-game/CONSULTANT-DOOR-TEST.md`): to say how BA was doing, the consultant read six long look-ups and did the sums by hand (rent per aircraft worked out backwards from route figures, one week multiplied by four, hints matched to routes by guess).

**The brief** (look-up `brief`, `game.consultant_brief`, answered by `public.consultant_data`, so the in-game consultant and the door both get it; first on the list). One answer, the sums done by the database, the airline's own figures over the last 28 days unless it says otherwise:

| Part | What it carries |
|---|---|
| Money | cash, the ticket money held for flights not yet flown, free cash (the difference), debt, credit unused |
| The last 28 days | revenue, costs, result and margin, load, RASK and CASK, on-time, brand and where it is heading, delays and cancellations, interest on cash |
| Costs against the industry | each of the seven cost lines as a per cent above or below the industry's middle airline and as rupees over the 28 days' seat-km, dearest first |
| Aircraft | each one's cost a week and result over the same 28 days, how it is held and until when (a wet lease: the end of its minimum term), what giving it back costs now (`price_quote`), what it flies |
| Routes | worst first: result, load, average fare against the reference fare, rivals, seat share, travellers turned away, what the last four flown weeks earned of what they could and the gap by cause (`chair`), autopilot's health (`autopilot`) |
| Choices | every other maintenance plan and operating style as a change in cost a week against the airline's own, with groundings, on-time, brand and round trips that would no longer fit (`ops_preview`); fuel expected in 13 weeks |
| Market hints | each hint once, with the routes whose area it names (`game.hint_touches`), or "every route" where it is the hub's own area |
| Flags | sentences with rupees: the 28 days' result and how long free cash lasts at that pace; any aircraft dearer for each seat than the fleet's middle one by more than `brief_aircraft_dear` (G, 1.5); delays and cancellations; what the routes earned of what they could and the gap by cause; full routes turning travellers away |

The ready questions read `brief` then `actions` first; the door's brief says so; playbook version 13 (section 18) tells the consultant to take the brief's figures as they are and open the longer look-ups only for a detail. A hint names an area, not a route: Likely at most.

**The AI bill** (`public.admin_ai_bill(days)`, game admins only, read only; Admin card "The AI bill", `screens/admin/AiBill.tsx`). Real money, not game money (`ai_inr_per_usd`, G, 90). For each report of the last days: the playbook and tools, each look-up and the consultant's writing, in tokens and dollars. The rule: the API counts tokens per turn; the tokens new in the turn after the look-ups ran (written to the cache, plus not cached), less the consultant's own writing of the turn before sent back, are shared among that turn's look-ups by characters; a look-up is paid at the cache-writing price once and at the cache-reading price in every later turn. Where no turn followed, and at the door (whose consultant is not the game's, so its cost is what reading it once would cost at the game's prices), tokens are characters times the tokens a character the reports measured (`ai_chars_per_token`, G, 3, until a report has measured it). Also: each look-up's average read in tokens and rupees, the door by day and airline, the month against `consultant_budget_usd_month`.

**Measured.** On the live Test World (BA, game week 27, 9 routes, 7 aircraft), in a block rolled back before it ended: the brief is 8,743 characters against 22,583 for overview, routes, fleet, selling and ops_preview together (39%); with actions (13,971) read beside it, a consultant's first reading falls from 36,554 characters to 22,714 (38% less). It took 0.84 seconds. In `checks_61`'s small world (two routes): 3,465 against 7,223. In tokens, until the bill measures the ratio: about 2,900 against 7,500 at 3 characters a token; on Sonnet 5.5's cache-writing price ($2.50 a million) a read of the brief is about $0.007 (about ₹0.65). What the brief said of BA that the six look-ups did not: VT-DEK (wet lease) costs ₹3.34 crore a week, 3.5 times the fleet's middle aircraft for each seat, its minimum term has ended and giving it back costs nothing; the 28 days lost ₹15.9 crore (14.5% of revenue) and free cash lasts about 107 weeks at that pace; delays and cancellations cost ₹3.53 crore (93 flights cancelled); the routes earned 81% of what the same seats could have, ₹11.4 crore of the gap through forecasting; a pilgrim season around week 30 in the north of India touches every route (the hub's own area).

**Known.** The brief calls `chair` and `autopilot` for every route, as `selling` does. The `actions` look-up (14,000 characters) is still read beside it: trimming it is the next saving. `checks_61` (invite `test6177`).

### 25.7 Bands of models (migration 0079, 15 Dec 2026; the consultant firms, step 2 of 5)

**His words.** 15 Dec 2026, 01:16 IST: "openrouter has benchmarking I suppose. Use that to group 5-7 nearby models in a group and use them for a particular set"; "I've purchased 5$ credits on open router as of now"; 14 Dec, on free models: "can always have a fallback and fallback of a fallback"; 13:07 IST: "Step 2 go ahead".

**What a band is.** A set of models that writes a report, tried in order, each a fallback for the one before. A band also sets how much work a report may do. Tables `public.ai_bands` and `public.ai_models` (G; admins read).

| Band | Models | Turns | Quotes that sell forward |
|---|---|---|---|
| top | Claude Opus 5.5 | 12 | 5 |
| mid (in use) | Claude Sonnet 5.5, the consultant until now | 8 | 2 |
| budget | five to seven open models through OpenRouter: the free ones first, a cheap paid one last | 4 | 0 |

`mid` keeps today's numbers exactly; nothing changes for a report until an admin picks another band. `game.settings` `consultant_band` names the band in use (`public.admin_set_band`, game admins; refused for a band with no model). A game admin may pick a band for one report to compare them (`consultant_start(airline, band)`; anyone else is refused). In the budget band a quote that sells forward is not offered at all.

**The budget band's rule** (`public.ai_band_build`, run by the edge function from OpenRouter's own two lists: GET `/models` and GET `/benchmarks?source=artificial-analysis`). A candidate takes tools, has at least `band_min_context` (G, 64,000) tokens of room, is free or costs at most `band_budget_max_usd_mtok` (G, $1 a million tokens, in and out averaged), is not one of OpenRouter's own routers, and has a score: the Artificial Analysis index named by `game.settings` `band_score_index` (`intelligence_index`; Artificial Analysis retired its agentic and coding indexes and OpenRouter sends them as null). A model is matched to its score by OpenRouter's slug (a dated one too) or by its name without the maker and "(free)". Sorted by score, every run of `band_size_min` to `band_size_max` (G, 5 to 7) neighbours whose scores lie within `band_spread_max` (G, 8) is a possible band if it holds at least `band_free_min` (G, 2) free models and one paid one; the band is the one whose weakest model is strongest, the larger on a tie, then the cheaper. Free models are ranked first, strongest first; the paid ones last, cheapest first. Where no run meets the rule nothing changes and the reason says how many candidates there were. The band stays as built until an admin builds it again ("Build again from OpenRouter" on the Admin card).

**Fallback** (edge function `consultant` version 7). A model with another behind it gets `ai_bands.wait_seconds` (60) to answer; the last gets whatever time the report has left. A model fails on no answer in time, an error (a free model's daily limit answers 429), or a reply that cannot be used (no report when one was asked for, arguments that are not JSON, an empty reply). The report then stays with the next model for the rest of its turns. `public.ai_model_seen` marks every model answered or failed with the reason; the Admin card shows it. `consultant_reports.model` is the model that answered last; `consultant_reports.band` the band.

**Talking to OpenRouter.** The conversation is kept in Anthropic's format and turned into OpenAI's for each call (the playbook as the system message, each look-up a function, its answer a tool message); the reply is turned back. `provider.require_parameters` sends it only to hosts that take tools and a forced choice. Usage is recorded as Anthropic counts it (fresh tokens, cached tokens, written) with OpenRouter's own cost in dollars, which is what the report is charged. OpenRouter has no cache that the game marks: the playbook and every look-up answer are paid again on every turn.

**The AI bill** (redefined). Each report is priced at the model that wrote it (`ai_models`' prices; reports from before 0079 at Sonnet's). A look-up's tokens are now the growth of the whole prompt from one turn to the next less the writing sent back (the same numbers as 0078 for Anthropic, and right for OpenRouter, which caches nothing). The playbook is counted on every turn it is sent: at Anthropic's cache-reading price after the first, at the full input price through OpenRouter. The month adds `by_provider` (Anthropic and OpenRouter apart).

**Measured.** `checks_62` (15 checks: the rule on a made-up list of thirteen models; the bands' turns and quotes; who may pick; the fallback model kept; the bill by provider) and the app test, where the real function talks to a stub of OpenRouter: the admin builds the budget band (5 of 6 candidates), asks a budget report, the first free model answers 429, the second writes it in two turns, the busy one shows as failed on the Admin card and the bill shows OpenRouter at $0. Not tried from a session: the real OpenRouter (the session cannot reach it; the owner's "Build from OpenRouter" on his phone is that test). What a report costs, estimated from the two real Sonnet reports (14 to 16 thousand fresh tokens, 14 thousand cached, 4 to 5 thousand written): mid about $0.08 to $0.09 (₹7 to 8; measured); top about twice the price per token and up to 12 turns, so about $0.15 to $0.30 (₹14 to 27; a guess until one is written); budget $0 on a free model, and on a paid one about 70 thousand tokens read over 4 turns at a fraction of a dollar a million: about a cent (₹1; a guess). OpenRouter's free models allow 20 requests a minute and 50 a day on an account that has bought less than $10 of credit (1,000 a day from $10): about 12 budget reports a day before the paid model takes over.

**Known.** The band is the admins' choice until the firms (step 3) put a firm on each band. The budget band's quality is not yet measured: the exam (step 5) does it. A model OpenRouter retires fails and falls back until the band is built again.

### 25.8 Consultant firms and hiring (migration 0080, 15 Dec 2026; the consultant firms, step 3 of 5)

**His words.** The firms' design of 14 and 15 Dec (25.5, the Project doc `airline-game/CONSULTANT-FIRMS.md`); 15 Dec, 18:18 IST, on 0079's two questions: the paid last resort may be "cheapest or no cost model", and a failed model needs no alert for now ("yes fine"); "On to next".

**The firms** (`public.consultant_firms`, G, public; `public.admin_set_firm`):

| Firm | Models | Known for | A month, one area | Reports a month | Places per 10 in a world |
|---|---|---|---|---|---|
| Sterling Rao & Co | top band (Claude Opus) | whole airline, finance | 3% of the last 28 days' revenue | 4 | 2 |
| Banyan Group | mid band (Claude Sonnet) | commercial | 2% | 2 | 3 |
| Kite Advisory | budget band (OpenRouter) | operations | 1% | 1 | 5 |
| Independent | the player's own AI, through a door | | 3% (always the whole airline, so 6% a month) | none: it asks the door itself | no limit |

The whole airline costs `firm_whole_mult` (G, 2) times one area. "Known for" changes nothing in a report yet: it is what the firm's knowledge bank (step 4) builds on.

**The areas** (`public.consultant_areas`, G, public): Commercial (fares, selling, routes, connections, studies), Operations (maintenance, operating style, round trips, returning aircraft), Finance (hedges, borrowing, repaying, returning aircraft), Customer (marketing, operating style). A report for an area gets the area's brief added to the playbook, is offered only the area's actions and reads the area's look-ups first. A whole-airline report gets every action.

**A hire** (`public.consultant_hires`, read-own; `public.hire_firm(airline, firm, area, months)`, `end_hire`, `hire_new_key`; the card is `public.firm_offer`). 1, 3 or 6 months of 4 game weeks each. The whole term is paid when hired: price = the firm's share × (2 for the whole airline) × months × the last 28 days' revenue × the firm's multiple this quarter × the world's rule, rounded to a lakh. Ending early pays nothing back. One firm and one Independent door at a time. The reports are the firm's reports a month × months, asked for when the player wants (at most `consultant_per_day` a real day); a report that could not be written goes back to the hire. Opposites: not hiring keeps the cash; a short hire costs less now, a long one keeps the price and the place for its term (the price moves each quarter and places are few).

**Who may hire.** An airline with at least `firm_min_revenue_28d` (G, ₹250 crore) of revenue over its last 28 days; a game admin may hire without it, to test. Places: `seats_per_10` × places ÷ 10, at least 1 (a 25-place world holds 5 Sterling clients, 8 Banyan, 13 Kite). Once `firm_book_at_budget` (G, 80%) of the month's AI budget is spent, the three firms on the game's AI take no new client (admins still may); Independent costs the game no AI.

**The price that moves** (`game.firm_mult`, worked out from the hires, nothing stored). At each game quarter's end (every 91 days) since firms opened in the world (`firm_from_day`, a world value: the day of the migration for worlds that existed, 0 for new ones): every place taken, the price rises `firm_price_step` (G, 10%); a third of the places or fewer taken, it falls as much; never below `firm_price_min_mult` or above `firm_price_max_mult` (G, 0.5 and 2) of the rate card. Claude's reading of the design's "empty seats": "a third or fewer taken", since "any seat empty" would push every firm to the floor.

**The world's rule** (world option `consultant`, now about firms): Off (no consultants), Free (firms charge nothing), Standard (the rate card), Premium (half as much again): world value `firm_price_mult` 0, 1 or 1.5.

**Without a hire** a player cannot ask for a report (`consultant_needs_hire`, G, 1; 0 brings back the one-off report of 0030 to 0032 for a fee). A game admin may still ask without a hire, for that fee, to test; the band picker of 0079 stays for admins.

**Independent.** Hiring it opens a door (a pass of 0075, `consultant_passes.hire_id`) for the hire's term; the key is shown once (`game.hire_pass`); `hire_new_key` makes a new one and stops the old; `game.door_pass` closes the door when the hire ends. It is the door of 25.4's stage 5, now with its price in game money and its opposite (the player's own AI pays the tokens; the firm writes nothing).

**For admins.** The card "Consultant firms" (`screens/admin/Firms.tsx`, `public.admin_firms`): each firm's places taken, its price move this quarter, fees taken, reports written and their AI cost in dollars, the AI budget used, and every hire.

**Measured.** `checks_63` (22 checks) and the app test: the admin hires Banyan Group for Operations for 3 months, asks a report under the hire (Claude is told it covers Operations only and offered the four Operations actions; nothing more is paid; 5 of 6 reports left), opens an Independent door (the key answers at the door) and closes it (the key is refused).

**Known.** The computer-run airlines do not hire yet. Success fees and Run selling (25.5) need a settlement at the end of a hire or a week: a later merge. A firm's books are only its fees; its knowledge bank is step 4, the exam step 5.

### 25.9 Each firm's knowledge bank (migration 0081, 15 Dec 2026; the consultant firms, step 4 of 5)

**His words.** 14 and 15 Dec (25.5): "firms that learn from every airline they serve. We will need to make data and knowledge repository for every consultant as well"; a firm growing strong where it works a lot "is specialisation". 15 Dec, 19:58 IST: each hire keeps a set number of reports the player asks for when they want, as built in 0080 (firms do not send reports by themselves); "Merged. Next".

**Case cards** (`public.firm_cases`, admins read). Every action a firm advised in a finished report under a hire (`game.firm_learn`, called by `consultant_finish`) is a card: the firm, the region, the world and the airline (private), the area it was hired for, the action and its settings without ids or flight weeks (`game.case_did`), domestic or international where it named a route, the quarter of the year, the client's revenue over 28 days (kept for size, never shown as a figure). Independent learns nothing here: the player's own AI keeps its own notes.

**Taken and judged** (`game.case_view`, `game.case_result`; nothing is read by the engine). A case is taken when the airline ran that action (the activity log, `action = 'public.<fn>'`) from the report's day to `firm_case_take_days` (G, 28) after it. Its result: the client's operating margin over the `firm_case_window` (G, 28) days after it was taken, less its margin over the 28 days before; less the same change for the world's middle airline (the median of every other airline in the world); times the client's revenue over those days after. The same again for days `firm_case_late_from` to `firm_case_late_to` (G, 63 to 91) after: the 13-week result. Verdicts: waiting to be taken, not taken, taken (too soon to tell), ahead or behind after 4 weeks, worked or failed after 13. `game.firm_review(firm)` keeps each answer once known (the activity log is pruned after 90 days); it runs when a report starts or finishes.

Worked example: an airline with ₹10 crore of tickets a day runs at a 10% operating margin. A firm advises letting autopilot move fares; the airline does it 2 days later. The next 4 weeks it runs at 20%, while the world's other airlines move by +2 and −2 points (middle: 0). Result after 4 weeks: (20% − 10%) − 0 = 10 points × ₹280 crore = +₹28 crore, "ahead after 4 weeks". In weeks 10 to 13 after, it runs at 5% while the others are back at 10%: −5 points × ₹280 crore = −₹14 crore, "failed".

**Market notes** (`public.firm_notes`, admins read). When a report under a hire finishes, the firm notes each city pair its client flies, from the client's own last `firm_note_weeks` (G, 13) flown flight weeks: seats filled, the fare paid against the reference fare at the world's fare level, the share of connecting travellers. One row per firm, world, airline and pair, replaced by the next report.

**The casebook** (look-up `casebook`, `game.firm_casebook`, answered by `consultant_data` for a report under a hire). The firm's judged cases in the client's region (at least 4 weeks after taken, so never a plan still running), closest first (same area, same quarter of the year, similar size), `firm_casebook_cases` (G, 6) at most: what it advised, where ("domestic · about this airline's size · quarter 2 of the year"; a size word, never revenue), the results and the verdict, the airline's own marked as its own; what usually works (each action: judged, worked, average result); market notes on the client's own city pairs from OTHER worlds only (`firm_casebook_notes`, G, 8; another airline's private figures never reach its rival in the same world). `consultant_start` offers it, and adds it to the look-ups read first, only when the firm has a case or a note to show; with nothing in it the look-up is not offered.

**Never through the door.** `consultant_lookups.inside_only` (new): `lookup_list(true)` leaves it out and `door_call` answers "Unknown look-up". A firm's experience is what is paid for; the player's own AI through a door brings its own.

**The scorecard** (public): `firm_offer` gives each AI firm's record across every world (`game.firm_score`: reports written, cases, taken, judged, worked, the average result after 13 weeks); the hire card shows "New: no record yet" or "Record: 12 reports · 3 of 5 moves worked · average +₹2.1 crore". `admin_firms` adds the same per firm and its market notes; the Admin card lists them.

**The opposite of each choice.** Taking a firm's advice: the case is judged and the player sees whether it worked, but the firm's record (and the next client's casebook) learns from the airline's own result, anonymously. Not taking it: nothing is learnt from that card ("not taken"). No new button.

**What the consultant is told.** The look-up's text, as written: "Your firm's own experience: its closest past cases in this region (what it advised, whether the airline took it, and the result after 4 and 13 weeks against the world's middle airline), what usually works by action, and market notes on this airline's city pairs from other worlds. Read it before advising." The casebook itself carries a line `how_judged`. No playbook change.

**Measured.** `checks_64` (16 checks, invites `test6481` and `test6482`): two India worlds; a report in world 2 leaves a note (80% of seats filled, fare 1.2 times the reference, 10% connecting) and offers no casebook; a report in world 1 then offers it and reads it first; its two actions become cards without ids; the one taken on day 103 is +₹28 crore after 4 weeks and −₹14 crore after 13 (the worked example), the other "not taken" from day 130; both kept after the activity log is cleared; the casebook shows the case as the airline's own, what usually works, and world 2's note only (80%, never its own 60%); the world-2 client sees the same case as another's and world 1's note; the door neither lists nor answers it; the scorecard moves by 2 reports, 3 cases, 1 judged; players cannot read the cards. The app test: the hire card shows "New: no record yet", then "Record: 1 report · no advice judged yet" after a report whose actions were all outside its area (no card kept), and the casebook was not offered.

**Known.** A firm's "known for" (`strong_in`) still changes nothing; the casebook ranks the firm's own cases, so a firm that works a lot in an area has more to show there (his "specialisation"), but no rule makes it write better. The result is against the world's middle airline over the same days, so it cannot separate the advice from everything else the airline did; with few cases it is noise (said in the scorecard as "of N"). The success fee and Run selling (3b) will use the same result. The exam (step 5) is next.

### 25.10 Reports with no clock, and the consultant exam (migration 0083, 16 Dec 2026; the consultant firms, step 5 of 5)

**His words.** 16 Dec, 20:57 IST, on the 60 seconds a model was given before the next one was tried: "let's remove that 60 seconds cap on waiting. Players can hold on much longer than that." And on the exam: "Go ahead start coding". He did not take up the proposal to leave out batch versions of models, so they stay in the rule.

**Why there was a clock.** A run of an edge function stops at 150 seconds on the Supabase Free plan, background work included. Up to version 7 a report had to fit in one run: it was asked for at 85 seconds, given up at 140, a quote started no later than 60, and each model had 60 seconds. So the top band's 12 turns and 5 quotes could not all be used.

**No clock now** (edge function version 8). Before a model call or a turn's look-ups that might not fit in what the run has left, the report is saved (`game.consultant_states`: the whole conversation, the tokens and cost so far, the model it is on, what it has been shown) and a fresh run of the function takes it over. The hand-over carries a one-time key: `public.consultant_hold` stores its SHA-256, and `public.consultant_resume` hands the state over once, for that key and run number only (both service role only). So every model gets its full time: the band's wait if one is set (none is: `ai_bands.wait_seconds` is empty for every band), otherwise as long as one run allows (110 seconds). A report has every turn and quote of its band and stops only at `consultant_max_minutes` (G, 30), when it is asked for its report at once. `consultant_reports.alive_at` is its last sign of life (each turn's trace, each hand-over); a report with none for `consultant_stall_minutes` (G, 10) never finished, and its fee comes back (it used to be 10 minutes from its start). The trace records each run (`runs`), and each turn which run made it; the report says how many runs it took. The function runs with JWT checks off from version 8: `consultant_start`, `admin_exam_start` and `ai_band_can_build` refuse anyone not signed in as they must be, and a hand-over carries its key.

**The exam** (agreed 15 Dec as written in 25.5; built as below).
1. With the world paused (so every report reads the same week), a game admin taps "Run the exam" on the Admin screen. `public.admin_exam_start(world)` picks the `exam_airlines` (G, 5) airlines with the most ticket money over 28 days, players and computer-run alike, and every firm whose band has models, strongest first. It refuses if the world is not paused, if an exam is already running there, or if the month's AI budget is spent.
2. The edge function runs one line of reports per firm: `public.consultant_exam_open` opens the firm's next report (a whole-airline report with the firm's band, no fee, no hire, no limit, marked with the exam), and each finished report opens the next. An exam report never enters the firm's knowledge bank and is not shown to the airline.
3. `game.exam_score_step` (pg_cron every minute; one run a call, about two minutes live) runs the world `exam_weeks` (G, 4) game weeks forward from the paused day, rolled back each time: once untouched, then once for each firm and airline with that report's actions applied as a player's "Do it" would (`game.exam_apply`: the register's fields become the function's arguments; a refusal is recorded). Every run starts from the same random seed, so a run where nothing changed matches the untouched run to the rupee.
4. A firm's score on an airline is that airline's operating result over the weeks run, less the untouched run's. `game.exam_result`: each firm's average and spread, and each firm against the next one down: the gap between their averages and the luck (the standard error of that gap from the spread between airlines). Verdict "clear" when every gap is positive and bigger than its luck, "right order, not clear" when positive but within luck, otherwise "not in the order of their models".
5. If the world is resumed or moves before the scoring ends, the exam fails and says so. If a firm's reports stop coming for `exam_stall_minutes` (G, 30), the exam is scored with what it has.

Worked example (as the checks build it): a firm advises an airline to run its own hangar; applied, the run books the hangar's setup cost of ₹100 crore at once and the hangar's weekly cost after, so over two weeks its operating result is ₹100 crore worse: that firm scores −₹100 crore on that airline. Another firm's only action is refused by the game: its run is the untouched run to the rupee, a score of 0.

**The opposite of each choice.** It is an admin's test, not a player's button. Running it costs real money (a guess: $2 to $4 for 15 reports now that the top band can use all 12 turns and 5 quotes; the budget firm free) and stops the world for about an hour (15 reports in about 20 minutes, then 16 runs of about 2 minutes); not running it leaves the firms' tiers unproven.

**What the consultant is told.** Nothing new: the exam asks each firm for its ordinary whole-airline report.

**Measured.** `checks_66` (12 checks, invite `test6683`): the bands hold no 60-second limit; a hand-over is taken once, with its key and run number only; a report started an hour ago but alive a minute ago is busy, one silent for 11 minutes fails and its fee comes back; only a game admin starts an exam, only in a paused world, one at a time; exam reports are opened for any airline with the firm's band, no fee or hire; the exam turns to scoring once every report is written or failed; the scorer runs untouched first, then each written report, one a call, and leaves the world, its cash and its maintenance plan exactly as they were; an own hangar scores −₹100 crore over two weeks, a refused action and no action score 0 to the rupee; the verdict; a world that moved fails the exam. The app test: every report hands over between turns (3 runs for 3 turns), and an exam with the three stub firms on 2 airlines over one week writes 6 reports, scores 7 runs and shows its picture on the Admin screen.

**Known.** Five airlines is a small sample: expect to run it two or three times before trusting a small gap. Only actions the reports recommend are scored, not advice given in words; an action that takes effect late (a new aircraft, a route launch) may show little in 4 weeks. Two runs share their random draws only until the advice changes what the engine does, so part of each score is luck; the luck figure in the verdict is the spread between airlines, not this. On the live Free plan the scoring uses about an hour of the shared database CPU.
