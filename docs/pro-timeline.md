# What a new reader is shown in the first 40 comics

Made by `test/pro_timeline_test.dart` from the app's own rules, so it can't go
out of date. After a change: `UPDATE_TIMELINE=1 flutter test test/pro_timeline_test.dart`.

Comic 0 is the sample. Nothing here counts what someone opens by themselves.

Next issue never opens the Pro page, so nothing comes between two issues. What
it passed waits until the reader is closed, or, for who never closes it, for a
line on the end page.

Worst pile up: the steady reader. The sample counts as a finished comic, so the
general offer comes at comic 2, and the three days of rest then keep the end
page of the last free guided zoom comic from offering Pro.

## Light: one comic every third day, closes each one

| Comic | Day | Shown |
|---|---|---|
| sample | 1 | note: guided zoom is free here |
| 1 | 1 | note: guided zoom is free here |
| 1 | 1 | RATING ask |
| 2 | 4 | note: guided zoom is free here |
| 2 | 4 | Pro page: general offer |
| 3 | 7 | note: guided zoom is free here |
| 3 | 7 | Pro line on the end page: last free guided zoom comic |
| 4 | 10 | note: free guided zoom is over |
| 9 | 25 | Pro note: general offer, another feature |

Pro offers: 3. Last one at comic 9.

## Steady: one comic a day, closes each one

| Comic | Day | Shown |
|---|---|---|
| sample | 1 | note: guided zoom is free here |
| 1 | 1 | note: guided zoom is free here |
| 1 | 1 | RATING ask |
| 2 | 2 | note: guided zoom is free here |
| 2 | 2 | Pro page: general offer |
| 3 | 3 | note: guided zoom is free here |
| 4 | 4 | note: free guided zoom is over |
| 9 | 9 | Pro note: general offer, another feature |

Pro offers: 2. Last one at comic 9.

## Heavy: five comics a day, taps Next issue, closes the last one

| Comic | Day | Shown |
|---|---|---|
| sample | 1 | note: guided zoom is free here |
| 1 | 1 | note: guided zoom is free here |
| 1 | 1 | RATING ask |
| 2 | 1 | note: guided zoom is free here |
| 3 | 1 | note: guided zoom is free here |
| 3 | 1 | Pro line on the end page: last free guided zoom comic |
| 4 | 1 | note: free guided zoom is over |
| 20 | 4 | Pro page: free guided zoom is over (its line was passed) |
| 35 | 8 | Pro page: general offer |

Pro offers: 3. Last one at comic 35.

## Always Next: five a day, only ever closes part way through one

| Comic | Day | Shown |
|---|---|---|
| sample | 1 | note: guided zoom is free here |
| 1 | 1 | note: guided zoom is free here |
| 1 | 1 | RATING ask |
| 2 | 1 | note: guided zoom is free here |
| 3 | 1 | note: guided zoom is free here |
| 3 | 1 | Pro line on the end page: last free guided zoom comic |
| 4 | 1 | note: free guided zoom is over |
| 21 | 4 | Pro page: free guided zoom is over (its line was passed) |
| 36 | 8 | Pro page: general offer |

Pro offers: 3. Last one at comic 36.

## Never closes: five a day, taps Next issue, leaves by going Home

| Comic | Day | Shown |
|---|---|---|
| sample | 1 | note: guided zoom is free here |
| 1 | 1 | note: guided zoom is free here |
| 1 | 1 | RATING ask |
| 2 | 1 | note: guided zoom is free here |
| 3 | 1 | note: guided zoom is free here |
| 3 | 1 | Pro line on the end page: last free guided zoom comic |
| 4 | 1 | note: free guided zoom is over |
| 25 | 6 | Pro line on the end page: general offer |

Pro offers: 2. Last one at comic 25.

## Server: two comics a day, downloads the first four

| Comic | Day | Shown |
|---|---|---|
| sample | 1 | note: guided zoom is free here |
| 1 | 1 | note: 2 free downloads left |
| 1 | 1 | note: guided zoom is free here |
| 1 | 1 | RATING ask |
| 2 | 1 | note: 1 free downloads left |
| 2 | 1 | note: guided zoom is free here |
| 2 | 1 | Pro page: general offer |
| 3 | 2 | note: 0 free downloads left |
| 3 | 2 | note: guided zoom is free here |
| 4 | 2 | Pro page (asked for): no free downloads left |
| 4 | 2 | note: free guided zoom is over |
| 9 | 5 | Pro note: general offer, another feature |

Pro offers: 3. Last one at comic 9.

## Flipper: six comics in the first hour, two minutes each

| Comic | Day | Shown |
|---|---|---|
| sample | 1 | note: guided zoom is free here |
| 1 | 1 | note: guided zoom is free here |
| 1 | 1 | RATING ask |
| 2 | 1 | note: guided zoom is free here |
| 3 | 1 | note: guided zoom is free here |
| 4 | 1 | note: free guided zoom is over |
| 4 | 1 | Pro page: general offer |
| 19 | 4 | Pro note: general offer, another feature |

Pro offers: 2. Last one at comic 19.

## No zoom: one comic a day, turned guided zoom off

| Comic | Day | Shown |
|---|---|---|
| sample | 1 | note: guided zoom is free here |
| 1 | 1 | RATING ask |
| 2 | 2 | Pro page: general offer |
| 9 | 9 | Pro note: general offer, another feature |

Pro offers: 2. Last one at comic 9.

## Private: one comic a day, all in private reading

| Comic | Day | Shown |
|---|---|---|
| sample | 1 | note: guided zoom is free here |
| 1 | 1 | note: guided zoom is free here |
| 2 | 2 | note: guided zoom is free here |
| 3 | 3 | note: guided zoom is free here |
| 4 | 4 | Pro page: free guided zoom is over |

Pro offers: 1. Last one at comic 4.
