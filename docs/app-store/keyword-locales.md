# Extra keyword fields

Check any change with `python3 tools/check_store_text.py`. Which words are
safe or risky under Apple's rules: `keyword-risk.md`.

The US storefront also indexes the keyword fields of some other locales
(Spanish (Mexico), French, Portuguese (Brazil) and more). Source: AppTweak,
Nov 2025; Apple lists the locales but does not document the indexing, so the
effect is not certain. Words do not combine across locales, only inside one.

To use a field, add that locale in App Store Connect with the same name,
subtitle and description as English, and paste its keywords. Every word must
be true for the build.

| Locale | Keywords | Length |
|---|---|---|
| English (U.S.) | see `fastlane/metadata/en-US/keywords.txt` (1.3) | 100 |
| Spanish (Mexico) | `selfhosted,nas,homelab,collection,stats,streak,queue,bookmark,lector,tracker,unread,sync,vinetas` | 96 |
| French | `manhwa,manhua,vertical,scroll,bd,bande,dessinee,lecteur,volume,chapter,series,rtl,zoom,spread` | 93 |

Notes:
- Spanish (Mexico) carries the self-hosting words that did not fit in
  English, plus "lector comic(s)" for Spanish speakers.
- French carries the manga and vertical-scroll words. "webtoon" stands on
  vertical scroll mode; remove it if that mode goes.
- Not used: `epub`,
  competitor names and publisher names.
- From 1.3, `en-GB`, `en-CA` and `en-AU` hold a full copy of the `en-US` text,
  search words included, because those stores use their own fields in place of
  the U.S. ones. Change all four together; `tools/check_store_text.py` warns
  when they differ.

## Translated listings

`fastlane/metadata/` now also holds `fr-FR`, `es-MX`, `pt-BR` and `de-DE`
with a translated subtitle, promotional text, description and release notes.
The name and the URLs are the same as English.

**The translations were machine-written. A native speaker must check each
locale before it goes into App Store Connect.** Nothing here is uploaded yet.

| Locale | Folder | Keywords | Length |
|---|---|---|---|
| French | `fr-FR` | `manhwa,manhua,vertical,scroll,bd,bande,dessinee,lecteur,volume,chapter,series,rtl,zoom,spread` | 93 |
| Spanish (Mexico) | `es-MX` | `selfhosted,nas,homelab,collection,stats,streak,queue,bookmark,lector,tracker,unread,sync,vinetas` | 96 |
| Portuguese (Brazil) | `pt-BR` | `manga,quadrinhos,gibi,comics,ler,cbz,cbr,quadro,zoom,offline,baixar,sincronizar,servidor,pdf,opds` | 97 |
| German | `de-DE` | `manga,lesen,leser,cbz,cbr,graphic,novel,panel,zoom,offline,download,sync,server,nas,webtoon,opds,pdf` | 100 |

Notes:
- French and Spanish (Mexico) keep the keyword strings from the table above
  without change, because the US storefront also indexes them. Their
  subtitles ("Vos comics sur Komga et Kavita", "Historietas en Komga y
  Kavita") do not use "lecteur", "bd", "lector" or "cómics", so no keyword
  repeats the subtitle.
- Portuguese (Brazil) and German have keywords in the local language. The
  subtitles are "Leitor de HQ: Komga e Kavita" and "Comic-Reader: Komga &
  Kavita", so `leitor`, `hq`, `comic` and `reader` are not in the fields.
- Screen labels that the app shows in English (Panels, Aa, Up Next, Read)
  stay in English in the release notes: the app has no translations.
- The same limits apply as for English: no `epub`, competitor
  names or publisher names. "webtoon" stands on vertical scroll mode.
- `opds` is in every translated keyword field (1.0.3 adds OPDS servers).
  English has it in the subtitle ("CBZ, Komga, Kavita & OPDS"), so it is
  not in the English keywords.

2026-11-26: French and Spanish (Mexico) fields no longer repeat words from the
English Option A field or subtitle (`webtoon`, `library`, `opds`, `comics`). See
`listing-refresh-2026-11.md`.

2026-12-29 (1.2): the app opens PDF now, so `pdf` is in the English field (in
place of `guided`, which `panel` covers), German (added) and Portuguese (in
place of `nas`). French and Spanish (Mexico) stay: the US store reads them
beside English, so a repeated word is wasted.

2026-12-30 (1.3): the English subtitle is now "CBZ, CBR, PDF, Komga & Kavita", so
`cbz`, `cbr` and `pdf` left the English field, and `opds` (no longer in the
subtitle) and `epub` (1.3 opens comic ePUBs) went in. This replaces the notes
above that keep `epub` out and say English has OPDS in the subtitle. On the day
1.2 went live, Apple's search API (US, iPhone) listed SpinRack for komga (75),
kavita (77) and opds (73), words in the subtitle, but not for cbz or cbr, words
only in the keyword field. The other four languages did not change.
