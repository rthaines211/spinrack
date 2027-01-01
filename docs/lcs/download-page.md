# The LCS download page

The page is `lcs.html` in the site's repo ([spinrack-site](https://github.com/rthaines211/spinrack-site)), at
`/lcs`. Its text began here on December 23, 2026; edit it there now.

Before it goes live, and again when LCS changes, compare it with the code that ships:

```sh
python3 macos/scripts/check_claims.py ../spinrack-site/lcs.html   # before; without a file: the page people see
```

It names each line that is wrong about the kinds of comics, the oldest macOS, the chip, the SpinRack and iOS it
asks for, or the version, date and size. Look at these two yourself:

- the number of free downloads (`freeDownloads`)
- the privacy text (`macPrivacyPolicyText`), which the site's privacy page repeats

The button is `https://github.com/rthaines211/spinrack/releases/latest/download/LCS.dmg`: always the newest
version, and 404 until the first release is published.
