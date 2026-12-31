# Guided zoom: how it finds panels, and how well

Measured on December 31, 2026, on iPhone and iPad code. For 1.4 or later (after 1.3 ships).

## The numbers

**It is better on the comic it was made on, and about the same on others.** A page is right when every panel is a step, in order, with nothing extra.

| Pages right | Before | After |
|---|---|---|
| Other comics, pages set aside (89) | 43 (48%) | 44 (49%) |
| Other comics, pages looked at (90) | 37 (41%) | 42 (47%) |
| Pepper&Carrot, made on these (146) | 116 (79%) | 136 (93%) |

The first row is the one to go by. It was scored once, after the last change. On those 89 pages 88 panels are skipped (97 before) and 44 steps are extra (33 before).

All 179 pages of the other comics:

| Pages right | Before | After |
|---|---|---|
| Captain Aero, 1941 (61) | 15 | 15 |
| Baffling Mysteries, 1952 (30) | 21 | 19 |
| Outworlders, black gutters (65) | 29 | 33 |
| Arthur's Curios, gray on cream (23) | 15 | 19 |

On Pepper&Carrot, panels cut by more than 3% went from 84% to 1%. That is kind to the new rules: its true panels were traced from the white gutters first. The other comics were marked by eye, too roughly to measure edges.

The first version of these rules did worse than none on the other comics: 74 of 179 right, against 80. Dark art runs into black gutters, and the pieces became steps. Now dark gutters only count for whole panels.

Not measured: manga read right to left, today's superhero comics, a real iPhone or iPad. It ran on the model's own weights in PyTorch, not in Core ML.

## The worst layouts

1. **Panels that share a border, or are parted by a thin or jagged line**: two or three become one step. Most of what is skipped in Captain Aero.
2. **Round panels and panels over panels**: the round one is skipped, or its neighbor.
3. **Opening pages**: the title becomes a step of its own.
4. **A caption in a box beside its panel** becomes a step.
5. **Black art on black gutters**, with balloons across them.

The first two are the model's: it returns one box for the row, and the gutters can't say otherwise. The next real gain is training it on pages like these, not more rules.

## What was wrong

1. **It skipped the biggest panel.** The model gives a large opening picture a low score, and anything under 0.4 was dropped. The reader went past it without knowing.
2. **It cut edges off.** The model's boxes stop a little short of the frame, so words at the edge were lost, above all on the iPad, where the panel is lifted out.
3. **It joined slanted panels** into one step, or read them out of order.
4. **A wide page counted as two pages**, also with a panel right across its middle.

## What it does now

`detectPanels` (`lib/services/panel_detector.dart`) hands the model's boxes to `refinePanels` (`panel_refine.dart`), which looks at the same 640-pixel picture the model saw:

- It takes the paper's color at the page's edge and follows it in along the gutters. What the paper doesn't reach is art.
- A panel goes out to its gutters. One box over two pieces of art becomes two. Art no box covers becomes a panel, if it is big enough.
- When the gutters are dark, only whole panels count, and a box over a row is cut where a straight gutter runs through it.
- With no gutters to follow (art to every edge), it keeps the model's boxes and makes them a little larger.

`orderPanels(slanted: true)` orders what was found here. Panels from a server keep the old order, which has a twin on the server.

**LCS is unchanged.** On the Mac `detectPanels` returns the model's boxes as before, and `panelModel` keeps its old name, so nothing saved there is redone. On iPhone and iPad the new name makes saved pages redo themselves once, the next time each is opened.

## When a page is still wrong

- **Double tap** on a panel shows the whole page. The next tap goes on to the next panel. (It used to zoom in further on wide panels, and on the iPad.) Double tap again to zoom in.
- **Aa → Show this page whole** turns the steps off for that page and remembers it, except in private reading. Panels from a server are only remembered while the comic is open.

## Measuring again

`tools/guided_zoom/README.md`. Do it for any change to the rules or the model, and raise the `gutters-1` in `panelModel`.
