# Airline game: project plan

**Proposed by Claude, 13 Dec 2026, version 1, with the owner's decisions of 13 Dec (10:56 IST) written in. The rest is not agreed yet.** The owner asked for it on 13 Dec (02:46 IST): a plan for everything still to come, and an honest look back at what took time and why. Where this plan and an owner's decision disagree, the decision stands until he changes it; section 9 lists what needs his word.

## 1. Where the game stands

| | |
|---|---|
| Time spent | 27 days (16 Nov to 13 Dec 2026) |
| Pull requests | 86 raised, 83 merged; the 87th is open |
| Database changes | 72 live, the 73rd in the open pull request |
| Checks | 1,023 pass-or-fail checks, a practice season with 18 simulated players, an app test on a phone-sized screen |
| Built and live | The whole loop for India: aircraft, routes, flying, money, selling a year ahead with autopilot, operations, currency, disruptions, pilots, studies, connections, the consultant, worlds founded by players, airports and money for nine regions |
| Not happened yet | **Nobody but the owner has played.** World 1 has been on hold since 4 Dec |

## 2. Looking back: where the time went

| Period | Pull requests | What they were |
|---|---|---|
| 16 to 19 Nov (4 days) | 18 | From the first spec to a live app with pilots and a weekly clock |
| 20 Nov to 2 Dec (13 days) | 46 | Breadth: first selling, operations, currency, shocks, player-founded worlds, the consultant, nine regions, first connections, a clean-up, playtest fixes, logs |
| 2 to 13 Dec (11 days) | 23 | **One subject: how tickets are priced and sold** (the second selling engine, the data bank, the score, autopilot, the two chairs, connections). It is still open |

The pace fell from about four pull requests a day to two, and the last eleven days went to one subject. That subject is the one the owner cares about most, so depth there is right. What cost the time was building parts of it more than once.

## 3. What was built more than once

| What | The history |
|---|---|
| How tickets sell | Four designs: a fare set each day (17 Nov), ways of selling 26 weeks ahead (20 Nov), a second engine with hand settings per route and week (2 Dec), a price list then autopilot with two chairs (3 to 11 Dec) |
| Hand settings per route and week | Built on 2 Dec, hidden from players the same day, removed on 11 Dec |
| The Insights screen and the practice flight | Built 20 Nov, removed 11 Dec |
| The price test button | Built 9 Dec, dropped the same night: measured after building, it paid for itself in under a week, so it was no decision |
| Autopilot's learning | Built switched off on 4 Dec, switched on a week later |
| Connections | Built 27 Nov. The second engine quietly stopped selling most of them on 2 Dec; found only on 12 Dec. Then five pull requests in three days, the fare rule changed three times |
| Pilot settings | Built 18 Nov, taken away from players on 20 Nov |
| World 1's start | Set for 2 Dec, then 4 Dec, then on hold |
| The Test World | Remade three times |
| A 16-week limit on connections | Built 12 Dec on Claude's wrong reading of a slow test, removed 13 Dec |

## 4. Why it happened

| Cause | The evidence |
|---|---|
| **A. The rules came after the building.** | The rules every screen is now judged by were written between 3 and 11 Dec: learn by playing, a setting only where it matters, every button needs a real opposite, autopilot never finishes learning, pictures to decide from, the consultant understands everything. 52 database changes already existed on 3 Dec. Each new rule sent finished work back |
| **B. Built first, measured after.** | The price test, the four connection settings (0.07% apart when first measured) and the 16-week limit were all measured after they were built |
| **C. Decided in words, understood later.** | On 12 Dec the owner merged the new connection fare, then asked what Claude's four choices meant, then changed two of them the same night |
| **D. No players.** | Every question has been settled by two opinions and simulated players. "Until everything is built" has no fixed list, so it keeps growing |
| **E. Breadth before the first playtest.** | Nine regions, worlds founded by players, the consultant and the logs were all built before one colleague had played the India game |
| **F. Changing one rule is expensive.** | One rule change is a patch, 1,023 checks (20 minutes), a practice season (21 minutes), the app test (4 minutes), the spec, the notes and a merge: two to three hours. Connections paid that five times in three days |
| **G. Design at night, changed the next night.** | Most decisions since 9 Dec were taken between 11 pm and 2 am and revisited within a day |
| **H. Claude's share.** | Jargon the owner had to ask about; choices made quietly inside his "yes"; one wrong diagnosis; a notes file so long that every reply re-reads about thirty pages, which is much of why one prompt takes long |

## 5. How we cut it: ten working rules

| # | Rule | Fixes |
|---|---|---|
| 1 | **The brief comes before the build.** One screen, the owner's six headings (what it adds, the opposing forces, what the consultant is told, what admins get, how it will be tested, what it contradicts), with one worked example in rupees. He answers yes, change or no. Nothing is built without it | C, B |
| 2 | **Measure before building** whenever the question is "is this a real choice?". A trial on Claude's test copy, the numbers in the brief | B |
| 3 | **One subject open at a time, and closed means closed.** A subject opens with a short closing list. A new idea for a closed subject goes on a parking list, looked at once a week, not the same night | A, G |
| 4 | **Heading 6 is a gate.** When a new ask contradicts an earlier one, Claude names both and the owner picks which stands before any work | A |
| 5 | **Sizes are settings, not code.** Every number lives in a table the owner can change on the Admin screen, so tuning needs no pull request | F |
| 6 | **One pull request a day per subject at most.** Small changes wait and travel together | F |
| 7 | **Players decide the order.** After the first playtest, what colleagues trip on ranks the list | D, E |
| 8 | **Shorter notes.** History moves out of the notes file into the spec; the notes keep the rules, the live state and the next step | H |
| 9 | **A quick test set.** Five minutes for most changes; the full set before a pull request | F |
| 10 | **Every department starts from the same seven questions** (section 6) | A |

Rules 8 and 9 are Claude's to do and need no decision.

## 6. The seven questions for every department

1. What is scarce here?
2. Which one to three decisions does the head of this department really take? Each must have a real opposite.
3. What does autopilot do when the player leaves it alone?
4. What picture does the player decide from?
5. What does the consultant read, in a few lines?
6. Which numbers can an admin change?
7. What does "done" mean: the closing list, a practice season measured, and colleagues have played it.

Selling already answers all seven. The CEO's chair and the analyst's chair are the pattern to copy.

## 7. The order of work

### Phase A. Close selling

| Item | What | Size |
|---|---|---|
| 5 | The answer to a rival's fare: measure it, then the owner builds or drops it | small |
| 6 | Every route on one page, one forecast for several routes | small |
| 7 | Real seasons for India from published monthly traffic | medium |
| 8 | Markets that move, and demand that builds over the seasons a route is flown | large |
| 9 | Summer and winter schedules | large |
| 10 | The commercial desk and the market's portrait | large |
| New | The consultant's door: an MCP server for every airline, consultants as firms, human consultants later (spec section 25; the owner, 13 Dec: "make it work. No matter what"; five stages, each needing his approval) | large |

### Phase B. The first playtest

**Decided by the owner, 13 Dec (10:56 IST): not for the next month. The game is built first.** Claude does not raise it again before 13 Jan 2027. When it comes: five colleagues, two real weeks, in World 1.

- Before: the repo goes private or the hidden numbers move out of it (today a player could read how each market is drawn); a weekly copy of the database, since the free plan keeps none; the consultant open or closed; places and clock confirmed.
- During: one list of what colleagues trip on, nothing built the same day.
- After: the list ranks everything in Phase C.

### Phase C. The departments

Each one opens with a brief that answers the seven questions. What exists and what is missing today:

| Department | Exists | Missing (candidates, not decided) | Size |
|---|---|---|---|
| **Aircraft: buying and cabin layout** | Orders with pay plans, leases from a shared pool, wet leases, late deliveries, returns, refits | The owner called cabin layout the single most important feature: it has no screen of its own that shows its money. A delivery queue that makes scarcity visible | medium |
| **Network planning** | Route and hub studies, hidden demand, seats between countries, slots, bases | Demand that builds when a route is flown through a season; support for thin routes on the lines of the regional schemes studied; a schedule by season | large (shares items 8 to 10) |
| **Operations** | Fuel hedging, maintenance plans, operating styles, delays and missed connections, shocks, automatic pilots | One chair that shows on-time, aircraft use and cost together; spare aircraft as a choice | medium |
| **Finance** | Loans, credit line, interest, tax, insurance, fuel and dollar hedging, restart | A finance chair: cash for the coming weeks in one picture; paying down against growing | medium |
| **Cargo** | A sketch in the spec from 19 Nov, written before today's rules | To be redone from the seven questions: belly space on flights already flying, one price decision | medium |
| **Loyalty** | A sketch in the spec from 19 Nov | To be redone from the seven questions. It is the owner's own field, so he leads the design; no employer data enters the game | large |
| Later | | Computer-run airlines outside India, alliances, freighters, the app stores | |

Proposed order: aircraft, network, operations, finance, cargo, loyalty. The reason is the order a new player meets them: buy an aircraft, choose where it flies, fly it, count the money. Cargo and loyalty open only after a game year or two.

### How long

Guessing, from the pace so far and with rules 1 to 6 in force: Phase A three to four weeks if all of it comes before the playtest, about one week if only items 5 to 7 do; the playtest two weeks; each department about one week, cargo and loyalty a little more. That puts a complete game in late February to March 2027.

## 8. Risks and guards

| Risk | Guard |
|---|---|
| The free database: 500 MB, no backups, paused after a quiet week | A weekly copy before players join; move to the paid plan when the first real world starts |
| The public repo shows how hidden numbers are drawn | Private repo, or the draws moved to a table that is not in it, before colleagues play |
| The consultant's cost | The spending cap already set; a cap per report |
| One person approves everything, from a phone | Briefs he can answer in one line; one pull request a day |
| A rule keeps changing after it is built | Rules 1 to 4 |
| The owner's day job and the game overlap in loyalty and pricing | Nothing from his employer enters the game, as today |

## 9. What needs the owner's word

1. ~~When World 1 starts.~~ Decided 13 Dec: the game is built first; no playtest for the next month.
2. The ten working rules, above all rule 1 (brief first) and rule 3 (a parking list).
3. The order of the departments.
4. The consultant's door: his approval of stage 1 of spec section 25, then of each stage after it.
