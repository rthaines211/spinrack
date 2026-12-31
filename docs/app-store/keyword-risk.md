# Search words: safe or risky

Every hidden search word in the repo's store text, judged against Apple's rules
on December 31, 2026. This is a reading of the rules, not legal advice.
`python3 tools/check_store_text.py` checks the parts a script can.

**Result:** no word breaks a rule outright. The one to watch is `webtoon`.

## The rules

- [Guideline 2.3.7](https://developer.apple.com/app-store/review/guidelines/#2.3.7):
  "assign keywords that accurately describe your app, and don't try to pack any
  of your metadata with trademarked terms, popular app names". Subtitles
  "should not include inappropriate content, reference other apps".
- [App Store search](https://developer.apple.com/app-store/search/): no
  "unauthorized use of trademarked terms", no "terms that are not relevant to
  the app", no "competing app names". Plurals of a word already there count as
  duplicates, and so do words from the name, subtitle or category.
- [Keyword field](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information):
  each word "greater than two characters".
- Apple can change or remove a bad word at any time.

## Words to look at

| Word | Where | Mark | Why | Do |
|---|---|---|---|---|
| `webtoon` | en-US, de-DE | **Some risk** | WEBTOON is a big app's name and a [live US trademark of NAVER](https://markinton.com/trademark/webtoon-88490746). The [examiner](https://uspto.report/TM/88490746/OOA20190917145555) also called the word generic for comics published online, and SpinRack does scroll them. It was already in the 1.2 field | Keep. If a review objects, swap it for `scroll` |
| `superhero` | en-US | **Low risk** | Marvel and DC's US "Super Hero" registrations [were cancelled in 2024](https://www.mondaq.com/unitedstates/trademark/1530612/marvel-and-dc-lose-super-hero-trademark-registration). Rights in other countries weren't checked | Keep |
| `panel` | de-DE | **Low risk** | One letter from Panels, the biggest rival, but it's a normal word and guided zoom works by panel | Keep |
| `epub` | en-US | **Low risk** | [Registered](https://trademarks.justia.com/775/74/epub-77574103.html), but it names the file type SpinRack opens | Keep |
| `bd` | fr-FR | **May be refused** | Two letters; Apple asks for more than two | If the field refuses it, use `album` |
| `bookmark`, `collection`, `tracker` | es-MX | **Weak** | 1.3 can mark a page but has no list of bookmarks (draft PR 231), collections need LCS, and "tracker" only fits the reading stats | Replace with Spanish words when the Spanish text is next changed |
| `book` | en-US | **Safe, maybe wasted** | The category is Books. SpinRack isn't found for "comic book reader" today, so the category alone doesn't seem to cover it | Keep |

Outside the hidden words, the subtitles name **Komga and Kavita**. Guideline
2.3.7 says a subtitle shouldn't reference other apps. They are servers SpinRack
connects to, and 1.2 was approved with both in the subtitle, so this is some
risk, not a new one. If a review objects, the fallback is a subtitle of file types
only, with both names kept in the description.

## Every other word is safe

They are ordinary words or file types, true of the app, and not a rival's name.

- **en-US:** opds, manga, graphic, novel, viewer, scan, offline, server,
  library, nas, zip, file
- **de-DE:** manga, lesen, leser, cbz, cbr, graphic, novel, zoom, offline,
  download, sync, server, nas, opds, pdf
- **fr-FR:** manhwa, manhua, vertical, scroll, bande, dessinee, lecteur, volume,
  chapter, series, rtl, zoom, spread
- **es-MX:** selfhosted, nas, homelab, stats, streak, queue, lector, unread,
  sync, vinetas
- **pt-BR:** manga, quadrinhos, gibi, comics, ler, cbz, cbr, quadro, zoom,
  offline, baixar, sincronizar, servidor, pdf, opds

## Never add

- **Rival apps:** Panels, iComics, YACReader, Chunky, Komic, Tachimanga.
- **Publishers and characters:** Marvel, DC, Image, Batman and the like.
- **Services without permission:** Dropbox, Google Drive, OneDrive, iCloud,
  Kindle, comiXology. Naming one in the description as a place to read from is
  different.
