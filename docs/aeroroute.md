# AeroRoute rules

Use rules 2 for every new game and rematch. Keep the previous result and player numbers. A saved [Classic](#classic) game finishes under rules 1. Never mix versions in a history. The [original concept](AeroRoute.pdf) supplies visual references, especially the map on page 2. Its game list and draft economics are historical.

## One flight or a pass

Two to four people start with a free Hong Kong airport, no planes and $0. Each privately submits **one** flight on a direct link or explicitly passes. Planes stay on their routes. Passing gives no reserve and the player can fly next round. Silence leaves the round open.

On one device, collect choices in seat order with a private handoff. [Nearby groups](nearby.md#aeroroute-groups) commit independently. Validate every choice against the same last settled map before changing anything. A preview changes only the viewer’s deployment. It must never include a rival’s pending choice.

| State at the start of the round | Legal flight |
| --- | --- |
| Passengers waiting | Any airline can send a plane, adding zero, one or both missing airports. All submissions count even if only one passenger is waiting. |
| Everyone seated on this link | Only an airline that already owns both airports and has no plane here may enter. Existing operators cannot add capacity. |

Each airline pays once per new airport. There is no spending limit. Opening Shanghai–Tokyo with neither airport costs $11. With only Shanghai it costs $6, with only Tokyo $5 and with both $0.

## Settlement

[RouteBoard](../Sources/AeroBoardCore/AeroRoute.swift) applies all flights together. [RouteMarket](../Sources/AeroBoardCore/RouteMarket.swift) uses the same calculation for offers and results.

- For demand `D` and `N` planes across all airlines, `seated = min(D, 3 × N)` and `waiting = D − seated`. Count direct passengers only.
- With `n` of those planes, an airline earns `$2 × seated × n / N`, or zero if `N = 0`. Its score is the sum of **current** fares less the cost of all its airports except Hong Kong. Scores can fall below zero. No income accumulates between rounds.
- Compare exact amounts in sixtieths of a dollar. A line has at most two planes before it fills. From the filling round onward each airline can contribute at most one more, so every possible plane count from 1 to 6 divides 60 exactly. Round only the display to cents.
- Show every operator’s fare change, including players who passed or flew elsewhere. Show new fees separately. Rebuild the report from the previous board and settled choices on replay.

**Hong Kong–Bangkok** has six passengers. One plane earns $6 less the $3 airport, a score of $3. A second plane raises that score to $9. If a rival with both airports then joins, the $12 pool splits $8 to $4. The original airline drops to $5 even if it passed. If four airlines all fly here in round one, each earns $3 and pays $3.

End **after the entire round** if nobody is waiting anywhere or everyone explicitly passed together. Competition on another full link in the last round still counts. Highest exact score wins, with ties sharing victory. There is no fixed round count.

## Map order

Both versions use the same zero-based city and undirected link indices in plans, replay and [digests](nearby.md#aeroroute-digests). Each link’s direct demand is the smaller endpoint market minus one. Total demand is 91. Rules 2 waives the Hong Kong fee.

| Index | City | Market | Airport | Index | City | Market | Airport |
| ---: | --- | ---: | ---: | ---: | --- | ---: | ---: |
| 0 | PEK Beijing | 9 | $5 | 6 | BKK Bangkok | 7 | $3 |
| 1 | ICN Seoul | 7 | $4 | 7 | MNL Manila | 8 | $3 |
| 2 | TYO Tokyo | 10 | $6 | 8 | KUL Kuala Lumpur | 5 | $2 |
| 3 | SHA Shanghai | 8 | $5 | 9 | SIN Singapore | 8 | $5 |
| 4 | TPE Taipei | 7 | $3 | 10 | CGK Jakarta | 7 | $3 |
| 5 | HKG Hong Kong | 8 | $5 | 11 | DPS Bali | 4 | $2 |

| Index | Link | Demand | Index | Link | Demand |
| ---: | --- | ---: | ---: | --- | ---: |
| 0 | PEK–ICN | 6 | 8 | BKK–HKG | 6 |
| 1 | ICN–TYO | 6 | 9 | SIN–BKK | 6 |
| 2 | PEK–SHA | 7 | 10 | BKK–KUL | 4 |
| 3 | SHA–TYO | 7 | 11 | SIN–KUL | 4 |
| 4 | SHA–HKG | 7 | 12 | SIN–MNL | 7 |
| 5 | SHA–TPE | 6 | 13 | MNL–DPS | 3 |
| 6 | TPE–HKG | 6 | 14 | SIN–CGK | 6 |
| 7 | HKG–MNL | 7 | 15 | CGK–DPS | 3 |

A link accepts at most `floor((D − 1) / 3)` planes before the filling round, then at most one per airline. Each nonterminal round adds at least one plane. Sum those bounds over the map and allow one final unanimous pass. The resulting replay limits are 52, 68 and 84 rows for 2, 3 and 4 players. Recheck these bounds, exact units and [equal-policy simulations](validation.md#equal-policy-checks) when changing the economy.

## Classic

Only saved rules 1 games use this 15-round economy. Start with $20, three idle planes and one office. Office order is SIN, PEK for two players, SIN, PEK, HKG for three and SIN, PEK, TYO, KUL for four. Apply the saved rotation as `(seat + rotation) mod count`.

A plan can spend up to two points or be empty. Validate actions in order against the airline’s own updated resources. Purchases require cash before settlement. A grounded airline must keep enough to open a route.

| Action | Cost and effect |
| --- | --- |
| Open | Start a closed link from an owned airport with one idle plane. Pay for the missing airport or $2 if both are owned. |
| Buy | Spend $5 for one idle plane. |
| Add | Place one idle plane on an open link. Maximum three per airline per link. |
| Move | Leave at least one plane on the source. Move one to reserve or a different open link below capacity. |
| Close | Return all planes to reserve and retain airports. Closing the last link requires at least $2. |
| Hub | Upgrade an owned airport once for $8 and both points. All other actions take one point. |

1. Apply plans. Each plane seats three. Split the lesser of demand and capacity by plane share on each link. Floor each allocation and distribute remaining passengers by largest remainder. Break ties in seat order starting at `(completed rounds + link index) mod count`.
2. For each airline, process hubs before ordinary airports, then cities in map order and unordered link pairs in ascending index order. Allow up to three connections per pair at a hub or one elsewhere. Each needs one remaining seat on both legs. No further transfers.
3. Each occupied seat earns $2 per leg. Each deployed plane costs $2 per round. Idle planes cost nothing to operate. Keep losses and cumulative link profits, excluding purchases. Forecast with the same settlement and previous public rival deployments.
4. Rank by cash plus $3 per plane, $1 per airport beyond the first, $5 per hub and $1 per open route. Equal leaders share victory. A last-action idle purchase therefore reduces final assets by $2.

[ClassicRouteTests](../Tests/AeroBoardCoreTests/RouteRulesTests.swift) checks the original Singapore–Bangkok example. Without transfers or rivals, one, two and three planes earn $4, $8 and $6 per round respectively. For the original starting office comparisons and market adjustments, run `git show 0d12185:docs/aeroroute.md`.
