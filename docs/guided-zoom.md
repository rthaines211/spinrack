# Guided zoom: how it finds panels, and how well

Measured on December 31, 2026, on iPhone and iPad code. For 1.4 or later (after 1.3 ships).

## The numbers

146 story pages with 563 panels, Pepper&Carrot episodes 1 to 23 (CC BY 4.0). A page is right when every panel is a step, in order, with nothing extra.

| | Before | After |
|---|---|---|
| Pages fully right | 116 (79%) | 135 (92%) |
| Panels skipped | 33 | 10 |
| Extra steps | 10 | 9 |
| Pages in the wrong order | 2 | 0 |
| Panels cut by more than 3% | 84% | 1% |

The same pages, changed to look like harder ones (every second page, 73 of each):

| Pages right | Before | After |
|---|---|---|
| Yellowed, noisy scan | 71% | 89% |
| Black gutters | 79% | 93% |
| Trimmed to the art | 74% | 89% |

What these numbers don't say:

- It is one artist's comic. There are no real Golden Age scans, superhero comics or manga in it: the sites that have them can't be reached from where this was measured. Four newspaper pages from 1915 were only looked at (all panels found, in order, before and after).
- The rules were tuned on these same pages, so expect less on comics they have never seen.
- The true panels were first traced from the white gutters, which is also how the new rules find edges. "Cut by more than 3%" is kinder to the new rules for that.
- It ran on the model's own weights in PyTorch, not in Core ML, and never on an iPhone or iPad.

## What was wrong

1. **It skipped the biggest panel.** The model gives a large opening picture a low score, and anything under 0.4 was dropped. The reader went past it without knowing.
2. **It cut edges off.** The model's boxes stop a little short of the frame, so words at the edge were lost, above all on the iPad, where the panel is lifted out.
3. **It joined slanted panels** into one step, or read them out of order.
4. **A wide page counted as two pages**, also with a panel right across its middle.

## What it does now

`detectPanels` (`lib/services/panel_detector.dart`) hands the model's boxes to `refinePanels` (`panel_refine.dart`), which looks at the same 640-pixel picture the model saw:

- It takes the paper's color at the page's edge and follows it in along the gutters. What the paper doesn't reach is art.
- A panel goes out to its gutters. One box over two pieces of art becomes two. Art no box covers becomes a panel, if it is big enough.
- With no gutters to follow (art to every edge), it keeps the model's boxes and makes them a little larger.

`orderPanels(slanted: true)` orders what was found here. Panels from a server keep the old order, which has a twin on the server.

**LCS is unchanged.** On the Mac `detectPanels` returns the model's boxes as before, and `panelModel` keeps its old name, so nothing saved there is redone. On iPhone and iPad the new name makes saved pages redo themselves once, the next time each is opened.

## When a page is still wrong

- **Double tap** on a panel shows the whole page. The next tap goes on to the next panel. (It used to zoom in further on wide panels, and on the iPad.) Double tap again to zoom in.
- **Aa → Show this page whole** turns the steps off for that page and remembers it, except in private reading. Panels from a server are only remembered while the comic is open.

## Measuring again

`tools/guided_zoom/README.md`. Do it for any change to the rules or the model, and raise the `gutters-1` in `panelModel`.
