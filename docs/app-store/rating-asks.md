# How often SpinRack asks for a rating

A simulated year for each kind of reader, starting the day they install
SpinRack. It runs the app's real rules (`lib/services/review_prompt.dart`) in
`test/services/rating_year_test.dart`, which fails if these numbers change.

Assumption: a new version every five weeks. An ask means SpinRack asked Apple
for its window. Apple decides whether it shows, and SpinRack isn't told.

| Reader | Asks in a year | On day |
|---|---|---|
| Reads one comic and leaves | 0 | none |
| Light: one comic every two weeks | 3 | 14, 140, 266 |
| Steady: three comics a week | 3 | 2, 124, 245 |
| Steady, away from the server on weekdays | 3 | 2, 124, 245 |
| Steady, Not now on day 5, buys Pro on day 50 | 3 | 2, 54, 175 |
| Steady, buys Pro on day 120 | 3 | 2, 124, 245 |
| Steady, buys Pro on day 180 | 3 | 2, 124, 182 |
| Heavy: two comics a day | 3 | 0, 120, 240 |
| Heavy, buys Pro on day 3, looks at Stats | 3 | 0, 35, 155 |
| Long books only, every day | 1 | 4 |
| Long books, buys Pro on day 3, looks at Stats | 2 | 4, 124 |

Day 0 is the day of the install.

## The four months between asks

Without a wait, every regular reader had used all three asks by day 98, most by
day 70, and someone who bought Pro after four months was never asked. So asks
are four months apart (`ReviewPrompt.gap`, 120 days), and the ask after buying
Pro skips the wait: it comes two finished comics later.

Buying never adds an ask: three in any 365 days is the limit for everyone, and
one per version. Someone who buys after their third ask is asked once the first
of the three is a year old.
