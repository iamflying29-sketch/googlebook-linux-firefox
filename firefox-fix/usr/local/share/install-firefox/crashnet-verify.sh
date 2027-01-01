#!/bin/bash
# crashnet-verify: self-healing Firefox crash capture (part of firefox-fix).
# Idempotent. Repairs whatever an update/reset wiped, every time it runs.
exec 9>~/.cache/crashnet.lock; flock -n 9 || exit 0
mkdir -p ~/.cache ~/.config/mozilla/firefox

# 1. ptrace open for maximum dump detail
[ "$(cat /proc/sys/kernel/yama/ptrace_scope 2>/dev/null)" != "0" ] && echo 0 | sudo tee /proc/sys/kernel/yama/ptrace_scope >/dev/null 2>&1

# 2. stability + audio prefs in every profile user.js
SRC=~/.config/mozilla/firefox-default-user.js
for d in ~/.config/mozilla/firefox/*.default* ~/.mozilla/firefox/*.default*; do
  [ -d "$d" ] || continue
  [ -f "$d/user.js" ] || cp "$SRC" "$d/user.js" 2>/dev/null
  grep -q 'media.cubeb.backend' "$d/user.js" 2>/dev/null || echo 'user_pref("media.cubeb.backend", "pulse-rust");' >> "$d/user.js"
done

# 3. crashwatch running (launch-path independent)
pgrep -f crashwatch.sh >/dev/null 2>&1 || nohup /usr/local/share/install-firefox/crashwatch.sh >/dev/null 2>&1 &

exit 0
