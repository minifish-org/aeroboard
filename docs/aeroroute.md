# AeroRoute · rules 2

Two to four people run airlines on the 12-city, 16-link map inspired by page 2 of the [concept PDF](AeroRoute.pdf). Everybody starts with Hong Kong, no planes and a score of $0. Win with the highest value of current tickets minus the cost of your airports. Equal leaders share victory.

## One choice each

Select a number on the map to see the route. Each number counts passengers **still waiting** for a seat. A checkmark means all passengers on that line already have seats. Every company sees the same map, its own airport fees and the position before anyone's new choice. The preview assumes the other companies leave this route alone.

- **Send one plane.** A flight stays in service. You can change the selected route freely until you send. You never buy, move, park or retire a plane.
- **Pass.** Skip this round and keep your existing flights. Nothing is banked. You can send a plane next round even if others flew this round. A lost connection pauses the group and never counts as a pass.

On a shared device, finish the handoff before the next player sees the map. In Nearby, everyone can choose at the same time. Only the submitted choice persists. No player sees another player's choice before the group has committed. Resolve all valid choices together, even when several people target the last available seat.

## Airports and competition

Each company pays the marked price for a city exactly once. Its first airport, Hong Kong, is free. There is no spending limit. The game subtracts fees from the score, which can go below zero.

- **People waiting.** Any airline may send one plane. It builds any missing airports, including both ends when necessary. Shanghai–Tokyo costs $11 if you have neither airport, $6 if you have only Shanghai, $5 if you have only Tokyo and $0 if you have both.
- **Everyone seated.** A company may join only when it already has both airports and doesn't fly the line yet. An incumbent cannot add more planes. If you lack an airport, reach that city first on a route with people waiting.

For example, if you have Bangkok and Manila, you can fly Manila–Singapore to build Singapore for $5. On the next turn you can compete on the full Singapore–Bangkok route, provided you don't already serve it.

## What earns points

Every plane seats three people. Seats, fares and waiting counts apply to direct routes only. Let a route have D passengers in total and N planes across the airlines. The number seated is the smaller of D and 3 × N. The waiting count is D minus the number seated. Each seated passenger contributes $2 to the fare pool. An airline with n planes earns n/N of the pool, or zero if nobody flies. These are the fares on the current map. A round adds no recurring income.

| Six passengers between Bangkok and Hong Kong | Your fares | Rival fares | Waiting |
| --- | ---: | ---: | ---: |
| You send the first plane | $6 | $0 | 3 |
| You send another plane | $12 | $0 | 0 |
| A rival with both airports joins | $8 | $4 | 0 |

Your first flight builds Bangkok for $3 and takes your score to $3. If you then fly twice on the line, your score is $9. A rival joining costs you $4 of fares. If this is your only route your score is now $5. Nothing changes on a line unless someone adds a plane there.

All comparisons use exact shares. Before a route fills, at most two planes are present. During and after the round that fills it each of the four companies can send at most one more. Sixty units per dollar divide evenly among all possible plane counts from one to six. Only the displayed amounts round to cents. The scoreboard uses the exact sum, so rounded components can differ by a cent.

## Reviewing a round

Once everyone has played, the map shows all new flights together. On one device the public result replaces the handoff to P1. Nearby players see the flights on their own maps. **Standings** keeps the previous round available. Reduce Motion shows the planes in place.

For example, if all four players choose Hong Kong–Bangkok on the first turn, six passengers generate $12. Each airline has one of four planes and receives $3. Each also pays $3 for Bangkok, so everyone’s net change is $0. The split includes previous operators even when they passed or flew elsewhere this round. A fare change is separate from any new airport fee.

## The two endings

1. **All passengers seated.** Resolve the entire last round and end as soon as nobody on the map is waiting. Late competition submitted in that round counts.
2. **Everyone passed.** End when all airlines explicitly pass in the same round, even if some passengers still need seats. Earlier passes have no effect on this condition.

There is no round countdown. Every non-pass creates permanent capacity for waiting passengers or uses an airline's one chance to enter a filled line. Both opportunities are finite. A new game or rematch starts from Hong Kong with a fresh board. An older result remains available under **Options → Manage saved games → Other saves**.

## Map order

Each route's direct demand is one less than the smaller of its two city markets. The 16 routes have 91 passengers in all. Hong Kong's listed price is waived for every player at the start.

| Code | City | Market | Airport |
| --- | --- | ---: | ---: |
| PEK | Beijing | 9 | $5 |
| ICN | Seoul | 7 | $4 |
| TYO | Tokyo | 10 | $6 |
| SHA | Shanghai | 8 | $5 |
| TPE | Taipei | 7 | $3 |
| HKG | Hong Kong | 8 | $5 |
| BKK | Bangkok | 7 | $3 |
| MNL | Manila | 8 | $3 |
| KUL | Kuala Lumpur | 5 | $2 |
| SIN | Singapore | 8 | $5 |
| CGK | Jakarta | 7 | $3 |
| DPS | Bali | 4 | $2 |

Route indices start at zero in the following order.

| Index | Route | Direct demand | Index | Route | Direct demand |
| ---: | --- | ---: | ---: | --- | ---: |
| 0 | PEK–ICN | 6 | 8 | BKK–HKG | 6 |
| 1 | ICN–TYO | 6 | 9 | SIN–BKK | 6 |
| 2 | PEK–SHA | 7 | 10 | BKK–KUL | 4 |
| 3 | SHA–TYO | 7 | 11 | SIN–KUL | 4 |
| 4 | SHA–HKG | 7 | 12 | SIN–MNL | 7 |
| 5 | SHA–TPE | 6 | 13 | MNL–DPS | 3 |
| 6 | TPE–HKG | 6 | 14 | SIN–CGK | 6 |
| 7 | HKG–MNL | 7 | 15 | CGK–DPS | 3 |

## Equal-policy checks

Run `AEROBOARD_ROUTE_SAMPLES=3000 swift test -c release -j 2 --filter RouteRulesTests/testEqualPolicySimulations`. Each seat uses the same test-only policy. It weighs its expected score change and the average loss to competitors, then uses seeded variation to break close decisions, including passes.

In 3,000 games per group size with build 8, the following results used the production rules. Shares divide tied wins equally. They describe this policy only. No simulated airline ships in the app.

| Players | Mean rounds | Mean airports per company | All seated | All passed | Win share by seat |
| --- | ---: | ---: | ---: | ---: | --- |
| 2 | 20.98 | 10.42 | 2,511 | 489 | 51.2%, 48.8% |
| 3 | 16.63 | 8.66 | 2,593 | 407 | 32.9%, 33.7%, 33.3% |
| 4 | 13.95 | 7.94 | 2,790 | 210 | 25.4%, 24.6%, 25.5%, 24.5% |

## Classic · rules 1

Only games created by 0.5 use the following original rules. Their saved orders, identities, positions and results keep their meaning. The original 0.5 rematch rotation described below applies to historical games. Rematches started in 0.6 use rules 2.

Two to four people build competing airlines on the 12-city, 16-link map on page 2 of [the original design](AeroRoute.pdf). Each plays one airline through 15 rounds. All start with $20 and three idle aircraft. The first two offices are Singapore and Beijing. Add Hong Kong for three players. With four, add Tokyo and Kuala Lumpur instead. A rematch rotates the offices.

### Planning

Each airline privately drafts up to two action points on its own screen. Plans can also be entered in seat order on one device. Confirming a plan locks it. A short plan, including an empty one, is legal. All airlines use the same last settled map to plan. A plan may use its own first action to unlock its second. One airline cannot invalidate another's plan. Multiple airlines may serve the same cities and routes.

- Open a route from an airport you own and assign one idle plane. Pay the new airport's construction price or $2 if you already serve both cities. Airport rights persist after closure.
- Buy an idle plane for $5.
- Add an idle plane to an open route, up to three per airline per route.
- Move one spare plane off a route with two or more planes. Put it on another open route or into reserve.
- Close a route and return all its planes to reserve. Keep a last route if you lack the $2 to reopen it. While grounded, keep enough cash to open at least one route.
- Upgrade an airport to a hub for $8 and both points. Every other action costs one point. Moving, adding and closing cost no cash.

### Reading the map

The top left shows **You**, your player number and your starting city. A person symbol marks your base. In Nearby a rematch keeps the same player numbers and rotates the cities. On a shared screen **You** follows the player who accepted the handoff.

Pick Singapore–Bangkok to try the first flight. The 6 on the line means six people want a direct ticket each round. **If opened** previews one plane. The $3 to open from Singapore comes out of cash once. After that the flight runs automatically. With no rivals or transfers the numbers are as follows.

| Planes flying | Tickets sold | Fares | Flying costs | Profit per round |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 3 of 3 seats | $6 | $2 | $4 |
| 2 | 6 of 6 seats | $12 | $4 | $8 |
| 3 | 6 of 9 seats | $12 | $6 | $6 |

Every group of three symbols is one plane. An outline marks an empty seat and a turning arrow marks a transfer. The route estimate uses the proposed flights for your airline and the other airlines' last settled flights. It includes the current round's tie order and available connections across the map. A sealed plan from another player never enters your estimate. The actual results appear after everyone locks.

The estimate under **Lock plan** is your total assets after this round, including purchases and profit on all routes in your draft. A plane bought with the last action of round 15 stays idle. You pay $5 and add $3 of aircraft value, reducing the final score by $2. You can leave the action unused.

### Settlement

1. Apply each plan in its declared order. Deduct purchases before anyone earns income.
2. Allocate direct passengers separately on every link. Demand is the smaller endpoint market minus one. Each plane seats three. Allocate the lesser of demand and total seats in proportion to planes flown. Take the integer floor for each operator, then give spare passengers to the largest remainders. Break equal remainders clockwise from seat (zero-based round + map link index) modulo player count. No rounding of money is needed.
3. Sell connections on the same airline using only seats left on **both** legs. Each unordered pair of routes meeting at an airport can carry one additional passenger, or up to three with a hub there. Handle upgraded centers first, then ordinary centers. Within each tier visit centers in map order, and route pairs in ascending map index order. Each connecting passenger consumes a seat and pays on each leg. There are no longer journeys or recursive transfers.
4. Pay $2 per occupied seat per leg, then charge $2 per deployed plane. Idle planes are free. Keep operating losses, including negative cash. A company can still adjust its service for free. No new borrowing is allowed for purchases.
5. Rank after round 15 by total assets. Add cash, $3 per plane (including idle), $1 per airport beyond the first, $5 extra per hub and $1 per open route. Equal highest totals share victory. A route's cumulative operating profit includes all its active rounds, before construction costs.

For example, Singapore–Bangkok has six direct passengers. With no connections, plane splits of 2–0, 2–1, 2–2 and 3–3 produce operating profits of $8–$0, $4–$2, $2–$2 and $0–$0 respectively. Beijing–Shanghai and Shanghai–Hong Kong form a valid connection on the drawn map.

Seasonal events, different aircraft models and financing are outside this edition.

### Classic starting offices

A test-only policy uses idle aircraft first, ranks expansion by available demand and price with seeded variation, buys planes when needed and occasionally upgrades a hub. Every seat uses the same policy. Starting offices rotate through the seats across seeds. Wins in ties are divided equally.

The first four-player trial gave Singapore 48.75% and Seoul 11.58% across 600 games with Singapore, Beijing, Manila and Seoul. We compared other starting offices and adjusted the Taipei and Manila markets. The figures below are from 3,000 more games **per size** with the selected map. The original measurements are preserved here for reference. The legacy sampler is covered by `ClassicRouteTests`.

| Players | Offices in initial seat order | Mean assets in that order | Share of victories |
| ---: | --- | --- | --- |
| 2 | SIN, PEK | 479.6, 476.8 | 53.5%, 46.5% |
| 3 | SIN, PEK, HKG | 454.7, 456.9, 450.3 | 35.5%, 36.0%, 28.5% |
| 4 | SIN, PEK, TYO, KUL | 425.3, 422.3, 423.4, 415.4 | 29.7%, 24.2%, 25.3%, 20.8% |

These numbers describe one policy. It rarely anticipates crowding and never withdraws from a weak market. In particular, test whether real families find Kuala Lumpur's cheaper southern links competitive. Rematches share the advantage of each office over a series. No simulated opponents ship in AeroRoute.
