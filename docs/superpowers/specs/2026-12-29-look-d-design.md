# Look D ("Splash page")

Ryan's pick of Dec 29 2026 for the iPhone and iPad app: white paper, black ink, the cover as big as it goes, and the cover's color only on a stripe and the main button. Android shares the code and gets it too. The Mac (LCS) keeps its comic shop look.

It was built in eight steps behind a switch. App Store users have it since 1.2 (step 8).

1. Shared parts: the switch, themes, cover color, and `look_parts.dart`
2. Read
3. Library, series, tab bar, rail
4. Reader chrome and end card
5. Stats and reading history
6. Queues, Downloads, Servers
7. Everything else
8. Release (1.2): on for everyone. The App Store app has no "Old look"; the personal build keeps it. The old screens' code stays for now, because the Mac app uses much of it: deleting the rest is its own change, after 1.2

## The switch

`newLook` (`lib/config/flavor.dart`) is on in every build since 1.2. Screens read `newLookProvider`, which is off on the Mac and after "Old look" in the personal build's Settings (pref `old_look`). `flutter_test_config.dart` sets `newLook = false`, so the suite keeps testing the old screens; look D tests set it true and reset it, and `test/store_look_test.dart` tests the App Store app as it ships.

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

## Tab bar and rail

`LookTabBar` is a solid bar under the page, not a glass pill over it, so pages no longer leave room for it and nothing scrolls behind it. It hides while the keyboard is up. `LookRail` (88 wide, an ink line beside it) replaces `IconRail` and shares its destinations. The word under an icon shrinks to its place at the largest text sizes; the old bar and rail overflowed there.

## Library

`LibraryScreen` keeps its scrolling, sections, index and split view, and takes look D's parts from `look_library.dart`.

- **Header:** the name, the count, and Import, Search, View and sort, Filter. Import (a folder, with its name on an iPad) is there with a server too: its sheet then says the comics go to this device's own ones, and the note after it has Back to server. Search opens in the header. Below: All, In progress, Unread and On iPad for every source, then the smart filters and collections of a Gutter server. Filters that are on get a chip each, with a way off.
- **View and sort** is one sheet: A–Z, Publisher or Grid, three cover sizes, and the sort with its direction in words. A–Z needs the name order, so picking it sorts by name, and any other sort shows as Grid.
- **Filters** is one sheet: five lists with a search field. A list shows what could be picked instead (`openFacetProvider`), not only the value that is on.
- **Tiles:** the whole cover in an ink frame, two lines of name, how far you are, then the metadata (Ryan, Dec 29: "Add all of it"): year and publisher, writer, artist, genres, a line each (`lookSeriesFacts`). A line with nothing to say is left out; every tile keeps room for the most lines any series has, so rows match. Small covers show none. A read cover is softer with a tick, a series under way has a blue bar, and NEW is a tag. `LookGridDelegate` sizes a row as cover plus words, so the words grow with the text size.
- **A hold** opens a menu: read or unread, add to a queue, add to a collection.
- A phone starts at three covers across (four in the old look). A size the user picked stays.
- The list view is gone; its saved choice is ignored.

## Series

`SeriesDetailPanel` hands over to `LookSeriesPage` (`look_series.dart`), full screen and beside the Library.

- **Header:** the cover of the issue the button opens, the cut leaning over it, and the name, publisher, how much is read and the time left. The name takes the largest size at which no word breaks (`FitHeading`). A comic on its own on a phone gets the splash: its cover on top, the cut under it.
- **Button:** Start #1, Read #4, Read again. Keep reading or Start reading when there is no number.
- Download and Mark read (or unread) sit under it. Marking a whole series offers Undo, which puts each issue back on its page. Mark unread asks first when bookmarks would go with it.
- The summary is two lines, and a tap opens it. Under it, in the open (`LookSeriesFacts`): everyone who made it by what they did (`creditLines` in `series_people.dart`), when the issues came out, the genres. A name is underlined and opens that person where there is a Creators page.
- **An issue** has its title under its cover; in the list also cover date, format, writer and artist; in the hold menu the summary, writer, artist and characters. A title that is only the file's name (Komga) is left out.
- **What each source has:** LCS everything, once a series is matched (before that, writer, artist, publisher, genres and year from the files); Komga all but characters and format; Kavita all but format; the device's own comics what the ComicInfo.xml inside a CBZ said when it was imported (`comic_info_xml.dart`), and nothing for a CBR, a PDF or an import from before this; OPDS nothing.
- **Issues** as covers (gaps dashed, "Page 14" highlighted) or a list with a box to tick each one read. The choice is kept.
- A hold on an issue, and More, open the same kind of menu. Only a Gutter server has the edit and rename rows.
- Left out: Favorite (it did nothing), the next-up card and the stat tiles, which the button and the header say.

Still the old look until step 7: the edit, rename and smart filter dialogs those menus open.

## Stats and reading history

`StatsScreen` hands over to `LookStatsPage` (`look_stats.dart`). The page is a comic page: one panel per day you read, cut from the cover of the comic most of that day's pages came from.

- **Week** is the last seven days, **Month** a panel per week (Monday to Sunday) of this month. A day with nothing read gets no panel, so the page never shows a gap to feel bad about. Rows and widths come from `panelRows` and `panelShares`; a bigger day is a bigger panel. The rules are pure functions in `reading_panels.dart`.
- **All time** swaps the panels for six totals.
- Under it: pages and time, the streak, the newest reading history, what you read most, genres, publishers and writers, and when in the day you read.
- **iPad on its side:** the panels fill the left, the rest scrolls beside the cut.
- **Without Pro:** the week line for everyone, an example page from the reader's own series marked Example, and the offer. Nothing is loaded for it.
- **Share** draws the week in flat colors with numbers only. No cover and no name, as before.
- **Reading history** (`LookHistoryScreen`) opens on the last comic read, with Keep reading while it's unfinished, then every sitting by day. A panel, a cover or a line opens the series.

`LookCoverHeader` (cover, cut, name) is shared by a series and the history; `LookPageHead` is the plain page top with Back.

## Queues, Downloads and Servers

Each screen hands over to its look D page and keeps the old one. Rows of covers cut at an angle are `LookShelf`, the word hung over one is `LookSign`, and empty frames are `LookBlank` (`look_shelf.dart`).

- **Queues** (`LookQueuesPage`, `look_queues.dart`): the first queue is big, with the cover of the issue that's next in it. Edit turns the list into rows to rename, delete and drag. A hold opens Rename and Delete. On an iPad on its side the open queue is beside the list.
- **One queue** (`LookQueuePage`): the cover, a button that opens the next issue, and the rest by number. Edit removes (with Undo) and reorders.
- **Downloads** (`LookDownloadsPage`): the shelf at the top gives each series as much width as the room it takes. Under it: what is coming in (the cover fills from the bottom), what failed, and each series with Remove. A series opens on its page, where a hold on an issue removes just that one. When the device is full the page says so and offers the biggest series, one that is all read first.
- **Servers** (`LookServersPage`): each server is a window with its covers and a sign: Open, No answer, Checking, or Always open for comics on the device. The covers come from what is saved on the device. A server that isn't in use is asked once when the page opens (`serverAnswersProvider`).
- `confirmLook` asks before anything that can't be undone, and `askLookName` asks for a name.

## Motion

Ryan's ask, Dec 29 2026: the new look includes how things move. The parts are in `look_motion.dart`. Three rules: short (130 to 380 ms), never in the way (nothing waits for an animation before it takes a tap), and off with Reduce Motion (`lookStill`). Page turns in the reader stay with their own setting.

| What | How |
|---|---|
| A new page | slides in with its ink edge leading (`LookPageTransitions`, 380 ms); swiping back is iOS's own |
| A series, from the Library on a phone | its cover flies into the page's header and is cut as it lands, and flies back (`LookSeriesHero`); the page shows the name and cover on its first frame from what the Library knows (`LookSeriesPage.loading`) |
| A series beside the Library, a queue beside the list | slides in a little and fades (`LookEnter`) |
| A comic | the cover flight that was there (`readerRoute`) |
| A tab | the page slides in from the side it is on (`LookTabs`), and the line under its name draws itself |
| A sheet | up from the bottom, 260 ms; on an iPad it rises into the middle |
| A choice of a few | the highlight slides to it (`LookSegments`) |
| A press | covers and cards give (`LookPress`), rows and icons darken (`FocusTap.pressedColor`) |
| Read, a tick, a server's sign | pops in (`LookPop`) |
| Progress | bars and a cover coming in move to their new length |
| A cover that took a moment | fades in over the series' cover or a plain page |
| Stats | the panels are drawn one after another, once |
| The reader's bars | slide in from their own edge, on an iPad the rail from its side and Close and the name from the top; with Reduce Motion they fade |
| The reader's end page | the panel comes in over the next cover, and the series' bar fills |
| A page turn | the reader's own setting, untouched |

## The rest (step 7)

- **More** is a plain list under an ink line. Its Stats row carries the week and the streak. The rows that did nothing (Bookmarks, Recently Read, Rate, About) are gone. **Settings** is groups under headings, two columns from 760 points. Themes and the accent are picked where they are, not cycled. What both looks share (`SettingsSegRow`, `SettingsToggleRow`, `SettingsGroup`, the sleep rows) branches inside `reader_settings_form.dart`.
- **Pro** and the **welcome** are `LookWallPage`: a wall of covers (`LookWall`) with the page cut over it, beside it on an iPad on its side. The covers are the ones on the device (`wallCoversProvider`, never the network); under six of them, `DrawnCover` draws made-up ones. `showProSheet` pushes a page in look D, so it closes with the button, not a swipe down.
- **The server form** is `LookServerForm`. `OnboardingScreen` keeps the fields and the connecting. From 600 points wide it sits in the middle of the page, name and all. The welcome pushes the form instead of holding it.
- **Edit sheets** (rename, metadata, new file names, smart filters) are `LookSheet`s. `showAppSheet` opens a sheet in the look that is on. A smart filter's conditions read as words, and its status is picked, not typed.
- **`lookTheme`** (in `look_theme.dart`, applied in `app.dart`) draws Flutter's own dialogs, menus, fields and buttons square and in ink, for whatever has no part of its own.

## Your own screens (step 7, second part)

- **Creators** (`look_creators.dart`): the one you read most on the highlight color with their covers, then a list with initials (`LookInitials`, a color of their own that stays the same). A creator's page is a grid: whole covers for what's in the Library, dashed frames with the name for what isn't. It opens on All, not on the role with the most. Newest first, no year headings.
- **Story arcs** (`look_arcs.dart`): rows under headings, in progress first with what's next and a bar. An arc's page wears the cover of the issue its button opens. Issues Mylar knows and the Library lacks are only counted, because the server doesn't say which they are. In the editor, Add issue and Paste list stay at the foot; pasted lines that match nothing are rows to dismiss.
- **Review** (`look_review.dart`): two covers and one big button. With no guess, that button is Search. The next pair comes in from the right. Comic Vine and GCD are segments when both have hits.
- **Remote and Recap** (`look_remote.dart`): whole pages in the highlight color. Back and Next take the cover's color, or black where that is too close to the page's.
- **Connection logs** take the look inside `log_viewer_screen.dart`. The labeller keeps its own page; `lookTheme` squares its controls.

## Privacy

- **Locked series**: a chip, Locked, at the right end of the Library's views, behind an ink line and always in reach. On, it is filled like the view that is on, and the Library starts with a Locked heading, when they hide again, and their covers. Nothing says a series is missing from where it was. The page in Settings has rules first, then the series, then when they lock again.
- **The cover** (`LockCover`) is one plain page in the theme's own color. It names nothing.
- **Private reading** is an eye with a line through it: before the comic's name in the reader, beside "Read privately" in the menus.
- How it works: `2026-12-29-privacy-design.md`.

## The reader (step 7, last part)

Layouts, gestures, keys and the page turn are the old reader's; what lies over the page is redrawn. Most of it branches inside the old widgets (`lookOn`), so both looks share one set of behavior and keys. New parts are in `look_reader.dart`.

- **Bars** (`LookChrome`): black with white ink in both themes (`Scheme.oledBlack`), from edge to edge like the bars around a page. The comic's name is a tag in the highlight color; on a phone a name that doesn't fit between the buttons gets a line of its own. A name too long for its line gets a bit smaller, then takes two even lines, and only then is shortened; the issue number is never cut, and VoiceOver reads all of it (`fitLookTitle`, Ryan's pick of four, Dec 29 2026; More's sheet does the same). The chapter and the time left moved down beside "Page 14 of 28", which still opens the page field. On a phone the moon is in More until the timer runs.
- **iPad**: the rail, Close and the name stay where they were (`ReaderTopBar.railTop`, Close across from the rail). A big phone on its side has the bar instead (`_hasRail`: a rail needs 600 points of height).
- **Menus**: Aa still pops its cards out of the button, now framed and square, under "Page view". More is a sheet on a phone (`lookSheetRoute`, held so a page turn can close it) and a framed list beside the rail on an iPad. Chapters, Credits, the flag card and the chapter check are `LookSheet`s.
- **End page** (`LookEndPage`): the next cover, the cut, and a panel in that cover's color with one button. The last issue fills the page with the highlight color, or is plain when the next issue isn't on the device, and offers up to four comics you have open (`endPicksProvider`). It says "All caught up" only when the whole series is read.
- **`LiquidGlass`** is a framed panel in look D, for whatever has no part of its own.
