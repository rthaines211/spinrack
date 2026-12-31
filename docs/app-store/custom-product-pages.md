# Custom product pages

Plan for the first weeks after 1.3. Nothing here is submitted. Rules checked
against Apple's pages on December 31, 2026 (links at the end).

## What a page can do

- It changes the screenshots, app previews and promotional text (170
  characters). Name, subtitle, description, price and reviews stay the same.
- It has its own link (`?ppid=<id>`), and up to 70 pages can be live.
- It can show in search in place of the main page, for keywords assigned to it.
  Keywords come only from the latest *approved* version's keyword field, are
  set per language, and each one should sit on one page only.
- It is reviewed separately from an app update, once the app is live.
- Its numbers appear in App Analytics after five first-time downloads.
- It can open a place in the app (iOS 18 and later). SpinRack has no link
  scheme yet, so leave that empty.

So build these after 1.3 is approved: the words below aren't in 1.2, and
cleanup, Dropbox and locks aren't either.

## The pages, in the order to build them

Build 1 and 2 first and wait for numbers. SpinRack gets about 12 downloads a
week, so five thin pages would tell us nothing.

| # | Page | Keywords | First picture | Then | Link it from |
|---|---|---|---|---|---|
| 1 | Servers | `opds`, `server`, `nas` | The Add server picture with a headline that fits Komga and Kavita too (today's says "with LCS on your Mac") | Pick up where you left off; two pages; old scans | Komga, Kavita and OPDS guides |
| 2 | Old scans | `scan` | Old scans, cleaned up. | Your comics, your files; two pages; pick up where you left off | CBR and CBZ guides |
| 3 | Dropbox | none | Read from Dropbox. | Your comics, your files; old scans; two pages | Dropbox guide |
| 4 | Manga | `manga`, `webtoon` | Manga, right to left. (not made; needs openly licensed manga) | Two pages; scrolling; your comics, your files | Manga guide |
| 5 | Private comics | none | Lock it with Face ID. | Your comics, your files; old scans; two pages | Privacy guide |

The main page keeps `epub`, `graphic`, `novel`, `book`, `viewer`, `offline`,
`library`, `superhero`, `zip` and `file`. It already opens on "Your comics, your files", so
a separate page for file readers would show people the same thing.

"Komga", "Kavita", "CBZ", "CBR" and "PDF" are in the name or subtitle, not the
keyword field, so they can't be assigned. Never add "Dropbox" as a keyword:
Apple refuses other companies' trademarks there.

## Promotional text

- **Servers:** Read your Komga or Kavita library on iPhone and iPad. Connect to your own server and your place syncs both ways, free. Kavita needs 0.9 or later.
- **Old scans:** Old comic scans, easier to read. Page cleanup trims empty borders and sharpens blurry pages while you read, free. Your files never change.
- **Dropbox:** Browse your Dropbox inside SpinRack and open your CBZ, CBR, PDF and ePUB comics. Your first connection is free, and your files stay in your Dropbox.
- **Manga:** Read manga right to left, two pages at a time on iPad, or scroll down for webtoons. Open your own CBZ, CBR, PDF and ePUB files, free.
- **Private comics:** Keep some comics to yourself. Lock any series with Face ID, Touch ID or your passcode, and read without a history. Both come with SpinRack Pro, bought once.

## After approval

1. Swap the guides' App Store links for the page's `?ppid=` link.
2. After four weeks, compare each page's conversion rate with the main page's.
3. Keep a page that converts better. Turn off its keywords first if it doesn't.
4. If the keyword field changes, redo the split above in the same change.

Sources: [custom product pages](https://developer.apple.com/app-store/custom-product-pages/),
[setting them up](https://developer.apple.com/help/app-store-connect/create-custom-product-pages/configure-multiple-product-page-versions),
[search and keywords](https://developer.apple.com/app-store/search/).
