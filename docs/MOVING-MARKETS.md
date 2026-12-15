# Markets that move: a strategy

Version 1, 15 Dec 2026. Claude's proposal on the owner's ask ("let's make a strategy for that please"). **The direction is agreed** (the owner, 15 Dec, 12:59 IST: "this is good. We can add more elements but it's good for starters. Direction is good."). **Nothing is built**, and the sizes, each step and the four questions of section 12 still need his word. It is item 8 of the closing list (spec section 23), with items 7 and 9 around it.

## 1. Why

- Today a market is learnt once. Autopilot's forecast error only shrinks, and a fare test teaches it a city pair "for the season". After about three months a route is solved.
- The owner's rules this breaks: "World is always moving so is every market. Keep it random but a fixed direction [...] they have a pattern and coherence" (10 Dec); "autopilot keeps learning always [...] never fully optimized" (principle 12); it is kept true by a world that moves, never by random error added to autopilot (5 Dec).
- His wider aims it serves: effort must be rewarded (the hand work after the quick wins worth at least 10%); "airlines is a game of patience"; the consultant should find the game hard because it keeps changing.

## 2. What moves today, and what does not

| Thing | Today | Moves? |
|---|---|---|
| Size of a market | grows 7% a year at home, 12% international, the same for every market | no direction of its own |
| Season | twelve monthly factors for the whole country, eight festivals | the same year everywhere |
| Week to week | a small random swing | no memory: last week says nothing about next week |
| Hidden demand ("gems") | ten kinds of events, drawn per world | yes, but as separate surges |
| Mix of travellers (business, leisure, budget) | fixed per market | no |
| How much travellers mind the price | fixed per market and world | no |
| A new route | full demand from its first week | no build-up |
| What autopilot knows | only improves | never ages |

## 3. The idea in one line

Every market has a **direction of its own** and **wanders around it slowly**; markets that share a city move together; what autopilot learnt **fades at the speed the market moves**; the player who reads the direction early beats autopilot, which can only follow.

## 4. What moves (five things, each per city pair)

1. **Size.** Each market grows or shrinks at its own yearly rate.
2. **Mix.** The shares of business, leisure and budget travellers drift.
3. **Price sensitivity.** Travellers there slowly mind the price more, or less.
4. **Season.** Each market gets its own year (from real monthly counts, item 7), and its peaks shift a little from year to year.
5. **Build-up.** A route starts below what the market can give and builds over the seasons it is flown; more seats grow the market a little; stopping lets it fade. Each market has its own pace (the owner, 12 Dec).

## 5. How it moves: "random, but a fixed direction, with pattern and coherence"

- **Direction.** A steady yearly rate for each of the first three things, drawn once per world.
- **Wander.** Around that line, a slow drift with memory: if a market ran above its line last month, it is probably still above it this month. Not a new dice roll every week.
- **Pattern.** A market's direction is built from three parts: the country's cycle, each of its two cities, and the pair itself. So every route out of a rising city rises together. That is something a player can see and act on ("Guwahati is on the rise").
- **Turns.** Rarely, a city or a market changes direction. A clue comes in the news, as gems do today. Gems become part of this one system: a gem is a sudden move with a clue.
- **Soft.** Every size, speed and limit is a game value in a table, by region ("don't hard code it").
- **Not guessable from the code.** Directions are drawn from a seed kept in the database for each world, not from ids a reader of the public code could work out.

## 6. What autopilot does about it

- It keeps learning from the weeks that fly, but **recent weeks count for more and old weeks fade**. In a market that moves fast, what it knows is always a little behind.
- Its fare knowledge fades the same way. It tries fares again by itself when its knowledge has aged (no button).
- So its "health" on a route falls when the market turns and recovers as it catches up. No error is added to autopilot: it is behind because the world moved.
- The computer-run airlines use the same autopilot.

## 7. What the player can do (each with a real opposite)

| Move | What it wins | What it risks |
|---|---|---|
| Set the forecast for chosen weeks (exists) | reading a direction before autopilot does | a wrong read costs more than leaving it |
| Buy a route study (exists) | the market's level and direction now | the fee, and it ages too |
| Put seats where markets are rising (the summer and winter schedule, item 9) | being there first | seats flown empty if the rise stalls |
| Stay on a thin route while it builds (new: build-up) | the market others gave up on | seasons of losses first |

No new button is needed for the first step: the forecast and the study already exist, and they become worth more.

## 8. What the player sees

- On the route's page: where the market is heading (size, mix, price sensitivity) as the airline's own bookings show it, never the truth.
- Autopilot's health moving with it.
- News when a city or a market turns.
- For admins: the true path of every market in the data bank, and the weekly sector rows already kept (migration 0076) to check it.

## 9. The consultant

- It reads the airline's own books, never the data bank. So it has to infer a direction from bookings, exactly as a player does.
- It advises many airlines, so it may notice a city rising before one airline alone can. That is its edge, and it is a fair one.

## 10. Order, with a measurement before each next step

| Step | What | Measure before going on |
|---|---|---|
| 0 | Decide the grain: one fare a week or daily steps (open, 15 Dec) | done when the owner decides |
| 1 | Real seasons for each home market (item 7) | each market's year against the published counts |
| 2 | Size, mix and price sensitivity move; autopilot's knowledge fades | autopilot's score and health over a season; what a perfect forecast is worth by hand |
| 3 | Build-up on new routes, and markets that grow with seats | how many seasons a thin route takes to pay; whether it invites dumping seats |
| 4 | What the player sees, and the consultant's look-up | whether a tester can name a rising city from the screen |
| 5 | Turns, and gems folded in | how often health goes red, and for how long |

## 11. What must be measured, because Claude does not know it

- How fast markets must move for the hand work to be worth the owner's 10%. Today, in a still world, a perfect forecast is worth 4 to 7.5% of ticket money.
- Whether a faster world simply makes everyone poorer instead of rewarding effort. A wider weekly swing did exactly that when measured on 5 Dec.
- How long autopilot's memory should be: too short and it chases noise, too long and it never catches a turn.

## 12. What needs the owner's word

1. Is the pattern right: country, city, pair?
2. Should a market be able to shrink for years, or only grow at different speeds?
3. Build-up: should a new route start well below its potential (patience), knowing new players will lose money for longer at the start?
4. The order above, with real seasons first.
