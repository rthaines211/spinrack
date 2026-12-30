# Page cleanup

Ryan's asks, Dec 29 2026: page cleanup on the roadmap (crop borders, sharpen scans), and "Automatic" rather than a switch per series.

## What it does

Each page decides for itself when it loads, and a page the app isn't sure about is shown as it is.

**Crop borders.** A border is a flat run of lines from the page's edge inward, in paper (light, neutral to warm) or near-black scanner bed. It ends at the first line with more than about 1% of anything else, so a page number stays and a speck of dust doesn't matter. The page is cut only when:

- three sides have a border, or two facing sides have pure white or black bars (what a converter adds);
- no side is more than 22% empty (a title page or a half-empty last page would blow up);
- the page isn't a webtoon strip (taller than 2.2 times its width), whose empty space is pacing;
- there is at least about 1% to win.

A blue sky is never a border. A rim of 0.6% stays. A page stays taller than wide and a spread wider than tall, because pairing and spread steps go by the shape.

**Sharpen soft scans.** Eight tiles of the page, at about the size it's read, show how much of each strong edge its steepest pixel makes. Clean line art has 0.6 and up, a decent scan about 0.43, a soft one 0.3 and less. Below 0.42 the page is sharpened, the softer the more. The shader is an unsharp mask kept between the darkest and lightest pixel around, so lines get steeper without a halo, and it skips paper grain. Without the shader the page is only cropped.

**Two pages side by side** lose the same height and the same width, so they stay one size and art across the fold lines up. If one has no borders, neither is cut.

## Where the switches are

Aa → More reader settings → Clean up: "Crop borders" and "Sharpen soft scans", both on. Kept on the device, for every comic. Turning one off puts the page on screen back at once. They sit under More, because a longer menu would leave no page to tap beside it on a phone.

## Known limits

- Art on flat white or cream that stops short of three edges looks like a bordered page, and is cut to the art.
- Pages can differ a little in size from one to the next, as their borders do.
- An animated page (GIF, WebP) shows its first frame.
- Not tried on Android.
- The page thumbnails and the page grid show whole pages.
