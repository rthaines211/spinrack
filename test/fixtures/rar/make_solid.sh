#!/bin/sh
# Makes the three solid_comic_*.cbr here. Needs ImageMagick, rar 6 (as $RAR4:
# rar 7 can't write RAR 4) and rar 7. The pictures are drawn, not anyone's.
set -e
RAR4=${RAR4:-rar}
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
cd "$work"
mkdir comic
for i in 1 2 3 4; do
  convert -seed "$i" -size 200x300 plasma:red-blue -quality 88 "comic/page $i.jpg"
done
convert -seed 9 -size 150x200 plasma:green-yellow BMP3:"comic/page 5.bmp"
cp "comic/page 1.jpg" "comic/page 10.jpg"
printf '<?xml version="1.0"?><ComicInfo><Series>Night Watch</Series><Number>7</Number></ComicInfo>' > comic/ComicInfo.xml
seq 1 4000 > comic/notes.txt
# The RAR 5 one is longer than its dictionary, as nearly every solid CBR is.
"$RAR4" a -idq -ma4 -s -m3 -md64 "$here/solid_comic_4.cbr" comic
"$RAR4" a -idq -ma4 -s -m5 -mct+ -md64 "$here/solid_comic_4_ppmd.cbr" comic
rar a -idq -s -m3 -md128k "$here/solid_comic_5.cbr" comic
sha1sum comic/page*
