# How often SpinRack asks for a rating

A simulated year for each kind of reader, starting the day they install
SpinRack. It runs the app's real rules (`lib/services/review_prompt.dart`) in
`test/services/rating_year_test.dart`, which fails if these numbers change.

Assumption: a new version every five weeks. An ask means SpinRack asked Apple
for its window. Apple decides whether it shows, and SpinRack isn't told.

| Reader | Asks in a year | On day |
|---|---|---|
| Reads one comic and leaves | 0 | none |
| Light: one comic every two weeks | 3 | 14, 56, 98 |
| Steady: three comics a week | 3 | 2, 35, 70 |
| Steady, away from the server on weekdays | 3 | 2, 35, 70 |
| Steady, Not now on day 5, buys Pro on day 50 | 3 | 2, 35, 70 |
| Steady, buys Pro on day 120 | 3, none after buying | 2, 35, 70 |
| Heavy: two comics a day | 3 | 0, 35, 70 |
| Heavy, buys Pro on day 3, looks at Stats | 3 | 0, 35, 70 |
| Long books only, every day | 1 | 4 |
| Long books, buys Pro on day 3, looks at Stats | 2 | 4, 35 |

Day 0 is the day of the install.

## What it shows

- Nobody is asked more than three times a year.
- Everyone who finishes comics has used all three asks by day 98, and most by
  day 70. Nothing is left for the rest of the year.
- So someone who buys Pro after four months isn't asked at all, although a
  buyer is the likeliest to be happy.

## Suggested change (not built)

Wait four months between asks, but let a purchase skip the wait. The three asks
then spread over the year, and there is usually one left when someone buys Pro.
The cost is that a reader who ignores the first ask gets the second one later.
