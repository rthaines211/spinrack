# App Store Listing

Copy for App Store Connect. Only describe what the build actually does;
recheck the copy after any feature change.

## App Information

- **Name:** see `fastlane/metadata/en-US/name.txt` (SpinRack since 1.0.9; Gutter before)
- **Subtitle (30):** see `fastlane/metadata/en-US/subtitle.txt`
- **Bundle ID:** `com.ryanhaines.gutter`
- **Primary category:** Books · **Secondary:** Entertainment
- **Privacy policy URL:** `https://getspinrack.app/privacy`
- **Support URL:** `https://getspinrack.app/support`
- **Age rating:** 13+ (Apple's new scale; 12+ on older systems). Keep the mature-theme answers of 1.2. Answer No to the newer questions: social media, shared location, dating, user-generated content, messaging, unrestricted web access, advertising, age checks and parental controls. Apple needs them all by January 12, 2027.
- **Price:** Free, with the in-app purchase below

## In-App Purchase

- **Type:** Non-consumable · **Product ID:** `com.ryanhaines.gutter.pro`
- **Reference name:** Gutter Pro (internal, can stay) · **Price:** $12.99 (tier closest)
- **Display name:** SpinRack Pro (was Gutter Pro until 1.0.9)
- **Description (45, Apple's limit as read December 31, 2026):** Guided
  zoom, downloads, locks and widgets. (42; approved December 31, 2026, to save
  in App Store Connect with 1.3. On the store until then, from when the limit
  was 55: Downloads, guided zoom, more servers and stats.)
- Attach it to the first version you submit; it needs its own review screenshot (the Pro sheet).

## Store copy

The name, subtitle, promotional text, description, keywords, release notes
and URLs live in `fastlane/metadata/en-US/`, and the App Review notes in
`fastlane/metadata/review_information/notes.txt`. Edit them there, not here.
Run the `listing-accuracy` check after any feature change. The Pro list in the
description uses the app's own names and order (`proFeatureName`;
`test/pro_names_test.dart` checks it), so change both together.

## App Privacy

- Data collection: **Data Not Collected** (all categories "No").
- Tracking: No.

## Screenshots

Public-domain or self-owned comics only (e.g. from Digital Comic Museum, loaded
into the demo Komga). Required sets: 13" iPad (2064×2752 or 2752×2064) and
6.9" iPhone (1320×2868). The 1.2 set, in order (captions in
`tools/store_screenshots/captions.json`, framed by `frame.py`):

- **iPhone:** panel, library, read, pages, import, offline, stats, series
- **iPad:** page, read, library, two_pages (`--device ipad-side`), panel,
  import, stats, offline

The first ones keep the order of the old set: a test that led with something
else (Dec 2026) did worse. A picture of a Pro feature says so (Stats).
