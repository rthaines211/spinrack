# Measuring guided zoom

How often guided zoom finds the right panels in the right order, on the app's own model and the app's own Dart rules. Needs no Mac. What it found and why the rules are what they are: `docs/guided-zoom.md`.

1. `pip install torch coremltools pillow numpy` (in a virtual environment).
2. Get the pages: the pictures `gfx_…E01P01.png` and so on from `github.com/Deevad/peppercarrot_epNN_translation`, episodes 1 to 23 (Pepper&Carrot by David Revoy, CC BY 4.0). Draw each episode's `en/*.svg` over them for the lettering, and save them as `E01P01.jpg`, 992 pixels wide. No comics are kept in this repository.
3. `python3 tools/guided_zoom/run_model.py /tmp/zoom pages/*.jpg` (about 20 seconds on 4 cores).
4. `PAGES=/tmp/zoom flutter test tools/guided_zoom/measure_test.dart`
5. `python3 tools/guided_zoom/score.py /tmp/zoom`

`truth.json` holds the right panels of 146 story pages, in reading order, in page pixels. They were first traced from the white gutters by a script, then every page was looked at and 17 were corrected.
