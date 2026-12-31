#!/bin/bash
# Build firefox-fix_1.4_all.deb from the firefox-fix/ source tree.
# The tile icon is copied from the installed Firefox package (or a generated
# fallback) at build time, so no binary image lives in this repository.
set -e
cd "$(dirname "$0")"
B=$(mktemp -d)
cp -r firefox-fix/* "$B/"
mkdir -p "$B/usr/share/pixmaps"
ICON=""
for c in /opt/firefox/browser/chrome/icons/default/default128.png \
         /usr/lib/firefox/browser/chrome/icons/default/default128.png \
         /usr/lib/firefox-esr/browser/chrome/icons/default/default128.png \
         /usr/share/icons/hicolor/128x128/apps/firefox.png; do
  [ -f "$c" ] && ICON="$c" && break
done
if [ -n "$ICON" ]; then
  cp "$ICON" "$B/usr/share/pixmaps/firefox-fix.png"
else
  python3 - "$B/usr/share/pixmaps/firefox-fix.png" <<'PY'
import struct,zlib,sys
W=H=128
def px(x,y):
    dx,dy=x-W/2,y-H/2
    if dx*dx+dy*dy<(W/2-4)**2: return (230,80,30,255)   # orange disc
    return (0,0,0,0)
raw=b''.join(b'\x00'+b''.join(struct.pack('4B',*px(x,y)) for x in range(W)) for y in range(H))
def chunk(t,d): return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d))
png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',W,H,8,6,0,0,0))+chunk(b'IDAT',zlib.compress(raw))+chunk(b'IEND',b'')
open(sys.argv[1],'wb').write(png)
PY
fi
dpkg-deb --root-owner-group --build "$B" firefox-fix_1.4_all.deb
rm -rf "$B"
echo "Built firefox-fix_1.4_all.deb"
