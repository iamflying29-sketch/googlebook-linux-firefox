# Googlebook Linux Firefox

The regular release of Mozilla Firefox, installed properly in the Linux Terminal of a Lenovo Googlebook 15, with
its own entry in the Apps Lab and a set of fixes that keep it stable on this platform and put themselves back in
place after updates.

## The problem

I wanted the real Mozilla Firefox, not Firefox ESR, running as a normal app on my Googlebook. Three problems
stood in the way.

Installing by hand failed in a confusing way. I downloaded Mozilla's tarball into Downloads, extracted it and
moved the result to `/opt/firefox`, and every launch ended in "Permission denied", even as root. The reason is
that Downloads is an Android storage mount that cannot store Linux executable permissions, so every file lost
its execute bit during the extraction and the move carried the broken permissions into `/opt`. Extracting the
same tarball into a folder on the Linux filesystem itself works, because the execute bits survive there.

The Apps Lab does not offer Firefox at all, so it had to be installed by hand. Firefox ESR, Debian's long term
support build, went in through the system's own installer, but it would not open on my device.

Once the regular Firefox did install through the system's own installer, it crashed. Every tab failed right
away, and later, installing an extension took the whole browser down.

Months later a third crash appeared. With a video playing in a private window, the moment the video finished
and I pressed the back button, the entire browser closed. Crash dumps showed a null pointer dereference in a
content process every time, always exactly when playback ended.

## The causes

Two separate causes, both specific to how the Googlebook runs Linux.

1. **SELinux blocks sealed shared memory.** Firefox passes memory between its processes as sealed memfd file
   descriptors, and GooglebookOS's SELinux policy refuses the duplicated sealed descriptor, so each content
   process ended itself and every tab crashed. Setting `MOZ_SHM_NO_SEALS=1` tells Firefox to share the memory
   without the seal flag, which SELinux allows.

   Where the variable is set matters. My first attempt put it in `~/.bashrc` and `~/.profile`, and the crashes
   came back after the environment restarted, because launching from the Apps Lab never opens a login shell.
   The reliable place is the linuxd appcompat environment hook,
   `/usr/local/lib/linuxd/appcompat.d/env/firefox.sh`. Files in that folder are loaded on every launch path the
   system has: the Apps Lab entry, the file and URL handlers, and interactive shells.

2. **The emulated GPU crashes the whole browser.** Linux on the Googlebook draws through an emulated GPU, and
   Firefox's hardware acceleration paths crash against it. A `user.js` preferences file switches Firefox to
   software rendering and turns off its internal updater, which would otherwise try to write into the read-only
   application directory.

3. **The legacy audio backend crashes when media ends.** Videos play their sound through a PulseAudio socket
   the virtual machine provides. Firefox's legacy C backend for PulseAudio can dereference a stream that no
   longer exists when a video finishes and the audio stream is torn down, which kills the content process.
   When the content processes die, the browser windows go with them. Muted videos never crashed once in
   testing, while unmuted playback reproduced the crash exactly at the end of the video, which is what pointed
   at the audio pipeline. The fix is one preference, `media.cubeb.backend` set to `pulse-rust`, which moves
   audio to the modern Rust implementation of the same backend.

## How the fix works

`install-firefox.sh` does the whole job in one run:

1. Runs the system's own installer, `sudo linuxd-install-runner firefox`, which pulls the release build from
   Mozilla's apt repository (the same installer the Apps Lab's Install button uses).
2. Writes the stability preferences to `~/.config/mozilla/firefox-default-user.js` and copies them into every
   existing Firefox profile.
3. Exports `MOZ_SHM_NO_SEALS=1` in the appcompat environment hook and in `~/.bashrc` and `~/.profile`.
4. Adds a small block to `~/.bashrc` that recreates the environment hook if a system update removes it, copies
   the preferences into any new profile, and watches the crash reports folder. If fresh crash reports appear,
   it re-applies every fix and prints a warning instead of failing silently.
5. Pins the package with `apt-mark hold`, so a future Firefox version cannot introduce a new crash mode without
   me noticing. Unpin with `sudo apt-mark unhold firefox` when a new version is wanted.
6. Installs the crash capture net: a small watcher called `crashwatch` that runs for the whole session and
   analyzes every new crash dump into `~/firefox-crash-log.txt`, together with `crashnet-verify`, a self
   healing script that repairs the watcher, the preferences and the crash dump settings every time it runs.
   The verify script is hooked into the shell startup files and the desktop autostart folder, so anything an
   update wipes is put back by the next trigger. Because the watcher only reads the dump files Firefox itself
   writes, no launch path can bypass it, whether Firefox starts from the Apps Lab, a terminal or a file.

The script is safe to run more than once.

## The Apps Lab entry

The "Install Firefox (fixed)" entry in the Apps Lab's installed list is a normal Debian package,
`firefox-fix`, built from the `firefox-fix/` source tree in this repository. It ships the desktop entry, the
AppStream metadata, the icon and the installer script, and it is installed through the system's own installer:

```
sudo linuxd-deb-install firefox-fix_1.5_all.deb
```

Four details have to line up before the Apps Lab will list a package like this, and getting them right was most
of the work:

1. The package must be installed with `linuxd-deb-install` (or `linuxd-install-runner`), not plain `dpkg -i`.
2. The package name, the `.desktop` file name and the AppStream component id must all be identical
   (`firefox-fix` everywhere here).
3. The AppStream metainfo file must declare `type="desktop-application"` and a
   `<launchable type="desktop-id">` element.
4. The icon must be a pixmap at `/usr/share/pixmaps/<package>.png` with `Icon=<package>`.

After the install, the Apps Lab generates a small bridge app for the package automatically, and the entry's
menu has a "Launcher icon" item that puts it into the App Launcher, from where it can be dragged to the home
screen. Fabricating the Apps Lab's metadata files directly does not work; its exporter deletes records it does
not know about.

## What happens after updates

| Update | What happens |
|---|---|
| `apt upgrade` | Firefox is pinned with `apt-mark hold`, so it is skipped until I choose to update it. |
| GooglebookOS or linuxd update | If it removes the environment hook, the next shell recreates it and the fix keeps working. |
| A new Firefox profile | The `~/.bashrc` block copies the stability preferences into it automatically. |
| A new crash mode | The shell warns at the next login and re-applies every fix, and `~/firefox-crash-log.txt` already holds a full analysis of the dump. |
| Any update wiping part of the capture net | `crashnet-verify` rebuilds it from the next shell, autostart or watcher trigger. |
| Full Linux reset | Everything inside the environment is gone. Keep a copy of this repository (or the built `.deb`) in Android Documents, which survives the reset, then run `install-firefox.sh` and `sudo linuxd-deb-install` again. |

## Install it

You need a Googlebook's Linux Terminal and passwordless `sudo`, which is how the Terminal comes.

```
bash install-firefox.sh
bash build-deb.sh                                 # optional, builds the Apps Lab package
sudo linuxd-deb-install firefox-fix_1.5_all.deb   # optional, adds the Apps Lab entry
```

The package is built from the source tree in this repository: `bash build-deb.sh` copies the icon from the
installed Firefox, or makes a simple icon if Firefox is not installed yet.

## Files

| File | What it is |
|---|---|
| `install-firefox.sh` | The installer and fix, safe to re-run |
| `firefox-fix/` | Debian package source for the Apps Lab entry |
| `firefox-fix/usr/local/bin/install-firefox` | The launcher's entry point, opens the installer in a terminal |
| `firefox-fix/usr/local/share/install-firefox/install-firefox.sh` | The copy of the installer the package installs |
| `firefox-fix/usr/local/share/install-firefox/crashwatch.sh` | The crash dump watcher |
| `firefox-fix/usr/local/share/install-firefox/crashnet-verify.sh` | The self healing repair script for the capture net |
| `firefox-fix/usr/local/share/install-firefox/dumpparse.py` | The minidump analyzer the watcher uses |
| `firefox-fix/usr/share/applications/firefox-fix.desktop` | The desktop entry |
| `firefox-fix/usr/share/metainfo/firefox-fix.metainfo.xml` | The AppStream metadata |
| `firefox-fix/usr/share/pixmaps/firefox-fix.png` | The icon. Created by `build-deb.sh` at build time, not stored in the repository |
| `firefox-fix/DEBIAN/control` | The package metadata |
| `build-deb.sh` | Builds the `.deb`, supplying the icon at build time |

## Limitations

- The crash causes found so far are covered, but an operating system update could always introduce a new one.
  The watcher in `~/.bashrc` will report it loudly instead of failing silently.
- Firefox here is not a supported Mozilla target; this works because the fixes match the platform's quirks.
  If Mozilla changes how it shares memory, `MOZ_SHM_NO_SEALS` could stop being the right answer and the watcher
  will say so.
- The audio crash fix is backed by strong evidence (null pointer crashes at media teardown, only ever with
  sound playing) rather than a full stack trace, because this virtual machine's kernel blocks the debugging
  interfaces that would produce one. If a crash ever happens again, the capture net records everything the
  kernel allows, and this paragraph gets updated.

## Disclaimer and license

MIT License, see [LICENSE](LICENSE). This is an independent, unofficial project. It is not affiliated with,
endorsed by, or sponsored by Google, Lenovo, Mozilla or any other company named here. All product names belong
to their owners.
