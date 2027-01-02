# Plank Stream <img src="logo.png" width="40"/>

A media player for the big screen that plays from your **Jellyfin** server as well as files on the computer, made for [Plasma Bigscreen](https://plasma-bigscreen.org) and other TV setups. You can use it with just a remote control.

Plank Stream is an independent fork of KDE's [Plank Player](https://invent.kde.org/plasma-bigscreen/plank-player), which plays local files. It isn't made by KDE. Plank Player stays a local player; Plank Stream adds media servers on top of it and follows its changes.

## What it adds

- **Media Server** in Settings: connect to a Jellyfin server with its address, a user name and a password.
- **Media Server tab:** your libraries, then rows of the latest shows, movies and music. Series open into seasons and episodes, and show how many episodes are left to watch.
- **Home page:** Jellyfin's Continue watching, Next up and Recently watched, the same as on your other devices.
- **Progress sync:** where you stopped, and what you watched, is sent to Jellyfin, and playback resumes from where you left off on any device.
- **Live TV tab:** the channels of Jellyfin's Live TV, such as an IPTV playlist or an antenna tuner added under Dashboard › Live TV. It shows only when the server has channels. Favorites come first (Menu, Info or C, or a long press, makes one), a field finds a channel by name, and "Back to …" goes to the channel watched last. Favorite channels also have a row on Home; Up and Down then go through the favorites. While watching, Up and Down (or the channel keys) change channel through the list it was started from, OK pauses and goes back to what's on now, and what's on shows when the server has a guide. A channel with a web address, as from a playlist, plays from it, so the best quality it offers is picked; others play through the server. Interlaced channels are made into whole pictures when libmpv is there.
- **Show Library** switch: hide the Library tab for local files on a device that only plays from a server.
- **Buffer ahead** in Settings: reads a server's video 10, 30 or 60 seconds ahead of what plays (30 at first), so a short pause at the server, such as a busy hard disk, doesn't pause the picture. Playing waits for up to 10 seconds of video first, and again if what was read runs out. It goes into a temporary file in the cache folder, and parts long played are given back to the disk. Music and local files play as before.
- **Match the video's frame rate** in Settings (off at first): switches the TV to the refresh rate that fits the video, such as 23.976 Hz for most films, so camera pans don't judder, and back when the video ends. Only refresh rates the TV offers at its current resolution are used, through KDE's `kscreen-doctor` (package `libkscreen6-plugin` on openSUSE). The picture goes black for a moment while the TV switches; playing waits for it. If Plank Stream crashes while switched, the next start puts the TV back.
- **Surround sound to a soundbar or receiver** in Settings (off at first): sends Dolby Digital sound untouched over HDMI, and over the TV's ARC to a soundbar, to be played in surround. Other surround sound, such as Dolby Digital Plus, is made into Dolby Digital 5.1 on the way, as most TVs pass nothing else to a soundbar; Dolby Digital Plus, Dolby TrueHD and DTS go untouched when the TV says it takes them. Volume is then set on the soundbar or receiver. While paused, silent Dolby sound goes on, so the soundbar doesn't pop. It shows only when the TV takes surround sound, and needs libmpv through MpvQt (package `mpvqt` on openSUSE) and `pactl`.
- **Starts again after an update:** when a package update replaces Plank Stream while it runs, it starts again as the new version, back on the tab it was on: once nobody has pressed anything for 15 seconds. While something is open in the player, it waits until the player closes, or until it has been paused for 10 minutes while away from the app. It waits until zypper or Discover has finished installing.
- **Pauses when you leave:** going to Home or another app pauses what plays, so two things don't play at once. **Keep music playing when I leave** in Settings lets music go on.
- **Codec check:** some distributions' FFmpeg leaves out H.264, HEVC and Dolby Digital Plus, so many videos won't play. Home then says which are missing and how to add them (on openSUSE, `sudo opi codecs`, which adds them from Packman; the package recommends `opi`. On Kalpa, where opi can't change the read-only system, it gives a `transactional-update` command instead).
- **Media controls:** media keys, KDE Connect and other apps can see what plays and pause or skip it (MPRIS).

Emby and Plex may follow; the settings and tabs are named "Media Server" for that reason.

## Status

Early (0.1). Files are played as they are (direct play): Qt Multimedia with FFmpeg handles most formats, but transcoding isn't there yet. The sign-in token is stored in the app's settings file in your home folder.

## Installing on openSUSE Tumbleweed

Packages are built on the [openSUSE Build Service](https://build.opensuse.org/project/show/home:nhaas1234:PlankStream) for x86_64 and aarch64. Add the repository and install:

```
sudo zypper ar -f https://download.opensuse.org/repositories/home:/nhaas1234:/PlankStream/openSUSE_Tumbleweed/home:nhaas1234:PlankStream.repo
sudo zypper in plasma6-bigscreen plank-stream
```

zypper asks once to trust the repository's signing key. The bigscreen-ui library it needs comes from the same repository.

openSUSE's own FFmpeg can't play H.264 or HEVC video, which most films and shows use. To play them, install the full codecs from Packman, for example with:

```
sudo zypper in opi
opi codecs
```

### On Kalpa

Kalpa's system is read-only, so packages go in with `transactional-update` and take effect after a restart. Plasma Bigscreen isn't there at first, so it goes in too:

```
sudo zypper ar -f https://download.opensuse.org/repositories/home:nhaas1234:PlankStream/openSUSE_Tumbleweed/ plank-stream
sudo transactional-update --continue pkg install plasma6-bigscreen plank-stream
sudo reboot
```

`--continue` builds on the newest snapshot, so an update Kalpa has installed but not yet started isn't lost. For the codecs, opi doesn't work on Kalpa. If BigScreen-Clean is installed, `sudo /usr/libexec/bigscreen-clean-codecs-transactional` adds the same ones from Packman in a new snapshot, for the next restart; otherwise Plank Stream's Home shows a command that does it.

## Installing as a Flatpak (Debian, Ubuntu and others)

For distributions whose Qt is too old for Plank Stream, such as Debian 13, there's a Flatpak, which brings its own Qt, libmpv and codecs (H.264 and HEVC come with Flathub's runtime). Download [PlankStream.flatpak](https://github.com/plankstream/plank-stream/releases/latest/download/PlankStream.flatpak) and install it, with Flathub set up:

```
flatpak install --user PlankStream.flatpak
```

It doesn't update by itself yet: install a newer file over it. It runs on any desktop; Plasma Bigscreen itself comes from the distribution. In the Flatpak, matching the TV's refresh rate and surround sound to a soundbar aren't offered, as they use programs outside it. It's built from `io.github.plankstream.PlankStream.yml` in this repository.

If something doesn't play, `flatpak run --env=PLANK_STREAM_MPV_LOG=$HOME/.var/app/io.github.plankstream.PlankStream/mpv.log io.github.plankstream.PlankStream` writes the player's log to that file.

## Controlling it from a browser (Cockpit)

With [Cockpit](https://cockpit-project.org) on the TV, the `cockpit-plank-stream` package adds a **Plank Stream** page under Tools (it's pulled in by itself when Cockpit is installed). From a phone or another computer it can:

- show what's playing, with its cover and progress, and play, pause, skip 10 seconds back or 30 forward, or go to the previous or next episode or song
- sign in to the media server, or sign out; the password goes only to the server, and Plank Stream keeps just the token it gives
- change the settings, which apply the next time Plank Stream opens, or at once after a restart
- open, close or restart Plank Stream on the TV

What's playing comes from the desktop's media controls (MPRIS) the player offers. Closing and restarting go through `io.github.plankstream.PlankStream` on the session bus, which other programs can use too: `busctl --user call io.github.plankstream.PlankStream /PlankStream io.github.plankstream.PlankStream Quit` (or `Restart`).

## Building

Dependencies:

- [bigscreen-ui](https://invent.kde.org/libraries/bigscreen-ui) (`org.kde.bigscreen.ui`)
- Qt 6.11 or later (Quick Controls, Multimedia)
- KDE Frameworks 6.14 or later: KIO, Kirigami, KI18n, KConfig

```
cmake -B build -G Ninja -DCMAKE_INSTALL_PREFIX=/usr
ninja -C build
sudo ninja -C build install
```

## Following Plank Player

KDE's repository is kept as the `upstream` remote, and Plank Player's own files are changed as little as possible, so its fixes can be merged:

```
git remote add upstream https://invent.kde.org/plasma-bigscreen/plank-player.git
git fetch upstream
git merge upstream/master
```

## Languages

Plank Stream comes in English, Spanish, German, French and Brazilian Portuguese, and in part in about 40 more languages whose translations of the original Plank Player's text carried over from KDE. The Spanish, German, French and Brazilian Portuguese translations were written as starters, to be checked by native speakers; corrections are welcome.

In Settings, **Language** chooses the language, or follows the system's. It changes after a restart, which the setting offers.

### Adding or correcting a language

No building needed:

1. Copy the template, [`po/plank-stream.pot`](po/plank-stream.pot), and name it for the language: `nl.po`, `it.po`, `pt_PT.po` and so on. A translation tool such as Lokalize or Poedit can start one from the template too.
2. Translate what you like. Lines left empty show in English.
3. Put the file in `~/.local/share/plank-stream/translations/` (for everyone on the computer: `/usr/share/plank-stream/translations/`).
4. Restart Plank Stream. The language is in the list; choose it.

Plank Stream compiles the file itself at start-up, so gettext's tools aren't needed. A file there also replaces an installed translation of the same language, so it works for fixing one. Compiled `.mo` files work as well.

To share a translation, send the `.po` file or open a pull request adding it as `po/LANG/plank-stream.po`. When the text changes, `po/update.sh` refreshes the template and every translation from the source.

## Licence

GPL-2.0-or-later, like Plank Player. The original authors are Aditya Mehra and Devin Lin of the KDE Community.

Report problems with Plank Stream at https://github.com/plankstream/plank-stream/issues, not to KDE.
