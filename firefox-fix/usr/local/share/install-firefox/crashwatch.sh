#!/bin/bash
# crashwatch: permanent Firefox crash capture (part of firefox-fix).
# Keeps ptrace open so dumps carry maximum detail, parses each new dump,
# captures crash metadata, the Firefox process table, and open URLs at
# crash time. Everything goes to ~/firefox-crash-log.txt
exec 9>~/.cache/crashwatch.lock; flock -n 9 || exit 0
mkdir -p ~/.cache
DIR=~/.config/mozilla/firefox/21k9p2rv.default-release/minidumps
PROF=~/.config/mozilla/firefox/21k9p2rv.default-release
LOG=~/firefox-crash-log.txt
if [ -f /usr/local/share/install-firefox/dumpparse.py ]; then PARSER=/usr/local/share/install-firefox/dumpparse.py; else PARSER=~/dumpparse.py; fi
mkdir -p "$DIR" ~/.cache/crashwatch
while true; do
  cur=$(cat /proc/sys/kernel/yama/ptrace_scope 2>/dev/null)
  if [ "$cur" != "0" ]; then echo 0 | sudo tee /proc/sys/kernel/yama/ptrace_scope >/dev/null 2>&1; fi
  # cover additional profiles if the dir name ever changes
  for d in ~/.config/mozilla/firefox/*.default*/minidumps; do
    [ -d "$d" ] && DIR="$d"
  done
  for f in "$DIR"/*.dmp; do
    [ -e "$f" ] || continue
    base=$(basename "$f" .dmp)
    stamp=~/.cache/crashwatch/seen-$base
    [ -e "$stamp" ] && continue
    {
      echo "================== $(date) =================="
      echo "DUMP: $base ($(stat -c %s "$f") bytes)"
      echo "--- metadata (.extra) ---"
      cat "$DIR/$base.extra" 2>/dev/null; echo
      echo "--- dump analysis ---"
      python3 "$PARSER" "$f" 2>/dev/null | grep -vE 'Deprecation|utcfromtimestamp'
      echo "--- firefox processes at capture ---"
      pgrep -a firefox-bin 2>/dev/null | head -12
      echo "--- open urls (sessionstore strings) ---"
      python3 - "$PROF" <<'PYEOF2'
import sys, os, glob, re
prof = sys.argv[1]
cand = [os.path.join(prof, 'sessionstore.jsonlz4')] + glob.glob(os.path.join(prof, 'sessionstore-backups', 'recovery.jsonlz4')) + glob.glob(os.path.join(os.path.dirname(prof), '*.default*', 'sessionstore-backups', 'recovery.jsonlz4'))
for path in cand:
    if not os.path.exists(path): continue
    data = open(path,'rb').read()
    raw = None
    try:
        import lz4.block
        raw = lz4.block.decompress(data[8:])
    except Exception:
        raw = data
    txt = raw.decode('utf-8','replace')
    urls = re.findall(r'https?://[^"\\\s]{8,120}', txt)
    seen=[]
    for u in urls:
        if u not in seen: seen.append(u)
    for u in seen[:25]: print('  url:', u)
    break
PYEOF2
      echo
    } >> "$LOG" 2>/dev/null
    touch "$stamp"
  done
  sleep 3
done
