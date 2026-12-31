# Issue tracker

Open work for LCS (the Mac app and its server) and SpinRack (iPad and iPhone).
Long-term plans are in [roadmap.md](roadmap.md).

**How to use it:** add new items at the bottom of a table with the next number.
Never reuse a number. When something is finished, move its row to Done with the
date and the PR.

**Next number: 27**

## In progress

| # | Where | Item | Notes |
|---|---|---|---|
| 23 | LCS app and server | Claude helps match metadata | [Design](superpowers/specs/2026-12-23-claude-match-metadata-design.md). Suggests and saves one match at a time |

## Bugs

| # | Where | Item | Notes |
|---|---|---|---|
| 20 | LCS app | ⌘, does nothing while the Add Folder window is open | Seen on Dec 22. Settings opened from the menu once that window was cancelled. The cause isn't confirmed, and it needs a Mac to try |

## To check

| # | Where | Item | Notes |
|---|---|---|---|
| 7 | Server | Offline folders on a real network share | Passed with a disk image that was forced to disconnect (Dec 22). Not tried with a real network share |
| 8 | Server | A share mounted *inside* a comics folder isn't protected when it disconnects | Known gap from server PR 20 |
| 24 | LCS app | The first download: signed, notarized, and updating itself | The signed trial and its update passed on Dec 29. Not published yet. [Shipping LCS](lcs/shipping.md) |

## Ideas

Not designed yet. Each needs a short design before anyone builds it.

| # | Where | Item | Notes |
|---|---|---|---|
| 10 | LCS app | A more modern look | Ready to start: the Settings screen is merged |
| 21 | LCS app | Done: it is "Comic server" now. A clearer name for "Reading server" in Settings | It confused Ryan while setting it up: LCS is a server too. It means the server the iPad reads from, where the reading history is |

## On GitHub

These SpinRack issues are tracked there. The link has the details.

| # | Item |
|---|---|
| 12 | [Reading Stats opened from More has no back button on phone](https://github.com/rthaines211/spinrack/issues/113) |
| 13 | [Stats charts are silent to VoiceOver](https://github.com/rthaines211/spinrack/issues/101) |
| 14 | [History list can show duplicate or out-of-order rows after a refresh](https://github.com/rthaines211/spinrack/issues/100) |
| 15 | [Issues Finished and Series Completed are always 0 on Komga, Kavita, OPDS and local sources](https://github.com/rthaines211/spinrack/issues/99) |
| 16 | [Streak and pages-per-day chart break across a clock change](https://github.com/rthaines211/spinrack/issues/97) |
| 17 | [In scroll mode, jumps don't move the page but do move saved progress](https://github.com/rthaines211/spinrack/issues/92) |

## Done

| Item | Finished |
|---|---|
| The browser admin site is off inside the LCS app: its address says where things are in the app. Docker keeps it (11) | Dec 31, 2026, [local-comic-server#87](https://github.com/rthaines211/local-comic-server/pull/87) |
| Folders named in Japanese, Chinese, Korean, Cyrillic and other scripts are series of their own (26) | Dec 30, 2026, [local-comic-server#27](https://github.com/rthaines211/local-comic-server/pull/27) |
| LCS joins Kavita's volume and Specials folders into one series (25). [The rules](lcs/shipping.md#libraries-laid-out-for-komga-or-kavita) | Dec 29, 2026, on the `roadmap` branch |
| Removing the only comics folder takes its series off the shelves | Dec 29, 2026, on the `roadmap` branch |
| First run and the narrow rail show the LCS mark (4). The sidebar got it with the comic shop look | Dec 29, 2026, on the `roadmap` branch |
| Tests that failed at random: `TestOPDSErrorsAndAuth` (5, likely cause only: it never failed on Linux), `spread_zoom_test.dart` (6), `local_source_test.dart` (18) | Dec 29, 2026, on the `roadmap` branch |
| A series with no year no longer shows "0" (3) | Dec 24, 2026, with the comic shop look |
| LCS has its own Privacy text (19) | Dec 23, 2026, with the download setup |
| Claude adds series to your queues ([design](superpowers/specs/2026-12-22-claude-reading-queue-design.md)) | Dec 23, 2026, [local-comic-server#22](https://github.com/rthaines211/local-comic-server/pull/22) and [spinrack#160](https://github.com/rthaines211/spinrack/pull/160) |
| Claude suggests what to read next, from the homelab's history ([design](superpowers/specs/2026-12-22-claude-reading-suggestions-design.md)) | Dec 22, 2026, [local-comic-server#21](https://github.com/rthaines211/local-comic-server/pull/21) and [spinrack#158](https://github.com/rthaines211/spinrack/pull/158) |
| The server keeps running when one comics folder is offline | Dec 22, 2026, [spinrack#154](https://github.com/rthaines211/spinrack/pull/154) |
| LCS Settings screen; Inbox hidden without matching data | Dec 22, 2026, [spinrack#153](https://github.com/rthaines211/spinrack/pull/153) |
| LCS opens on a Server page, with Server, Inbox and Series | Dec 22, 2026, [spinrack#152](https://github.com/rthaines211/spinrack/pull/152) |
| Menu bar warning, matching data support, start at login | Dec 22, 2026, [spinrack#151](https://github.com/rthaines211/spinrack/pull/151) |
| The server keeps the series of an offline folder | Dec 22, 2026, [local-comic-server#20](https://github.com/rthaines211/local-comic-server/pull/20) |
