# Measuring guided zoom

How often guided zoom finds the right panels in the right order, on the app's own model and the app's own Dart rules. Needs no Mac. What it found and why the rules are what they are: `docs/guided-zoom.md`.

1. `pip install torch coremltools pillow numpy` (in a virtual environment).
2. Get the pages: the pictures `gfx_…E01P01.png` and so on from `github.com/Deevad/peppercarrot_epNN_translation`, episodes 1 to 23 (Pepper&Carrot by David Revoy, CC BY 4.0). Draw each episode's `en/*.svg` over them for the lettering, and save them as `E01P01.jpg`, 992 pixels wide. No comics are kept in this repository.
3. `python3 tools/guided_zoom/run_model.py /tmp/zoom pages/*.jpg` (about 20 seconds on 4 cores).
4. `PAGES=/tmp/zoom flutter test tools/guided_zoom/measure_test.dart`
5. `python3 tools/guided_zoom/score.py /tmp/zoom`

`truth.json` holds the right panels of 146 story pages, in reading order, in page pixels. They were first traced from the white gutters by a script, then every page was looked at and 17 were corrected.

## Comics the rules were not made on

The honest score. 179 pages by other artists, named by a letter and the number in the file's name:

- `A` Captain Aero Comics 1 (1941) and `B` Baffling Mysteries 6 (1952), both out of copyright: `war/comics` in `github.com/JohnMunsch/netcomix-v1`
- `X` (its B pages) and `W` (its P pages) Outworlders, CC0: `Comic Pages` in `github.com/Lt-Wilhelm/Outworlders`
- `C` Arthur's Curios, CC0: `Manga` in `github.com/perelgut/ArthursCurios`

Save them as `A03.jpg` and so on, at most 1000 pixels wide, run steps 3 and 4 on them, then `python3 tools/guided_zoom/score_other.py OUT PAGES`.

`truth_other.txt` has each page's panels in reading order, in percent of the page: `left top right bottom`, or `top-bottom:cuts` for a whole row. `?` is one that may be a step or not (a caption, a title). Covers, adverts and text pages are left out. Every second page was looked at to change the rules; the others ("set aside") were scored once, on December 31, 2026. After a look at those, find new pages for the next honest score.
