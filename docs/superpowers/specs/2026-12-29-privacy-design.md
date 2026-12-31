# Privacy: locked series and private reading

Built Dec 29, 2026. Both are part of Pro.

## What Ryan picked

- Face ID on series he chooses, not on the whole app.
- Both ways to choose: by hand, and by a rule for a publisher, a genre or a collection.
- Private reading stays off Read. The comic is picked up again from the Library, where it kept its place.
- Both are Pro only.

Not picked by him yet: a locked series is **left out completely** instead of shown as a covered tile. To switch, change what the lists do with `hiddenSeriesProvider`, not which series it holds.

## Locked series

- Left out of: the Library, its search, filters and counts, Read, queues, story arcs, creators, Review, smart filters, collections, Downloads, the reader's end page, the opening picture and the Pro page's wall of covers.
- A cloud's Folders page leaves out its files, and a folder that holds nothing else.
- An annual goes with the series it shows in, also in Stats and Downloads from when it was a series of its own (`hiddenComicsProvider`).
- Stats keep the totals and the days. A locked series has no name or cover there, and a genre, publisher or writer that only it has is not listed.
- Downloads keep one line, "Locked series", with the room they take.
- Shown again: the Locked button at the top of the Library, or Settings > Locked series. The button is beside the views and stays put while they scroll; it is there only when something is locked. After Face ID the Library starts with a Locked section, and the series are in it instead of among the others, in every view, filter and search. A second tap hides them, which is locking them: showing them again asks again. (Until Dec 30 this was a row at the end of the Library. Ryan, after trying it: "it's a lot of scrolling".)
- They close when the app is left, or 5 or 15 minutes later. A launch always starts closed.
- A comic or a series page left open is covered on return and asks by itself, once.

### When Face ID doesn't work

| What happens | What SpinRack does |
|---|---|
| Face ID doesn't know the face, is off, or isn't allowed for SpinRack | iOS asks for the device's passcode |
| Cancelled | Nothing opens |
| The device has no passcode | Nothing can be locked. Series locked before open, with a note: taking a passcode off needs the passcode |

The first lock asks for Face ID once, so nobody locks series away behind something that doesn't work.

### Rules by server

| | Publisher | Genre | Collection |
|---|---|---|---|
| LCS | yes | yes | yes |
| Komga, Kavita | yes | yes | no: SpinRack can't see their collections |
| On this iPad | yes, from the CBZ's own details | same | no |
| OPDS | no | no | no: a catalog lists none of them |
| Dropbox, OneDrive, Google Drive | no | no | no: files are known by name only |

The page says so where the rule would be. What the rules matched is saved, so a launch hides those series before the library is read, and a collection's rule works offline.

## Private reading

- Started from an issue's menu, from More in the reader, or for every comic in Settings.
- Not kept: history, reading time, stats, the finished mark, queue moves, the remote's copy of the page. Nothing is sent to the server or waits to be.
- Kept: the page, on the device. A comic left part way opens privately again.
- Turned on in the middle of a comic, it takes back what this sitting saved: the comic returns to the page it had and its old spot on Read, or leaves Read. Reading time already recorded in this sitting (leaving the app records it) is taken back too, where sessions are kept on the device; LCS has no way to delete one.
- A bookmark set while reading privately is kept on the device, because someone asked for it.

## What it doesn't do

- The lock is SpinRack's own. Comics in the app's folder are not encrypted, and the server and other devices show everything.
- Kavita's OPDS catalog counts a page as read when it sends it. SpinRack can't stop that, and Settings says so.
- A push notification (personal build) can name a new issue of a locked series.
