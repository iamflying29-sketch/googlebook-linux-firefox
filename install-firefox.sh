#!/bin/bash
# install-firefox.sh: installs Mozilla Firefox (release channel) on this
# Linux environment AND applies the linuxd/guestrun stability fixes:
#   MOZ_SHM_NO_SEALS=1      Android SELinux blocks sealed memfd sharing
#                           -> without it every tab crashes.
#   software WebRender etc. the emulated GPU crashes the browser.
#   internal updater off    updates arrive via apt; built-in updater would
#                           try to write the read-only app dir.
#   cubeb pulse-rust        the legacy C PulseAudio backend null-dereferences
#                           at media teardown (video end) in this VM.
#   crash capture net       crashwatch daemon + self-healing verify script:
#                           every future crash is analyzed into
#                           ~/firefox-crash-log.txt automatically.
# Safe to re-run. Full writeup: InstallLinuxVersionOfFirefox/terminal-transcript.txt
set -e

echo "==> Installing Firefox from Mozilla's apt repo (sudo)..."
sudo linuxd-install-runner firefox

echo "==> Writing stability prefs..."
mkdir -p "$HOME/.config/mozilla/firefox"
cat > "$HOME/.config/mozilla/firefox-default-user.js" <<'PREFS'
// linuxd/guestrun stability fixes for the emulated GPU + SELinux quirks.
user_pref("gfx.webrender.software", true);
user_pref("gfx.webrender.software.opengl", false);
user_pref("layers.acceleration.disabled", true);
user_pref("media.hardware-video-decoding.enabled", false);
user_pref("webgl.forbid-software", false);
user_pref("security.sandbox.content.level", 0);
user_pref("security.sandbox.gpu.level", 0);
user_pref("security.sandbox.rdd.level", 0);
user_pref("security.sandbox.socket.level", 0);
user_pref("app.update.auto", false);
user_pref("app.update.autoInstallEnabled", false);
user_pref("app.update.service.enabled", false);
user_pref("app.update.checkInstallTime", false);
user_pref("app.update.enabled", false);
user_pref("app.update.silent", false);
// Audio crash fix: use the modern Rust cubeb backend instead of the legacy
// C PulseAudio backend. The legacy backend dereferences a null stream when
// media teardown happens (video ends) in this VM, so the content process dies,
// and when all content processes die the browser effectively closes.
user_pref("media.cubeb.backend", "pulse-rust");
PREFS

echo "==> Adding env fix to shell startup files + linuxd env hook..."
for f in "$HOME/.bashrc" "$HOME/.profile"; do
  grep -q 'MOZ_SHM_NO_SEALS' "$f" 2>/dev/null || \
    printf '\n# linuxd Firefox stability fix\nexport MOZ_SHM_NO_SEALS=1\n' >> "$f"
done
# appcompat env hook: sourced by linuxd-app-launch/user-exec/shell on EVERY
# launch path (tile, Hub, terminal) and survives env restarts, no login needed.
echo 'export MOZ_SHM_NO_SEALS=1' | sudo tee /usr/local/lib/linuxd/appcompat.d/env/firefox.sh > /dev/null

# .bashrc guard: re-copy user.js into any future profile automatically
grep -q 'firefox-default-user.js' "$HOME/.bashrc" || cat >> "$HOME/.bashrc" <<'GUARD'

_moz_fix_src="$HOME/.config/mozilla/firefox-default-user.js"
for _d in "$HOME"/.config/mozilla/firefox/*.default* "$HOME"/.mozilla/firefox/*.default*; do
  [ -d "$_d" ] && [ ! -f "$_d/user.js" ] && cp "$_moz_fix_src" "$_d/user.js" 2>/dev/null
done
# self-heal: restore the appcompat env hook if a system update removed it
[ -f /usr/local/lib/linuxd/appcompat.d/env/firefox.sh ] || \
  echo 'export MOZ_SHM_NO_SEALS=1' | sudo -n tee /usr/local/lib/linuxd/appcompat.d/env/firefox.sh >/dev/null 2>&1
# watchdog: pending crash reports mean a NEW crash mode appeared, so re-apply
# every fix and warn loudly instead of dying silently.
_ff_pend="$HOME/.config/mozilla/firefox/Crash Reports/pending"
if [ -d "$_ff_pend" ] && [ -n "$(ls -A "$_ff_pend" 2>/dev/null)" ]; then
  echo "[firefox-fix] crash reports detected, re-applying stability fixes"
  for _d in "$HOME"/.config/mozilla/firefox/*.default* "$HOME"/.mozilla/firefox/*.default*; do
    [ -d "$_d" ] && cp "$_moz_fix_src" "$_d/user.js" 2>/dev/null
  done
  echo 'export MOZ_SHM_NO_SEALS=1' | sudo -n tee /usr/local/lib/linuxd/appcompat.d/env/firefox.sh >/dev/null 2>&1
  rm -f "$_ff_pend"/* 2>/dev/null
  echo "[firefox-fix] fixes re-applied. If tabs still crash: bash ~/install-firefox.sh"
fi
unset _d _moz_fix_src _ff_pend
GUARD

echo "==> Installing prefs into existing profiles..."
for d in "$HOME"/.config/mozilla/firefox/*.default* "$HOME"/.mozilla/firefox/*.default*; do
  [ -d "$d" ] && cp "$HOME/.config/mozilla/firefox-default-user.js" "$d/user.js"
done

# Pin the package: a future firefox version can introduce a NEW crash mode.
# Unpin with: sudo apt-mark unhold firefox
sudo apt-mark hold firefox

echo "==> Installing the crash capture net..."
SH=/usr/local/share/install-firefox
if [ -f "$SH/crashnet-verify.sh" ]; then
  mkdir -p "$HOME/bin" "$HOME/.config/autostart"
  cp "$SH/crashnet-verify.sh" "$SH/crashwatch.sh" "$SH/dumpparse.py" "$HOME/bin/" 2>/dev/null
  cp "$SH/dumpparse.py" "$HOME/dumpparse.py" 2>/dev/null
  chmod +x "$HOME/bin/crashnet-verify.sh" "$HOME/bin/crashwatch.sh" 2>/dev/null
  cat > "$HOME/.config/autostart/crashnet.desktop" <<'DT'
[Desktop Entry]
Type=Application
Name=crashnet-verify
Exec=/usr/local/share/install-firefox/crashnet-verify.sh
X-GNOME-Autostart-enabled=true
DT
  for f in "$HOME/.bashrc" "$HOME/.profile"; do
    grep -q crashnet-verify "$f" 2>/dev/null || \
      echo '/usr/local/share/install-firefox/crashnet-verify.sh >/dev/null 2>&1 &' >> "$f"
  done
  /usr/local/share/install-firefox/crashnet-verify.sh >/dev/null 2>&1 &
fi

echo ""
echo "==> All done! Launch Firefox from the Apps Lab tile, or run: firefox"
