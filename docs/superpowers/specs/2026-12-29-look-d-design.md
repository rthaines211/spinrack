# Look D ("Splash page")

Ryan's pick of Dec 29 2026 for the iPhone and iPad app: white paper, black ink, the cover as big as it goes, and the cover's color only on a stripe and the main button. Android shares the code and gets it too. The Mac (LCS) keeps its comic shop look.

It is built in eight steps, one pull request each, behind a switch. App Store users see nothing of it until step 8.

1. Shared parts: the switch, themes, cover color, and `look_parts.dart`
2. Read
3. Library, series, tab bar, rail
4. Reader chrome and end card
5. Stats and reading history
6. Queues, Downloads, Servers
7. Everything else
8. Release: on for everyone, old look and switch deleted

## The switch

`newLook` (`lib/config/flavor.dart`) is on in the personal build and off in the store build. Screens read `newLookProvider`, which is also off on the Mac and after "Old look" in Settings (pref `old_look`). `flutter_test_config.dart` sets `newLook = false`, so the suite keeps testing what App Store users see; look D tests set it true and reset it.

## Colors

| | Light (`Scheme.whitePaper`) | Dark (`Scheme.nightPage`) |
|---|---|---|
| Page | #FFFFFF | #0C0C0F |
| Text | #111111 | #F4F1E8 |
| Second line | #55555A | #ABA9A4 |
| Ink | #111111 | #F4F1E8 |
| Hairline | #D9D9DC | #34343A |

- **Theme:** white paper for anyone who never chose one. Sepia Paper stays a choice. OLED Black (same saved name) shows as `nightPage`, called Dark. Automatic follows the device.
- **Highlight** (`highlightProvider`): #E9B44C, or the accent the user picked. Only look D's own parts use it. Screens not redrawn yet keep `accentProvider`, whose default blue reads on white where yellow would not.

## Stripe

The cover ends in an angled cut with a band of its color between two ink lines (`CutPanel`). The main button (`LookButton`) has the same color. Nothing else on a page takes it.

| Where | Band | Ink lines | Cut |
|---|---|---|---|
| Read on iPhone and upright iPad | 16 | 4 | rises 64, higher on the right |
| Read on iPad landscape | 26 | 5 | leans 90 |
| Headers | 16 | 4 | leans 34 |

`pickCoverColor` (`lib/services/cover_color.dart`) reads a 48×74 copy of the cover: k-means in OKLab, the strongest color that fills a fair part of it, skin tones only when there is nothing else, moved to a lightness its text reads on. A gray, white or missing cover gives shop yellow. It runs off the main thread, and `CoverColorStore` keeps the answer (`cache/<sourceId>/cover_colors.json`) under a hash of the cover's versioned URL, so a cover is read once until it changes.

`test/fixtures/cover_color*` holds 35 covers from the mockup (public domain, and Pepper&Carrot, CC BY) with the mockup's answers. A change to the rule shows up there.

## Lettering

Bangers for headings and main buttons (`lookDisplayStyle`), the system font for everything else. Bangers has Latin letters only: a title with any other letter is set in the bold system font as a whole.

## Read

`ReadScreen` hands over to `SplashReadScreen` when the look is on.

- **iPhone and upright iPad:** the cover, the cut, title, place in the comic, the button, then Up next, its title above its covers like every row. The words take the height they need and the cover gets the rest, so a normal page fits without scrolling. A long title or large text makes the page scroll instead of squeezing the cover below about a third of the screen.
- **Wider than tall:** the cover beside the words, with Up next and Just added at the bottom.
- **Upright iPad** also has Just added under that, by scrolling: its title and the top of its covers peek in, so the page shows that it scrolls (Ryan's ask, Dec 29 2026).
- **Reading orders** the user made follow under Up next.
- **Cover:** the first page (sharp), else the cover thumbnail, else a plain page. It shows its top, where the title is. A landscape cover shows its right half, the front. `CoverAnchor.aspectRatio` tells the flight into the reader the cover's real shape, since the page crops it.
- **Left Read:** the date, the streak chip and the This Week card. "70 pages this week, 3 day streak" shows on More, and on the Stats screen's Pro page (the iPad has no More), for everyone.
- **Nothing in progress:** the three newest series on yellow and Open Library. The first scan and first sync use `SyncCard`'s look D version, and the offline strip is ink on yellow.

Still the old look until step 3: the tab bar and the rail. Both overflow at the largest text sizes, as they did before.
