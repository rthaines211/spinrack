# LCS: pick the right match

Ryan's yes: "Yes, start matching" (Dec 30, 2026), to "pick the right series yourself when LCS isn't sure". For the first LCS update after 1.2.0.

## What was missing

A downloaded LCS has no matching data file, because LCS doesn't ship one. With a free ComicVine key the server looked each series up, matched the clear ones by itself and stored the rest where nothing showed them: the Inbox was hidden without the file, and no screen could change a match. With the file, picking another series than the guess kept the guess's issue titles, and a confirmed match was final in the app.

## What a person can do

- **Series page:** Change Match… (or Find a Match…) opens a panel: a search field, and each series it could be with its cover, year, publisher and issue count. A series with fewer issues than the library has says so.
- **Inbox:** the series LCS isn't sure of in a list, with the choices beside it. Deciding opens the next. It shows once there's a key or a matching data file.
- **No key:** the panel asks for one in two steps and checks it. Without one, comics read the same with the details in their files.
- **Undo** after every change, for 10 seconds. After that, Change Match… and No Match do the same job.

## Rules

- A match never renames, moves or changes a comic file, and never touches reading progress. Details typed in by hand stay. The one way a match reaches a file is the server's own "write into files" setting, which LCS keeps off.
- A person's choice is final: the matcher and the ComicVine worker leave it alone, "No Match" too.
- ComicVine allows about 200 lookups an hour. The worker leaves 20 for the person, searches run on Return or the button, and the Inbox shows the candidates it already has without a lookup.
- The likeliest comes first (Ryan's ask, Dec 30: for a 2024 series of 28 comics, a 2025 one with 3 issues came before the 2024 one with 25). The server weighs the name, then the year (the exact one before one a year off) and how many of the series' issues it has (`enrichment/fit.go`), for what it looked up and for a search, with a key or a matching data file. The main button is only on a first one that's clearly ahead (`likely`).
- What's matched without asking follows the older, stricter rule, and also has to be the one that comes first.
- With only a key, the year in a folder's name (`Batman (2016)`) decides between series of one name.

## Left out

- Searching ComicVine live when there is a matching data file too, for series newer than the file.
- Matching single issues by hand in the app. The server's web console has it.
- The iPad: only the personal build has Review there, and its screen is unchanged.
