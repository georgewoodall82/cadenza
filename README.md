<h1 align="center">Cadenza</h1>
<p align="center"><b>A fast, beautiful, gapless music player for the iPod touch 2G, 3G, 4G and 5G.</b><br>
Apple-Music-style dark UI &middot; MP3, Opus and FLAC &middot; keeps playing in the background &middot; 300 KB to 900 KB</p>

<p align="center">
  <img src="docs/screenshots/albums.png" width="300" alt="Cadenza on an iPod touch: the Albums page with Recently Played and Recently Added shelves">
</p>

Your iPod touch is a great music player, but the stock Music app on old iOS is slow and has no idea what Opus or FLAC is.
Cadenza is a from-scratch player built for these devices. It was designed on the slowest one, the iPod touch 2G
(a 532 MHz ARM11 with 128 MB of RAM), so on anything newer it just flies.

## Highlights

* **Every iPod touch from the 2nd to the 5th generation.** One download, iOS 4.2.1 up to iOS 9.3.5. iPhones with the
  same CPUs (3GS, 4, 4S, 5) should work too, but they are not a target.
* **Extremely smooth.** Every list row is a single flat view that draws itself, covers are decoded once off the main
  thread and cached as tiny thumbnails, and nothing blurs or casts a shadow while you scroll. Scrolling a big album
  grid stays smooth even on the 2G.
* **Gapless playback** for Opus and FLAC albums played in order. The next track is opened ahead of time and joined with
  sample accuracy, so live albums and DJ mixes are seamless.
* **Opus** (`.opus`) with a bundled libopus, **FLAC** (`.flac`, up to 24 bit / any sample rate) and **MP3**.
  Opus gives you CD-like quality at a fraction of the size, which matters when your iPod has 8 GB.
* **Beautiful.** An Apple-Music-inspired interface with big artwork, a colour-tinted Now Playing sheet,
  a scrubber, shuffle / repeat and an Up Next queue. Tap the cover on the Now Playing sheet to open the album, or the
  artist name to open the artist.
* **Themes.** *Apple Music Dark*, *Apple Music Light* and a glossy *Frutiger Aero* (Windows 7 style glass buttons, bars
  and progress tubes). Pick one in Settings > Appearance > Theme. Themes cost nothing at run time, so they are as
  smooth as the default on the 2G, and more are easy to add (see DEVELOPMENT.md).
* **An Albums page made for big libraries.** Shelves of covers on top (*Recently Played*, *Recently Added*, *Discover*,
  *Heavy Rotation*, a throwback like *From the 90s*), a **Random** button that plays a random album, then your whole
  library as a cover grid or an indexed list with sticky letter headers, an A-Z / decade index, sorting and search.
* **Keeps playing when you press Home**, on every model. The 3G and later use iOS multitasking, the 2G (which cannot
  multitask) gets a tiny background service installed automatically.
* **Lock-screen and Control Center info** with cover art (iOS 5+), headphone-remote controls, pause on unplug,
  call / alarm interruption handling. It remembers your queue and position.
* **Reads your tags properly.** ID3v1 / v2.2 / v2.3 / v2.4 (MP3) and Vorbis comments (Opus, FLAC), embedded cover art or
  a `cover.jpg` / `folder.jpg` in the folder, multi-disc albums with "Disc N" headers.
* **Tiny.** 440 KB for the 2G, 310 KB for the 3G - 5G. It fits on the cramped system partition of an old iOS 4 install.
* **Free and open source (MIT).**

| Device | CPU | Last iOS | Screen | Background playback |
|--------|-----|----------|--------|---------------------|
| iPod touch 2G | ARMv6, 532 MHz | 4.2.1 | 320x480 | background service (installed automatically) |
| iPod touch 3G | ARMv7 (A8) | 5.1.1 | 320x480 | built into iOS |
| iPod touch 4G | ARMv7 (A4) | 6.1.6 | 640x960 Retina | built into iOS |
| iPod touch 5G | ARMv7 (A5) | 9.3.5 | 640x1136 Retina | built into iOS |

> **Honest status:** Cadenza was built and tested on an iPod touch 2G (iOS 4.2.1) and an iPod touch 5G (iOS 9.3.5).
> The 3G and 4G run the same code as the 5G and should work, but nobody has tried them yet, so please
> [open an issue](../../issues) either way. FLAC is the newest feature and has had the least real-device time.

## Install

You need a **jailbroken** iPod touch with Cydia. Pick whichever route is easiest.

### Option 1: Cydia / Sileo / Zebra source (no computer needed)

Add this source, then search for **Cadenza** and install it:

```
https://georgewoodall82.github.io/cadenza/
```

In Cydia: *Sources > Edit > Add*. This needs the device to be able to open modern HTTPS sites, which iOS 4 - 6 sometimes
cannot, so if Cydia complains about the source on an older iPod, use option 2 or 3.

### Option 2: install the .deb with a file manager (no computer SSH needed)

1. Download the right file from the [latest release](../../releases/latest):
   * `Cadenza.deb`: works on **every** iPod touch (900 KB). If in doubt, take this one.
   * `Cadenza-iPod2G.deb`: iPod touch 2G only, smaller (440 KB), best if Cydia says the system partition is full.
   * `Cadenza-iPod3G-5G.deb`: iPod touch 3G, 4G, 5G only (310 KB).
2. Get it onto the iPod (copy it over from a computer with SFTP, or download it in Safari on the iPod), open it in
   **Filza** or **iFile** and tap *Install*.

### Option 3: one command from your computer (macOS / Linux / WSL)

Install **OpenSSH** from Cydia on the iPod, find its IP address (*Settings > Wi-Fi > (i)*), then:

```sh
git clone https://github.com/georgewoodall82/cadenza && cd cadenza
./install.sh 192.168.1.50          # use your iPod's address, password is "alpine" unless you changed it
```

The script asks the iPod which model it is, downloads the matching build, copies it over and installs it. Nothing else
is needed.

<details>
<summary>Doing it by hand, and fixing "no matching host key type found"</summary>

```sh
scp -O packages/*.deb root@<ipod-ip>:/tmp/cadenza.deb
ssh root@<ipod-ip> "dpkg -i /tmp/cadenza.deb && rm /tmp/cadenza.deb"
```

The iPod touch 2G / 3G only speak old SSH algorithms. A current OpenSSH client refuses them unless you add
`-oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa` to `ssh` and `scp`. On Fedora/RHEL you may also need
`sudo update-crypto-policies --set DEFAULT:SHA1` first (undo with `--set DEFAULT`).
Remove it again with `dpkg -r com.ios4music.tempo`.
</details>

If the icon does not show up after installing, respring.

## Put your music on the iPod

Copy your files (any folder structure) to **`/var/mobile/Media/Music`** with SFTP (Filza, WinSCP, Cyberduck, `scp`...).
`~/Documents` inside the app is scanned too, so iTunes File Sharing works as well. Open Cadenza and it scans in the
background, with a progress bar, and remembers the result, so later launches are instant.
**Settings > Rescan Library** picks up new files.

Supported: `.mp3`, `.opus`, `.flac`. (`.m4a` / AAC and Ogg Vorbis are not supported yet.)

**Tag your files first (highly recommended).** Cadenza builds its albums, artists and covers from the tags inside your
files, so untagged or badly tagged music ends up in the wrong place or shows up as "Unknown". Before you copy anything over,
run your library through a tagger such as [beets](https://beets.io/) (or MusicBrainz Picard) so every file has a proper
title, artist, album artist, album, track and disc number, year and embedded cover art. With beets that is
`beet import ~/Music`, and if some albums have no cover, enable the `fetchart` and `embedart` plugins and run
`beet fetchart` and `beet embedart`. Clean tags
also mean multi-disc albums group correctly and the Albums shelves look their best.

## Things worth knowing

* Gapless works between two Opus tracks or two FLAC tracks of the same album, played in order, shuffle off.
  Mixed formats and MP3 fall back to a normal track change.
* FLAC: mono and stereo, anything above 16 bit is reduced to 16 bit. ReplayGain tags are not used yet.
* Everything is designed to run on 128 MB of RAM and a 532 MHz CPU. 24-bit / 96 kHz FLAC plays but uses a fair bit of
  CPU on the 2G; CD-quality is comfortable.
* The 2G's background service is `tempod`. On the iPod it is only kept on devices that cannot multitask.
  Troubleshooting: `launchctl list | grep tempod`, `cat /var/tmp/tempod.log`.
* Album art on a car's Bluetooth screen (AVRCP cover art) is not something iOS 9 supports for third-party players.

## Building from source

See [DEVELOPMENT.md](DEVELOPMENT.md). The short version: it uses Theos with the iOS 4.3 SDK, and the repo carries its own
ARMv6/ARMv7 Mach-O linker and code signer (`tools/ios4ld.py`) because no iOS toolchain is needed.

```sh
export THEOS=~/theos
tools/package.sh             # universal .deb for every iPod touch in packages/
tools/package.sh armv6       # iPod touch 2G only
tools/package.sh armv7       # iPod touch 3G / 4G / 5G only
```

## Credits and licenses

Cadenza is released under the [MIT License](LICENSE). It bundles [libopus](https://opus-codec.org/) (BSD, in
`third_party/opus`) and [dr_flac](https://github.com/mackron/dr_libs) (public domain / MIT-0, in
`third_party/dr_flac`). Cadenza is an independent project and is not affiliated with Apple.
