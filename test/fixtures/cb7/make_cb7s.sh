#!/bin/sh
# Makes the CB7 and CBT files here again, with the real 7-Zip and GNU tar
# (p7zip-full, python3). Page N is an 8x12 picture whose red is 40 * N.
set -e
cd "$(dirname "$0")"
out=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
python3 - <<'PY'
import os, struct, zlib
def chunk(t, d):
    return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
os.makedirs('Saga 001/__MACOSX')
for name, n in [('page10', 3), ('page2', 2), ('page1', 1)]:
    raw = b''.join(b'\0' + bytes([40 * n, 0, 0]) * 8 for _ in range(12))
    with open(f'Saga 001/{name}.png', 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', 8, 12, 8, 2, 0, 0, 0))
                + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))
open('Saga 001/__MACOSX/._page1.png', 'wb').write(b'junk')
open('Saga 001/ComicInfo.xml', 'w').write(
    '<ComicInfo><Title>Chapter One</Title><Publisher>Image</Publisher></ComicInfo>')
open('notes.txt', 'w').write('no pictures here\n')
PY
rm -f "$out"/*.cb7 "$out"/*.cbt
z() { 7z a -bd -bso0 -t7z "$@"; }
z -ms=on -m0=lzma2 "$out/solid.cb7" "Saga 001"
z -ms=off -m0=lzma "$out/not_solid.cb7" "Saga 001"
z -m0=copy "$out/stored.cb7" "Saga 001"
z -m0=ppmd "$out/ppmd.cb7" "Saga 001"
z -psecret "$out/encrypted.cb7" "Saga 001"
z -psecret -mhe=on "$out/encrypted_names.cb7" "Saga 001"
z "$out/no_pictures.cb7" notes.txt
tar --format=gnu --owner=0 --group=0 -cf "$out/gnu.cbt" "Saga 001"
tar --format=v7 --owner=0 --group=0 -cf "$out/v7.cbt" "Saga 001"
tar --format=pax --owner=0 --group=0 -cf "$out/pax.cbt" "Saga 001"
