# The LCS download page

The page is `lcs.html` in the site's repo ([spinrack-site](https://github.com/rthaines211/spinrack-site)), at
`/lcs`. Its text began here on December 23, 2026; edit it there now.

Before it goes live, and again when LCS changes, check it against the code that ships:

- file types (CBZ, CBR and PDF; comic ePUBs only from a build that lists them)
- macOS version (`MACOSX_DEPLOYMENT_TARGET`) and chip (`LCS_ARCHS` in `macos/scripts/release.sh`)
- the SpinRack and iOS version it asks for
- the number of free downloads (`freeDownloads`)
- the privacy text (`macPrivacyPolicyText`), which the site's privacy page repeats

The button is `https://github.com/rthaines211/spinrack/releases/latest/download/LCS.dmg`: always the newest
version, and 404 until the first release is published.
